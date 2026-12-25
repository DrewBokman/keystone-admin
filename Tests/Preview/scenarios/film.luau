--!nocheck
--[[
	The card that a film is made with: empty, with a few points, one of them chosen, and every page. The way through the world
	isn't drawn here.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Key = Harness.types.Enum.KeyCode
local Vector2 = Harness.types.Vector2

--- Presses what has a name or a text.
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
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local function run(line)
		local result = world:invokeRemote(players.Builderman, remote, "run", line).Results[1]
		assert(result.Ok, result.Message)
	end
	run("film")
	world:run(1)
	local layer = client:gui():FindFirstChild("KeystoneFilm")
	capture(client, "empty")
	for _ = 1, 5 do
		press(world, client, layer, "Add point")
		-- A key would make a phone take itself for a computer.
		if client.side.platform ~= "touch" then
			client:pressKey(Key.D)
			world:run(0.8)
			client:releaseKey(Key.D)
		end
	end
	world:run(4)
	press(world, client, layer, "Point4")
	capture(client, "point")
	for _, page in { "Zoom and tilt", "Ready-made moves", "Follow somebody", "How it plays", "Saved films" } do
		press(world, client, layer, page)
		capture(client, (string.gsub(string.lower(page), " ", "-")))
	end
	if client.side.platform ~= "touch" then
		client:hover()
	end
	press(world, client, layer, "Play the film")
	world:run(0.1)
	capture(client, "count", { topbar = false })
end

return {
	{ name = "film", run = play },
	{ name = "film-phone", viewport = Vector2.new(390, 844), platform = "touch", run = play },
	{ name = "film-sideways", viewport = Vector2.new(844, 390), platform = "touch", run = play },
	{ name = "film-gamepad", platform = "gamepad", run = play },
}
