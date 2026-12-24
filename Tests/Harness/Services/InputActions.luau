--!nocheck
--[[
	The Input Action System: InputContext, InputAction and InputBinding.

	Every client has its own state for each action. Actions below a Player belong to that player, and with
	server authority the server reads the same state as the client: inputs arrive for the frame they were made in.

	A focused text box keeps keys from bindings, and what was held when it got the focus stays held, as people
	have reported on the developer forum. The documentation doesn't say, so scripts shouldn't rely on either.

	What isn't known well enough to imitate raises instead: analog sticks, modifiers, scaling, UI buttons, two
	bindings that disagree, letting go of one binding while another is held, and reading actions on a server
	without authority.
]]
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector2, Vector3 = Datatypes.Vector2, Datatypes.Vector3
local throw, unsupported = Context.throw, Instances.unsupported
local read = Instances.read

local NEUTRAL = { Bool = false, Direction1D = 0, Direction2D = Vector2.zero, Direction3D = Vector3.zero }
local FIRED = { Bool = "boolean", Direction1D = "number", Direction2D = "Vector2", Direction3D = "Vector3" }
-- What each direction of a binding adds to the state.
local DIRECTIONS = {
	Direction1D = { Up = 1, Down = -1 },
	Direction2D = {
		Up = Vector2.yAxis,
		Down = -Vector2.yAxis,
		Left = -Vector2.xAxis,
		Right = Vector2.xAxis,
	},
	Direction3D = {
		Up = Vector3.yAxis,
		Down = -Vector3.yAxis,
		Left = -Vector3.xAxis,
		Right = Vector3.xAxis,
		Forward = -Vector3.zAxis,
		Backward = Vector3.zAxis,
	},
}

local function ancestorOfClass(record, name)
	local current = record.parent
	while current and current.class.name ~= name do
		current = current.parent
	end
	return current
end

local function typeOf(action)
	local name = read(action, "Type").Name
	if not FIRED[name] then
		unsupported(action.world, `InputAction of type {name}`)
	end
	return name
end

--- Whether an action takes input from a client.
local function isLive(action, side)
	local context = ancestorOfClass(action, "InputContext")
	local owner = ancestorOfClass(action, "Player")
	return context ~= nil
		and (owner == nil or owner == side.player)
		and Instances.visible(action, side)
		and read(action, "Enabled", side)
		and read(context, "Enabled", side)
end

local function setState(action, side, value)
	action.states = action.states or {}
	local old = action.states[side]
	if old == nil then
		old = NEUTRAL[typeOf(action)]
	end
	action.states[side] = value
	if old == value then
		return
	end
	-- The server hears of it too when it is in charge.
	local audience = function(listener)
		return listener == side or Instances.isServerView(listener) and action.world:isServerAuthority()
	end
	if value == true or value == false then
		Instances.fire(action, if value then "Pressed" else "Released", audience)
	end
	Instances.fire(action, "StateChanged", audience, value)
end

local function bindingsOf(action)
	local bindings = {}
	for _, child in action.children do
		if child.class.name == "InputBinding" then
			table.insert(bindings, child)
		end
	end
	return bindings
end

--- Works out the state of an action from its bindings.
local function update(action, side)
	local neutral = NEUTRAL[typeOf(action)]
	local state = neutral
	for _, binding in bindingsOf(action) do
		local value = binding.values and binding.values[side]
		if value ~= nil and value ~= neutral then
			if state ~= neutral and state ~= value then
				unsupported(action.world, `two bindings of {Instances.fullName(action)} that disagree`)
			end
			state = value
		end
	end
	setState(action, side, state)
end

local function setBinding(binding, side, value)
	binding.values = binding.values or {}
	binding.values[side] = value
	local action = binding.parent
	update(action, side)
	-- Roblox says that a binding updates the state, but not whether that undoes what another one says.
	if value == NEUTRAL[typeOf(action)] and action.states[side] ~= value then
		unsupported(action.world, `a neutral binding of {Instances.fullName(action)} while another is held`)
	end
end

--- Lets go of everything, which is what turning an action or its context off does.
local function reset(action)
	for _, side in action.world.clients do
		if not isLive(action, side) then
			for _, binding in bindingsOf(action) do
				binding.values = binding.values or {}
				binding.values[side] = nil
				binding.held = nil
			end
			if action.states and action.states[side] ~= nil then
				setState(action, side, NEUTRAL[typeOf(action)])
			end
		end
	end
end

local function actionsIn(record)
	local actions = {}
	Instances.descend(record, function(child)
		if child.class.name == "InputAction" then
			table.insert(actions, child)
		end
	end)
	return actions
