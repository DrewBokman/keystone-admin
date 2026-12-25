--!strict
--[[
	Custom commands and scheduled events. The panel's Automation page writes these lines, so what it does is checked and
	logged like everything else. Steps are the last argument and written as in Shared/Automation/Steps.
]]

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Checks = require(Server.Automation.Checks)
local CustomCommands = require(Server.Automation.CustomCommands)
local Events = require(Server.Automation.Events)
local Network = require(Server.Network)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Sequence = require(Server.Automation.Sequence)
local Settings = require(Server.Settings)
local Steps = require(Server.Parent.Shared.Automation.Steps)
local Store = require(Server.Store)
local Types = require(Server.Parent.Shared.Types)
local When = require(Server.Parent.Shared.Automation.When)

type Context = Registry.Context

--- What stands for something that isn't saved yet, in the place of its name.
local NEW = "new"

local STEPS: Types.ArgSpec =
	{ Name = "steps", Type = "steps", Description = "Commands joined by &&, with pauses such as wait 5" }
local REVISION: Types.ArgSpec = {
	Name = "revision",
	Type = "integer",
	Description = "Which version was changed, from the Automation page. 0 for a new one",
	Min = 0,
	Max = 2 ^ 53,
}
local COMMAND: Types.ArgSpec =
	{ Name = "command", Type = "string", Description = "Name of a custom command", MaxLength = 30 }
local EVENT: Types.ArgSpec =
	{ Name = "event", Type = "string", Description = "Name or number of an event", MaxLength = 40 }

-- Everything up to the end of the line. What is in it is checked by whoever uses it.
Arguments.Define("steps", {
	Parse = function(_, text)
		if #text > Steps.MAX_TOTAL then
			return false, `That's too long. All steps together can have {Steps.MAX_TOTAL} characters.`
		end
		return true, text
	end,
})

--- Stops the command unless something worked.
local function check(context: Context, ok: boolean, problem: string?)
	if not ok then
		context:Fail(problem or "It didn't work. Try again in a moment.")
	end
end

local function split(text: string): { string }
	return Steps.Split(text, Settings.Interface.Prefix)
end

--- Opens a tab of the Automation page.
local function open(name: string, tab: string, permission: string, description: string): Registry.Definition
	return {
		Name = name,
		Category = "Automation",
		Description = description,
		Permission = permission,
		Undo = "nothing",
		Run = function(context: Context)
			Network.Push(context.Executor, "open", { Page = "automation", Tab = tab })
			return nil
		end,
	}
end

local function requireEvent(context: Context, text: string): Events.Event
	local event, problem = Events.Find(text)
	if not event then
		context:Fail(problem :: string)
	end
	return event :: Events.Event
end

--[[
	Query "customcommands"

	Returns:
		Commands      sorted by name, each with Name, Description, Steps, ByName, At, Revision, Off (why it doesn't work
		              here, or nil) and Asks (the command in it that asks first, or nil)
		Usable        names of the commands that the player can put into steps
		Max           how many there can be
		IsLoaded      whether they have been read. Until then there seem to be none.
		IsPersistent  whether they outlive this server
]]
Queries.Define("customcommands", {
	Permission = CustomCommands.PERMISSION,
	Read = function(player)
		return {
			Commands = CustomCommands.Describe(player),
			Usable = Checks.GetUsable(player, false),
			Max = CustomCommands.MAX,
			IsLoaded = CustomCommands.IsLoaded(),
			IsPersistent = Store.IsPersistent(),
		}
	end,
})

--[[
	Query "events"

	Returns:
		Events        sorted by name, each with Id, Name, When (see Shared/Automation/When, in UTC), Steps, Unasked,
		              IsPaused, PausedHere (why it is paused in this server), Next (Unix time or nil), Last (At, Ok and
		              Text of the last time here), IsRunning, ByName, At, Revision and Asks
		Usable        names of the commands that the player can put into them
		Now           Unix time of the server
		Max, IsLoaded, IsPersistent   as above
]]
Queries.Define("events", {
	Permission = Events.PERMISSION,
	Read = function(player)
		return {
			Events = Events.Describe(),
			Usable = Checks.GetUsable(player, true),
			Now = os.time(),
			Max = Events.MAX,
			IsLoaded = Events.IsLoaded(),
			IsPersistent = Store.IsPersistent(),
		}
	end,
})

