--[[
	Client/Shake and Services/ScreenShake: how much, how far away and when the screen shakes, that everything together stays
	below a ceiling, that nobody else ever finds a shaken camera, and that nothing is left over. How it feels has to be seen
	in Studio.
]]

local Harness = require("./Harness")
local ShakeWatch = require("./ShakeWatch")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, succeed, refuse = ShowWorld.expect, ShowWorld.put, ShowWorld.succeed, ShowWorld.refuse

--- What nothing goes beyond, however much shakes, in degrees, studs and degrees per second.
local MOST_TURN, MOST_SHIFT, FASTEST = 2, 0.4, 45
local EYE = CFrame.new(0, 10, 60)

local function start(options)
	options = options or {}
	options.cooldowns = { "nuke", "tornado", "meteors", "volcano", "smite" }
	local world, people = ShowWorld.start(options)
	local client = world:bootClient(people.bob)
	world:run(1)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = EYE
	end)
	return world, people, client, ShakeWatch.start(world, client)
end

local function get(client, world, path)
	local module = Harness.folderOf and Harness.folderOf(world) or world.game.ReplicatedStorage.Keystone
	module = module.Client
	for name in string.gmatch(path, "[^/]+") do
		module = module[name]
	end
	return client:require(module)
end

local function look(world, client)
	return client:run(function()
		return world.game.Workspace.CurrentCamera.CFrame
	end)
end

local function hit(world, client, name, options)
	local Shake = get(client, world, "Shake")
	client:run(function()
		Shake.Hit(name, options)
	end)
end

--- What of this is still connected to something that runs in every frame.
local function bindings(client)
	local count = 0
	for _, binding in client.side.renderBindings or {} do
		if string.find(binding.name, "Shake") then
			count += 1
		end
	end
	return count
end

--- That the camera is exactly where it was, and nothing runs any more.
local function isOver(world, client, frame, what)
	expect(look(world, client), frame or EYE, `the camera {what}`)
	expect(bindings(client), 0, `the bindings {what}`)
	expect(get(client, world, "Shake/View").IsRunning(), false, `whether it still runs {what}`)
end

test("a blow pushes the view away from where it came from, and ends exactly where it began", function()
	local world, _, client, seen = start()
	isOver(world, client, nil, "before")
	-- In front, and then from the left.
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 50) })
	world:run(0.09)
	local first = seen.List[#seen.List]
	assert(first.Pitch > 0.2, `it looks up by {first.Pitch} degrees`)
	assert(first.Offset.Z > 0.01, `it is pushed back by {first.Offset.Z} studs`)
	expect(bindings(client), 1, "the bindings meanwhile")
	world:run(1)
	isOver(world, client, nil, "afterwards")
	hit(world, client, "Rocket", { Place = Vector3.new(-10, 10, 60) })
	world:run(0.09)
	local second = seen.List[#seen.List]
	assert(second.Yaw < -0.2, `it turns by {second.Yaw} degrees, which isn't to the right`)
	assert(second.Offset.X > 0.01, `it is pushed to the right by {second.Offset.X} studs`)
	world:run(1)
	isOver(world, client, nil, "in the end")
	world:assertNoErrors()
end)

test("it begins without a jump, and nobody outside of a picture finds the camera shaken", function()
	local world, _, client, seen = start()
	local found = {}
	client:run(function()
		local RunService = world.game:GetService("RunService")
		local camera = world.game.Workspace.CurrentCamera
		local function check(name)
			return function()
				if camera.CFrame ~= EYE then
					found[name] = true
				end
			end
		end
		for name, priority in { first = 0, camera = 200, last = 2000 } do
			RunService:BindToRenderStep(`Check{name}`, priority, check(name))
		end
		-- PreAnimation is where it is put back.
		for _, name in
			{ "PreRender", "RenderStepped", "Stepped", "PreSimulation", "PostSimulation", "Heartbeat" }
		do
			RunService[name]:Connect(check(name))
		end
	end)
	-- Connected again each time, before and after what checks.
	for _ = 1, 3 do
		hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 50) })
		world:run(1)
	end
	assert(seen.Turn > 0.5, `it only turns by {seen.Turn} degrees`)
	expect(next(found), nil, "who found a shaken camera")
	local last = 0
	for index = 1, 3 do
		local jump = seen.List[index].Turn - last
		assert(jump < 0.75, `it jumps by {jump} degrees in one picture`)
		last = seen.List[index].Turn
	end
	world:assertNoErrors()
