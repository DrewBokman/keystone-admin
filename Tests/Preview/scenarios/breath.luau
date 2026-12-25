--[[
	How much air somebody has left in a flood, for a player without a role: at first, with little left, and back at the top. On
	a phone it is above the thumbstick and the jump button.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2, CFrame = Harness.types.Vector2, Harness.types.CFrame

local function play(harness, capture)
	local world, _, players = session(harness)
	local me = players.Ada_Lovelace
	local client = world:bootClient(me)
	world:run(1)
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local result = world:invokeRemote(players.Builderman, remote, "run", "flood 30 30").Results[1]
	assert(result.Ok, result.Message)
	--- Keeps them at a height, since nothing moves them here.
	local function stay(seconds, height)
		for _ = 1, seconds * 10 do
			me.Character:PivotTo(CFrame.new(60, height, 40))
			world:run(0.1)
		end
	end
	stay(26, 60)
	stay(4, 6)
	capture(client, "calm")
	stay(7, 6)
	capture(client, "low")
	stay(3, 6)
	capture(client, "last")
	stay(1.2, 29.6)
	capture(client, "back")
end

return {
	{ name = "breath", run = play },
	{ name = "breath-phone", viewport = Vector2.new(844, 390), platform = "touch", run = play },
	{ name = "breath-upright", viewport = Vector2.new(390, 844), platform = "touch", run = play },
}
