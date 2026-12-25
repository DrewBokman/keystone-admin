--!nocheck
--[[
	Roblox value types (Vector3, UDim2, CFrame, TweenInfo, ...) in plain Luau.

	Lune ships its own versions, but those differ from Roblox where it hurts: unknown members read as
	nil, fractional offsets throw, and errors are not strings. These behave like the engine:
	single-precision components, truncated offsets, and errors for members that do not exist.

	Values are frozen tables. Use Datatypes.typeof and Datatypes.type instead of the builtins to look at
	them; the sandbox gives scripts those versions. Enum items are Lune's, which are interned and correct.
]]
local roblox = require("@lune/roblox")

local Enum = roblox.Enum
local Datatypes = { Enum = Enum }

local rawTypeof = typeof
local rawType = type

-- Names that a locked metatable may announce, mapped to what type() returns for them.
local names: { [string]: string } = {
	Instance = "userdata",
	RBXScriptSignal = "userdata",
	RBXScriptConnection = "userdata",
}

-- Metatables of the frozen value types. They cannot use __metatable, because then table.freeze refuses.
local kinds: { [any]: string } = {}

local function kindOf(value): string?
	local meta = getmetatable(value)
	local name = if rawType(meta) == "string" then meta else kinds[meta]
	return if name and names[name] then name else nil
end

--- getmetatable as scripts see it: engine types keep theirs locked.
function Datatypes.getmetatable(value)
	local kind = rawTypeof(value)
	if (kind == "table" or kind == "userdata") and kindOf(value) then
		return "The metatable is locked"
	end
	return getmetatable(value)
end

--- typeof as scripts see it.
function Datatypes.typeof(value)
	local kind = rawTypeof(value)
	if kind == "table" or kind == "userdata" then
		return kindOf(value) or kind
	elseif kind == "error" then
		return "string"
	end
	return kind
end
local typeof = Datatypes.typeof

--- type as scripts see it.
function Datatypes.type(value)
	local kind = rawType(value)
	if kind == "table" or kind == "userdata" then
		local name = kindOf(value)
		return if name then names[name] else kind
	end
	return kind
end

local scratch = buffer.create(4)

--- Rounds to single precision, which is how the engine stores most numbers.
local function f32(value: number): number
	buffer.writef32(scratch, 0, value)
	return buffer.readf32(scratch, 0)
end
Datatypes.f32 = f32