end)

test("it gets weaker with the distance, and comes with the sound", function()
	local world, _, client, seen = start()
	local before = math.huge
	for _, away in { 10, 40, 80, 120 } do
		seen.Reset()
		hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 60 - away) })
		world:run(1)
		assert(seen.Turn < 0.75 * before, `{away} studs away it turns by {seen.Turn}, closer by {before}`)
		before = seen.Turn
	end
	assert(before > 0, "it isn't felt at 120 studs")
	seen.Reset()
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, -100) })
	world:run(1)
	expect(seen.Turn, 0, "the turn out of reach")
	expect(bindings(client), 0, "the bindings out of reach")

	-- The nuke is still to be felt at 700 studs, a second later.
	seen.Reset()
	hit(world, client, "Nuke", { Place = Vector3.new(0, 10, -640) })
	world:run(0.95)
	expect(seen.Turn, 0, "the turn before it can be here")
	world:run(1)
	assert(seen.Turn > 0.3, `then it turns by {seen.Turn}`)
	world:assertNoErrors()
end)

test("whatever shakes at once, it stays below the ceiling, and doesn't stay strong", function()
	local world, _, client, seen = start()
	local Shake, Scope = get(client, world, "Shake"), get(client, world, "Core/Scope")
	local rumbles
	local scope = client:run(function()
		local scope = Scope.new()
		rumbles = { Shake.Rumble(scope, "Roll"), Shake.Rumble(scope, "Buffet"), Shake.Rumble(scope, "Roll") }
		return scope
	end)
	local early, late = 0, 0
	for frame = 1, 60 * 8 do
		client:run(function()
			for _, set in rumbles do
				set(1)
			end
			if frame % 6 == 0 then
				for _ = 1, 20 do
					Shake.Hit("Rocket", { Place = Vector3.new(0, 10, 55) })
					Shake.Hit("Giant", { Place = Vector3.new(3, 0, 50) })
				end
			end
		end)
		world:step(1 / 60)
		local turn = seen.List[#seen.List].Turn
		if frame < 90 then
			early = math.max(early, turn)
		elseif frame > 60 * 5 then
			late = math.max(late, turn)
		end
	end
	assert(seen.Turn <= MOST_TURN + 0.01, `it turns by {seen.Turn} degrees`)
	assert(seen.Shift <= MOST_SHIFT + 0.01, `it is shifted by {seen.Shift} studs`)
	assert(seen.Fastest <= FASTEST * 1.02, `it turns by {seen.Fastest} degrees per second`)
	assert(early > 1, `it only turns by {early} at first`)
	assert(late < 0.6 * early, `it still turns by {late} after five seconds, and by {early} at first`)
	client:run(function()
		scope:Destroy()
	end)
	world:run(3.5)
	isOver(world, client, nil, "after all of it")
	world:assertNoErrors()
end)

test("what goes on follows gently, fades when its show ends, and can't be left behind", function()
	local world, _, client, seen = start()
	local Shake, Scope = get(client, world, "Shake"), get(client, world, "Core/Scope")
	local function begin()
		return client:run(function()
			local scope = Scope.new()
			return scope, Shake.Rumble(scope, "Roll")
		end)
	end
	local scope, set = begin()
	client:run(function()
		set(0)
	end)
	world:run(0.1)
	expect(bindings(client), 0, "the bindings while it is 0")
	for _ = 1, 60 do
		client:run(function()
			set(0.6)
		end)
		world:step(1 / 60)
	end
	assert(seen.Turn > 0.2, `it turns by {seen.Turn}`)
	assert(seen.Fastest < 20, `it turns by {seen.Fastest} degrees per second`)
	client:run(function()
		scope:Destroy()
		set(1)
	end)
	world:run(0.6)
	isOver(world, client, nil, "after its scope")
	-- One that nobody sets any more, though its scope goes on.
	local _, forgotten = begin()
	client:run(function()
		forgotten(0.6)
	end)
	world:run(0.3)
	expect(bindings(client), 1, "the bindings of the second")
	world:run(1.2)
	isOver(world, client, nil, "after one that was forgotten")
	-- A blow that is still on its way, or here, when its show is stopped.
	for _, away in { 30, 400 } do
		local owner = begin()
		hit(world, client, "Nuke", { Place = Vector3.new(0, 10, 60 - away), Owner = owner })
		world:run(0.15)
		seen.Reset()
		client:run(function()
			owner:Destroy()
		end)
		world:run(0.4)
		isOver(world, client, nil, `after a stop {away} studs away`)
	end
	world:run(1)
	expect(seen.Turn, 0, "the turn of what was on its way")
	world:assertNoErrors()
end)

test("a game script that moves or replaces the camera in the middle of it keeps its place", function()
	local world, _, client, seen = start()
	local Workspace = world.game.Workspace
	-- Moved by whoever sets it, in every frame and right before the picture as well.
	local RunService = client:run(function()
		return world.game:GetService("RunService")
	end)
	local x = 0
	local moving = client:run(function()
		return RunService.PreRender:Connect(function()
			x += 0.5
			Workspace.CurrentCamera.CFrame = EYE + Vector3.new(x, 0, 0)
		end)
	end)
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 50) })
	world:run(1)
	assert(seen.Turn > 0.3, `it turns by {seen.Turn} while the camera moves`)
	client:run(function()
		moving:Disconnect()
	end)
	isOver(world, client, EYE + Vector3.new(x, 0, 0), "after a ride")

	-- By a script that adds to what it finds.
	client:run(function()
		Workspace.CurrentCamera.CFrame = EYE
		moving = RunService.PreRender:Connect(function()
			Workspace.CurrentCamera.CFrame *= CFrame.new(0.1, 0, 0)
		end)
	end)
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 50) })
	world:run(1)
	client:run(function()
		moving:Disconnect()
	end)
	local at = look(world, client)
	expect(at.Rotation, EYE.Rotation, "how the camera is turned after many small steps")
	assert(math.abs(at.Position.Y - 10) < 1e-3, `it is {at.Position.Y} high`)

	-- Between the picture and the next step, once with the shaking in it and once without.
	local View = get(client, world, "Shake/View")
	for _, isRelative in { true, false } do
		local wanted = EYE * CFrame.new(0, 0, -5)
		client:run(function()
			local camera = Workspace.CurrentCamera
			camera.CFrame = EYE
			local shaking = true
			View.Start(function()
				return if shaking
					then { Turn = Vector3.new(1.5, 0.5, 0), Shift = Vector3.new(0, 0.2, 0) }
					else { Turn = Vector3.zero, Shift = Vector3.zero }
			end)
			RunService.PreRender:Once(function()
				client:env().task.defer(function()
					client:env().task.defer(function()
						assert(camera.CFrame ~= EYE, "the camera isn't shaken")
						camera.CFrame = if isRelative then camera.CFrame * CFrame.new(0, 0, -5) else wanted
						shaking = false
					end)
				end)
			end)
		end)
		world:step(1 / 60)
		client:run(View.Stop)
		local got = look(world, client)
		assert(
			(got.Position - wanted.Position).Magnitude < 0.2
				and (got.LookVector - wanted.LookVector).Magnitude < 1e-3,
			`the camera is at {got}, not at {wanted}`
		)
	end

	-- Another camera.
	client:run(function()
		Workspace.CurrentCamera.CFrame = EYE
	end)
	hit(world, client, "Giant", { Place = Vector3.new(0, 10, 30) })
	world:run(0.3)
	local old, new = client:run(function()
		local before = Workspace.CurrentCamera
		local after = client:env().Instance.new("Camera")
		after.CameraType = Enum.CameraType.Scriptable
		after.CFrame = EYE
		after.Parent = Workspace
		Workspace.CurrentCamera = after
		return before, after
	end)
	world:run(4)
	client:run(function()
		expect(old.CFrame, EYE, "the old camera")
		expect(new.CFrame, EYE, "the new camera")
	end)
	expect(bindings(client), 0, "the bindings after another camera")
	-- And one that is gone.
	hit(world, client, "Giant", { Place = Vector3.new(0, 10, 30) })
	world:run(0.2)
	client:run(function()
		new:Destroy()
	end)
	world:run(4)
	expect(bindings(client), 0, "the bindings after a camera that is gone")
	world:assertNoErrors()
