--!nocheck
--[[
	One virtual place: its DataModel, clock, server and clients.
]]
local fs = require("@lune/fs")

local Api = require("./Api")
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Instances = require("./Instances")
local Mount = require("./Mount")
local Sandbox = require("./Sandbox")
local Scheduler = require("./Scheduler")

local Enum = Datatypes.Enum

local FRAME = 1 / 60
-- 2026-01-01T00:00:00Z
local EPOCH = 1767225600

local World = {}
World.__index = World

-- Modules with a per-world part: { setup = function(world), step = { phase = function(world, dt) } }.
World.extensions = {}

--- Registers an extension. Extensions are set up in registration order.
function World.extend(extension)
	table.insert(World.extensions, extension)
end

local function newSide(world, kind, player)
	return {
		world = world,
		kind = kind,
		name = kind,
		player = player,
		-- Per VM, what its modules returned. The main one goes by "main", others by their Actor.
		modules = {},
		-- The scripts that have run, by full name.
		scripts = {},
		dead = false,
		-- What a client shows outside of the DataModel.
		chat = {},
		bubbles = {},
		notifications = {},
		core = {},
		coreGui = {},
		-- How often its scripts set a property, also to what it was already, and read one.
		writes = 0,
		reads = 0,
		-- How often they called each method of an instance, by its name, and how often something they listen to fired.
		calls = {},
		heard = 0,
	}
end

function World.new(options)
	options = options or {}
	local world = setmetatable({
		options = options,
		-- Everything that went wrong anywhere, uncaught errors and warnings alike:
		-- { kind = "error" | "warn" | "harness", message, traceback, side, time }
		errors = {},
		-- What scripts printed: { kind = "print" | "warn" | "error", message, side, time }
		output = {},
		-- Events that scripts listen to but the harness never fires.
		silentEvents = {},
		instanceCount = 0,
		epoch = options.startTime or EPOCH,
		clients = {},
		services = {},
		configure = options.configure,
	}, World)
	world.scheduler = Scheduler.new(world)
	world.server = newSide(world, "server")
	world.test = newSide(world, "test")
	Context.side = world.test

	local gameRecord = Instances.create(world, "DataModel")
	gameRecord.props.Name = "Game"
	world.gameRecord = gameRecord
	world.game = gameRecord.proxy
	for _, extension in World.extensions do
		if extension.setup then
			extension.setup(world)
		end
	end

	local source = options.src or "src"
	if source:sub(1, 1) ~= "/" then
		-- Relative paths are relative to the repository, two folders above this file.
		source = debug.info(1, "s"):gsub("[^/]+/[^/]+/[^/]+$", "") .. source
	end
	assert(fs.isDir(source), `{source} is not a folder`)
	world.root = Mount.mount(world, source, options.name or "Keystone")
	if options.addons then
		local folder = Instances.build(world, "Folder", { Name = "Addons" }, world.root)
		for name, path in options.addons do
			local full = debug.info(1, "s"):gsub("[^/]+/[^/]+/[^/]+$", "") .. path
			Instances.setParent(Mount.mount(world, full, name), folder)
		end
	end
	Instances.setParent(world.root, Instances.record(world:service("ServerScriptService")))
	world.scheduler:flush()
	return world
end

------------------------------------------------------------------------------------------- bookkeeping

--- Adds to world.output.
function World:record(kind, message, side)
	table.insert(self.output, {
		kind = kind,
		message = message,
		side = if side then side.name else "test",
		time = self.scheduler.now,
	})
end

--- Adds to world.errors and world.output.
function World:report(kind, message, traceback, side)
	self:record(kind, message, side)
	table.insert(self.errors, {
		kind = kind,
		message = message,
		traceback = traceback or "",
		side = if side then side.name else "test",
		time = self.scheduler.now,
	})
end

function World:noteSilentEvent(name)
	if not table.find(self.silentEvents, name) then
		table.insert(self.silentEvents, name)
	end
end

