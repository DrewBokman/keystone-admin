--!strict
--[[
	Commands that run code, and the ones for saved scripts and limits. They only exist when
	Config.CodeExecution is on. docs/CODE.md explains them.

	Every button of the panel's Code page and of the editor in Dex sends one of these.
]]

local Server = script.Parent.Parent
local Code = require(Server.Code)
if not Code.IsOn() then
	return {}
end

local Arguments = require(Server.Arguments)
local CodeLimits = require(Server.Parent.Shared.CodeLimits)
local Devices = require(Server.Code.Devices)
local Filter = require(Server.Filter)
local Network = require(Server.Network)
local Registry = require(Server.Registry)
local Rights = require(Server.Code.Rights)
local Runs = require(Server.Code.Runs)
local Scripts = require(Server.Code.Scripts)
local Settings = require(Server.Settings)
local Targets = require(Server.Targets)
local Types = require(Server.Parent.Shared.Types)
require(Server.Code.Queries)
require(Server.Code.DexEditor)

type Context = Registry.Context
type Limits = CodeLimits.Limits
--- Where the command runscript was told to run something.
type Place = { Where: Rights.Where, Players: { Player } }

--- Seconds that a command waits for code to finish before it answers that it is running.
local WAIT = { server = 1, client = 2 }
--- Lines and characters of output in the answer to a command. The page shows all of it.
local MAX_ANSWER_LINES = 6
local MAX_ANSWER_LENGTH = 300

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
	Parse = function(_, text)
		local found, problem = Scripts.Find(text)
		return found ~= nil, found or problem
	end,
	List = function()
		local names = {}
		for _, entry in Scripts.GetAll() do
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

--- The output of a run in a few lines, for a message.
local function summarize(run: Runs.Run): string?
	local texts = {}
	local length = 0
	for index, line in run.Lines do
		if index > MAX_ANSWER_LINES or length > MAX_ANSWER_LENGTH then
			table.insert(texts, `... Open the Code page for the rest.`)
			break
		end
		local text = if line.Line then `Line {line.Line}: {line.Text}` else line.Text
		if #text > MAX_ANSWER_LENGTH then
			text = `{string.sub(text, 1, MAX_ANSWER_LENGTH)}...`
		end
		length += #text
		table.insert(texts, text)
	end
	return if #texts > 0 then table.concat(texts, "\n") else nil
end

--- Starts code in a place and answers with what comes of it. Never returns when it fails.
local function start(context: Context, place: Place, source: string, limits: Limits?, name: string?): string
	local runs: { Runs.Run } = {}
	context.Runs = {}
	local function add(target: Player?)
		local run, problem, line = Runs.Start(context.Executor, {
			Source = source,
			Where = place.Where,
			Target = target,
			Limits = limits,
			Script = name,
		})
		if not run then
			context:Fail(if line then `Line {line}: {problem}` else problem :: string)
		end
		table.insert(runs, run :: Runs.Run)
		table.insert(context.Runs :: { number }, (run :: Runs.Run).Id)
	end
	if place.Where == "server" then
		add(nil)
	else
		for _, target in place.Players do
			add(target)
		end
	end

	if #runs > 1 then
		return `Sent to {#runs} players, as #{runs[1].Id} to #{runs[#runs].Id}. The Code page shows what comes back.`
	end
	local run = runs[1]
	Runs.Await(run, WAIT[place.Where])
	local output = summarize(run)
	local from = if run.Target and run.Target ~= context.Executor
		then `From {run.Target.Name}'s device: `
		else ""
	if run.State == "failed" then
		context:Fail(`{from}{output or run.Reason or "It failed."}`)
	elseif run.State == "stopped" then
		context:Fail(`Stopped: {run.Reason}`)
	elseif run.State == "finished" then
		return `{from}{output or "Done."}`
	end
	local doing = if run.State == "connected" then "Done, and still connected" else "Running"
	return `{doing} as #{run.Id}. Stop it with stopcode {run.Id}.{if output then `\n{from}{output}` else ""}`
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

--- Checks a text that everyone who may run code gets to see. Yields.
local function filter(context: Context, text: string)
	local filtered = if text == "" then text else Filter.ForBroadcast(context.Executor, text)
	if not filtered then
		context:Fail("It could not be checked by the text filter. Try again in a moment.")
	elseif filtered ~= text then
		context:Fail("The text filter does not allow that. Choose other words.")
	end
end

local function readName(context: Context, text: string): string
	local name, problem = Scripts.CheckName(text)
	if not name then
		context:Fail(problem :: string)
	end
	filter(context, name :: string)
	return name :: string
end

