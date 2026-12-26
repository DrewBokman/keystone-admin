-- Reports and replays from other servers. Three servers run side by side: that of whoever looks, one of the same place,
-- and one of another place.
local Harness = require("../../Harness")
local Servers = require("../../Fixtures/Servers")
local Walk = require("../../ReplayWalk")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)
local OWNER, ALAN, GRACE = 1, 12, 31

--- Bob walks, jumps, leaps and has a bad connection, and the anti-cheat finds something.
local function play(all, server, name, start)
	local world = server.world
	local function module(path)
		return world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat[path])
	end
	local player = server.people[name]
	local walk = Walk.new(world, player, start, function()
		for _, one in all.servers do
			one.world:step(1 / 60)
		end
	end)
	Walk.story(walk, function(check, numbers)
		module("Score").Add({
			Player = player,
			Check = check,
			Strength = 1,
			Numbers = numbers,
			At = world:env().os.clock(),
		})
	end, function()
		module("Score").NoteOutcome(player, "back")
	end)
end

local function open(harness)
	local all, here, same, other = Servers.start(
		{ {}, {}, { placeId = 2000002 }, Harness = harness },
		{ Builderman = OWNER, Dora = 201, Emil = 202 },
		{ alanturing = ALAN, Cleo = 101, Nico = 102, Fritz = 103, Greta = 104 },
		{ GraceHopper = GRACE, Hugo = 105 }
	)
	return all, here, same, other
end

local function openPage(client, world, id)
	local stores = world.game.ReplicatedStorage.Keystone.Client.Stores
	client:run(function()
		client:require(world.game.ReplicatedStorage.Keystone.Features.Reports.Client.Stores.Reports).Open(id)
	end)
end

local function idOf(all, server, viewer, name)
	for _, report in Servers.list(all, server, viewer).Reports do
		if report.Name == name then
			return report.Id
		end
	end
	return error(`There is no report about {name}`)
end

local function reports(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local all, here, same, other = open(harness)
			local client = here.world:bootClient(here.people.Builderman)
			play(all, same, "alanturing", Vector3.new(0, 3, 0))
			Servers.report(all, same, same.people.Cleo, same.people.alanturing, "flying over the whole map")
			all.run(6)
			capture(client, "notice")
			Servers.report(all, other, other.people.Hugo, other.people.GraceHopper, "he walks through walls")
			Servers.report(all, here, here.people.Emil, here.people.Dora, "says bad things about others")
			all.run(16)
			openPage(client, here.world)
			all.run(3)
			capture(client, "list")
			openPage(client, here.world, idOf(all, here, here.people.Builderman, "alanturing"))
			all.run(3)
			capture(client, "report")
			-- Whoever goes there has the same page there, with a way back.
			local viewer = here.people.Builderman
			Servers.succeed(all, here, viewer, `joinreport {idOf(all, here, viewer, "alanturing")}`)
			all.run(2)
			local arrived = Servers.arrive(same, "Builderman", OWNER)
			local there = same.world:bootClient(arrived)
			all.run(6)
			capture(there, "arrival")
		end,
	}
end

local function replays(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local all, here, same, other = open(harness)
			local viewer = here.people.Builderman
			local client = here.world:bootClient(viewer)
			play(all, same, "alanturing", Vector3.new(0, 3, 0))
			Servers.succeed(all, here, viewer, `replay {ALAN}`)
			all.run(9.2)
			capture(client, "same")
			Servers.succeed(all, here, viewer, "unreplay")
			play(all, other, "GraceHopper", Vector3.new(0, 3, 0))
			Servers.succeed(all, here, viewer, `replay {GRACE}`)
			all.run(12)
			capture(client, "other")
			Servers.succeed(all, here, viewer, "unreplay")
			-- Both have more from now on, and one of the servers closes.
			Servers.report(all, other, other.people.Hugo, other.people.GraceHopper, "he walks through walls")
			all.run(20)
			other.world:close()
			all.run(3)
			openPage(client, here.world, idOf(all, here, viewer, "GraceHopper"))
			all.run(50)
			Servers.list(all, here, viewer)
			all.run(4)
			capture(client, "kept")
		end,
	}
end

return {
	reports("summon", DESKTOP),
	reports("phone-summon", PORTRAIT, "touch"),
	reports("sideways-summon", LANDSCAPE, "touch"),
	replays("elsewhere", DESKTOP),
	replays("phone-elsewhere", PORTRAIT, "touch"),
	replays("sideways-elsewhere", LANDSCAPE, "touch"),
}
