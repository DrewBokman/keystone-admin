--!nocheck
--[[
	Photo mode: every page of its card, frames around the picture, and the card for a picture that was taken. The world behind
	it isn't changed here, so looks and blur can't be seen.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Key = Harness.types.Enum.KeyCode
local Vector2 = Harness.types.Vector2

local function press(world, client, layer, label)
	for _, item in layer:GetDescendants() do
		if
			(
				item:IsA("GuiButton") and item.Name == label
				or (item:IsA("TextLabel") or item:IsA("TextButton")) and item.Text == label
			) and client:isVisible(item)
		then
			client:click(if item:IsA("GuiButton") then item else item:FindFirstAncestorWhichIsA("GuiButton"))
			world:run(0.7)
			return
		end
	end
	error(`there is no "{label}" to press`)
end

local function play(harness, take)
	local world, client, players = session(harness)
	local function capture(...)
		if client.side.platform == "gamepad" then
			-- The presses here are clicks, and whoever clicks is shown the keys of a keyboard.
			client:tapKey(Key.ButtonL3)
			world:run(0.3)
		end
		take(...)
	end
	client:run(function()
		world.game:GetService("Lighting").ClockTime = 14.5
	end)
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local result = world:invokeRemote(players.Builderman, remote, "run", "photo").Results[1]
	assert(result.Ok, result.Message)
	world:run(1)
	local layer = client:gui():FindFirstChild("KeystonePhoto")
	capture(client, "open")
	press(world, client, layer, "golden")
	capture(client, "look")
	press(world, client, layer, "Lens")
	capture(client, "lens")
	press(world, client, layer, "Light")
	capture(client, "light")
	press(world, client, layer, "People")
	press(world, client, layer, "Wave")
	capture(client, "people")
	press(world, client, layer, "Frame")
	press(world, client, layer, "Print")
	press(world, client, layer, "Lines to compose, not in the photo")
	client:click(layer:FindFirstChild("Darker edges", true))
	world:run(5)
	if client.side.platform == "desktop" then
		client:hover()
	end
	capture(client, "frame")
	press(world, client, layer, "Hide the buttons")
	capture(client, "hidden", { topbar = false })
	client:click(Vector2.new(300, 340))
	world:run(1)
	press(world, client, layer, "Take photo")
	world:run(1.5)
	capture(client, "taken")
end

return {
	{ name = "photo", run = play },
	{ name = "photo-phone", viewport = Vector2.new(390, 844), platform = "touch", run = play },
	{ name = "photo-sideways", viewport = Vector2.new(844, 390), platform = "touch", run = play },
	{ name = "photo-gamepad", platform = "gamepad", run = play },
}
