--!strict
--[[
	A list that people of one place save together, such as its custom commands: shared by all its servers, loaded again
	when another one changed it, and safe when two people save at once.

		local shelf = Shelf.New({
			Name = "events",             -- saved as events_<PlaceId>
			Read = readEvent,            -- checks a saved entry, and gives nil for one that can't be used
			OnChanged = function() ... end,
		})
		shelf.Change(function(list)
			list["1"] = ...
			return nil                   -- or a reason to refuse it
		end)

	Entries have By, the user ID of who saved them last, or 0 when that was erased. Entries that were deleted are kept in
	this server for a while, so that it can be undone.
]]

local Server = script.Parent.Parent
local Bus = require(Server.Bus)
local Store = require(Server.Store)

local RETRY_SECONDS = 30
--- Deleted entries that can be brought back.
local MAX_DELETED = 20
local NOT_SAVED = "It could not be saved, because Roblox's DataStores didn't answer. Try again in a moment."
local NOT_LOADED = "What was saved hasn't loaded yet. Try again in a moment."

export type Entry = { By: number, At: number, Revision: number, [string]: any }
export type List = { [string]: any }

export type Shelf<T> = {
	--- Every entry by its key. Replaced as a whole, so don't change it.
	Get: () -> { [string]: T },
	--- Whether they have been read from the DataStore. Until then there seem to be none.
	IsLoaded: () -> boolean,
	--- Saves what the transform does to the list. It may run more than once, must not yield, and returns a reason to
	--- refuse the change. Returns false and a reason when that failed. Yields.
	Change: (transform: (list: List) -> string?) -> (boolean, string?),
	--- Deletes an entry and remembers it. Yields.
	Remove: (key: string, missing: string) -> (boolean, string?),
	--- An entry that was deleted in this server, or nil.
	GetRemoved: (key: string) -> any,
	--- Forgets it, once it is back.
	ForgetRemoved: (key: string) -> (),
	--- Takes a person out of what is saved, in every place. Their entries stay. Returns whether that worked. Yields.
	Erase: (userId: number) -> boolean,
	--- Loads the list, and again whenever another server changed it.
	Start: () -> (),
}

local Shelf = {}

--- An entry of a saved list by its key, or nil when there is none or something else is in its place.
function Shelf.Find(list: List, key: string?): any
	local entry = if key then list[key] else nil
	return if type(entry) == "table" then entry else nil
end

function Shelf.New<T>(options: {
	Name: string,
	Read: (entry: any, key: string) -> T?,
	OnChanged: () -> (),
}): Shelf<T>
	local key = `{options.Name}_{game.PlaceId}`
	local entries: { [string]: T } = {}
	local isLoaded = false
	local removed: { { Key: string, Entry: any } } = {}

	local function apply(list: any)
		local fresh: { [string]: T } = {}
		for name, entry in if type(list) == "table" then list else {} do
			local found = if type(name) == "string" and type(entry) == "table"
				then options.Read(entry, name)
				else nil
			if found then
				fresh[name] = found
			end
		end
		entries, isLoaded = fresh, true
		options.OnChanged()
	end

	local function load(): boolean
		local ok, list = Store.Get(key)
		if ok then
			apply(list)
		end
		return ok
	end

	local function tell()
		task.spawn(Bus.Send, options.Name, game.PlaceId)
	end

	local function change(transform: (list: List) -> string?): (boolean, string?)
		if not isLoaded then
			return false, NOT_LOADED
		end
		local refusal: string? = nil
		local ok, list = Store.Update(key, function(current)
			local latest: List = if type(current) == "table" then current else {}
			refusal = transform(latest)
			return if refusal then nil else latest
		end)
		if refusal then
			-- This server may not know yet what another one saved.
			task.spawn(load)
			return false, refusal
		elseif not ok then
			return false, NOT_SAVED
		end
		apply(list)
		tell()
		return true, nil
	end

	local function forgetRemoved(name: string)
		for index = #removed, 1, -1 do
			if removed[index].Key == name then
				table.remove(removed, index)
			end
		end
	end

	return {
		Get = function()
			return entries
		end,
		IsLoaded = function()
			return isLoaded
		end,
		Change = change,
		Remove = function(name, missing)
			local old: any = nil
			local ok, problem = change(function(list)
				old = list[name]
				if old == nil then
					return missing
				end
				list[name] = nil
				return nil
			end)
			if ok then
				forgetRemoved(name)
				table.insert(removed, { Key = name, Entry = old })
				if #removed > MAX_DELETED then
					table.remove(removed, 1)
				end
			end
			return ok, problem
		end,
		GetRemoved = function(name)
			for _, item in removed do
				if item.Key == name then
					return item.Entry
				end
			end
			return nil
		end,
		ForgetRemoved = forgetRemoved,
		Erase = function(userId)
			for _, item in removed do
				if item.Entry.By == userId then
					item.Entry.By = 0
				end
			end
			local ok, keys = Store.List(`{options.Name}_`)
			for _, name in keys do
				local isSaved, list = Store.Update(name, function(current)
					local isFound = false
					for _, entry in if type(current) == "table" then current else {} do
						if type(entry) == "table" and entry.By == userId then
							entry.By = 0
							isFound = true
						end
					end
					return if isFound then current else nil
				end)
				ok = ok and isSaved
				if isSaved and name == key and list ~= nil then
					apply(list)
					tell()
				end
			end
			return ok
		end,
		Start = function()
			-- The message only says that something changed. What it is comes from saved data.
			Bus.On(options.Name, function(placeId)
				if placeId == game.PlaceId then
					load()
				end
			end)
			task.spawn(function()
				while not load() do
					task.wait(RETRY_SECONDS)
				end
			end)
		end,
	}
end

return Shelf