--- Raises when anything went wrong since the last clearErrors. With allowWarnings, warn() is fine.
function World:assertNoErrors(options)
	local lines = {}
	for _, entry in self.errors do
		if entry.kind == "warn" and options and options.allowWarnings then
			continue
		end
		table.insert(
			lines,
			`[{entry.side} {entry.kind} at {string.format("%.2f", entry.time)}s] {entry.message}`
		)
		if entry.traceback ~= "" then
			table.insert(lines, "\t" .. entry.traceback:gsub("\n", "\n\t"))
		end
	end
	if #lines > 0 then
		error(`the world reported problems:\n{table.concat(lines, "\n")}`, 2)
	end
end

--- Forgets the errors so far and returns them.
function World:clearErrors()
	local errors = self.errors
	self.errors = {}
	return errors
end

-- Hooks called by Instances, dispatched to the extensions that want them.
for _, name in { "propertyChanged", "treeChanged", "beforeRemoved", "destroyed", "tagChanged" } do
	World[name] = function(self, ...)
		for _, extension in World.extensions do
			if extension[name] then
				extension[name](self, ...)
			end
		end
	end
end

--------------------------------------------------------------------------------------------- services

--- The service instance. `special` allows classes that are not marked as services.
function World:service(name, special)
	local record = self.services[name]
	if not record then
		local class = Api.classes[name]
		if not class or not (class.service or special) then
			return nil
		end
		record = Instances.create(self, name)
		self.services[name] = record
		if not special then
			Instances.setParent(record, self.gameRecord)
			record.parentLocked = true
			record.restricted = name == "CoreGui"
		end
	end
	return record.proxy
end

function World:serviceRecord(name)
	return Instances.record(self:service(name))
end

------------------------------------------------------------------------------------------------- time

--- Runs one phase of the frame in every extension that has it, then what it caused.
local function phase(world, name, dt)
	for _, extension in World.extensions do
		local handler = extension.step and extension.step[name]
		if handler then
			handler(world, dt)
		end
	end
	world.scheduler:flush()
end

--- Advances time by one frame of the given length (a 60th of a second by default).
function World:step(dt)
	dt = dt or FRAME
	assert(not self.stepping, "Harness: world:step cannot be called from a script")
	self.stepping = true
	local scheduler = self.scheduler
	scheduler:flush()
	scheduler.now += dt
	scheduler.frame += 1
	for _, name in { "input", "render", "simulate", "network", "heartbeat" } do
		phase(self, name, dt)
	end
	scheduler:runTimers()
	scheduler:flush()
	phase(self, "finish", dt)
	self.stepping = false
	return self
end

--- Advances time in steps of a 60th of a second.
function World:run(seconds, frame)
	frame = frame or FRAME
	for _ = 1, math.max(1, math.ceil(seconds / frame - 1e-6)) do
		self:step(frame)
	end
	return self
end

--- Runs deferred events and threads without advancing time.
function World:flush()
	self.scheduler:flush()
	return self
end

--- Steps until the predicate is truthy and returns its value. Raises after `timeout` seconds.
function World:waitFor(predicate, timeout, what)
	local deadline = self.scheduler.now + (timeout or 10)
	while true do
		local value = predicate()
		if value then
			return value
		elseif self.scheduler.now >= deadline then
			error(`timed out after {timeout or 10}s waiting for {what or "a condition"}`, 2)
		end
		self:step()
	end
end

--- Runs a function that may yield, stepping the world until it returns. Errors propagate.
function World:await(callback, ...)
	return self:awaitAs(self.test, callback, ...)
end

function World:awaitAs(side, callback, ...)
	assert(not self.stepping, "Harness: world:await cannot be called from a script")
	local results
	local arguments = table.pack(...)
	local thread = self.scheduler:spawn(side, function()
		results = table.pack(xpcall(callback, function(problem)
			return { value = problem }
		end, table.unpack(arguments, 1, arguments.n)))
	end)
	self.scheduler:flush()
	local deadline = self.scheduler.now + 120
	while not results do
		if side.dead or coroutine.status(thread) == "dead" then
			error("the awaited function was cancelled", 2)
		elseif self.scheduler.now >= deadline then
			error("the awaited function did not finish within 120 virtual seconds", 2)
		end
		self:step()
	end
	if not results[1] then
		local failure = results[2]
		error(if type(failure) == "table" then failure.value else failure, 0)
	end
	return table.unpack(results, 2, results.n)
end

---------------------------------------------------------------------------------------------- scripts

