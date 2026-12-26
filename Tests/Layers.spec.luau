-- Run with `lune run Tests/Layers.spec.luau` from the repository root.
-- Checks which parts of the code depend on which, that features only know of each other where that is written down here,
-- and that only themes decide how things look.
local fs = require("@lune/fs")

local Modules = require("../scripts/modules")

-- What each folder of the client may use, besides itself. Everything may use Shared. The same folders inside of a feature
-- have the same rules, and Panel there is a part of Apps/Panel.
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

-- The other features that each one may use. It should be few: what several of them are made of belongs into Server, Client
-- or Shared. Undo and Discord aren't listed, since whatever happens may be taken back and told there.
local USES: { [string]: { string } } = {
	Announcements = { "Moderation" },
	AntiCheat = { "Moderation", "Replays", "Reports" },
	Automation = { "Shortcuts" },
	-- They look where Skies says that there is something to see.
	Bots = { "Capes", "Skies" },
	-- What it calls to help are zombies, and what it throws lands as meteors do.
	Boss = { "Bots", "Games", "Meteors" },
	-- Whoever watches a replay looks around with it.
	Camera = { "Replays" },
	Character = { "AntiCheat" },
	-- Shows, exports and deletes what all others have saved.
	Data = {
		"Automation",
		"Capes",
		"Code",
		"Moderation",
		"Notes",
		"Replays",
		"Reports",
		"Shortcuts",
		"StaffStats",
		"Teleport",
	},
	Discord = { "AntiCheat", "Reports" },
	Films = { "Games" },
	-- What moves people is allowed by the anti-cheat, and ends when a round begins.
	Gadgets = { "AntiCheat", "Games" },
	-- Zombies are bots, freeze tag uses the freeze ray, and winners get fireworks.
	Games = { "Bots", "Fireworks", "Gadgets", "Looks" },
	General = { "Capes" },
	Logs = { "AntiCheat" },
	Looks = { "Capes" },
	-- The big one and the volcano have the cloud of the nuke.
	Meteors = { "Nuke" },
	-- What staff do counts, and notes about somebody are next to their ban.
	Moderation = { "Notes", "StaffStats" },
	Party = { "Moderation", "Polls" },
	Replays = { "AntiCheat", "Camera", "Watch" },
	-- Calls to other servers are asked like a poll.
	Reports = { "AntiCheat", "Notes", "Polls", "Replays", "StaffStats" },
	-- Bends bodies as the bots do that are drawn near the camera.
	Sandstorm = { "Bots" },
	Settings = { "AntiCheat", "Capes", "Code" },
	StaffStats = { "Reports" },
	Undo = { "Tools" },
	Volcano = { "AntiCheat", "Nuke" },
	Watch = { "Moderation" },
}

-- What isn't in a feature and uses some all the same. Main, Staff, Report and Interface start them, and the panel has a page
-- for each. The anti-cheat has to be told by whatever moves players, and says with Allowances how.
local STARTS: { [string]: { string } } = {
	["API"] = { "AntiCheat" },
	["Client/Apps/CommandBar"] = { "Shortcuts" },
	["Client/Apps/CommandBar/Line"] = { "Shortcuts" },
	["Client/Apps/Panel"] = {
		"AntiCheat",
		"Automation",
		"Code",
		"Logs",
		"Moderation",
		"Reports",
		"Roles",
		"Settings",
		"StaffStats",
	},
	["Client/Apps/Panel/Commands"] = { "Shortcuts" },
	["Client/Apps/Panel/Nav"] = { "Settings" },
	["Client/Apps/Panel/Person"] = { "AntiCheat", "Notes" },
	["Client/Main"] = { "Capes" },
	["Client/Report"] = { "Reports" },
	["Client/Shell/Interface"] = { "Announcements", "Polls" },
	["Client/Shell/Room"] = { "Polls" },
	["Client/Staff"] = { "AntiCheat", "Code", "Reports", "Settings", "Shortcuts", "Undo" },
	["Client/Stores/Panel"] = { "Automation", "Code" },
	["Server/Characters"] = { "AntiCheat" },
	["Server/Delivery"] = { "AntiCheat" },
	["Server/Dex"] = { "AntiCheat" },
	["Server/Dex/Guard"] = { "Moderation" },
	["Server/Dex/OwnTraffic"] = { "AntiCheat" },
	["Server/Dispatcher"] = { "Code", "Undo" },
	["Server/Effects"] = { "AntiCheat" },
	["Server/Hold"] = { "AntiCheat" },
	["Server/Main"] = {
		"AntiCheat",
		"Automation",
		"Capes",
		"Code",
		"Discord",
		"Movement",
		"Notes",
		"Replays",
		"Reports",
		"Settings",
		"Shortcuts",
		"StaffStats",
		"Undo",
	},
	["Server/Services/Copies"] = { "Bots" },
	["Server/Services/Loose"] = { "Gadgets" },
	["Server/Services/Surge/Land"] = { "Avalanche" },
	["Server/Services/Surge/WaterPeople"] = { "AntiCheat" },
	["Server/Settings"] = { "AntiCheat" },
	["Server/Settings/Schema"] = { "AntiCheat" },
}