return {
	open(
		"customcommands",
		"commands",
		CustomCommands.PERMISSION,
		"Opens the page where you make commands out of others, without code."
	),
	{
		Name = "savecommand",
		Category = "Automation",
		Description = "Saves a custom command. The Automation page writes this for you.",
		Permission = CustomCommands.PERMISSION,
		Args = {
			{
				Name = "command",
				Type = "string",
				Description = `The one to change, or "{NEW}"`,
				MaxLength = 30,
			},
			REVISION,
			{ Name = "name", Type = "string", Description = "What it is called from now on", MaxLength = 30 },
			{
				Name = "description",
				Type = "string",
				Description = 'What it does, in quotes. "-" for none',
				MaxLength = CustomCommands.MAX_DESCRIPTION,
			},
			STEPS,
		},
		Undo = { "CustomCommands" },
		Run = function(
			context: Context,
			old: string,
			revision: number,
			name: string,
			description: string,
			steps: string
		)
			local isNew = string.lower(old) == NEW
			check(
				context,
				CustomCommands.Save(
					context.Executor,
					if isNew then nil else string.lower(old),
					revision,
					name,
					if description == "-" then "" else description,
					split(steps)
				)
			)
			return if isNew
				then `Saved. You can use {string.lower(name)} like any other command now.`
				else `Saved {string.lower(name)}.`
		end,
	},
	{
		Name = "deletecommand",
		Category = "Automation",
		Description = "Deletes a custom command in every server of this place. restorecommand brings it back.",
		Permission = CustomCommands.PERMISSION,
		Args = { COMMAND },
		Undo = { "CustomCommands" },
		Run = function(context: Context, name: string)
			local custom, problem = CustomCommands.Find(name)
			if not custom then
				context:Fail(problem :: string)
			end
			local found = custom :: CustomCommands.Custom
			check(context, CustomCommands.Remove(found.Name))
			return `Deleted {found.Name}.`
		end,
	},
	{
		Name = "restorecommand",
		Category = "Automation",
		Description = "Brings back a custom command that was deleted in this server.",
		Permission = CustomCommands.PERMISSION,
		Args = { COMMAND },
		Undo = { "CustomCommands" },
		Run = function(context: Context, name: string)
			check(context, CustomCommands.Restore(context.Executor, string.lower(name)))
			return `{string.lower(name)} is back.`
		end,
	},
	{
		Name = "testcommand",
		Category = "Automation",
		Description = "Runs steps once without saving them. Placeholders stand for you and for examples.",
		Permission = CustomCommands.PERMISSION,
		Args = { STEPS },
		Undo = "steps",
		Run = function(context: Context, steps: string)
			return CustomCommands.Try(context, split(steps))
		end,
	},
	{
		Name = "stopcustom",
		Category = "Custom",
		Description = "Ends the custom commands you started that are still running.",
		Undo = { Never = "Use the command again to start it anew." },
		Run = function(context: Context)
			local running = Sequence.GetFor(context.Executor)
			local names: { string } = {}
			for _, sequence in running do
				table.insert(names, sequence.Request.Name)
				Sequence.Stop(sequence, "Stopped.")
			end
			if #names == 0 then
				context:Fail("You have no custom command running.")
			end
			return `Stopped {table.concat(names, ", ")}. What it did so far stays.`
		end,
	},
	open(
		"events",
		"events",
		Events.PERMISSION,
		"Opens the page with what this place does by itself, such as fireworks every hour."
	),
	{
		Name = "saveevent",
		Category = "Automation",
		Description = "Saves a scheduled event, which runs with your rights. The Automation page writes this for you.",
		Permission = Events.PERMISSION,
		Args = {
			{ Name = "event", Type = "string", Description = `Its number, or "{NEW}"`, MaxLength = 30 },
			REVISION,
			{ Name = "name", Type = "string", Description = "What it is called from now on", MaxLength = 40 },
			{
				Name = "when",
				Type = "string",
				Description = 'In quotes and UTC: "every 60", "at 18:30 mon,fri" or "after 10"',
				MaxLength = 60,
			},
			{
				Name = "unasked",
				Type = "boolean",
				Description = "Whether commands that ask first may run without asking",
			},
			STEPS,
		},
		Undo = { "Events" },
		Run = function(
			context: Context,
			id: string,
			revision: number,
			name: string,
			when: string,
			unasked: boolean,
			steps: string
		)
			local old = if string.lower(id) == NEW then nil else id
			check(context, Events.Save(context.Executor, old, revision, name, when, unasked, split(steps)))
			local described = When.Describe((When.Parse(when)) :: When.When)
			return `Saved {name}. {described}{if string.sub(when, 1, 2) == "at" then " UTC" else ""}.`
		end,
	},
	{
		Name = "pauseevent",
		Category = "Automation",
		Description = "Keeps a scheduled event from running, in every server of this place, until resumeevent.",
		Permission = Events.PERMISSION,
		Args = { EVENT },
		Undo = { "Events" },
		Run = function(context: Context, name: string)
			local event = requireEvent(context, name)
			if event.IsPaused then
				context:Fail(`{event.Name} is paused already.`)
			end
			check(context, Events.SetPaused(event, true))
			return `Paused {event.Name}.`
		end,
	},
	{
		Name = "resumeevent",
		Category = "Automation",
		Description = "Lets a paused event go on.",
		Permission = Events.PERMISSION,
		Args = { EVENT },
		Undo = { "Events" },
		Run = function(context: Context, name: string)
			local event = requireEvent(context, name)
			check(context, Events.SetPaused(event, false))
			return `{event.Name} goes on.`
		end,
	},
	{
		Name = "runevent",
		Category = "Automation",
		Description = "Runs a scheduled event right now, in this server. Its schedule stays as it is.",
		Permission = Events.PERMISSION,
		Args = { EVENT },
		Undo = { Never = "It is a step of whoever saved it. They find it in the log." },
		Run = function(context: Context, name: string)
			local event = requireEvent(context, name)
			local ok, text = Events.RunNow(context.Executor, event)
			check(context, ok, text)
			return `{event.Name}: {text or "done."}`
		end,
	},
	{
		Name = "deleteevent",
		Category = "Automation",
		Description = "Deletes a scheduled event in every server of this place. restoreevent brings it back.",
		Permission = Events.PERMISSION,
		Args = { EVENT },
		Undo = { "Events" },
		Run = function(context: Context, name: string)
			local event = requireEvent(context, name)
			check(context, Events.Remove(event))
			return `Deleted {event.Name}. Its number was {event.Id}.`
		end,
	},
	{
		Name = "restoreevent",
		Category = "Automation",
		Description = "Brings back a scheduled event that was deleted in this server.",
		Permission = Events.PERMISSION,
		Args = {
			{
				Name = "number",
				Type = "string",
				Description = "The number deleteevent told you",
				MaxLength = 10,
			},
		},
		Undo = { "Events" },
		Run = function(context: Context, id: string)
			local ok, problem, name = Events.Restore(id)
			check(context, ok, problem)
			return `{name} is back.`
		end,
	},
} :: { Registry.Definition }
