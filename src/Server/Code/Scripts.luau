--!strict
--[[
	Saved scripts. They are shared: everyone who may run code sees the same ones, in every server of the
	experience. Only people with developer.run may change them, because others run them as themselves.
	Nothing here ever runs by itself.

	Every change of the code has the revision it was based on. When someone else saved in between, it is
	refused instead of overwriting their work.

	The people who saved scripts are kept by user ID only. Forget removes one of them.
]]

local Keystone = script.Parent.Parent.Parent
local Arguments = require(Keystone.Server.Arguments)
local Bus = require(Keystone.Server.Bus)
local CodeLimits = require(Keystone.Shared.CodeLimits)
local Rights = require(script.Parent.Rights)
local Store = require(Keystone.Server.Store)

export type Script = {
	Name: string,
	Source: string,
	Description: string,
	--- Where it runs unless told otherwise.
	Where: Rights.Where,
	--- Nil for the defaults.
	Limits: CodeLimits.Limits?,
	--- User ID of who changed it last, or 0 when that was erased.
	By: number,
	At: number,
	--- Goes up each time the code changes. Starts at the time it was saved first, see Add.
	Revision: number,
}

local Scripts = {}

Scripts.MAX_SCRIPTS = 100
--- Characters of all code together. One key of a DataStore holds four million bytes.
Scripts.MAX_TOTAL = 1000000

local STORE_KEY = "code_scripts"
local DEFAULTS_KEY = "code_defaults"
local RETRY_SECONDS = 30
local NOT_SAVED = "It could not be saved, because Roblox's DataStores didn't answer. Try again in a moment."
local MAY_NOT = "You can't change saved scripts."

type List = { [string]: any }

--- By name in lower case.
local saved: { [string]: Script } = {}
local isLoaded = false

local function read(entry: any): Script?
	if type(entry) ~= "table" or type(entry.Name) ~= "string" or type(entry.Source) ~= "string" then
		return nil
	end
	return {
		Name = entry.Name,
		Source = entry.Source,
		Description = if type(entry.Description) == "string" then entry.Description else "",
		Where = if entry.Where == "client" then "client" else "server",
		Limits = CodeLimits.Read(entry.Limits),
		By = tonumber(entry.By) or 0,
		At = tonumber(entry.At) or 0,
		Revision = tonumber(entry.Revision) or 1,
	}
end

local function apply(list: any)
	saved = {}
	for key, entry in if type(list) == "table" then list else {} do
		local found = read(entry)
		if found then
			saved[key] = found
		end
	end
	isLoaded = true
	Arguments.ListChanged:Fire("script")
end

local function load(): boolean
	local ok, list = Store.Get(STORE_KEY)
	if ok then
		apply(list)
	end
	return ok
end

--- Whether they have been read from the DataStore. Until then there seem to be none.
function Scripts.IsLoaded(): boolean
	return isLoaded
end

--- Every script that someone may read, sorted by name.
function Scripts.GetAll(reader: Player): { Script }
	local all: { Script } = {}
	for _, entry in saved do
		if Rights.MayRead(reader, entry.Where) then
			table.insert(all, entry)
		end
	end
	table.sort(all, function(a: Script, b: Script)
		return string.lower(a.Name) < string.lower(b.Name)
	end)
	return all
end