end)

test("aiming stays right while it shakes", function()
	local world, _, client, seen = start()
	local wanted = client:run(function()
		return world.game.Workspace.CurrentCamera:ViewportPointToRay(200, 100).Direction
	end)
	hit(world, client, "Giant", { Place = Vector3.new(0, 10, 50) })
	local worst = 0
	for _ = 1, 60 do
		world:step(1 / 60)
		client:run(function()
			local way = world.game.Workspace.CurrentCamera:ViewportPointToRay(200, 100).Direction
			worst = math.max(worst, (way - wanted).Magnitude)
		end)
	end
	assert(seen.Turn > 0.5, `it turns by {seen.Turn}`)
	expect(worst, 0, "how far a click goes astray")
	world:assertNoErrors()
end)

test("reduced motion, VR, freecam and the setting keep the screen still, also in the middle of it", function()
	local world, people, client, seen = start()
	local Motion = get(client, world, "Theme/Motion")
	local cases = {
		{
			"reduced motion",
			function(isOn)
				client:set(world:service("GuiService"), "ReducedMotionEnabled", isOn)
				world:run(0.05)
				expect(Motion.Reduced:get(), isOn, "less motion")
			end,
		},
		{
			"VR",
			function(isOn)
				client.side.hasHeadset = isOn
			end,
		},
		{
			"the setting",
			function(isOn)
				succeed(world, people.bob, if isOn then "screenshake off" else "screenshake normal")
				world:run(0.2)
			end,
		},
	}
	for _, case in cases do
		local name, set = case[1], case[2]
		hit(world, client, "Giant", { Place = Vector3.new(0, 10, 50) })
		world:run(0.2)
		assert(seen.Turn > 0.3, `before {name} it turns by {seen.Turn}`)
		set(true)
		world:run(0.1)
		isOver(world, client, nil, `with {name}`)
		seen.Reset()
		hit(world, client, "Giant", { Place = Vector3.new(0, 10, 50) })
		world:run(0.5)
		expect(seen.Turn, 0, `the turn with {name}`)
		set(false)
		world:run(0.1)
		expect(seen.Turn, 0, `the turn right after {name}`)
		hit(world, client, "Giant", { Place = Vector3.new(0, 10, 50) })
		world:run(4)
		assert(seen.Turn > 0.3, `after {name} it turns by {seen.Turn}`)
		seen.Reset()
	end
	world:assertNoErrors()
end)