local SERVER_CONTAINERS = { "ServerScriptService", "Workspace" }

local function isEnabled(record)
	return Instances.read(record, "Enabled", record.side) ~= false
end

local function runsOn(record, side)
	if not isEnabled(record) or not record.source then
		return false
	end
	local class = record.class.name
	if class == "LocalScript" then
		if side.kind ~= "client" then
			return false
		end
		local current = record.parent
		while current do
			if
				current.privateTo == side.player
				or current == Instances.record(side.player.props.Character)
			then
				return true
			end
			current = current.parent
		end
		return false
	elseif class ~= "Script" then
		return false
	end
	local context = Instances.read(record, "RunContext", side)
	if side.kind == "client" then
		return context == Enum.RunContext.Client
	end
	if context == Enum.RunContext.Client then
		return false
	end
	for _, name in SERVER_CONTAINERS do
		if Instances.isDescendantOf(record, side.world:serviceRecord(name)) then
			return true
		end
	end
	return false
end

--- Starts every script under the root that belongs on this side and is not running yet.
function World:startScripts(side, root)
	local function consider(record)
		if
			side.running[record]
			or record.class.name == "ModuleScript"
			or not Api.isA(record.class, "BaseScript")
		then
			return
		end
		if not Instances.visible(record, side) or not runsOn(record, side) then
			return
		end
		side.running[record] = true
		Sandbox.run(side, record)
	end
	consider(root)
	Instances.descend(root, consider)
end

World.extend({
	-- Scripts that appear, or move into view, after a side has booted.
	treeChanged = function(world, record)
		if not record.parent then
			return
		end
		for _, side in { world.server, table.unpack(world.clients) } do
			if side.running and not side.dead then
				local hasScript = Api.isA(record.class, "BaseScript")
				if not hasScript then
					Instances.descend(record, function(child)
						hasScript = hasScript or Api.isA(child.class, "BaseScript")
					end)
				end
				if hasScript then
					world.scheduler:enqueue(side, function()
						world:startScripts(side, record)
					end, nil, "script start")
				end
			end
		end
	end,
	propertyChanged = function(world, record, name)
		if
			(name == "Enabled" or name == "Disabled")
			and Api.isA(record.class, "BaseScript")
			and record.parent
		then
			for _, side in { world.server, table.unpack(world.clients) } do
				if side.running then
					world:startScripts(side, record)
				end
			end
		end
	end,
})

--- Runs the server scripts.
function World:bootServer()
	assert(not self.server.running, "the server is already running")
	self.server.running = {}
	self:startScripts(self.server, self.gameRecord)
	self.scheduler:flush()
	return self
end

--- The globals of server scripts: world:env().Instance, world:env().workspace, ...
function World:env()
	return Sandbox.globals(self, self.server)
end

--- Requires a module on the server, in the module cache that its scripts share.
function World:require(module)
	return self:awaitAs(self.server, function()
		return Sandbox.require(self.server, module)
	end)
end

--- Runs source text as a server script would, stepping the world until it returns.
function World:execute(source, ...)
	return self:awaitAs(self.server, Sandbox.load(self, self.server, source), ...)
end

--- Creates the side of a player. Its scripts start with bootClient.
function World:newClientSide(player)
	local side = newSide(self, "client", player)
	side.name = player.props.Name
	table.insert(self.clients, side)
	return side
end

function World:clientOf(player)
	for _, side in self.clients do
		if side.player == player then
			return side
		end
	end
	return nil
end

--- Ends a client: its threads and handlers never run again.
function World:closeClientSide(side)
	side.dead = true
	table.remove(self.clients, table.find(self.clients, side))
end

--- Shuts the server down the way Roblox does: BindToClose callbacks get up to 30 seconds.
function World:shutdown()
	local callbacks = self.closeCallbacks or {}
	local remaining = #callbacks
	for _, entry in callbacks do
		self.scheduler:spawn(entry.side, function()
			local ok, problem = pcall(entry.handler)
			remaining -= 1
			if not ok then
				error(problem, 0)
			end
		end)
	end
	local deadline = self.scheduler.now + 30
	while remaining > 0 and self.scheduler.now < deadline do
		self:step()
	end
	return remaining == 0
end

return World
