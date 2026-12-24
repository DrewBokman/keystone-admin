--!strict
--[[
	Which theme each player sees: their own choice if they made one, or the one in Config.luau.

	Knows themes by their file names only. What is in them is for clients to check. Defines the
	"theme" argument type.
]]

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent.Parent
local Arguments = require(script.Parent.Parent.Arguments)
local Settings = require(script.Parent.Parent.Settings)
local Signal = require(Keystone.Shared.Signal)
local Store = require(script.Parent.Parent.Store)

local Themes = {}

--- Fires with a player whose theme changed, also when their saved choice has loaded.
Themes.Changed = Signal.new() :: Signal.Signal<Player>

--- Seconds between two saves for one player. Everyone may change their theme as often as they like,
--- which must not use up the DataStore requests that roles and bans need.
local SAVE_INTERVAL = 10

local names = Settings.Interface.Themes
local chosen: { [Player]: string } = {}
--- What was last saved for players who saved within the interval.
local recent: { [Player]: string } = {}

local function keyOf(userId: number): string
	return `theme_{userId}`
end

local function change(player: Player, name: string)
	local before = Themes.Get(player)
	chosen[player] = name
	if name ~= before then
		Themes.Changed:Fire(player)
	end
end

local function load(player: Player)
	local ok, name = Store.Get(keyOf(player.UserId))
	-- The theme may have been removed since, and they may have chosen another one meanwhile.
	if ok and table.find(names, name) and player.Parent == Players and not chosen[player] then
		change(player, name)
	end
end

--- File name of the theme a player sees.
function Themes.Get(player: Player): string
	return chosen[player] or Settings.Interface.Theme
end

local function save(player: Player, name: string): boolean
	recent[player] = name
	task.delay(SAVE_INTERVAL, function()
		local latest = chosen[player]
		recent[player] = nil
		if latest and latest ~= name then
			save(player, latest)
		end
	end)
	return (Store.Update(keyOf(player.UserId), function()
		return name
	end, player.UserId))
end

--- Changes a player's theme and remembers it. Returns false when it couldn't be saved. Shortly after
--- another change it is saved a little later, and counts as saved. Yields.
function Themes.Set(player: Player, name: string): boolean
	change(player, name)
	return recent[player] ~= nil or save(player, name)
end

--- Deletes the saved choice of someone, who may not be here. Returns whether that worked. Yields.
function Themes.Erase(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	if player and chosen[player] then
		-- Before deleting it, so that a choice waiting to be saved isn't.
		chosen[player], recent[player] = nil, nil
		Themes.Changed:Fire(player)
	end
	return Store.Remove(keyOf(userId))
end

--- Loads the choice of everyone who joins. Without a choice there is nothing to load.
function Themes.Start()
	if not Settings.Interface.AllowThemeChoice then
		return
	end
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local latest, saved = chosen[player], recent[player]
		chosen[player] = nil
		if saved and latest ~= saved then
			save(player, latest)
		end
	end)
end

Arguments.Define("theme", {
	Parse = function(_, text)
		local lowered = string.lower(text)
		local partial: { string } = {}
		for _, name in names do
			if string.lower(name) == lowered then
				return true, name
			elseif lowered ~= "" and string.sub(string.lower(name), 1, #lowered) == lowered then
				table.insert(partial, name)
			end
		end
		if #partial == 1 then
			return true, partial[1]
		end
		return false, `There is no theme called "{text}". Choose from {table.concat(names, ", ")}.`
	end,
	List = function()
		return names
	end,
})

return Themes