test("the free camera is never shaken", function()
	local world, people = ShowWorld.start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local seen = ShakeWatch.start(world, client)
	succeed(world, people.owner, "freecam")
	world:run(0.5)
	seen.Reset()
	hit(world, client, "Giant")
	world:run(0.5)
	expect(seen.Turn, 0, "the turn with freecam")
	expect(bindings(client), 0, "the bindings with freecam")
	world:assertNoErrors()
end)

test("everyone can turn it down, which is remembered, and the experience can cap it", function()
	local world, people, client, seen = start()
	local function strength()
		seen.Reset()
		hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 50) })
		world:run(1)
		return seen.Turn
	end
	local full = strength()
	succeed(world, people.bob, "shake low", "Screen shake is low for you.")
	world:run(0.2)
	local low = strength()
	assert(low > 0.3 * full and low < 0.6 * full, `low is {low}, normal is {full}`)
	succeed(world, people.bob, "screenshake off", "doesn't shake any more")
	world:run(0.2)
	expect(strength(), 0, "how much it shakes when it is off")

	-- Once the server has it from the last visit.
	local id = people.bob.UserId
	world:run(12)
	world:removePlayer(people.bob)
	world:run(1)
	local back = world:addPlayer({ Name = "Bob", UserId = id })
	world:run(2)
	local ScreenShake = world:require(world.game.ServerScriptService.Keystone.Server.Services.ScreenShake)
	expect(ScreenShake.Describe(back).Scale, 0, "how much it shakes on the next visit")
	world:assertNoErrors()

	-- Low at most, for somebody who wants it as it is.
	for most, expected in { low = 0.45, off = 0 } do
		local other, those = start({
			configure = function(config)
				config.Interface.ScreenShake = most
			end,
		})
		local module = other:require(other.game.ServerScriptService.Keystone.Server.Services.ScreenShake)
		expect(module.Describe(those.bob).Scale, expected, `how much it shakes with {most} at most`)
		if most == "low" then
			succeed(other, those.bob, "screenshake normal", "the most that this experience allows")
			other:run(0.2)
			expect(module.Describe(those.bob).Scale, 0.45, "how much it shakes for who wants more")
		else
			refuse(other, those.bob, "screenshake low", "")
		end
		other:shutdown()
	end
