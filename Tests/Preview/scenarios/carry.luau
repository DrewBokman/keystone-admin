--[[
	What says what somebody carries with a gravity gun: with keys, with a gamepad, and on a phone, where it has the buttons.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3
local CFrame, Enum = Harness.types.CFrame, Harness.types.Enum

local function play(input, harness, capture, film)
	local world, client, players = session(harness)
	local me, other = players.Builderman, players.Ada_Lovelace
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local result = world:invokeRemote(me, remote, "run", "gravitygun").Results[1]
	assert(result.Ok, result.Message)
	me.Character.Humanoid:EquipTool(me.Backpack["Gravity Gun"])
	me.Character:PivotTo(CFrame.new(200, 6, 200))
	other.Character:PivotTo(CFrame.new(200, 6, 186))
	-- The welcome and what the command said are gone by then.
	world:run(8)
	local point = client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CFrame = CFrame.lookAt(Vector3.new(200, 9, 212), Vector3.new(200, 6, 186))
		local at = camera:WorldToScreenPoint(Vector3.new(200, 6, 186))
		return Vector2.new(at.X, at.Y)
	end)
	if input == "gamepad" then
		client:moveStick(Enum.KeyCode.Thumbstick1, Vector2.new(0, 1))
		client:moveStick(Enum.KeyCode.Thumbstick1, Vector2.zero)
	elseif input == "touch" then
		client:click(point)
	else
		client:hover(point)
	end
	client:run(function()
		me.Character["Gravity Gun"]:Activate()
	end)
	film(client, "opening", { seconds = 0.4 })
	world:run(0.5)
	capture(client, "bar")
end

--- Plays it with one kind of input.
local function with(input)
	return function(...)
		return play(input, ...)
	end
end

return {
	{ name = "carry", run = with("mouse") },
	{ name = "carry-gamepad", platform = "gamepad", run = with("gamepad") },
	{ name = "carry-phone", viewport = Vector2.new(844, 390), platform = "touch", run = with("touch") },
	{ name = "carry-upright", viewport = Vector2.new(390, 844), platform = "touch", run = with("touch") },
}
