--!strict
--- Writes settings as lines that can be pasted into Config.luau, right above "return Config". What isn't saved yet
--- is left out.

local Client = script.Parent.Parent.Parent.Parent
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Values = require(Client.Stores.GameSettings.Values)

local ConfigText = {}

--- Longest list that is written on one line.
local MAX_LINE = 90

--- Words that can't be a key without brackets.
local RESERVED: { [string]: boolean } = {}
for word in
	string.gmatch(
		"and break do else elseif end false for function if in local nil not or repeat return then true until while",
		"%a+"
	)
do
	RESERVED[word] = true
end

local function writeKey(key: any): string
	if type(key) == "string" and string.match(key, "^[%a_][%w_]*$") and not RESERVED[key] then
		return key
	end
	return `[{if type(key) == "string" then string.format("%q", key) else tostring(key)}]`
end

--- A value as Luau, with more lines indented by a number of tabs.
function ConfigText.Value(value: any, depth: number?): string
	local tabs = depth or 0
	if type(value) == "string" then
		return string.format("%q", value)
	elseif type(value) == "number" then
		return OptionRules.WriteNumber(value)
	elseif typeof(value) == "Vector3" then
		local vector: Vector3 = value
		return string.format("Vector3.new(%.6g, %.6g, %.6g)", vector.X, vector.Y, vector.Z)
	elseif type(value) ~= "table" then
		return tostring(value)
	end
	local parts: { string } = {}
	if #value > 0 then
		for index, entry in value do
			parts[index] = ConfigText.Value(entry, tabs + 1)
		end
	else
		local keys: { any } = {}
		for key in value do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		for index, key in keys do
			parts[index] = `{writeKey(key)} = {ConfigText.Value(value[key], tabs + 1)}`
		end
	end
	if #parts == 0 then
		return "{}"
	end
	local line = `\{ {table.concat(parts, ", ")} \}`
	if #line <= MAX_LINE and not string.find(line, "\n") then
		return line
	end
	local indent = string.rep("\t", tabs + 1)
	return `\{\n{indent}{table.concat(parts, `,\n{indent}`)},\n{string.rep("\t", tabs)}\}`
end

--- One role with its fields in the order that Config.luau has them.
local function writeRole(role: Values.Role): string
	local fields: { string } = {
		`Id = {ConfigText.Value(role.Id)}`,
		`Name = {ConfigText.Value(role.Name)}`,
		`Level = {ConfigText.Value(role.Level)}`,
	}
	if role.Color ~= "" then
		table.insert(fields, `Color = {ConfigText.Value(role.Color)}`)
	end
	if role.Inherits then
		table.insert(fields, `Inherits = {ConfigText.Value(role.Inherits)}`)
	end
	table.insert(fields, `Permissions = {ConfigText.Value(role.Permissions, 2)}`)
	if not role.IsDefault then
		local members =
			{ `Users = {ConfigText.Value(role.Users, 3)}`, `Groups = {ConfigText.Value(role.Groups, 3)}` }
		if #role.Passes > 0 then
			table.insert(members, `GamePasses = {ConfigText.Value(role.Passes, 3)}`)
		end
		table.insert(fields, `Members = \{ {table.concat(members, ", ")} \}`)
	end
	return `\t\{\n\t\t{table.concat(fields, ",\n\t\t")},\n\t\},`
end

--- Everything that counts in this place now, or only what isn't the way Config.luau has it. Empty when that is
--- nothing.
function ConfigText.Write(given: Values.View, isOnlyChanged: boolean): string
	local view = table.clone(given)
	view.Drafts = {}
	local lines: { string } = {}

	--- Tables of Config.luau that are known to be there.
	local isThere: { [string]: boolean } = {}
	for path, value in view.Snapshot.Values do
		if value.IsSet then
			local parent = string.match(path, "^(.*)%.[^%.]+$")
			while parent do
				isThere[parent] = true
				parent = string.match(parent, "^(.*)%.[^%.]+$")
			end
		end
	end
	local function requireParents(path: string)
		local at = 1
		while true do
			local dot = string.find(path, ".", at, true)
			if not dot then
				return
			end
			local parent = string.sub(path, 1, dot - 1)
			if not isThere[parent] then
				isThere[parent] = true
				table.insert(lines, `Config.{parent} = Config.{parent} or \{\}`)
			end
			at = dot + 1
		end
	end

	for _, option in view.Outline.Options do
		local reading = Values.Read(view, option.Path)
		local value = Values.GetValue(view, option.Path)
		if reading.From == "instead" then
			continue
		elseif isOnlyChanged and OptionRules.Same(reading.Now, value.Config.V) then
			continue
		elseif not isOnlyChanged and not value.IsSet and reading.From == "usual" then
			continue
		end
		requireParents(option.Path)
		table.insert(lines, `Config.{option.Path} = {ConfigText.Value(reading.Now)}`)
	end

	local areRolesChanged, areCommandsChanged = false, false
	for path in view.Snapshot.Values do
		local family = Values.Split(path)
		local isSaved =
			not OptionRules.Same(Values.Read(view, path).Now, Values.GetValue(view, path).Config.V)
		areRolesChanged = areRolesChanged or (family == "Roles" and isSaved)
		areCommandsChanged = areCommandsChanged or (family == "Commands" and isSaved)
	end
	for _, role in view.Snapshot.Roles do
		areRolesChanged = areRolesChanged or role.Gone ~= nil or role.From ~= "config"
	end
	if areRolesChanged or not isOnlyChanged then
		local roles: { string } = {}
		for _, role in Values.GetPresentRoles(view) do
			table.insert(roles, writeRole(role))
		end
		table.insert(lines, `Config.Roles = \{\n{table.concat(roles, "\n")}\n\}`)
	end
	if areCommandsChanged or not isOnlyChanged then
		local commands: { [string]: { [string]: any } } = {}
		for path in view.Snapshot.Values do
			local family, name, field = Values.Split(path)
			local now = Values.Read(view, path).Now
			if family == "Commands" and now ~= nil and now ~= false then
				local entry = commands[name :: string] or {}
				entry[field :: string] = now
				commands[name :: string] = entry
			end
		end
		table.insert(lines, `Config.Commands = {ConfigText.Value(commands)}`)
	end
	return table.concat(lines, "\n")
end

return ConfigText
