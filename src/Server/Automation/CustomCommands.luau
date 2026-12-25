--!strict
--[[
	Commands that people put together in the panel out of others, such as "bossfight" for night, storm and music.

	They are saved for a place and are commands like any other: in the command bar, in chat, in help and on the Commands
	page, with their placeholders as arguments. Who may use one goes by the permission "custom.<name>".

	One never gives more rights. Before the first step, whoever runs it has to be allowed to use every step, or nothing
	runs. Each step is then checked and logged like a command they typed. See Checks for what can be saved.
]]

local Server = script.Parent.Parent
local Keystone = Server.Parent
local Checks = require(script.Parent.Checks)
local Dispatcher = require(Server.Dispatcher)
local Duration = require(Keystone.Shared.Duration)
local Filter = require(Server.Filter)
local Names = require(Server.Names)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Sequence = require(script.Parent.Sequence)
local Settings = require(Server.Settings)
local Shelf = require(script.Parent.Shelf)
local StandIn = require(Server.StandIn)
local Steps = require(Keystone.Shared.Automation.Steps)

type Context = Registry.Context

export type Custom = {
	Name: string,
	--- What its author wrote about it, or "".
	Description: string,
	Steps: { string },
	By: number,
	At: number,
	--- Goes up with each change.
	Revision: number,
}

local CustomCommands = {}

CustomCommands.MAX = 50
CustomCommands.MAX_DESCRIPTION = 120
local MIN_NAME, MAX_NAME = 2, 20

--- Names that would be confusing or mean something else already.
local RESERVED: { [string]: boolean } = { [Steps.WAIT] = true, new = true }

local shelf: Shelf.Shelf<Custom>
--- Descriptions that the text filter let through in this server.
local isShown: { [string]: boolean } = {}
--- Of each custom command, the registered definition, to tell whether another command took its name.
local definitions: { [string]: Registry.Definition } = {}

local function readSteps(value: any): { string }?
	if type(value) ~= "table" or #value == 0 or #value > Steps.MAX_COMMANDS * 2 then
		return nil
	end
	local steps: { string } = {}
	for index, step in value do
		if type(step) ~= "string" or #step > Steps.MAX_LENGTH or not string.find(step, "%S") then
			return nil
		end
		steps[index] = step
	end
	return steps
end
CustomCommands.ReadSteps = readSteps

local function read(entry: any, key: string): Custom?
	local steps = readSteps(entry.Steps)
	if not steps or not string.match(key, "^%l[%l%d_]*$") then
		return nil
	end
	return {
		Name = key,
		Description = if type(entry.Description) == "string" then entry.Description else "",
		Steps = steps,
		By = Names.ReadId(entry.By),
		At = tonumber(entry.At) or 0,
		Revision = tonumber(entry.Revision) or 1,
	}
end

--- What fills in the placeholders for one run, by name. Players who left meanwhile are gone from it.
local function readValues(
	args: { any },
	typed: { [number]: string },
	values: { [number]: any }
): { [string]: any }
	local known: { [string]: any } = {}
	for index, spec in args do
		local value = values[index]
		known[spec.Name] = if typeof(value) == "Instance"
			then { value }
			elseif type(value) == "table" then value
			else { Text = typed[index] or "" }
	end
	return known
end

--- Fills in a step with what is known now. Returns nil and a reason when everyone it is for has left.
local function fill(step: string, known: { [string]: any }): (string?, string?)
	local values: { [string]: Steps.Value } = {}
	for _, placeholder in Steps.GetPlaceholders({ step }) do
		local value = known[placeholder.Name]
		if not value then
			continue
		elseif value.Text then
			values[placeholder.Name] = { Word = value.Text, Shown = value.Text }
			continue
		end
		local words: { string }, shown: { string } = {}, {}
		for _, player in value :: { Player } do
			if player.Parent then
				table.insert(words, `@{player.Name}`)
				table.insert(shown, player.DisplayName)
			end
		end
		if #words == 0 then
			return nil, "Everyone it was for has left."
		end
		values[placeholder.Name] = {
			Word = table.concat(words, ","),
			Shown = if #shown > 3 then `{#shown} players` else table.concat(shown, ", "),
		}
	end
	return Steps.Fill(step, Registry.FindArgs, values), nil
end