--- Finds a script that someone may read by its name, or returns nil and the reason. The beginning of a name
--- isn't enough: with the script that was meant gone, it could stand for another one that is then run or
--- deleted. For a script they may not read the answer is the same as for one that doesn't exist.
function Scripts.Find(reader: Player, text: string): (Script?, string?)
	if not Rights.MayRunAny(reader) then
		return nil, "You can't run code."
	end
	local lowered = string.lower(text)
	local found = saved[lowered]
	if found and Rights.MayRead(reader, found.Where) then
		return found, nil
	end
	if not isLoaded then
		return nil, "The saved scripts haven't loaded yet. Try again in a moment."
	end
	for _, entry in Scripts.GetAll(reader) do
		if lowered ~= "" and string.sub(string.lower(entry.Name), 1, #lowered) == lowered then
			return nil, `There is no saved script called "{text}". Did you mean "{entry.Name}"?`
		end
	end
	return nil, `There is no saved script called "{text}".`
end

--- Checks a new name. Returns it without spaces around it, or nil and the reason.
function Scripts.CheckName(name: string): (string?, string?)
	local trimmed = string.match(name, "^%s*(.-)%s*$") :: string
	if trimmed == "" then
		return nil, "Give the script a name."
	elseif #trimmed > CodeLimits.MAX_NAME then
		return nil, `A name can't be longer than {CodeLimits.MAX_NAME} characters.`
	elseif not string.match(trimmed, "^[%w _%-%.]+$") then
		return nil, "A name can have letters, digits, spaces, dots, dashes and underscores."
	end
	return trimmed, nil
end

--- Saves what the transform does to the list, which returns a reason to refuse it. Yields. Author is who
--- wants that, or nil for the game itself.
local function change(author: Player?, transform: (list: List) -> string?): (boolean, string?)
	if author and not Rights.MayWrite(author) then
		return false, MAY_NOT
	end
	local refusal: string? = nil
	local ok, list = Store.Update(STORE_KEY, function(current)
		local latest: List = if type(current) == "table" then current else {}
		-- What nobody can see or delete would only take up a name and room.
		for key, entry in latest do
			if not read(entry) then
				latest[key] = nil
			end
		end
		refusal = transform(latest)
		return if refusal then nil else latest
	end)
	if refusal then
		return false, refusal
	elseif not ok then
		return false, NOT_SAVED
	end
	apply(list)
	task.spawn(Bus.Send, "scripts")
	return true, nil
end

--- Why there is no room for some code instead of what a key has now, or nil.
local function checkRoom(list: List, key: string, source: string): string?
	local count, total = 0, #source
	for other, entry in list do
		if other ~= key then
			count += 1
			total += #entry.Source
		end
	end
	if count >= Scripts.MAX_SCRIPTS then
		return `There can be at most {Scripts.MAX_SCRIPTS} saved scripts. Delete one first.`
	elseif total > Scripts.MAX_TOTAL then
		return `All saved scripts together can't be longer than {Scripts.MAX_TOTAL} characters. Delete one first.`
	end
	return nil
end

local function gone(name: string): string
	return `There is no saved script called "{name}" any more.`
end

--- Saves a new script. Yields. Like all changes it returns false and a reason when that failed, and
--- expects names that passed CheckName and text that is fine for others to see.
function Scripts.Add(author: Player, name: string, source: string, from: Script?): (boolean, string?)
	local key = string.lower(name)
	return change(author, function(list)
		if list[key] then
			return `There already is a script called {list[key].Name}. Choose another name.`
		end
		list[key] = {
			Name = name,
			Source = source,
			Description = if from then from.Description else "",
			Where = if from then from.Where else "server",
			Limits = if from then from.Limits else nil,
			By = author.UserId,
			At = os.time(),
			-- A new number, for when someone still has an older script of this name open.
			Revision = os.time(),
		}
		return checkRoom(list, key, source)
	end)
end

--- Replaces the code of a script, if it still has the revision that the new code is based on. Yields.
function Scripts.SetSource(author: Player, name: string, revision: number, source: string): (boolean, string?)
	local key = string.lower(name)
	return change(author, function(list)
		local entry = list[key]
		if not entry then
			return gone(name)
		elseif (tonumber(entry.Revision) or 1) ~= revision then
			return `{entry.Name} was changed by someone else since you opened it. Open it again to see their `
				.. "version, or use Save as to keep yours under another name."
		end
		entry.Source, entry.Revision = source, revision + 1
		entry.By, entry.At = author.UserId, os.time()
		return checkRoom(list, key, source)
	end)
end

--- Changes something else about a script. Yields.
function Scripts.Set(author: Player, name: string, changes: { [string]: any }): (boolean, string?)
	return change(author, function(list)
		local entry = list[string.lower(name)]
		if not entry then
			return gone(name)
		end
		for field, value in changes do
			entry[field] = value
		end
		entry.By, entry.At = author.UserId, os.time()
		return nil
	end)
end

--- Makes a script use the defaults again. Yields.
function Scripts.ClearLimits(author: Player, name: string): (boolean, string?)
	return change(author, function(list)
		local entry = list[string.lower(name)]
		if not entry then
			return gone(name)
		end
		entry.Limits, entry.By, entry.At = nil, author.UserId, os.time()
		return nil
	end)
end

--- Yields.
function Scripts.Rename(author: Player, name: string, newName: string): (boolean, string?)
	local key, newKey = string.lower(name), string.lower(newName)
	return change(author, function(list)
		local entry = list[key]
		if not entry then
			return gone(name)
		elseif newKey ~= key and list[newKey] then
			return `There already is a script called {list[newKey].Name}. Choose another name.`
		end
		list[key] = nil
		entry.Name = newName
		entry.By, entry.At = author.UserId, os.time()
		list[newKey] = entry
		return nil
	end)
end

--- Yields.
function Scripts.Remove(author: Player, name: string): (boolean, string?)
	return change(author, function(list)
		if not list[string.lower(name)] then
			return gone(name)
		end
		list[string.lower(name)] = nil
		return nil
	end)
end

--- Removes a person from what is saved, by user ID. Their scripts stay. Also works while running code is
--- turned off. Returns whether it worked, and how many scripts named them or the reason. Yields.
function Scripts.Forget(userId: number): (boolean, any)
	local count = 0
	local ok, list = Store.Update(STORE_KEY, function(current)
		count = 0
		for _, entry in if type(current) == "table" then current else {} do
			if type(entry) == "table" and entry.By == userId then
				entry.By = 0
				count += 1
			end
		end
		return if count > 0 then current else nil
	end)
	if not ok then
		return false, NOT_SAVED
	elseif count > 0 then
		apply(list)
		task.spawn(Bus.Send, "scripts")
	end
	return true, count
end

--- Saves the limits that new runs start with, for every server. Yields.
function Scripts.SaveDefaults(author: Player, limits: CodeLimits.Limits): (boolean, string?)
	if not Rights.MayWrite(author) then
		return false, MAY_NOT
	end
	local ok = Store.Update(DEFAULTS_KEY, function()
		return limits
	end)
	if ok then
		task.spawn(Bus.Send, "codedefaults")
	end
	return ok, if ok then nil else NOT_SAVED
end

--- Loads everything, and again whenever another server changed it. The callback gets the default
--- limits, which nobody may have saved.
function Scripts.Start(onDefaults: (limits: CodeLimits.Limits) -> ())
	local function loadDefaults(): boolean
		local ok, limits = Store.Get(DEFAULTS_KEY)
		local usable = if ok then CodeLimits.Read(limits) else nil
		if usable then
			onDefaults(usable)
		end
		return ok
	end
	-- The messages only say that something changed. What it is comes from saved data.
	Bus.On("scripts", function()
		load()
	end)
	Bus.On("codedefaults", function()
		loadDefaults()
	end)
	for _, loader in { load, loadDefaults } do
		task.spawn(function()
			while not loader() do
				task.wait(RETRY_SECONDS)
			end
		end)
	end
end

return Scripts
