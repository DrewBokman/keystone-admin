--[[
	Finds what a require by a path leads to, by the rules that Roblox and Luau have, for scripts and tests that read the
	source without running it in the simulated Roblox.

		local Modules = require("./modules")
		Modules.resolve("Client/Shell/Toasts", "@Client/Theme")   --> "Client/Theme"

	Modules are named by their paths from src. One with others in it is named like its folder, without "init".
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local ROOT = "src"

local Modules = {}

local function getFolder(path: string): string
	return string.match(path, "^(.*)/[^/]*$") or ""
end

--- By folder, the aliases in its .config.luau, or false when it has none.
local configs: { [string]: { [string]: string } | false } = {}

local function getAliases(folder: string): { [string]: string } | false
	if configs[folder] == nil then
		local file = `{ROOT}/{if folder == "" then "" else `{folder}/`}.config.luau`
		configs[folder] = if fs.isFile(file)
			then (luau.load(fs.readFile(file), { debugName = file })() :: any).luau.aliases
			else false
	end
	return configs[folder] :: any
end

--- The path of a module that another one requires with some text. Fails when the text can't mean anything. Whether
--- there is such a module isn't checked, see Modules.find.
function Modules.resolve(from: string, text: string): string
	local alias = string.match(text, "^@([^/]+)")
	local at, rest
	if alias == "self" then
		at, rest = from, string.sub(text, 6)
	elseif alias then
		-- The nearest .config on the way up counts, and no other.
		local folder = from
		local aliases: any = false
		repeat
			folder = getFolder(folder)
			aliases = getAliases(folder)
		until aliases or folder == ""
		local value = aliases and aliases[alias]
		if not value then
			error(`{from}: "{text}" has an alias that isn't in .config`)
		end
		at, rest = folder, `{value}{string.sub(text, #alias + 2)}`
	elseif string.find(text, "^%.%.?/") then
		at, rest = getFolder(from), text
	else
		error(`{from}: "{text}" has to begin with ./, ../ or @`)
	end
	local names = if at == "" then {} else string.split(at, "/")
	for _, name in string.split(rest, "/") do
		if name == ".." then
			assert(table.remove(names), `{from}: "{text}" leads out of {ROOT}`)
		elseif name ~= "" and name ~= "." then
			table.insert(names, name)
		end
	end
	return table.concat(names, "/")
end

--- The file of a module, or nil when there is none.
function Modules.find(path: string): string?
	for _, ending in { ".luau", "/init.luau", ".client.luau", "/init.client.luau" } do
		if fs.isFile(`{ROOT}/{path}{ending}`) then
			return `{ROOT}/{path}{ending}`
		end
	end
	return nil
end

--- Source without comments, whose examples may require anything.
function Modules.strip(source: string): string
	source = string.gsub(source, "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(source, "%-%-[^\n]*", ""))
end

--- Everything that a module requires by a path, as it is written.
function Modules.getTexts(source: string): { string }
	local texts = {}
	for text in string.gmatch(Modules.strip(source), "[^%w_.]require%(%s*[\"']([^\"']+)[\"']%s*%)") do
		table.insert(texts, text)
	end
	return texts
end

--- The folders of a side, such as "Client": its own, and those that features have. As paths from src.
function Modules.getFolders(side: string): { string }
	local folders = { side }
	for _, feature in fs.readDir(`{ROOT}/Features`) do
		if fs.isDir(`{ROOT}/Features/{feature}/{side}`) then
			table.insert(folders, `Features/{feature}/{side}`)
		end
	end
	table.sort(folders, function(a, b)
		return a ~= b and (a == side or (b ~= side and a < b))
	end)
	return folders
end

return Modules