end

Instances.define("changed", "InputAction", { Enabled = reset })
Instances.define("changed", "InputContext", {
	Enabled = function(context)
		for _, action in actionsIn(context) do
			reset(action)
		end
	end,
})

Instances.define("methods", "InputAction", {
	GetState = function(action, world)
		local side = Context.side
		if side.kind ~= "client" then
			local owner = ancestorOfClass(action, "Player")
			if side.kind == "server" and not world:isServerAuthority() then
				unsupported(world, "InputAction:GetState on a server without authority")
			end
			side = owner and world:clientOf(owner)
		end
		local state = side and action.states and action.states[side]
		return if state == nil then NEUTRAL[typeOf(action)] else state
	end,
	Fire = function(_, world)
		unsupported(world, "InputAction:Fire, which is deprecated")
	end,
})
Instances.define("methods", "InputBinding", {
	Fire = function(binding, world, state)
		local side, action = Context.side, binding.parent
		if side.kind ~= "client" then
			unsupported(world, "InputBinding:Fire outside of a client")
		elseif read(binding, "Type") ~= Enum.InputBindingType.Scriptable then
			throw("InputBinding:Fire can only be called on bindings of type Scriptable")
		elseif not action or action.class.name ~= "InputAction" then
			return
		end
		local expected = FIRED[typeOf(action)]
		if Datatypes.typeof(state) ~= expected then
			throw(`InputBinding:Fire expected a {expected}, got {Datatypes.typeof(state)}`)
		elseif isLive(action, side) then
			setBinding(binding, side, state)
		end
	end,
})

local unmodelled = {}
for _, name in
	{
		"Deadzone",
		"PointerIndex",
		"PrimaryModifier",
		"ResponseCurve",
		"Scale",
		"SecondaryModifier",
		"UIButton",
		"UIModifier",
		"Vector2Scale",
		"Vector3Scale",
	}
do
	unmodelled[name] = function(binding)
		unsupported(binding.world, `InputBinding.{name}`)
	end
end
Instances.define("setters", "InputBinding", unmodelled)

Instances.fires("InputAction.Pressed InputAction.Released InputAction.StateChanged")

--- What a held set of keys makes of a binding, and whether the key means anything to it.
local function evaluate(binding, kind, key, down)
	local directions = DIRECTIONS[kind]
	local meant = false
	local held = binding.held or {}
	binding.held = held
	local value = NEUTRAL[kind]
	if not directions then
		if read(binding, "KeyCode") == key then
			return true, down
		end
		return false, value
	end
	for name, amount in directions do
		if read(binding, name) == key then
			meant = true
			held[name] = down or nil
		end
		if held[name] then
			value += amount
		end
	end
	if read(binding, "KeyCode") == key then
		unsupported(binding.world, `an InputBinding of type {kind} with a KeyCode`)
	end
	if kind ~= "Direction1D" and value.Magnitude > 1 then
		value = value.Unit
	end
	return meant, value
end

--- Offers a key to the bindings of a client, contexts with a higher priority first.
function World:inputActionKey(side, key, down)
	local contexts = {}
	Instances.descend(self.gameRecord, function(record)
		if record.class.name == "InputContext" then
			table.insert(contexts, record)
		end
	end)
	table.sort(contexts, function(a, b)
		return read(a, "Priority", side) > read(b, "Priority", side)
	end)
	local sunkBy = nil
	for _, context in contexts do
		local priority = read(context, "Priority", side)
		if sunkBy and priority < sunkBy then
			break
		end
		for _, action in actionsIn(context) do
			if not isLive(action, side) then
				continue
			end
			for _, binding in bindingsOf(action) do
				if read(binding, "Type", side) == Enum.InputBindingType.Automatic then
					local meant, value = evaluate(binding, typeOf(action), key, down)
					if meant then
						setBinding(binding, side, value)
						if read(context, "Sink", side) then
							sunkBy = priority
						end
					end
				end
			end
		end
	end
end

World.extend({
	-- The server warns about contexts that disappear while something is held.
	beforeRemoved = function(world, record)
		local owner = record.parent
		if record.class.name ~= "InputContext" or owner.class.name ~= "Player" or not owner.parent then
			return
		end
		for _, action in actionsIn(record) do
			for _, state in action.states or {} do
				if state ~= NEUTRAL[typeOf(action)] then
					world:report("warn", `{Instances.fullName(action)} was removed with live input`, "", nil)
				end
			end
		end
	end,
})

return nil
