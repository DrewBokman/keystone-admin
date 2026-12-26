--!strict
--[[
	Commands that run code, and the ones for saved scripts and limits. They only exist when
	Config.CodeExecution is on, and while nobody turned that off in the game. docs/CODE.md explains them.

	Every button of the panel's Code page and of the editor in Dex sends one of these.
]]

local Code = require("./Code")
if not Code.IsAvailable() then
	return {}
end

local Arguments = require("@Server/Arguments")
local CodeLimits = require("@Shared/CodeLimits")
local Cut = require("@Shared/Cut")
local Devices = require("@Features/Code/Server/Code/Devices")
local Filter = require("@Server/Filter")
local Network = require("@Server/Network")
local Registry = require("@Server/Registry")
local Rights = require("@Features/Code/Server/Code/Rights")
local Runs = require("@Features/Code/Server/Code/Runs")
local Scripts = require("@Features/Code/Server/Code/Scripts")
local Settings = require("@Server/Settings")
local Store = require("@Server/Store")
local Targets = require("@Server/Targets")
local Types = require("@Shared/Types")
require("@Features/Code/Server/Code/Queries")
require("@Features/Code/Server/Code/DexEditor")

type Context = Registry.Context
type Limits = CodeLimits.Limits
--- Where the command runscript was told to run something.
type Place = { Where: Rights.Where, Players: { Player } }

--- Seconds that a command waits for code to finish before it answers that it is running.
local WAIT = { server = 1, client = 2 }
--- Lines and characters of output in the answer to a command. The page shows all of it.
local MAX_ANSWER_LINES = 6
local MAX_ANSWER_LENGTH = 300
local MORE = "... Open the Code page for the rest."

-- ---------------------------------------------------------------- Arguments

Arguments.Define("code", {
	Parse = function(_, text)
		if #text > Settings.CodeExecution.MaxCodeLength then
			return false, `Code can't be longer than {Settings.CodeExecution.MaxCodeLength} characters.`
		end
		return true, text
	end,
})

local PRESETS = {}
for _, preset in CodeLimits.Presets do
	table.insert(PRESETS, preset.Id)
end
--- Gives limits. What isn't mentioned is taken from the defaults.
Arguments.Define("codelimits", {
	Parse = function(_, text)
		local limits, problem = CodeLimits.Parse(text, Runs.GetDefaults())
		return limits ~= nil, limits or problem
	end,
	List = function()
		return PRESETS
	end,
})

Arguments.Define("script", {
	Parse = function(executor, text)
		local found, problem = Scripts.Find(executor, text)
		return found ~= nil, found or problem
	end,
	List = function(player)
		local names = {}
		for _, entry in Scripts.GetAll(player) do
			table.insert(names, entry.Name)
		end
		return names
	end,
})

Arguments.Define("codeplace", {
	Parse = function(executor, text)
		if string.lower(text) == "server" then
			return true, { Where = "server", Players = {} } :: Place
		end
		local resolution, problem = Targets.Resolve(executor, text, "manage")
		if not resolution then
			return false, problem
		end
		return true, { Where = "client", Players = resolution.Players } :: Place
	end,
	List = function()
		return { "server", "me", "all", "others" }
	end,
})

-- ---------------------------------------------------------------- Running

