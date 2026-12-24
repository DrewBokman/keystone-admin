--!nocheck
--[[
	What survives a trip through a remote, a bindable, a DataStore or a message.

	Remote rules: a table with a length is sent as an array and loses its other keys; any other table is
	sent as a dictionary whose keys become strings. Metatables are lost, functions and threads become nil,
	instances the receiver cannot see become nil, and cyclic tables raise an error.
]]
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Instances = require("./Instances")

local typeof = Datatypes.typeof

local Serializer = {}

local PASS = {
	string = true,
	number = true,
	boolean = true,
	["nil"] = true,
	EnumItem = true,
	Vector3 = true,
	Vector2 = true,
	Vector3int16 = true,
	Vector2int16 = true,
	CFrame = true,
	UDim = true,
	UDim2 = true,
	Color3 = true,
	BrickColor = true,
	Rect = true,
	Ray = true,
	Region3 = true,
	NumberRange = true,
	NumberSequence = true,
	NumberSequenceKeypoint = true,
	ColorSequence = true,
	ColorSequenceKeypoint = true,
	PhysicalProperties = true,
	PathWaypoint = true,
	Font = true,
	TweenInfo = true,
	DateTime = true,
	Axes = true,
	Faces = true,
	Content = true,
	Path2DControlPoint = true,
}

local function keyToString(key)
	local record = Instances.record(key)
	if record then
		return `<Instance> ({Instances.read(record, "Name")})`
	elseif type(key) == "number" and key == math.floor(key) and math.abs(key) < 1e15 then
		return string.format("%d", key)
	end
	return tostring(key)
end

--- Copies a value. `translate` handles instances, functions and threads.
local function copy(value, translate, seen)
	local kind = typeof(value)
	if PASS[kind] then
		return value
	elseif kind == "table" then
		if seen[value] then
			Context.throw("tables cannot be cyclic")
		end
		seen[value] = true
		local result = {}
		local length = #value
		if length > 0 then
			for index = 1, length do
				result[index] = copy(rawget(value, index), translate, seen)
			end
		else
			for key, entry in next, value do
				result[keyToString(key)] = copy(entry, translate, seen)
			end
		end
		seen[value] = nil
		return result
	elseif kind == "buffer" then
		local clone = buffer.create(buffer.len(value))
		buffer.copy(clone, 0, value)
		return clone
	end
	return translate(kind, value)
end

--- Arguments of a remote on their way to a side.
function Serializer.remote(side, ...)
	local arguments = table.pack(...)
	for index = 1, arguments.n do
		arguments[index] = copy(arguments[index], function(kind, value)
			if kind == "Instance" and Instances.visible(Instances.record(value), side) then
				return value
			end
			return nil
		end, {})
	end
	return arguments
end

--- Arguments of a BindableEvent or BindableFunction: tables are copied, everything else is kept.
function Serializer.bindable(...)
	local arguments = table.pack(...)
	for index = 1, arguments.n do
		arguments[index] = copy(arguments[index], function(_, value)
			return value
		end, {})
	end
	return arguments
end

--- A value on its way into a DataStore. Raises when it cannot be stored.
function Serializer.store(value, what)
	return copy(value, function(kind)
		return Context.throw(
			`104: Cannot store {kind} in {what or "data store"}. Data stores can only accept valid UTF-8 characters.`
		)
	end, {})
end

--- Whether a value consists only of what JSON can hold. Returns the first type that does not fit.
function Serializer.checkPlain(value): string?
	local kind = typeof(value)
	if kind == "table" then
		for key, entry in value do
			local problem = if typeof(key) ~= "string" and typeof(key) ~= "number"
				then typeof(key)
				else Serializer.checkPlain(entry)
			if problem then
				return problem
			end
		end
		return nil
	elseif kind == "string" then
		return if utf8.len(value) then nil else "invalid UTF-8"
	elseif kind == "number" then
		return if value ~= value or math.abs(value) == math.huge then "NaN or infinity" else nil
	elseif kind == "boolean" or kind == "nil" or kind == "buffer" then
		return nil
	end
	return kind
end

--- A rough size in bytes, for limits.
function Serializer.size(value): number
	local kind = typeof(value)
	if kind == "string" then
		return #value + 2
	elseif kind == "table" then
		local total = 2
		for key, entry in value do
			total += Serializer.size(key) + Serializer.size(entry)
		end
		return total
	elseif kind == "buffer" then
		return buffer.len(value)
	elseif kind == "boolean" or kind == "nil" then
		return 1
	end
	return 9
end

return Serializer
