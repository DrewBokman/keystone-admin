--!nocheck
-- RemoteEvent, UnreliableRemoteEvent, RemoteFunction, BindableEvent and BindableFunction.
local Context = require("../Context")
local Instances = require("../Instances")
local Serializer = require("../Serializer")
local Signal = require("../Signal")
local World = require("../World")

local throw = Context.throw

-- Roblox keeps this many undelivered events per remote, then drops new ones.
local QUEUE_LIMIT = 256
local UNRELIABLE_LIMIT = 1000

--- Whether a remote can bring something from or to a client now. Roblox's do nothing outside of the DataModel.
local function works(record, side, way)
	local fails = record.world.options.movedRemotesFail
	local isMoved = record.moved ~= nil and record.moved[side] ~= nil
	return Instances.visible(record, side) and not (isMoved and (fails == true or fails == way))
end

local function log(world, direction, player, record, arguments)
	table.insert(world.traffic, {
		direction = direction,
		player = player.props.Name,
		remote = Instances.fullName(record),
		arguments = arguments,
		time = world.scheduler.now,
	})
end

--- Delivers an event to a side, or keeps it until that side connects a handler.
local function deliver(record, side, eventName, arguments, reliable)
	if side.dead then
		return
	end
	local world = record.world
	local signal = Instances.signal(record, eventName)
	if Signal.hasConnections(signal, side) or Signal.hasConnections(signal, world.test) then
		Signal.fire(signal, side, table.unpack(arguments, 1, arguments.n))
	elseif reliable then
		record.queues = record.queues or {}
		local queue = record.queues[side] or {}
		record.queues[side] = queue
		if #queue >= QUEUE_LIMIT and record.world.hasBareDevices then
			-- Players that the test moves itself have no client that could listen.
			return
		elseif #queue >= QUEUE_LIMIT then
			world:report(
				"warn",
				`Remote event invocation queue exhausted for {Instances.fullName(record)}; `
					.. `did you forget to implement {eventName}?`,
				"",
				side
			)
			return
		end
		table.insert(queue, arguments)
		signal.connected = function(state)
			local waiting = record.queues[state.side]
			if waiting then
				record.queues[state.side] = nil
				for _, entry in waiting do
					Signal.fire(signal, state.side, table.unpack(entry, 1, entry.n))
				end
			end
		end
	end
end

--- Brings an event to a side. client is the one at either end.
local function send(record, side, client, eventName, arguments, reliable)
	if not reliable and Serializer.size(arguments) > UNRELIABLE_LIMIT then
		record.world:report(
			"error",
			`UnreliableRemoteEvent {Instances.fullName(record)} dropped a payload of more than {UNRELIABLE_LIMIT} bytes`,
			Context.traceback(),
			Context.side
		)
		return
	end
	local wasMoved = record.moved ~= nil and record.moved[client] ~= nil
	-- For a device that is asleep it waits, see Client:sleep.
	table.insert(side.held or record.world.network, function()
		local way = if side == client then "toClient" else "toServer"
		-- What a client moves right after it sent something doesn't matter, unless nothing at all works then.
		local isAway = way == "toServer" and record.world.options.movedRemotesFail ~= true
		if record.world.options.moveDropsSent and not wasMoved and record.moved and record.moved[client] then
			return
		end
		if isAway or works(record, client, way) then
			deliver(record, side, eventName, arguments, reliable)
		end
	end)
end

local function playerSide(world, player, method)
	local record = Instances.record(player)
	if not record or record.class.name ~= "Player" then
		throw(`{method}: player argument must be a Player object`)
	end
	return world:clientOf(record), record
end

local function serverOnly(world, method)
	if not Instances.isServerView(Context.side) then
		throw(`{method} can only be called from the server`)
	end
	return world
end

local function clientOnly(method)
	local side = Context.side
	if side == nil or side.kind ~= "client" then
		throw(`{method} can only be called from the client`)
	end
	return side
end

--- Raises when a script listens on the wrong end of a remote.
local function receivesOn(kind, name)
	if Context.side and Context.side.kind ~= kind and Context.side.kind ~= "test" then
		throw(`{name} can only be used on the {kind}`)
	end
end

local function defineEvents(className, reliable)
	local function toClient(record, side, player, ...)
		-- Someone who already left is ignored, as in the engine.
		if side and Instances.visible(record, record.world.server) then
			local arguments = Serializer.remote(side, ...)
			log(record.world, "client", player, record, arguments)
			send(record, side, side, "OnClientEvent", arguments, reliable)
		end
	end
	Instances.define("methods", className, {
		FireServer = function(record, world, ...)
			world:fireServer(clientOnly("FireServer"), record, reliable, ...)
		end,
		FireClient = function(record, world, player, ...)
			serverOnly(world, "FireClient")
			if player == nil then
				throw("Argument 1 missing or nil")
			end
			local side, target = playerSide(world, player, "FireClient")
			toClient(record, side, target, ...)
		end,
		FireAllClients = function(record, world, ...)
			serverOnly(world, "FireAllClients")
			for _, side in table.clone(world.clients) do
				toClient(record, side, side.player, ...)
			end
		end,
	})
	Instances.fires(`{className}.OnServerEvent {className}.OnClientEvent`)
	Instances.define("getters", className, {
		OnServerEvent = function()
			receivesOn("server", "OnServerEvent")
		end,
		OnClientEvent = function()
			receivesOn("client", "OnClientEvent")
		end,
	})
end
defineEvents("RemoteEvent", true)
defineEvents("UnreliableRemoteEvent", false)

