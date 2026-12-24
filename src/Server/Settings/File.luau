--!strict
--[[
	Reads what Config.luau says, as far as it can be used, with the path of every setting. Mistakes are reported with
	that path instead of failing later.
]]

local OptionRules = require(script.Parent.Parent.Parent.Shared.OptionRules)
local Schema = require(script.Parent.Schema)
local SettingsTypes = require(script.Parent.Parent.Parent.Shared.SettingsTypes)

export type File = {
	--- By path. Missing for what Config.luau leaves out or gets wrong.
	Values: { [string]: SettingsTypes.Box },
	--- Ids of the roles. The one at level 0 is always there.
	Roles: { [string]: boolean },
	DefaultRole: string,
}

type Report = (path: string, text: string) -> ()

local File = {}

local function show(value: any): string
	return if type(value) == "table" then "none" else tostring(value)
end

--- The rule for what the file says. How much something can be at most is only for the page: whoever writes the file
--- may know better, and has the code at hand when it goes wrong.
local function withoutMost(rule: OptionRules.Rule): OptionRules.Rule
	if rule.Clamps or not table.find({ "number", "list", "text" }, rule.Kind) then
		return rule
	end
	local free = table.clone(rule)
	free.Max = nil
	free.Of = if rule.Of then withoutMost(rule.Of) else nil
	return free
end

--- Reads one value. Where the path in Config.luau isn't the one that settings have, `named` is that.
local function read(
	file: File,
	report: Report,
	path: string,
	option: Schema.Option,
	value: any,
	named: string?
)
	if value == nil then
		return
	end
	local usable, problems = OptionRules.Read(withoutMost(option.Rule), value)
	for _, problem in problems do
		local instead = if usable == nil and option.Default ~= nil
			then ` Using {show(option.Default)}.`
			elseif type(usable) == "number" and usable ~= value then ` Using {usable}.`
			else ""
		report(named or path, `{problem}.{instead}`)
	end
	if usable ~= nil then
		file.Values[path] = { V = usable }
	end
end

--- A table of the configuration, or an empty one.
local function getTable(container: any, key: string, path: string, report: Report): { [any]: any }
	local value = container[key]
	if type(value) == "table" then
		return value
	elseif value ~= nil then
		report(path, `expected table, got {typeof(value)}. Leaving it out.`)
	end
	return {}
end

local function readRole(file: File, report: Report, source: any, index: number)
	local place = `Roles[{index}]`
	local id = if type(source) == "table" then source.Id else nil
	if type(id) ~= "string" or #id > OptionRules.MAX_ROLE_ID or not string.match(id, "^[%w_]+$") then
		report(place, "needs an Id made of letters, digits or underscores. Role ignored.")
		return
	end
	id = string.lower(id)
	if type(source.Level) ~= "number" or not (source.Level >= 0) then
		report(`{place}.Level`, "must be a number, 0 or higher. Role ignored.")
		return
	elseif file.Roles[id] then
		report(place, `another role already uses the Id "{id}". Role ignored.`)
		return
	elseif source.Level == 0 and file.DefaultRole ~= "" then
		report(place, `"{file.DefaultRole}" is already the default role at level 0. Role ignored.`)
		return
	end
	file.Roles[id] = true
	if source.Level == 0 then
		file.DefaultRole = id
	end
	local members = getTable(source, "Members", `{place}.Members`, report)
	for name, option in Schema.RoleFields do
		local member = string.match(name, "^Members%.(%a+)$")
		local value = if member then members[member] else source[name]
		read(file, report, `Roles.{id}.{name}`, option, value, `{place}.{name}`)
	end
	if not file.Values[`Roles.{id}.Name`] then
		file.Values[`Roles.{id}.Name`] = { V = source.Id }
	end
end

--- Reads everything. Never raises, whatever is in it.
function File.Read(config: any, report: Report): File
	local file: File = { Values = {}, Roles = {}, DefaultRole = "" }

	--- Tables of the configuration by path, each looked at once.
	local sections: { [string]: { [any]: any } } = { [""] = config }
	local function getSection(path: string): { [any]: any }
		local known = sections[path]
		if not known then
			local parent, name = string.match(path, "^(.*)%.(.-)$")
			known = getTable(getSection(parent or ""), name or path, path, report)
			sections[path] = known
		end
		return known
	end

	for path, map in Schema.Maps do
		-- Whatever the case of the letters.
		local names: { [string]: string } = {}
		for _, option in Schema.Options do
			local name = string.match(option.Path, "([^%.]+)$") :: string
			if option.Path == `{path}.{name}` then
				names[string.lower(name)] = name
			end
		end
		local section: { [any]: any } = {}
		for name, value in getSection(path) do
			local known = if type(name) == "string" then names[string.lower(name)] else nil
			if known then
				section[known] = value
			else
				local why = if type(name) == "string" and map.WhyNot then map.WhyNot(name) else nil
				report(`{path}.{tostring(name)}`, `{why or map.Unknown}.`)
			end
		end
		sections[path] = section
	end

	for _, option in Schema.Options do
		local parent, name = string.match(option.Path, "^(.*)%.(.-)$")
		read(file, report, option.Path, option, getSection(parent or "")[name or option.Path])
	end

	for index, source in getSection("Roles") do
		readRole(file, report, source, index)
	end
	if file.DefaultRole == "" then
		report("Roles", "no role has level 0. Adding a default role without permissions.")
		local id = if file.Roles.player then "default_player" else "player"
		file.Roles[id], file.DefaultRole = true, id
		file.Values[`Roles.{id}.Name`] = { V = "Player" }
		file.Values[`Roles.{id}.Level`] = { V = 0 }
	end

	for name, override in getSection("Commands") do
		local id = string.lower(tostring(name))
		if type(override) ~= "table" or not Schema.Find(`Commands.{id}.Disabled`) then
			report(`Commands.{tostring(name)}`, "must be the name of a command and a table. Leaving it out.")
			continue
		end
		for fieldName, option in Schema.CommandFields do
			read(file, report, `Commands.{id}.{fieldName}`, option, override[fieldName])
		end
	end
	return file
end

return File
