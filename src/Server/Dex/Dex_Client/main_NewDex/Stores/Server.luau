--!nonstrict
--[[
	Talks to Dex on the server through Keystone's remotes. RemoteInstances are sent as ids.

	Keystone limits how many requests a player may send. So what is sent for each instance of a selection
	goes together, see sendTogether, and requests wait here when they get close to that, since a refused
	one would be lost.

	Portable Dex has no server: Server.Local then holds actions that run on this client instead. Keystone
	never uses that.
]]

local Keystone = require(script.Parent.Parent.Core.Keystone)
local RemoteInstance = require(script.Parent.RemoteInstance)

local SESSION_ATTRIBUTE = "Session" -- Set by the server on the copy of Dex it gives

-- Below the allowance for "dex" in the server's Network.luau
local BURST = 150
local RATE = 50
local MAX_ACTIVE = 48

-- Actions that the server takes many of in one request, and how many: BATCHED and MAX_BATCH in its Dex/init
local BATCHED = {
	destroy = true,
	duplicate = true,
	copy = true,
	paste = true,
	setproperty = true,
	setpropertyattribute = true,
	clear = true,
	ungroup = true,
	instancenew = true,
	addtag = true,
	removetag = true,
}
local MAX_BATCH = 50

local Server = {}

--- Lowercase action name -> function(...), set when Dex runs without a server
Server.Local = nil :: { [string]: (...any) -> any }?

-- Why a request failed, as text. IsMissing: only this client has the instance. IsRefused: the change may not
-- be made on this client either.
export type Failure = { Reason: string, IsMissing: boolean, IsRefused: boolean }

local Failure = {
	__tostring = function(failure: Failure): string
		return failure.Reason
	end,
}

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

-- Yields. Returns whether the server answered, and its answer or the error.
local function invoke(...: any): (boolean, any)
	local request = Keystone.remote("Request") :: RemoteFunction
	takeTurn()
	active += 1
	local ok, reply: any = pcall(request.InvokeServer, request, "dex", ...)
	active -= 1
	return ok, reply
end

-- An action that is about to be sent, and the thread that waits for its answer. Values are the arguments by
-- their number as text: one that can't be sent is missing then, where a list would end early.
type Waiting = { Thread: thread, Action: string, Count: number, Values: { [string]: any } }
local waiting: { Waiting } = {}

-- Yields. Sends actions as one request and hands out the answers.
local function deliver(batch: { Waiting })
	local ok, replies: any
	if #batch == 1 then
		local only = batch[1]
		local values = {}
		for index = 1, only.Count do
			values[index] = only.Values[tostring(index)]
		end
		local answered, reply = invoke(only.Action, table.unpack(values, 1, only.Count))
		ok, replies = answered, if answered then { reply } else reply
	else
		local parts = {}
		for index, item in batch do
			parts[index] = { Action = item.Action, Count = item.Count, Values = item.Values }
		end
		local answered, reply = invoke("Batch", parts)
		if answered and reply.Ok then
			ok, replies = true, reply.Result
		else
			ok, replies = false, if answered then reply.Message else reply
		end
	end
	for index, item in batch do
		-- Closing a window ends its threads
		if coroutine.status(item.Thread) == "suspended" then
			task.spawn(item.Thread, ok, if ok then replies[index] else replies)
		end
	end
end

local function flush()
	while #waiting > 0 do
		local batch = table.move(waiting, 1, math.min(#waiting, MAX_BATCH), 1, {})
		waiting = table.move(waiting, #batch + 1, #waiting, 1, {})
		task.spawn(deliver, batch)
	end
end

-- Like invoke, but what is sent at the same moment becomes one request
local function sendTogether(action: string, ...: any): (boolean, any)
	if #waiting == 0 then
		task.defer(flush)
	end
	local count, values = select("#", ...), {}
	for index = 1, count do
		values[tostring(index)] = (select(index, ...))
	end
	table.insert(waiting, { Thread = coroutine.running(), Action = action, Count = count, Values = values })
	return coroutine.yield()
end

-- Yields. Returns success and the result or a Failure.
local function send(action: string, ...: any): (boolean, any)
	local ok, reply: any
	if BATCHED[string.lower(action)] then
		ok, reply = sendTogether(action, ...)
	else
		flush() -- Whatever was asked for first is also done first
		ok, reply = invoke(action, ...)
	end
	if ok and reply.Ok then
		return true, reply.Result
	end
	return false,
		setmetatable({
			Reason = tostring(if ok then reply.Message else reply),
			IsMissing = ok and reply.Missing == true,
			IsRefused = not ok or reply.Local ~= true,
		}, Failure)
end

--- Whether Dex runs without a server
function Server.isPortable(): boolean
	return Server.Local ~= nil
end

local function decode(value: any): any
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

--- Yields. Returns success and the result or a Failure.
function Server.try(action: string, ...: any): (boolean, any)
	local actions = Server.Local
	if actions then
		local run = actions[string.lower(action)]
		if not run then
			return false, `{action} needs the NewDex server.`
		end
		return pcall(run, ...)
	end
	local count = select("#", ...)
	local arguments, hasReference = { ... }, false
	for index = 1, count do
		if RemoteInstance.is(arguments[index]) then
			arguments[index] = { DexRef = arguments[index].Id }
			hasReference = true
		end
	end
	local ok, result = send(action, table.unpack(arguments, 1, count))
	return ok, if ok and hasReference then decode(result) else result
end

--- Yields. Returns success and the result or the reason it failed.
function Server.invoke(action: string, ...: any): (boolean, any)
	local ok, result = Server.try(action, ...)
	return ok, if ok then result else tostring(result)
end

--- Whether what Server.try gave back says that only this client has the instance, so it reached the server as nil
function Server.isMissing(failure: any): boolean
	return type(failure) == "table" and failure.IsMissing == true
end

--- Whether it says that the server refused the change, which then may not be made on this client either.
--- Otherwise the server only wasn't able to.
function Server.isRefused(failure: any): boolean
	return type(failure) == "table" and failure.IsRefused == true
end

--- Calls the handler with what the server sends to Dex, such as "dexlog", until the scope is destroyed
function Server.listen(scope: any, kind: string, handler: (payload: any) -> ())
	local push = Keystone.remote("Push") :: RemoteEvent
	if not scope:IsDestroyed() then
		scope:Connect(push.OnClientEvent, function(pushed, payload)
			if pushed == kind then
				handler(payload)
			end
		end)
	end
end

--- The id of the session the server gave this copy of Dex, or nil if it has none, such as portable Dex.
--- Read it before Dex is destroyed: it's an attribute of the Dex_Client ScreenGui.
function Server.sessionId(): string?
	local stores = script.Parent
	local main = stores and stores.Parent
	local gui = main and main.Parent
	local id = gui and gui:GetAttribute(SESSION_ATTRIBUTE)
	return if type(id) == "string" then id else nil
end

--- Tells the server the player unloaded this copy of Dex, so it stops sending it server output.
--- Doesn't yield. Only call it when the player unloads Dex, not when a new copy replaces this one.
function Server.close()
	if Server.Local then
		return
	end
	local id = Server.sessionId()
	if id then
		task.spawn(Server.invoke, "Close", id)
	end
end

--- Like invoke, but for ServerContext
function Server.request(name: string, ...: any): (boolean, any)
	if Server.Local then
		return false, "The server view needs the NewDex server."
	end
	local ok, result = send("ServerContext", name, ...)
	return ok, if ok then result else tostring(result)
end

return Server