--- Queues a FireServer from a client side, whoever really called it.
function World:fireServer(side, record, reliable, ...)
	if not works(record, side, "toServer") then
		return
	end
	local sent = Serializer.remote(self.server, ...)
	log(self, "server", side.player, record, sent)
	local arguments = table.pack(side.player.proxy, table.unpack(sent, 1, sent.n))
	send(record, self.server, side, "OnServerEvent", arguments, reliable)
end

--- Runs a callback member (OnServerInvoke, OnInvoke, ...) and returns its results to the caller.
local function invoke(record, callbackName, receiver, prepare, returnSide, ...)
	local world = record.world
	local caller = Context.side
	local arguments = prepare(receiver, ...)
	local results, failure
	local function start()
		local callback = record.callbacks and record.callbacks[callbackName]
		if not callback then
			return nil
		end
		-- The handler runs in its own thread, so its errors also show up where they happened.
		world.scheduler:spawn(callback.side, function()
			local outcome = table.pack(xpcall(callback.handler, function(problem)
				return { value = problem, traceback = Context.traceback() }
			end, table.unpack(arguments, 1, arguments.n)))
			if outcome[1] then
				results = prepare(returnSide, table.unpack(outcome, 2, outcome.n))
			else
				failure = outcome[2]
				world:report("error", tostring(failure.value), failure.traceback, callback.side)
			end
		end)
		return true
	end
	-- Without a callback the engine queues the invocation until there is one.
	world.scheduler:waitUntil(`{Instances.fullName(record)}:{callbackName}`, start)
	world.scheduler:waitUntil(`{Instances.fullName(record)}:{callbackName}`, function()
		return results ~= nil or failure ~= nil or receiver ~= nil and receiver.dead or caller and caller.dead
	end)
	if failure then
		throw(tostring(failure.value))
	elseif not results then
		throw("Player left the game while the callback was running")
	end
	return table.unpack(results, 1, results.n)
end

Instances.define("setters", "RemoteFunction", {
	OnServerInvoke = function()
		receivesOn("server", "OnServerInvoke")
	end,
	OnClientInvoke = function()
		receivesOn("client", "OnClientInvoke")
	end,
})
Instances.define("methods", "RemoteFunction", {
	InvokeServer = function(record, world, ...)
		return world:invokeServer(clientOnly("InvokeServer"), record, ...)
	end,
	InvokeClient = function(record, world, player, ...)
		serverOnly(world, "InvokeClient")
		if player == nil then
			throw("Argument 1 missing or nil")
		end
		local side, target = playerSide(world, player, "InvokeClient")
		if not side then
			throw("Player is not in the game")
		end
		log(world, "client", target, record, table.pack(...))
		world.scheduler:wait(0)
		return invoke(record, "OnClientInvoke", side, Serializer.remote, world.server, ...)
	end,
})

function World:invokeServer(side, record, ...)
	log(self, "server", side.player, record, Serializer.remote(self.server, ...))
	self.scheduler:wait(0)
	local function prepare(receiver, ...)
		return Serializer.remote(receiver, ...)
	end
	return invoke(record, "OnServerInvoke", self.server, function(receiver, ...)
		if receiver == self.server then
			local arguments = prepare(receiver, ...)
			return table.pack(side.player.proxy, table.unpack(arguments, 1, arguments.n))
		end
		return prepare(receiver, ...)
	end, side, ...)
end

--- Sends whatever an attacker likes: FireServer from a player, bypassing the client scripts.
--- Handlers run before this returns, up to their first yield.
function World:fireRemote(player, remote, ...)
	local record = assert(Instances.record(remote), "fireRemote: not an instance")
	local side = assert(self:clientOf(Instances.record(player)), "fireRemote: the player is not in the game")
	assert(record.class.name:find("RemoteEvent$"), `fireRemote: {record.class.name} is not a remote event`)
	Context.with(side, function(...)
		self:fireServer(side, record, record.class.name == "RemoteEvent", ...)
	end, ...)
	self:deliverNetwork()
	self:flush()
end

local function invoker(world, player, remote, method)
	local record = assert(Instances.record(remote), `{method}: not an instance`)
	local side = assert(world:clientOf(Instances.record(player)), `{method}: the player is not in the game`)
	assert(record.class.name == "RemoteFunction", `{method}: {record.class.name} is not a RemoteFunction`)
	return side, function(...)
		return world:invokeServer(side, record, ...)
	end
end

--- InvokeServer from a player, bypassing the client scripts. Steps the world until it answers.
function World:invokeRemote(player, remote, ...)
	local side, invokeServer = invoker(self, player, remote, "invokeRemote")
	return self:awaitAs(side, invokeServer, ...)
end

--- The same without waiting, for requests that overlap. The first result is appended to `answers` when it comes.
function World:startRemote(answers, player, remote, ...)
	local side, invokeServer = invoker(self, player, remote, "startRemote")
	self.scheduler:spawn(side, function(...)
		table.insert(answers, (invokeServer(...)))
	end, ...)
end

function World:deliverNetwork()
	local queue = self.network
	self.network = {}
	for _, send in queue do
		send()
	end
end

Instances.define("methods", "BindableEvent", {
	Fire = function(record, _, ...)
		local arguments = Serializer.bindable(...)
		Instances.fire(record, "Event", Context.side, table.unpack(arguments, 1, arguments.n))
	end,
})
Instances.fires("BindableEvent.Event")

Instances.define("methods", "BindableFunction", {
	Invoke = function(record, _, ...)
		return invoke(record, "OnInvoke", nil, function(_, ...)
			return Serializer.bindable(...)
		end, nil, ...)
	end,
})

World.extend({
	setup = function(world)
		world.network = {}
		-- Everything sent through remotes: { direction = "client" | "server", player, remote, arguments }.
		world.traffic = {}
	end,
	step = {
		network = function(world)
			world:deliverNetwork()
		end,
	},
})

return nil
