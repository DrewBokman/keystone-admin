--!nocheck
--[[
	Films of the camera: making one on the device, saving and sharing it, showing it to others, and what nobody can do with
	any of it. The curve itself is in FilmPath.spec.luau.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Servers = require("./Fixtures/Servers")

local CFrame, Vector2, Vector3 = Harness.types.CFrame, Harness.types.Vector2, Harness.types.Vector3
local Enum = Harness.types.Enum
local Key = Enum.KeyCode
local test = Harness.test

local OWNER, ADMIN, HELPER, MOD, BOB, ANN = 1, 7, 4, 5, 30, 31

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end
local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- An owner and Bob, and the devices of those that are asked for.
local function start(options)
	options = options or {}
	local world = Harness.new({
		configure = function(config)
			config.Limits.CommandBurst = 1000
			config.Commands.playfilm = { Cooldown = 0 }
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local people = {
		owner = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB }),
	}
	world:run(0.5)
	local clients = {}
	clients.owner =
		world:bootClient(people.owner, { platform = options.platform, viewport = options.viewport })
	if options.bob then
		clients.bob = world:bootClient(people.bob, { platform = options.bob })
	end
	world:run(1)
	people.owner.Character:PivotTo(CFrame.new(0, 10, 0))
	people.bob.Character:PivotTo(CFrame.new(0, 10, -30))
	world:run(0.2)
	return world, people, clients
end

local function send(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	world:run(0.2)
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
local function ask(world, player, payload, kind: string?)
	local answer =
		world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind or "film", payload)
	world:run(0.1)
	return answer
end

local function point(x, y, z, time)
	return { X = x, Y = y, Z = z, Pitch = 0, Yaw = 0, Roll = 0, Fov = 70, Time = time or 1, Hold = 0 }
end
local function film(changes)
	local made = {
		Points = { point(0, 20, 0), point(20, 20, 0), point(40, 25, 0) },
		Even = false,
		Ease = true,
		Loop = false,
		Speed = 1,
		Handheld = false,
		Bars = true,
		Count = false,
		Clean = true,
		Aim = false,
		Along = false,
	}
	for name, value in changes or {} do
		made[name] = value
	end
	return made
end
local function save(world, player, name: string, changes)
	succeed(world, player, "film")
	local answer = ask(world, player, { Do = "save", Name = name, Film = film(changes) })
	assert(answer.Ok, answer.Message)
	succeed(world, player, "unfilm")
	-- Roblox checks one new name a minute.
	world:run(61)
end

local function effectsOf(world)
	return world:require(world.game.ServerScriptService.Keystone.Server.Effects)
end
local function cameraOf(world, client)
	return client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		return camera.CFrame, camera.CameraType, camera.FieldOfView
	end)
end
local function screen(client, name)
	return client:gui():FindFirstChild(name)
end
--- Presses what has a name or a text.
local function press(world, client, layer, label: string)
	for _, item in layer:GetDescendants() do
		if
			(
				item:IsA("GuiButton") and item.Name == label
				or (item:IsA("TextLabel") or item:IsA("TextButton")) and item.Text == label
			) and client:isVisible(item)
		then
			client:click(if item:IsA("GuiButton") then item else item:FindFirstAncestorWhichIsA("GuiButton"))
			world:run(0.6)
			return
		end
	end
	error(`there is no "{label}" to press`, 2)
end
--- What a device shows of its own and of Roblox.
local function look(world, client)
	return client:run(function()
		local StarterGui = world.game:GetService("StarterGui")
		local seen = {}
		for _, item in client:gui():GetChildren() do
			if item:IsA("ScreenGui") then
				seen[item.Name] = item.Enabled
			end
		end
		for _, kind in { "PlayerList", "Health", "Backpack", "Chat", "EmotesMenu" } do
			seen[kind] = StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType[kind])
		end
		seen.Mouse = world.game:GetService("UserInputService").MouseIconEnabled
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

test("points are set, chosen, changed and taken back, and the film flies through them", function()
	local world, people, clients = start()
	local client = clients.owner
	local before, kind, fov = cameraOf(world, client)
	succeed(world, people.owner, "cinematic")
	world:run(0.5)
	local layer = screen(client, "KeystoneFilm")
	assert(layer, "there is no card")
	expect(select(2, cameraOf(world, client)), Enum.CameraType.Scriptable, "the camera")
	local places = {}
	for index = 1, 3 do
		places[index] = cameraOf(world, client).Position
		client:tapKey(Key.P)
		world:run(0.3)
		client:pressKey(Key.D)
		world:run(1)
		client:releaseKey(Key.D)
		world:run(1)
	end
	for index = 1, 3 do
		assert(layer:FindFirstChild(`Point{index}`, true), `point {index} isn't in the row`)
	end
	assert(not layer:FindFirstChild("Point4", true), "there are more points than were set")
	assert((places[3] - places[1]).Magnitude > 40, "the camera didn't move")

	-- One is removed, and is there again.
	client:click(layer:FindFirstChild("Point2", true))
	world:run(0.5)
	client:click(layer:FindFirstChild("Remove this point", true):FindFirstChildWhichIsA("GuiButton", true))
	world:run(0.5)
	assert(not layer:FindFirstChild("Point3", true), "the point is still there")
	client:pressKey(Key.LeftControl):tapKey(Key.Z):releaseKey(Key.LeftControl)
	world:run(0.5)
	assert(layer:FindFirstChild("Point3", true), "the point didn't come back")

	local shown = look(world, client)
	client:tapKey(Key.Space)
	world:run(0.3)
	local during = look(world, client)
	expect(during.PlayerList, false, "the list of players while it plays")
	expect(during.Chat, false, "the chat while it plays")
	for _, item in client:gui():GetChildren() do
		if item:IsA("ScreenGui") and item.Enabled then
			assert(item:FindFirstChild("Count"), `{item.Name} can be seen while it plays`)
		end
	end
	-- After the 3-2-1 it begins where the first point is, and goes to the last.
	world:run(2.2)
	local nearest = { math.huge, math.huge, math.huge }
	for _ = 1, 400 do
		world:step()
		if screen(client, "KeystoneFilm") == nil then
			break
		end
		local at = cameraOf(world, client).Position
		for index, place in places do
			nearest[index] = math.min(nearest[index], (at - place).Magnitude)
		end
	end
	for index, distance in nearest do
		assert(distance < 1.5, `the camera stayed {distance} studs from point {index}`)
	end
	world:run(3)
	same(shown, look(world, client))

	succeed(world, people.owner, "unfilm")
	world:run(1)
	local after, kindAfter, fovAfter = cameraOf(world, client)
	expect(kindAfter, kind, "the camera afterwards")
	expect(fovAfter, fov, "the field of view afterwards")
	assert(before and after)
	assert(not screen(client, "KeystoneFilm"), "the card was left behind")
	client:run(function()
		assert(not world.game.Workspace:FindFirstChild("KeystoneFilm"), "the way was left in the world")
	end)
	-- What was made is still there.
	succeed(world, people.owner, "film")
	world:run(0.5)
	assert(screen(client, "KeystoneFilm"):FindFirstChild("Point3", true), "the draft is gone")
	world:assertNoErrors()
end)

test("any key ends the flight, except those that record", function()
	local world, people, clients = start()
	local client = clients.owner
	save(world, people.owner, "Trailer", { Points = { point(0, 20, 0, 20), point(90, 20, 0) }, Loop = true })
	succeed(world, people.owner, "film Trailer")
	world:run(0.5)
	local shown = look(world, client)
	client:tapKey(Key.Space)
	world:run(0.5)
	expect(look(world, client).Chat, false, "the chat while it plays")
	client:tapKey(Key.F12)
	client:tapKey(Key.Print)
	world:run(0.5)
	expect(look(world, client).Chat, false, "the chat after a key that records")
	client:tapKey(Key.J)
	world:run(1)
	same(shown, look(world, client))
	world:assertNoErrors()
end)

test(
	"a flight zooms on its own while the camera of whoever makes it waits, and a script that insists gets its way",
	function()
		local world, people, clients = start()
		local points = { point(0, 20, 0, 2), point(20, 20, 0, 2), point(40, 25, 0) }
		points[1].Fov, points[2].Fov, points[3].Fov = 40, 60, 90
		save(world, people.owner, "Zoom", { Points = points })
		succeed(world, people.owner, "film Zoom")
		world:run(0.5)
		local _, _, waiting = cameraOf(world, clients.owner)
		clients.owner:tapKey(Key.Space)
		world:run(0.3)
		local _, _, first = cameraOf(world, clients.owner)
		world:run(2.7)
		local _, _, later = cameraOf(world, clients.owner)
		assert(first < 50 and later > 60, `the flight zooms from {first} to {later}`)
		clients.owner:tapKey(Key.X)
		world:run(0.6)
		local _, _, again = cameraOf(world, clients.owner)
		expect(again, waiting, "the zoom of the camera that waited")

		-- A script of the experience that never takes no for an answer.
		local connection = clients.owner:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.FieldOfView = 55
			return camera:GetPropertyChangedSignal("FieldOfView"):Connect(function()
				if camera.FieldOfView ~= 55 then
					camera.FieldOfView = 55
				end
			end)
		end)
		world:run(0.5)
		connection:Disconnect()
		clients.owner:run(function()
			world.game.Workspace.CurrentCamera.FieldOfView = 62
		end)
		succeed(world, people.owner, "unfilm")
		world:run(0.5)
		local _, _, after = cameraOf(world, clients.owner)
		expect(after, 62, "the zoom that the experience set last")
		expect(#world.errors, 0, "errors")
	end
)

test("a number that is dragged is taken back in one go", function()
	local world, people, clients = start()
	local client = clients.owner
	save(world, people.owner, "Trailer")
	succeed(world, people.owner, "film Trailer")
	world:run(0.5)
	local layer = screen(client, "KeystoneFilm")
	press(world, client, layer, "How it plays")
	local slider = layer:FindFirstChild("Speed", true)
	local function speed()
		for _, item in slider:GetDescendants() do
			if item:IsA("TextLabel") and string.match(item.Text, "^[%d%.]+x$") then
				return item.Text
			end
		end
		error("there is no speed")
	end
	expect(speed(), "1x", "the speed")
	local middle = slider.AbsolutePosition + slider.AbsoluteSize * Vector2.new(0.3, 0.7)
	client:drag(middle, middle + Vector2.new(slider.AbsoluteSize.X * 0.5, 0), 12)
	world:run(0.3)
	assert(speed() ~= "1x", "dragging changed nothing")
	client:pressKey(Key.LeftControl):tapKey(Key.Z):releaseKey(Key.LeftControl)
	world:run(0.3)
	expect(speed(), "1x", "the speed once it is taken back")
	world:assertNoErrors()
end)

test("points that went along with somebody who left stay where they are when they are had back", function()
	local world, people, clients = start()
	local client = clients.owner
	people.bob.Character:PivotTo(CFrame.new(300, 10, 0))
	save(world, people.owner, "Hero", { Along = true, Points = { point(0, 5, 20, 3), point(20, 5, 0) } })
	succeed(world, people.owner, "film Hero")
	world:run(0.5)
	local layer = screen(client, "KeystoneFilm")
	press(world, client, layer, "Follow somebody")
	press(world, client, layer, "Select")
	press(world, client, client:gui(), "Bob")
	world:run(1)
	local function first()
		return client:run(function()
			return world.game.Workspace.KeystoneFilm:FindFirstChild("Point", true).WorldPosition
		end)
	end
	local before = first()
	assert(before.X > 250, `the first point is at {before}, not around Bob`)
	world:removePlayer(people.bob)
	world:run(1)
	assert((first() - before).Magnitude < 3, `the first point went from {before} to {first()}`)
	client:pressKey(Key.LeftControl):tapKey(Key.Z):releaseKey(Key.LeftControl)
	world:run(0.5)
	assert((first() - before).Magnitude < 3, `the first point is at {first()} once that is taken back`)
	world:assertNoErrors()
end)

test("a camera that is held by hand doesn't jump when the 3-2-1 is over", function()
	local world, people, clients = start()
	local points = { point(0, 20, 0, 10), point(60, 20, 0) }
	save(world, people.owner, "Hand", { Points = points, Handheld = true, Count = true })
	succeed(world, people.owner, "film Hand")
	world:run(0.5)
	clients.owner:tapKey(Key.Space)
	world:run(0.5)
	local last = cameraOf(world, clients.owner)
	local most, moved = 0, 0
	for _ = 1, 300 do
		world:step()
		local now = cameraOf(world, clients.owner)
		local turned = math.deg(math.acos(math.clamp(now.LookVector:Dot(last.LookVector), -1, 1)))
		most, moved, last = math.max(most, turned), moved + turned, now
	end
	assert(moved > 0.3, "the hand is as still as a stone")
	assert(most < 0.05, `the picture jumps by {most} degrees`)
	world:assertNoErrors()
end)

test("whoever is in the middle of something doesn't skip a film before seeing it", function()
	local world, people, clients = start({ bob = "desktop" })
	local bob, client = people.bob, clients.bob
	save(world, people.owner, "Trailer", { Points = { point(0, 20, 0, 30), point(60, 20, 0) } })
	succeed(world, people.owner, "playfilm Trailer Bob")
	client:tapKey(Key.W)
	world:run(1)
	expect(effectsOf(world).Has(bob, "FilmShow"), true, "the film after a key at its very beginning")
	client:tapKey(Key.W)
	world:run(1)
	expect(effectsOf(world).Has(bob, "FilmShow"), false, "the film after a key later")
	world:assertNoErrors()
end)

test(
	"saving is in the log, happens once at a time, and the button says when it replaces another film",
	function()
		local world, people, clients = start()
		local owner = people.owner
		save(world, owner, "Trailer")
		local request = world.game.ReplicatedStorage.Keystone.Request
		local logs = { Name = "logs", Params = { Kind = "commands" } }
		local isLogged = false
		for _, entry in world:invokeRemote(owner, request, "query", logs).Data.Entries do
			isLogged = isLogged or string.find(entry.Text, "saved Trailer", 1, true) ~= nil
		end
		assert(isLogged, "saving isn't in the log")

		-- The second asks while Roblox still checks the name of the first.
		succeed(world, owner, "film")
		local Films = world:require(world.game.ServerScriptService.Keystone.Features.Films.Server.Films)
		local original, calls = Films.Save, 0
		Films.Save = function(...)
			calls += 1
			world:env().task.wait(1)
			return original(...)
		end
		local answers = {}
		for _ = 1, 2 do
			world:startRemote(
				answers,
				owner,
				request,
				"film",
				{ Do = "save", Name = "Another", Film = film() }
			)
		end
		world:run(5)
		Films.Save = original
		expect(calls, 1, "films that are saved at once")
		has(answers[1].Message, "still being saved")
		expect(answers[2].Ok, true, "whether the first is saved")
		local layer = screen(clients.owner, "KeystoneFilm")
		press(world, clients.owner, layer, "Saved films")
		local box = layer:FindFirstChildWhichIsA("TextBox", true)
		clients.owner:type(box, "trailer")
		world:run(0.3)
		local function button()
			for _, item in layer:GetDescendants() do
				if item:IsA("TextLabel") and (item.Text == "Replace" or item.Text == "Save") then
					return item.Text
				end
			end
			return nil
		end
		expect(button(), "Replace", "the button for a name that another film has")
		clients.owner:type(box, "Trailer 2")
		world:run(0.3)
		expect(button(), "Save", "the button for a new name")
		world:assertNoErrors()
	end
)

test("a role that is lost in the middle of a flight puts everything back", function()
	local world, people, clients = start({ bob = "desktop" })
	succeed(world, people.owner, "setrole Bob helper")
	world:run(2)
	local client = clients.bob
	local shown = look(world, client)
	save(world, people.owner, "Trailer", { Points = { point(0, 20, 0, 20), point(90, 20, 0) } })
	succeed(world, people.bob, "film Trailer")
	world:run(0.5)
	client:tapKey(Key.Space)
	world:run(0.5)
	expect(look(world, client).Chat, false, "the chat while it plays")
	succeed(world, people.owner, "removerole Bob")
	world:run(1)
	expect(effectsOf(world).Has(people.bob, "Film"), false, "the film")
	local after = look(world, client)
	for _, name in { "Chat", "PlayerList", "Backpack", "Health" } do
		expect(after[name], shown[name], name)
	end
	assert(select(2, cameraOf(world, client)) ~= Enum.CameraType.Scriptable, "the camera is still taken")
	expect(ask(world, people.bob, { Do = "near", Places = {} }).Ok, false, "a request without the role")
	world:assertNoErrors()
end)

test("films are saved, listed, opened by others and deleted, by those who may", function()
	local world, people = start()
	local helper = world:addPlayer({ Name = "Hana", UserId = HELPER })
	local admin = world:addPlayer({ Name = "Ada", UserId = ADMIN })
	world:run(0.5)
	succeed(world, people.owner, "setrole Hana helper")
	succeed(world, people.owner, "setrole Ada admin")
	save(world, admin, "Big trailer")
	has(succeed(world, helper, "film big"), "Big trailer")
	assert(ask(world, helper, { Do = "save", Name = "Mine", Film = film() }).Ok, "a helper can't save")
	succeed(world, people.owner, "films")
	succeed(world, admin, "removefilm big")
	refuse(world, people.owner, 'film "Big trailer"', "There is no film")
	succeed(world, admin, "undo")
	succeed(world, people.owner, 'film "Big trailer"')
	succeed(world, people.owner, "unfilm")
	world:assertNoErrors()
end)

test("what a device sends is checked before anything is saved", function()
	local world, people = start()
	local owner = people.owner
	local function refused(payload, why)
		local answer = ask(world, owner, payload)
		assert(type(answer) == "table" and not answer.Ok, "it was accepted")
		if why then
			has(answer.Message, why)
		end
	end
	-- Not while nobody makes a film.
	refused({ Do = "save", Name = "A", Film = film() })
	refused({ Do = "subject", UserId = BOB })
	succeed(world, owner, "film")
	refused("save")
	refused({ Do = "delete" })
	refused({ Do = {} })
	refused({ Do = "save", Name = "A" })
	refused({ Do = "save", Name = "", Film = film() }, "name")
	refused({ Do = "save", Name = string.rep("a", 31), Film = film() }, "at most 30")
	refused({ Do = "save", Name = string.rep("a", 5000), Film = film() }, "name")
	refused({ Do = "save", Name = 'a" && kick all', Film = film() }, "can't be used")
	refused({ Do = "save", Name = "A", Film = film({ Speed = 0 / 0 }) })
	refused({ Do = "save", Name = "A", Film = film({ Points = { point(0, 0, 0) } }) }, "two points")
	refused(
		{ Do = "save", Name = "A", Film = film({ Points = { point(math.huge, 0, 0), point(1, 0, 0) } }) },
		"Point 1"
	)
	world:run(20)
	refused({ Do = "subject", UserId = 0 / 0 }, "aren't here")
	refused({ Do = "subject", UserId = "Bob" }, "aren't here")
	refused({ Do = "subject", UserId = 999 }, "aren't here")
	refused({ Do = "near", Places = "here" })
	succeed(world, owner, "films")
	world:assertNoErrors()
end)

test("a player gets none of it, and no request of it exists for them", function()
	local world, people = start()
	for _, line in { "film", "films", "playfilm Trailer", "removefilm Trailer", "photo", "unphoto" } do
		refuse(world, people.bob, line, "There is no command")
	end
	local unknown = ask(world, people.bob, { Do = "save" }, "nonsense")
	for _, kind in { "film", "photo" } do
		local answer = ask(world, people.bob, { Do = "save", Name = "A", Film = film() }, kind)
		expect(answer.Message, unknown.Message, `the answer to "{kind}"`)
	end
	world:assertNoErrors()
end)

test("whoever is shown a film is held and safe, sees it once, and moves on afterwards", function()
	local world, people, clients = start({ bob = "desktop" })
	local bob, client = people.bob, clients.bob
	save(world, people.owner, "Trailer", { Loop = true })
	local humanoid, root = bob.Character.Humanoid, bob.Character.HumanoidRootPart
	local shown = look(world, client)
	succeed(world, people.owner, "playfilm Trailer Bob")
	expect(effectsOf(world).Has(bob, "FilmShow"), true, "the film")
	expect(root.Anchored, true, "whether Bob is held")
	local shield = bob.Character:FindFirstChildOfClass("ForceField")
	assert(shield and not shield.Visible, "Bob isn't protected, or everybody sees it")
	humanoid:TakeDamage(50)
	expect(humanoid.Health, 100, "Bob's health")
	world:run(0.5)
	expect(look(world, client).Chat, false, "the chat during the film")
	assert(cameraOf(world, client).Position.Y > 18, "the camera isn't where the film is")
	-- Three points around and around take three seconds.
	world:run(6)
	expect(effectsOf(world).Has(bob, "FilmShow"), false, "the film afterwards")
	expect(root.Anchored, false, "whether Bob is still held")
	assert(not bob.Character:FindFirstChildOfClass("ForceField"), "the force field was left behind")
	same(shown, look(world, client))
	humanoid:TakeDamage(10)
	expect(humanoid.Health, 90, "Bob's health afterwards")
	world:assertNoErrors()
end)

test("anybody can skip the film that they are shown, and only that", function()
	local world, people, clients = start({ bob = "touch" })
	local bob, client = people.bob, clients.bob
	save(world, people.owner, "Trailer", { Points = { point(0, 20, 0, 30), point(60, 20, 0) } })
	succeed(world, people.owner, "playfilm Trailer Bob")
	world:run(1)
	expect(ask(world, bob, { Do = "save", Name = "A", Film = film() }).Ok, false, "saving a film as a viewer")
	expect(ask(world, bob, { Do = "subject", UserId = OWNER }).Ok, false, "following somebody as a viewer")
	client:click(Vector2.new(400, 300))
	world:run(1)
	expect(effectsOf(world).Has(bob, "FilmShow"), false, "the film after a tap")
	expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is held")
	expect(ask(world, bob, { Do = "skip" }).Ok, false, "skipping without a film")

	-- A device that never answers is let go by the server.
	save(world, people.owner, "Short")
	client:sleep()
	succeed(world, people.owner, "playfilm Short Bob")
	world:run(12)
	expect(effectsOf(world).Has(bob, "FilmShow"), false, "the film on a device that sleeps")
	expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is held")
	world:assertNoErrors()
end)

test(
	"a film ends well when its viewer dies, leaves or is stopped, and an older one doesn't end the next",
	function()
		local world, people = start()
		local bob = people.bob
		local Effects = effectsOf(world)
		save(world, people.owner, "Long", { Points = { point(0, 20, 0, 30), point(60, 20, 0) } })
		save(world, people.owner, "Short")
		succeed(world, people.owner, "playfilm Short Bob")
		world:run(1)
		succeed(world, people.owner, "playfilm Long Bob")
		world:run(12)
		expect(Effects.Has(bob, "FilmShow"), true, "the second film")
		world:await(function()
			bob:LoadCharacterAsync()
		end)
		world:run(1)
		expect(bob.Character.HumanoidRootPart.Anchored, true, "whether Bob is held after a respawn")
		succeed(world, people.owner, "stopfilm Bob")
		expect(bob.Character.HumanoidRootPart.Anchored, false, "whether Bob is held after stopfilm")
		assert(not bob.Character:FindFirstChildOfClass("ForceField"), "the force field was left behind")
		refuse(world, people.owner, "stopfilm Bob", "None of them")
		succeed(world, people.owner, "playfilm Long Bob")
		world:removePlayer(bob)
		world:run(60)
		world:assertNoErrors()
	end
)

test("films can't be forced on staff above, and long ones on nobody", function()
	local world, people = start()
	local admin = world:addPlayer({ Name = "Ada", UserId = ADMIN })
	local mod = world:addPlayer({ Name = "Mia", UserId = MOD })
	world:run(0.5)
	succeed(world, people.owner, "setrole Ada admin")
	succeed(world, people.owner, "setrole Mia moderator")
	save(world, people.owner, "Trailer")
	save(
		world,
		people.owner,
		"Endless",
		{ Points = { point(0, 20, 0, 60), point(1, 20, 0, 60), point(60, 20, 0, 60), point(90, 20, 0) } }
	)
	refuse(world, mod, "playfilm Trailer Bob", "There is no command")
	refuse(world, admin, "playfilm Trailer Olga", "is not below your role")
	refuse(world, people.owner, "playfilm Endless Bob", "at most 120")
	refuse(world, people.owner, "playfilm Trailer Bob Ada", "doesn't follow anybody")
	world:assertNoErrors()
end)

test("a camera never follows somebody who hides, and lets go of whoever does", function()
	local world, people = start()
	Instances.record(world.game.Workspace).props.StreamingEnabled = true
	local helper = world:addPlayer({ Name = "Hana", UserId = HELPER })
	world:run(0.5)
	succeed(world, people.owner, "setrole Hana helper")
	succeed(world, helper, "film")
	assert(ask(world, helper, { Do = "subject", UserId = OWNER }).Ok, "following the owner was refused")
	local focuses = Instances.record(helper).focuses
	expect(focuses[1], people.owner.Character.HumanoidRootPart, "what is loaded for the helper")
	local from = #world.traffic + 1
	succeed(world, people.owner, "invisible me")
	expect(#focuses, 0, "areas that are loaded once the owner hides")
	assert(Servers.wasTold({ world = world }, helper, "Subject", from), "the device wasn't told")
	refuse(world, helper, "view Olga", "")
	expect(ask(world, helper, { Do = "subject", UserId = OWNER }).Ok, false, "following somebody who hides")
	expect(#focuses, 0, "areas that are loaded after asking again")

	-- Without hiding, everything that was loaded goes with the film.
	succeed(world, helper, "film")
	assert(ask(world, helper, { Do = "subject", UserId = BOB }).Ok, "following Bob was refused")
	expect(#focuses, 1, "areas that are loaded for Bob")
	succeed(world, helper, "unfilm")
	expect(#focuses, 0, "areas that are loaded afterwards")
	world:assertNoErrors()
end)

test("a film goes along with somebody, and the others see their own", function()
	local world, people, clients = start({ bob = "desktop" })
	save(
		world,
		people.owner,
		"Hero",
		{ Along = true, Aim = true, Points = { point(0, 5, 20, 3), point(20, 5, 0) } }
	)
	succeed(world, people.owner, "playfilm Hero Bob")
	world:run(0.5)
	local bob = people.bob.Character.HumanoidRootPart.Position
	local frame = cameraOf(world, clients.bob)
	local away = (frame.Position - bob).Magnitude
	assert(away > 15 and away < 30, `the camera is {away} studs from Bob`)
	assert(frame.LookVector:Dot((bob - frame.Position).Unit) > 0.98, "the camera doesn't look at Bob")
	succeed(world, people.owner, "stopfilm Bob")
	succeed(world, people.owner, "playfilm Hero Bob Olga")
	world:run(0.5)
	local olga = people.owner.Character.HumanoidRootPart.Position
	assert((cameraOf(world, clients.bob).Position - olga).Magnitude < 30, "the camera isn't around Olga")
	world:removePlayer(people.owner)
	world:run(0.5)
	expect(effectsOf(world).Has(people.bob, "FilmShow"), false, "the film once Olga has left")
	world:assertNoErrors()
end)

test("one thing at a time has the camera", function()
	local world, people = start()
	local Effects = effectsOf(world)
	local lines = { Film = "film", Freecam = "freecam", View = "view Bob", Photo = "photo" }
	for _ = 1, 2 do
		for name, line in lines do
			succeed(world, people.owner, line)
			for other in lines do
				expect(Effects.Has(people.owner, other), other == name, `{other} after "{line}"`)
			end
			expect(
				people.owner.Character.HumanoidRootPart.Anchored,
				name == "Photo",
				`whether Olga is held after "{line}"`
			)
		end
	end
	world:assertNoErrors()
end)

test("a phone, held either way, and a gamepad can do all of it", function()
	for _, kind in
		{
			{ "touch", Vector2.new(390, 844) },
			{ "touch", Vector2.new(844, 390) },
			{ "gamepad", Vector2.new(1280, 720) },
		}
	do
		local world, people, clients = start({ platform = kind[1], viewport = kind[2] })
		local client = clients.owner
		succeed(world, people.owner, "film")
		world:run(1)
		local layer = screen(client, "KeystoneFilm")
		local function press(name)
			local button
			for _, item in layer:GetDescendants() do
				local isIt = item.Name == name or item:IsA("TextLabel") and item.Text == name
				if not button and isIt and item:IsA("GuiObject") and client:isVisible(item) then
					button = if item:IsA("TextLabel")
						then item:FindFirstAncestorWhichIsA("GuiButton")
						else item
				end
			end
			assert(button, `there is no {name}`)
			button = if button:IsA("GuiButton")
				then button
				else button:FindFirstChildWhichIsA("GuiButton", true)
			assert(client:isVisible(button), `{name} can't be seen at {kind[2]}`)
			assert(
				math.min(button.AbsoluteSize.X, button.AbsoluteSize.Y) >= 44,
				`{name} is only {button.AbsoluteSize} large`
			)
			client:click(button)
			world:run(0.6)
		end
		if kind[1] == "gamepad" then
			client:tapKey(Key.ButtonX)
			world:run(0.3)
			client:tapKey(Key.ButtonY)
			world:run(0.3)
			client:run(function()
				local selected = world.game:GetService("GuiService").SelectedObject
				assert(selected and selected:IsDescendantOf(layer), "Y doesn't pick up the card")
			end)
			client:tapKey(Key.ButtonB)
			world:run(0.3)
			client:run(function()
				expect(world.game:GetService("GuiService").SelectedObject, nil, "what is selected after B")
			end)
			client:tapKey(Key.ButtonX)
			world:run(0.3)
			assert(layer:FindFirstChild("Point2", true), "X sets no points")
		else
			for _, page in
				{ "Zoom and tilt", "Ready-made moves", "Follow somebody", "How it plays", "Saved films" }
			do
				press(page)
				local card = layer:FindFirstChild("Card", true)
				local top, bottom = card.AbsolutePosition.Y, card.AbsolutePosition.Y + card.AbsoluteSize.Y
				assert(
					top >= -60 and bottom <= kind[2].Y,
					`"{page}" goes from {top} to {bottom} at {kind[2]}`
				)
			end
			press("Ready-made moves")
			press("Orbit")
			assert(layer:FindFirstChild("Point8", true), "the orbit has no points")
			local shown = look(world, client)
			press("Play the film")
			expect(look(world, client).Chat, false, "the chat while it plays")
			world:run(3)
			expect(look(world, client).Chat, false, "the chat after a few seconds")
			client:click(Vector2.new(200, 300))
			world:run(1)
			same(shown, look(world, client))
		end
		world:assertNoErrors()
	end
end)

Harness.finish()
