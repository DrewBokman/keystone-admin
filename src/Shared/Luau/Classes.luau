--!nonstrict
--[[
	Which members every class has, for the suggestions of an editor. ReflectionService knows them. Reading all of
	them would hold up the game for a moment, so a class is only looked at when its members are first needed.

	Returns { Classes }, where each class is { Name, Superclass, Properties, Functions, Events, Tags } by its name,
	as Assist wants them. Members that scripts can't use aren't in there.
]]

local ReflectionService = game:GetService("ReflectionService")

--- Types that go by another name in code.
local PRIMITIVES = { bool = true, double = true, float = true, int = true, int64 = true }

--- What code calls a type, as { Name, Category }, or nil when it can't be used.
local function describeType(reflected): { Name: string, Category: string }?
	if not reflected then
		return nil
	elseif reflected.EnumType then
		return { Name = reflected.EnumType, Category = "Enum" }
	elseif reflected.InstanceType then
		return { Name = reflected.InstanceType, Category = "Class" }
	elseif not reflected.ScriptType then
		return nil -- Such as a list or several values, whose name code can't use
	elseif PRIMITIVES[reflected.EngineType] then
		return { Name = reflected.EngineType, Category = "Primitive" }
	end
	return { Name = reflected.ScriptType, Category = "DataType" }
end

--- What a method returns. The engine's own names tell what a list has in it, such as "Instances".
local function nameReturned(reflected): string?
	local described = describeType(reflected)
	if described and described.Name ~= "table" then
		return described.Name
	end
	return reflected and reflected.EngineType
end

local function isDeprecated(member): boolean
	return member.Display ~= nil and member.Display.DeprecationMessage ~= nil
end

--- Reads the members of one class with a method of ReflectionService, or nothing when that isn't allowed.
local function read(method: string, className: string): { any }
	local ok, members = pcall(function()
		return (ReflectionService :: any)[method](ReflectionService, className, { ExcludeInherited = true })
	end)
	return if ok and members then members else {}
end

local READERS = {
	Properties = function(className: string)
		local result = {}
		for _, property in read("GetPropertiesOfClass", className) do
			local valueType = describeType(property.Type)
			if valueType then
				local tags = {
					Deprecated = isDeprecated(property) or nil,
					-- Old names of properties, which aren't always marked as deprecated
					Hidden = string.match(property.Name, "^%l") ~= nil or nil,
				}
				table.insert(result, { Name = property.Name, ValueType = valueType, Tags = tags })
			end
		end
		return result
	end,
	Functions = function(className: string)
		local result = {}
		for _, method in read("GetMethodsOfClass", className) do
			table.insert(result, {
				Name = method.Name,
				ReturnType = nameReturned(method.ReturnType),
				Tags = { Deprecated = isDeprecated(method) or nil },
			})
		end
		return result
	end,
	Events = function(className: string)
		local result = {}
		for _, event in read("GetEventsOfClass", className) do
			table.insert(result, { Name = event.Name, Tags = { Deprecated = isDeprecated(event) or nil } })
		end
		return result
	end,
}

local function readClasses()
	local classes = {}
	-- selene: allow(undefined_variable)
	local current = SecurityCapabilities.fromCurrent()
	local ok, listed = pcall(function()
		-- Without this it leaves out classes that scripts can't make, such as Player.
		-- selene: allow(undefined_variable)
		local all = SecurityCapabilities.new(table.unpack(Enum.SecurityCapability:GetEnumItems()))
		return ReflectionService:GetClasses({ Security = all })
	end)
	for _, class in if ok then listed else {} do
		local permits = class.Permits
		local tags = {
			Service = permits.GetService ~= nil or nil,
			NotCreatable = not (permits.New and current:Contains(permits.New)) or nil,
			Deprecated = isDeprecated(class) or nil,
		}
		classes[class.Name] = setmetatable({ Name = class.Name, Tags = tags }, {
			__index = function(self, key: string)
				local value = nil
				if key == "Superclass" then
					value = classes[class.Superclass or ""]
				elseif READERS[key] then
					value = READERS[key](class.Name)
				end
				rawset(self, key, value)
				return value
			end,
		})
	end
	return classes
end

return function()
	return setmetatable({}, {
		__index = function(self, key: string)
			if key ~= "Classes" then
				return nil
			end
			local classes = readClasses()
			rawset(self, "Classes", classes)
			return classes
		end,
	})
end
