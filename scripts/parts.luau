--[[
	Writes src/Server/Parts.luau: which modules every module on players' devices requires. The server sends nobody a
	module without those, see src/Server/Delivery.luau.

		lune run scripts/parts.luau          writes the file
		lune run scripts/parts.luau check    fails when the file is out of date
]]

local fs = require("@lune/fs")
local process = require("@lune/process")

local Modules = require("./modules")

local PATH = "src/Server/Parts.luau"

--- Everything that a device may have. Of a feature that is only what is in its folders Client and Shared.
local folders = { "Themes" }
for _, side in { "Client", "Shared" } do
	for _, folder in Modules.getFolders(side) do
		table.insert(folders, folder)
	end
end

--- Modules that require something whose name is only known while they run. Whoever makes them do that also sees
--- to it that it is there. Anywhere else such a line is a mistake.
local DYNAMIC = {
	["Client/Main"] = "the staff's part, sent with the role",
	["Client/EffectRunner"] = "effects, sent when they start",
	["Client/MoveInput"] = "Roblox's PlayerModule",
	["Shared/Disguise"] = "Config, only on the server",
	["Client/Theme/Library"] = "themes, which everyone has",
}

local HEADER = [[
--!strict
--[=[
	What every module on players' devices requires. Paths are from the folder of Keystone.

	Written by scripts/parts.luau. Run it again after adding a module or a require instead of editing this file.
]=]

return {
]]

--- By path, the source of every module and client script.
local sources: { [string]: string } = {}

local function read(folder: string, path: string)
	for _, entry in fs.readDir(folder) do
		local full = `{folder}/{entry}`
		if fs.isDir(full) then
			read(full, `{path}/{entry}`)
			continue
		end
		local name = string.match(entry, "^(.-)%.client%.luau$")
			or string.match(entry, "^(.-)%.local%.luau$")
			or string.match(entry, "^(.-)%.luau$")
		if name then
			sources[if name == "init" then path else `{path}/{name}`] = fs.readFile(full)
		end
	end
end

--- Where a way through instances such as "script.Parent.Theme" leads from a module, or nil when that isn't clear. Themes
--- that owners wrote can have those.
local function follow(expression: string, aliases: { [string]: { string } }): { string }?
	local first, rest = string.match(expression, "^(%a[%w_]*)(.*)$")
	local start = first and aliases[first]
	if not start or string.find(rest :: string, "[^%w_%.]") then
		return nil
	end
	local at = table.clone(start)
	for step in string.gmatch(rest :: string, "[^%.]+") do
		if step == "Parent" then
			table.remove(at)
		else
			table.insert(at, step)
		end
	end
	return at
end

local function getRequired(path: string, source: string): { string }
	local aliases: { [string]: { string } } = { script = string.split(path, "/") }
	local required: { [string]: boolean } = {}
	for _, text in Modules.getTexts(source) do
		local at = Modules.resolve(path, text)
		if not sources[at] then
			error(`{path}: require("{text}") is no module that players could have`)
		end
		required[at] = true
	end
	for _, line in string.split(Modules.strip(source), "\n") do
		local name, value = string.match(line, "^%s*local ([%w_]+) = (.-)%s*$")
		local expression = string.match(line, "require%(([^%)\"']*)%)")
		if expression and not string.find(line, "[\"'`].*require%(") then
			local found = follow(expression, aliases)
			local at = if found then table.concat(found, "/") else ""
			if sources[at] then
				required[at] = true
			elseif not DYNAMIC[path] then
				error(`{path}: require({expression}) is no module that players could have`)
			end
		elseif string.find(line, "%(require :: any%)") and not DYNAMIC[path] then
			error(
				`{path} requires something that only it knows. Add it to DYNAMIC in this script and say why.`
			)
		elseif name and value then
			value = string.gsub(string.gsub(value, "^%((.-) :: any%)", "%1"), " :: %a+$", "")
			aliases[name] = follow(value, aliases) :: any
		end
	end
	local list = {}
	for at in required do
		table.insert(list, at)
	end
	table.sort(list)
	return list
end

for _, folder in folders do
	read(`src/{folder}`, folder)
end
local paths = {}
for path in sources do
	table.insert(paths, path)
end
table.sort(paths)

--- By its name, the module of each effect. The server starts effects by name, so there can't be two.
local effects: { [string]: string } = {}
for _, path in paths do
	local name = string.match(path, "^Client/Effects/([^/]+)$")
		or string.match(path, "^Features/[^/]+/Client/Effects/([^/]+)$")
	if name then
		assert(not effects[name], `{effects[name]} and {path} are both the effect {name}`)
		effects[name] = path
	end
end

local lines = { HEADER }
for _, path in paths do
	table.insert(lines, `\t["{path}"] = "{table.concat(getRequired(path, sources[path]), " ")}",\n`)
end
table.insert(lines, "} :: { [string]: string }\n")
local written = table.concat(lines)

if process.args[1] == "check" then
	if not fs.isFile(PATH) or fs.readFile(PATH) ~= written then
		print(`{PATH} is out of date. Run: lune run scripts/parts.luau`)
		process.exit(1)
	end
	print(`{PATH} is up to date.`)
else
	fs.writeFile(PATH, written)
	print(`Wrote {#paths} modules to {PATH}.`)
end