--- The output of a run in a few lines, for a message. An error comes first and the result always, since
--- they matter more than what was printed before them.
local function summarize(run: Runs.Run): string?
	local first, rest, last = {}, {}, {}
	for _, line in run.Lines do
		if line.Text == "" then
			continue
		end
		local text = if line.Line then `Line {line.Line}: {line.Text}` else line.Text
		local isCut = #text > MAX_ANSWER_LENGTH
		text = if isCut then `{Cut(text, MAX_ANSWER_LENGTH)}...` else text
		local isError = line.Kind == "error" and run.State == "failed"
		table.insert(if isError then first elseif line.Kind == "result" then last else rest, text)
	end
	local texts = {}
	local length = 0
	local isShortened = false
	local function add(lines: { string }, most: number)
		for index, text in lines do
			if index > most or length > MAX_ANSWER_LENGTH then
				isShortened = true
				break
			end
			length += #text
			table.insert(texts, text)
		end
	end
	add(first, MAX_ANSWER_LINES)
	add(rest, MAX_ANSWER_LINES - math.min(#last, MAX_ANSWER_LINES - 1))
	if isShortened and #last > 0 then
		table.insert(texts, "...")
	end
	length = 0
	add(last, MAX_ANSWER_LINES)
	if isShortened then
		table.insert(texts, MORE)
	end
	return if #texts > 0 then table.concat(texts, "\n") else nil
end

--- Marks text that a device sent. Every line of it, or one could pass for a message of Keystone.
local function quote(run: Runs.Run, executor: Player, text: string): string
	if not run.Target or run.Target == executor then
		return text
	elseif not string.find(text, "\n", 1, true) then
		return `From {run.TargetName}'s device: {text}`
	end
	return `From {run.TargetName}'s device:\n> {string.gsub(text, "\n", "\n> ")}`
end

type Options = {
	Limits: Limits?,
	--- Name of the saved script.
	Script: string?,
	--- Done once it is certain that the code can start.
	Before: (() -> ())?,
}

--- Starts code in a place and answers with what comes of it. Never returns when it fails.
local function start(context: Context, place: Place, source: string, given: Options?): string
	local executor = context.Executor
	local options: Options = given or {}
	context.Runs = {}
	local runs, problem, line = Runs.Start(executor, {
		Source = source,
		Where = place.Where,
		Targets = if place.Where == "client" then place.Players else nil,
		Limits = options.Limits,
		Script = options.Script,
		Entry = context.Entry,
		Before = options.Before,
	})
	if not runs then
		context:Fail(if line then `Line {line}: {problem}` else problem :: string)
	end
	local started = runs :: { Runs.Run }
	for _, run in started do
		table.insert(context.Runs :: { number }, run.Id)
	end

	if #started > 1 then
		return `Sent to {#started} players, as #{started[1].Id} to #{started[#started].Id}. `
			.. "The Code page shows what comes back."
	end
	local run = started[1]
	Runs.Await(run, WAIT[place.Where])
	local output = summarize(run)
	local isOther = run.Target ~= nil and run.Target ~= executor
	if run.State == "failed" then
		local text = output or run.Reason or "It failed without a message."
		context:Fail(if run.Heard then quote(run, executor, text) else text)
	elseif run.State == "stopped" then
		local where = if isOther then ` on {run.TargetName}'s device` else ""
		context:Fail(`Stopped{where}: {run.Reason or "it doesn't say why."}`)
	elseif run.State == "finished" then
		return quote(run, executor, output or "Done.")
	elseif run.Target and not run.Heard then
		return `Sent to {if isOther then `{run.TargetName}'s` else "your"} device as #{run.Id}. It hasn't answered yet.`
	end
	local doing = if run.State == "connected" then "Done, and still connected" else "Running"
	return `{doing} as #{run.Id}. Stop it with stopcode {run.Id}.`
		.. (if output then `\n{quote(run, executor, output)}` else "")
end

--- Finds what a stop or limit command is about.
local function findRun(context: Context, id: number): Runs.Run
	local run = Runs.Find(id)
	-- The same answer for both, so that nobody learns what those above them do.
	if not run or not Runs.MaySee(context.Executor, run) then
		context:Fail(`Nothing that you can see runs as #{id}.`)
	elseif run.Over then
		context:Fail(`#{id} has already ended.`)
	end
	return run :: Runs.Run
end

-- ---------------------------------------------------------------- Saved scripts

local function check(context: Context, ok: boolean, problem: string?)
	if not ok then
		context:Fail(problem or "That didn't work.")
	end
end

--- Every change of saved scripts goes through this first. Config.Commands can give the commands to others,
--- but not the right.
local function needWriter(context: Context)
	local misuse = Runs.FindMisuse(context.Executor, Rights.RUN)
	if misuse then
		context:Fail(misuse)
	elseif not Rights.MayWrite(context.Executor) then
		context:Fail("You can't change saved scripts.")
	end
end

--- What to add to an answer about saving where nothing outlives the server.
local function forHowLong(): string
	return if Store.IsPersistent()
		then ""
		else " It is only kept until this server ends, because it has no DataStores."
end

--- Checks a text that everyone who may run code gets to see, and saves something with it. Takes one a
--- minute, unless saving fails. Yields.
local function submit(context: Context, text: string, save: () -> (boolean, string?))
	local filtered, problem = Filter.Submit(context.Executor, text)
	if not filtered then
		context:Fail(problem :: string)
	end
	local ok = false
	if filtered == text then
		ok, problem = save()
	else
		problem = "The text filter does not allow that. Choose other words."
	end
	if not ok then
		Filter.TakeBack(context.Executor)
		context:Fail(problem or "That didn't work.")
	end
end

local function readName(context: Context, text: string): string
	local name, problem = Scripts.CheckName(text)
	if not name then
		context:Fail(problem :: string)
	end
	return name :: string
end

local NAME: Types.ArgSpec =
	{ Name = "name", Type = "string", Description = "A new name", MaxLength = CodeLimits.MAX_NAME }
local SCRIPT: Types.ArgSpec = { Name = "script", Type = "script", Description = "A saved script" }
local CODE: Types.ArgSpec = { Name = "code", Type = "code", Description = "Luau code, exactly as typed" }
local LIMITS: Types.ArgSpec = {
	Name = "limits",
	Type = "codelimits",
	Description = "quick, normal, long or none, and changes such as normal,timeout=60",
}

local definitions: { Registry.Definition } = {
	{
		Name = "code",
		Aliases = { "coderuns" },
		Category = "Developer",
		Permission = Rights.SEE,
		Description = "Shows the code that is running, and lets you write some.",
		Undo = "nothing",
		Run = function(context: Context)
			Network.Push(context.Executor, "open", { Page = "code", Tab = "runs" })
			return nil
		end,
	},
	{
		Name = "stopcode",
		Category = "Developer",
		Permission = Rights.SEE,
		Description = "Stops code: one run by its number, all, or what you started when left out.",
		Args = {
			{
				Name = "id",
				Type = "string",
				Description = 'A number such as 12, several such as 12,13, or "all"',
				Optional = true,
			},
		},
		Undo = { Never = "Run it again if you need it." },
		Run = function(context: Context, text: string?)
			local executor = context.Executor
			local reason = `Stopped by {executor.Name}.`
			local wanted: { Runs.Run } = {}
			if text and text ~= "" and string.lower(text) ~= "all" then
				local ids: { number } = {}
				for _, part in string.split(text, ",") do
					local id = tonumber(string.match(part, "^%s*#?(%d+)%s*$"))
					if not id then
						context:Fail(`"{part}" is not the number of a run.`)
					end
					table.insert(ids, id :: number)
				end
				if #ids == 1 then
					local run = findRun(context, ids[1])
					local hadFinished = run.State == "finished"
					Runs.Stop(run, reason)
					if hadFinished then
						return `#{run.Id} had already finished. Whatever it left connected is stopped too.`
					end
					return if run.Over
						then `Stopped #{run.Id}.`
						else `Asked {run.TargetName}'s device to stop #{run.Id}.`
				end
				for _, id in ids do
					local run = Runs.Find(id)
					if run and Runs.MaySee(executor, run) and not run.Over then
						table.insert(wanted, run)
					end
				end
			else
				for _, run in Runs.GetFor(executor) do
					if not run.Over and (text or run.Starter == executor) then
						table.insert(wanted, run)
					end
				end
			end
			local stopped, asked = 0, 0
			for _, run in wanted do
				local counts = Runs.GoesOn(run)
				Runs.Stop(run, reason)
				stopped += if counts and run.Over then 1 else 0
				asked += if counts and not run.Over then 1 else 0
			end
			if stopped + asked == 0 and #wanted > 0 then
				return "All of it had already finished. Whatever it left connected is stopped too."
			elseif stopped + asked == 0 then
				context:Fail(if text then "Nothing is running." else "Nothing you started is running.")
			end
			local parts = {}
			if stopped > 0 then
				table.insert(parts, `Stopped {stopped} {if stopped == 1 then "run" else "runs"}.`)
			end
			if asked > 0 then
				table.insert(parts, `Asked {asked} {if asked == 1 then "device" else "devices"} to stop.`)
			end
			return table.concat(parts, " ")
		end,
	},
	{
		Name = "restartcode",
		Category = "Developer",
		Permission = Rights.SEE,
		RunsCode = true,
		Description = "Stops code and starts it again as you, with other limits if you give some.",
		Args = {
			{ Name = "id", Type = "integer", Description = "The number of the run", Min = 1 },
			{ Name = "limits", Type = "codelimits", Description = LIMITS.Description, Optional = true },
		},
		Undo = { Never = "Nobody knows what code has changed." },
		Run = function(context: Context, id: number, limits: Limits?)
			local run = Runs.Find(id)
			if not run or not Runs.MaySee(context.Executor, run) then
				context:Fail(`Nothing that you can see runs as #{id}.`)
			end
			local old = run :: Runs.Run
			return start(
				context,
				{
					Where = old.Where,
					Players = if old.Target then { old.Target } else {},
				},
				old.Source,
				{
					Limits = limits or old.Limits,
					Script = old.Script,
					-- Not before it is certain that the new one can start.
					Before = function()
						Runs.Stop(old, `Restarted by {context.Executor.Name}.`)
					end,
				}
			)
		end,
	},
	{
		Name = "limitcode",
		Category = "Developer",
		Permission = Rights.SEE,
		Description = "Changes the limits of code that is running.",
		Args = {
			{ Name = "id", Type = "integer", Description = "The number of the run", Min = 1 },
			LIMITS,
		},
		Undo = { Never = "Use limitcode again with other limits." },
		Run = function(context: Context, id: number)
			local run = findRun(context, id)
			-- What isn't mentioned stays as it is for this run, not as in the defaults.
			local typed = string.lower(context.Typed[2])
			local limits, problem = CodeLimits.Parse(typed, run.Limits)
			if not limits then
				context:Fail(problem :: string)
			end
			-- Presets have their own CheckEvery, which can't change now. Only someone who typed it is told.
			if not string.find(typed, "every=", 1, true) then
				(limits :: Limits).CheckEvery = run.Limits.CheckEvery
			end
			local note = Runs.SetLimits(run, limits :: Limits)
			local text = `#{id} now has the limits {CodeLimits.Format(run.Limits)}.`
			return if note then `{text} {note}` else text
		end,
	},
}

local function isServerOn(): boolean
	return Code.IsOn() and Settings.CodeExecution.Server
end

local function isDevicesOn(): boolean
	return Code.IsOn() and Settings.CodeExecution.Clients
end

local function add(definition: Registry.Definition)
	table.insert(definitions, definition)
end

if Settings.CodeExecution.Server then
	add({
		Name = "run",
		Aliases = { "s", "script" },
		Category = "Developer",
		Permission = Rights.RUN,
		Description = "Runs code on the server. It can do anything there.",
		IsOn = isServerOn,
		Args = { CODE },
		Undo = { Never = "Nobody knows what code has changed." },
		Run = function(context: Context, source: string)
			return start(context, { Where = "server", Players = {} }, source)
		end,
	})
	add({
		Name = "runwith",
		Category = "Developer",
		Permission = Rights.RUN,
		Description = "Runs code on the server with limits of its own.",
		IsOn = isServerOn,
		Args = { LIMITS, CODE },
		Undo = { Never = "Nobody knows what code has changed." },
		Run = function(context: Context, limits: Limits, source: string)
			return start(context, { Where = "server", Players = {} }, source, { Limits = limits })
		end,
	})
end

if Settings.CodeExecution.Clients then
	local TARGETS: Types.ArgSpec = {
		Name = "players",
		Type = "players",
		Description = "On whose devices. Put @ in front of a name that could be code",
		Default = "me",
	}
	add({
		Name = "runclient",
		Aliases = { "cs", "ls" },
		Category = "Developer",
		Permission = Rights.RUN_CLIENT,
		AsksForGroups = true,
		Description = "Runs code on your device, or on those of players below you.",
		IsOn = isDevicesOn,
		Args = { TARGETS, CODE },
		Undo = { Never = "Nobody knows what code has changed." },
		Run = function(context: Context, players: { Player }, source: string)
			return start(context, { Where = "client", Players = players }, source)
		end,
	})
	add({
		Name = "runclientwith",
		Category = "Developer",
		Permission = Rights.RUN_CLIENT,
		AsksForGroups = true,
		Description = "Runs code on devices with limits of its own.",
		IsOn = isDevicesOn,
		Args = { LIMITS, { Name = "players", Type = "players" }, CODE },
		Undo = { Never = "Nobody knows what code has changed." },
		Run = function(context: Context, limits: Limits, players: { Player }, source: string)
			return start(context, { Where = "client", Players = players }, source, { Limits = limits })
		end,
	})
end

add({
	Name = "scripts",
	Category = "Developer",
	Permission = Rights.SEE,
	Description = "Shows the saved scripts.",
	Args = {
		{ Name = "search", Type = "text", Optional = true, MaxLength = 100 },
	},
	Undo = "nothing",
	Run = function(context: Context, search: string?)
		Network.Push(context.Executor, "open", { Page = "code", Tab = "scripts", Search = search })
		return nil
	end,
})
add({
	Name = "runscript",
	Aliases = { "rs" },
	Category = "Developer",
	-- What it needs depends on the script and the place. start checks that.
	Permission = Rights.SEE,
	RunsCode = true,
	Description = "Runs a saved script where it is meant to run, or in another place.",
	Args = {
		SCRIPT,
		{ Name = "where", Type = "codeplace", Description = '"server", or players', Optional = true },
		{
			Name = "revision",
			Type = "integer",
			Description = "Only if it still has this revision, which is the one you have read",
			Min = 0,
			Optional = true,
		},
	},
	Undo = { Never = "Nobody knows what code has changed." },
	Run = function(context: Context, saved: Scripts.Script, place: Place?, revision: number?)
		if revision and revision ~= saved.Revision then
			context:Fail(`{saved.Name} was changed since you opened it. Look at it again before you run it.`)
		end
		local target: Place = place
			or {
				Where = saved.Where,
				Players = if saved.Where == "client" then { context.Executor } else {},
			}
		return start(context, target, saved.Source, { Limits = saved.Limits, Script = saved.Name })
	end,
})
add({
	Name = "savescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Saves code as a new script, for everyone who may run code.",
	Args = { NAME, CODE },
	Undo = { Never = "Use delscript to delete it." },
	Run = function(context: Context, text: string, source: string)
		needWriter(context)
		local name = readName(context, text)
		submit(context, name, function()
			return Scripts.Add(context.Executor, name, source)
		end)
		return `Saved {name}.{forHowLong()}`
	end,
})
add({
	Name = "updatescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Replaces the code of a saved script, unless someone else changed it since.",
	Args = {
		SCRIPT,
		{
			Name = "revision",
			Type = "integer",
			Description = "The revision that your code is based on. The Code page shows it",
			Min = 0,
		},
		CODE,
	},
	Undo = { Never = "Its older versions can't be brought back." },
	Run = function(context: Context, saved: Scripts.Script, revision: number, source: string)
		needWriter(context)
		check(context, Scripts.SetSource(context.Executor, saved.Name, revision, source))
		return `Saved {saved.Name}.{forHowLong()}`
	end,
})
add({
	Name = "renamescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Gives a saved script another name.",
	Args = { SCRIPT, NAME },
	Undo = { Never = "Use renamescript again." },
	Run = function(context: Context, saved: Scripts.Script, text: string)
		needWriter(context)
		local name = readName(context, text)
		submit(context, name, function()
			return Scripts.Rename(context.Executor, saved.Name, name)
		end)
		return `{saved.Name} is now called {name}.`
	end,
})
add({
	Name = "copyscript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Saves a copy of a script under another name.",
	Args = { SCRIPT, NAME },
	Undo = { Never = "Use delscript to delete it." },
	Run = function(context: Context, saved: Scripts.Script, text: string)
		needWriter(context)
		local name = readName(context, text)
		local function save(): (boolean, string?)
			return Scripts.Add(context.Executor, name, saved.Source, saved)
		end
		-- The name that the page gives to a copy, such as "Lamp 2", has nothing typed in it.
		if string.match(name, "^(.+) %d%d?$") == saved.Name then
			check(context, save())
		else
			submit(context, name, save)
		end
		return `Copied {saved.Name} to {name}.{forHowLong()}`
	end,
})
add({
	Name = "describescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Says what a saved script does. Without a text it removes that.",
	Args = {
		SCRIPT,
		{ Name = "text", Type = "text", Optional = true, MaxLength = CodeLimits.MAX_DESCRIPTION },
	},
	Undo = { Never = "Use describescript again." },
	Run = function(context: Context, saved: Scripts.Script, text: string?)
		needWriter(context)
		local description = text or ""
		local function save(): (boolean, string?)
			return Scripts.Set(context.Executor, saved.Name, { Description = description })
		end
		if description == "" then
			check(context, save())
		else
			submit(context, description, save)
		end
		return if text then `Described {saved.Name}.` else `Removed what {saved.Name} said about itself.`
	end,
})
add({
	Name = "placescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Sets where a saved script runs unless told otherwise.",
	Args = {
		SCRIPT,
		{ Name = "where", Type = "option", Options = { "server", "client" } },
	},
	Undo = { Never = "Use placescript again." },
	Run = function(context: Context, saved: Scripts.Script, where: string)
		needWriter(context)
		check(context, Scripts.Set(context.Executor, saved.Name, { Where = where }))
		return `{saved.Name} now runs on {if where == "server" then "the server" else "devices"}.`
	end,
})
add({
	Name = "limitscript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Sets the limits of a saved script. Without any it has the defaults again.",
	Args = {
		SCRIPT,
		{ Name = "limits", Type = "codelimits", Description = LIMITS.Description, Optional = true },
	},
	Undo = { Never = "Use the command again with other limits." },
	Run = function(context: Context, saved: Scripts.Script, limits: Limits?)
		needWriter(context)
		if limits then
			check(context, Scripts.Set(context.Executor, saved.Name, { Limits = limits }))
			return `{saved.Name} now runs with {CodeLimits.Format(limits)}.`
		end
		check(context, Scripts.ClearLimits(context.Executor, saved.Name))
		return `{saved.Name} now runs with the default limits.`
	end,
})
add({
	Name = "delscript",
	Aliases = { "deletescript" },
	Category = "Developer",
	Permission = Rights.RUN,
	Dangerous = true,
	Description = "Deletes a saved script for everyone. This can't be undone.",
	Args = { SCRIPT },
	Undo = { Never = "What was deleted is gone for good." },
	Run = function(context: Context, saved: Scripts.Script)
		needWriter(context)
		check(context, Scripts.Remove(context.Executor, saved.Name))
		return `Deleted {saved.Name}.`
	end,
})
add({
	Name = "codelimits",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Shows the limits that code starts with, or sets them for every server.",
	Args = {
		{ Name = "limits", Type = "codelimits", Description = LIMITS.Description, Optional = true },
	},
	Undo = { Never = "Use the command again with other limits." },
	Run = function(context: Context, limits: Limits?)
		if not limits then
			return `Code starts with {CodeLimits.Format(Runs.GetDefaults())}.`
		end
		needWriter(context)
		local clamped = CodeLimits.Clamp(limits, Settings.CodeExecution.Maximum)
		Runs.SetDefaults(clamped)
		local text = `Code now starts with {CodeLimits.Format(clamped)}`
		if not Scripts.SaveDefaults(context.Executor, clamped) then
			return `{text}, but only in this server: it could not be saved.`
		end
		return `{text}.`
	end,
})

add({
	Name = "forgetauthor",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Removes someone's user ID from the saved scripts, for a request to erase their data.",
	Args = {
		{ Name = "userid", Type = "integer", Description = "Their user ID, as in the request", Min = 1 },
	},
	Undo = { Never = "What was erased is gone for good." },
	Run = function(context: Context, userId: number)
		needWriter(context)
		local ok, count = Scripts.Forget(userId)
		if not ok then
			context:Fail(count :: string)
		end
		return if count == 0
			then "They are not named in any saved script."
			else `Removed them from {count} saved {if count == 1 then "script" else "scripts"}.`
	end,
})

for _, definition in definitions do
	definition.IsOn = definition.IsOn or Code.IsOn
end
Code.Changed:Connect(Registry.Update)

Devices.Start()
Runs.Watch()
Scripts.Start(Runs.SetDefaults)

return definitions
