--!strict
--[[
	Saved data. A thin layer over one DataStore that retries, never throws and falls back
	to memory where DataStores are unavailable (unpublished places and Studio without API access).
]]

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Settings = require(script.Parent.Settings)

local ATTEMPTS = 4

local Store = {}

local memory: { [string]: any } = {}
local dataStore: DataStore? = nil

--- Other servers announce changes through Bus, and reading them again right away must not
--- return the copy that GetAsync normally keeps for a few seconds.
local freshRead = Instance.new("DataStoreGetOptions")
freshRead.UseCache = false

local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local result: any = {}
	for key, entry in value do
		result[key] = copy(entry)
	end
	return result
end

--- Runs a DataStore call, waiting longer after each failure.
local function retry(action: string, key: string, call: () -> any): (boolean, any)
	local problem: any = nil
	for attempt = 1, ATTEMPTS do
		local ok, result = pcall(call)
		if ok then
			return true, result
		end
		problem = result
		if attempt < ATTEMPTS then
			task.wait(2 ^ attempt * 0.5)
		end
	end
	warn(`[Keystone] Could not {action} "{key}": {problem}`)
	return false, problem
end

if game.GameId ~= 0 then
	local ok, result = pcall(function()
		local store = DataStoreService:GetDataStore(Settings.DataStoreName)
		if RunService:IsStudio() then
			-- Fails right away when Studio has no API access, which is fine: use memory instead.
			store:GetAsync("probe")
		end
		return store
	end)
	if ok then
		dataStore = result
	end
end

--- True when saved data outlives this server.
function Store.IsPersistent(): boolean
	return dataStore ~= nil
end

--- Reads a key. The first result is false when the DataStore could not be reached, which is
--- different from the key being empty.
function Store.Get(key: string): (boolean, any)
	local store = dataStore
	if not store then
		return true, copy(memory[key])
	end
	return retry("load", key, function()
		return (store:GetAsync(key, freshRead))
	end)
end

--- Changes a key atomically. The transform gets the current value and returns the new one,
--- or nil to leave it alone. It may run more than once and must not yield.
--- Returns whether it worked, and the value now stored.
--- For a key about one person, give their user ID. Roblox keeps it with the key, for finding their data.
function Store.Update(key: string, transform: (current: any) -> any, userId: number?): (boolean, any)
	local store = dataStore
	if not store then
		local ok, result = pcall(transform, copy(memory[key]))
		if not ok then
			warn(`[Keystone] Could not save "{key}": {result}`)
			return false, result
		end
		if result ~= nil then
			memory[key] = copy(result)
		end
		return true, copy(memory[key])
	end
	return retry("save", key, function()
		local latest: any = nil
		-- Test players in Studio have negative IDs, which Roblox doesn't accept here.
		local userIds = if userId and userId > 0 then { userId } else nil
		local saved = store:UpdateAsync(key, function(current)
			latest = current
			return transform(current), userIds
		end)
		return if saved ~= nil then saved else latest
	end)
end

--- Deletes a key. Roblox keeps what was in it for up to 30 days. Returns whether it worked.
function Store.Remove(key: string): boolean
	local store = dataStore
	if not store then
		memory[key] = nil
		return true
	end
	return (retry("delete", key, function()
		store:RemoveAsync(key)
		return nil
	end))
end

--- Every key that starts with some text. The first result is false when they could not be read.
function Store.List(prefix: string): (boolean, { string })
	local store = dataStore
	if not store then
		local keys = {}
		for key in memory do
			if string.sub(key, 1, #prefix) == prefix then
				table.insert(keys, key)
			end
		end
		return true, keys
	end
	local ok, keys = retry("list", prefix, function()
		local found: { string } = {}
		local pages = store:ListKeysAsync(prefix)
		while true do
			for _, key in pages:GetCurrentPage() :: { any } do
				table.insert(found, key.KeyName)
			end
			if pages.IsFinished then
				return found
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return ok, if ok then keys else {}
end

return Store
