--[[
	What staff see while they watch players: labels, boxes, pointers and cards. The painter has no
	world, so body parts are drawn as plain boxes where they would be. Outlines, hitboxes and paths
	are drawn by the engine and are missing.
]]

local Harness = require("../../Harness")
local session = require("../session")

local CFrame, UDim2, Vector2 = Harness.types.CFrame, Harness.types.UDim2, Harness.types.Vector2
local Color3, Enum, Vector3 = Harness.types.Color3, Harness.types.Enum, Harness.types.Vector3

local PHONE = Vector2.new(844, 390)

--- Stands people somewhere and points the camera at the middle of the map.
local function arrange(world, client, players, places)
	for name, place in places do
		players[name].Character:PivotTo(CFrame.new(place))
	end
	players.Builderman.Character:PivotTo(CFrame.new(0, 3, 40))
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame =
			CFrame.lookAt(Vector3.new(0, 14, 52), Vector3.new(0, 4, 0))
	end)
end

--- Draws bodies as boxes, for the picture only.
local function paintBodies(world, client)
	local env = client:env()
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		local gui = env.Instance.new("ScreenGui")
		gui.Name, gui.DisplayOrder, gui.ScreenInsets = "Bodies", -10, Enum.ScreenInsets.None
		for _, player in world.game:GetService("Players"):GetPlayers() do
			for _, part in player.Character:GetChildren() do
				if not part:IsA("BasePart") or part.Name == "HumanoidRootPart" then
					continue
				end
				local point = camera:WorldToViewportPoint(part.Position)
				local scale = camera.ViewportSize.Y / 2 / math.tan(math.rad(camera.FieldOfView / 2)) / point.Z
				if point.Z > 0 then
					local frame = env.Instance.new("Frame")
					frame.AnchorPoint, frame.BorderSizePixel = Vector2.new(0.5, 0.5), 0
					frame.BackgroundColor3 = Color3.fromRGB(150, 156, 160)
					frame.Position = UDim2.fromOffset(point.X, point.Y)
					frame.Size = UDim2.fromOffset(part.Size.X * scale, part.Size.Y * scale)
					frame.Parent = gui
				end
			end
		end
		gui.Parent = client:gui()
	end)
end

local function command(world, player, text)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local result = response.Results[1]
	assert(result.Ok, result.Message)
end

local function configure(config)
	config.Limits.CommandBurst = 1000
	for _, role in config.Roles do
		if role.Id == "moderator" then
			role.Members.Users = { 7 }
		end
	end
end

local PLACES = {
	Ada_Lovelace = Vector3.new(-14, 3, 10),
	alanturing = Vector3.new(4, 3, -10),
	GraceHopper = Vector3.new(6, 3, -13),
	["xX_LongestNameXx_20"] = Vector3.new(24, 9, -60),
}

local function watch(harness, capture)
	for _, style in { "full", "box", "names" } do
		local world, client, players = session(harness, { configure = configure })
		arrange(world, client, players, PLACES)
		players.alanturing.Character.Humanoid.Health = 45
		players.GraceHopper.Character.Humanoid.Health = 12
		local sword = world:env().Instance.new("Tool")
		sword.Name = "Sword"
		sword.Parent = players.Ada_Lovelace.Character
		command(world, players.Builderman, `esp others {style}`)
		world:run(1)
		paintBodies(world, client)
		capture(client, style)
	end

	local world, client, players = session(harness, { configure = configure })
	arrange(world, client, players, PLACES)
	players.Ada_Lovelace.Character:PivotTo(CFrame.new(-90, 3, 10))
	players.GraceHopper.Character:PivotTo(CFrame.new(10, 3, 120))
	command(world, players.Builderman, "track others")
	command(world, players.Builderman, "fire alan")
	command(world, players.Builderman, "god alan")
	command(world, players.Builderman, "inspect alan")
	command(world, players.Builderman, "trace alan")
	world:run(2)
	paintBodies(world, client)
	capture(client, "cards")
end

--- A full server, partly in a crowd.
local function crowd(harness, capture)
	local world, client, players = session(harness, { maxPlayers = 60, configure = configure })
	for index = 1, 35 do
		players[`Guest{index}`] = world:addPlayer({ Name = `Guest_{index}`, UserId = 1000 + index })
	end
	local places = table.clone(PLACES)
	for index = 1, 35 do
		places[`Guest{index}`] = if index <= 15
			then Vector3.new(-6 + index % 4 * 2.5, 3, -8 - index // 4 * 2.5)
			else Vector3.new((index * 37) % 120 - 60, 3, -20 - (index * 53) % 150)
	end
	arrange(world, client, players, places)
	command(world, players.Builderman, "esp")
	world:run(2)
	paintBodies(world, client)
	capture(client, "full")
end

return {
	{ name = "watch", run = watch },
	{ name = "watch-phone", viewport = PHONE, platform = "touch", run = watch },
	{ name = "watch-crowd", run = crowd },
}