--- What everybody may tell about what happened.
local TOLD = { "Discord", "Undo" }

--- Whether a path may lead up more than one folder. "@Client/..." says the same and stays right when a file moves.
local MAY_CLIMB = false

-- Copied from elsewhere, or sent to devices without the rest, so they find their own parts in other ways.
local ELSEWHERE = {
	"Fragments",
	"Features/Code/Server/Code/DexEditor/CodeExecution",
	"Features/Code/Server/Code/Package",
	"Server/Dex/Dex_Client",
	"Server/Lumen",
}
-- These require modules whose names they only learn while they run.
local DYNAMIC = {
	["Client/EffectRunner"] = true,
	["Client/Main"] = true,
	["Client/MoveInput"] = true,
	["Client/Theme/Library"] = true,
	["Loader"] = true,
	["Features/AntiCheat/Server/AntiCheat"] = true,
	["Server/Main"] = true,
	["Shared/Disguise"] = true,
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
	["Effects/Portals/Look"] = true,
	["Effects/Ride/Look"] = true,
	-- Emotes of Roblox.
	["Effects/Photo/Poses"] = true,
	["Effects/Replay/Look"] = true,
	["Effects/Sandstorm/Look"] = true,
	["Effects/Tornado/Look"] = true,
	["Effects/Volcano/Look"] = true,
	["Effects/Earthquake/Look"] = true,
	["Effects/Blackhole/Look"] = true,
	["Effects/Boss/Look"] = true,
	["Effects/Surge/Look"] = true,
	["Effects/Tsunami/Look"] = true,
	["Effects/Avalanche/Look"] = true,
	["Effects/Weather/init"] = true,
	["Effects/Weather/Kinds"] = true,
	["Effects/Lightning/Picture"] = true,
	["Effects/Wield/Look"] = true,
}

local problems = {}
local function problem(text)
	table.insert(problems, text)
end

--- The feature that a module is of, or nil. The side is Client, Server, Shared, Themes, or its own name at the top.
local function locate(path: string): (string?, string, { string })
	local names = string.split(path, "/")
	local feature
	if names[1] == "Features" then
		table.remove(names, 1)
		feature = table.remove(names, 1)
	end
	return feature, table.remove(names, 1) :: string, names
end

--- The folder of the client that counts for a module, and the app that it is of.
local function getLayer(feature: string?, names: { string }): (string, string?)
	if feature and names[1] == "Panel" then
		return "Apps", "Panel"
	end
	return names[1], if names[1] == "Apps" then names[2] else nil
end

