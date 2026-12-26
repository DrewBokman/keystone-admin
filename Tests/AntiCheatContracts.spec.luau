--[[
	What the parts of the anti-cheat rely on from each other: the table of checks, the functions that each part
	has, the settings, and that nothing acts by itself before it may.
]]
local fs = require("@lune/fs")

local Harness = require("./Harness")
local Place = require("./Fixtures/anticheat/Place")
local Tracks = require("./Fixtures/anticheat/Tracks")

local test, Vector3 = Harness.test, Harness.types.Vector3

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

local FAMILIES = {
	"Movement",
	"Hits",
	"Tools",
	"Traffic",
	"Decoys",
	"Developer",
	"Liveness",
	"Client",
	"Console",
}

-- What others may call, by module below src/Server. Everything else in a part is its own.
local CONTRACTS = {
	["AntiCheat"] = { "Start" },
	["AntiCheat.Score"] = { "Add", "Get", "Clear", "IsExempt", "Start" },
	["AntiCheat.Calibration"] = {
		"GetMode",
		"IsArmed",
		"Allows",
		"Observe",
		"IsNormal",
		"IsTeacher",
		"GetFactor",
		"NoteActive",
		"NoteVehicle",
		"GetVehicleSpeed",
		"SetNormal",
		"GetNormal",
		"KeepOnWatch",
		"GetStatus",
		"Start",
	},
	["AntiCheat.Notices"] = { "Tell", "Note", "Start" },
	["AntiCheat.Actions"] = { "Kick", "SetDecider", "Start" },
	["AntiCheat.Movement"] = {
		"Moved",
		"Allow",
		"Revoke",
		"Correct",
		"Release",
		"PositionAt",
		"IsActive",
		"Describe",
		"Start",
	},
	["AntiCheat.Movement.Allowances"] = { "Moved", "Allow", "Revoke" },
	["AntiCheat.Guard"] = { "Remote", "Prompt", "Click", "Touch", "Hit", "Hazard", "Own", "Once" },
	["AntiCheat.Traffic"] = { "Count", "Expected", "MayUseDex", "Start" },
	["AntiCheat.Decoys"] = { "Give", "Start" },
	["AntiCheat.Tools"] = { "Start" },
	["AntiCheat.Doctor"] = { "Report" },
	["AntiCheat.Beat"] = { "Start", "Attach", "GetState", "Trusted" },
	["Delivery"] = { "Give", "Take", "Replace", "Withdraw", "GetContainers", "IsOwn" },
	["Network"] = { "Block", "GetBlock", "Describe" },
}

--- The settings that a configuration leads to, and what was said about it.
local function settingsFor(antiCheat)
	local world = Harness.new({
		configure = function(config)
			for key, value in antiCheat do
				config.AntiCheat[key] = value
			end
		end,
	}):bootServer()
	local settings = world:require(world.root.proxy.Server.Settings).AntiCheat
	local said = {}
	for _, entry in world:clearErrors() do
		table.insert(said, entry.message)
	end
	return settings, said
end

