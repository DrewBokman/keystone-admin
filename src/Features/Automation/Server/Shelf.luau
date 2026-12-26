--!strict
--[[
	A list that people of one place save together, such as its custom commands: shared by all its servers, loaded again
	when another one changed it (see Mirror), and safe when two people save at once.

		local shelf = Shelf.New({
			Name = "events",             -- saved as events_<PlaceId>
			Read = readEvent,            -- checks a saved entry, and gives nil for one that can't be used
			OnChanged = function() ... end,
			State = "Events",            -- what Features/Undo/Server/Undo calls the entries
			Noun = "that event",
		})
		shelf.Change(function(list)
			list["1"] = ...
			return nil                   -- or a reason to refuse it
		end)

	Entries have By, the user ID of who saved them last, or 0 when that was erased. Entries that were deleted are kept in
	this server for a while, so that it can be undone.
]]

local Bus = require("@Server/Bus")
local Mirror = require("@Server/Mirror")
local States = require("@Server/Services/States")
local Store = require("@Server/Store")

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
	--- Loads the list, and again whenever another server changed it. Doesn't wait for it.
	Start: () -> (),
}

local Shelf = {}

--- An entry of a saved list by its key, or nil when there is none or something else is in its place.
function Shelf.Find(list: List, key: string?): any
	local entry = if key then list[key] else nil
	return if type(entry) == "table" then entry else nil
end

local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local result: { [any]: any } = {}
	for key, item in value do
		result[key] = copy(item)
	end
	return result
end

function Shelf.New<T>(
	options: {
		Name: string,
		Read: (entry: any, key: string) -> T?,
		OnChanged: () -> (),
		--- What Features/Undo/Server/Undo calls these entries, and how it calls one of them for people, such as "that
		--- event".
		State: string,
		Noun: string,
	}
): Shelf<T>
	local key = `{options.Name}_{game.PlaceId}`
	local entries: { [string]: T } = {}
	local removed: { { Key: string, Entry: any } } = {}
	--- Copies of the entries as they are saved.
	local raw: { [string]: any } = {}

	local mirror = Mirror.New(key, function(list: any)
		local fresh: { [string]: T } = {}
		local copies: { [string]: any } = {}
		for name, entry in if type(list) == "table" then list else {} do
			local found = if type(name) == "string" and type(entry) == "table"
				then options.Read(entry, name)
				else nil
			if found then
				fresh[name] = found
				copies[name] = copy(entry)
			end
		end
		entries, raw = fresh, copies
		options.OnChanged()
	end)

	local function tell()
		task.spawn(Bus.Send, options.Name, game.PlaceId)
	end

	local function change(transform: (list: List) -> string?): (boolean, string?)
		if not mirror.IsLoaded() then
			return false, NOT_LOADED
		end
		local refusal: string? = nil
		local ok = mirror.Update(function(current)
			local latest: List = if type(current) == "table" then current else {}
			refusal = transform(latest)
			return if refusal then nil else latest
		end)
		if refusal then
			-- This server may not know yet what another one saved.
			task.spawn(mirror.Load)
			return false, refusal
		elseif not ok then
			return false, NOT_SAVED
		end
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

	States.Define(options.State, {
		Of = "server",
		Noun = options.Noun,
		Read = function()
			return if mirror.IsLoaded() then table.clone(raw) else nil
		end,
		-- Every change reads all of them again.
		Same = Store.IsSame,
		Put = function(_, name: string, before: any, after: any)
			local ok, problem = change(function(list)
				if not Store.IsSame(list[name], after) then
					return `Somebody has changed {options.Noun} since, so that stays.`
				end
				if before then
					local entry = copy(before)
					-- A new one, or whoever has the page open could write over it without having seen it.
					local revisions =
						{ tonumber(before.Revision) or 1, if after then tonumber(after.Revision) or 1 else 0 }
					entry.Revision = math.max(table.unpack(revisions)) + 1
					list[name] = entry
				else
					list[name] = nil
				end
				return nil
			end)
			return ok, problem, raw[name]
		end,
	})

	return {
		Get = function()
			return entries
		end,
		IsLoaded = mirror.IsLoaded,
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
				local isFound = false
				local function forget(current: any): any
					isFound = false
					for _, entry in if type(current) == "table" then current else {} do
						if type(entry) == "table" and entry.By == userId then
							entry.By = 0
							isFound = true
						end
					end
					return if isFound then current else nil
				end
				local isSaved = if name == key then mirror.Update(forget) else (Store.Update(name, forget))
				ok = ok and isSaved
				if isSaved and name == key and isFound then
					tell()
				end
			end
			return ok
		end,
		Start = function()
			-- The message only says that something changed. What it is comes from saved data.
			Bus.On(options.Name, function(placeId)
				if placeId == game.PlaceId then
					mirror.Load()
				end
			end)
			mirror.Start()
		end,
	}
end

return Shelf
