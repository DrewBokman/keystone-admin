--!strict
-- Loads Dex's modules in Lune, with a few Roblox globals filled in, and fakes what Keystone adds to them.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Helpers = {}

--- Runs the module at path (from the repository root) and returns what it returns.
--- globals are added to its environment.
function Helpers.load(path: string, globals: { [string]: any }?): any
	local environment: { [string]: any } = { task = task, typeof = typeof }
	for name, value in globals or {} do
		environment[name] = value
	end
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = environment :: any,
	})()
end

local Failure = {
	__tostring = function(failure: any): string
		return failure.Reason
	end,
}

--- What Stores/Server gives back when a request failed. Whether the instance is missing on the server or the change
--- was refused is told by the reason that a fake gives.
function Helpers.failure(reason: string): any
	local isMissing = string.find(reason, "isn't on the server", 1, true)
		or string.find(reason, "must be an instance", 1, true)
	return setmetatable({
		Reason = reason,
		IsMissing = isMissing ~= nil,
		IsRefused = string.find(reason, "can't be changed", 1, true) ~= nil,
	}, Failure)
end

--- Adds to a fake Stores/Server what Keystone's has besides invoke.
function Helpers.completeServer(server: { [string]: any }): any
	server.try = function(...): (boolean, any)
		local ok, result = server.invoke(...)
		return ok, if ok then result else Helpers.failure(tostring(result))
	end
	server.isMissing = function(failure): boolean
		return type(failure) == "table" and failure.IsMissing == true
	end
	server.isRefused = function(failure): boolean
		return type(failure) == "table" and failure.IsRefused == true
	end
	return server
end

return Helpers
