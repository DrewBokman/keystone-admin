--[[
	What the jetpack, the grapple hook and the portal gun show on the screen: with keys, with a gamepad, and on a phone, where they
	have the buttons.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3
local CFrame, Enum = Harness.types.CFrame, Harness.types.Enum

local function play(input, harness, capture)
	local world, client, players = session(harness)
	local me = players.Builderman
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local function say(line)
		local result = world:invokeRemote(me, remote, "run", line).Results[1]
		assert(result.Ok, result.Message)
	end
	local character = me.Character
	character:PivotTo(CFrame.new(200, 3, 200))
	local wall = world.game.Workspace.Baseplate:Clone()
	wall.Size, wall.CFrame, wall.Name = Vector3.new(120, 80, 2), CFrame.new(200, 40, 160), "Wall"
	wall.Parent = world.game.Workspace
	local function look(at)
		return client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CFrame = CFrame.lookAt(Vector3.new(200, 9, 212), at)
			local point = camera:WorldToScreenPoint(at)
			return Vector2.new(point.X, point.Y)
		end)
	end
	if input == "gamepad" then
		client:moveStick(Enum.KeyCode.Thumbstick1, Vector2.new(0, 1))
		client:moveStick(Enum.KeyCode.Thumbstick1, Vector2.zero)
	end
	local function shoot(name, at)
		local point = look(at)
		if input == "touch" then
			client:click(point)
		elseif input == "mouse" then
			client:hover(point)
		end
		client:run(function()
			character[name]:Activate()
		end)
	end

	say("jetpack")
	-- What the command said is gone by then.
	world:run(8)
	capture(client, "jetpack")
	say("unjetpack")

	say("portalgun")
	character.Humanoid:EquipTool(me.Backpack["Portal Gun"])
	world:run(8)
	shoot("Portal Gun", Vector3.new(190, 8, 161))
	world:run(1)
	capture(client, "portals")
	say("unportalgun")

	say("grapple")
	character.Humanoid:EquipTool(me.Backpack["Grapple Hook"])
	world:run(8)
	shoot("Grapple Hook", Vector3.new(200, 40, 161))
	world:run(1)
	capture(client, "grapple")
end

--- Plays it with one kind of input.
local function with(input)
	return function(...)
		return play(input, ...)
	end
end

return {
	{ name = "gadgets", run = with("mouse") },
	{ name = "gadgets-gamepad", platform = "gamepad", run = with("gamepad") },
	{ name = "gadgets-phone", viewport = Vector2.new(844, 390), platform = "touch", run = with("touch") },
	{ name = "gadgets-upright", viewport = Vector2.new(390, 844), platform = "touch", run = with("touch") },
}