end)

test("the owner can change how much there is at most while people play", function()
	local world, people, client, seen = start()
	local Session = get(client, world, "Stores/Session")
	local Settings = world:require(world.game.ServerScriptService.Keystone.Server.Settings)
	local Document = world:require(world.game.ServerScriptService.Keystone.Server.Settings.Document)
	local function allow(most)
		world:run(1)
		local document = Document.new()
		document.All = { ["Interface.ScreenShake"] = { V = most, R = 1, At = 0, By = 1 } }
		Settings.Use(document)
		world:run(1)
		return Session.Catalog:get().Interface.Shake.Scale
	end
	hit(world, client, "Giant", { Place = Vector3.new(0, 10, 50) })
	world:run(0.2)
	assert(seen.Turn > 0.3, `it only turns by {seen.Turn} before`)
	expect(allow("off"), 0, "how much it shakes once it is off for all")
	isOver(world, client, nil, "once it is off for all")
	refuse(world, people.bob, "screenshake normal", "")
	expect(allow("low"), 0.45, "how much it shakes when it is low for all")
	expect(allow("normal"), 1, "how much it shakes when all of it is back")
	world:assertNoErrors()
end)

test("explode is felt by whoever is near, once and not more for many", function()
	local world, people, client, seen = start()
	put(people.mod, 0, 45)
	put(people.admin, 3, 45)
	put(people.other, -3, 45)
	succeed(world, people.owner, "explode mod")
	world:run(1.5)
	local one = seen.Turn
	assert(one > 0.3 and one <= MOST_TURN, `one turns it by {one}`)
	seen.Reset()
	world:run(1)
	succeed(world, people.owner, "explode admin,other")
	world:run(1.5)
	assert(seen.Turn <= MOST_TURN and seen.Turn > 0.8 * one, `two turn it by {seen.Turn}, one by {one}`)
	local pushes = 0
	for _, entry in world.traffic do
		if
			entry.direction == "client"
			and entry.player == people.bob.Name
			and entry.arguments[1] == "shake"
		then
			pushes += 1
		end
	end
	expect(pushes, 2, "the messages about it")
	isOver(world, client, nil, "afterwards")
	world:assertNoErrors()
end)

test("of many explosions at once the last one is felt as well, if that is the one nearby", function()
	local world, people, client, seen = start({ floor = 9000 })
	put(people.owner, 0, 4000)
	for index, name in { "admin", "other", "mod", "bob" } do
		put(people[name], -1500 - 40 * index, 0)
	end
	for index = 1, 20 do
		local one = world:addPlayer({ Name = `Guest{index}`, UserId = 500 + index })
		world:run(0.1)
		put(one, if index == 20 then 0 else 1500 + 40 * index, if index == 20 then 45 else 0)
	end
	world:run(0.5)
	seen.Reset()
	succeed(world, people.owner, "explode others")
	world:run(1.5)
	assert(seen.Turn > 0.3, `it only turns by {seen.Turn} beside an explosion`)
	isOver(world, client, nil, "afterwards")
	world:assertNoErrors()
end)

