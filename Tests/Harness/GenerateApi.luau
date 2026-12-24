--!nocheck
-- Regenerates ApiDump.txt, the compact Roblox API description that the harness checks every access against.
--
--   curl -sSLo API-Dump.json \
--     https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/API-Dump.json
--   lune run Tests/Harness/GenerateApi.luau API-Dump.json
--
-- One line per class or member, fields separated by "|":
--   C|ClassName|Superclass|tags
--   P|Name|Category:Type|readSecurity writeSecurity|tags|category in the Properties window
--   F|Name|security|tags|param:Category:Type[=] ...        ("=" marks a parameter with a default)
--   E|Name|security|tags
--   K|Name|security|tags                                    (callback, such as OnServerInvoke)
-- Tags: R read only, N not scriptable, D deprecated, Y yields, S service, X not creatable, A allowed in
-- functions bound with RunService:BindToSimulation ("simulation access").
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local SECURITY = {
	None = "-",
	PluginSecurity = "P",
	LocalUserSecurity = "L",
	RobloxScriptSecurity = "R",
	RobloxSecurity = "X",
	NotAccessibleSecurity = "N",
	NotScriptable = "N",
}
local TAGS = {
	ReadOnly = "R",
	NotScriptable = "N",
	Deprecated = "D",
	Yields = "Y",
	CanYield = "Y",
	Service = "S",
	NotCreatable = "X",
}

local function tagsOf(entry)
	local out = {}
	for _, tag in entry.Tags or {} do
		if type(tag) == "string" and TAGS[tag] and not table.find(out, TAGS[tag]) then
			table.insert(out, TAGS[tag])
		end
	end
	if entry.SimulationAccess then
		table.insert(out, "A")
	end
	return table.concat(out)
end

local function security(value)
	return assert(SECURITY[value], `unknown security {value}`)
end

local function typeOf(description)
	return `{description.Category}:{description.Name}`
end

local input = assert(process.args[1], "usage: lune run GenerateApi.luau <API-Dump.json>")
local dump = serde.decode("json", fs.readFile(input))
local lines = {}

table.sort(dump.Classes, function(a, b)
	return a.Name < b.Name
end)

for _, class in dump.Classes do
	table.insert(lines, `C|{class.Name}|{class.Superclass}|{tagsOf(class)}`)
	for _, member in class.Members do
		local tags = tagsOf(member)
		local kind = member.MemberType
		if kind == "Property" then
			local read, write = security(member.Security.Read), security(member.Security.Write)
			table.insert(
				lines,
				`P|{member.Name}|{typeOf(member.ValueType)}|{read}{write}|{tags}|{member.Category or ""}`
			)
		elseif kind == "Function" then
			local params = {}
			for _, param in member.Parameters do
				local suffix = if param.Default ~= nil then "=" else ""
				table.insert(params, `{(param.Name :: string):gsub("%s", "")}:{typeOf(param.Type)}{suffix}`)
			end
			table.insert(
				lines,
				`F|{member.Name}|{security(member.Security)}|{tags}|{table.concat(params, " ")}`
			)
		elseif kind == "Event" then
			table.insert(lines, `E|{member.Name}|{security(member.Security)}|{tags}`)
		elseif kind == "Callback" then
			table.insert(lines, `K|{member.Name}|{security(member.Security)}|{tags}`)
		end
	end
end

local here = debug.info(1, "s"):gsub("[^/]+$", "")
fs.writeFile(`{here}ApiDump.txt`, table.concat(lines, "\n") .. "\n")
print(`wrote {#lines} lines`)
