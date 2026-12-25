--!strict
--[[
	Saved films: the flights of a camera that staff made with ;film, by name.

	They belong to one place of the experience and are shared by its servers. Names ignore case. Defines the "film"
	argument type. Who made one isn't saved.

	Saved names went through the text filter, which gets stricter over time. So they are checked again when someone is
	about to see them. A film whose name isn't allowed any more still works.
]]

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Bus = require(Server.Bus)
local FilmPath = require(Server.Parent.Shared.FilmPath)
local Filter = require(Server.Filter)
local Mirror = require(Server.Mirror)
local Signal = require(Server.Parent.Shared.Signal)
local States = require(Server.Services.Undo.States)

local STORE_KEY = `films_{game.PlaceId}`
--- With 40 points each that is about a tenth of what one key can hold.
local MAX_SAVED = 60
--- Characters of a name.
local MAX_NAME = 30
local FULL = `There can be at most {MAX_SAVED} saved films. Delete one first.`

export type Saved = { Name: string, Film: FilmPath.Film }

local Films = {}

--- Fires after films were saved, removed or loaded, or when a name may not be shown any more.
Films.Changed = Signal.new() :: Signal.Signal<>

local saved: { [string]: Saved } = {}
--- Whether names may still be shown, for those that were checked in this server.
local isAllowed: { [string]: boolean } = {}
local isChecking = false

local function tellChanged()
	Arguments.ListChanged:Fire("film")
	Films.Changed:Fire()
end

local mirror = Mirror.New(STORE_KEY, function(list: any)
	saved = {}
	for key, entry in if type(list) == "table" then list else {} do
		-- Another version of Keystone may have saved something else.
		local film = if type(entry) == "table" then FilmPath.Check(entry.Film) else nil
		if film and type(key) == "string" and type(entry.Name) == "string" then
			saved[key] = { Name = entry.Name, Film = film }
		end
	end
	tellChanged()
end)

--- Checks names that this server hasn't checked yet, for a player who is about to see them. Yields.
function Films.Check(reader: Player)
	while isChecking do
		task.wait()
	end
	local names: { string } = {}
	for _, entry in saved do
		if isAllowed[entry.Name] == nil then
			table.insert(names, entry.Name)
		end
	end
	if #names == 0 then
		return
	end
	isChecking = true
	local shown = Filter.Saved(reader, names)
	for _, name in names do
		-- Without an answer they stay: they passed when they were saved, and people need them.
		isAllowed[name] = shown[name] == nil or shown[name] == name
	end
	isChecking = false
	tellChanged()
end

--- What to call a film in front of someone. Yields.
function Films.Label(reader: Player, entry: Saved): string
	Films.Check(reader)
	return if isAllowed[entry.Name] then entry.Name else Filter.HIDDEN
end

--- The names that may be shown, sorted. Those that weren't checked yet are missing until Films.Changed fires.
function Films.GetNames(reader: Player): { string }
	task.spawn(Films.Check, reader)
	local names = {}
	for _, entry in saved do
		if isAllowed[entry.Name] then
			table.insert(names, entry.Name)
		end
	end
	table.sort(names, function(a, b)
		return string.lower(a) < string.lower(b)
	end)
	return names
end

--- Finds a film by its name or a unique beginning of it.
function Films.Find(text: string): (Saved?, string?)
	local lowered = string.lower(text)
	if saved[lowered] then
		return saved[lowered], nil
	end
	local found: { Saved } = {}
	for key, entry in saved do
		if lowered ~= "" and string.sub(key, 1, #lowered) == lowered then
			table.insert(found, entry)
		end
	end
	if #found == 1 then
		return found[1], nil
	elseif #found > 1 then
		return nil, `"{text}" could be {#found} films. Type more of the name.`
	end
	return nil, `There is no film called "{text}". Use film to make one, and save it there.`
end

local function count(list: { [string]: any }): number
	local total = 0
	for _ in list do
		total += 1
	end
	return total
end

--- Saves a change made by the transform, which returns a reason to refuse it. Yields.
local function change(transform: (list: { [string]: any }) -> string?): (boolean, string?)
	local refusal: string? = nil
	local ok = mirror.Update(function(current)
		local latest = if type(current) == "table" then current else {}
		refusal = transform(latest)
		return if refusal then nil else latest
	end)
	if refusal then
		return false, refusal
	elseif not ok then
		return false, "The film could not be saved. Try again in a moment."
	end
	task.spawn(Bus.Send, "films", game.PlaceId)
	return true, nil
end

--- Saves a film that somebody made, in the place of one with the same name. Returns the name that it has, or nil and a
--- reason. The film has to be one that FilmPath.Check returned. Yields.
function Films.Save(author: Player, name: string, film: FilmPath.Film): (string?, string?)
	local trimmed = string.match(name, "^%s*(.-)%s*$") :: string
	if trimmed == "" then
		return nil, "Give the film a name."
	elseif #trimmed > MAX_NAME then
		return nil, `The name can have at most {MAX_NAME} characters.`
	elseif not utf8.len(trimmed) or string.find(trimmed, '[%c"]') then
		return nil, "The name has characters that can't be used. Use letters, numbers and spaces."
	end
	local key = string.lower(trimmed)
	local existing = saved[key]
	-- Another version of a film shows nobody a new text.
	if not existing or existing.Name ~= trimmed then
		local filtered, problem = Filter.Submit(author, trimmed)
		if not filtered then
			return nil, problem
		elseif filtered ~= trimmed then
			Filter.TakeBack(author)
			return nil, "Roblox doesn't allow that name. Choose another one."
		end
		isAllowed[trimmed] = true
	end
	local ok, problem = change(function(list)
		if not list[key] and count(list) >= MAX_SAVED then
			return FULL
		end
		list[key] = { Name = trimmed, Film = film }
		return nil
	end)
	return if ok then trimmed else nil, problem
end

--- Deletes a saved film. Returns false and a reason when that isn't possible. Yields.
function Films.Remove(entry: Saved): (boolean, string?)
	return change(function(list)
		list[string.lower(entry.Name)] = nil
		return nil
	end)
end

--- Whether two saved values are the same, with all that is in them.
local function isSame(first: any, second: any): boolean
	if first == second then
		return true
	elseif type(first) ~= "table" or type(second) ~= "table" then
		return false
	end
	for name, value in first do
		if not isSame(value, second[name]) then
			return false
		end
	end
	for name in second do
		if first[name] == nil then
			return false
		end
	end
	return true
end

States.Define("Films", {
	Of = "server",
	Noun = "that film",
	Read = function()
		return table.clone(saved)
	end,
	-- Every change reads all of them again.
	Same = isSame,
	Put = function(_, key: string, before: Saved?, after: Saved?)
		if not before then
			return Films.Remove(after :: Saved)
		end
		return change(function(list)
			if not list[key] and count(list) >= MAX_SAVED then
				return FULL
			end
			list[key] = { Name = before.Name, Film = before.Film }
			return nil
		end)
	end,
})

Arguments.Define("film", {
	Parse = function(_, text)
		local film, problem = Films.Find(text)
		return film ~= nil, film or problem
	end,
	-- Fires ListChanged once it has checked something.
	List = Films.GetNames,
})

-- The message only says that something changed. The films themselves come from saved data.
Bus.On("films", function(placeId)
	if placeId == game.PlaceId then
		mirror.Load()
	end
end)
mirror.Start()

return Films