test("a message that makes no sense shakes nothing", function()
	local world, _, client, seen = start()
	local Shake = get(client, world, "Shake")
	client:run(function()
		for _, message in
			{
				"Rocket",
				{},
				{ Name = "Nothing", Places = { Vector3.zero } },
				{ Name = "Rocket", Places = 5 },
				{ Name = "Rocket", Places = { "here", 7 }, At = 0 },
				{ Name = "Rocket", Places = { Vector3.new(0 / 0, 0, 0) }, At = 0 / 0 },
				{ Name = "Rocket", Places = { Vector3.new(math.huge, 0, 0) }, At = math.huge },
			}
		do
			Shake.Receive(message)
		end
	end)
	world:run(1)
	expect(seen.Turn, 0, "the turn")
	isOver(world, client, nil, "afterwards")
	world:assertNoErrors()
end)

test("strong blows let a phone or gamepad vibrate, rarely and only with the shaking", function()
	local world, people, client = start()
	for _ = 1, 5 do
		hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 52) })
	end
	world:run(0.2)
	expect(#world.vibrations, 1, "the vibrations of five rockets")
	assert(world.vibrations[1].Most <= 0.5, `it is as strong as {world.vibrations[1].Most}`)
	world:run(1.5)
	expect(
		client:run(function()
			return world.game.Workspace:FindFirstChildOfClass("HapticEffect", true)
		end),
		nil,
		"what is left of it"
	)
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, -40) })
	hit(world, client, "FreezeShot")
	world:run(1)
	expect(#world.vibrations, 1, "the vibrations of what is weak")
	succeed(world, people.bob, "screenshake off")
	world:run(0.2)
	hit(world, client, "Rocket", { Place = Vector3.new(0, 10, 52) })
	world:run(1)
	expect(#world.vibrations, 1, "the vibrations when it is off")
	world:assertNoErrors()
end)

test("whoever is thrown feels the ground, and nobody a jump", function()
	local world, people, client, seen = start()
	local character = people.bob.Character
	local EffectRunner = get(client, world, "EffectRunner")
	local function fall(speed, isThrown)
		seen.Reset()
		client:run(function()
			local name = EffectRunner.GetAttribute("Blast")
			if isThrown then
				people.bob:SetAttribute(name, true)
				people.bob:SetAttribute(name, nil)
			end
		end)
		character:PivotTo(CFrame.new(0, 60, 0))
		character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(0, -speed, 0)
		world:run(0.2)
		character:PivotTo(CFrame.new(0, 3, 0))
		character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.zero
		world:run(1.5)
		return seen.Turn
	end
	expect(fall(100, false), 0, "the turn after a jump")
	expect(fall(45, true), 0, "the turn after a soft landing")
	local hard, harder = fall(70, true), fall(150, true)
	assert(hard > 0.05 and harder > hard, `a landing turns it by {hard}, a harder one by {harder}`)
	isOver(world, client, nil, "afterwards")

	-- A push that doesn't lift them. Seconds later they jump from somewhere high.
	seen.Reset()
	local function push()
		client:run(function()
			local name = EffectRunner.GetAttribute("Blast")
			people.bob:SetAttribute(name, true)
			people.bob:SetAttribute(name, nil)
		end)
	end
	push()
	world:run(2)
	expect(fall(100, false), 0, "the turn after a jump of their own")
	-- Somebody in a car is carried by that, however fast it is when they get out.
	local seat = ShowWorld.create(world, "Seat", {
		Size = Vector3.new(4, 1, 4),
		Position = Vector3.new(0, 80, 0),
		Anchored = true,
		Parent = world.game.Workspace,
	})
	character:PivotTo(CFrame.new(0, 82, 0))
	seat:Sit(character.Humanoid)
	push()
	world:run(0.3)
	character.Humanoid.Sit = false
	expect(fall(100, false), 0, "the turn after leaving a car")
	world:assertNoErrors()
end)

test("a server full of blasts with hidden names shakes everyone, and says nothing about it", function()
	local world, people = ShowWorld.start({ hidden = true, cooldowns = { "smite" } })
	local client = world:bootClient(people.bob)
	world:run(4)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = EYE
	end)
	local seen = ShakeWatch.start(world, client)
	put(people.mod, 0, 45)
	succeed(world, people.owner, "explode mod")
	world:run(1.5)
	assert(seen.Turn > 0.3, `it turns by {seen.Turn} for somebody without a role`)
	world:assertNoErrors()
end)

Harness.finish()