--- Stops a command when whoever runs it may not use all steps. Says which.
local function requireAll(context: Context, name: string, steps: { string })
	local missing: { string } = {}
	for _, own in Steps.GetNames(steps) do
		local command = Registry.Find(own)
		if Dispatcher.WhyNot(context.Executor, own) then
			table.insert(missing, own)
		elseif command then
			local reason = Checks.WhyNotStep(command, false)
			if reason then
				context:Fail(`{reason} Nothing was run.`)
			end
		end
	end
	if #missing > 0 then
		context:Fail(`{name} needs {Steps.List(missing)}, which you can't use here. Nothing was run.`, true)
	end
end

--- Whoever wrote a custom command may have named somebody they couldn't act on, for others to do it without knowing.
--- So steps that name people also need the rights of the author, unless that is who runs it. Yields.
local function makeAuthorCheck(context: Context, name: string, by: number): (step: string) -> string?
	local author: Player? = nil
	return function(step)
		local command = Registry.Find(Steps.GetName(step))
		if not command or by == context.Executor.UserId or not Checks.HasNamed(step, command) then
			return nil
		end
		if author == nil then
			local role = if by == 0 then Permissions.GetDefaultRole() else (Permissions.ResolveUser(by))
			author = StandIn.New(by, Names.Of({ by })[by], role)
		end
		local who = Checks.FindOutOfReach(author :: Player, step, command)
		return if who
			then `{(author :: Player).Name} wrote {name} and can't do that to {who}. Change it and save it yourself to allow that.`
			else nil
	end
end

--- Runs steps for whoever runs a command, written by the user with the given ID. Returns what to answer.
local function start(
	context: Context,
	name: string,
	steps: { string },
	known: { [string]: any },
	by: number
): string?
	requireAll(context, name, steps)
	local executor = context.Executor
	local whyNot = makeAuthorCheck(context, name, by)
	for _, step in steps do
		local reason = if Steps.GetWait(step) then nil else whyNot(step)
		if reason then
			context:Fail(`{Steps.GetName(step)}: {reason} Nothing was run.`, true)
		end
	end
	if Sequence.Find(executor, name) then
		context:Fail(`{name} is still running. Wait until it is over, or use stopcustom.`, true)
	end
	local request: Sequence.Request = {
		Name = name,
		Note = `Step of {name}`,
		Executor = executor,
		FromChat = context.FromChat,
		Steps = steps,
		Undo = context.Step,
		Prepare = function(step)
			-- Somebody else can have the name after a pause.
			local reason = whyNot(step)
			if reason then
				return nil, reason
			end
			return fill(step, known)
		end,
	}
	request.OnEnd = function(outcome: Sequence.Outcome)
		if not outcome.Ok and not outcome.WasStopped and Sequence.CanTell(request) then
			Network.Toast(executor, outcome.Message or `{name} ended early.`, "error", name)
		end
	end
	local sequence, problem = Sequence.Start(request)
	if not sequence then
		context:Fail(problem :: string, true)
	end
	local outcome = (sequence :: Sequence.Sequence).Outcome
	if not outcome then
		return `Started {name}. It takes {Duration.Format(Steps.GetSeconds(steps))}, and stopcustom ends it early.`
	elseif not outcome.Ok then
		context:Fail(outcome.Message or `{name} was stopped.`)
	end
	return outcome.Message or `Ran {name}: {Steps.Describe(steps)}.`
end

--- The command that a custom one becomes.
local function define(custom: Custom): Registry.Definition
	local steps = custom.Steps
	local args = Steps.GetArgs(steps, Registry.FindArgs)
	local risk, asksForGroups = Checks.FindRisk(steps)
	local description = if custom.Description ~= "" and isShown[custom.Description]
		then custom.Description
		else `Runs {Steps.Describe(steps)}.`
	return {
		Name = custom.Name,
		Category = Checks.CUSTOM,
		Description = description,
		Args = args,
		Dangerous = risk ~= nil,
		AsksForGroups = asksForGroups,
		IsCustom = true,
		Runs = Steps.GetNames(steps),
		Undo = "steps",
		Run = function(context: Context, ...: any): string?
			return start(context, custom.Name, steps, readValues(args, context.Typed, { ... }), custom.By)
		end,
	}
end

local isApplying = false

--- Turns what is saved into commands.
local function apply()
	isApplying = true
	definitions = {}
	local list: { Registry.Definition } = {}
	for name, custom in shelf.Get() do
		local ok, definition = pcall(define, custom)
		if ok then
			definitions[name] = definition
			table.insert(list, definition)
		else
			warn(`[Keystone] The custom command {name} can't be used: {definition}`)
		end
	end
	table.sort(list, function(a: Registry.Definition, b: Registry.Definition)
		return a.Name < b.Name
	end)
	Registry.SetCustom(list)
	isApplying = false
end

