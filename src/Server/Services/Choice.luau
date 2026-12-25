--!strict
--[[
	Something that every player picks for themselves and finds again on their next visit.

		local themes = Choice.New("theme", { "Graphite", "Paper" })
		themes.Start()
		themes.Set(player, "Paper")

	With a function that says whether there is anything to choose, nothing is loaded while there isn't. Call LoadAll
	when that changes.

	Saved under <name>_<user ID>. Only the names in the list are ever read back. When DataStores can't be reached,
	it is tried again from time to time.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Signal = require(Server.Parent.Shared.Signal)
local States = require(script.Parent.Undo.States)
local Store = require(Server.Store)

--- Seconds between two saves for one player. Everyone may change their mind as often as they like, which must
--- not use up the DataStore requests that roles and bans need.
local SAVE_INTERVAL = 10
--- Seconds until loading is tried again after it failed. Twice as long after each further failure.
local LOAD_AGAIN = 60

export type Choice = {
	--- Fires with a player whose choice changed, also when a saved one has loaded, and when IsLoading ends.
	Changed: Signal.Signal<Player>,
	--- What a player picked, or nil if they never did.
	Get: (player: Player) -> string?,
	--- Whether it isn't known yet what a player saved. Ends when that has loaded or could not be loaded, although
	--- it may still load later. False for those who have chosen meanwhile.
	IsLoading: (player: Player) -> boolean,
	--- Changes what a player picked and remembers it. Returns false when it couldn't be saved. Shortly after
	--- another change it is saved a little later, and counts as saved. Yields.
	Set: (player: Player, value: string) -> boolean,
	--- Deletes the saved choice of someone, who may not be here. Returns whether that worked. Yields.
	Erase: (userId: number) -> boolean,
	--- Loads the choice of everyone who joins.
	Start: () -> (),
	--- Loads the choice of everyone who is here and hasn't got one yet.
	LoadAll: () -> (),
}

--- What Undo calls the choices, by their names.
local STATES: { [string]: string } =
	{ capes = "Capes", shake = "ScreenShake", sounds = "Sounds", theme = "Theme" }

type Save = { Value: string, HasFailed: boolean }

local Choice = {}

--- Makes a kind of choice. Name is what its keys start with. isOn says whether people may choose at all.
function Choice.New(name: string, values: { string }, isOn: (() -> boolean)?): Choice
	local changed = Signal.new() :: Signal.Signal<Player>
	local chosen: { [Player]: string } = {}
	--- Players whose saved choice is loading for the first time.
	local loading: { [Player]: boolean } = {}
	--- Players for whom it was loaded, or still is.
	local loaders: { [Player]: boolean } = {}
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
		if (isOn and not isOn()) or chosen[player] or loaders[player] then
			return
		end
		loaders[player] = true
		loading[player] = true
		local pause = LOAD_AGAIN
		while true do
			local ok, value = Store.Get(keyOf(player.UserId))
			local wasLoading = loading[player]
			loading[player] = nil
			if player.Parent ~= Players or chosen[player] then
				return
			elseif ok and table.find(values, value) then
				-- Only if it still exists.
				change(player, value)
				return
			elseif wasLoading then
				changed:Fire(player)
			end
			if ok then
				return
			end
			task.wait(pause)
			pause *= 2
			if player.Parent ~= Players or chosen[player] then
				return
			end
		end
	end

	local function loadAll()
		for _, player in Players:GetPlayers() do
			task.spawn(load, player)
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

	local function set(player: Player, value: string): boolean
		change(player, value)
		local last = recent[player]
		return if last and not last.HasFailed then true else save(player, value)
	end

	local function erase(userId: number): boolean
		local player = Players:GetPlayerByUserId(userId)
		if player and chosen[player] then
			-- Before deleting it, so that a choice waiting to be saved isn't.
			chosen[player], recent[player] = nil, nil
			changed:Fire(player)
		end
		return Store.Remove(keyOf(userId))
	end

	States.Define(STATES[name] or name, {
		Of = "self",
		Noun = "your choice",
		Read = function(userId: number)
			local player = Players:GetPlayerByUserId(userId)
			return { Value = if player then chosen[player] else nil }
		end,
		Put = function(userId: number, _, before: string?)
			local player = Players:GetPlayerByUserId(userId)
			if player and before then
				task.spawn(set, player, before)
			elseif player then
				task.spawn(erase, userId)
			end
			return player ~= nil
		end,
	})

	return {
		Changed = changed,
		Get = function(player)
			return chosen[player]
		end,
		IsLoading = function(player)
			return loading[player] == true and not chosen[player]
		end,
		Set = set,
		Erase = erase,
		Start = function()
			Players.PlayerAdded:Connect(load)
			loadAll()
			Players.PlayerRemoving:Connect(function(player)
				local latest, last = chosen[player], recent[player]
				chosen[player], loaders[player] = nil, nil
				if last and latest and (latest ~= last.Value or last.HasFailed) then
					save(player, latest)
				end
			end)
		end,
		LoadAll = loadAll,
	}
end

return Choice
