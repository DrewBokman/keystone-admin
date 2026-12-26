--!strict
--- Puts back what commands did. Server/Undo has how that works, and each command says for itself what it changes.

local Arguments = require("@Server/Arguments")
local Network = require("@Server/Network")
local Registry = require("@Server/Registry")
local Undo = require("./Undo")

type Context = Registry.Context
--- The latest ones, or the one whose button was pressed.
type Which = { Count: number?, Id: number? }
--- The push "undone" has the IDs of what was undone, for the buttons that are left of it.
local PUSH = "undone"

--- The most lines that can be undone at once.
local MOST = 10

-- A number of lines, or the ID of one with a # before it.
Arguments.Define("undostep", {
	Parse = function(_, text): (boolean, any)
		local id = string.match(text, "^#(%d%d?%d?%d?%d?%d?%d?%d?%d?)$")
		if id then
			return true, { Id = tonumber(id) } :: Which
		end
		local count = if string.match(text, "^%d%d?$") then tonumber(text) else nil
		if not count or count < 1 or count > MOST then
			return false, `Type how many commands to undo, from 1 to {MOST}.`
		end
		return true, { Count = count } :: Which
	end,
})

return {
	{
		Name = "undo",
		Aliases = { "oops" },
		Category = "General",
		-- Whoever has shortcuts is staff. What they can undo is up to the commands that they can use.
		Permission = "shortcuts.use",
		Description = "Puts back what your last command did, or your last few. Works for a few minutes.",
		Args = {
			{ Name = "commands", Type = "undostep", Description = `How many, up to {MOST}`, Default = "1" },
		},
		Undo = "nothing",
		Run = function(context: Context, which: Which)
			local result = if which.Id
				then Undo.Run(context.Executor, which.Id)
				else Undo.RunLatest(context.Executor, which.Count or 1)
			local named = {}
			for _, name in result.Commands do
				-- What no log mentions isn't mentioned by undoing it, either. They come with the prefix.
				local own = string.match(name, "^[^%w]*([%w_]+)$")
				if not own or not Registry.IsDiscreet(own) then
					table.insert(named, name)
				end
			end
			if #named > 0 then
				context.Note = `Undid {table.concat(named, ", ")}`
			end
			if result.Ids then
				Network.Push(context.Executor, PUSH, result.Ids)
			end
			if result.IsNothing then
				context:Nothing(result.Message)
			elseif not result.Ok then
				context:Fail(result.Message)
			end
			return result.Message
		end,
	},
} :: { Registry.Definition }
