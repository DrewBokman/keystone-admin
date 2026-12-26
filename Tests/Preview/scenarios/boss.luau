--[[
	The fight against the giant of ;boss on the screen: its bar with a phase that is lost, the health of the fight, the numbers of hits,
	somebody who is down, the question whether to join, and the result.
]]

local BossWorld = require("../../BossWorld")
local Harness = require("../../Harness")
local ShowWorld = require("../../ShowWorld")
local session = require("../session")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3
local CFrame, Enum = Harness.types.CFrame, Harness.types.Enum

local function fight(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = session(harness)
			local people = { owner = players.Builderman }
			ShowWorld.put(people.owner, 0, 0)
			local on = BossWorld.arrive(world, people, "boss alanturing 3")
			ShowWorld.put(people.owner, 0, on.Body.Stand.Position.Z + 45)
			client:run(function()
				local camera = world.game.Workspace.CurrentCamera
				local eye = people.owner.Character.HumanoidRootPart.Position + Vector3.new(4, 5, 14)
				camera.CameraType = Enum.CameraType.Scriptable
				camera.CFrame = CFrame.lookAt(eye, on.Body.Stand.Position + Vector3.new(0, 16, 0))
			end)
			world:run(0.5)
			local own = BossWorld.fighter(on, people.owner)
			own.Health, own.Tries = 46, 2
			on.Health, on.News.Health = 0.83, 0.83
			world:run(1.2)
			on.Health, on.News.Health = 0.74, 0.74
			local Link = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Boss.Link)
			client:run(function()
				local chest = on.Body.Stand.Position + Vector3.new(0, 20, 5)
				Link.Current.Score(chest, 22, "weak")
				Link.Current.Score(chest + Vector3.new(6, -5, 0), 10, "boss")
			end)
			world:run(0.3)
			capture(client, "bar")
			own.SafeUntil = 0
			local Fighters = BossWorld.server(world, "Services.Boss.Fighters")
			Fighters.Hit(own, 500, nil, BossWorld.now(world))
			on.Phase, on.Health, on.News.Phase, on.News.Health = 3, 0.21, 3, 0.21
			world:run(1.4)
			capture(client, "down")
			for index, player in
				{ players.Builderman, players.alanturing, players.GraceHopper, players.Ada_Lovelace }
			do
				local one = BossWorld.fighter(on, player)
				one.Damage, one.Broken, one.Helps = 5 - index, 3 - index, index - 1
			end
			BossWorld.server(world, "Services.Boss").Finish(true)
			world:run(9)
			capture(client, "won")
		end,
	}
end

--- The moment in which it says who it is.
local function named(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = session(harness)
			ShowWorld.put(players.Builderman, 0, 0)
			local on = BossWorld.begin(world, { owner = players.Builderman }, "boss alanturing 3")
			world:run(on.Act.At - BossWorld.now(world) + 6.6)
			capture(client, "name")
		end,
	}
end

local function asked(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = session(harness, {
				configure = function(config)
					for _, role in config.Roles do
						if role.Id == "admin" then
							role.Members.Users = { 7 }
						end
					end
				end,
			})
			ShowWorld.succeed(world, players.Ada_Lovelace, "boss alanturing 3")
			world:run(3)
			capture(client, "asked")
		end,
	}
end

local DESKTOP, PORTRAIT, LANDSCAPE = Vector2.new(1280, 720), Vector2.new(390, 844), Vector2.new(844, 390)

return {
	fight("boss", DESKTOP),
	fight("phone-boss", PORTRAIT, "touch"),
	fight("sideways-boss", LANDSCAPE, "touch"),
	named("named-boss", DESKTOP),
	named("sideways-named-boss", LANDSCAPE, "touch"),
	asked("asked-boss", DESKTOP),
	asked("phone-asked-boss", PORTRAIT, "touch"),
}
