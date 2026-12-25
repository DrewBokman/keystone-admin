--!strict
--- Commands for handing out and taking away tools.

local Server = script.Parent.Parent
local Format = require(Server.Format)
local Network = require(Server.Network)
local PowerTools = require(Server.Services.PowerTools)
local Registry = require(Server.Registry)
local Tools = require(Server.Services.Tools)

type Context = Registry.Context

--- Rows that show each tool name once, with how many there are.
local function countByName(tools: { Tool }): { { Label: string, Detail: string? } }
	local counts: { [string]: number } = {}
	local names: { string } = {}
	for _, tool in tools do
		if not counts[tool.Name] then
			table.insert(names, tool.Name)
		end
		counts[tool.Name] = (counts[tool.Name] or 0) + 1
	end
	table.sort(names)

	local rows = {}
	for _, name in names do
		table.insert(rows, { Label = name, Detail = if counts[name] > 1 then `{counts[name]}` else nil })
	end
	return rows
end

return {
	{
		Name = "give",
		Category = "Tools",
		Unattended = true,
		Description = "Gives players a tool.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "tool", Type = "tool" },
		},
		Undo = { "Tools" },
		Run = function(context: Context, players: { Player }, tool: Tool)
			local given = {}
			for _, player in players do
				if Tools.Give(player, tool) then
					table.insert(given, player)
				end
			end
			if #given == 0 then
				context:Fail(`{tool.Name} could not be given. The players may still be loading.`)
			end
			local sentence = `Gave {tool.Name} to {Format.Players(given)}.`
			local missed = #players - #given
			return if missed > 0
				then `{sentence} {Format.Count(missed, "player")} could not get it.`
				else sentence
		end,
	},
	{
		Name = "tools",
		Category = "Tools",
		Description = "Lists the tools you can give.",
		Undo = "nothing",
		Run = function(context: Context)
			Network.ShowList(context.Executor, {
				Title = "Tools",
				Rows = countByName(Tools.GetAll()),
				Empty = "There are no tools in the folders listed in Config.ToolFolders.",
			})
			return nil
		end,
	},
	{
		Name = "removetools",
		Aliases = { "notools" },
		Category = "Tools",
		Unattended = true,
		Description = "Takes away the tools players carry. Starter tools come back when they respawn.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Tools", "PowerTools" },
		Run = function(context: Context, players: { Player })
			local count = 0
			for _, player in players do
				local own: { [Instance]: boolean } = {}
				for _, grant in PowerTools.ReadAll(player) do
					own[grant.Tool] = true
				end
				for _, tool in Tools.GetCarried(player) do
					if own[tool] then
						tool:Destroy()
					else
						-- Kept for a while, so that it can be undone.
						tool.Parent = nil
					end
					count += 1
				end
			end
			if count == 0 then
				context:Nothing(`No tools to remove from {Format.Players(players)}.`)
			end
			return `Removed {Format.Count(count, "tool")} from {Format.Players(players)}.`
		end,
	},
	{
		Name = "copytools",
		Category = "Tools",
		Description = "Gives players copies of the tools someone carries.",
		Args = {
			{ Name = "player", Type = "player", Description = "Whose tools to copy", Scope = "any" },
			{ Name = "to", Type = "players", Description = "Who gets the copies", Default = "me" },
		},
		Undo = { "Tools" },
		Run = function(context: Context, player: Player, receivers: { Player })
			local tools = Tools.GetCarried(player)
			if #tools == 0 then
				context:Fail(`{player.DisplayName} is not carrying any tools.`)
			end
			local given, count = {}, 0
			for _, receiver in receivers do
				if receiver == player then
					continue
				end
				local copied = 0
				for _, tool in tools do
					if Tools.Give(receiver, tool) then
						copied += 1
					end
				end
				if copied > 0 then
					table.insert(given, receiver)
					count = math.max(count, copied)
				end
			end
			if #given == 0 then
				context:Fail("Nothing was copied. Choose someone else, or wait until they have loaded.")
			end
			return `Copied {Format.Count(count, "tool")} from {player.DisplayName} to {Format.Players(given)}.`
		end,
	},
	{
		Name = "backpack",
		Category = "Tools",
		Description = "Shows the tools a player carries.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
		},
		Undo = "nothing",
		Run = function(context: Context, player: Player)
			Network.ShowList(context.Executor, {
				Title = `Tools carried by {player.DisplayName}`,
				Rows = countByName(Tools.GetCarried(player)),
				Empty = "They are not carrying any tools.",
			})
			return nil
		end,
	},
}
