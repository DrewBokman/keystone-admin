-- The card that plays a replay. The world behind it isn't drawn here.
local Harness = require("../../Harness")
local Walk = require("../../ReplayWalk")
local busy = require("../anticheat")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3

local function scenario(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local place = busy(harness, { People = "none" })
			local world, client, players = place.world, place.client, place.players
			local bob = players.alanturing
			world:run(8)
			local function module(path)
				return world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat[path])
			end
			Walk.story(Walk.new(world, bob, Vector3.new(0, 3, 0)), function(check, numbers)
				module("Score").Add({
					Player = bob,
					Check = check,
					Strength = 1,
					Numbers = numbers,
					At = world:env().os.clock(),
				})
			end, function()
				module("Score").NoteOutcome(bob, "back")
			end)
			local response = world:invokeRemote(
				players.Builderman,
				world.game.ReplicatedStorage.Keystone.Request,
				"run",
				"replay @alanturing"
			)
			assert(response.Results[1].Ok, response.Results[1].Message)
			world:run(2)
			capture(client, "start")
			world:run(6.8)
			capture(client, "gap")
			world:run(4)
			capture(client, "found")
		end,
	}
end

return {
	scenario("replay", Vector2.new(1280, 720)),
	scenario("phone-replay", Vector2.new(390, 844), "touch"),
	scenario("sideways-replay", Vector2.new(844, 390), "touch"),
}