local function trunc(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(if value < 0 then math.ceil(value) else math.floor(value), -2147483648, 2147483647) + 0
end
Datatypes.trunc = trunc

local function fail(index, expected, value)
	local got = if value == nil then "nil" else typeof(value)
	error(`invalid argument #{index} ({expected} expected, got {got})`, 3)
end

local function number(value, index, default)
	if rawType(value) == "number" then
		return value
	elseif value == nil and default ~= nil then
		return default
	elseif rawType(value) == "string" and tonumber(value) then
		return tonumber(value)
	end
	return fail(index, "number", value)
end

local function expect(value, kind, index)
	if typeof(value) ~= kind then
		fail(index, kind, value)
	end
	return value
end

-- Enums that are newer than Lune, which can't make items of them. Properties of these types take and
-- return the names of items.
local UNKNOWN_ENUMS = {
	UIBlurStrength = { Light = true, Medium = true, Heavy = true },
}

--- What scripts get as Enum: Lune's, with the enums above. An item of those is its name.
Datatypes.ScriptEnum = setmetatable({}, {
	__index = function(_, key)
		local items = UNKNOWN_ENUMS[key]
		if items then
			return setmetatable({}, {
				__index = function(_, name)
					return if items[name]
						then name
						else error(`{name} is not a valid member of "Enum.{key}"`, 2)
				end,
				__metatable = "The metatable is locked",
			})
		end
		local found = (Enum :: any)[key]
		if rawType(found) == "function" then
			return function(_, ...)
				return found(Enum, ...)
			end
		end
		return found
	end,
	__metatable = "Enums",
})
names.Enums = "userdata"

--- Accepts an item of the enum, its name or its value.
function Datatypes.toEnum(value, enumName)
	if UNKNOWN_ENUMS[enumName] then
		return if UNKNOWN_ENUMS[enumName][value] then value else nil
	end
	if rawTypeof(value) == "EnumItem" then
		if value.EnumType == Enum[enumName] then
			return value
		end
		return nil
	elseif rawType(value) == "string" then
		return Enum[enumName]:FromName(value)
	elseif rawType(value) == "number" then
		return Enum[enumName]:FromValue(trunc(value))
	end
	return nil
end

local function enumArg(value, enumName, index, default)
	if value == nil then
		return default
	end
	local item = Datatypes.toEnum(value, enumName)
	if not item then
		error(
			`invalid argument #{index} (Enum.{enumName} expected, got {if value == nil
				then "nil"
				else typeof(value)})`,
			3
		)
	end
	return item
end

--- Creates a value type. The returned function turns a table of fields into a frozen value.
local function define(name, keys, spec)
	names[name] = spec.kind or "userdata"
	local methods, computed = spec.methods or {}, spec.computed or {}
	local meta = spec.operators or {}
	kinds[meta] = name
	meta.__index = function(self, key)
		local method = methods[key]
		if method then
			return method
		end
		local getter = computed[key]
		if getter then
			return getter(self)
		end
		error(`{tostring(key)} is not a valid member of {name}`, 2)
	end
	meta.__newindex = function(_, key)
		error(`{tostring(key)} cannot be assigned to`, 2)
	end
	meta.__eq = function(a, b)
		for _, key in keys do
			if a[key] ~= b[key] then
				return false
			end
		end
		return true
	end
	-- The values are tables only in here.
	for event, verb in { __iter = "iterate over", __len = "get length of", __call = "call" } do
		meta[event] = function()
			error(`attempt to {verb} a {name} value`, 2)
		end
	end
	meta.__tostring = spec.tostring
	return function(fields)
		return table.freeze(setmetatable(fields, meta))
	end
end
Datatypes.define = define

local function pair(name, a, b, aKind, bKind)
	if typeof(a) ~= aKind or typeof(b) ~= bKind then
		error(`attempt to perform arithmetic ({name}) on {typeof(a)} and {typeof(b)}`, 3)
	end
end

local function fmt(...)
	local parts = { ... }
	for index, value in parts do
		parts[index] = if value == math.floor(value) and math.abs(value) < 1e15
			then string.format("%d", value)
			else string.format("%.9g", value)
	end
	return table.concat(parts, ", ")
end

------------------------------------------------------------------------------------------------- Vector3

local vector3
local Vector3 = {}
local vector3Methods = {}
local vector3Operators = {
	__add = function(a, b)
		pair("add", a, b, "Vector3", "Vector3")
		return vector3(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end,
	__sub = function(a, b)
		pair("sub", a, b, "Vector3", "Vector3")
		return vector3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
	end,
	__unm = function(a)
		return vector3(-a.X, -a.Y, -a.Z)
	end,
}
for symbol, operation in
	{
		mul = function(a, b)
			return a * b
		end,
		div = function(a, b)
			return a / b
		end,
		idiv = function(a, b)
			return a // b
		end,
	}
do
	vector3Operators["__" .. symbol] = function(a, b)
		if rawType(b) == "number" then
			return vector3(operation(a.X, b), operation(a.Y, b), operation(a.Z, b))
		elseif rawType(a) == "number" then
			return vector3(operation(a, b.X), operation(a, b.Y), operation(a, b.Z))
		end
		pair(symbol, a, b, "Vector3", "Vector3")
		return vector3(operation(a.X, b.X), operation(a.Y, b.Y), operation(a.Z, b.Z))
	end
end

local function magnitude(v)
	return f32(math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z))
end
local function unit(v)
	return v / magnitude(v)
end

local makeVector3 = define("Vector3", { "X", "Y", "Z" }, {
	kind = "vector",
	methods = vector3Methods,
	operators = vector3Operators,
	computed = {
		Magnitude = magnitude,
		magnitude = magnitude,
		Unit = unit,
		unit = unit,
		x = function(v)
			return v.X
		end,
		y = function(v)
			return v.Y
		end,
		z = function(v)
			return v.Z
		end,
	},
	tostring = function(v)
		return fmt(v.X, v.Y, v.Z)
	end,
})
function vector3(x, y, z)
	return makeVector3({ X = f32(x), Y = f32(y), Z = f32(z) })
end

function vector3Methods:Dot(other)
	expect(other, "Vector3", 1)
	return f32(self.X * other.X + self.Y * other.Y + self.Z * other.Z)
end
function vector3Methods:Cross(other)
	expect(other, "Vector3", 1)
	return vector3(
		self.Y * other.Z - self.Z * other.Y,
		self.Z * other.X - self.X * other.Z,
		self.X * other.Y - self.Y * other.X
	)
end
function vector3Methods:Lerp(goal, alpha)
	expect(goal, "Vector3", 1)
	return self + (goal - self) * number(alpha, 2)
end
function vector3Methods:FuzzyEq(other, epsilon)
	expect(other, "Vector3", 1)
	return (self - other).Magnitude <= number(epsilon, 2, 1e-5) * math.max(1, self.Magnitude)
end
function vector3Methods:Angle(other, axis)
	expect(other, "Vector3", 1)
	local angle = math.atan2(self:Cross(other).Magnitude, self:Dot(other))
	if axis and axis:Dot(self:Cross(other)) < 0 then
		angle = -angle
	end
	return f32(angle)
end
for name, operation in { Abs = math.abs, Ceil = math.ceil, Floor = math.floor, Sign = math.sign } do
	vector3Methods[name] = function(self)
		return vector3(operation(self.X), operation(self.Y), operation(self.Z))
	end
end
for name, operation in { Max = math.max, Min = math.min } do
	vector3Methods[name] = function(self, ...)
		local result = self
		for index, other in { ... } do
			expect(other, "Vector3", index)
			result = vector3(
				operation(result.X, other.X),
				operation(result.Y, other.Y),
				operation(result.Z, other.Z)
			)
		end
		return result
	end
end

function Vector3.new(x, y, z)
	return vector3(number(x, 1, 0), number(y, 2, 0), number(z, 3, 0))
end
Vector3.zero = vector3(0, 0, 0)
Vector3.one = vector3(1, 1, 1)
Vector3.xAxis = vector3(1, 0, 0)
Vector3.yAxis = vector3(0, 1, 0)
Vector3.zAxis = vector3(0, 0, 1)
local NORMALS = {
	Right = vector3(1, 0, 0),
	Top = vector3(0, 1, 0),
	Back = vector3(0, 0, 1),
	Left = vector3(-1, 0, 0),
	Bottom = vector3(0, -1, 0),
	Front = vector3(0, 0, -1),
}
function Vector3.fromNormalId(id)
	return NORMALS[enumArg(id, "NormalId", 1).Name]
end
Vector3.FromNormalId = Vector3.fromNormalId
function Vector3.fromAxis(axis)
	return Vector3[enumArg(axis, "Axis", 1).Name:lower() .. "Axis"]
end
Vector3.FromAxis = Vector3.fromAxis
Datatypes.Vector3 = Vector3

------------------------------------------------------------------------------------------------- Vector2

local vector2
local Vector2 = {}
local vector2Methods = {}
local vector2Operators = {
	__add = function(a, b)
		pair("add", a, b, "Vector2", "Vector2")
		return vector2(a.X + b.X, a.Y + b.Y)
	end,
	__sub = function(a, b)
		pair("sub", a, b, "Vector2", "Vector2")
		return vector2(a.X - b.X, a.Y - b.Y)
	end,
	__unm = function(a)
		return vector2(-a.X, -a.Y)
	end,
}
for symbol, operation in
	{
		mul = function(a, b)
			return a * b
		end,
		div = function(a, b)
			return a / b
		end,
		idiv = function(a, b)
			return a // b
		end,
	}
do
	vector2Operators["__" .. symbol] = function(a, b)
		if rawType(b) == "number" then
			return vector2(operation(a.X, b), operation(a.Y, b))
		elseif rawType(a) == "number" then
			return vector2(operation(a, b.X), operation(a, b.Y))
		end
		pair(symbol, a, b, "Vector2", "Vector2")
		return vector2(operation(a.X, b.X), operation(a.Y, b.Y))
	end
end
local function magnitude2(v)
	return f32(math.sqrt(v.X * v.X + v.Y * v.Y))
end
local function unit2(v)
	return v / magnitude2(v)
end
local makeVector2 = define("Vector2", { "X", "Y" }, {
	methods = vector2Methods,
	operators = vector2Operators,
	computed = {
		Magnitude = magnitude2,
		magnitude = magnitude2,
		Unit = unit2,
		unit = unit2,
		x = function(v)
			return v.X
		end,
		y = function(v)
			return v.Y
		end,
	},
	tostring = function(v)
		return fmt(v.X, v.Y)
	end,
})
function vector2(x, y)
	return makeVector2({ X = f32(x), Y = f32(y) })
end
function vector2Methods:Dot(other)
	expect(other, "Vector2", 1)
	return f32(self.X * other.X + self.Y * other.Y)
end
function vector2Methods:Cross(other)
	expect(other, "Vector2", 1)
	return f32(self.X * other.Y - self.Y * other.X)
end
function vector2Methods:Lerp(goal, alpha)
	expect(goal, "Vector2", 1)
	return self + (goal - self) * number(alpha, 2)
end
function vector2Methods:FuzzyEq(other, epsilon)
	expect(other, "Vector2", 1)
	return (self - other).Magnitude <= number(epsilon, 2, 1e-5) * math.max(1, self.Magnitude)
end
function vector2Methods:Angle(other, signed)
	expect(other, "Vector2", 1)
	local angle = math.atan2(self:Cross(other), self:Dot(other))
	return f32(if signed then angle else math.abs(angle))
end
for name, operation in { Abs = math.abs, Ceil = math.ceil, Floor = math.floor, Sign = math.sign } do
	vector2Methods[name] = function(self)
		return vector2(operation(self.X), operation(self.Y))
	end
end
for name, operation in { Max = math.max, Min = math.min } do
	vector2Methods[name] = function(self, ...)
		local result = self
		for index, other in { ... } do
			expect(other, "Vector2", index)
			result = vector2(operation(result.X, other.X), operation(result.Y, other.Y))
		end
		return result
	end
end
function Vector2.new(x, y)
	return vector2(number(x, 1, 0), number(y, 2, 0))
end
Vector2.zero = vector2(0, 0)
Vector2.one = vector2(1, 1)
Vector2.xAxis = vector2(1, 0)
Vector2.yAxis = vector2(0, 1)
Datatypes.Vector2 = Vector2

------------------------------------------------------------------------------------- integer vectors

local function integerVector(name, keys)
	local make
	local function construct(values)
		local fields = {}
		for index, key in keys do
			fields[key] = math.clamp(trunc(values[index] or 0), -32768, 32767)
		end
		return make(fields)
	end
	make = define(name, keys, {
		operators = {
			__add = function(a, b)
				pair("add", a, b, name, name)
				local values = {}
				for index, key in keys do
					values[index] = a[key] + b[key]
				end
				return construct(values)
			end,
			__sub = function(a, b)
				pair("sub", a, b, name, name)
				local values = {}
				for index, key in keys do
					values[index] = a[key] - b[key]
				end
				return construct(values)
			end,
		},
		tostring = function(v)
			local values = {}
			for index, key in keys do
				values[index] = v[key]
			end
			return fmt(table.unpack(values))
		end,
	})
	return {
		new = function(...)
			return construct({ ... })
		end,
	}
end
Datatypes.Vector2int16 = integerVector("Vector2int16", { "X", "Y" })
Datatypes.Vector3int16 = integerVector("Vector3int16", { "X", "Y", "Z" })

--------------------------------------------------------------------------------------------- UDim, UDim2

local udim
local UDim = {}
local makeUDim = define("UDim", { "Scale", "Offset" }, {
	operators = {
		__add = function(a, b)
			pair("add", a, b, "UDim", "UDim")
			return udim(a.Scale + b.Scale, a.Offset + b.Offset)
		end,
		__sub = function(a, b)
			pair("sub", a, b, "UDim", "UDim")
			return udim(a.Scale - b.Scale, a.Offset - b.Offset)
		end,
		__unm = function(a)
			return udim(-a.Scale, -a.Offset)
		end,
	},
	tostring = function(v)
		return fmt(v.Scale, v.Offset)
	end,
})
function udim(scale, offset)
	return makeUDim({ Scale = f32(scale), Offset = trunc(offset) })
end
function UDim.new(scale, offset)
	return udim(number(scale, 1, 0), number(offset, 2, 0))
end
Datatypes.UDim = UDim

local makeUDim2
local UDim2 = {}
local function udim2(xs, xo, ys, yo)
	return makeUDim2({ X = udim(xs, xo), Y = udim(ys, yo) })
end
makeUDim2 = define("UDim2", { "X", "Y" }, {
	methods = {
		Lerp = function(self, goal, alpha)
			expect(goal, "UDim2", 1)
			alpha = number(alpha, 2)
			local function mix(a, b)
				return a + (b - a) * alpha
			end
			return udim2(
				mix(self.X.Scale, goal.X.Scale),
				mix(self.X.Offset, goal.X.Offset),
				mix(self.Y.Scale, goal.Y.Scale),
				mix(self.Y.Offset, goal.Y.Offset)
			)
		end,
	},
	computed = {
		Width = function(v)
			return v.X
		end,
		Height = function(v)
			return v.Y
		end,
	},
	operators = {
		__add = function(a, b)
			pair("add", a, b, "UDim2", "UDim2")
			return makeUDim2({ X = a.X + b.X, Y = a.Y + b.Y })
		end,
		__sub = function(a, b)
			pair("sub", a, b, "UDim2", "UDim2")
			return makeUDim2({ X = a.X - b.X, Y = a.Y - b.Y })
		end,
		__unm = function(a)
			return makeUDim2({ X = -a.X, Y = -a.Y })
		end,
	},
	tostring = function(v)
		return "{" .. tostring(v.X) .. "}, {" .. tostring(v.Y) .. "}"
	end,
})
function UDim2.new(a, b, c, d)
	if typeof(a) == "UDim" then
		return makeUDim2({ X = a, Y = expect(b, "UDim", 2) })
	end
	return udim2(number(a, 1, 0), number(b, 2, 0), number(c, 3, 0), number(d, 4, 0))
end
function UDim2.fromScale(x, y)
	return udim2(number(x, 1, 0), 0, number(y, 2, 0), 0)
end
function UDim2.fromOffset(x, y)
	return udim2(0, number(x, 1, 0), 0, number(y, 2, 0))
end
Datatypes.UDim2 = UDim2

-------------------------------------------------------------------------------------------------- Rect

local Rect = {}
local makeRect = define("Rect", { "Min", "Max" }, {
	computed = {
		Width = function(v)
			return v.Max.X - v.Min.X
		end,
		Height = function(v)
			return v.Max.Y - v.Min.Y
		end,
	},
	tostring = function(v)
		return fmt(v.Min.X, v.Min.Y, v.Max.X, v.Max.Y)
	end,
})
function Rect.new(a, b, c, d)
	if typeof(a) == "Vector2" then
		return makeRect({ Min = a, Max = expect(b, "Vector2", 2) })
	end
	return makeRect({
		Min = vector2(number(a, 1, 0), number(b, 2, 0)),
		Max = vector2(number(c, 3, 0), number(d, 4, 0)),
	})
end
Datatypes.Rect = Rect

------------------------------------------------------------------------------------------------ Color3

local color3
local Color3 = {}
local makeColor3 = define("Color3", { "R", "G", "B" }, {
	methods = {
		Lerp = function(self, goal, alpha)
			expect(goal, "Color3", 1)
			alpha = number(alpha, 2)
			return color3(
				self.R + (goal.R - self.R) * alpha,
				self.G + (goal.G - self.G) * alpha,
				self.B + (goal.B - self.B) * alpha
			)
		end,
		ToHSV = function(self)
			local r, g, b = self.R, self.G, self.B
			local high, low = math.max(r, g, b), math.min(r, g, b)
			local delta = high - low
			local hue = 0
			if delta > 0 then
				if high == r then
					hue = ((g - b) / delta) % 6
				elseif high == g then
					hue = (b - r) / delta + 2
				else
					hue = (r - g) / delta + 4
				end
			end
			return f32(hue / 6), f32(if high == 0 then 0 else delta / high), high
		end,
		ToHex = function(self)
			local function byte(value)
				return math.clamp(math.round(value * 255), 0, 255)
			end
			return string.format("%02x%02x%02x", byte(self.R), byte(self.G), byte(self.B))
		end,
	},
	computed = {
		r = function(v)
			return v.R
		end,
		g = function(v)
			return v.G
		end,
		b = function(v)
			return v.B
		end,
	},
	tostring = function(v)
		return fmt(v.R, v.G, v.B)
	end,
})
function color3(r, g, b)
	return makeColor3({ R = f32(r), G = f32(g), B = f32(b) })
end
function Color3.new(r, g, b)
	return color3(number(r, 1, 0), number(g, 2, 0), number(b, 3, 0))
end
function Color3.fromRGB(r, g, b)
	return color3(number(r, 1, 0) / 255, number(g, 2, 0) / 255, number(b, 3, 0) / 255)
end
function Color3.fromHSV(h, s, v)
	h, s, v = number(h, 1), number(s, 2), number(v, 3)
	local function channel(n)
		local k = (n + h * 6) % 6
		return v - v * s * math.max(0, math.min(k, 4 - k, 1))
	end
	return color3(channel(5), channel(3), channel(1))
end
function Color3.toHSV(color)
	return expect(color, "Color3", 1):ToHSV()
end
function Color3.fromHex(hex)
	local digits = (if rawType(hex) == "string" then hex else fail(1, "string", hex)):gsub("^#", "")
	if #digits == 3 then
		digits = digits:gsub(".", "%0%0")
	end
	if #digits ~= 6 or digits:find("%X") then
		error("Unable to convert characters to hex value", 2)
	end
	local value = tonumber(digits, 16)
	return Color3.fromRGB(value // 65536, value // 256 % 256, value % 256)
end
Datatypes.Color3 = Color3

--------------------------------------------------------------------------------------------- BrickColor

local BrickColor = {}
local makeBrickColor = define("BrickColor", { "Number" }, {
	computed = {
		r = function(v)
			return v.Color.R
		end,
		g = function(v)
			return v.Color.G
		end,
		b = function(v)
			return v.Color.B
		end,
	},
	tostring = function(v)
		return v.Name
	end,
})
local function brickColor(source)
	local color = source.Color
	return makeBrickColor({
		Name = source.Name,
		Number = source.Number,
		Color = color3(color.R, color.G, color.B),
	})
end
function BrickColor.new(a, b, c)
	if typeof(a) == "Color3" then
		return brickColor(roblox.BrickColor.new(roblox.Color3.new(a.R, a.G, a.B)))
	elseif b ~= nil then
		return brickColor(roblox.BrickColor.new(roblox.Color3.new(number(a, 1), number(b, 2), number(c, 3))))
	end
	if rawType(a) ~= "string" and rawType(a) ~= "number" then
		fail(1, "string", a)
	end
	local result = roblox.BrickColor.new(a)
	if result.Name ~= a and result.Number ~= a then
		-- Unknown names and numbers give the default color in Roblox, and another one in Lune.
		result = roblox.BrickColor.new("Medium stone grey")
	end
	return brickColor(result)
end
BrickColor.New = BrickColor.new
function BrickColor.palette(index)
	return brickColor(roblox.BrickColor.palette(index))
end
function BrickColor.random()
	return brickColor(roblox.BrickColor.random())
end
BrickColor.Random = BrickColor.random
for _, name in { "White", "Gray", "DarkGray", "Black", "Red", "Yellow", "Green", "Blue" } do
	BrickColor[name] = function()
		return brickColor(roblox.BrickColor[name]())
	end
end
Datatypes.BrickColor = BrickColor

------------------------------------------------------------------------------------------ ranges, sequences

local NumberRange = {}
local makeNumberRange = define("NumberRange", { "Min", "Max" }, {
	tostring = function(v)
		return `{fmt(v.Min)} {fmt(v.Max)}`
	end,
})
function NumberRange.new(low, high)
	low = number(low, 1)
	high = number(high, 2, low)
	if low > high then
		error("NumberRange: invalid range", 2)
	end
	return makeNumberRange({ Min = f32(low), Max = f32(high) })
end
Datatypes.NumberRange = NumberRange

local makeFloatCurveKey = define("FloatCurveKey", { "Time", "Value", "Interpolation" }, {
	tostring = function(v)
		return `{fmt(v.Time)} {fmt(v.Value)}`
	end,
})
Datatypes.FloatCurveKey = {
	new = function(time, value, interpolation)
		return makeFloatCurveKey({
			Time = f32(number(time, 1)),
			Value = f32(number(value, 2)),
			Interpolation = interpolation,
		})
	end,
}

local function sequence(name, keypointName, valueKind, keypointExtra)
	local makeKeypoint = define(keypointName, { "Time", "Value", keypointExtra }, {
		tostring = function(v)
			return `{fmt(v.Time)} {v.Value}`
		end,
	})
	local function keypoint(time, value, envelope)
		time = number(time, 1)
		if valueKind == "number" then
			value = f32(number(value, 2))
		else
			expect(value, valueKind, 2)
		end
		local fields = { Time = f32(time), Value = value }
		if keypointExtra then
			fields[keypointExtra] = f32(number(envelope, 3, 0))
		end
		return makeKeypoint(fields)
	end
	local make = define(name, { "Keypoints" }, {
		operators = {},
		tostring = function(v)
			local parts = {}
			for _, point in v.Keypoints do
				table.insert(parts, tostring(point))
			end
			return table.concat(parts, " ")
		end,
	})
	local function build(points)
		if #points < 2 or #points > 20 then
			error(`{name}.new(): requires between 2 and 20 keypoints`, 3)
		end
		for index, point in points do
			expect(point, keypointName, index)
			if index > 1 and point.Time < points[index - 1].Time then
				error(`{name}.new(): all keypoints must be ordered by time`, 3)
			end
			if keypointExtra and point[keypointExtra] < 0 then
				error(`{name}: {string.lower(keypointExtra)} must be non-negative`, 3)
			end
		end
		if points[1].Time ~= 0 then
			error(`{name} must start at time=0.0`, 3)
		elseif points[#points].Time ~= 1 then
			error(`{name} must end at time=1.0`, 3)
		end
		return make({ Keypoints = table.freeze(table.clone(points)) })
	end
	return {
		new = function(first, second)
			if rawType(first) == "table" and typeof(first) == "table" then
				return build(first)
			end
			return build({ keypoint(0, first), keypoint(1, if second == nil then first else second) })
		end,
	}, { new = keypoint }
end
Datatypes.NumberSequence, Datatypes.NumberSequenceKeypoint =
	sequence("NumberSequence", "NumberSequenceKeypoint", "number", "Envelope")
Datatypes.ColorSequence, Datatypes.ColorSequenceKeypoint =
	sequence("ColorSequence", "ColorSequenceKeypoint", "Color3")

------------------------------------------------------------------------------------------------ CFrame

local CFrame = {}
local cframeMethods = {}
local cframe
local makeCFrame = define(
	"CFrame",
	{ "X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22" },
	{
		methods = cframeMethods,
		computed = {
			Position = function(c)
				return vector3(c.X, c.Y, c.Z)
			end,
			Rotation = function(c)
				return cframe(0, 0, 0, c.R00, c.R01, c.R02, c.R10, c.R11, c.R12, c.R20, c.R21, c.R22)
			end,
			XVector = function(c)
				return vector3(c.R00, c.R10, c.R20)
			end,
			YVector = function(c)
				return vector3(c.R01, c.R11, c.R21)
			end,
			ZVector = function(c)
				return vector3(c.R02, c.R12, c.R22)
			end,
			LookVector = function(c)
				return vector3(-c.R02, -c.R12, -c.R22)
			end,
			RightVector = function(c)
				return vector3(c.R00, c.R10, c.R20)
			end,
			UpVector = function(c)
				return vector3(c.R01, c.R11, c.R21)
			end,
		},
		operators = {
			__add = function(a, b)
				pair("add", a, b, "CFrame", "Vector3")
				return cframe(a.X + b.X, a.Y + b.Y, a.Z + b.Z, select(4, cframeMethods.GetComponents(a)))
			end,
			__sub = function(a, b)
				pair("sub", a, b, "CFrame", "Vector3")
				return a + -b
			end,
			__mul = function(a, b)
				if typeof(b) == "Vector3" then
					return cframeMethods.PointToWorldSpace(a, b)
				end
				pair("mul", a, b, "CFrame", "CFrame")
				local function row(x, y, z)
					return x * b.R00 + y * b.R10 + z * b.R20,
						x * b.R01 + y * b.R11 + z * b.R21,
						x * b.R02 + y * b.R12 + z * b.R22
				end
				local position = cframeMethods.PointToWorldSpace(a, b.Position)
				local r00, r01, r02 = row(a.R00, a.R01, a.R02)
				local r10, r11, r12 = row(a.R10, a.R11, a.R12)
				local r20, r21, r22 = row(a.R20, a.R21, a.R22)
				return cframe(position.X, position.Y, position.Z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
			end,
		},
		tostring = function(c)
			return fmt(c:GetComponents())
		end,
	}
)
function cframe(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
	return makeCFrame({
		X = f32(x),
		Y = f32(y),
		Z = f32(z),
		R00 = f32(r00),
		R01 = f32(r01),
		R02 = f32(r02),
		R10 = f32(r10),
		R11 = f32(r11),
		R12 = f32(r12),
		R20 = f32(r20),
		R21 = f32(r21),
		R22 = f32(r22),
	})
end

local function fromAxes(position, x, y, z)
	return cframe(position.X, position.Y, position.Z, x.X, y.X, z.X, x.Y, y.Y, z.Y, x.Z, y.Z, z.Z)
end

local function lookAlong(at, direction, up)
	up = up or Vector3.yAxis
	local z = -direction.Unit
	if direction.Magnitude < 1e-9 then
		return cframe(at.X, at.Y, at.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	local x = up:Cross(z)
	if x.Magnitude < 1e-6 then
		-- Looking straight along the up vector: the engine keeps the X axis stable.
		x = if math.abs(z.Y) > 0.999 then vector3(1, 0, 0) else vector3(0, 0, 1):Cross(z)
	end
	x = x.Unit
	return fromAxes(at, x, z:Cross(x).Unit, z)
end

local function fromQuaternion(x, y, z, qx, qy, qz, qw)
	local length = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if length < 1e-12 then
		return cframe(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	qx, qy, qz, qw = qx / length, qy / length, qz / length, qw / length
	return cframe(
		x,
		y,
		z,
		1 - 2 * (qy * qy + qz * qz),
		2 * (qx * qy - qz * qw),
		2 * (qx * qz + qy * qw),
		2 * (qx * qy + qz * qw),
		1 - 2 * (qx * qx + qz * qz),
		2 * (qy * qz - qx * qw),
		2 * (qx * qz - qy * qw),
		2 * (qy * qz + qx * qw),
		1 - 2 * (qx * qx + qy * qy)
	)
end

local function toQuaternion(c)
	local trace = c.R00 + c.R11 + c.R22
	if trace > 0 then
		local s = math.sqrt(trace + 1) * 2
		return (c.R21 - c.R12) / s, (c.R02 - c.R20) / s, (c.R10 - c.R01) / s, s / 4
	elseif c.R00 > c.R11 and c.R00 > c.R22 then
		local s = math.sqrt(1 + c.R00 - c.R11 - c.R22) * 2
		return s / 4, (c.R01 + c.R10) / s, (c.R02 + c.R20) / s, (c.R21 - c.R12) / s
	elseif c.R11 > c.R22 then
		local s = math.sqrt(1 + c.R11 - c.R00 - c.R22) * 2
		return (c.R01 + c.R10) / s, s / 4, (c.R12 + c.R21) / s, (c.R02 - c.R20) / s
	end
	local s = math.sqrt(1 + c.R22 - c.R00 - c.R11) * 2
	return (c.R02 + c.R20) / s, (c.R12 + c.R21) / s, s / 4, (c.R10 - c.R01) / s
end

function CFrame.new(...)
	local count = select("#", ...)
	local a, b = ...
	if count == 0 then
		return CFrame.identity
	elseif typeof(a) == "Vector3" then
		if typeof(b) == "Vector3" then
			return lookAlong(a, b - a)
		end
		return cframe(a.X, a.Y, a.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	local values = { ... }
	for index = 1, count do
		values[index] = number(values[index], index)
	end
	if count == 3 then
		return cframe(values[1], values[2], values[3], 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif count == 7 then
		return fromQuaternion(table.unpack(values))
	elseif count == 12 then
		return cframe(table.unpack(values))
	end
	return error("Invalid number of arguments: " .. count, 2)
end
function CFrame.lookAt(at, target, up)
	expect(at, "Vector3", 1)
	return lookAlong(at, expect(target, "Vector3", 2) - at, up)
end
function CFrame.lookAlong(at, direction, up)
	return lookAlong(expect(at, "Vector3", 1), expect(direction, "Vector3", 2), up)
end
function CFrame.fromMatrix(position, x, y, z)
	expect(position, "Vector3", 1)
	return fromAxes(position, expect(x, "Vector3", 2), expect(y, "Vector3", 3), z or x:Cross(y).Unit)
end
function CFrame.fromAxisAngle(axis, angle)
	axis = expect(axis, "Vector3", 1).Unit
	local s, c = math.sin(angle / 2), math.cos(angle / 2)
	return fromQuaternion(0, 0, 0, axis.X * s, axis.Y * s, axis.Z * s, c)
end
CFrame.identity = cframe(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)

local function rotation(axis, angle)
	return CFrame.fromAxisAngle(Vector3[axis:lower() .. "Axis"], angle)
end
function CFrame.fromEulerAngles(x, y, z, order)
	order = enumArg(order, "RotationOrder", 4, Enum.RotationOrder.XYZ).Name
	local angles = { X = number(x, 1), Y = number(y, 2), Z = number(z, 3) }
	local result = CFrame.identity
	for axis in order:gmatch(".") do
		result *= rotation(axis, angles[axis])
	end
	return result
end
function CFrame.fromEulerAnglesXYZ(x, y, z)
	return CFrame.fromEulerAngles(x, y, z)
end
CFrame.Angles = CFrame.fromEulerAnglesXYZ
function CFrame.fromEulerAnglesYXZ(x, y, z)
	return CFrame.fromEulerAngles(x, y, z, Enum.RotationOrder.YXZ)
end
CFrame.fromOrientation = CFrame.fromEulerAnglesYXZ
function CFrame.fromRotationBetweenVectors(from, to)
	local axis = expect(from, "Vector3", 1):Cross(expect(to, "Vector3", 2))
	if axis.Magnitude < 1e-6 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis, from:Angle(to))
end

function cframeMethods:GetComponents()
	return self.X,
		self.Y,
		self.Z,
		self.R00,
		self.R01,
		self.R02,
		self.R10,
		self.R11,
		self.R12,
		self.R20,
		self.R21,
		self.R22
end
cframeMethods.components = cframeMethods.GetComponents
function cframeMethods:PointToWorldSpace(point)
	expect(point, "Vector3", 1)
	return cframeMethods.VectorToWorldSpace(self, point) + self.Position
end
function cframeMethods:VectorToWorldSpace(v)
	expect(v, "Vector3", 1)
	return vector3(
		self.R00 * v.X + self.R01 * v.Y + self.R02 * v.Z,
		self.R10 * v.X + self.R11 * v.Y + self.R12 * v.Z,
		self.R20 * v.X + self.R21 * v.Y + self.R22 * v.Z
	)
end
function cframeMethods:VectorToObjectSpace(v)
	expect(v, "Vector3", 1)
	return vector3(
		self.R00 * v.X + self.R10 * v.Y + self.R20 * v.Z,
		self.R01 * v.X + self.R11 * v.Y + self.R21 * v.Z,
		self.R02 * v.X + self.R12 * v.Y + self.R22 * v.Z
	)
end
function cframeMethods:PointToObjectSpace(point)
	expect(point, "Vector3", 1)
	return cframeMethods.VectorToObjectSpace(self, point - self.Position)
end
function cframeMethods:Inverse()
	local position = cframeMethods.VectorToObjectSpace(self, -self.Position)
	return cframe(
		position.X,
		position.Y,
		position.Z,
		self.R00,
		self.R10,
		self.R20,
		self.R01,
		self.R11,
		self.R21,
		self.R02,
		self.R12,
		self.R22
	)
end
function cframeMethods:ToWorldSpace(other)
	return self * expect(other, "CFrame", 1)
end
function cframeMethods:ToObjectSpace(other)
	return cframeMethods.Inverse(self) * expect(other, "CFrame", 1)
end
function cframeMethods:ToEulerAnglesXYZ()
	return f32(math.atan2(-self.R12, self.R22)),
		f32(math.asin(math.clamp(self.R02, -1, 1))),
		f32(math.atan2(-self.R01, self.R00))
end
function cframeMethods:ToEulerAnglesYXZ()
	return f32(math.asin(math.clamp(-self.R12, -1, 1))),
		f32(math.atan2(self.R02, self.R22)),
		f32(math.atan2(self.R10, self.R11))
end
cframeMethods.ToOrientation = cframeMethods.ToEulerAnglesYXZ
function cframeMethods:ToEulerAngles(order)
	local name = enumArg(order, "RotationOrder", 1, Enum.RotationOrder.XYZ).Name
	if name == "XYZ" then
		return self:ToEulerAnglesXYZ()
	elseif name == "YXZ" then
		return self:ToEulerAnglesYXZ()
	end
	return error(`Harness: CFrame.ToEulerAngles({name}) not implemented`)
end
function cframeMethods:ToAxisAngle()
	local x, y, z, w = toQuaternion(self)
	local length = math.sqrt(x * x + y * y + z * z)
	if length < 1e-9 then
		return vector3(1, 0, 0), 0
	end
	return vector3(x / length, y / length, z / length), f32(2 * math.atan2(length, w))
end
function cframeMethods:AngleBetween(other)
	local _, angle = (cframeMethods.Inverse(self) * expect(other, "CFrame", 1)):ToAxisAngle()
	return if angle > math.pi then 2 * math.pi - angle else angle
end
function cframeMethods:FuzzyEq(other, epsilon)
	expect(other, "CFrame", 1)
	return self.Position:FuzzyEq(other.Position, epsilon)
		and self.XVector:FuzzyEq(other.XVector, epsilon)
		and self.YVector:FuzzyEq(other.YVector, epsilon)
end
function cframeMethods:Orthonormalize()
	local x = self.XVector.Unit
	local z = x:Cross(self.YVector).Unit
	return fromAxes(self.Position, x, z:Cross(x), z)
end
function cframeMethods:Lerp(goal, alpha)
	expect(goal, "CFrame", 1)
	alpha = number(alpha, 2)
	local ax, ay, az, aw = toQuaternion(self)
	local bx, by, bz, bw = toQuaternion(goal)
	local dot = ax * bx + ay * by + az * bz + aw * bw
	if dot < 0 then
		bx, by, bz, bw, dot = -bx, -by, -bz, -bw, -dot
	end
	local wa, wb = 1 - alpha, alpha
	if dot < 0.9995 then
		local theta = math.acos(dot)
		wa, wb = math.sin((1 - alpha) * theta) / math.sin(theta), math.sin(alpha * theta) / math.sin(theta)
	end
	local p = self.Position:Lerp(goal.Position, alpha)
	return fromQuaternion(
		p.X,
		p.Y,
		p.Z,
		ax * wa + bx * wb,
		ay * wa + by * wb,
		az * wa + bz * wb,
		aw * wa + bw * wb
	)
end
Datatypes.CFrame = CFrame

-------------------------------------------------------------------------------------------------- Font

local Font = {}
local makeFont = define("Font", { "Family", "Weight", "Style" }, {
	computed = {
		Bold = function(v)
			return v.Weight.Value >= 600
		end,
	},
	tostring = function(v)
		return `Font \{ Family = {v.Family}, Weight = {v.Weight.Name}, Style = {v.Style.Name} }`
	end,
})
function Font.new(family, weight, style)
	if rawType(family) ~= "string" then
		fail(1, "string", family)
	end
	return makeFont({
		Family = family,
		Weight = enumArg(weight, "FontWeight", 2, Enum.FontWeight.Regular),
		Style = enumArg(style, "FontStyle", 3, Enum.FontStyle.Normal),
	})
end
function Font.fromEnum(font)
	local source = roblox.Font.fromEnum(enumArg(font, "Font", 1))
	return Font.new(source.Family, source.Weight, source.Style)
end
function Font.fromName(name, weight, style)
	return Font.new(`rbxasset://fonts/families/{name}.json`, weight, style)
end
function Font.fromId(id, weight, style)
	return Font.new(`rbxassetid://{string.format("%d", number(id, 1))}`, weight, style)
end
Datatypes.Font = Font

----------------------------------------------------------------------------------------------- Content

local Content = {}
local makeContent = define("Content", { "Uri", "Object", "SourceType" }, {
	computed = {
		Uri = function()
			return nil
		end,
		Object = function()
			return nil
		end,
	},
	tostring = function(v)
		return `Content\{{v.Uri or v.SourceType.Name}}`
	end,
})
Content.none = makeContent({ SourceType = Enum.ContentSourceType.None })
function Content.fromUri(uri)
	if uri == "" then
		return Content.none
	end
	return makeContent({ Uri = uri, SourceType = Enum.ContentSourceType.Uri })
end
function Content.fromAssetId(id)
	return Content.fromUri(`rbxassetid://{id}`)
end
function Content.fromObject(object)
	return makeContent({ Object = object, SourceType = Enum.ContentSourceType.Object })
end
--- What AssetService:CreateDataModelContentAsync returns. Scripts can't make it themselves. Each is its own.
function Content.fromOpaque()
	return makeContent({ SourceType = Enum.ContentSourceType.Opaque, id = {} })
end
Datatypes.Content = Content

------------------------------------------------------------------------------------------- 3D odds and ends

local Ray = {}
local makeRay
makeRay = define("Ray", { "Origin", "Direction" }, {
	methods = {
		ClosestPoint = function(self, point)
			local direction = self.Direction.Unit
			return self.Origin + direction * math.max(0, direction:Dot(point - self.Origin))
		end,
		Distance = function(self, point)
			return (self:ClosestPoint(point) - point).Magnitude
		end,
	},
	computed = {
		Unit = function(v)
			return makeRay({ Origin = v.Origin, Direction = v.Direction.Unit })
		end,
	},
	tostring = function(v)
		return `\{{v.Origin}}, \{{v.Direction}}`
	end,
})
function Ray.new(origin, direction)
	return makeRay({ Origin = expect(origin, "Vector3", 1), Direction = expect(direction, "Vector3", 2) })
end
Datatypes.Ray = Ray

local Region3 = {}
local makeRegion3 = define("Region3", { "CFrame", "Size" }, {
	tostring = function(v)
		return `{v.CFrame.Position}; {v.Size}`
	end,
})
function Region3.new(low, high)
	expect(low, "Vector3", 1)
	expect(high, "Vector3", 2)
	return makeRegion3({ CFrame = CFrame.new((low + high) / 2), Size = high - low })
end
Datatypes.Region3 = Region3

local PhysicalProperties = {}
local PHYSICAL = { "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight" }
local makePhysical = define("PhysicalProperties", PHYSICAL, {
	tostring = function(v)
		return fmt(v.Density, v.Friction, v.Elasticity, v.FrictionWeight, v.ElasticityWeight)
	end,
})
function PhysicalProperties.new(density, friction, elasticity, frictionWeight, elasticityWeight)
	if rawTypeof(density) == "EnumItem" then
		local source = roblox.PhysicalProperties.new(enumArg(density, "Material", 1))
		density, friction, elasticity = source.Density, source.Friction, source.Elasticity
		frictionWeight, elasticityWeight = source.FrictionWeight, source.ElasticityWeight
	end
	return makePhysical({
		Density = f32(number(density, 1)),
		Friction = f32(number(friction, 2)),
		Elasticity = f32(number(elasticity, 3)),
		FrictionWeight = f32(number(frictionWeight, 4, 1)),
		ElasticityWeight = f32(number(elasticityWeight, 5, 1)),
	})
end
Datatypes.PhysicalProperties = PhysicalProperties

-- Results of raycasts. Scripts cannot create them, only the harness does.
local makeRaycastResult = define(
	"RaycastResult",
	{ "Instance", "Position", "Normal", "Material", "Distance" },
	{
		tostring = function(v)
			return `RaycastResult\{{v.Instance} @ {v.Position}; Normal = {v.Normal}; Material = {v.Material.Name}}`
		end,
	}
)
function Datatypes.newRaycastResult(instance, position, normal, material, distance)
	return makeRaycastResult({
		Instance = instance,
		Position = position,
		Normal = normal,
		Material = material,
		Distance = f32(distance),
	})
end

local function flags(name, enumName, keys)
	local make = define(name, keys, {
		tostring = function(v)
			local parts = {}
			for _, key in keys do
				if v[key] then
					table.insert(parts, key)
				end
			end
			return table.concat(parts, ", ")
		end,
	})
	return {
		new = function(...)
			local fields = {}
			for _, key in keys do
				fields[key] = false
			end
			for _, item in { ... } do
				if rawTypeof(item) == "EnumItem" and fields[item.Name] ~= nil then
					fields[item.Name] = true
				else
					error(`invalid argument to '{name}.new' (Enum.{enumName} expected)`, 2)
				end
			end
			return make(fields)
		end,
	}
end
Datatypes.Faces = flags("Faces", "NormalId", { "Top", "Bottom", "Left", "Right", "Back", "Front" })
Datatypes.Axes = flags("Axes", "Axis", { "X", "Y", "Z" })

-- A set of Enum.SecurityCapability items, kept as { [name] = true }.
local SecurityCapabilities = {}
local makeCapabilities
local function capabilitySet(...)
	local set = {}
	for index, value in { ... } do
		if typeof(value) == "SecurityCapabilities" then
			for name in value.Set do
				set[name] = true
			end
		elseif rawTypeof(value) == "EnumItem" and value.EnumType == Enum.SecurityCapability then
			set[value.Name] = true
		else
			fail(index, "SecurityCapability", value)
		end
	end
	return set
end
makeCapabilities = define("SecurityCapabilities", { "Set" }, {
	methods = {
		Add = function(self, ...)
			return makeCapabilities({ Set = capabilitySet(self, ...) })
		end,
		Remove = function(self, ...)
			local set = table.clone(self.Set)
			for name in capabilitySet(...) do
				set[name] = nil
			end
			return makeCapabilities({ Set = set })
		end,
		Contains = function(self, ...)
			for name in capabilitySet(...) do
				if not self.Set[name] then
					return false
				end
			end
			return true
		end,
	},
	tostring = function(self)
		local parts = {}
		for name in self.Set do
			table.insert(parts, name)
		end
		table.sort(parts)
		return table.concat(parts, " | ")
	end,
})
function SecurityCapabilities.new(...)
	return makeCapabilities({ Set = capabilitySet(...) })
end
--- What scripts of an experience may do: all but the capabilities of plugins and of Roblox itself.
function SecurityCapabilities.fromCurrent()
	local set = capabilitySet(table.unpack(Enum.SecurityCapability:GetEnumItems()))
	for _, name in
		{ "Plugin", "PluginOrOpenCloud", "LocalUser", "RobloxScript", "RobloxEngine", "InternalTest" }
	do
		set[name] = nil
	end
	return makeCapabilities({ Set = set })
end
Datatypes.SecurityCapabilities = SecurityCapabilities

local PathWaypoint = {}
local makeWaypoint = define("PathWaypoint", { "Position", "Action", "Label" }, {
	tostring = function(v)
		return `\{{v.Position}}, {v.Action.Name}`
	end,
})
function PathWaypoint.new(position, action, label)
	return makeWaypoint({
		Position = expect(position, "Vector3", 1),
		Action = enumArg(action, "PathWaypointAction", 2, Enum.PathWaypointAction.Walk),
		Label = label or "",
	})
end
Datatypes.PathWaypoint = PathWaypoint

local Path2DControlPoint = {}
local makeControlPoint = define("Path2DControlPoint", { "Position", "LeftTangent", "RightTangent" }, {
	tostring = function(v)
		return tostring(v.Position)
	end,
})
function Path2DControlPoint.new(position, left, right)
	local zero = UDim2.new()
	return makeControlPoint({
		Position = if position == nil then zero else expect(position, "UDim2", 1),
		LeftTangent = left or zero,
		RightTangent = right or zero,
	})
end
Datatypes.Path2DControlPoint = Path2DControlPoint

--------------------------------------------------------------------------------------------- TweenInfo

local TweenInfo = {}
local makeTweenInfo = define(
	"TweenInfo",
	{ "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime" },
	{
		tostring = function(v)
			return `Time:{v.Time} DelayTime:{v.DelayTime} RepeatCount:{v.RepeatCount} Reverses:{v.Reverses} `
				.. `EasingDirection:{v.EasingDirection.Name} EasingStyle:{v.EasingStyle.Name}`
		end,
	}
)
function TweenInfo.new(time, style, direction, repeatCount, reverses, delayTime)
	if reverses ~= nil and rawType(reverses) ~= "boolean" then
		fail(5, "boolean", reverses)
	end
	return makeTweenInfo({
		Time = f32(number(time, 1, 1)),
		EasingStyle = enumArg(style, "EasingStyle", 2, Enum.EasingStyle.Quad),
		EasingDirection = enumArg(direction, "EasingDirection", 3, Enum.EasingDirection.Out),
		RepeatCount = trunc(number(repeatCount, 4, 0)),
		Reverses = reverses or false,
		DelayTime = f32(number(delayTime, 6, 0)),
	})
end
Datatypes.TweenInfo = TweenInfo

----------------------------------------------------------------------------- RaycastParams, OverlapParams

--- A value type whose properties can be assigned, with type checks.
local function parameters(name, defaults)
	names[name] = "userdata"
	return {
		new = function()
			local values = {}
			for key, default in defaults do
				values[key] = if rawType(default) == "table" then {} else default
			end
			local self
			self = setmetatable({}, {
				__metatable = name,
				__tostring = function()
					return name
				end,
				__index = function(_, key)
					if key == "AddToFilter" then
						return function(_, instances)
							local list = if typeof(instances) == "Instance" then { instances } else instances
							local merged = table.clone(values.FilterDescendantsInstances)
							table.move(list, 1, #list, #merged + 1, merged)
							values.FilterDescendantsInstances = merged
						end
					elseif values[key] == nil then
						error(`{tostring(key)} is not a valid member of {name}`, 2)
					end
					local value = values[key]
					return if rawType(value) == "table" then table.clone(value) else value
				end,
				__newindex = function(_, key, value)
					local default = defaults[key]
					if default == nil then
						error(`{tostring(key)} is not a valid member of {name}`, 2)
					elseif rawTypeof(default) == "EnumItem" then
						value = Datatypes.toEnum(value, tostring(default.EnumType):gsub("^Enum%.", ""))
							or value
					end
					if typeof(value) ~= typeof(default) then
						error(
							`Unable to assign property {key}. {typeof(default)} expected, got {typeof(value)}`,
							2
						)
					end
					if rawType(value) == "table" then
						for index, instance in value do
							if typeof(instance) ~= "Instance" then
								error(`Unable to cast {typeof(instance)} at index {index} to Instance`, 2)
							end
						end
						value = table.clone(value)
					end
					values[key] = value
				end,
			})
			return self
		end,
	}
end
Datatypes.RaycastParams = parameters("RaycastParams", {
	FilterDescendantsInstances = {},
	FilterType = Enum.RaycastFilterType.Exclude,
	IgnoreWater = false,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
})
Datatypes.OverlapParams = parameters("OverlapParams", {
	FilterDescendantsInstances = {},
	FilterType = Enum.RaycastFilterType.Exclude,
	MaxParts = 0,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
	Tolerance = 0,
})

------------------------------------------------------------------------------------------------ Random

local states = setmetatable({}, { __mode = "k" })
local randomMethods = {}
local makeRandom = define("Random", {}, {
	methods = randomMethods,
	tostring = function()
		return "Random"
	end,
})
local seedCounter = 0

-- xoshiro128+: not the engine's generator, so seeds give different (but repeatable) sequences.
local function nextBits(state)
	local result = (state[1] + state[4]) % 4294967296
	local t = bit32.lshift(state[2], 9)
	state[3] = bit32.bxor(state[3], state[1])
	state[4] = bit32.bxor(state[4], state[2])
	state[2] = bit32.bxor(state[2], state[3])
	state[1] = bit32.bxor(state[1], state[4])
	state[3] = bit32.bxor(state[3], t)
	state[4] = bit32.lrotate(state[4], 11)
	return result
end
local function nextUnit(self)
	local state = states[self]
	return (nextBits(state) + nextBits(state) / 4294967296) / 4294967296
end
local function randomFrom(state)
	-- An empty frozen table would be fine, but each object needs its own identity.
	local object = makeRandom({})
	states[object] = state
	return object
end

local Random = {}
function Random.new(seed)
	if seed == nil then
		seedCounter += 1
		seed = 20011 * seedCounter
	end
	seed = math.floor(number(seed, 1))
	local state = {}
	for index = 1, 4 do
		seed = (seed * 1664525 + 1013904223) % 4294967296
		state[index] = seed
	end
	for _ = 1, 8 do
		nextBits(state)
	end
	return randomFrom(state)
end
function randomMethods:NextNumber(low, high)
	low = number(low, 1, 0)
	high = number(high, 2, 1)
	return low + (high - low) * nextUnit(self)
end
function randomMethods:NextInteger(low, high)
	low, high = trunc(number(low, 1)), trunc(number(high, 2))
	if low > high then
		error("invalid argument #2 to 'NextInteger' (interval is empty)", 2)
	end
	return low + math.floor(nextUnit(self) * (high - low + 1))
end
function randomMethods:NextUnitVector()
	local z, angle = self:NextNumber(-1, 1), self:NextNumber(0, 2 * math.pi)
	local radius = math.sqrt(1 - z * z)
	return vector3(radius * math.cos(angle), radius * math.sin(angle), z)
end
function randomMethods:Shuffle(list)
	for index = #list, 2, -1 do
		local other = self:NextInteger(1, index)
		list[index], list[other] = list[other], list[index]
	end
end
function randomMethods:Clone()
	return randomFrom(table.clone(states[self]))
end
Datatypes.Random = Random

------------------------------------------------------------------------------------------------ DateTime

local MONTHS = {
	"January",
	"February",
	"March",
	"April",
	"May",
	"June",
	"July",
	"August",
	"September",
	"October",
	"November",
	"December",
}
local DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local LONG_FORMATS = {
	LLLL = "dddd, MMMM D, YYYY h:mm A",
	LLL = "MMMM D, YYYY h:mm A",
	LL = "MMMM D, YYYY",
	LTS = "h:mm:ss A",
	LT = "h:mm A",
	L = "MM/DD/YYYY",
	llll = "ddd, MMM D, YYYY h:mm A",
	lll = "MMM D, YYYY h:mm A",
	ll = "MMM D, YYYY",
	l = "M/D/YYYY",
}

-- Longest first, so that MMMM is not read as two MM.
local TOKENS = { "LLLL", "llll", "LLL", "lll", "LTS", "LL", "ll", "LT", "L", "l" }
for _, token in { "YYYY", "YY", "MMMM", "MMM", "MM", "Do", "M", "dddd", "ddd", "DD", "D" } do
	table.insert(TOKENS, token)
end
for _, token in { "HH", "H", "hh", "h", "mm", "m", "SSS", "ss", "s", "A", "a", "d" } do
	table.insert(TOKENS, token)
end

local function parts(self)
	local date = os.date("!*t", self.UnixTimestampMillis // 1000)
	date.ms = self.UnixTimestampMillis % 1000
	return date
end

local function formatDate(self, format)
	local date = parts(self)
	local hour12 = (date.hour + 11) % 12 + 1
	local suffix = if date.day % 100 >= 11 and date.day % 100 <= 13
		then "th"
		else ({ "st", "nd", "rd" })[date.day % 10] or "th"
	local values = {
		YYYY = string.format("%04d", date.year),
		YY = string.format("%02d", date.year % 100),
		MMMM = MONTHS[date.month],
		MMM = MONTHS[date.month]:sub(1, 3),
		MM = string.format("%02d", date.month),
		M = tostring(date.month),
		Do = `{date.day}{suffix}`,
		DD = string.format("%02d", date.day),
		D = tostring(date.day),
		dddd = DAYS[date.wday],
		ddd = DAYS[date.wday]:sub(1, 3),
		d = tostring(date.wday - 1),
		HH = string.format("%02d", date.hour),
		H = tostring(date.hour),
		hh = string.format("%02d", hour12),
		h = tostring(hour12),
		mm = string.format("%02d", date.min),
		m = tostring(date.min),
		ss = string.format("%02d", date.sec),
		s = tostring(date.sec),
		SSS = string.format("%03d", date.ms),
		A = if date.hour < 12 then "AM" else "PM",
		a = if date.hour < 12 then "am" else "pm",
	}
	local out, position = {}, 1
	while position <= #format do
		local literal = format:match("^%[(.-)%]", position)
		if literal then
			table.insert(out, literal)
			position += #literal + 2
			continue
		end
		local matched
		for _, token in TOKENS do
			if format:sub(position, position + #token - 1) == token then
				matched = token
				break
			end
		end
		if matched then
			table.insert(out, values[matched] or formatDate(self, LONG_FORMATS[matched]))
			position += #matched
		else
			table.insert(out, format:sub(position, position))
			position += 1
		end
	end
	return table.concat(out)
end

local function dateTable(self)
	local date = parts(self)
	return {
		Year = date.year,
		Month = date.month,
		Day = date.day,
		Hour = date.hour,
		Minute = date.min,
		Second = date.sec,
		Millisecond = date.ms,
	}
end
local function formatMethod(self, format, locale)
	if rawType(format) ~= "string" then
		fail(1, "string", format)
	elseif rawType(locale) ~= "string" then
		fail(2, "string", locale)
	elseif not locale:lower():match("^en") then
		error(`Harness: DateTime formatting for locale {locale} not implemented`)
	end
	return formatDate(self, format)
end
---------------------------------------------------------------------------------------------------- Secret

-- What secrets have in them, out of reach of scripts.
local sealed: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any
local secret
secret = define("Secret", { "Name" }, {
	methods = {
		AddPrefix = function(self, prefix)
			return Datatypes.secret(self.Name, prefix .. sealed[self])
		end,
		AddSuffix = function(self, suffix)
			return Datatypes.secret(self.Name, sealed[self] .. suffix)
		end,
	},
	tostring = function(self)
		return `Secret({self.Name})`
	end,
})

--- A secret of an experience, as HttpService:GetSecret gives it. Scripts can use it but not read it.
function Datatypes.secret(name: string, content: string)
	local value = secret({ Name = name })
	sealed[value] = content
	return value
end

--- What a secret has in it, for the harness itself. Nil for everything else.
function Datatypes.unseal(value): string?
	return sealed[value]
end

local makeDateTime = define("DateTime", { "UnixTimestampMillis" }, {
	methods = {
		ToIsoDate = function(self)
			return formatDate(self, "YYYY-MM-DD[T]HH:mm:ss[Z]")
		end,
		ToUniversalTime = dateTable,
		ToLocalTime = dateTable,
		FormatUniversalTime = formatMethod,
		FormatLocalTime = formatMethod,
	},
	computed = {
		UnixTimestamp = function(self)
			return self.UnixTimestampMillis // 1000
		end,
	},
	tostring = function(self)
		return tostring(self.UnixTimestampMillis)
	end,
})

--- Builds the DateTime library around a clock. The harness has no time zones: local time is UTC.
function Datatypes.newDateTime(now)
	local DateTime = {}
	function DateTime.now()
		return makeDateTime({ UnixTimestampMillis = math.floor(now() * 1000) })
	end
	function DateTime.fromUnixTimestamp(seconds)
		return makeDateTime({ UnixTimestampMillis = math.floor(number(seconds, 1)) * 1000 })
	end
	function DateTime.fromUnixTimestampMillis(milliseconds)
		return makeDateTime({ UnixTimestampMillis = math.floor(number(milliseconds, 1)) })
	end
	function DateTime.fromUniversalTime(year, month, day, hour, minute, second, millisecond)
		local seconds = os.time({
			year = number(year, 1, 1970),
			month = number(month, 2, 1),
			day = number(day, 3, 1),
			hour = number(hour, 4, 0),
			min = number(minute, 5, 0),
			sec = number(second, 6, 0),
		})
		return makeDateTime({ UnixTimestampMillis = seconds * 1000 + number(millisecond, 7, 0) })
	end
	DateTime.fromLocalTime = DateTime.fromUniversalTime
	function DateTime.fromIsoDate(text)
		local year, month, day, rest = tostring(text):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)(.*)$")
		if not year then
			return nil
		end
		local hour, minute, second = rest:match("^[T ](%d%d):(%d%d):?(%d*)")
		return DateTime.fromUniversalTime(
			tonumber(year),
			tonumber(month),
			tonumber(day),
			tonumber(hour or 0),
			tonumber(minute or 0),
			tonumber(second) or 0
		)
	end
	return DateTime
end

---------------------------------------------------------------------------------------- conversion from Lune

local converters = {
	Vector3 = function(v)
		return vector3(v.X, v.Y, v.Z)
	end,
	Vector2 = function(v)
		return vector2(v.X, v.Y)
	end,
	UDim = function(v)
		return udim(v.Scale, v.Offset)
	end,
	UDim2 = function(v)
		return udim2(v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset)
	end,
	Color3 = function(v)
		return color3(v.R, v.G, v.B)
	end,
	CFrame = function(v)
		return cframe(v:GetComponents())
	end,
	Rect = function(v)
		return Rect.new(v.Min.X, v.Min.Y, v.Max.X, v.Max.Y)
	end,
	Font = function(v)
		return Font.new(v.Family, v.Weight, v.Style)
	end,
	BrickColor = brickColor,
	NumberRange = function(v)
		return NumberRange.new(v.Min, v.Max)
	end,
	NumberSequence = function(v)
		local points = {}
		for index, point in v.Keypoints do
			points[index] = Datatypes.NumberSequenceKeypoint.new(point.Time, point.Value, point.Envelope)
		end
		return Datatypes.NumberSequence.new(points)
	end,
	ColorSequence = function(v)
		local points = {}
		for index, point in v.Keypoints do
			local color = point.Value
			points[index] = Datatypes.ColorSequenceKeypoint.new(point.Time, color3(color.R, color.G, color.B))
		end
		return Datatypes.ColorSequence.new(points)
	end,
	Content = function(v)
		return if v.Uri then Content.fromUri(v.Uri) else Content.none
	end,
	Ray = function(v)
		return Ray.new(
			vector3(v.Origin.X, v.Origin.Y, v.Origin.Z),
			vector3(v.Direction.X, v.Direction.Y, v.Direction.Z)
		)
	end,
	Faces = function(v)
		local list = {}
		for _, name in { "Top", "Bottom", "Left", "Right", "Back", "Front" } do
			if v[name] then
				table.insert(list, Enum.NormalId[name])
			end
		end
		return Datatypes.Faces.new(table.unpack(list))
	end,
	PhysicalProperties = function(v)
		return PhysicalProperties.new(
			v.Density,
			v.Friction,
			v.Elasticity,
			v.FrictionWeight,
			v.ElasticityWeight
		)
	end,
}

--- Converts a Lune value to the type used here. Values that are the same in both pass through.
function Datatypes.fromLune(value)
	local kind = rawTypeof(value)
	if kind == "boolean" or kind == "number" or kind == "string" or kind == "EnumItem" then
		return value
	elseif kind == "table" and Datatypes.typeof(value) ~= "table" then
		return value
	end
	local converter = converters[kind]
	if converter then
		return converter(value)
	end
	return nil
end

return Datatypes