--- Checks that exactly one mistake was reported, and that it has the text.
local function complains(antiCheat, text)
	local settings, said = settingsFor(antiCheat)
	assert(#said == 1, `expected one problem with "{text}", got {#said}: {table.concat(said, " | ")}`)
	assert(string.find(said[1], text, 1, true), `expected "{text}", got "{said[1]}"`)
	return settings
end

------------------------------------------------------------------------------------------- the checks

test("every check is complete, and none may go further than its limit", function()
	local Checks = Place.new():module("AntiCheat.Checks")
	local count = 0
	for id, check in Checks.All do
		count += 1
		assert(check.Name ~= "", id)
		assert(table.find(FAMILIES, check.Family), `{id}: {check.Family}`)
		assert(check.Weight >= 0 and check.Weight <= 60, id)
		assert(Checks.ParseMode(check.Mode) and Checks.ParseMode(check.MaxMode), id)
		assert(Checks.IsAtLeast(check.MaxMode, check.Mode), `{id} starts out stricter than it may be`)
		assert(not check.UntilTested or Checks.IsAtLeast(check.MaxMode, check.UntilTested), id)
		assert(string.find(check.Explain, "%%[^d]") == nil, `{id}: only %d is filled in`)
		same(Checks.LiveTested[id], false, `{id} live tested`)
		same(Checks.Find(string.upper(id)), id)
		-- What a client says never leads to more than a notice. Silence waits for its live test.
		if check.Family == "Client" or check.Family == "Console" then
			same(check.MaxMode, "notice", id)
		elseif check.Family == "Liveness" then
			same(check.MaxMode, if id == "Silence" then "kick" else "notice", id)
		end
	end
	same(count, 39)
	same(Checks.Find("nothing"), nil)
end)

test("a check that depends on a live test stays careful until then", function()
	local place = Place.new({
		configure = function(config)
			config.AntiCheat.Checks = { Teleport = "kick" }
		end,
	})
	local Checks, Calibration = place:module("AntiCheat.Checks"), place:module("AntiCheat.Calibration")
	same(Calibration.GetMode("Teleport"), "watch")
	same(Checks.Clamp("Silence", "kick"), "notice")
	same(Checks.Clamp("Speed", "kick"), "kick")
	same(Checks.Clamp("Drop", "kick"), "watch")
	same(Checks.Clamp("Speed", "off"), "off")
	Checks.LiveTested.Teleport = true
	same(Calibration.GetMode("Teleport"), "kick")
end)

test("incidents are described with numbers only", function()
	local Checks = Place.new():module("AntiCheat.Checks")
	local function describe(check, numbers, label)
		return Checks.Describe({ Check = check, Numbers = numbers, Label = label })
	end
	same(describe("Speed", { 31.4, 17.92 }), "31 studs/s where 18 is possible")
	same(describe("Speed", { 0 / 0 }), "? studs/s where ? is possible")
	same(describe("Speed", { math.huge, 1e9 }), "? studs/s where 1000000000 is possible")
	same(describe("Report", {}, "sold an item twice"), "sold an item twice")
end)

----------------------------------------------------------------------------------------- the contracts

test("every part has what the others call", function()
	local place = Place.new()
	for path, names in CONTRACTS do
		local module = place:module(path)
		for _, name in names do
			same(type(module[name]), "function", `{path}.{name}`)
		end
	end
	local Score = place:module("AntiCheat.Score")
	same(type(Score.Noted.Connect), "function", "Score.Noted")
	place.world:assertNoErrors()
end)

test("what moves players can announce it without needing itself", function()
	local source = fs.readFile("src/Features/AntiCheat/Server/AntiCheat/Movement/Allowances.luau")
	for expression in string.gmatch(source, "require(%b())") do
		assert(
			string.find(expression, '/Types")', 1, true) or string.find(expression, "Shared/", 1, true),
			`Allowances may only use Types and Shared, not {expression}`
		)
	end
end)

test("nothing that a device says can count for a kick by score", function()
	local place = Place.new()
	place:arm()
	local Checks, Score = place:module("AntiCheat.Checks"), place:module("AntiCheat.Score")
	for id in Checks.LiveTested do
		Checks.LiveTested[id] = true
	end
	local bob = place:join("Bob")
	for id, check in Checks.All do
		if check.Family == "Client" or check.Family == "Console" or check.Family == "Liveness" then
			for _ = 1, 10 do
				Score.Add({ Player = bob, Check = id, Strength = 1, Numbers = {}, At = 0 })
				place.world:run(1)
			end
		end
	end
	place.world:run(10)
	assert(Score.Get(bob).Total > 0, "nothing counted at all")
	assert(bob.Parent, "somebody was removed for what a device said")
	same(#place.world.kicks, 0)
end)

test("somebody whose requests are refused is told so, and nobody else is", function()
	local place = Place.new({ creatorId = 1 })
	local ann, bob = place:join("Ann", { UserId = 1 }), place:join("Bob", { UserId = 5 })
	local Network = place:module("Network")
	local remote = Harness.remotes(place.world).Request
	Network.Block(ann, "Rejoin to use commands.")
	same(Network.GetBlock(ann), "Rejoin to use commands.")
	same(Network.GetBlock(bob), nil)
	local refused = place.world:invokeRemote(ann, remote, "run", "ping")
	same(refused.Ok, false)
	same(refused.Message, "Rejoin to use commands.")
	place.world:removePlayer(ann)
	ann = place:join("Ann", { UserId = 1 })
	same(Network.GetBlock(ann), nil, "it outlasted rejoining")
	place.world:assertNoErrors()
end)

-------------------------------------------------------------------------------------------- settings

test("the configuration that Keystone comes with is accepted", function()
	local settings, said = settingsFor({})
	same(#said, 0, "problems")
	same(settings.Enabled, true)
	same(next(settings.Checks), nil)
	same(settings.NoticeAt, 30)
	same(settings.KickAt, 80)
	same(settings.KickForMovement, false)
	same(settings.Ban, false)
	same(next(settings.Exempt.Users), nil)
	same(next(settings.Exempt.Roles), nil)
end)

test("a configuration without the section gets the same", function()
	local world = Harness.new({
		configure = function(config)
			config.AntiCheat = nil
		end,
	}):bootServer()
	world:assertNoErrors()
	local settings = world:require(world.root.proxy.Server.Settings).AntiCheat
	same(settings.Enabled, true)
	same(settings.KickAt, 80)
	same(settings.Ban, false)
end)

test("mistakes in the configuration are named, and the careful value is used", function()
	same(
		next(
			complains({ Checks = { Sped = "kick" } }, "AntiCheat.Checks.Sped: there is no such check").Checks
		)
	)
	same(next(complains({ Checks = { [3] = "kick" } }, "there is no such check").Checks))
	same(
		next(complains({ Checks = { Speed = "ban" } }, 'AntiCheat.Checks.Speed: must be one of "off"').Checks)
	)
	same(next(complains({ Checks = { Speed = true } }, "must be one of").Checks))
	complains({ Checks = { C1 = "notice" } }, 'C1: stays at "watch" for now')
	same(complains({ Client = "yes" }, "AntiCheat.Client: expected boolean").Client, true)
	same(#complains({ ConsoleSignatures = { "ab" } }, "AntiCheat.ConsoleSignatures").ConsoleSignatures, 0)
	same(complains({ Checks = { Tools = "kick" } }, 'can be "correct" at most').Checks.Tools, "correct")
	complains({ Checks = { Teleport = "correct" } }, 'stays at "watch" for now')
	complains({ Checks = "kick" }, "AntiCheat.Checks: expected table")

	same(complains({ KickAt = 59 }, "AntiCheat.KickAt: must be at least 60").KickAt, 80)
	same(complains({ KickAt = 0 / 0 }, "AntiCheat.KickAt").KickAt, 80)
	same(complains({ NoticeAt = 0 }, "AntiCheat.NoticeAt").NoticeAt, 30)
	same(complains({ NoticeAt = 90 }, "is higher than the points before a kick").NoticeAt, 30)
	same(complains({ Ban = "yes" }, "AntiCheat.Ban: expected boolean").Ban, false)

	same(next(complains({ Exempt = { Users = { "Bob" } } }, "Bob is not a user ID").Exempt.Users))
	same(next(complains({ Exempt = { Roles = { "boss" } } }, 'no role with the Id "boss"').Exempt.Roles))
end)

test("settings that are right are taken over", function()
	local settings, said = settingsFor({
		Checks = { Speed = "kick", walls = "off", Decoy = "notice" },
		NoticeAt = 20,
		KickAt = 60,
		KickForMovement = true,
		Ban = true,
		Exempt = { Users = { 7 }, Roles = { "Admin" } },
	})
	same(#said, 0, "problems")
	same(settings.Checks.Speed, "kick")
	same(settings.Checks.Walls, "off")
	same(settings.Checks.Decoy, "notice")
	same(settings.NoticeAt, 20)
	same(settings.KickAt, 60)
	same(settings.KickForMovement, true)
	same(settings.Ban, true)
	same(settings.Exempt.Users[7], true)
	same(settings.Exempt.Roles.admin, true)
end)

test("only those who are named are exempt, and no role is by itself", function()
	local place = Place.new({
		configure = function(config)
			config.AntiCheat.Exempt = { Users = { 7 }, Roles = { "admin" } }
			config.Roles[2].Members.Users = { 8 }
			config.Roles[1].Members.Users = { 9 }
		end,
	})
	local Score = place:module("AntiCheat.Score")
	local ada, bob = place:join("Ada", { UserId = 7 }), place:join("Bob", { UserId = 8 })
	local owner, dan = place:join("Eve", { UserId = 9 }), place:join("Dan")
	place.world:run(1)
	same(Score.IsExempt(ada), true)
	same(Score.IsExempt(bob), true)
	same(Score.IsExempt(owner), false)
	same(Score.IsExempt(dan), false)
end)

test("roles have the permissions that the anti-cheat needs", function()
	local place = Place.new()
	local Permissions = place:module("Permissions")
	local rights = {
		owner = { true, true, true, true },
		admin = { true, true, true, true },
		moderator = { true, true, false, false },
		helper = { false, false, false, false },
		player = { false, false, false, false },
	}
	for _, role in Permissions.GetRoles() do
		for index, name in { "view", "alerts", "manage", "configure" } do
			same(Permissions.RoleHas(role, `anticheat.{name}`), rights[role.Id][index], `{role.Id} {name}`)
		end
	end
end)

-------------------------------------------------------------------------------------------- the whole

test("every request is seen, also those that are refused", function()
	local place = Place.new()
	local bob = place:join("Bob")
	local seen = {}
	place:module("Network").Observe(function(player, kind)
		same(player, bob)
		seen[kind] = (seen[kind] or 0) + 1
	end)
	local request = Harness.remotes(place.world).Request
	for _ = 1, 40 do
		place.world:invokeRemote(bob, request, "run", ";ping")
	end
	place.world:invokeRemote(bob, request, "nonsense")
	place.world:invokeRemote(bob, request, { "run" })
	place.world:invokeRemote(bob, request)
	same(seen.run, 40)
	same(seen[""], 3)
end)

test("nothing happens to anyone while no check is armed", function()
	local place = Place.new()
	local bob = place:join("Bob")
	math.randomseed(3)
	place:follow(bob, Tracks.truth(10, "speed", 5))
	place:play(bob, Tracks.network(Tracks.truth(10, "hop", 3), Tracks.nets.mobile))
	assert(bob.Character.HumanoidRootPart.Position.X > 500, "Bob was put back")
	same(#place.world.kicks, 0)
	place.world:assertNoErrors()
end)

test("a test can arm a check and move someone", function()
	local place = Place.new()
	local bob = place:join("Bob")
	place:arm("Speed")
	local Calibration = place:module("AntiCheat.Calibration")
	same(Calibration.Allows("Speed", "correct"), true)
	same(Calibration.Allows("Speed", "kick"), false)
	same(Calibration.Allows("Rise", "correct"), false)
	place
		:module("AntiCheat.Score")
		.Add({ Player = bob, Check = "Speed", Strength = 1, Numbers = { 32, 18 }, At = 0 })
	same(place:count("Speed", bob), 1)
	same(place:count("Rise"), 0)
	place.world:moveCharacter(bob, Vector3.new(5, 3, 0))
	same(place:module("AntiCheat.Movement").PositionAt(bob, 0), Vector3.new(5, 3, 0))
end)

test("commands work when the anti-cheat is off, and when a part of it fails", function()
	for _, enabled in { true, false } do
		local world = Harness.new({
			configure = function(config)
				config.AntiCheat.Enabled = enabled
			end,
		})
		local server = world.root.proxy.Server
		-- Before the server starts, so that it finds this in place of the real one.
		world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Traffic).Start = function()
			error("broken on purpose")
		end
		local started = 0
		world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Tools).Start = function()
			started += 1
		end
		world:bootServer()
		local bob = world:addPlayer({ Name = "Bob" })
		local said = world:clearErrors()
		same(#said, if enabled then 1 else 0)
		if enabled then
			assert(string.find(said[1].message, "Traffic could not start", 1, true), said[1].message)
		end
		same(started, if enabled then 1 else 0)
		local reply = world:invokeRemote(bob, Harness.remotes(world).Request, "run", ";ping")
		same(reply.Results[1].Ok, true)
		world:assertNoErrors()
	end
end)

Harness.finish()