local NAME: Types.ArgSpec =
	{ Name = "name", Type = "string", Description = "A new name", MaxLength = Scripts.MAX_NAME }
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
			{ Name = "id", Type = "string", Description = 'A number such as 12, or "all"', Optional = true },
		},
		Run = function(context: Context, text: string?)
			local executor = context.Executor
			local reason = `Stopped by {executor.Name}.`
			local id = tonumber(if text then string.gsub(text, "^#", "") else nil)
			if text and text ~= "" and string.lower(text) ~= "all" then
				if not id then
					context:Fail(`"{text}" is not the number of a run.`)
				end
				local run = findRun(context, id :: number)
				Runs.Stop(run, reason)
				return if run.Over
					then `Stopped #{run.Id}.`
					else `Asked {run.TargetName}'s device to stop #{run.Id}.`
			end
			local count = 0
			for _, run in Runs.GetFor(executor) do
				if not run.Over and (text or run.Starter == executor) then
					Runs.Stop(run, reason)
					count += 1
				end
			end
			if count == 0 then
				context:Fail(if text then "Nothing is running." else "Nothing you started is running.")
			end
			return if count == 1 then "Stopped what was running." else `Stopped {count} runs.`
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
		Run = function(context: Context, id: number)
			local run = findRun(context, id)
			-- What isn't mentioned stays as it is for this run, not as in the defaults.
			local limits, problem = CodeLimits.Parse(context.Typed[2], run.Limits)
			if not limits then
				context:Fail(problem :: string)
			end
			-- The number of a preset that can't change is no reason to complain.
			if not string.find(context.Typed[2], "every=", 1, true) then
				(limits :: Limits).CheckEvery = run.Limits.CheckEvery
			end
			local note = Runs.SetLimits(run, limits :: Limits)
			local text = `#{id} now has the limits {CodeLimits.Format(run.Limits)}.`
			return if note then `{text} {note}` else text
		end,
	},
}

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
		Args = { CODE },
		Run = function(context: Context, source: string)
			return start(context, { Where = "server", Players = {} }, source)
		end,
	})
	add({
		Name = "runwith",
		Category = "Developer",
		Permission = Rights.RUN,
		Description = "Runs code on the server with limits of its own.",
		Args = { LIMITS, CODE },
		Run = function(context: Context, limits: Limits, source: string)
			return start(context, { Where = "server", Players = {} }, source, limits)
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
		Args = { TARGETS, CODE },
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
		Args = { LIMITS, { Name = "players", Type = "players" }, CODE },
		Run = function(context: Context, limits: Limits, players: { Player }, source: string)
			return start(context, { Where = "client", Players = players }, source, limits)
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
	Description = "Runs a saved script where it is meant to run, or in another place.",
	Args = {
		SCRIPT,
		{ Name = "where", Type = "codeplace", Description = '"server", or players', Optional = true },
	},
	Run = function(context: Context, saved: Scripts.Script, place: Place?)
		if not Rights.MayRead(context.Executor) then
			context:Fail("You can't run code.")
		end
		local target: Place = place
			or {
				Where = saved.Where,
				Players = if saved.Where == "client" then { context.Executor } else {},
			}
		return start(context, target, saved.Source, saved.Limits, saved.Name)
	end,
})
add({
	Name = "savescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Saves code as a new script, for everyone who may run code.",
	Args = { NAME, CODE },
	Run = function(context: Context, text: string, source: string)
		local name = readName(context, text)
		check(context, Scripts.Add(context.Executor, name, source))
		return `Saved {name}.`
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
			Min = 1,
		},
		CODE,
	},
	Run = function(context: Context, saved: Scripts.Script, revision: number, source: string)
		check(context, Scripts.SetSource(context.Executor, saved.Name, revision, source))
		return `Saved {saved.Name}.`
	end,
})
add({
	Name = "renamescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Gives a saved script another name.",
	Args = { SCRIPT, NAME },
	Run = function(context: Context, saved: Scripts.Script, text: string)
		local name = readName(context, text)
		check(context, Scripts.Rename(context.Executor, saved.Name, name))
		return `{saved.Name} is now called {name}.`
	end,
})
add({
	Name = "copyscript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Saves a copy of a script under another name.",
	Args = { SCRIPT, NAME },
	Run = function(context: Context, saved: Scripts.Script, text: string)
		local name = readName(context, text)
		check(context, Scripts.Add(context.Executor, name, saved.Source, saved))
		return `Copied {saved.Name} to {name}.`
	end,
})
add({
	Name = "describescript",
	Category = "Developer",
	Permission = Rights.RUN,
	Description = "Says what a saved script does. Without a text it removes that.",
	Args = {
		SCRIPT,
		{ Name = "text", Type = "text", Optional = true, MaxLength = Scripts.MAX_DESCRIPTION },
	},
	Run = function(context: Context, saved: Scripts.Script, text: string?)
		filter(context, text or "")
		check(context, Scripts.Set(context.Executor, saved.Name, { Description = text or "" }))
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
	Run = function(context: Context, saved: Scripts.Script, where: string)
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
	Run = function(context: Context, saved: Scripts.Script, limits: Limits?)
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
	Run = function(context: Context, saved: Scripts.Script)
		check(context, Scripts.Remove(saved.Name))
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
	Run = function(_, limits: Limits?)
		if not limits then
			return `Code starts with {CodeLimits.Format(Runs.GetDefaults())}.`
		end
		local clamped = CodeLimits.Clamp(limits, Settings.CodeExecution.Maximum)
		Runs.SetDefaults(clamped)
		local text = `Code now starts with {CodeLimits.Format(clamped)}`
		if not Scripts.SaveDefaults(clamped) then
			return `{text}, but only in this server: it could not be saved.`
		end
		return `{text}.`
	end,
})

Devices.Start()
Runs.Watch()
Scripts.Start(Runs.SetDefaults)

return definitions
