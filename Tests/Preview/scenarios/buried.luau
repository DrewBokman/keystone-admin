--[[
	Being stuck in the snow of an avalanche, for a player without a role: right after it has stopped, and while somebody helps to
	dig. On a phone it is above the thumbstick and the jump button.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2, Vector3, CFrame = Harness.types.Vector2, Harness.types.Vector3, Harness.types.CFrame

local function play(harness, capture)
	local world, _, players = session(harness)
	local me, other = players.Ada_Lovelace, players.Builderman
	local client = world:bootClient(me)
	world:run(1)
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local result = world:invokeRemote(other, remote, "run", "avalanche 4 Ada_Lovelace").Results[1]
	assert(result.Ok, result.Message)
	local params
	for _, entry in world.traffic do
		if entry.arguments[1] == "effect" and entry.arguments[2].Name == "Avalanche" then
			params = entry.arguments[2].Params
		end
	end
	local surge = world:require(world.root.proxy.Features.Avalanche.Shared.AvalancheTimeline).surge(params)
	local place = me.Character:GetPivot().Position
	--- Keeps them where they are, since nothing moves them here.
	local function stay(seconds)
		for _ = 1, seconds * 10 do
			me.Character:PivotTo(CFrame.new(place))
			world:run(0.1)
		end
	end
	-- The others are too far away to help.
	for _, player in players do
		if player ~= me then
			player.Character:PivotTo(CFrame.new(place + Vector3.new(60, 0, 400)))
			player.Character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.zero
		end
	end
	stay(surge.Ebb - 15)
	capture(client, "alone")
	other.Character:PivotTo(CFrame.new(place + Vector3.new(4, 0, 0)))
	other.Character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(4, 0, 0)
	stay(2)
	capture(client, "helped")
end

return {
	{ name = "buried", run = play },
	{ name = "buried-phone", viewport = Vector2.new(844, 390), platform = "touch", run = play },
	{ name = "buried-upright", viewport = Vector2.new(390, 844), platform = "touch", run = play },
}