local checked = 0
local function checkRequire(path: string, target: string)
	local feature, side, names = locate(path)
	local otherFeature, otherSide, otherNames = locate(target)
	local isStart = STARTS[path] ~= nil and table.find(STARTS[path], otherFeature :: any) ~= nil
	checked += 1

	if side ~= otherSide and otherSide ~= "Shared" then
		local isTheme = (side == "Client" and names[1] == "Theme" and otherSide == "Themes")
			or (side == "Themes" and otherSide == "Client")
		local isTop = side == "API" or side == "Loader"
		if not isTheme and not isTop and otherSide ~= "Config" then
			problem(`{path} is part of {side} and may not use {target}`)
			return
		end
	end
	if otherFeature and otherFeature ~= feature and not isStart and not table.find(TOLD, otherFeature) then
		if not feature then
			problem(
				`{path} is for all features and may not use {target}. Add it to STARTS if that is what it is for`
			)
		elseif not USES[feature] or not table.find(USES[feature], otherFeature) then
			problem(
				`{feature} may not use {otherFeature}: {path} requires {target}. Say why in USES, or share it`
			)
		end
	end
	if side == "Client" and otherSide == "Client" then
		local layer, app = getLayer(feature, names)
		local otherLayer, otherApp = getLayer(otherFeature, otherNames)
		if ALLOWED[layer] and otherLayer ~= layer and not table.find(ALLOWED[layer], otherLayer) then
			problem(`{layer} may not use {target} ({path})`)
		elseif app and otherApp and app ~= otherApp then
			problem(`{path} may not use another app`)
		end
	end
end

local function check(path: string, file: string)
	local source = Modules.strip(fs.readFile(file))
	for _, text in Modules.getTexts(source) do
		local ok, target = pcall(Modules.resolve, path, text)
		if not ok then
			problem(tostring(target))
		elseif not Modules.find(target) then
			problem(`{path} requires "{text}", which doesn't exist`)
		else
			checkRequire(path, target)
			if string.find(text, "../..", 1, true) and not MAY_CLIMB then
				problem(`{path} requires "{text}". Begin at @Client, @Server, @Shared or @Features instead`)
			end
		end
	end
	local _, side, names = locate(path)
	if not DYNAMIC[path] then
		local other = string.match(source, "[^%w_]require%([%a_][%w_%.]*%)")
		if other then
			problem(`{path} has{other}, which should be a path`)
		end
	end
	if side ~= "Client" then
		return
	end

	local layer = getLayer(locate(path), names)
	local own = `{table.concat(names, "/")}{if string.find(file, "/init%.") then "/init" else ""}`
	if
		layer == "Stores" and (string.find(source, "Instance%.new") or string.find(source, "Core/New[\"']"))
	then
		problem(`{path} may not make instances`)
	end
	if layer ~= "Theme" and ALLOWED[layer] and not EXEMPT[own] then
		for _, look in LOOKS do
			local found = string.match(source, `[^\n]*{look[1]}[^\n]*`)
			if found then
				problem(`{path} has {look[2]} of its own: {string.match(found, "^%s*(.-)%s*$")}`)
			end
		end
	end
end

local function visit(folder: string)
	for _, name in fs.readDir(`src/{folder}`) do
		local path = if folder == "" then name else `{folder}/{name}`
		if table.find(ELSEWHERE, path) then
			continue
		elseif fs.isDir(`src/{path}`) then
			visit(path)
		elseif string.match(name, "%.luau$") and name ~= ".config.luau" then
			path = string.gsub(string.gsub(path, "%.luau$", ""), "%.%l+$", "")
			check(string.gsub(path, "/init$", ""), `src/{folder}{if folder == "" then "" else "/"}{name}`)
		end
	end
end
visit("")

for _, folder in Modules.getFolders("Client") do
	for _, name in fs.readDir(`src/{folder}`) do
		local isKnown = if folder == "Client" then ALLOWED[name] else ALLOWED[name] or name == "Panel"
		if fs.isDir(`src/{folder}/{name}`) and not isKnown then
			problem(`src/{folder}/{name} is a folder that this spec doesn't know. Add what it may use`)
		end
	end
end
for _, feature in fs.readDir("src/Features") do
	for _, name in fs.readDir(`src/Features/{feature}`) do
		if name ~= "Client" and name ~= "Server" and name ~= "Shared" then
			problem(`src/Features/{feature}/{name} is neither Client, Server nor Shared`)
		end
	end
end

assert(checked > 3000, `only {checked} requires were found`)
if #problems > 0 then
	error(table.concat(problems, "\n"))
end
print("Layer, feature and look checks passed")
