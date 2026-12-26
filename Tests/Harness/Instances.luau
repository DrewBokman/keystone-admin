--!nocheck
--[[
	Instances: properties, methods, events, the tree, attributes and tags.

	Scripts hold userdata proxies. All state is in the record behind a proxy (Instances.record). Every
	access is checked against the Roblox API description, so members that do not exist, are read only,
	have another type or need more capabilities fail the way they do in the engine. What exists in Roblox
	but not here fails with "Harness: X.Y not implemented".

	There is one tree for the whole world. What makes clients different:
	  * a record made by a client belongs to that side, and nobody else sees it;
	  * a client that writes to a shared instance only changes its own view (record.overlays);
	  * a client that moves a shared instance only does so for itself (record.moved, and guests of the new parent),
	    until the server moves or destroys it;
	  * containers such as ServerStorage look empty to clients, and private ones (PlayerGui) are only
	    visible to the server and their player.

	Behaviour per class is registered in these tables, keyed by class name, then member:
	  methods.Class.Name = function(record, world, ...)
	  getters.Class.Name = function(record, world)
	  setters.Class.Name = function(record, value, world)      stores the value itself, if anywhere
	  changed.Class.Name = function(record, value, old, world, audience) runs after a property changed
	  created.Class = function(record, world)
	  parented.Class = function(record, world, parent, old)

	A script ends on a client when it is destroyed there. Nobody knows everything about what a client moves itself, so
	these options of Harness.new turn around what is taken for likely:
	  nilScriptsEnd = seconds        a script that left the DataModel ends that much later, instead of going on
	  nilActorsEnd = seconds         the same for a script in an Actor
	  movedRemotesFail = true        a remote that the client moved does nothing. "toServer" or "toClient" for one way
	  moveDropsSent = true           what was sent through a remote right before the client moved it gets lost
	  movedAttributesFail = true     attributes that the server sets on what the client moved don't get there
	  destroySparesMoved = true      what the client moved stays there when the server destroys it
]]
local Api = require("./Api")
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Signal = require("./Signal")

local throw = Context.throw
local typeof = Datatypes.typeof
local descend

local Instances = {
	methods = {},
	getters = {},
	setters = {},
	changed = {},
	created = {},
	parented = {},
	-- Events the harness fires. Connecting to any other is noted in world.silentEvents.
	fired = {},
}

local records = setmetatable({}, { __mode = "k" })
local NIL = newproxy(false)
Instances.NIL = NIL

--- The record behind an instance, or nil for other values.
function Instances.record(value)
	return records[value]
end

--- Adds entries to one of the behaviour tables. Class names may be joined with "|".
function Instances.define(kind: string, classNames: string, entries)
	for className in classNames:gmatch("[^|]+") do
		assert(Api.classes[className], className)
		local target = Instances[kind]
		if type(entries) == "function" then
			target[className] = entries
			continue
		end
		target[className] = target[className] or {}
		for name, entry in entries do
			assert(Api.classes[className].members[name], `{className}.{name} is not in the API`)
			target[className][name] = entry
		end
	end
end

--- Declares which events the harness fires, as "Class.Event" strings.
function Instances.fires(names)
	for name in names:gmatch("%S+") do
		local className, event = name:match("^(%w+)%.(%w+)$")
		local member = Api.classes[className] and Api.classes[className].members[event]
		assert(member and member.kind == "event", `{name} is not an event`)
		Instances.fired[member] = true
	end
end

local caches = {}

--- Finds the behaviour for a member on the class or the nearest superclass that has one.
local function lookup(kind, class, name)
	local cache = caches[kind]
	if not cache then
		cache = {}
		caches[kind] = cache
	end
	local byClass = cache[class]
	if not byClass then
		byClass = {}
		cache[class] = byClass
	end
	local found = byClass[name]
	if found == nil then
		found = false
		local current = class
		while current do
			local entries = Instances[kind][current.name]
			if entries and entries[name] then
				found = entries[name]
				break
			end
			current = current.super
		end
		byClass[name] = found
	end
	return found
end

--- Runs the class-level hooks of every class in the ancestry, base class first.
local function runHooks(kind, record, ...)
	local chain = record.class[kind .. "Chain"]
	if not chain then
		chain = {}
		local current = record.class
		while current do
			if Instances[kind][current.name] then
				table.insert(chain, 1, Instances[kind][current.name])
			end
			current = current.super
		end
		record.class[kind .. "Chain"] = chain
	end
	for _, hook in chain do
		hook(record, record.world, ...)
	end
end

--- Records and raises the use of something that Roblox has and the harness does not.
function Instances.unsupported(world, what)
	local message = `Harness: {what} not implemented`
	world:report("harness", message, Context.traceback(), Context.side)
	return throw(message)
end
local unsupported = Instances.unsupported

------------------------------------------------------------------------------------------ visibility

local function isServerView(side)
	return side == nil or side.kind ~= "client"
end

--- Whether a side can see this record, given that it sees the parent.
local function visibleHere(record, side)
	if side == nil or side.kind == "test" then
		return true
	end
	if record.side and record.side ~= side then
		return false
	end
	if side.kind == "client" then
		if record.hidden and record.hidden[side] or record.moved and record.moved[side] then
			return false
		elseif record.privateTo and record.privateTo ~= side.player then
			return false
		elseif
			record.class.name == "Camera"
			and not record.side
			and not (record.parent and record.parent.class.name == "Workspace")
		then
			-- Roblox sends none, such as those in accessories from the catalog.
			return false
		end
		local parent = record.parent
		if parent and parent.serverOnly then
			return false
		end
	end
	return true
end
Instances.visibleHere = visibleHere

