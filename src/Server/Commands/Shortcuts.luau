--!strict
--- Lines that people keep for themselves: pinned to the top of the command bar, or on a key.

local Server = script.Parent.Parent
local Network = require(Server.Network)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Shortcuts = require(Server.Automation.Shortcuts)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context

local PERMISSION = "shortcuts.use"

local LINE: Types.ArgSpec =
	{ Name = "line", Type = "steps", Description = "The commands to keep, as you would type them" }
local KEY: Types.ArgSpec = {
	Name = "key",
	Type = "string",
	Description = "Such as K, F6 or Ctrl+Shift+K",
	MaxLength = 40,
}

local function position(name: string, description: string): Types.ArgSpec
	return { Name = name, Type = "integer", Description = description, Min = 1, Max = Shortcuts.MAX_PINS }
end

--- Stops the command unless something worked.
local function check(context: Context, ok: boolean, problem: string?)
	if not ok then
		context:Fail(problem or "It didn't work. Try again in a moment.")
	end
end

--[[
	Query "shortcuts": what the player keeps. The push with the same name has the same and comes when it changed.

	Returns Pins ({ string }) and Keys ({ Key, Line } each), or neither when they can't be loaded right now.
]]
Queries.Define("shortcuts", {
	Permission = PERMISSION,
	Read = function(player)
		return Shortcuts.Get(player) or {}
	end,
})

local function define(definition: any): Registry.Definition
	definition.Category = "Shortcuts"
	definition.Permission = PERMISSION
	return definition
end

return {
	define({
		Name = "shortcuts",
		Description = "Opens the page with your pinned lines and your keys.",
		Undo = "nothing",
		Run = function(context: Context)
			Network.Push(context.Executor, "open", { Page = "automation", Tab = "shortcuts" })
			return nil
		end,
	}),
	define({
		Name = "pin",
		Description = "Keeps a line at the top of your command bar, where one press runs it.",
		Args = { LINE },
		Undo = { "Shortcuts" },
		Run = function(context: Context, line: string)
			check(context, Shortcuts.Pin(context.Executor, line))
			return "Pinned. It is there first when your command bar is empty."
		end,
	}),
	define({
		Name = "unpin",
		Description = "Takes a line from the top of your command bar.",
		Args = { position("number", "Which one, counted from the top") },
		Undo = { "Shortcuts" },
		Run = function(context: Context, number: number)
			local ok, problem, line = Shortcuts.Unpin(context.Executor, number)
			check(context, ok, problem)
			return `Unpinned "{line}".`
		end,
	}),
	define({
		Name = "movepin",
		Description = "Moves a pinned line up or down.",
		Args = { position("from", "Which one, counted from the top"), position("to", "Where it should be") },
		Undo = { "Shortcuts" },
		Run = function(context: Context, from: number, to: number)
			check(context, Shortcuts.Move(context.Executor, from, to))
			return nil
		end,
	}),
	define({
		Name = "bindkey",
		Description = "Lets a key on your keyboard run a line. Commands that ask first still do.",
		Args = { KEY, LINE },
		Undo = { "Shortcuts" },
		Run = function(context: Context, key: string, line: string)
			local ok, problem, name = Shortcuts.Bind(context.Executor, key, line)
			check(context, ok, problem)
			return `{name} runs it now.`
		end,
	}),
	define({
		Name = "unbindkey",
		Description = "Frees a key that runs a line.",
		Args = { KEY },
		Undo = { "Shortcuts" },
		Run = function(context: Context, key: string)
			local ok, problem, old = Shortcuts.Unbind(context.Executor, key)
			check(context, ok, problem)
			local freed = old :: Shortcuts.Key
			return `{freed.Key} is free again. It ran "{freed.Line}".`
		end,
	}),
} :: { Registry.Definition }
