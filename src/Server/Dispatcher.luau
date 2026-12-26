--!strict
--[[
	Runs commands. Every command, whether typed, clicked in the panel or sent by an exploiter,
	goes through Dispatcher.Execute, which checks in this order:

	1. the command exists and the caller's current role allows it
	2. every argument is valid and every target ranks below the caller
	3. after anything that yielded, that the caller still has permission
	4. its cooldown has passed

	Dispatcher.RunStep does the same for one step of a custom command or a scheduled event.
]]

local Players = game:GetService("Players")

local Arguments = require("./Arguments")
local Code = require("@Features/Code/Server/Code")
local Commands = require("@Shared/Completion/Commands")
local Log = require("./Log")
local Network = require("./Network")
local Parser = require("@Shared/Parser")
local Permissions = require("./Permissions")
local Registry = require("./Registry")
local Settings = require("./Settings")
local StandIn = require("./StandIn")
local Steps = require("@Shared/Automation/Steps")
local Targets = require("./Targets")
local Types = require("@Shared/Types")
local Undo = require("@Features/Undo/Server/Undo")

type Segment = Types.Segment
type Result = Types.CommandResult

local Dispatcher = {}

--- Marks errors raised by context:Fail, whose text is meant for the user.
type Failure = { KeystoneFailure: string, IsFree: boolean, IsNothing: boolean? }

--- Weak, because nobody says when a stand-in is no longer needed.
local lastUsed: { [Player]: { [string]: number } } = setmetatable({}, { __mode = "k" }) :: any

local contextMethods = {}

function contextMethods.Fail(_self: any, reason: string, isFree: boolean?): never
	error({ KeystoneFailure = reason, IsFree = isFree == true } :: any)
end

function contextMethods.Nothing(_self: any, reason: string): never
	error({ KeystoneFailure = reason, IsFree = false, IsNothing = true } :: any)
end

function contextMethods.Reply(self: any, text: string, kind: Types.MessageKind?)
	if not StandIn.Is(self.Executor) then
		Network.Toast(self.Executor, text, kind)
	end
end

local function createContext(
	executor: Player,
	typed: { [number]: string },
	entry: Log.Entry?,
	fromChat: boolean,
	step: Undo.Step
): Registry.Context
	return {
		Executor = executor,
		FromChat = fromChat,
		Typed = typed,
		Entry = entry,
		Step = step,
		Fail = contextMethods.Fail,
		Nothing = contextMethods.Nothing,
		Reply = contextMethods.Reply,
	} :: any
end

