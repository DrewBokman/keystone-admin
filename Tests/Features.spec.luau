--[[
	Features in folders of their own, and requires by a path: what a device gets of them, that commands and effects are
	found wherever they are, and that "@Client" and the like mean what they mean in Roblox.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Modules = require("../scripts/modules")
local ShowWorld = require("./ShowWorld")

local test = Harness.test
local OWNER = 1

--- A server that hides or not, and what "prepare" does with Keystone before it starts.
local function newWorld(isHidden: boolean, prepare: ((keystone: any, world: any) -> ())?)
	local world = Harness.new({ hidden = isHidden, creatorId = OWNER })
	if prepare then
		prepare(world.game.ServerScriptService.Keystone, world)
	end
	world:bootServer()
	return world
end

local function join(world, name: string, id: number)
	local player = world:addPlayer({ Name = name, UserId = id })
	return player, world:bootClient(player)
end

local made = 0

--- A module with some source, as if somebody had written one.
local function newModule(world, name: string, parent: any, source: string)
	local module = world:env().Instance.new("ModuleScript")
	module.Name = name
	-- What was compiled is kept by the path.
	made += 1
	Instances.record(module).source = { text = source, path = `{name} {made}` }
	module.Parent = parent
	return module
end

local function newFolder(world, name: string, parent: any)
	local folder = world:env().Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

--- Every instance of Keystone that a device has, by path, in the tree and in containers.
local function seen(world, client): { [string]: any }
	local tree = Harness.tree(world)
	return client:run(function()
		local found = {}
		local function look(root, path)
			for _, child in root:GetChildren() do
				found[path .. child.Name] = child
				look(child, `{path}{child.Name}/`)
			end
		end
		look(tree, "")
		for _, gui in client.player:FindFirstChildOfClass("PlayerGui"):GetChildren() do
			if gui:FindFirstChild("Features") or gui:FindFirstChild("Client") then
				look(gui, "")
			end
		end
		return found
	end)
end

--- The features that a path from what a device has names.
local function featureOf(path: string): string?
	return string.match(path, "^Features/([^/]+)")
end

--- By name, whether each feature has something for devices.
local function getFeatures(world): { [string]: boolean }
	local list = {}
	for _, feature in world.game.ServerScriptService.Keystone.Features:GetChildren() do
		list[feature.Name] = feature:FindFirstChild("Client") ~= nil
			or feature:FindFirstChild("Shared") ~= nil
	end
	return list
end

local function assertNothingOfServer(world, paths, who: string)
	local features = getFeatures(world)
	for path, instance in paths do
		local names = string.split(path, "/")
		assert(names[1] ~= "Server" and names[3] ~= "Server", `{who} was sent {path}`)
		assert(
			instance.Name ~= "Commands" or names[1] ~= "Features" or names[3] == "Client",
			`{who} was sent {path}`
		)
		if names[1] == "Features" and names[2] then
			assert(features[names[2]], `{who} was told that there is {names[2]}`)
			assert(not names[3] or names[3] == "Client" or names[3] == "Shared", `{who} was sent {path}`)
		end
	end
end

----------------------------------------------------------------------------------------------- what a device gets

test(
	"no device is sent anything of the server's part of a feature, nor the name of one without another part",
	function()
		for _, isHidden in { true, false } do
			local world = newWorld(isHidden)
			local _, bob = join(world, "Bob", 30)
			local olivia, staff = join(world, "Olivia", OWNER)
			world:run(1)
			for _, line in { "tsunami", "bot me 3", "fly", "storm" } do
				ShowWorld.succeed(world, olivia, line)
			end
			world:run(2)
			assertNothingOfServer(world, seen(world, bob), "Bob")
			assertNothingOfServer(world, seen(world, staff), "Olivia")
			assert(seen(world, staff)["Features/Movement/Client/Effects/Fly"], "she flies without the effect")
		end
	end
)

test("without a role a device isn't even told the names of features for staff", function()
	local world = newWorld(true)
	local bob, client = join(world, "Bob", 30)
	world:run(1)
	local named = {}
	for path in seen(world, client) do
		local feature = featureOf(path)
		if feature then
			named[feature] = true
		end
	end
	-- What everyone has: messages, polls, capes, and the button for reports.
	for _, feature in { "Announcements", "Polls", "Capes", "Reports" } do
		assert(named[feature], `{feature} is missing`)
		named[feature] = nil
	end
	assert(next(named) == nil, `Bob knows of {next(named)}`)

	-- An effect tells of its own feature, and of none that uses it.
	local olivia = join(world, "Olivia", OWNER)
	world:run(1)
	ShowWorld.succeed(world, olivia, "fly bob")
	world:run(1)
	for path in seen(world, client) do
		local feature = featureOf(path)
		assert(
			not feature or table.find({ "Announcements", "Polls", "Capes", "Reports", "Movement" }, feature),
			`Bob knows of {feature}`
		)
	end
	assert(bob.Parent)
	world:assertNoErrors()
end)

test("a list that names something of the server doesn't get it sent", function()
	for _, path in
		{
			"Features/Undo/Server/Undo",
			"Features/Undo/Server/Commands",
			"Server/Settings",
			"Loader",
			"Features",
		}
	do
		local world = newWorld(true, function(keystone, world)
			local Parts = world:require(keystone.Server.Parts)
			Parts[path] = ""
			Parts["Client/Main"] ..= ` {path}`
			Parts["Client/Staff"] ..= ` {path}`
		end)
		local _, client = join(world, "Olivia", OWNER)
		world:run(1)
		local paths = seen(world, client)
		assert(paths["Client/Staff"], "she has no panel")
		assertNothingOfServer(world, paths, "Olivia")
		assert(not paths.Loader and not paths["Server/Settings"], `{path} was sent`)
	end
end)

test(
	"a game with names of its own after @ doesn't matter, and a folder that isn't complete says so",
	function()
		local function start(missing: string?)
			local world = Harness.new({ hidden = true, creatorId = OWNER })
			local service = world.game.ServerScriptService
			newModule(world, ".config", service, [[return { luau = { aliases = { Server = "./Server" } } }]])
			newFolder(world, "Server", service)
			if missing then
				service.Keystone:FindFirstChild(missing):Destroy()
			end
			world:bootServer()
			return world
		end
		local whole = start()
		local _, client = join(whole, "Olivia", OWNER)
		whole:run(3)
		whole:assertNoErrors()
		assert(#client:gui():GetChildren() > 1, "it doesn't begin")
		for _, name in { ".config", "Shared", "Features" } do
			local ok, problem = pcall(function()
				start(name):assertNoErrors()
			end)
			assert(
				not ok
					and string.find(
						problem,
						`isn't complete, so it did not start. Missing: {name}. `,
						1,
						true
					),
				problem
			)
		end
	end
)

test("the device waits for .config, which arrives last here", function()
	for _, isHidden in { true, false } do
		local world = newWorld(isHidden)
		local config = Harness.tree(world):FindFirstChild(".config")
		local tree = config.Parent
		config.Parent = nil
		local _, client = join(world, "Olivia", OWNER)
		world:run(3)
		assert(
			#client:gui():GetChildren() == 0 or not client:gui():FindFirstChild("KeystoneLauncher"),
			"it began already"
		)
		world:assertNoErrors()
		config.Parent = tree
		world:run(3)
		world:assertNoErrors()
		assert(#client:gui():GetChildren() > 1, "it doesn't begin")
	end
end)

test("what Dex gets of Keystone's modules has the aliases next to it", function()
	local world = newWorld(true)
	local olivia, client = join(world, "Olivia", OWNER)
	world:run(1)
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	local folder = newFolder(world, "Copy", olivia.PlayerGui)
	Delivery.Copy({ "Shared/Luau/Assist" }, folder)
	world:run(0.5)
	local config = folder:FindFirstChild(".config")
	assert(config and folder.Shared.Luau.Assist, "something is missing")
	assert(type(client:require(folder.Shared.Luau.Assist)) == "table", "it can't be required")
	world:assertNoErrors()
end)

-------------------------------------------------------------------------------------------- commands and effects

test("a folder with Server/Commands is all that a feature needs to have commands", function()
	local world = newWorld(true, function(keystone, world)
		local server = newFolder(world, "Server", newFolder(world, "Zoo", keystone.Features))
		newModule(
			world,
			"Commands",
			server,
			[[
				local Registry = require("@Server/Registry")
				local Lion = require("./Lion")
				assert(Registry.Find)
				return {
					{
						Name = "lion",
						Category = "Fun",
						Description = "Roars.",
						Undo = "nothing",
						Run = function()
							return Lion
						end,
					},
				}
			]]
		)
		newModule(world, "Lion", server, [[return "Roar."]])
		-- One that is broken takes no other one down, and neither does what is no feature at all.
		newModule(
			world,
			"Commands",
			newFolder(world, "Server", newFolder(world, "Aardvark", keystone.Features)),
			"error('oh')"
		)
		newFolder(world, "Commands", newFolder(world, "Server", newFolder(world, "Empty", keystone.Features)))
		newFolder(world, "Nothing", keystone.Features)
	end)
	local errors = world:clearErrors()
	local isNamed = false
	for _, entry in errors do
		isNamed = isNamed
			or string.find(entry.message, "Could not load the commands of Aardvark", 1, true) ~= nil
	end
	assert(isNamed, "nobody is told which feature is broken")
	local olivia, client = join(world, "Olivia", OWNER)
	world:run(1)
	assert(ShowWorld.succeed(world, olivia, "lion") ~= false)
	ShowWorld.succeed(world, olivia, "heal me")
	for path in seen(world, client) do
		assert(not string.find(path, "Zoo", 1, true) and not string.find(path, "Aardvark", 1, true), path)
	end
	world:assertNoErrors()
end)

test("a feature that somebody deletes is gone, and the others work", function()
	local world = newWorld(true, function(keystone)
		keystone.Features.Flood:Destroy()
		keystone.Features.Fun:Destroy()
	end)
	world:clearErrors()
	local olivia = join(world, "Olivia", OWNER)
	world:run(1)
	ShowWorld.succeed(world, olivia, "fly me")
	ShowWorld.succeed(world, olivia, "tsunami")
	world:run(2)
	world:assertNoErrors()
	local Registry = world:require(world.game.ServerScriptService.Keystone.Server.Registry)
	assert(not Registry.Find("flood") and Registry.Find("tsunami"), "the wrong command is gone")
end)

test("an effect is found by its name in any feature, also when a folder is called the same", function()
	for _, isHidden in { true, false } do
		local world = newWorld(isHidden)
		local olivia, client = join(world, "Olivia", OWNER)
		world:run(1)
		ShowWorld.succeed(world, olivia, "storm")
		world:run(1)
		assert(seen(world, client)["Features/Weather/Client/Effects/Lightning"], "the storm isn't there")
		assert(seen(world, client)["Client/Effects/Lightning"].ClassName == "Folder")
		local Runner = client:require(Harness.find(Harness.tree(world), "Client", "EffectRunner"))
		assert(Runner.IsRunning("Lightning"), "the storm doesn't run")
		world:assertNoErrors()
	end
end)

----------------------------------------------------------------------------------------------------- aliases

--- Requires a module that requires something, from somewhere in the tree of the server.
local function try(world, parent: any, text: string): (boolean, any)
	local module = newModule(world, "Asks", parent, `return \{ Value = require("{text}") }`)
	local ok, result = pcall(function()
		return world:require(module).Value
	end)
	world:clearErrors()
	module:Destroy()
	return ok, result
end

test("the harness reads aliases as Roblox does", function()
	local world = newWorld(false)
	local keystone = world.game.ServerScriptService.Keystone
	local deep = keystone.Features.Tornado.Server
	local Format = world:require(keystone.Server.Format)

	local ok, value = try(world, deep, "@Server/Format")
	assert(ok and value == Format, "an alias from below gives another module")
	ok, value = try(world, keystone, "@Server/Format")
	assert(ok and value == Format, "it counts for what lies next to .config")
	ok, value = try(world, deep, "@Server/../Shared/Duration")
	assert(ok and value == world:require(keystone.Shared.Duration), "a path may go up again")
	for _, text in
		{
			"@Nothing/Format",
			"@Server/Nothing",
			"@rbx-core/Format",
			"Server/Format",
			"/Server/Format",
			"@Server",
			"../../../../../../Nothing",
		}
	do
		assert(not try(world, deep, text), `{text} was found`)
	end
	-- What isn't below it knows none of them.
	assert(not try(world, world.game.ServerScriptService, "@Server/Format"), "it counts outside as well")
	assert(not try(world, nil, "@Server/Format"), "it counts for a module that is nowhere")

	-- A nearer .config takes the place of the other one, and doesn't add to it.
	local near = newModule(world, ".config", deep, [[return { luau = { aliases = { Near = "./Whirl" } } }]])
	ok, value = try(world, deep, "@Near")
	assert(ok and value == world:require(deep.Whirl), "the nearest one doesn't count")
	assert(not try(world, deep, "@Server/Format"), "one further up counts as well")
	near:Destroy()
	ok = try(world, deep, "@Server/Format")
	assert(ok, "the one further up doesn't count again")
	world:run(1)
end)

test("a require by a path doesn't wait", function()
	local world = newWorld(false)
	local keystone = world.game.ServerScriptService.Keystone
	local began = world.scheduler.now
	assert(not try(world, keystone.Client, "./Late"), "it is there already")
	assert(world.scheduler.now == began, "it waited")
end)

test("scripts that read the source find the same modules as Roblox does", function()
	for _, case in
		{
			{ "Client/Shell/Toasts", "@Client/Theme", "Client/Theme" },
			{ "Client/Shell/Toasts", "./Room", "Client/Shell/Room" },
			{ "Client/Theme", "./Core/New", "Client/Core/New" },
			{ "Client/Theme", "@self/Motion", "Client/Theme/Motion" },
			{ "Features/Discord/Server/Alerts/Webhook", "@Server/../Config", "Config" },
			{ "API", "@Features/AntiCheat/Server/AntiCheat", "Features/AntiCheat/Server/AntiCheat" },
		}
	do
		local found = Modules.resolve(case[1], case[2])
		assert(found == case[3], `{case[2]} from {case[1]} is {found}`)
		assert(Modules.find(found), `there is no {found}`)
	end
	for _, case in
		{ { "Client/Main", "@Nothing/X" }, { "Client/Main", "Core/New" }, { "Client/Main", "../../../X" } }
	do
		assert(not pcall(Modules.resolve, case[1], case[2]), `{case[2]} was found`)
	end
end)

------------------------------------------------------------------------------------------------------- the map

test("every feature is on the map in the guide, and every one on it exists", function()
	local fs = require("@lune/fs")
	local guide = fs.readFile("docs/ARCHITECTURE.md")
	local map = string.match(guide, "| Features | |\n(.-)\n\n") :: string
	local onMap = {}
	for name in string.gmatch(map, "`(%u%w+)`") do
		onMap[name] = true
	end
	for _, name in fs.readDir("src/Features") do
		assert(onMap[name], `docs/ARCHITECTURE.md doesn't have {name} on its map`)
		onMap[name] = nil
	end
	assert(next(onMap) == nil, `there is no feature {next(onMap)}`)
end)

Harness.finish()
