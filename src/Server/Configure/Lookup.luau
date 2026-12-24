--!strict
--- Names of people, groups, game passes and places for the Settings page, and finding them by what somebody typed.

local GroupService = game:GetService("GroupService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Names = require(script.Parent.Parent.Names)

--- IDs of one kind that can be asked for at once.
local MAX_IDS: { [string]: number } = { Users = 200, Groups = 50, Passes = 20, Places = 50 }
local MAX_SEARCH = 200
--- Seconds that a page waits for the name of this place.
local PLACE_NAME_SECONDS = 3

--- Types of assets, by Enum.AssetType.
local AUDIO: { [number]: boolean } = { [3] = true }
local MESHES: { [number]: boolean } = { [4] = true, [40] = true }

local Lookup = {}

--- What Roblox said, by kind and ID. Mistakes aren't kept, so they are asked again.
local cache: { [string]: { [number]: any } } = { Groups = {}, Passes = {}, Places = {} }

--- Places that Roblox gave no name for. A review doesn't wait for them again.
local failed: { [number]: true? } = {}

local FETCH: { [string]: (id: number) -> any } = {
	Groups = function(id)
		local info = GroupService:GetGroupInfoAsync(id)
		local ranks: { { Rank: number, Name: string } } = {}
		for _, role in info.Roles do
			table.insert(ranks, { Rank = role.Rank, Name = role.Name })
		end
		return { Name = info.Name, Ranks = ranks }
	end,
	Passes = function(id)
		return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.GamePass).Name
	end,
	Places = function(id)
		return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Asset).Name
	end,
}

--- What is known about a group, pass or place, or nil. Yields.
local function fetch(kind: string, id: number): any
	local known = cache[kind][id]
	if known == nil then
		local ok, result = pcall(FETCH[kind], id)
		known = if ok then result else nil
		cache[kind][id] = known
	end
	return known
end

--- Names of places by their ID as text. Unknown ones are missing. Doesn't wait long for them.
function Lookup.GetPlaceNames(places: { string }): { [string]: string }
	local ids: { number } = {}
	for _, place in places do
		local id = tonumber(place)
		if id and id > 0 and #ids < MAX_IDS.Places then
			table.insert(ids, id)
			task.spawn(function()
				if not failed[id] then
					failed[id] = fetch("Places", id) == nil or nil
				end
			end)
		end
	end
	local started = os.clock()
	local names: { [string]: string } = {}
	local isWaiting = #ids > 0
	while isWaiting do
		isWaiting = false
		for _, id in ids do
			names[tostring(id)] = cache.Places[id]
			isWaiting = isWaiting or (cache.Places[id] == nil and not failed[id])
		end
		if os.clock() - started >= PLACE_NAME_SECONDS then
			break
		elseif isWaiting then
			task.wait()
		end
	end
	return names
end

--- The name of this place. Doesn't wait long for it.
function Lookup.GetPlaceName(): string
	if game.PlaceId <= 0 then
		return "This place"
	end
	task.spawn(fetch, "Places", game.PlaceId)
	local started = os.clock()
	while cache.Places[game.PlaceId] == nil and os.clock() - started < PLACE_NAME_SECONDS do
		task.wait()
	end
	return cache.Places[game.PlaceId] or "This place"
end

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value
end

--- Reads a list of IDs, or nil when it isn't one or too long.
local function readIds(value: any, max: number): { number }?
	if value == nil then
		return {}
	elseif type(value) ~= "table" or #value > max then
		return nil
	end
	local ids: { number } = {}
	for index = 1, #value do
		local id = value[index]
		if not isNumber(id) or id % 1 ~= 0 or math.abs(id) > 2 ^ 53 then
			return nil
		end
		table.insert(ids, id)
	end
	return ids
end

--- Names by ID, as text, for lists of IDs. Unknown ones are missing. Returns nil when it isn't given such lists.
--- Yields.
function Lookup.Names(params: any): any
	local result: { [string]: { [string]: any } } = { Users = {}, Groups = {}, Passes = {}, Places = {} }
	local wanted: { [string]: { number } } = {}
	for kind, max in MAX_IDS do
		local ids = readIds(params[kind], max)
		if not ids then
			return nil
		end
		wanted[kind] = ids
	end
	local running = 0
	for _, kind in { "Groups", "Passes", "Places" } do
		for _, id in wanted[kind] do
			running += 1
			task.spawn(function()
				result[kind][tostring(id)] = fetch(kind, id)
				running -= 1
			end)
		end
	end
	for userId, name in Names.Of(wanted.Users) do
		if table.find(wanted.Users, userId) and name ~= `User {userId}` then
			local player = Players:GetPlayerByUserId(userId)
			result.Users[tostring(userId)] =
				{ Name = name, DisplayName = if player then player.DisplayName else name }
		end
	end
	while running > 0 do
		task.wait()
	end
	return result
end

--- The number in what somebody typed: an ID, or a link that has one after some word.
local function readId(text: string, words: { string }): number?
	local digits = string.match(text, "^%s*(%d+)%s*$") or string.match(text, "[?&]id=(%d+)")
	for _, word in words do
		digits = digits or string.match(text, `{word}/(%d+)`)
	end
	local id = if digits then tonumber(digits) else nil
	return if id and id > 0 and id <= 2 ^ 53 then id else nil
end

--- Finds something by its name, ID or link. Returns it or a Problem, and nil when this isn't a request. Yields.
function Lookup.Find(params: any): any
	local kind, text = params.Kind, params.Text
	if type(kind) ~= "string" or type(text) ~= "string" or #text > MAX_SEARCH then
		return nil
	elseif kind == "user" then
		local id = readId(text, { "users" })
		local name = string.match(text, "^%s*@?([%w_]+)%s*$")
		if not id and name then
			local ok, found = pcall(Players.GetUserIdFromNameAsync, Players, name)
			id = if ok then found else nil
		end
		local real = if id then Names.Of({ id })[id] else nil
		if not id or not real or real == `User {id}` then
			return { Problem = "Nobody has this username or ID." }
		end
		return { Id = id, Name = real }
	elseif kind == "group" then
		local id = readId(text, { "groups", "communities" })
		local group = if id then fetch("Groups", id) else nil
		return if group
			then { Id = id, Name = group.Name, Ranks = group.Ranks }
			else { Problem = "There is no such group. Use its ID, or the link to its page." }
	elseif kind == "pass" then
		local id = readId(text, { "game%-pass", "passes" })
		local pass = if id then fetch("Passes", id) else nil
		return if pass
			then { Id = id, Name = pass }
			else { Problem = "There is no such game pass. Use its ID, or the link to its page." }
	elseif kind == "sound" or kind == "mesh" then
		local id = readId(text, { "rbxassetid:/", "asset", "library", "catalog" })
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(id or 0, Enum.InfoType.Asset)
		end)
		if not id or not ok then
			return { Problem = `No {kind} was found with this ID.` }
		elseif not (if kind == "sound" then AUDIO else MESHES)[info.AssetTypeId] then
			return { Problem = `{info.Name} is not a {kind}.` }
		end
		return { Id = id, Name = info.Name }
	end
	return nil
end

return Lookup
