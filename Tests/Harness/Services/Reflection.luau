--!nocheck
-- ReflectionService: the API description of ApiDump.txt in the format of the engine.
local Api = require("../Api")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")

local Enum = Datatypes.Enum
local SecurityCapabilities = Datatypes.SecurityCapabilities

local SCRIPT_TYPES = {
	bool = "boolean",
	double = "number",
	float = "number",
	int = "number",
	int64 = "number",
	string = "string",
	ContentId = "string",
	OptionalCoordinateFrame = "CFrame",
}

local permits = {
	["-"] = SecurityCapabilities.new(),
	P = SecurityCapabilities.new(Enum.SecurityCapability.Plugin),
	L = SecurityCapabilities.new(Enum.SecurityCapability.LocalUser),
	R = SecurityCapabilities.new(Enum.SecurityCapability.RobloxScript),
	X = SecurityCapabilities.new(Enum.SecurityCapability.RobloxEngine),
	-- "N" is missing, since nothing allows those.
}

local function typeOf(member)
	return {
		EngineType = member.type,
		ScriptType = if member.category == "Enum"
			then "EnumItem"
			elseif member.category == "Class" then "Instance"
			else SCRIPT_TYPES[member.type] or member.type,
		EnumType = if member.category == "Enum" then member.type else nil,
		InstanceType = if member.category == "Class" then member.type else nil,
	}
end

--- The filter with its defaults.
local function filterOf(filter)
	filter = filter or {}
	return {
		Security = filter.Security or SecurityCapabilities.fromCurrent(),
		IsA = filter.IsA,
		ExcludeInherited = filter.ExcludeInherited == true,
		ExcludeDisplay = filter.ExcludeDisplay == true,
	}
end

local function describeClass(class, filter)
	local subclasses = {}
	for name, other in Api.classes do
		if other.super == class then
			table.insert(subclasses, name)
		end
	end
	table.sort(subclasses)
	return {
		Name = class.name,
		Superclass = if class.super then class.superName else nil,
		Subclasses = subclasses,
		-- The API description doesn't say which classes are deprecated or can be saved.
		Serialized = class.creatable,
		Display = if filter.ExcludeDisplay then nil else { Category = "General" },
		Permits = {
			New = if class.creatable then permits["-"] else nil,
			GetService = if class.service then permits["-"] else nil,
		},
	}
end

local function isListed(class, filter): boolean
	if filter.IsA and not Api.isA(class, filter.IsA) then
		return false
	end
	-- Classes that scripts can neither create nor get as a service are only listed with every capability.
	return class.creatable or class.service or filter.Security:Contains(Enum.SecurityCapability.RobloxEngine)
end

local function sortedNames(entries)
	local names = {}
	for name in entries do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

--- Lists the methods or events of a class. The compact API description lacks what methods return and events pass,
--- so those fields are missing here.
local function listMembers(kind, className, filter)
	filter = filterOf(filter)
	local current = Api.classes[className]
	if not current then
		return nil
	end
	local result = {}
	while current do
		for _, name in sortedNames(current.own) do
			local member = rawget(current.own, name)
			local allowed = permits[member.read]
			if member.kind == kind and not member.notScriptable and allowed then
				if filter.Security:Contains(allowed) then
					local parameters = {}
					for _, param in member.params or {} do
						table.insert(parameters, { Name = param.name, Type = typeOf(param) })
					end
					table.insert(result, {
						Name = name,
						Owner = current.name,
						Parameters = if kind == "method" then parameters else nil,
						Display = if filter.ExcludeDisplay
							then nil
							else { DeprecationMessage = if member.deprecated then "Deprecated" else nil },
						Permits = if kind == "method" then { Call = allowed } else { Connect = allowed },
					})
				end
			end
		end
		current = if filter.ExcludeInherited then nil else current.super
	end
	return result
end

Instances.define("methods", "ReflectionService", {
	GetMethodsOfClass = function(_, _, className, filter)
		return listMembers("method", className, filter)
	end,
	GetEventsOfClass = function(_, _, className, filter)
		return listMembers("event", className, filter)
	end,
	GetClasses = function(_, _, filter)
		filter = filterOf(filter)
		local result = {}
		for _, name in sortedNames(Api.classes) do
			if isListed(Api.classes[name], filter) then
				table.insert(result, describeClass(Api.classes[name], filter))
			end
		end
		return result
	end,
	GetClass = function(_, _, className, filter)
		filter = filterOf(filter)
		local class = Api.classes[className]
		return if class and isListed(class, filter) then describeClass(class, filter) else nil
	end,
	GetPropertiesOfClass = function(_, _, className, filter)
		filter = filterOf(filter)
		local class = Api.classes[className]
		if not class then
			return nil
		end
		local result = {}
		local current = class
		while current do
			for _, name in sortedNames(current.own) do
				local member = rawget(current.own, name)
				local read = permits[member.read]
				if member.kind ~= "property" or member.notScriptable or not read then
					continue
				elseif filter.Security:Contains(read) then
					table.insert(result, {
						Name = name,
						Owner = current.name,
						Type = typeOf(member),
						Display = if filter.ExcludeDisplay
							then nil
							else {
								Category = member.display,
								DeprecationMessage = if member.deprecated then "Deprecated" else nil,
							},
						Permits = {
							Read = read,
							Write = if member.readOnly then nil else permits[member.write],
						},
					})
				end
			end
			current = if filter.ExcludeInherited then nil else current.super
		end
		return result
	end,
})

return nil
