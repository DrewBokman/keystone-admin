--[[
	Settings that are saved, read and used at the same time, a data store that is slow, and a server that has just
	started.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")

local test = Harness.test
local join = SettingsServer.join
local module = SettingsServer.module
local save = SettingsServer.save

------------------------------------------------------------------------------------------------------ at the same time

--- Sends a request without waiting for its answer, which is the first entry of the table that this returns.
local function send(world, player, action, params)
	local answers = {}
	world:startRemote(
		answers,
		player,
		Harness.remotes(world).Request,
		"settings",
		{ Action = action, Params = params }
	)
	return answers
end

--- Makes the data store take its time for some calls, in seconds. Anything else is not changed.
local function slow(world, seconds)
	local Store = module(world, "Store")
	for _, name in { "Get", "Update" } do
		local original = Store[name]
		Store[name] = function(key, ...)
			local wait = if key == "settings" then seconds[name] or 0 else 0
			if wait > 0 then
				world.scheduler:wait(wait)
			end
			return original(key, ...)
		end
	end
end

test("a text can't get around the filter by pretending to have seen the change before it", function()
	local world, grace = SettingsServer.withCreator({ filteredWords = { "badword" } })
	slow(world, { Update = 1 })
	local snapshot = SettingsServer.read(world, grace)
	local first = SettingsServer.build(snapshot, { { "Limits.MaxChain", 5 } }, "all", { Id = "aaaaaaaa" })
	local second = SettingsServer.build(snapshot, {
		{ "Limits.MaxChain", 6, Seen = { All = 1, Place = 0 } },
		{ "Rules", { "badword" } },
	}, "all", { Id = "bbbbbbbb", Stamp = "1:aaaaaaaa" })
	-- The first is being written while the second is looked at.
	local Settings, seconds = module(world, "Settings"), 0
	local one, two = send(world, grace, "save", first), send(world, grace, "save", second)
	for _ = 1, 400 do
		world:run(0.05, 0.05)
		seconds += if Settings.Rules[1] == "badword" then 0.05 else 0
	end
	assert(one[1] and one[1].Data.Saved and two[1], "the setup is wrong")
	local entry = SettingsServer.saved(world).All.Rules
	assert(
		not entry,
		`"{entry and entry.V[1]}" is saved without asking the filter, and counted for {seconds} s`
	)
end)

test("two creators who save at the same moment don't lose anything", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.InGameSettings.Users = { 2 }
		end,
	})
	local adam = join(world, "Adam", 2)
	slow(world, { Update = 1 })
	local a = SettingsServer.build(SettingsServer.read(world, grace), { { "Limits.MaxChain", 5 } }, "all")
	local b = SettingsServer.build(SettingsServer.read(world, adam), { { "Limits.LogLength", 100 } }, "all")
	local answers = { send(world, grace, "save", a), send(world, adam, "save", b) }
	world:run(10)
	local savedCount = 0
	for _, answer in answers do
		assert(answer[1].Ok, answer[1].Message)
		savedCount += if answer[1].Data.Saved then 1 else 0
	end
	assert(savedCount == 1 and SettingsServer.saved(world).Rev == 1, savedCount)
end)

test("somebody who may not any more while saving doesn't save", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.InGameSettings.Users = { 2 }
		end,
	})
	local adam = join(world, "Adam", 2)
	assert(grace)
	slow(world, { Update = 2 })
	local params = SettingsServer.build(SettingsServer.read(world, adam), { { "Limits.MaxChain", 5 } }, "all")
	local answers = send(world, adam, "save", params)
	world:run(0.5)
	module(world, "Settings").InGameSettings.Users[2] = nil
	world:run(10)
	assert(answers[1] and not answers[1].Ok, "the setup is wrong")
	assert(SettingsServer.saved(world) == nil)
end)

test("a save that hangs doesn't keep the creator from reading the page", function()
	local world, grace = SettingsServer.withCreator()
	local snapshot = SettingsServer.read(world, grace)
	slow(world, { Update = 10000 })
	for index = 1, 3 do
		send(world, grace, "save", SettingsServer.build(snapshot, { { "Limits.MaxChain", index } }, "all"))
	end
	world:run(30)
	local answer = SettingsServer.ask(world, grace, "read", {})
	assert(answer.Ok, answer.Message)
end)