--- The parent that a record has for a side.
local function parentOf(record, side)
	if side and side.kind == "client" then
		if record.hidden and record.hidden[side] then
			return nil
		elseif record.moved and record.moved[side] then
			return record.moved[side]
		end
	end
	return record.parent
end

--- The children that a side sees.
local function childrenOf(record, side)
	local guests = side and record.guests and record.guests[side]
	local children = {}
	for _, child in record.children do
		if visibleHere(child, side) then
			table.insert(children, child)
		end
	end
	return if guests then table.move(guests, 1, #guests, #children + 1, children) else children
end

--- Whether a side can reach this instance in the tree.
function Instances.visible(record, side): boolean
	if side == nil or side.kind == "test" then
		return true
	end
	local current = record
	while current do
		if not (current.moved and current.moved[side]) and not visibleHere(current, side) then
			return false
		elseif current.class.name == "DataModel" then
			return true
		end
		current = parentOf(current, side)
	end
	return false
end

local function audienceOf(record)
	if record.side then
		return record.side
	end
	return nil
end

---------------------------------------------------------------------------------------------- signals

local function eventOf(record, member)
	local signal = record.signals[member.name]
	if not signal then
		signal = Signal.new(record.world, `{record.class.name}.{member.name}`)
		record.signals[member.name] = signal
		if not Instances.fired[member] then
			signal.connected = function()
				record.world:noteSilentEvent(signal.name)
			end
		end
	end
	return signal
end

--- The signal for an event of the record.
function Instances.signal(record, name)
	return eventOf(record, record.class.members[name])
end

--- Fires an event if somebody may be listening.
function Instances.fire(record, name, audience, ...)
	local signal = record.signals[name]
	if signal and #signal.connections > 0 then
		Signal.fire(signal, audience, ...)
	end
end
local fire = Instances.fire

------------------------------------------------------------------------------------------ properties

--- Reads a property the way a side sees it, without security checks or getters.
--- The second result is false when its value is not known.
local function lookupValue(record, name, side)
	local overlays = record.overlays
	if overlays then
		local overlay = overlays[side or Context.side]
		local value = overlay and overlay[name]
		if value ~= nil then
			return if value == NIL then nil else value, true
		end
	end
	local value = record.props[name]
	if value ~= nil then
		return if value == NIL then nil else value, true
	end
	local member = record.class.members[name]
	return Api.default(record.class, member)
end

local function read(record, name, side)
	return (lookupValue(record, name, side))
end
Instances.read = read

--- Reads a property including computed ones. For harness code.
function Instances.get(record, name)
	local getter = lookup("getters", record.class, name)
	if getter then
		return getter(record, record.world)
	end
	return read(record, name)
end

--- Tells listeners and hooks that a property has a new value.
function Instances.notify(record, name, value, old, audience)
	audience = audience or audienceOf(record)
	local signal = record.propertySignals and record.propertySignals[name]
	if signal then
		Signal.fire(signal, audience)
	end
	if Api.isA(record.class, "ValueBase") then
		if name == "Value" then
			fire(record, "Changed", audience, value)
		end
	else
		fire(record, "Changed", audience, name)
	end
	local hook = lookup("changed", record.class, name)
	if hook then
		hook(record, value, old, record.world, audience)
	end
	record.world:propertyChanged(record, name)
end

-- What a client may change on its own character for everyone, because it simulates it.
local SIMULATED = {
	CFrame = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
	Jump = true,
	Sit = true,
	PlatformStand = true,
	MoveDirection = true,
}

-- Movement arrives from the simulation of a client without telling the scripts of anyone else. That it is so
-- on the server is only known from other developers, so options.movementFiresSignals turns it around.
local MOVEMENT = { CFrame = true, AssemblyLinearVelocity = true, AssemblyAngularVelocity = true }

local function replicates(record, name, side)
	if not SIMULATED[name] or not side.player or record.world:isServerAuthority() then
		return false
	end
	local character = side.player.props.Character
	return character ~= nil and character ~= NIL and Instances.isDescendantOf(record, records[character])
end

--- Stores a property value. Fires change events when it differs from the old one.
--- Returns whether it changed.
local function store(record, name, value)
	local side = Context.side
	local stored = if value == nil then NIL else value
	local isForeign = side ~= nil and side.kind == "client" and record.side ~= side
	if isForeign and not replicates(record, name, side) then
		if read(record, name, side) == value then
			return false
		end
		record.overlays = record.overlays or {}
		record.overlays[side] = record.overlays[side] or {}
		local old = read(record, name, side)
		record.overlays[side][name] = stored
		Instances.notify(record, name, value, old, side)
		return true
	end
	local old = read(record, name)
	if record.overlays then
		-- What the server sends replaces whatever clients had set locally.
		for _, overlay in record.overlays do
			overlay[name] = nil
		end
	end
	record.props[name] = stored
	if old == value then
		return false
	end
	local isQuiet = isForeign and MOVEMENT[name] and not record.world.options.movementFiresSignals
	Instances.notify(record, name, value, old, if isQuiet then side else nil)
	return true
end
Instances.store = store

--- Sets a property from harness code: no checks, but change events and hooks run.
function Instances.set(record, name, value)
	local previous = Context.side
	-- Writes by the engine are authoritative: they never create a client's local override.
	Context.side = record.side
	local changed = store(record, name, value)
	Context.side = previous
	return changed
end

--- Checks and converts a value for a property or parameter type.
--- Returns whether it fits, and the value to use.
local function convert(category, kind, value)
	if category == "Primitive" then
		if kind == "bool" then
			return type(value) == "boolean", value
		elseif kind == "string" then
			if type(value) == "string" then
				return true, value
			elseif type(value) == "number" then
				return true, tostring(value)
			end
			return false
		elseif kind == "null" then
			return true, value
		end
		local number = if type(value) == "number"
			then value
			elseif type(value) == "string" then tonumber(value)
			else nil
		if not number then
			return false
		elseif kind == "float" then
			return true, Datatypes.f32(number)
		elseif kind == "int" then
			return true, Datatypes.trunc(number)
		elseif kind == "int64" then
			return true, if number ~= number then 0 else (math.modf(number)) + 0
		end
		return true, number
	elseif category == "Enum" then
		local item = Datatypes.toEnum(value, kind)
		return item ~= nil, item
	elseif category == "Class" then
		if value == nil then
			return true, nil
		end
		local record = records[value]
		return record ~= nil and Api.isA(record.class, kind), value
	elseif category == "Group" then
		if kind == "Variant" or kind == "Tuple" then
			return true, value
		end
		return typeof(value) == "table", value
	end
	-- DataType
	if kind == "ContentId" or kind == "ProtectedString" or kind == "BinaryString" then
		return type(value) == "string", value
	elseif kind == "Content" then
		if type(value) == "string" then
			return true, Datatypes.Content.fromUri(value)
		end
		return typeof(value) == "Content", value
	elseif kind == "Function" then
		return type(value) == "function", value
	elseif kind == "User" then
		if records[value] and records[value].class.name == "Player" then
			return true, records[value].props.UserId
		end
		return type(value) == "number", value
	elseif kind == "CoordinateFrame" or kind == "OptionalCoordinateFrame" then
		return typeof(value) == "CFrame", value
	elseif kind == "Instances" then
		if typeof(value) ~= "table" then
			return false
		end
		for _, entry in value do
			if not records[entry] then
				return false
			end
		end
		return true, value
	end
	return typeof(value) == kind, value
end
Instances.convert = convert

local TYPE_NAMES = { bool = "boolean", int = "number", int64 = "number", float = "number", double = "number" }

local function describeType(category, kind)
	if category == "Enum" then
		return `Enum.{kind}`
	end
	return TYPE_NAMES[kind] or kind
end

local function capabilityError(name, security)
	throw(`The current thread cannot access '{name}' (lacking capability {Api.capability(security)})`)
end

local function setProperty(record, member, value)
	local name = member.name
	if member.write ~= "-" then
		capabilityError(name, member.write)
	elseif member.readOnly then
		throw(`Unable to assign property {name}. Property is read only`)
	elseif member.notScriptable then
		throw(`Unable to assign property {name}. Property is not scriptable`)
	end
	if name == "Parent" then
		if value ~= nil and not records[value] then
			throw(`invalid argument #3 (Instance expected, got {typeof(value)})`)
		end
		Instances.setParent(record, records[value], true)
		return
	end
	local ok, converted = true, value
	if
		value == nil
		and member.category == "DataType"
		and select(1, Api.default(record.class, member)) == nil
	then
		-- Optional types, such as CustomPhysicalProperties.
		converted = nil
	else
		ok, converted = convert(member.category, member.type, value)
	end
	if not ok then
		throw(
			`Unable to assign property {name}. {describeType(member.category, member.type)} expected, got {typeof(
				value
			)}`
		)
	end
	local setter = lookup("setters", record.class, name)
	if setter then
		setter(record, converted, record.world)
	else
		store(record, name, converted)
	end
end

local function getProperty(record, member)
	local name = member.name
	if member.read ~= "-" then
		capabilityError(name, member.read)
	elseif member.notScriptable then
		throw(`{name} is not a scriptable property of {record.class.name}`)
	end
	local getter = lookup("getters", record.class, name)
	if getter then
		return getter(record, record.world)
	end
	local value, known = lookupValue(record, name)
	if not known or value == nil and member.readOnly and member.category == "Class" then
		if record.props[name] == nil then
			if not record.world.options.guessDefaults then
				unsupported(record.world, `{record.class.name}.{name}`)
			elseif value == nil and member.category == "Enum" then
				local enum = Datatypes.Enum[member.type]
				return enum:FromValue(0) or enum:GetEnumItems()[1]
			end
		end
	end
	return value
end

--------------------------------------------------------------------------------------------- methods

--- Wraps an implementation with the checks the engine does on self and the arguments.
--- The name of each method that scripts can get.
local methodNames = setmetatable({}, { __mode = "k" })

local function wrapMethod(class, member, implementation)
	local name, params = member.name, member.params
	local function original(...)
		local self = (...)
		local record = records[self]
		if not record or not record.class.members[name] then
			throw(`Expected ':' not '.' calling member function {name}`)
		end
		local arguments = table.pack(select(2, ...))
		for index, param in params do
			local value = arguments[index]
			if param.type == "Tuple" then
				break
			elseif value == nil then
				-- Trailing optional parameters may be left out. Instances may be nil unless missing.
				if not param.optional and param.type ~= "Variant" then
					if param.category ~= "Class" or index > arguments.n then
						throw(`Argument {index} missing or nil`)
					end
				end
			else
				local ok, converted = convert(param.category, param.type, value)
				if not ok then
					throw(
						`invalid argument #{index} to '{name}' ({describeType(param.category, param.type)} `
							.. `expected, got {typeof(value)})`
					)
				end
				arguments[index] = converted
				arguments.n = math.max(arguments.n, index)
			end
		end
		return implementation(
			record,
			record.world,
			table.unpack(arguments, 1, math.max(arguments.n, #params))
		)
	end
	local function method(...)
		local side = Context.side
		if side then
			side.calls[name] = (side.calls[name] or 0) + 1
		end
		local hook = side and side.hooks and side.hooks[name]
		if hook then
			return hook(original, ...)
		end
		return original(...)
	end
	methodNames[method] = name
	return method
end

--- What takes the place of a method on a side, or nil. See Client:hook.
function Instances.hookOf(side, method)
	return side and side.hooks and (side.hooks[method] or side.hooks[methodNames[method]])
end

local wrappers = {}
local function methodOf(record, member)
	local class = record.class
	local byClass = wrappers[class]
	if not byClass then
		byClass = {}
		wrappers[class] = byClass
	end
	local wrapper = byClass[member.name]
	if not wrapper then
		local implementation = lookup("methods", class, member.name)
		wrapper = wrapMethod(class, member, implementation or function(target, world)
			unsupported(world, `{target.class.name}:{member.name}`)
		end)
		byClass[member.name] = wrapper
	end
	return wrapper
end

----------------------------------------------------------------------------------------------- proxy

local function findChild(record, name)
	local side = Context.side
	for _, child in record.children do
		if child.props.Name == name and visibleHere(child, side) then
			return child
		end
	end
	for _, child in side and record.guests and record.guests[side] or {} do
		if child.props.Name == name then
			return child
		end
	end
	return nil
end

--- What a spec that knows nothing of hidden names means by one, when there is nothing with it: the child that has the name
--- which this stands for in this world. Only for specs, since the code under test has to ask for the right one.
local function findRenamed(record, name)
	local find = record.world.findRenamed
	return if find then find(record, name, findChild) else nil
end

local function fullName(record)
	if record.class.name == "DataModel" then
		return record.props.Name
	end
	local parts = { read(record, "Name") }
	local current = record.parent
	while current and current.class.name ~= "DataModel" do
		table.insert(parts, 1, read(current, "Name"))
		current = current.parent
	end
	return table.concat(parts, ".")
end
Instances.fullName = fullName

local function invalidMember(record, key)
	throw(`{tostring(key)} is not a valid member of {record.class.name} "{fullName(record)}"`)
end

--- CoreGui can be fetched by any script, but only Roblox's own may touch it.
local function checkRestricted(record)
	local side = Context.side
	if side and side.kind ~= "test" then
		capabilityError(record.class.name, "R")
	end
end

--- Simulation functions can be run again after a misprediction, so they may only use what rolls back.
local function checkSimulation(record, member)
	if Context.simulating and not member.simulated then
		throw(
			`{record.class.name}.{member.name} has no simulation access, so it can't be used in a function `
				.. "bound with RunService:BindToSimulation"
		)
	end
end

local function index(self, key)
	local record = records[self]
	if record.restricted then
		checkRestricted(record)
	end
	local member = record.class.members[key]
	if member then
		checkSimulation(record, member)
		if member.kind == "property" then
			if Context.side then
				Context.side.reads += 1
			end
			return getProperty(record, member)
		elseif member.read ~= "-" then
			capabilityError(key, member.read)
		elseif member.kind == "method" then
			return methodOf(record, member)
		elseif member.kind == "event" then
			if member.name == "childAdded" then
				return Instances.signal(record, "ChildAdded").proxy
			end
			local hook = lookup("getters", record.class, key)
			if hook then
				hook(record, record.world)
			end
			return eventOf(record, member).proxy
		end
		throw(
			`{key} is a callback member of {record.class.name}; you can only set the callback value, get is not available`
		)
	end
	local child = type(key) == "string" and (findChild(record, key) or findRenamed(record, key))
	if child then
		return child.proxy
	end
	return invalidMember(record, key)
end

local function newindex(self, key, value)
	local record = records[self]
	if record.restricted then
		checkRestricted(record)
	end
	local member = record.class.members[key]
	if not member then
		if type(key) == "string" and findChild(record, key) then
			throw(`{key} is not a valid member of {record.class.name} "{fullName(record)}"`)
		end
		invalidMember(record, key)
	end
	checkSimulation(record, member)
	if member.kind == "property" then
		if Context.side then
			Context.side.writes += 1
		end
		setProperty(record, member, value)
	elseif member.kind == "callback" then
		if member.write ~= "-" then
			capabilityError(key, member.write)
		elseif value ~= nil and type(value) ~= "function" then
			throw(`Unable to assign callback {key}. function expected, got {typeof(value)}`)
		end
		local check = lookup("setters", record.class, key)
		if check then
			check(record, value, record.world)
		end
		record.callbacks = record.callbacks or {}
		record.callbacks[key] = if value then { handler = value, side = Context.side } else nil
	else
		throw(`{key} cannot be assigned to`)
	end
end

local function toString(self)
	return read(records[self], "Name")
end

--- Creates a record and its proxy without going through Instance.new's checks.
function Instances.create(world, className: string, side)
	local class = assert(Api.classes[className], className)
	local proxy = newproxy(true)
	local meta = getmetatable(proxy)
	meta.__index = index
	meta.__newindex = newindex
	meta.__tostring = toString
	meta.__metatable = "Instance"
	world.instanceCount += 1
	local record = {
		id = world.instanceCount,
		proxy = proxy,
		class = class,
		world = world,
		props = { Name = className, ClassName = className },
		children = {},
		signals = {},
		side = side,
	}
	records[proxy] = record
	runHooks("created", record)
	return record
end

-- Classes whose new instances are not named after the class.
local FIRST_NAMES = {
	BlockMesh = "Mesh",
	BodyColors = "Body Colors",
	FileMesh = "Mesh",
	Pants = "Clothing",
	Shirt = "Clothing",
	ShirtGraphic = "Shirt Graphic",
	SpecialMesh = "Mesh",
}

--- Instance.new for a side.
function Instances.new(world, className, side, parent)
	if type(className) ~= "string" then
		throw(`invalid argument #1 to 'new' (string expected, got {typeof(className)})`)
	end
	local class = Api.classes[className]
	if not class or not class.creatable then
		throw(`Unable to create an Instance of type "{className}"`)
	end
	if parent ~= nil and not records[parent] then
		throw(`invalid argument #2 to 'new' (Instance expected, got {typeof(parent)})`)
	end
	local record = Instances.create(world, className, if side and side.kind == "client" then side else nil)
	record.props.Name = FIRST_NAMES[className] or if Api.isA(class, "ValueBase") then "Value" else className
	if parent then
		Instances.setParent(record, records[parent], true)
	end
	return record
end

------------------------------------------------------------------------------------------------ tree

--- Whether a record is somewhere below another one, for a side if it is given.
function Instances.isDescendantOf(record, ancestor, side): boolean
	local current = parentOf(record, side)
	while current do
		if current == ancestor then
			return true
		end
		current = parentOf(current, side)
	end
	return false
end

--- The Actor that an instance is, or is in. Its scripts share a VM of their own.
function Instances.actorOf(record)
	local current = record
	while current and current.class.name ~= "Actor" do
		current = current.parent
	end
	return current
end

--- Calls back for the record's descendants, depth first, parents before children.
function descend(record, callback, side)
	for _, child in if side then childrenOf(record, side) else table.clone(record.children) do
		callback(child)
		descend(child, callback, side)
	end
end
Instances.descend = descend

--- Who hears that a child was added or removed: everyone who can see both.
local function treeAudience(child)
	return function(side)
		return visibleHere(child, side)
	end
end

--- Undoes that a client moved a record.
local function forgetMove(record, side)
	local parent = record.moved and record.moved[side]
	if parent then
		record.moved[side] = nil
		table.remove(parent.guests[side], table.find(parent.guests[side], record))
	end
end

--- Tells a client that a record has another parent for it.
local function noteMove(record, side, old, parent)
	local proxy = if parent then parent.proxy else nil
	if old then
		fire(old, "ChildRemoved", side, record.proxy)
	end
	if parent then
		fire(parent, "ChildAdded", side, record.proxy)
		local current = parent
		while current do
			fire(current, "DescendantAdded", side, record.proxy)
			current = parentOf(current, side)
		end
	end
	fire(record, "AncestryChanged", side, record.proxy, proxy)
	descend(record, function(descendant)
		fire(descendant, "AncestryChanged", side, record.proxy, proxy)
	end, side)
	record.world:treeChanged(record)
end

--- Ends a script on a client. Nothing that it started or listens with goes on.
local function endScript(record, side)
	if side.running and side.running[record] then
		record.ended = record.ended or {}
		record.ended[side] = true
	end
end

local function hideFromClient(record, side)
	local old = parentOf(record, side)
	forgetMove(record, side)
	record.hidden = record.hidden or {}
	record.hidden[side] = true
	if old then
		noteMove(record, side, old, nil)
	end
	-- What becomes of scripts that aren't in the DataModel any more.
	local options = record.world.options
	local function consider(script)
		local seconds = if Instances.actorOf(script) then options.nilActorsEnd else options.nilScriptsEnd
		if seconds and side.running and side.running[script] then
			record.world.scheduler:delay(record.world.test, seconds, function()
				endScript(script, side)
			end)
		end
	end
	consider(record)
	descend(record, consider, side)
end

--- Moves an instance of the server for one client only.
local function moveOnClient(record, parent, side)
	local old = parentOf(record, side)
	if old == parent then
		return
	end
	forgetMove(record, side)
	if record.hidden then
		record.hidden[side] = nil
	end
	if parent ~= record.parent then
		record.moved = record.moved or {}
		record.moved[side] = parent
		parent.guests = parent.guests or {}
		parent.guests[side] = parent.guests[side] or {}
		table.insert(parent.guests[side], record)
	end
	noteMove(record, side, old, parent)
end

--- Destroys an instance of the server for one client only.
local function destroyOnClient(record, side)
	local below = { record }
	descend(record, function(descendant)
		table.insert(below, descendant)
	end, side)
	for _, each in below do
		fire(each, "Destroying", side)
	end
	hideFromClient(record, side)
	for _, each in below do
		for _, group in { each.signals, each.propertySignals or {}, each.attributeSignals or {} } do
			for _, signal in group do
				Signal.disconnectAll(signal, side)
			end
		end
		endScript(each, side)
	end
end

--- Moves a record. `checked` applies the rules for scripts (locks, cycles, client permissions).
function Instances.setParent(record, parent, checked)
	local old = record.parent
	local side = Context.side
	if checked then
		if parent and parent.restricted then
			checkRestricted(parent)
		elseif record.parentLocked and parent ~= old then
			local name = read(record, "Name")
			throw(
				`The Parent property of {name} is locked, current parent: {if old
					then read(old, "Name")
					else "NULL"}, `
					.. `new parent {if parent then read(parent, "Name") else "NULL"}`
			)
		elseif parent == record then
			throw(`Attempt to set {fullName(record)} as its own parent`)
		elseif parent and Instances.isDescendantOf(parent, record) then
			throw(
				`Attempt to set parent of {fullName(record)} to {fullName(parent)} would result in circular reference`
			)
		elseif parent and parent.destroyed then
			-- The engine allows it, but everything parented to a destroyed instance is lost.
			record.world:report(
				"error",
				`Something was parented to the destroyed instance {read(parent, "Name")}`,
				Context.traceback(),
				side
			)
		end
		if side and side.kind == "client" and record.side ~= side and parent ~= old then
			local isTool = Api.isA(record.class, "BackpackItem")
			if parent == nil then
				hideFromClient(record, side)
				return
			elseif not isTool then
				if Api.isA(record.class, "GuiBase") or Api.isA(record.class, "PVInstance") then
					unsupported(
						record.world,
						`moving {fullName(record)} (created by the server) to another parent from a client`
					)
				end
				moveOnClient(record, parent, side)
				return
			end
		end
	end
	if parent == old then
		return
	end

	local world = record.world
	if old then
		local audience = treeAudience(record)
		local current = old
		while current do
			fire(current, "DescendantRemoving", audience, record.proxy)
			if current.signals.DescendantRemoving then
				descend(record, function(descendant)
					fire(current, "DescendantRemoving", audience, descendant.proxy)
				end)
			end
			current = current.parent
		end
		world:beforeRemoved(record)
		table.remove(old.children, table.find(old.children, record))
		fire(old, "ChildRemoved", audience, record.proxy)
	end
	record.parent = parent
	-- For whoever keeps a list of what is somewhere.
	record.world.treeVersion = (record.world.treeVersion or 0) + 1
	if parent then
		record.hidden = nil
		for moved in table.clone(record.moved or {}) do
			forgetMove(record, moved)
		end
		table.insert(parent.children, record)
		local audience = treeAudience(record)
		fire(parent, "ChildAdded", audience, record.proxy)
		local current = parent
		while current do
			fire(current, "DescendantAdded", audience, record.proxy)
			if current.signals.DescendantAdded then
				descend(record, function(descendant)
					fire(current, "DescendantAdded", audience, descendant.proxy)
				end)
			end
			current = current.parent
		end
	end
	local audience = audienceOf(record)
	local parentProxy = if parent then parent.proxy else nil
	fire(record, "AncestryChanged", audience, record.proxy, parentProxy)
	descend(record, function(descendant)
		fire(descendant, "AncestryChanged", audience, record.proxy, parentProxy)
	end)
	fire(record, "Changed", audience, "Parent")
	if record.propertySignals and record.propertySignals.Parent then
		Signal.fire(record.propertySignals.Parent, audience)
	end
	runHooks("parented", record, parent, old)
	world:treeChanged(record, old)
end

--- Destroys the record and everything below it. spared has the clients for which it stays, see destroySparesMoved.
function Instances.destroy(record, spared)
	if record.destroyed then
		return
	end
	if record.world.options.destroySparesMoved and (record.hidden or record.moved) then
		spared = table.clone(spared or {})
		for _, sides in { record.hidden or {}, record.moved or {} } do
			for side in sides do
				spared[side] = true
			end
		end
	end
	for _, side in record.world.clients do
		if not (spared and spared[side]) then
			forgetMove(record, side)
			endScript(record, side)
		end
	end
	fire(record, "Destroying", audienceOf(record))
	Instances.setParent(record, nil)
	record.parentLocked = true
	record.destroyed = true
	for _, child in table.clone(record.children) do
		Instances.destroy(child, spared)
	end
	for _, signal in record.signals do
		Signal.disconnectAll(signal, nil, spared)
	end
	for _, group in { record.propertySignals or {}, record.attributeSignals or {} } do
		for _, signal in group do
			Signal.disconnectAll(signal, nil, spared)
		end
	end
	record.world:destroyed(record)
end

--- Copies a record and its archivable descendants. Returns nil when it is not archivable.
function Instances.clone(record, side)
	if read(record, "Archivable") == false then
		return nil
	end
	local owner = if side and side.kind == "client" then side else nil
	local copies = {}
	local function copy(source)
		local target = Instances.create(record.world, source.class.name, owner)
		copies[source] = target
		for name in source.props do
			target.props[name] = source.props[name]
		end
		local overlay = source.overlays and source.overlays[side]
		if overlay then
			for name, value in overlay do
				target.props[name] = value
			end
		end
		target.attributes = if source.attributes then table.clone(source.attributes) else nil
		target.tags = if source.tags or source.sideTags then Instances.tagsOf(source, side) else nil
		target.source = source.source
		target.scale = source.scale
		target.mesh = source.mesh
		for _, child in source.children do
			if visibleHere(child, side) and read(child, "Archivable") ~= false then
				local childCopy = copy(child)
				childCopy.parent = target
				table.insert(target.children, childCopy)
			end
		end
		return target
	end
	local result = copy(record)
	-- References within the copied tree follow the copies.
	for _, target in copies do
		for name, value in target.props do
			local referenced = value ~= NIL and records[value]
			if referenced and copies[referenced] then
				target.props[name] = copies[referenced].proxy
			end
		end
	end
	return result
end

--- For harness code: creates an instance with properties and a parent.
function Instances.build(world, className, props, parent, side)
	local record = Instances.create(world, className, side)
	for name, value in props or {} do
		record.props[name] = value
	end
	if parent then
		Instances.setParent(record, parent)
	end
	return record
end

function Instances.childOfClass(record, className)
	for _, child in childrenOf(record, Context.side) do
		if child.class.name == className then
			return child
		end
	end
	return nil
end

function Instances.childNamed(record, name)
	return findChild(record, name)
end

------------------------------------------------------------------------------- methods every instance has

local function proxyOf(record)
	return if record then record.proxy else nil
end

local function list(record, deep)
	local result = {}
	local side = Context.side
	if deep then
		descend(record, function(child)
			table.insert(result, child.proxy)
		end, side)
	else
		for _, child in childrenOf(record, side) do
			table.insert(result, child.proxy)
		end
	end
	return result
end

local function search(record, recursive, predicate)
	local side = Context.side
	local children = childrenOf(record, side)
	for _, child in children do
		if predicate(child) then
			return child
		end
	end
	if recursive then
		for _, child in children do
			local found = search(child, true, predicate)
			if found then
				return found
			end
		end
	end
	return nil
end

local function ancestor(record, predicate)
	local current = parentOf(record, Context.side)
	while current do
		if predicate(current) then
			return current.proxy
		end
		current = parentOf(current, Context.side)
	end
	return nil
end

local function named(name)
	return function(child)
		return read(child, "Name") == name
	end
end
local function ofClass(name)
	return function(child)
		return child.class.name == name
	end
end
local function whichIsA(name)
	return function(child)
		return Api.isA(child.class, name)
	end
end

local function propertySignal(record, world, name)
	local member = record.class.members[name]
	if not member or member.kind ~= "property" or member.read ~= "-" or member.notScriptable then
		throw(`{name} is not a valid property name.`)
	end
	record.propertySignals = record.propertySignals or {}
	local signal = record.propertySignals[name]
	if not signal then
		signal = Signal.new(world, `{record.class.name}.{name} changed`)
		record.propertySignals[name] = signal
	end
	return signal.proxy
end

local function waitForChild(record, world, name, timeout)
	if type(name) ~= "string" then
		throw("Argument 1 missing or nil")
	end
	local started = world.scheduler.now
	local warned = timeout ~= nil
	return proxyOf(world.scheduler:waitUntil(`{fullName(record)}:WaitForChild("{name}")`, function()
		local child = findChild(record, name)
		if not child and not warned and world.scheduler.now - started >= 5 then
			warned = true
			world:report(
				"warn",
				`Infinite yield possible on '{fullName(record)}:WaitForChild("{name}")'`,
				"",
				Context.side
			)
		end
		return child
	end, timeout))
end

local ATTRIBUTE_TYPES = {}
for _, name in
	{
		"string",
		"boolean",
		"number",
		"UDim",
		"UDim2",
		"BrickColor",
		"Color3",
		"Vector2",
		"Vector3",
		"CFrame",
		"NumberSequence",
		"ColorSequence",
		"NumberRange",
		"Rect",
		"Font",
		"EnumItem",
	}
do
	ATTRIBUTE_TYPES[name] = true
end

local function attributesOf(record)
	local merged = if record.attributes then table.clone(record.attributes) else {}
	local overlay = record.attributeOverlays and record.attributeOverlays[Context.side]
	if overlay then
		for name, value in overlay do
			merged[name] = if value == NIL then nil else value
		end
	end
	return merged
end

--- Sets an attribute; shared by the method and harness code.
function Instances.setAttribute(record, name, value)
	local side = Context.side
	local old = attributesOf(record)[name]
	if side and side.kind == "client" and record.side ~= side then
		record.attributeOverlays = record.attributeOverlays or {}
		record.attributeOverlays[side] = record.attributeOverlays[side] or {}
		record.attributeOverlays[side][name] = if value == nil then NIL else value
	else
		side = audienceOf(record)
		for other, overlay in record.attributeOverlays or {} do
			-- What didn't get there stays as it was, however often it is set again.
			local isCutOff = record.world.options.movedAttributesFail and record.moved and record.moved[other]
			overlay[name] = if isCutOff then overlay[name] else nil
		end
		for other in if record.world.options.movedAttributesFail then record.moved or {} else {} do
			record.attributeOverlays = record.attributeOverlays or {}
			local overlay = record.attributeOverlays[other] or {}
			record.attributeOverlays[other] = overlay
			if overlay[name] == nil then
				overlay[name] = if old == nil then NIL else old
			end
		end
		record.attributes = record.attributes or {}
		record.attributes[name] = value
	end
	if old ~= value then
		fire(record, "AttributeChanged", side, name)
		local signal = record.attributeSignals and record.attributeSignals[name]
		if signal then
			Signal.fire(signal, side)
		end
	end
end

local objectMethods = {
	IsA = function(record, _, className)
		return Api.isA(record.class, className)
	end,
	GetPropertyChangedSignal = propertySignal,
}
objectMethods.isA = objectMethods.IsA
Instances.define("methods", "Object", objectMethods)

--- The tags of a record as a side sees them, in the order they were added. A client that adds or removes one
--- of a shared instance only does so for itself (record.sideTags), until the server changes the same tag.
function Instances.tagsOf(record, side)
	local own = record.sideTags and side and record.sideTags[side] or {}
	local tags = {}
	for _, tag in record.tags or {} do
		if own[tag] ~= false then
			table.insert(tags, tag)
		end
	end
	for tag, isOn in own do
		if isOn and not table.find(tags, tag) then
			table.insert(tags, tag)
		end
	end
	return tags
end

function Instances.hasTag(record, tag, side): boolean
	local own = record.sideTags and side and record.sideTags[side]
	if own and own[tag] ~= nil then
		return own[tag]
	end
	return record.tags ~= nil and table.find(record.tags, tag) ~= nil
end

local function setTag(record, world, tag, isOn)
	local side = Context.side
	if Instances.hasTag(record, tag, side) == isOn then
		return
	elseif side and side.kind == "client" and record.side ~= side then
		record.sideTags = record.sideTags or {}
		record.sideTags[side] = record.sideTags[side] or {}
		record.sideTags[side][tag] = isOn
		world:tagChanged(record, tag, isOn, side)
		return
	end
	record.tags = record.tags or {}
	if isOn then
		table.insert(record.tags, tag)
	else
		table.remove(record.tags, table.find(record.tags, tag))
	end
	for _, own in record.sideTags or {} do
		own[tag] = nil
	end
	world:tagChanged(record, tag, isOn)
end

local instanceMethods = {
	GetChildren = function(record)
		return list(record, false)
	end,
	GetDescendants = function(record)
		return list(record, true)
	end,
	--- Only takes the name of a class, one of the many selectors that there are.
	QueryDescendants = function(record, world, selector)
		if not string.match(selector, "^%a%w*$") then
			unsupported(world, `Instance:QueryDescendants("{selector}")`)
		end
		local result, isMeant = {}, whichIsA(selector)
		for _, proxy in list(record, true) do
			if isMeant(Instances.record(proxy)) then
				table.insert(result, proxy)
			end
		end
		return result
	end,
	FindFirstChild = function(record, _, name, recursive)
		return proxyOf(search(record, recursive, named(name)) or findRenamed(record, name))
	end,
	FindFirstDescendant = function(record, _, name)
		return proxyOf(search(record, true, named(name)))
	end,
	FindFirstChildOfClass = function(record, _, name)
		return proxyOf(search(record, false, ofClass(name)))
	end,
	FindFirstChildWhichIsA = function(record, _, name, recursive)
		return proxyOf(search(record, recursive, whichIsA(name)))
	end,
	FindFirstAncestor = function(record, _, name)
		return ancestor(record, named(name))
	end,
	FindFirstAncestorOfClass = function(record, _, name)
		return ancestor(record, ofClass(name))
	end,
	FindFirstAncestorWhichIsA = function(record, _, name)
		return ancestor(record, whichIsA(name))
	end,
	WaitForChild = waitForChild,
	IsDescendantOf = function(record, _, other)
		-- nil is the ancestor of everything outside the DataModel, as in the engine.
		if other == nil then
			return parentOf(record, Context.side) == nil
		end
		return Instances.isDescendantOf(record, records[other], Context.side)
	end,
	IsAncestorOf = function(record, _, other)
		return other ~= nil and Instances.isDescendantOf(records[other], record, Context.side)
	end,
	GetFullName = function(record)
		return fullName(record)
	end,
	GetActor = function(record)
		local actor = Instances.actorOf(record)
		return if actor then actor.proxy else nil
	end,
	Clone = function(record)
		return proxyOf(Instances.clone(record, Context.side))
	end,
	Destroy = function(record)
		local side = Context.side
		if record.class.service or record.class.name == "Terrain" then
			throw(`The Parent property of {record.class.name} is locked`)
		elseif side and side.kind == "client" and record.side ~= side then
			destroyOnClient(record, side)
			return
		end
		Instances.destroy(record)
	end,
	Remove = function(record)
		Instances.setParent(record, nil, true)
	end,
	ClearAllChildren = function(record)
		for _, child in table.clone(record.children) do
			if visibleHere(child, Context.side) then
				child.proxy:Destroy()
			end
		end
	end,
	GetAttribute = function(record, world, name)
		local attributes = attributesOf(record)
		local value = attributes[name]
		if value == nil and world.rename then
			return attributes[world.rename(name)]
		end
		return value
	end,
	GetAttributes = function(record)
		return attributesOf(record)
	end,
	SetAttribute = function(record, _, name, value)
		if #name == 0 or #name > 100 or name:find("[^%w_%.%-/]") then
			throw(
				`Attribute name "{name}" is invalid. Names must only use alphanumeric characters and underscore`
			)
		elseif name:sub(1, 3) == "RBX" then
			throw("Attribute names starting with RBX are reserved")
		elseif value ~= nil and not ATTRIBUTE_TYPES[typeof(value)] then
			throw(`{typeof(value)} is not a supported attribute type`)
		end
		Instances.setAttribute(record, name, value)
	end,
	GetAttributeChangedSignal = function(record, world, name)
		record.attributeSignals = record.attributeSignals or {}
		local signal = record.attributeSignals[name]
		if not signal then
			signal = Signal.new(world, `{record.class.name} attribute {name}`)
			record.attributeSignals[name] = signal
		end
		return signal.proxy
	end,
	AddTag = function(record, world, tag)
		setTag(record, world, tag, true)
	end,
	RemoveTag = function(record, world, tag)
		setTag(record, world, tag, false)
	end,
	HasTag = function(record, _, tag)
		return Instances.hasTag(record, tag, Context.side)
	end,
	GetTags = function(record)
		return Instances.tagsOf(record, Context.side)
	end,
	IsPropertyModified = function(record, _, name)
		local member = record.class.members[name]
		if not member or member.kind ~= "property" then
			throw(`{name} is not a valid property name.`)
		end
		return Instances.get(record, name) ~= Api.default(record.class, member)
	end,
	ResetPropertyToDefault = function(record, _, name)
		local member = record.class.members[name]
		if not member or member.kind ~= "property" then
			throw(`{name} is not a valid property name.`)
		end
		record.proxy[name] = Api.default(record.class, member)
	end,
}
for alias, name in
	{
		children = "GetChildren",
		getChildren = "GetChildren",
		clone = "Clone",
		destroy = "Destroy",
		remove = "Remove",
		findFirstChild = "FindFirstChild",
		isDescendantOf = "IsDescendantOf",
	}
do
	instanceMethods[alias] = instanceMethods[name]
end
Instances.define("methods", "Instance", instanceMethods)

Instances.define("getters", "Instance", {
	Parent = function(record)
		return proxyOf(parentOf(record, Context.side))
	end,
	archivable = function(record)
		return read(record, "Archivable")
	end,
})
Instances.define("getters", "Object", {
	className = function(record)
		return record.class.name
	end,
})

Instances.fires([[
	Object.Changed Instance.ChildAdded Instance.ChildRemoved Instance.DescendantAdded
	Instance.DescendantRemoving Instance.AncestryChanged Instance.Destroying Instance.AttributeChanged
]])
for name, class in Api.classes do
	if Api.isA(class, "ValueBase") and rawget(class.own, "Changed") then
		Instances.fires(`{name}.Changed`)
	end
end

Instances.isServerView = isServerView

return Instances