--- Checks descriptions that this server hasn't checked yet, in the name of somebody who is here. Until then commands
--- say what they run instead. Yields.
local function checkDescriptions(reader: Player)
	local waiting: { string } = {}
	for _, custom in shelf.Get() do
		if custom.Description ~= "" and isShown[custom.Description] == nil then
			table.insert(waiting, custom.Description)
		end
	end
	if #waiting == 0 then
		return
	end
	local shown = Filter.Saved(reader, waiting)
	local hasNew = false
	for _, text in waiting do
		if shown[text] ~= nil then
			isShown[text] = shown[text] == text
			hasNew = hasNew or isShown[text]
		end
	end
	if hasNew then
		apply()
	end
end

shelf = Shelf.New({
	Name = "customcommands",
	Read = read,
	OnChanged = apply,
	State = "CustomCommands",
	Noun = "that custom command",
}) :: any

--- Every custom command by its name.
function CustomCommands.Get(): { [string]: Custom }
	return shelf.Get()
end

CustomCommands.IsLoaded = shelf.IsLoaded
CustomCommands.Erase = shelf.Erase

--- The steps of a custom command, or nil when there is none that can be used.
function CustomCommands.GetSteps(name: string): { string }?
	local custom = shelf.Get()[string.lower(name)]
	return if custom and CustomCommands.WhyOff(custom.Name) == nil then custom.Steps else nil
end

--- Why a custom command doesn't work here, or nil when it does.
function CustomCommands.WhyOff(name: string): string?
	local command = Registry.Find(name)
	if command and command.Definition == definitions[name] then
		return nil
	elseif command or Registry.IsTaken(name) then
		return "Another command has this name now. Save it under another one."
	elseif not definitions[name] then
		return "It can't be read any more. Open it and save it again."
	end
	return "It is turned off on the Settings page."
end

