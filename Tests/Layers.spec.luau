-- Run with `lune run Tests/Layers.spec.luau` from the repository root.
-- Checks which parts of the client depend on which, and that only themes decide how things look.
local fs = require("@lune/fs")

local ROOT = "src/Client"

-- What each folder may use, besides itself. Everything may use Shared.
local ALLOWED = {
	Core = {},
	Theme = { "Core" },
	Components = { "Core", "Theme" },
	Stores = { "Core" },
	Capes = { "Core", "Stores" },
	Shake = { "Core", "Theme", "Stores", "EffectRunner" },
	Shell = { "Core", "Theme", "Components", "Stores", "Sounds" },
	Apps = { "Core", "Theme", "Components", "Stores", "Shell" },
	-- EffectRunner says which other effects are on, and Capes how much detail this device can take.
	Effects = {
		"Core",
		"Capes",
		"Theme",
		"Components",
		"Stores",
		"Shake",
		"Sounds",
		"LocalCharacter",
		"MoveInput",
		"EffectRunner",
	},
}

-- Literals that belong in a theme: { pattern, what it is }
local LOOKS = {
	{ "Color3%.%l+%(", "a colour" },
	{ "BrickColor%.", "a colour" },
	{ "ColorSequence%.new%(", "a colour" },
	{ "[\"'`]#%x%x%x%x%x%x[\"'`]", "a colour" },
	{ "Font%.%a+%(", "a font" },
	{ "Enum%.Font[%.W]", "a font" },
	{ "rbxasset://fonts", "a font" },
	{ "TextSize%s*=%s*%d", "a text size" },
	{ "CornerRadius%s*=%s*UDim%.new%(0,", "a radius" },
	{ "rbxassetid://", "an uploaded image" },
}

-- Not part of the interface: these light the world, or draw something in it. A field for colours has all of them
local EXEMPT = {
	["Components/ColorField"] = true,
	["Effects/Aurora/Look"] = true,
	["Effects/Disaster/Kit"] = true,
	["Effects/Disaster/Stars"] = true,
	["Effects/Disco"] = true,
	["Effects/Eclipse/Look"] = true,
	["Effects/Fireworks/Look"] = true,
	["Effects/Fullbright"] = true,
	["Effects/Horde/Look"] = true,
	["Effects/Lens/Look"] = true,
	["Effects/Lightning/Look"] = true,
	["Effects/Meteors/Look"] = true,
	["Effects/Nuke/Look"] = true,
	["Effects/Photo/Filters"] = true,
	-- Emotes of Roblox.
	["Effects/Photo/Poses"] = true,
	["Effects/Replay/Look"] = true,
	["Effects/Sandstorm/Look"] = true,
	["Effects/Tornado/Look"] = true,
	["Effects/Volcano/Look"] = true,
	["Effects/Earthquake/Look"] = true,
	["Effects/Blackhole/Look"] = true,
	["Effects/Boss/Look"] = true,
	["Effects/Flood/Look"] = true,
	["Effects/Tsunami/Look"] = true,
	["Effects/Avalanche/Look"] = true,
	["Effects/Weather/init"] = true,
	["Effects/Weather/Kinds"] = true,
	["Effects/Weather/Picture"] = true,
	["Effects/Wield/Look"] = true,
}

local problems = {}
local function problem(text)
	table.insert(problems, text)
end

-- Source without comments, whose examples may show anything
local function strip(source)
	source = string.gsub(source, "%-%-%[%[.-%]%]", "")
	return (string.gsub(source, "%-%-[^\n]*", ""))
end

-- The module below ROOT that a require expression means, as a list of names. Names such as
-- Client are local variables that are defined at the top of the file.
local function resolve(path, source, expression)
	local names = string.split(expression, ".")
	local first = table.remove(names, 1)
	local base
	if first == "script" then
		base = string.split(`Client/{path}`, "/")
		if base[#base] == "init" then
			table.remove(base)
		end
	else
		local definition = string.match(source, `\nlocal {first} = ([%w_%.]+)\n`)
		base = definition and resolve(path, source, definition)
		if not base then
			return nil
		end
	end
	for _, name in names do
		if name == "Parent" then
			table.remove(base)
		else
			table.insert(base, name)
		end
	end
	return base
end

local checked = 0
local function check(folder, path, source)
	for expression in string.gmatch(source, "require%(([%w_%.]+)%)") do
		local target = resolve(path, source, expression)
		if not target then
			problem(`{path} requires {expression}, whose first name is not defined at the top`)
			continue
		end
		local file = `src/{table.concat(target, "/")}`
		if not fs.isFile(`{file}.luau`) and not fs.isFile(`{file}/init.luau`) then
			problem(`{path} requires {expression}, which doesn't exist`)
		end
		checked += 1
		if target[1] == "Shared" or (folder == "Theme" and target[1] == "Themes") then
			continue
		end
		local used = target[2]
		if target[1] ~= "Client" or (used ~= folder and not table.find(ALLOWED[folder], used)) then
			problem(`{folder} may not use {table.concat(target, "/")} ({path})`)
		elseif folder == "Apps" and used == "Apps" and target[3] ~= string.split(path, "/")[2] then
			problem(`{path} may not use another app`)
		end
	end
	if
		folder == "Stores"
		and (string.find(source, "Instance%.new") or string.find(source, "Core%.New%f[%W]"))
	then
		problem(`{path} may not make instances`)
	end
	if folder ~= "Theme" and not EXEMPT[path] then
		for _, look in LOOKS do
			local found = string.match(source, `[^\n]*{look[1]}[^\n]*`)
			if found then
				problem(`{path} has {look[2]} of its own: {string.match(found, "^%s*(.-)%s*$")}`)
			end
		end
	end
end

local function visit(folder, relative)
	for _, name in fs.readDir(`{ROOT}/{relative}`) do
		local path = `{relative}/{name}`
		if fs.isDir(`{ROOT}/{path}`) then
			visit(folder, path)
		elseif string.match(name, "%.luau$") then
			check(folder, string.sub(path, 1, -6), strip(fs.readFile(`{ROOT}/{path}`)))
		end
	end
end

for folder in ALLOWED do
	visit(folder, folder)
end
for _, name in fs.readDir(ROOT) do
	if fs.isDir(`{ROOT}/{name}`) and not ALLOWED[name] then
		problem(`{ROOT}/{name} is a folder that this spec doesn't know. Add what it may use`)
	end
end

assert(checked > 150, `only {checked} requires were found`)
if #problems > 0 then
	error(table.concat(problems, "\n"))
end
print("Client layer and look checks passed")
