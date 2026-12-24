--!strict
--[[
	Finds the themes in the Themes folder, checks them and fills in what they leave out.

		Library.load("Paper")   -> Theme.Resolved, always usable
		Library.list()          -> { { Id = "Graphite", Name = "Graphite" }, ... }

	Mistakes are reported with the theme's name. A token that can't be used falls back to the
	theme it extends, and a theme that can't be read at all to the default one.
]]

local Client = script.Parent.Parent
local Theme = require(script.Parent)
local Warn = require(script.Parent.Parent.Core.Warn)

--- The one every other theme is filled up with.
local DEFAULT = "Graphite"

--- Text sizes below this can't be read on a phone.
local MIN_TEXT_SIZE = 12

local STRENGTHS = { Light = true, Medium = true, Heavy = true }

--- Tokens that are worked out unless a theme sets them.
local OPTIONAL = { Colors = { Selected = "Color3" } }

local Library = {}

local folder: Instance = Client.Parent.Themes
local loaded: { [string]: Theme.Resolved } = {}

local function problem(id: string, message: string)
	Warn(`Theme "{id}": {message}`)
end

--- Why a token can't have a value, or nil.
local function check(group: string, name: string, value: any): string?
	local default = (Theme.Defaults :: any)[group][name]
	local expected = if default ~= nil
		then typeof(default)
		else OPTIONAL[group] and (OPTIONAL :: any)[group][name]
	if not expected then
		return "is not a token"
	end
	if typeof(value) ~= expected then
		return if expected == "Color3"
			then `has to be a color such as "#5EC2B7"`
			else `has to be a {expected}, not a {typeof(value)}`
	end
	if type(value) == "number" and not (value >= 0 and value < math.huge) then
		return "has to be 0 or higher"
	elseif group == "TextSizes" and value < MIN_TEXT_SIZE then
		return `has to be at least {MIN_TEXT_SIZE}`
	elseif name == "BlurStrength" and not STRENGTHS[value] then
		return "has to be Light, Medium or Heavy"
	elseif (group == "Motion" and name == "Speed" or group == "Density") and value < 0.25 then
		return "has to be at least 0.25"
	end
	return nil
end

--- Loads a theme and what it extends. Visiting holds the themes on the way here.
local function resolve(id: string, visiting: { [string]: boolean }): Theme.Resolved?
	if loaded[id] then
		return loaded[id]
	end
	local module = folder:FindFirstChild(id)
	if not module or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, source = pcall(require :: any, module)
	if not ok or type(source) ~= "table" then
		problem(id, if ok then "it has to return a table." else `it could not be loaded: {source}`)
		return nil
	end

	visiting[id] = true
	local base: Theme.Resolved? = nil
	local parent = source.Extends
	if parent ~= nil then
		if type(parent) ~= "string" or visiting[parent] then
			problem(id, `it can't extend {tostring(parent)}. Using {DEFAULT} instead.`)
		else
			base = resolve(parent, visiting)
			if not base then
				problem(id, `it extends "{parent}", which can't be used. Using {DEFAULT} instead.`)
			end
		end
	end
	visiting[id] = nil

	local tokens: Theme.Tokens = {}
	for group, values in (if base then base.Tokens else Theme.Defaults) :: any do
		tokens[group] = table.clone(values)
	end
	for group, values in if type(source.Tokens) == "table" then source.Tokens else {} do
		if not tokens[group] or type(values) ~= "table" then
			problem(id, `Tokens.{tostring(group)} is not a group of tokens.`)
			continue
		end
		for name, raw in values do
			local value = if type(raw) == "string" then Theme.hex(raw) or raw else raw
			local wrong = check(group, name, value)
			if wrong then
				problem(id, `Tokens.{group}.{tostring(name)} {wrong}.`)
			else
				tokens[group][name] = value
			end
		end
	end

	local components = if base then table.clone(base.Components) else {}
	for name, component in if type(source.Components) == "table" then source.Components else {} do
		if type(component) == "function" then
			components[name] = component
		else
			problem(id, `Components.{tostring(name)} has to be a function.`)
		end
	end

	local theme: Theme.Resolved = {
		Id = id,
		Name = if type(source.Name) == "string" then source.Name else id,
		Tokens = tokens,
		Components = components,
	}
	loaded[id] = theme
	return theme
end

--- A theme by its file name, or the default one when it can't be used.
function Library.load(id: string): Theme.Resolved
	local theme = resolve(id, {})
	if not theme then
		problem(id, `it can't be used. Showing {DEFAULT} instead.`)
		theme = resolve(DEFAULT, {})
	end
	return theme
		or { Id = DEFAULT, Name = DEFAULT, Tokens = Theme.Defaults, Components = {} } :: Theme.Resolved
end

--- Every theme there is, sorted by name.
function Library.list(): { { Id: string, Name: string } }
	local list: { { Id: string, Name: string } } = {}
	for _, module in folder:GetChildren() do
		local theme = resolve(module.Name, {})
		if theme then
			table.insert(list, { Id = theme.Id, Name = theme.Name })
		end
	end
	table.sort(list, function(a: { Id: string, Name: string }, b: { Id: string, Name: string })
		return a.Name < b.Name
	end)
	return list
end

return Library
