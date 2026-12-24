--!nonstrict
--[[
	Talks to Dex on the server through Keystone's remotes. RemoteInstances are sent as ids.

	Keystone limits how many requests a player may send. Requests wait here when they get close to that,
	since a refused one would be lost, such as part of a large selection that is being deleted.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteInstance = require(script.Parent.RemoteInstance)

local keystone = ReplicatedStorage:WaitForChild("Keystone")
local request = keystone:WaitForChild("Request") :: RemoteFunction
local push = keystone:WaitForChild("Push") :: RemoteEvent

-- Below the allowance for "dex" in the server's Network.luau
local BURST = 150
local RATE = 50
local MAX_ACTIVE = 48

local Server = {}

local tokens, updated, active = BURST, os.clock(), 0

local function takeTurn()
	while true do
		local now = os.clock()
		tokens = math.min(BURST, tokens + (now - updated) * RATE)
		updated = now
		if tokens >= 1 and active < MAX_ACTIVE then
			tokens -= 1
			return
		end
		task.wait()
	end
end

-- Yields. Returns success, the result or error, and whether a failed change may still be made locally
local function send(...: any): (boolean, any, boolean)
	takeTurn()
	active += 1
	local ok, reply = pcall(request.InvokeServer, request, "dex", ...)
	active -= 1
	if not ok then
		return false, reply, false
	elseif not reply.Ok then
		return false, reply.Message, reply.Local == true
	end
	return true, reply.Result, true
end

local function decode(value)
	if type(value) ~= "table" then
		return value
	elseif value.DexChain then
		return RemoteInstance.fromChain(value.DexChain)
	end
	local decoded = {}
	for key, item in value do
		decoded[key] = if type(item) == "table" and item.DexChain
			then RemoteInstance.fromChain(item.DexChain)
			else item
	end
	return decoded
end

--- Yields. Returns success and the result or error. The third value is whether the client may make the
--- change for itself as well: false if the server refused it.
function Server.invoke(action: string, ...: any): (boolean, any, boolean)
	local count = select("#", ...)
	local arguments, hasReference = { ... }, false
	for index = 1, count do
		if RemoteInstance.is(arguments[index]) then
			arguments[index] = { DexRef = arguments[index].Id }
			hasReference = true
		end
	end
	local ok, result, isLocal = send(action, table.unpack(arguments, 1, count))
	return ok, if ok and hasReference then decode(result) else result, isLocal
end

--- Like invoke, but for ServerContext
function Server.request(name: string, ...: any): (boolean, any)
	local ok, result = send("ServerContext", name, ...)
	return ok, result
end

--- Calls the handler with what the server sends to Dex: "dexlog" or "dexclose". Until the scope is destroyed.
function Server.listen(scope, kind: string, handler: (payload: any) -> ())
	scope:Connect(push.OnClientEvent, function(pushed, payload)
		if pushed == kind then
			handler(payload)
		end
	end)
end

return Server