test("a read that hangs when the server starts is noticed", function()
	local world = Harness.new({ creatorId = 1, placeId = 100 })
	-- The first answer about the settings takes ten minutes. Everything else is as usual.
	local Store = world:require(world.game.ServerScriptService.Keystone.Server.Store)
	local get = Store.Get
	Store.Get = function(key)
		if key == "settings" then
			world.scheduler:wait(600)
		end
		return get(key)
	end
	world:bootServer()
	local grace = world:addPlayer({ Name = "Grace", UserId = 1 })
	world:run(40, 0.1)
	local Permissions = module(world, "Permissions")
	assert(Permissions.GetRole(grace).Id == "owner", "HANGS: nobody has a role")
	local told = false
	for _, entry in world.traffic do
		told = told
			or (
				entry.arguments[1] == "toast"
				and string.find(entry.arguments[2].Text, "couldn't be loaded", 1, true) ~= nil
			)
	end
	assert(told, "the creator isn't told that Config.luau counts")
end)

test("a full data store or a write that is refused changes nothing", function()
	local world, grace = SettingsServer.withCreator()
	world.failDataStores = "304: DataStoreRequestsLimitReached"
	local params =
		SettingsServer.build(SettingsServer.read(world, grace), { { "Limits.MaxChain", 5 } }, "all")
	local answers = send(world, grace, "save", params)
	world:run(40)
	assert(answers[1].Ok and not answers[1].Data.Saved)
	assert(module(world, "Settings").Limits.MaxChain == 8)
	world.failDataStores = false
	save(world, grace, { { "Limits.MaxChain", 6 } }, "all")
	assert(module(world, "Settings").Limits.MaxChain == 6)
end)

test("a follower that fails doesn't stop later saves", function()
	local world, grace = SettingsServer.withCreator()
	module(world, "Settings").Follow({ "Limits" }, function()
		error("broken")
	end)
	save(world, grace, { { "Limits.MaxChain", 5 } }, "all")
	save(world, grace, { { "Limits.MaxChain", 6 } }, "all")
	assert(module(world, "Settings").Limits.MaxChain == 6)
end)

