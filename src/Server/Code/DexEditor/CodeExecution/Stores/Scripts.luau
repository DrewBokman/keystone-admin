--!nonstrict
--[[
	The scripts that are saved in the experience, which everyone who may run code shares. Their code is only
	loaded when it is needed. Each has a revision, which tells the server whether someone else changed it.
]]

local Dex = script:FindFirstAncestor("main_NewDex") :: any

local Server = require(Dex.Stores.Server)
local State = require(Dex.Core.State)

local Scripts = {}
Scripts.__index = Scripts

--- Call Load to get the scripts
function Scripts.new()
	return setmetatable({
		--- A state of the saved scripts as an array of { Name, Revision }, sorted by name.
		List = State.value({}),
		Loaded = State.value(false),
		--- A state of why the list couldn't be loaded the last time, or nil.
		Failed = State.value(nil),
		_loading = false,
		_again = false,
	}, Scripts)
end

local function failure(ok, result): string?
	return if ok and result == true then nil else tostring(result)
end

--- Yields. Gets the list again, as others change it too. Returns an error message if it failed. Callers that
--- come while it is loading wait, and what they get is newer than their call.
function Scripts:Load(): string?
	if self._loading then
		self._again = true
		while self._loading do
			task.wait()
		end
		return self.Failed:get()
	end
	self._loading = true
	repeat
		self._again = false
		local ok, result = Server.invoke("ListScripts")
		if ok and type(result) == "table" then
			self.Failed:set(nil)
			self.List:set(result)
			self.Loaded:set(true)
		else
			self.Failed:set(tostring(result))
		end
	until not self._again
	self._loading = false
	return self.Failed:get()
end

function Scripts:Get(name: string)
	local lowered = string.lower(name)
	for _, entry in self.List:get() do
		if string.lower(entry.Name) == lowered then
			return entry
		end
	end
	return nil
end

--- Yields. Returns { Name, Source, Revision }, or nil and an error message.
function Scripts:Read(name: string)
	local ok, result = Server.invoke("ReadScript", name)
	if not ok or type(result) ~= "table" then
		return nil, tostring(result)
	end
	return result, nil
end

--- Yields. Saves a new script, or replaces the code of the revision that was opened. Returns an error
--- message if it failed.
function Scripts:Save(name: string, source: string, revision: number?): string?
	local problem = failure(Server.invoke("SaveScript", name, source, revision))
	self:Load()
	return problem
end

--- Yields. Returns an error message if it failed.
function Scripts:Rename(name: string, newName: string): string?
	local problem = failure(Server.invoke("RenameScript", name, newName))
	self:Load()
	return problem
end

--- Yields. Returns an error message if it failed.
function Scripts:Delete(name: string): string?
	local problem = failure(Server.invoke("DeleteScript", name))
	self:Load()
	return problem
end

return Scripts