--- Checks a new name. Returns it in lower case, or nil and the reason.
function CustomCommands.CheckName(text: string): (string?, string?)
	local prefix = Settings.Interface.Prefix
	local name = string.lower(string.match(text, "^%s*(.-)%s*$") :: string)
	if prefix ~= "" and string.sub(name, 1, #prefix) == prefix then
		name = string.sub(name, #prefix + 1)
	end
	if name == "" then
		return nil, "Give the command a name."
	elseif not string.match(name, "^%l[%l%d_]*$") then
		return nil, "A name is one word: letters, digits and _, beginning with a letter."
	elseif #name < MIN_NAME or #name > MAX_NAME then
		return nil, `A name has {MIN_NAME} to {MAX_NAME} characters.`
	elseif RESERVED[name] or Registry.IsTaken(name) then
		return nil, `There already is a command called {name}. Choose another name.`
	end
	return name, nil
end

local function gone(name: string): string
	return `There is no custom command called "{name}" any more.`
end

--- Finds one by its name, or returns nil and a sentence.
function CustomCommands.Find(text: string): (Custom?, string?)
	local custom = shelf.Get()[string.lower(text)]
	if custom then
		return custom, nil
	elseif not shelf.IsLoaded() then
		return nil, "The custom commands haven't loaded yet. Try again in a moment."
	end
	return nil, `There is no custom command called "{text}".`
end

--- Saves a new custom command, or a change of the one called `old`, if it still has the revision that the change is based
--- on. Everything about the author is checked here, also the text. Yields.
function CustomCommands.Save(
	author: Player,
	old: string?,
	revision: number,
	newName: string,
	description: string,
	steps: { string }
): (boolean, string?)
	local name, problem = CustomCommands.CheckName(newName)
	if not name then
		return false, problem
	end
	description = string.match(description, "^%s*(.-)%s*$") :: string
	if (utf8.len(description) or math.huge) > CustomCommands.MAX_DESCRIPTION then
		return false, `A description can be at most {CustomCommands.MAX_DESCRIPTION} characters long.`
	end
	local wrong, position = Checks.Steps(author, steps, false)
	if wrong then
		return false, if position then `Step {position}: {wrong}` else wrong
	end

	local rude = Checks.WhyNotText(author, steps)
	if rude then
		return false, rude
	end

	local before = if old then shelf.Get()[old] else nil
	if name ~= old then
		-- A single word of a name is what logs show, not a message, so it doesn't take the minute.
		local shown, reason = Filter.ForBroadcast(author, name)
		if not shown then
			return false, reason
		elseif shown ~= name then
			return false, "Roblox's text filter doesn't allow this name. Choose another one."
		end
	end
	if description ~= "" and not (before and before.Description == description) then
		local shown, reason = Filter.Submit(author, description)
		if not shown then
			return false, `{reason} It works right away without a new description.`
		elseif shown ~= description then
			Filter.TakeBack(author)
			return false, "Roblox's text filter doesn't allow this description. Change it, or leave it out."
		end
		isShown[description] = true
	end
	-- Checking and filtering took a while.
	if author.Parent == nil or not Permissions.Has(author, CustomCommands.PERMISSION) then
		return false, "You can't change custom commands."
	end

	return shelf.Change(function(list: Shelf.List): string?
		local entry = Shelf.Find(list, old)
		if old and not entry then
			return `{gone(old)} Copy the steps you want to keep.`
		elseif entry and (tonumber(entry.Revision) or 1) ~= revision then
			return `{old} was changed by someone else since you opened it. Open it again to see their version.`
		elseif name ~= old and Shelf.Find(list, name) then
			return `There already is a custom command called {name}. Choose another name.`
		end
		if not entry then
			local count = 0
			for _ in list do
				count += 1
			end
			if count >= CustomCommands.MAX then
				return `There can be at most {CustomCommands.MAX} custom commands. Delete one first.`
			end
		end
		if old and name ~= old then
			list[old] = nil
		end
		list[name] = {
			Description = description,
			Steps = steps,
			By = author.UserId,
			At = os.time(),
			-- A new number for a new one, for when somebody still has an older one with this name open.
			Revision = if entry then revision + 1 else os.time(),
		}
		return nil
	end)
end

--- Deletes one. Yields.
function CustomCommands.Remove(name: string): (boolean, string?)
	return shelf.Remove(name, gone(name))
end

--- Brings back one that was deleted in this server. Whoever does that saves it, so it has to be theirs to save. Yields.
function CustomCommands.Restore(author: Player, name: string): (boolean, string?)
	local entry = shelf.GetRemoved(name)
	if not entry then
		return false, `"{name}" wasn't deleted in this server, so it can't be brought back.`
	end
	local custom = read(entry, name) :: Custom
	local wrong, position = Checks.Steps(author, custom.Steps, false)
	if wrong then
		return false, if position then `Step {position}: {wrong}` else wrong
	end
	local ok, problem = shelf.Change(function(list: Shelf.List): string?
		if list[name] then
			return `There already is a new custom command called {name}.`
		end
		list[name] = entry
		return nil
	end)
	if ok then
		shelf.ForgetRemoved(name)
	end
	return ok, problem
end

--- Runs steps that may not be saved yet, for whoever runs a command, with examples in the place of placeholders.
function CustomCommands.Try(context: Context, steps: { string }): string?
	local executor = context.Executor
	local wrong, position = Checks.Steps(executor, steps, false)
	if wrong then
		context:Fail(if position then `Step {position}: {wrong}` else wrong, true)
	end
	local known: { [string]: any } = {}
	for _, placeholder in Steps.GetPlaceholders(steps) do
		local kind = Steps.KINDS[placeholder.Kind]
		known[placeholder.Name] = if kind.Example == "me" then { executor } else { Text = kind.Example }
	end
	return start(context, "test", steps, known, executor.UserId)
end

--- Permission to make and change them.
CustomCommands.PERMISSION = "automation.commands"

--- Query "customcommands": see Client/Stores/Automation for what is in it.
function CustomCommands.Describe(reader: Player): any
	checkDescriptions(reader)
	local ids: { number } = {}
	for _, custom in shelf.Get() do
		table.insert(ids, custom.By)
	end
	local names = Names.Of(ids)
	local list = {}
	for name, custom in shelf.Get() :: { [string]: Custom } do
		local isHidden = custom.Description ~= "" and not isShown[custom.Description]
		table.insert(list, {
			Name = name,
			Description = if isHidden then "" else custom.Description,
			Steps = custom.Steps,
			ByName = names[custom.By],
			At = custom.At,
			Revision = custom.Revision,
			Off = CustomCommands.WhyOff(name),
			Asks = (Checks.FindRisk(custom.Steps)),
		})
	end
	table.sort(list, function(a: any, b: any)
		return a.Name < b.Name
	end)
	return list
end

--- Loads them. Called once all other commands are there.
function CustomCommands.Start()
	shelf.Start()
	-- What the steps take, or whether they ask first, goes by other commands.
	Registry.Changed:Connect(function()
		if not isApplying and next(shelf.Get()) then
			isApplying = true
			task.defer(apply)
		end
	end)
	Permissions.RoleChanged:Connect(function(player, role)
		if role.Level > 0 and player.Parent then
			checkDescriptions(player)
		end
	end)
end

return CustomCommands