--- Parses every argument of a segment. Returns the values, notes and what they were read from, or
--- nil and the problem.
local function parseArguments(
	executor: Player,
	command: Registry.Command,
	text: string,
	segment: Segment
): ({ any }?, string?, { [number]: string })
	local values: { any } = {}
	local typed: { [number]: string } = {}
	local notes = {}
	local tokens = segment.Tokens
	local usage = Parser.Usage(command.Name, command.Args)

	for index, spec in command.Args do
		local tokenIndex = index + 1
		local token = tokens[tokenIndex]
		local raw: string? = nil
		if token then
			raw = if spec.Type == "text" then Parser.Rest(text, segment, tokenIndex) else token.Value
		end
		if raw == nil or raw == "" then
			raw = spec.Default
		end
		if raw == nil then
			if not spec.Optional then
				return nil, `{spec.Name} is missing. Usage: {usage}`, typed
			end
			values[index] = nil
			continue
		end

		local argType = Arguments.Get(spec.Type) :: Arguments.ArgType
		local ok, value, note = argType.Parse(executor, raw, spec)
		if not ok then
			return nil, value or `{spec.Name} is not valid. Usage: {usage}`, typed
		end
		values[index] = value
		typed[index] = raw
		if note then
			table.insert(notes, note)
		end
	end

	local last = command.Args[#command.Args]
	local takesRest = last ~= nil and (last.Type == "text" or Parser.TakesAll(command.Args))
	if not takesRest and #tokens - 1 > #command.Args then
		return nil, `That's more than {command.Name} takes. Usage: {usage}`, typed
	end

	return values, if #notes > 0 then table.concat(notes, " ") else nil, typed
end

--- Seconds left before the player can use a command again, or 0.
local function cooldownLeft(player: Player, command: Registry.Command): number
	local used = lastUsed[player] and lastUsed[player][command.Name]
	return if used then math.max(0, command.Cooldown - (os.clock() - used)) else 0
end

--- Entry is what the log already has about it, for commands with code. What it changes is noted in step, for undoing, and
--- isPart says that something else than somebody's line runs it. The second result says that it only failed because there
--- was nothing to do, and the third is what the command wants the log to say.
local function runSegment(
	executor: Player,
	text: string,
	segment: Segment,
	entry: Log.Entry?,
	fromChat: boolean,
	step: Undo.Step,
	isPart: boolean
): (Result, boolean, string?)
	local nameToken = segment.Tokens[1]
	local command = Registry.Find(nameToken.Value)
	-- The same answer for both cases, so that hidden commands can't be discovered. It is looked up each time, since it
	-- can be turned off meanwhile.
	local function isAllowed(): boolean
		return command ~= nil
			and Registry.Find(nameToken.Value) == command
			and Permissions.Has(executor, command.Permission)
	end
	local function deny(): Result
		local available = Registry.GetAvailable(Permissions.GetRole(executor))
		return { Ok = false, Message = Commands.Unknown(available, nameToken.Value) }
	end
	if not command or not isAllowed() then
		return deny(), false, nil
	end

	local parsed, values, extra, typed = pcall(parseArguments, executor, command, text, segment)
	if not parsed then
		warn(`[Keystone] Reading arguments for {command.Name} failed: {values}`)
		return { Command = command.Name, Ok = false, Message = "Something went wrong while reading that." },
			false,
			nil
	end
	if not values then
		return { Command = command.Name, Ok = false, Message = extra },
			extra ~= nil and Targets.IsNobody(extra),
			nil
	end

	-- Looking up users yields, and roles can change in the meantime.
	if executor.Parent ~= Players or not isAllowed() then
		return deny(), false, nil
	end

	-- Checked and started without yielding in between, so requests sent together can't share a turn.
	local wait = cooldownLeft(executor, command)
	if wait > 0 then
		return {
			Command = command.Name,
			Ok = false,
			Message = `Wait {math.ceil(wait)}s to use {command.Name} again.`,
		},
			false,
			nil
	end
	if command.Cooldown > 0 then
		lastUsed[executor] = lastUsed[executor] or {}
		lastUsed[executor][command.Name] = os.clock()
	end

	local context = createContext(executor, typed, entry, fromChat, step)
	-- Neither of them yields, so the command still starts on what was checked above.
	local record = Undo.Begin(step, command, executor, values, isPart)
	local ok, outcome = pcall(command.Run, context, table.unpack(values, 1, #command.Args))
	Undo.End(record, ok)
	if ok then
		local message: string? = outcome
		if extra then
			message = if message then `{message} {extra}` else extra
		end
		return { Command = command.Name, Ok = true, Message = message, Runs = context.Runs },
			false,
			context.Note
	end

	if type(outcome) == "table" and (outcome :: any).KeystoneFailure then
		if (outcome :: any).IsFree and lastUsed[executor] then
			lastUsed[executor][command.Name] = nil
		end
		return {
			Command = command.Name,
			Ok = false,
			Message = (outcome :: any).KeystoneFailure,
			Runs = context.Runs,
		},
			(outcome :: any).IsNothing == true,
			context.Note
	end
	warn(`[Keystone] {command.Name} failed: {tostring(outcome)}`)
	return {
		Command = command.Name,
		Ok = false,
		Message = `Something went wrong while running {command.Name}.`,
	},
		false,
		nil
end

--- Characters of the code or the steps in a segment, or 0 when its command doesn't take any.
local function lengthOfRest(segment: Segment): number
	local args = Registry.FindArgs(segment.Tokens[1].Value)
	if not args or not Parser.TakesAll(args) or #segment.Tokens <= #args then
		return 0
	end
	return #segment.Tokens[#segment.Tokens].Value
end

--- Characters of code that someone may send, or 0. Everyone else is answered as if there was no such thing.
local function codeLengthFor(executor: Player): number
	local isOn = Code.IsOn() and Permissions.Has(executor, "developer.code")
	return if isOn then Settings.CodeExecution.MaxCodeLength else 0
end

--- Characters of steps that someone may send, or 0, in the same way.
local function stepsLengthFor(executor: Player): number
	local role = Permissions.GetRole(executor)
	for _, command in Registry.GetAvailable(role) do
		if Parser.TakesAll(command.Args) and not command.HasCode then
			return Steps.MAX_TOTAL
		end
	end
	return 0
end

--- Notes a command before it runs, if it has code: that could keep the end from being reached. Nil for others.
local function logFirst(executor: Player, text: string, segment: Segment): Log.Entry?
	local command = Registry.Find(segment.Tokens[1].Value)
	if not command or not command.HasCode or not Permissions.Has(executor, command.Permission) then
		return nil
	end
	return Log.Add("commands", executor, text, true, {
		Command = command.Name,
		Code = { Length = lengthOfRest(segment), Level = Permissions.GetRole(executor).Level },
	})
end

--- Checks and runs a line of input for a player. Yields. Stops at the first failed command.
function Dispatcher.Execute(executor: Player, input: unknown, fromChat: boolean?): { Result }
	if type(input) ~= "string" then
		return { { Ok = false, Message = "That is not a command." } }
	end
	local block = Network.GetBlock(executor)
	if block then
		return { { Ok = false, Message = block } }
	end
	local maxLength = Settings.Limits.MaxInputLength
	local isLong = #input > maxLength
	if isLong then
		Permissions.AwaitRole(executor)
		local maxCode = codeLengthFor(executor)
		if #input > maxLength + math.max(maxCode, stepsLengthFor(executor)) then
			local message = if maxCode > 0
				then `Code can't be longer than {maxCode} characters.`
				else "That command is too long."
			return { { Ok = false, Message = message } }
		end
	end
	if not utf8.len(input) or string.find(input, "[\0-\8\11-\31\127]") then
		return { { Ok = false, Message = "That command contains characters that can't be used." } }
	end

	Permissions.AwaitRole(executor)

	local segments = {}
	local restLength = 0
	local takesCode = false
	for _, segment in Parser.Parse(input, Settings.Interface.Prefix, Registry.FindArgs) do
		if #segment.Tokens > 0 then
			table.insert(segments, segment)
			restLength = lengthOfRest(segment)
			takesCode = Parser.TakesCode(Registry.FindArgs(segment.Tokens[1].Value))
		end
	end
	local mostRest = if takesCode then codeLengthFor(executor) else Steps.MAX_TOTAL
	if isLong and (#input - restLength > maxLength or restLength > mostRest) then
		return { { Ok = false, Message = "That command is too long." } }
	end
	if #segments == 0 then
		return { { Ok = false, Message = "Type a command first." } }
	end
	if #segments > Settings.Limits.MaxChain then
		return { { Ok = false, Message = `You can join at most {Settings.Limits.MaxChain} commands.` } }
	end

	-- A command can take away the role that allowed it, or the player can leave meanwhile.
	local isStaff = Permissions.GetRole(executor) ~= Permissions.GetDefaultRole()
	local results: { Result } = {}
	-- One line is one step, however many commands are in it.
	local step = Undo.Open(executor)
	for _, segment in segments do
		local first, last = segment.Tokens[1], segment.Tokens[#segment.Tokens]
		local text = string.sub(input, first.Start, last.Finish)
		local entry = logFirst(executor, text, segment)
		local result, _, note = runSegment(executor, input, segment, entry, fromChat == true, step, false)
		table.insert(results, result)
		if entry then
			entry.Ok = result.Ok
		elseif not Registry.IsDiscreet(first.Value) then
			-- A note about somebody isn't for everyone who reads the log, also with a typo in the name of the command.
			local shown = if Registry.IsDiscreetTypo(first.Value) then first.Value else text
			entry = Log.Add("commands", executor, shown, result.Ok, {
				Command = result.Command,
				IsMinor = result.Command == nil or not isStaff,
				Note = note,
			})
		end
		if entry and result.Ok then
			Undo.NoteEntry(step, entry.Id)
		end
		if not result.Ok then
			break
		end
	end
	-- The button goes with the last answer that something was done.
	local id = Undo.Close(step, executor)
	for index = #results, 1, -1 do
		if results[index].Ok then
			results[index].Undo = id
			break
		end
	end
	return results
end

--- Why somebody can't use a command right now, as a sentence, or nil when they can.
function Dispatcher.WhyNot(executor: Player, name: string): string?
	local command = Registry.Find(name)
	if command and Permissions.Has(executor, command.Permission) then
		return nil
	end
	return `There is no command "{name}" you can use.`
end

--- Checks and runs one step, which has to be a single command, and logs it for whoever it runs for. Note says what ran
--- it, and undo is what it is undone with. The second result says that it only failed because there was nothing to do.
--- Yields.
function Dispatcher.RunStep(
	executor: Player,
	step: string,
	fromChat: boolean,
	note: string,
	undo: Undo.Step
): (Result, boolean)
	local segment = Parser.Parse(step, "")[1]
	local result, isNothing = runSegment(executor, step, segment, nil, fromChat, undo, true)
	local entry = Log.Add("commands", executor, step, result.Ok, {
		Command = result.Command,
		IsMinor = Permissions.GetRole(executor) == Permissions.GetDefaultRole(),
		Note = note,
	})
	if result.Ok then
		Undo.NoteEntry(undo, entry.Id)
	end
	return result, isNothing
end

--- Forgets a player's cooldowns when they leave.
function Dispatcher.Start()
	Players.PlayerRemoving:Connect(function(player)
		lastUsed[player] = nil
	end)
end

return Dispatcher
