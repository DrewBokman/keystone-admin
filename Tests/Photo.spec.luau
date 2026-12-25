--!nocheck
--[[
	Photo mode: the moment that stands still on one device, what the picture looks like, taking it, and that everything is
	as before afterwards. Also who may use it and whether they are safe.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")

local CFrame, Vector2, Vector3 = Harness.types.CFrame, Harness.types.Vector2, Harness.types.Vector3
local Enum = Harness.types.Enum
local Key = Enum.KeyCode
local test = Harness.test

local OWNER, BOB, ANN = 1, 30, 31

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end
local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

local function start(options)
	options = options or {}
	local world = Harness.new({
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for name, value in options.photo or {} do
				config.Photo[name] = value
			end
		end,
	})
	world:bootServer()
	local people = {
		owner = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB }),
		ann = world:addPlayer({ Name = "Ann", UserId = ANN }),
	}
	world:run(0.5)
	local viewer = people[options.viewer or "owner"]
	local client = world:bootClient(viewer, { platform = options.platform, viewport = options.viewport })
	world:run(1)
	people.owner.Character:PivotTo(CFrame.new(0, 10, 0))
	people.bob.Character:PivotTo(CFrame.new(0, 10, -20))
	people.ann.Character:PivotTo(CFrame.new(8, 10, -20))
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = viewer.Character:GetPivot() * CFrame.new(0, 4, 12)
	end)
	world:run(0.2)
	return world, people, client, viewer
