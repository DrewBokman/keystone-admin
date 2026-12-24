--!nocheck
--[[
	Keystone without add-ons is complete, and those that someone puts into it can't break it.
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Harness = require("./Harness")

local test = Harness.test

local function start(options)
	options = options or {}
	if options.resetsPoses == nil then
		options.resetsPoses = true
	end
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
	end
	local world = Harness.new(options)
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	local client = world:bootClient(owner)
	world:run(1)
	return world, owner, client
end

local function command(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
end

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- Calls visit with the path of every file in a folder.
local function eachFile(folder: string, visit)
	for _, name in fs.readDir(folder) do
		local path = `{folder}/{name}`
		if fs.isDir(path) then
			eachFile(path, visit)
		else
			visit(path)
		end
	end
end

test("no model of Keystone contains anything of an add-on", function()
	local folders = 0
	for _, project in { "model.project.json", "model.nolumen.project.json", "default.project.json" } do
		local function visit(node)
			for key, value in node do
				if key == "$path" then
					folders += 1
					assert(string.match(value, "^src/") or value == "src", `{project} contains {value}`)
				elseif type(value) == "table" then
					visit(value)
				end
			end
		end
		visit(serde.decode("json", fs.readFile(project)).tree)
	end
	assert(folders >= 3, `only {folders} folders were found`)

	local count = 0
	eachFile("src", function(path)
		count += 1
		local text = fs.readFile(path)
		if string.find(text, "Addons", 1, true) then
			expect(path, "src/Loader.server.luau", "the file that knows of add-ons")
		end
	end)
	assert(count > 100, `only {count} files were read`)
end)

test("without add-ons there is no folder for them, and nothing is said about it", function()
	local world, owner = start()
	for _, root in { world.game.ServerScriptService.Keystone, world.game.ReplicatedStorage.Keystone } do
		assert(not root:FindFirstChild("Addons"), `{root:GetFullName()} has Addons`)
	end
	command(world, owner, "ping")
	world:assertNoErrors()
end)

test("an add-on that fails or isn't one leaves Keystone alone", function()
	local world = Harness.new()
	local env = world:env()
	local folder = env.Instance.new("Folder")
	folder.Name = "Addons"
	local keystone = world.game.ServerScriptService.Keystone
	-- A module like any other, without a Start.
	local wrong = keystone.Config:Clone()
	wrong.Name = "Wrong"
	wrong.Parent = folder
	folder.Parent = keystone
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	world:run(1)
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(string.find(warnings[1].message, "The add-on Wrong did not start", 1, true), warnings[1].message)
	command(world, owner, "cape me")
end)

test("a folder of add-ons in the wrong place is not run, and pointed out", function()
	for _, place in { "Server", "ServerScriptService" } do
		local world = Harness.new({ creatorId = 1 })
		local home = world.game.ServerScriptService
		local folder = world:env().Instance.new("Folder")
		folder.Name = "Addons"
		folder.Parent = if place == "Server" then home.Keystone.Server else home
		world:bootServer()
		local found = 0
		for _, entry in world.errors do
			if string.find(entry.message, `The folder Addons is in {place}`, 1, true) then
				found += 1
			end
		end
		expect(found, 1, `warnings for {place}`)
	end
end)

test("an old SmartCape in the wrong place is to be deleted, not moved", function()
	local world = Harness.new({ creatorId = 1 })
	local home = world.game.ServerScriptService
	local folder = world:env().Instance.new("Folder")
	folder.Name = "Addons"
	local addon = world:env().Instance.new("Folder")
	addon.Name, addon.Parent = "SmartCape", folder
	folder.Parent = home
	world:bootServer()
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(string.find(warnings[1].message, "Delete SmartCape", 1, true), warnings[1].message)
end)

test("the old SmartCape is left out, because capes are part of Keystone", function()
	local world = Harness.new({ addons = { SmartCape = "Tests/Harness/Fixtures/SlowAddon" } })
	world:bootServer()
	world:run(6)
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(
		string.find(warnings[1].message, "SmartCape is part of Keystone now", 1, true),
		warnings[1].message
	)
	assert(not world.game.ReplicatedStorage.Keystone:FindFirstChild("Slow"), "it was started")
end)

test("an add-on that waits doesn't keep Keystone from players", function()
	local world = Harness.new({ addons = { Slow = "Tests/Harness/Fixtures/SlowAddon" } })
	world:bootServer()
	world:run(0.1)
	local keystone = world.game.ReplicatedStorage:FindFirstChild("Keystone")
	assert(keystone, "players get nothing while it waits")
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(string.find(warnings[1].message, "The add-on Slow waits in Start", 1, true), warnings[1].message)
	world:run(6)
	assert(keystone:FindFirstChild("Slow"), "what it adds later doesn't arrive")
	world:assertNoErrors()
end)

Harness.finish()