test("a role that is deleted while setrole asks Roblox isn't given any more", function()
	local world, grace = SettingsServer.withCreator({ creatorId = 1 })
	local Permissions, Settings = module(world, "Permissions"), module(world, "Settings")
	assert(Permissions.FindRole("helper"))
	local Store = module(world, "Store")
	local update = Store.Update
	Store.Update = function(key, ...)
		if key == "roles" then
			-- Longer than deleting the role takes.
			world.scheduler:wait(8)
		end
		return update(key, ...)
	end
	local answers = {}
	world:startRemote(answers, grace, Harness.remotes(world).Request, "run", "setrole bob helper")
	world:run(1)
	save(world, grace, { { "Roles.helper.Exists", false } }, "all")
	world:run(10)
	assert(#Settings.Roles == 4 and answers[1] and answers[1].Ok, "the setup is wrong")
	local result = answers[1].Results[1]
	assert(
		not result.Ok,
		`"{result.Message}" though there is no such role, and Bob has it when it comes back`
	)
end)
test("one person saves one thing at a time, and the page hears that it isn't done", function()
	local world, grace = SettingsServer.withCreator()
	slow(world, { Update = 5 })
	local snapshot = SettingsServer.read(world, grace)
	local first = SettingsServer.build(snapshot, { { "Limits.MaxChain", 5 } }, "all")
	local answers = send(world, grace, "save", first)
	world:run(1)
	local second = SettingsServer.get(world, grace, "save", first)
	assert(not second.Saved and second.IsBusy, "it is saved twice at the same time")
	world:run(10)
	assert(answers[1].Data.Saved, "the first one is lost")
	assert(SettingsServer.get(world, grace, "save", first).Saved, "it doesn't say that it is saved")
	assert(SettingsServer.saved(world).Rev == 1, "it was saved again")
end)

test("a change that raises while it is applied doesn't block every later save", function()
	local world, grace = SettingsServer.withCreator()
	local Settings = module(world, "Settings")
	local use, isBroken = Settings.Use, true
	Settings.Use = function(...)
		if isBroken then
			error("broken")
		end
		return use(...)
	end
	send(
		world,
		grace,
		"save",
		SettingsServer.build(SettingsServer.read(world, grace), { { "Limits.MaxChain", 5 } }, "all")
	)
	world:run(5)
	isBroken = false
	local answers = send(
		world,
		grace,
		"save",
		SettingsServer.build(SettingsServer.read(world, grace), { { "Limits.MaxChain", 6 } }, "all")
	)
	world:run(60)
	assert(answers[1], "no answer after a minute")
end)

test("answers of a data store that come late or out of order don't bring old values back", function()
	local world, grace = SettingsServer.withCreator()
	local Saved, Settings = module(world, "Saved"), module(world, "Settings")
	save(world, grace, { { "Limits.MaxChain", 4 } }, "all")
	local Store = module(world, "Store")
	local get = Store.Get
	-- Reads now, and answers later.
	Store.Get = function(key)
		local ok, value = get(key)
		if key == "settings" then
			world.scheduler:wait(3)
		end
		return ok, value
	end
	world:env().task.spawn(Saved.Refresh)
	world:run(1)
	save(world, grace, { { "Limits.MaxChain", 5 } }, "all")
	for _ = 1, 100 do
		world:run(0.1, 0.1)
		assert(Settings.Limits.MaxChain == 5, "the old value is back")
	end
end)

------------------------------------------------------------------------------------------------- while a server starts

--- A server whose data store answers after some seconds about settings, with people who are there from the start.
local function start(document, seconds, options)
	options = options or {}
	options.creatorId, options.placeId = 1, 100
	options.datastores = SettingsServer.stores(document)
	local world = Harness.new(options)
	local Store = world:require(world.game.ServerScriptService.Keystone.Server.Store)
	local get = Store.Get
	Store.Get = function(key)
		if key == "settings" and seconds > 0 then
			world.scheduler:wait(seconds)
		end
		return get(key)
	end
	local grace = world:addPlayer({ Name = "Grace", UserId = 1 })
	world:bootServer()
	return world, grace
end

local function secondsUntilRole(world, player)
	local Permissions = module(world, "Permissions")
	local seconds = 0
	while not Permissions.IsKnown(player) and seconds < 60 do
		world:run(0.1, 0.1)
		seconds += 0.1
	end
	return seconds
end

test("nobody waits longer than announced for a role", function()
	for wait, most in { [0] = 1, [5] = 6, [30] = 13, [300] = 13 } do
		local world, grace = start(SettingsServer.document({ ["Interface.Prefix"] = "!" }), wait)
		local seconds = secondsUntilRole(world, grace)
		assert(seconds <= most, `{seconds} s with an answer after {wait} s`)
	end
	local world, grace = start(SettingsServer.document({}), 0)
	world.failDataStores = true
	assert(secondsUntilRole(world, grace) <= 13)
end)

test("a role that was taken away isn't given in the first seconds", function()
	local world = start(SettingsServer.document({ ["Roles.admin.Members.Users"] = {} }), 8, {
		configure = function(config)
			SettingsServer.toRole(config, "admin").Members.Users = { 2 }
		end,
	})
	local adam = world:addPlayer({ Name = "Adam", UserId = 2 })
	for _ = 1, 200 do
		world:run(0.1, 0.1)
		assert(module(world, "Permissions").GetRole(adam).Id == "player", "he was an admin for a moment")
	end
end)

test("a check that was turned off doesn't act before the saved settings are known", function()
	local world = start(SettingsServer.document({ ["AntiCheat.Enabled"] = false }), 10)
	world:run(5)
	local Calibration, Checks = module(world, "AntiCheat.Calibration"), module(world, "AntiCheat.Checks")
	local acting = {}
	for id, check in Checks.All do
		if not check.Later and Calibration.Allows(id, "kick") then
			table.insert(acting, id)
		end
	end
	table.sort(acting)
	assert(#acting == 0, `these may kick though the anti-cheat was turned off: {table.concat(acting, ", ")}`)
end)

test("code is off until the saved settings are known", function()
	local world = start(SettingsServer.document({ ["CodeExecution.Enabled"] = false }), 10, {
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	for _ = 1, 150 do
		world:run(0.1, 0.1)
		assert(not module(world, "Code").IsOn())
	end
end)

test("every module follows settings that are loaded after it", function()
	local world, grace = start(
		SettingsServer.document({
			["Interface.Prefix"] = "!",
			["Commands.kick.Disabled"] = true,
			["Roles.helper.Level"] = 150,
			["AntiCheat.KickAt"] = 90,
		}),
		3
	)
	world:run(6)
	assert(
		module(world, "Registry").Find("kick") == nil
			and module(world, "Permissions").FindRole("helper").Level == 150
	)
	local catalog = world:invokeRemote(grace, Harness.remotes(world).Request, "hello").Catalog
	assert(catalog.Interface.Prefix == "!" and catalog.CanConfigure)
	world:assertNoErrors()
end)

test("an Id that was used for something else isn't taken for saved", function()
	local world, grace = SettingsServer.withCreator()
	SettingsServer.save(world, grace, { { "Limits.MaxChain", 5 } }, "all", { Id = "aaaaaaaa" })
	local answer = SettingsServer.trySave(
		world,
		grace,
		{ { "AntiCheat.KickAt", 100 } },
		"all",
		{ Id = "aaaaaaaa" }
	)
	assert(
		not answer.Saved,
		`it says that it is saved, but KickAt is {module(world, "Settings").AntiCheat.KickAt}`
	)
end)

Harness.finish()