end
local function send(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	world:run(0.5)
	return response.Results[#response.Results]
end
local function succeed(world, player, text: string): string?
	local result = send(world, player, text)
	assert(result.Ok, `"{text}" failed: {result.Message}`)
	return result.Message
end
local function refuse(world, player, text: string, why: string)
	local result = send(world, player, text)
	assert(not result.Ok, `"{text}" worked`)
	has(result.Message, why)
end
local function isOpen(world, player): boolean
	return world:require(world.game.ServerScriptService.Keystone.Server.Effects).Has(player, "Photo")
end
local function press(world, client, layer, label: string)
	for _, item in layer:GetDescendants() do
		if
			(
				item:IsA("GuiButton") and item.Name == label
				or (item:IsA("TextLabel") or item:IsA("TextButton")) and item.Text == label
			) and client:isVisible(item)
		then
			local button = if item:IsA("GuiButton") then item else item:FindFirstAncestorWhichIsA("GuiButton")
			client:click(button)
			world:run(0.6)
			return
		end
	end
	error(`there is no "{label}" to press`, 2)
end
local function shows(client, layer, words: string): boolean
	for _, item in layer:GetDescendants() do
		if item:IsA("TextLabel") and string.find(item.Text, words, 1, true) and client:isVisible(item) then
			return true
		end
	end
	return false
end

--- Puts a part that stands still into the world.
local function place(world, size, position)
	local part = world:env().Instance.new("Part")
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Parent = world.game.Workspace
end

--- Everything on this device that photo mode touches.
local function look(world, client)
	return client:run(function()
		local seen = {}
		local Lighting, StarterGui = world.game:GetService("Lighting"), world.game:GetService("StarterGui")
		seen.ClockTime, seen.Exposure = Lighting.ClockTime, Lighting.ExposureCompensation
		local camera = world.game.Workspace.CurrentCamera
		seen.CameraType, seen.Fov, seen.Post = camera.CameraType, camera.FieldOfView, #camera:GetChildren()
		for _, item in client:gui():GetChildren() do
			if item:IsA("ScreenGui") then
				seen[item.Name] = item.Enabled
			end
		end
		for _, kind in { "PlayerList", "Health", "Backpack", "Chat", "EmotesMenu" } do
			seen[kind] = StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType[kind])
		end
		for _, player in world.game:GetService("Players"):GetPlayers() do
			local head = player.Character and player.Character:FindFirstChild("Head")
			if head then
				seen[`{player.Name}'s head`] = head.LocalTransparencyModifier
				seen[`{player.Name}'s name`] = player.Character.Humanoid.DisplayDistanceType
			end
		end
		for _, item in world.game.Workspace:GetDescendants() do
			if item:IsA("Fire") or item:IsA("ParticleEmitter") then
				seen[item:GetFullName()] = item.TimeScale
			end
		end
		seen.Children = #world.game.Workspace:GetChildren()
		return seen
	end)
end
local function same(before, after)
	for name, value in before do
		expect(after[name], value, name)
	end
	for name in after do
		assert(before[name] ~= nil, `{name} was left behind`)
	end
end
local function copies(world, client)
	return client:run(function()
		local folder = world.game.Workspace:FindFirstChild("KeystonePhoto")
		local others = folder and folder:FindFirstChild("Others")
		return folder, others, folder and folder:FindFirstChild("Copy")
	end)
end

test("the moment stands still on one device, everybody else goes on, and all of it is put back", function()
	local world, people, client = start()
	succeed(world, people.owner, "fire bob")
	local before = look(world, client)
	succeed(world, people.owner, "photo")
	local folder, others, own = copies(world, client)
	assert(folder and own, "there is no copy of Olga")
	expect(#others:GetChildren(), 2, "copies of others")
	client:run(function()
		expect(people.bob.Character.Head.LocalTransparencyModifier, 1, "how clear Bob's head is")
		local fire = people.bob.Character:FindFirstChildWhichIsA("Fire", true)
		expect(fire.TimeScale, 0, "how fast Bob's fire burns")
		for _, item in folder:GetDescendants() do
			assert(not item:IsA("BaseScript"), "a copy has a script in it")
			if item:IsA("BasePart") then
				assert(item.Anchored and not item.CanCollide and not item.CanTouch, `{item.Name} isn't still`)
			end
		end
	end)
	local where = client:run(function()
		return others:GetChildren()[1]:GetPivot().Position
	end)
	people.bob.Character:PivotTo(CFrame.new(50, 10, 50))
	people.ann.Character:PivotTo(CFrame.new(-50, 10, 50))
	world:run(0.5)
	client:run(function()
		assert((others:GetChildren()[1]:GetPivot().Position - where).Magnitude < 0.01, "a copy moved")
	end)
	expect(people.bob.Character.Head.LocalTransparencyModifier, 0, "how clear Bob is for everybody")

	succeed(world, people.owner, "unphoto")
	world:run(1)
	same(before, look(world, client))
	world:assertNoErrors()
end)

test(
	"light, looks and blur are only on while it is open, and what changes meanwhile counts in the end",
	function()
		local world, people, client = start()
		local before = look(world, client)
		succeed(world, people.owner, "photo")
		local layer = client:gui():FindFirstChild("KeystonePhoto")
		press(world, client, layer, "noir")
		press(world, client, layer, "Light")
		client:click(layer:FindFirstChild("Time of day", true))
		world:run(0.5)
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			local colors = camera:FindFirstChildOfClass("ColorCorrectionEffect")
			assert(colors and colors.Enabled and colors.Saturation == -1, "the look isn't there")
			local clock = world.game:GetService("Lighting").ClockTime
			assert(math.abs(clock - 12) < 1, `it is {clock}, not noon`)
		end)
		-- Somebody else makes it night for all.
		local lighting = world.game:GetService("Lighting")
		lighting.ClockTime = 3
		world:run(0.5)
		client:run(function()
			assert(
				math.abs(world.game:GetService("Lighting").ClockTime - 12) < 1,
				"the light of the picture went away"
			)
		end)
		succeed(world, people.owner, "unphoto")
		world:run(1)
		before.ClockTime = 3
		same(before, look(world, client))
		world:assertNoErrors()
	end
)

test("a photo is taken with everything else off the screen, and Roblox asks before saving it", function()
	local world, people, client = start()
	succeed(world, people.owner, "photo")
	client:tapKey(Key.Space)
	world:run(0.4)
	local during = look(world, client)
	expect(during.Chat, false, "the chat in the picture")
	for name, value in during do
		if string.find(name, "Keystone", 1, true) and value == true then
			expect(name, "KeystonePicture", "what is in the picture")
		end
	end
	world:run(1)
	expect(#world.captures, 1, "pictures")
	expect(world.captures[1].mode, Enum.UICaptureMode.All, "whether bars and frames are in the picture")
	expect(#world.captures[1].asked, 0, "what was asked without a press")
	local card = client:gui():FindFirstChild("KeystonePhotoTaken")
	assert(shows(client, card, "Your photo"), "there is no card for the photo")
	press(world, client, card, "Share")
	press(world, client, card, "Save")
	expect(table.concat(world.captures[1].asked, " "), "share save", "what was asked for")
	world:run(1)
	assert(not shows(client, card, "Your photo"), "the card stays after saving")
	expect(look(world, client).Chat, true, "the chat afterwards")

	-- Where the device can't, it says what to do.
	world.captureResult = "NoDeviceSupport"
	client:tapKey(Key.Space)
	world:run(2)
	assert(
		shows(client, client:gui():FindFirstChild("KeystonePhoto"), "Take photo"),
		"the buttons didn't come back"
	)
	world:assertNoErrors()
end)

test("the buttons can be hidden and come back, with every input", function()
	for _, platform in { "desktop", "touch", "gamepad" } do
		local world, people, client = start({ platform = platform })
		succeed(world, people.owner, "photo")
		local layer = client:gui():FindFirstChild("KeystonePhoto")
		press(world, client, layer, "Hide the buttons")
		assert(not shows(client, layer, "Take photo"), `the buttons are still there with {platform}`)
		expect(look(world, client).Chat, true, "Roblox's own, which can take a picture")
		if platform == "gamepad" then
			client:tapKey(Key.ButtonY)
		else
			client:click(Vector2.new(500, 300))
		end
		world:run(1)
		assert(shows(client, layer, "Take photo"), `the buttons didn't come back with {platform}`)
		world:assertNoErrors()
	end
end)

test("poses move a copy and never the character, and people and names come and go", function()
	local world, people, client = start()
	succeed(world, people.owner, "photo")
	local layer = client:gui():FindFirstChild("KeystonePhoto")
	press(world, client, layer, "People")
	local _, others, own = copies(world, client)
	press(world, client, layer, "Wave")
	client:run(function()
		assert(own.Parent == nil, "Olga is there twice")
		local folder = world.game.Workspace.KeystonePhoto
		local posed = folder:FindFirstChild("Copy")
		assert(posed, "there is no copy that waves")
		expect(#posed.Humanoid.Animator:GetPlayingAnimationTracks(), 1, "animations of the copy")
	end)
	expect(#people.owner.Character.Humanoid.Animator:GetPlayingAnimationTracks(), 0, "animations of Olga")
	press(world, client, layer, "Look at camera")
	press(world, client, layer, "As I stood")
	press(world, client, layer, "Names")
	client:run(function()
		assert(own.Parent, "Olga didn't come back")
		local bob = others:GetChildren()[1].Humanoid
		expect(bob.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.Subject, "names")
	end)
	press(world, client, layer, "Other people")
	client:run(function()
		assert(others.Parent == nil, "the others are still there")
	end)
	succeed(world, people.owner, "unphoto")
	world:run(1)
	client:run(function()
		assert(not world.game.Workspace:FindFirstChild("KeystonePhoto"), "something was left in the world")
	end)
	world:assertNoErrors()
end)

test("staff who hide are never in the picture, and neither is their name", function()
	local world, people, client = start({ viewer = "bob", photo = { ForEveryone = true } })
	succeed(world, people.owner, "invisible me")
	succeed(world, people.bob, "photo")
	local _, others = copies(world, client)
	client:run(function()
		for _, copy in others:GetChildren() do
			for _, part in copy:GetDescendants() do
				if part:IsA("BasePart") then
					assert(
						(part.Position - people.owner.Character:GetPivot().Position).Magnitude > 6,
						"Olga is in the picture"
					)
				end
			end
		end
		expect(#others:GetChildren(), 1, "people in the picture")
	end)
	-- Whoever appears later wasn't there in that moment.
	succeed(world, people.owner, "visible me")
	client:run(function()
		expect(#others:GetChildren(), 1, "people in the picture afterwards")
	end)
	world:assertNoErrors()
end)

test("whoever hides while a photo is taken has no name or sign afterwards", function()
	local world, people, client = start({ viewer = "bob", photo = { ForEveryone = true } })
	local sign = world:env().Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Parent = people.owner.Character.Head
	local annSign = sign:Clone()
	annSign.Parent = people.ann.Character.Head
	world:run(0.2)
	succeed(world, people.bob, "photo")
	succeed(world, people.owner, "invisible me")
	succeed(world, people.bob, "unphoto")
	world:run(1)
	client:run(function()
		local none = Enum.HumanoidDisplayDistanceType.None
		expect(people.owner.Character.Humanoid.DisplayDistanceType, none, "the name of Olga")
		expect(sign.Enabled, false, "the sign of Olga")
		expect(people.ann.Character.Humanoid.DisplayDistanceType.Name, "Viewer", "the name of Ann")
		expect(annSign.Enabled, true, "the sign of Ann")
	end)
	succeed(world, people.owner, "visible me")
	client:run(function()
		expect(people.owner.Character.Humanoid.DisplayDistanceType.Name, "Viewer", "the name of Olga later")
		expect(sign.Enabled, true, "the sign of Olga later")
	end)
	world:assertNoErrors()
end)

test("a name stays away from somebody who hides again and again during a photo", function()
	local world, people, client = start({ viewer = "bob", photo = { ForEveryone = true } })
	succeed(world, people.owner, "invisible me")
	succeed(world, people.bob, "photo")
	succeed(world, people.owner, "visible me")
	succeed(world, people.owner, "invisible me")
	succeed(world, people.bob, "unphoto")
	world:run(1)
	client:run(function()
		local none = Enum.HumanoidDisplayDistanceType.None
		expect(people.owner.Character.Humanoid.DisplayDistanceType, none, "the name of Olga")
	end)
	world:assertNoErrors()
end)

test("signs that an experience keeps among its screens don't float where people really are", function()
	local world, people, client = start()
	local sign, shop, screen = client:run(function()
		local new = client:env().Instance.new
		local folder = new("Folder")
		local sign, shop, screen = new("BillboardGui"), new("BillboardGui"), new("ScreenGui")
		sign.Adornee = people.bob.Character.Head
		shop.Adornee = world.game.Workspace.Baseplate
		for _, item in { sign, shop, screen } do
			item.Parent = folder
		end
		folder.Parent = client:gui()
		return sign, shop, screen
	end)
	succeed(world, people.owner, "photo")
	client:run(function()
		expect(sign.Enabled, false, "the sign of Bob")
		expect(shop.Enabled, true, "the sign of a shop")
		expect(screen.Enabled, false, "a screen in a folder")
	end)
	succeed(world, people.owner, "unphoto")
	client:run(function()
		expect(sign.Enabled, true, "the sign of Bob afterwards")
		expect(screen.Enabled, true, "a screen in a folder afterwards")
	end)
	world:assertNoErrors()
end)

test("names in a photo are those that the experience shows, if it shows any", function()
	local world, people, client = start()
	people.bob.Character.Humanoid.DisplayName = "The Baker"
	people.ann.Character.Humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	world:run(0.2)
	succeed(world, people.owner, "photo")
	press(world, client, client:gui():FindFirstChild("KeystonePhoto"), "People")
	press(world, client, client:gui():FindFirstChild("KeystonePhoto"), "Names")
	local _, others = copies(world, client)
	client:run(function()
		local shown = {}
		for _, copy in others:GetChildren() do
			if copy.Humanoid.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
				table.insert(shown, copy.Humanoid.DisplayName)
			end
		end
		expect(table.concat(shown, ", "), "The Baker", "names in the picture")
	end)
	world:assertNoErrors()
end)

test("a lamp that somebody carries shines once, not twice", function()
	local world, people, client = start()
	local lamp = world:env().Instance.new("PointLight")
	lamp.Parent = people.bob.Character.Head
	world:run(0.2)
	succeed(world, people.owner, "photo")
	client:run(function()
		local on = 0
		for _, item in world.game.Workspace:GetDescendants() do
			if item:IsA("PointLight") and item.Enabled then
				on += 1
			end
		end
		expect(on, 1, "lamps that shine")
	end)
	succeed(world, people.owner, "unphoto")
	client:run(function()
		expect(lamp.Enabled, true, "the lamp afterwards")
	end)
	world:assertNoErrors()
end)

test("other effects that change the light or the zoom are put back, whichever ends first", function()
	local world, people, client = start()
	local owner = people.owner
	assert(world.game.Workspace.Terrain, "the simulator makes it once it is asked for")
	local before = look(world, client)
	local function dark()
		press(world, client, client:gui():FindFirstChild("KeystonePhoto"), "Light")
		client:click(client:gui().KeystonePhoto:FindFirstChild("Brightness", true))
		client:click(client:gui().KeystonePhoto:FindFirstChild("Time of day", true))
		world:run(0.5)
	end
	for _, order in
		{
			{ "photo", "", "fullbright", "fov 100", "unphoto", "unfullbright", "resetfov" },
			{ "photo", "", "fullbright", "fov 100", "resetfov", "unfullbright", "unphoto" },
			{ "fullbright", "fov 100", "photo", "", "unphoto", "resetfov", "unfullbright" },
			{ "fullbright", "fov 100", "photo", "", "resetfov", "unfullbright", "unphoto" },
		}
	do
		for _, line in order do
			if line == "" then
				client:run(function()
					world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 20, 0)
				end)
				dark()
			else
				succeed(world, owner, line)
			end
		end
		world:run(1)
		same(before, look(world, client))
	end
	world:assertNoErrors()
end)

test(
	"a time that staff set for everyone counts afterwards, also when it is the one in the picture",
	function()
		local world, people, client = start({ viewer = "bob", photo = { ForEveryone = true } })
		succeed(world, people.bob, "photo")
		local layer = client:gui():FindFirstChild("KeystonePhoto")
		press(world, client, layer, "Light")
		client:click(layer:FindFirstChild("Time of day", true))
		world:run(0.5)
		local held = client:run(function()
			return math.round(world.game:GetService("Lighting").ClockTime * 4) / 4
		end)
		local minutes = math.round(held * 60)
		succeed(world, people.owner, string.format("time %d:%02d", minutes // 60, minutes % 60))
		succeed(world, people.bob, "unphoto")
		client:run(function()
			local now = world.game:GetService("Lighting").ClockTime
			assert(math.abs(now - held) < 0.01, `it is {now}, not {held}`)
		end)
		world:assertNoErrors()
	end
)

test("players have it only with the setting, and lose it when they are hit", function()
	local world, people = start({ viewer = "bob" })
	local bob = people.bob
	refuse(world, bob, "photo", "There is no command")
	succeed(world, people.owner, "setrole Ann helper")
	succeed(world, people.ann, "photo")
	world:assertNoErrors()

	local other, others = start({ viewer = "bob", photo = { ForEveryone = true } })
	has(succeed(other, others.bob, "photo"), "NOT safe")
	expect(isOpen(other, others.bob), true, "photo mode")
	expect(others.bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is held")
	assert(not others.bob.Character:FindFirstChildOfClass("ForceField"), "Bob is protected")
	-- Players don't get anything else of it.
	refuse(other, others.bob, "film", "There is no command")
	refuse(other, others.bob, "freecam", "There is no command")
	others.bob.Character.Humanoid:TakeDamage(5)
	other:run(0.5)
	expect(isOpen(other, others.bob), false, "photo mode after a hit")
	other:assertNoErrors()
end)

test("turning the setting on and off while people play counts at once, and so does losing a role", function()
	local world, grace = SettingsServer.withCreator()
	local bob = SettingsServer.join(world, "Bob", 10)
	local adam = SettingsServer.join(world, "Adam", 2)
	refuse(world, bob, "photo", "There is no command")
	SettingsServer.save(world, grace, { { "Photo.ForEveryone", true } }, "all")
	world:run(1)
	succeed(world, bob, "photo")
	succeed(world, adam, "photo")
	SettingsServer.save(world, grace, { { "Photo.ForEveryone", false } }, "all")
	world:run(1)
	expect(isOpen(world, bob), false, "photo mode of a player after the setting")
	expect(isOpen(world, adam), true, "photo mode of staff after the setting")
	refuse(world, bob, "photo", "There is no command")
	succeed(world, grace, "setrole Bob helper")
	succeed(world, bob, "photo")
	succeed(world, grace, "removerole Bob")
	expect(isOpen(world, bob), false, "photo mode without the role")
	expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is still held")
	world:assertNoErrors()
end)

test("staff who become players again don't keep what only staff have", function()
	local world, people = start({ viewer = "bob", photo = { ForEveryone = true } })
	succeed(world, people.owner, "setrole Bob helper")
	has(succeed(world, people.bob, "photo"), "is safe")
	expect(people.bob.Character.HumanoidRootPart.Anchored, true, "whether Bob is held")
	succeed(world, people.owner, "removerole Bob")
	expect(isOpen(world, people.bob), false, "photo mode without the role")
	expect(people.bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is still held")
	has(succeed(world, people.bob, "photo"), "NOT safe")
	world:assertNoErrors()
end)

test("photo mode is no way out of a fight", function()
	local world, people = start({ viewer = "bob", photo = { ForEveryone = true, Safe = true } })
	local bob = people.bob
	-- Olga's place is the middle of the world, and Bob's is next to it.
	place(world, Vector3.new(80, 2, 80), Vector3.new(0, 5.5, 0))
	local humanoid = bob.Character.Humanoid
	humanoid:TakeDamage(10)
	refuse(world, bob, "photo", "You were just hurt")
	world:run(11)
	has(succeed(world, bob, "photo"), "is safe")
	expect(bob.Character.HumanoidRootPart.Anchored, true, "whether Bob is held")
	local health = humanoid.Health
	humanoid:TakeDamage(10)
	expect(humanoid.Health, health, "Bob's health")
	succeed(world, bob, "unphoto")
	expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is still held")
	refuse(world, bob, "photo", "again in")
	world:run(16)
	succeed(world, bob, "photo")
	world:run(185)
	expect(isOpen(world, bob), false, "photo mode after three minutes")
	expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is held after that")
	assert(not bob.Character:FindFirstChildOfClass("ForceField"), "the force field was left behind")
	world:assertNoErrors()
end)

test("the camera of a player stays close and goes through no wall, and staff go anywhere", function()
	for _, viewer in { "bob", "owner" } do
		local world, _, client, player =
			start({ viewer = viewer, photo = { ForEveryone = true, Range = 30 } })
		succeed(world, player, "photo")
		local own = player.Character:GetPivot().Position
		client:pressKey(Key.LeftShift):pressKey(Key.D)
		world:run(6)
		client:releaseKey(Key.D):releaseKey(Key.LeftShift)
		world:run(1)
		local away = client:run(function()
			return (world.game.Workspace.CurrentCamera.CFrame.Position - own).Magnitude
		end)
		if viewer == "bob" then
			assert(away > 20 and away <= 30.1, `Bob's camera is {away} studs away`)
		else
			assert(away > 60, `the owner's camera is only {away} studs away`)
		end
		world:assertNoErrors()
	end
end)

test("a wall stops the camera of a player", function()
	local world, _, client, bob = start({ viewer = "bob", photo = { ForEveryone = true, Range = 60 } })
	place(world, Vector3.new(1, 200, 200), Vector3.new(15, 10, -20))
	world:run(0.2)
	succeed(world, bob, "photo")
	client:pressKey(Key.LeftShift):pressKey(Key.D)
	world:run(6)
	client:releaseKey(Key.D):releaseKey(Key.LeftShift)
	local x = client:run(function()
		return world.game.Workspace.CurrentCamera.CFrame.Position.X
	end)
	assert(x > 10 and x < 14.6, `the camera is at {x}, and the wall begins at 14.5`)
	world:assertNoErrors()
end)

test("not even from right at a wall does the camera of a player get through it", function()
	local world, _, client, bob = start({ viewer = "bob", photo = { ForEveryone = true, Range = 60 } })
	succeed(world, bob, "photo")
	local function x()
		return client:run(function()
			return world.game.Workspace.CurrentCamera.CFrame.Position.X
		end)
	end
	-- A door closes so near to the camera that a ball around it touches the door.
	local face = x() + 0.3
	place(world, Vector3.new(1, 200, 200), Vector3.new(face + 0.5, 10, -20))
	world:run(0.2)
	client:pressKey(Key.LeftShift):pressKey(Key.D)
	world:run(4)
	client:releaseKey(Key.D):releaseKey(Key.LeftShift)
	assert(x() < face, `the camera is at {x()}, and the wall begins at {face}`)
	world:assertNoErrors()
end)

test("a gamepad chooses what is sharp, too", function()
	local world, people, client = start({ platform = "gamepad" })
	place(world, Vector3.new(400, 400, 1), Vector3.new(0, 10, -60))
	succeed(world, people.owner, "photo")
	press(world, client, client:gui():FindFirstChild("KeystonePhoto"), "Lens")
	client:tapKey(Key.ButtonL1)
	world:run(0.3)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		local depth = camera:FindFirstChildOfClass("DepthOfFieldEffect")
		assert(depth.Enabled, "nothing is blurred")
		local wall = camera.CFrame.Position.Z + 59.5
		assert(
			math.abs(depth.FocusDistance - wall) < 6,
			`{depth.FocusDistance} studs away it is sharp, not {wall}`
		)
	end)
	world:assertNoErrors()
end)

test("death, a teleport and leaving in the middle put everything back", function()
	local world, people, client = start()
	local before = look(world, client)
	succeed(world, people.owner, "photo")
	world:await(function()
		people.owner:LoadCharacterAsync()
	end)
	world:run(2)
	expect(isOpen(world, people.owner), false, "photo mode after a respawn")
	expect(people.owner.Character.HumanoidRootPart.Anchored, false, "whether Olga is held")
	same(before, look(world, client))

	succeed(world, people.owner, "photo")
	people.owner.Character:PivotTo(CFrame.new(300, 10, 0))
	world:run(2)
	expect(isOpen(world, people.owner), false, "photo mode after a teleport")
	same(before, look(world, client))

	succeed(world, people.owner, "photo")
	world:removePlayer(people.bob)
	world:run(0.5)
	world:removePlayer(people.owner)
	world:run(5)
	world:assertNoErrors()
end)

test("every page fits on a phone, held either way", function()
	for _, viewport in { Vector2.new(390, 844), Vector2.new(844, 390) } do
		local world, people, client = start({ platform = "touch", viewport = viewport })
		succeed(world, people.owner, "photo")
		local layer = client:gui():FindFirstChild("KeystonePhoto")
		for _, page in { "Look", "Lens", "Light", "People", "Frame" } do
			press(world, client, layer, page)
			local card = layer:FindFirstChild("Card", true)
			local bottom = card.AbsolutePosition.Y + card.AbsoluteSize.Y
			assert(bottom <= viewport.Y * 0.62, `"{page}" covers {bottom} of {viewport.Y}`)
			for _, item in card:GetDescendants() do
				if item:IsA("GuiButton") and client:isVisible(item) then
					assert(
						math.min(item.AbsoluteSize.X, item.AbsoluteSize.Y) >= 44,
						`{item.Name} on "{page}" is {item.AbsoluteSize}`
					)
				end
			end
		end
		world:assertNoErrors()
	end
end)

Harness.finish()
