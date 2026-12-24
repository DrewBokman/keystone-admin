--!strict
--[[
	Something that every player picks for themselves and finds again on their next visit.

		local themes = Choice.New("theme", { "Graphite", "Paper" })
		themes.Start()
		themes.Set(player, "Paper")

	Saved under <name>_<user ID>. Only the names in the list are ever read back.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Signal = require(Server.Parent.Shared.Signal)
local Store = require(Server.Store)

--- Seconds between two saves for one player. Everyone may change their mind as often as they like, which must
--- not use up the DataStore requests that roles and bans need.
local SAVE_INTERVAL = 10

export type Choice = {
	--- Fires with a player whose choice changed, also when a saved one has loaded.
	Changed: Signal.Signal<Player>,
	--- What a player picked, or nil if they never did.
	Get: (player: Player) -> string?,
	--- Changes what a player picked and remembers it. Returns false when it couldn't be saved. Shortly after
	--- another change it is saved a little later, and counts as saved. Yields.
	Set: (player: Player, value: string) -> boolean,
	--- Deletes the saved choice of someone, who may not be here. Returns whether that worked. Yields.
	Erase: (userId: number) -> boolean,
	--- Loads the choice of everyone who joins.
	Start: () -> (),
}

type Save = { Value: string, HasFailed: boolean }

local Choice = {}

--- Makes a kind of choice. Name is what its keys start with.
function Choice.New(name: string, values: { string }): Choice
	local changed = Signal.new() :: Signal.Signal<Player>
	local chosen: { [Player]: string } = {}
	--- The last save of players who saved within the interval.
	local recent: { [Player]: Save } = {}

	local function keyOf(userId: number): string
		return `{name}_{userId}`
	end

	local function change(player: Player, value: string)
		if chosen[player] ~= value then
			chosen[player] = value
			changed:Fire(player)
		end
	end

	local function load(player: Player)
		local ok, value = Store.Get(keyOf(player.UserId))
		-- It may not exist any more, and they may have chosen something else meanwhile.
		if ok and table.find(values, value) and player.Parent == Players and not chosen[player] then
			change(player, value)
		end
	end

	local function save(player: Player, value: string): boolean
		local this: Save = { Value = value, HasFailed = false }
		recent[player] = this
		task.delay(SAVE_INTERVAL, function()
			-- Unless there was another one after a failure.
			if recent[player] == this then
				recent[player] = nil
				local latest = chosen[player]
				if latest and latest ~= value then
					save(player, latest)
				end
			end
		end)
		local isSaved = Store.Update(keyOf(player.UserId), function()
			return value
		end, player.UserId)
		this.HasFailed = not isSaved
		return isSaved
	end

	return {
		Changed = changed,
		Get = function(player)
			return chosen[player]
		end,
		Set = function(player, value)
			change(player, value)
			local last = recent[player]
			return if last and not last.HasFailed then true else save(player, value)
		end,
		Erase = function(userId)
			local player = Players:GetPlayerByUserId(userId)
			if player and chosen[player] then
				-- Before deleting it, so that a choice waiting to be saved isn't.
				chosen[player], recent[player] = nil, nil
				changed:Fire(player)
			end
			return Store.Remove(keyOf(userId))
		end,
		Start = function()
			Players.PlayerAdded:Connect(load)
			for _, player in Players:GetPlayers() do
				task.spawn(load, player)
			end
			Players.PlayerRemoving:Connect(function(player)
				local latest, last = chosen[player], recent[player]
				chosen[player] = nil
				if last and latest and (latest ~= last.Value or last.HasFailed) then
					save(player, latest)
				end
			end)
		end,
	}
end

return Choice
