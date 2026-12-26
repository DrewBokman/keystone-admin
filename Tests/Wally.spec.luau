--!strict
--[[
	The Wally packages: that both are small enough, and that Start puts the same together from them as the model has.
	They are laid out here as `wally install` does it, and built with Rojo.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox: any = require("@lune/roblox")

--- The largest package that the registry takes, and some room below that.
local MOST = 2 * 1024 * 1024 - 100 * 1024
local FOLDER = "build/wally-test"

local function run(program: string, ...: string): string
	local result = process.exec(program, { ... })
	assert(result.ok, `{program}: {result.stderr}`)
	return result.stdout
end

--- Every script below an instance, by its path, with its class and source.
local function scriptsOf(root: any): { [string]: string }
	local found = {}
	local function visit(one: any, path: string)
		if one:IsA("LuaSourceContainer") then
			assert(not found[path], `{path} is there twice`)
			found[path] = `{one.ClassName}\n{one.Source}`
		end
		for _, child in one:GetChildren() do
			visit(child, `{path}/{child.Name}`)
		end
	end
	visit(root, "Keystone")
	return found
end

if fs.isDir(FOLDER) then
	fs.removeDir(FOLDER)
end
local version = assert(string.match(fs.readFile("wally/keystone/wally.toml"), '\nversion = "([%d%.]+)"'))
for _, name in { "keystone", "keystone-client" } do
	assert(
		string.find(fs.readFile(`wally/{name}/wally.toml`), `\nversion = "{version}"`, 1, true),
		"the packages have other versions"
	)
end
assert(
	string.find(fs.readFile("wally/keystone/wally.toml"), `keystone-client@={version}"`, 1, true),
	"it needs another version of the second half"
)
assert(
	string.find(fs.readFile("wally/README.md"), `keystone@{version}"`, 1, true),
	"the README has another version"
)

local index = `{FOLDER}/ServerPackages/_Index`
run("sh", "scripts/wally.sh", `{FOLDER}/made`)
for _, name in { "keystone", "keystone-client" } do
	local zip = `{FOLDER}/{name}.zip`
	-- About what Wally makes of it.
	run("sh", "-c", `cd {FOLDER}/made/{name} && zip -qr ../../{name}.zip .`)
	local size = #fs.readFile(zip)
	assert(size < MOST, `{name} is {size} bytes, and the registry takes 2 MiB at most`)
	local at = `{index}/drewbokman_{name}@{version}`
	run("sh", "-c", `mkdir -p "{at}" && mv {FOLDER}/made/{name} "{at}/{name}"`)
end
local ownFolder = `{index}/drewbokman_keystone@{version}`
fs.writeFile(
	`{ownFolder}/KeystoneClient.lua`,
	`return require(script.Parent.Parent["drewbokman_keystone-client@{version}"]["keystone-client"])\n`
)
fs.writeFile(
	`{FOLDER}/ServerPackages/Keystone.lua`,
	`return require(script.Parent._Index["drewbokman_keystone@{version}"]["keystone"])\n`
)
fs.writeFile(
	`{FOLDER}/default.project.json`,
	'{ "name": "Test", "tree": { "$className": "DataModel", "ServerScriptService": { "ServerPackages": { "$path": "ServerPackages" } } } }'
)
run("rojo", "build", `{FOLDER}/default.project.json`, "-o", `{FOLDER}/place.rbxl`)
run("rojo", "build", "model.project.json", "-o", `{FOLDER}/model.rbxm`)

local game = roblox.deserializePlace(fs.readFile(`{FOLDER}/place.rbxl`))
local service = game:GetService("ServerScriptService")
local loaded: { [any]: any } = {}

--- Runs a module of the place as Roblox would, once.
local function load(module: any): any
	if loaded[module] == nil then
		local environment: any = {
			game = game,
			script = module,
			require = load,
			Instance = roblox.Instance,
			typeof = function(value: any): string
				return if type(value) == "userdata" then "Instance" else typeof(value)
			end,
		}
		loaded[module] = luau.load(module.Source, { environment = environment, debugName = module.Name })()
	end
	return loaded[module]
end

local loader = service.ServerPackages._Index[`drewbokman_keystone@{version}`].keystone.Keystone.Loader
assert(loader.Disabled, "it starts by itself, without the settings")
local package = load(service.ServerPackages.Keystone)
assert(not pcall(package.Start, { Config = {} }), "it takes a table for the settings")

local config = roblox.Instance.new("ModuleScript")
config.Name, config.Source = "Settings", "return { Mine = true }"
local themes = roblox.Instance.new("Folder")
local theme = roblox.Instance.new("ModuleScript")
theme.Name, theme.Source, theme.Parent = "Mine", "return {}", themes
local keystone = package.Start({ Config = config, Themes = themes })
assert(package.Start() == keystone, "it starts twice")
assert(keystone.Parent == service and keystone.Name == "Keystone", "it is somewhere else")
assert(not keystone.Loader.Disabled, "it doesn't start")

local made = scriptsOf(keystone)
local model = scriptsOf(roblox.deserializeModel(fs.readFile(`{FOLDER}/model.rbxm`))[1])
assert(made["Keystone/Config"] == "ModuleScript\nreturn { Mine = true }", "it has other settings")
assert(made["Keystone/Themes/Mine"], "the theme is missing")
made["Keystone/Config"], made["Keystone/Themes/Mine"] = model["Keystone/Config"], nil
local count = 0
for path, source in model do
	count += 1
	assert(made[path] == source, `{path} is missing or different`)
	made[path] = nil
end
assert(next(made) == nil, `{next(made)} is too much`)
assert(count > 400, `only {count} scripts`)
fs.removeDir(FOLDER)
print(`  ok    the Wally packages have all {count} scripts of the model\n\n1 passed, 0 failed`)
