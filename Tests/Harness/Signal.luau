--!nocheck
--[[
	RBXScriptSignal and RBXScriptConnection with deferred behaviour, the default for new places:
	firing queues the handlers, and they run at the next resumption point.
]]
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Scheduler = require("./Scheduler")

local Signal = {}

local internals = setmetatable({}, { __mode = "k" })
local connectionInternals = setmetatable({}, { __mode = "k" })

local function disconnect(state)
	if state.connected then
		state.connected = false
		local list = state.signal.connections
		local index = table.find(list, state)
		if index then
			-- Copy on write: a fire in progress keeps iterating over the old list.
			list = table.clone(list)
			table.remove(list, index)
			state.signal.connections = list
		end
	end
end

local connectionMeta = {
	__metatable = "RBXScriptConnection",
	__tostring = function()
		return "Connection"
	end,
	__index = function(self, key)
		if key == "Connected" then
			return connectionInternals[self].connected
		elseif key == "Disconnect" or key == "disconnect" then
			return function(connection)
				local state = connectionInternals[connection]
				if not state then
					Context.throw("Expected ':' not '.' calling member function Disconnect")
				end
				state.dropped = true
				disconnect(state)
			end
		end
		return Context.throw(`{tostring(key)} is not a valid member of RBXScriptConnection`)
	end,
	__newindex = function(_, key)
		Context.throw(`{tostring(key)} cannot be assigned to`)
	end,
}

local function connect(signal, handler, once)
	if type(handler) ~= "function" then
		if type(handler) == "table" and getmetatable(handler) and getmetatable(handler).__call then
			local callable = handler
			handler = function(...)
				return callable(...)
			end
		else
			Context.throw("Attempt to connect failed: Passed value is not a function")
		end
	end
	local state = {
		signal = signal,
		handler = handler,
		side = Context.side,
		script = Context.script,
		connected = true,
		once = once,
		pending = 0,
	}
	signal.connections = table.clone(signal.connections)
	table.insert(signal.connections, state)
	local connection = setmetatable({}, connectionMeta)
	connectionInternals[connection] = state
	if signal.connected then
		signal.connected(state)
	end
	return connection
end

local methods = {}
function methods.Connect(signal, handler)
	return connect(signal, handler, false)
end
methods.ConnectParallel = methods.Connect
methods.connect = methods.Connect
function methods.Once(signal, handler)
	return connect(signal, handler, true)
end
function methods.Wait(signal)
	local world = signal.world
	local results
	connect(signal, function(...)
		results = table.pack(...)
	end, true)
	return world.scheduler:waitUntil(`{signal.name}:Wait()`, function()
		if results then
			-- The leading true only marks that the wait is over.
			return true, results
		end
		return nil
	end)
end
methods.wait = methods.Wait

local signalMeta = {
	__metatable = "RBXScriptSignal",
	__iter = function()
		Context.throw("attempt to iterate over a RBXScriptSignal value")
	end,
	__tostring = function(self)
		return `Signal {internals[self].name:match("[^.]+$")}`
	end,
	__index = function(_, key)
		local method = methods[key]
		if not method then
			Context.throw(`{tostring(key)} is not a valid member of RBXScriptSignal`)
		end
		return function(self, ...)
			local signal = internals[self]
			if not signal then
				Context.throw(`Expected ':' not '.' calling member function {key}`)
			end
			if method == methods.Wait then
				local _, results = method(signal)
				return table.unpack(results, 1, results.n)
			end
			return method(signal, ...)
		end
	end,
	__newindex = function(_, key)
		Context.throw(`{tostring(key)} cannot be assigned to`)
	end,
}

--- Creates a signal. `name` is for messages, such as "Players.PlayerAdded".
function Signal.new(world, name)
	local signal = { world = world, name = name, connections = {} }
	signal.proxy = setmetatable({}, signalMeta)
	internals[signal.proxy] = signal
	return signal
end

--- Queues the handlers. `audience` limits who hears it: nil for everyone, a side, or a predicate over sides.
--- The test side always hears everything.
function Signal.fire(signal, audience, ...)
	local scheduler = signal.world.scheduler
	for _, state in signal.connections do
		local side = state.side
		if audience ~= nil and side and side.kind ~= "test" then
			if type(audience) == "function" then
				if not audience(side) then
					continue
				end
			elseif side ~= audience then
				continue
			end
		end
		if state.once then
			if state.fired then
				continue
			end
			state.fired = true
		end
		if side then
			side.heard += 1
		end
		local entry = scheduler:enqueue(side, function(...)
			if state.once then
				disconnect(state)
			end
			state.handler(...)
		end, function()
			-- An explicit Disconnect drops what is still queued; destroying the instance does not.
			return not state.dropped and not Scheduler.hasEnded(state.script, side)
		end, signal.name, ...)
		if entry then
			entry.script = state.script
		end
	end
end

--- Whether anyone who may hear the signal is connected.
function Signal.hasConnections(signal, side): boolean
	for _, state in signal.connections do
		if (side == nil or state.side == side) and not Scheduler.hasEnded(state.script, state.side) then
			return true
		end
	end
	return false
end

--- Disconnects everyone, or only one side. spared has sides that keep their connections.
function Signal.disconnectAll(signal, side, spared)
	for _, state in signal.connections do
		if (side == nil or state.side == side) and not (spared and state.side and spared[state.side]) then
			disconnect(state)
		end
	end
end

Signal.is = function(value)
	return Datatypes.typeof(value) == "RBXScriptSignal"
end

return Signal
