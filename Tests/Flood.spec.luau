--[[
	Features/Flood/Server/Commands, Services/Surge/Water and Features/Flood/Client/Effects/Flood. The harness has no
	physics and draws nothing, so these check who is told what and when, what the water does to people, clones and bots,
	that swimming leaves a humanoid as it was, that devices stay within their limits, and that nothing is left over.
	What it looks like, and how swimming feels, has to be seen in Studio.
]]

local Harness = require("./Harness")
local ShakeWatch = require("./ShakeWatch")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told
local health = ShowWorld.health

local EFFECT, BASE = "Flood", "KeystoneFlood"

local function start(options)
	options = options or {}
	options.cooldowns = { "flood" }
	return ShowWorld.start(options)
end

local function timelineOf(world)
	return world:require(world.root.proxy.Shared.Surge.FloodTimeline)
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts one and returns what devices were told.
local function flood(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

--- Runs until so many seconds after its beginning.
local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

--- Runs for some seconds and keeps people where they are.
local function stay(world, players, seconds)
	local at = {}
	for _, player in players do
		at[player] = player.Character:GetPivot()
	end
	for _ = 1, seconds * 10 do
		world:run(0.1)
		for player, frame in at do
			if player.Character then
				player.Character:PivotTo(frame)
			end
		end
	end
end

--- Seconds at which the wave is at a place in the world.
local function arrival(world, params, place)
	local Timeline = timelineOf(world)
	local at = Timeline.frame(params):PointToObjectSpace(place)
	for t = 0, 60, 0.05 do
		if Timeline.since(params, at.X, at.Z, t) > 0 then
			return t
		end
	end
	error("the wave never gets there")
end

test("flood tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(
		world,
		people.owner,
		"flood",
		"A wave gets here in 14 seconds and the water rises 18 studs. It hurts people who rank below you."
	)
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local first
	for name, player in people do
		local updates = told(world, player, EFFECT)
		expect(#updates, 1, `the number of messages to {name}`)
		local params = updates[1].Params
		first = first or params
		for _, key in { "Seed", "At", "Height", "Seconds", "Heading", "Reach", "Position" } do
			expect(params[key], first[key], key)
		end
	end
	expect(first.Height, 18, "the height")
	expect(first.Seconds, 30, "the seconds")
	world:run(100)
	refuse(world, people.owner, "stopflood", "There is no flood to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test("the water comes once, rises to its height, stands, and is gone, within two minutes", function()
	local world = start()
	local Timeline = timelineOf(world)
	for _, height in { 6, 18, 60 } do
		for seed = 1, 8 do
			local plan = {
				Position = Vector3.zero,
				Heading = seed,
				Height = height,
				Seconds = 60,
				Reach = 450 + 60 * seed,
				Seed = seed,
			}
			local high, ebb, gone, over = Timeline.times(plan)
			assert(over < 128, `it takes {over} seconds`)
			assert(Timeline.speed(plan) <= 120, "nobody could see the wave come")
			for _, x in { -400, 0, 400 } do
				local before, highest = -math.huge, 0
				for t = 0, over, 0.25 do
					local since = Timeline.since(plan, x, 30, t)
					local level = if since < 0 then -math.huge else Timeline.level(plan, since, t)
					assert(level == level, "a level is no number")
					if t < high then
						assert(level >= before - 0.01, `the water falls at {t} while it rises`)
					end
					before = level
					highest = math.max(highest, level)
					assert(math.abs(Timeline.current(plan, since, t)) < 40, "nobody could swim against that")
				end
				assert(math.abs(highest - height) < 0.01, `it rises {highest} instead of {height}`)
				assert(before < 0, "there is still water when it is over")
				local standing = Timeline.level(plan, Timeline.since(plan, x, 30, ebb), ebb)
				assert(math.abs(standing - height) < 0.01, `it is {standing} high right before it runs off`)
				assert(Timeline.level(plan, 50, gone) < 0, "it isn't gone in time")
			end
			local swells = Timeline.swells(plan)
			for step = 1, 200 do
				local y, dx, dz = Timeline.wave(swells, step * 7, step * 3, step, 4)
				assert(math.abs(y) < 1.6, `a wave is {y} high`)
				-- The slopes are those of the height.
				local further = Timeline.wave(swells, step * 7 + 0.01, step * 3, step, 4)
				local aside = Timeline.wave(swells, step * 7, step * 3 + 0.01, step, 4)
				assert(math.abs((further - y) / 0.01 - dx) < 0.01, "the slope along the way is wrong")
				assert(math.abs((aside - y) / 0.01 - dz) < 0.01, "the slope to the side is wrong")
			end
		end
	end
	world:shutdown()
end)

test("the wave comes at whoever runs it from ahead, and begins behind everybody", function()
	local world, people = start({ floor = 2000 })
	put(people.bob, 0, -700)
	local params = flood(world, people, "flood")
	local Timeline = timelineOf(world)
	local frame = Timeline.frame(params)
	-- They look north, and it runs south.
	assert(frame.XVector.Z > 0.9, `it runs towards {frame.XVector}`)
	for name, player in people do
		local place = player.Character.HumanoidRootPart.Position
		assert(arrival(world, params, place) > Timeline.WARN, `it begins on top of {name}`)
	end
	world:shutdown()
end)

test("the water stands on the ground of the map, not on the tower of whoever runs it", function()
	local world, people = start({
		build = function(world)
			ShowWorld.create(world, "Part", {
				Name = "Tower",
				Anchored = true,
				Size = Vector3.new(30, 100, 30),
				Position = Vector3.new(0, 50, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	put(people.owner, 0, 0, 100)
	local params = flood(world, people, "flood 20")
	assert(math.abs(params.Position.Y) < 0.1, `it stands at {params.Position.Y}`)
	world:shutdown()
end)

test("where there is no ground it is refused", function()
	local world, people = start({ floor = 60 })
	for _, player in people do
		put(player, 1500, 1500, 500)
	end
	refuse(world, people.owner, "flood", "There is no ground around you")
	expect(#told(world, people.owner, EFFECT), 0, "the number of floods")
	world:shutdown()
end)

test("wrong numbers, dead people, the chat and people without the permission are refused", function()
	local world, people = start()
	for _, line in
		{
			"flood 5",
			"flood 61",
			"flood nan",
			"flood inf",
			"flood -10",
			"flood 20 4",
			"flood 20 61",
			"flood 20 nan",
		}
	do
		local ok = ShowWorld.run(world, people.owner, line)
		assert(not ok, `"{line}" is accepted`)
	end
	refuse(world, people.bob, "flood", "")
	refuse(world, people.bob, "stopflood", "")
	world:chat(people.owner, ";flood 40")
	world:run(0.5)
	expect(#told(world, people.owner, EFFECT), 0, "the number of high floods from the chat")
	people.owner.Character.Humanoid.Health = 0
	refuse(world, people.owner, "flood", "living character")
	world:shutdown()
end)

test("there is one at a time, and a new one can begin while a stopped one still runs off", function()
	local world, people = start()
	refuse(world, people.owner, "stopflood", "There is no flood to stop.")
	flood(world, people, "flood")
	refuse(world, people.admin, "flood", "There is a flood already.")
	world:run(20)
	succeed(world, people.admin, "stopflood", "The water runs off.")
	refuse(world, people.admin, "stopflood", "There is no flood to stop.")
	-- Whoever joins right now is told that it ends.
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	assert(told(world, late, EFFECT)[1].Params.Ends, "somebody who joins sees one that doesn't end")
	succeed(world, people.owner, "flood 30")
	world:run(3)
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Params and updates[#updates].Params.Height, 30, "the height of the new one")
	assert(updates[#updates].Enabled, "the end of the old one stops the new one")
	succeed(world, people.owner, "stopflood")
	world:run(3)
	updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether it is still on")
	world:assertNoErrors()
	world:shutdown()
end)

test("a mistake in the middle of one ends it, and there can be a next one", function()
	local world, people = start()
	local Water = world:require(world.root.proxy.Server.Services.Surge.Water)
	local make = Water.new
	Water.new = function(...)
		local water = make(...)
		water.Step = function()
			error("a mistake")
		end
		return water
	end
	flood(world, people, "flood")
	world:run(0.5)
	Water.new = make
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether it is still on")
	assert(world.errors[1], "nobody hears about the mistake")
	world:clearErrors()
	refuse(world, people.owner, "stopflood", "There is no flood to stop.")
	succeed(world, people.owner, "flood")
	world:run(3)
	world:assertNoErrors()
	world:shutdown()
end)

test("with no nobody gets hurt, neither by the wave nor however long they stay under", function()
	local world, people = start()
	succeed(world, people.owner, "flood 18 30 no", "but nobody gets hurt.")
	local params = told(world, people.owner, EFFECT)[1].Params
	runTo(world, params, 16)
	stay(world, { people.bob, people.mod }, 40)
	expect(health(people.bob), 100, "his health")
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever ranks lower loses health after 15 seconds under water, and only there", function()
	local world, people = start()
	local params = flood(world, people, "flood 18 60 yes", people.admin)
	local arrives = arrival(world, params, people.bob.Character.HumanoidRootPart.Position)
	-- The moderator swims at the top.
	put(people.mod, 30, 0, 14)
	succeed(world, people.owner, "god bob")
	runTo(world, params, arrives + 1)
	stay(world, people, 13)
	for name, player in people do
		assert(health(player) > 99, `{name} is hurt after 13 seconds`)
	end
	stay(world, people, 6)
	assert(health(people.bob) > 99, "god mode doesn't protect")
	succeed(world, people.owner, "ungod bob")
	stay(world, people, 4)
	local left = health(people.bob)
	assert(left < 90 and left > 20, `his health is {left}`)
	expect(health(people.owner), 100, "the health of the owner")
	expect(health(people.admin), 100, "the health of who started it")
	expect(health(people.other), 100, "the health of an equal")
	expect(health(people.mod), 100, "the health of whoever is at the surface")
	-- A breath, and it takes as long as before.
	put(people.bob, 40, 0, 16)
	stay(world, people, 5)
	put(people.bob, 40, 0)
	local before = health(people.bob)
	stay(world, people, 10)
	assert(health(people.bob) >= before, "a breath doesn't help")
	world:assertNoErrors()
	world:shutdown()
end)

test("an owner who was demoted meanwhile drowns nobody", function()
	local world, people = start()
	succeed(world, people.owner, "setrole bob admin")
	local params = flood(world, people, "flood 18 60 yes", people.bob)
	succeed(world, people.owner, "removerole bob")
	runTo(world, params, 16)
	stay(world, { people.mod }, 25)
	expect(health(people.mod), 100, "the health of a moderator")
	world:shutdown()
end)

test("the anti-cheat allows swimming where the water is, and nothing more", function()
	local world, people = start()
	local Allowances = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Allowances)
	local function allowed(player)
		return Allowances.Get(player, world:env().os.clock())
	end
	local params = flood(world, people, "flood")
	local arrives = arrival(world, params, people.bob.Character.HumanoidRootPart.Position)
	put(people.mod, 30, 0, 80)
	runTo(world, params, arrives - 3)
	expect(allowed(people.bob).FreeAir, false, "whether he may fly before the wave is there")
	stay(world, { people.bob, people.mod }, 5)
	assert(allowed(people.bob).FreeAir and allowed(people.bob).Speed >= 30, "being swept away isn't allowed")
	expect(allowed(people.mod).FreeAir, false, "whether somebody far above the water may fly")
	stay(world, { people.bob, people.mod }, 25)
	assert(allowed(people.bob).FreeAir, "swimming isn't allowed")
	assert(
		allowed(people.bob).Speed <= 26,
		`{allowed(people.bob).Speed} studs per second are allowed in calm water`
	)
	assert(allowed(people.bob).Rise <= 40, `{allowed(people.bob).Rise} studs up are allowed`)
	succeed(world, people.owner, "stopflood")
	stay(world, { people.bob }, 6)
	expect(allowed(people.bob).FreeAir, false, "whether he may still fly after it")
	world:shutdown()
end)

test("whoever drifted off the map is put back when the water goes", function()
	for _, isStopped in { false, true } do
		local world, people = start({ floor = 500 })
		local params = flood(world, people, "flood 18 5")
		runTo(world, params, 20)
		local Timeline = timelineOf(world)
		local _, ebb, gone = Timeline.times(params)
		put(people.bob, 900, 0, 14)
		if isStopped then
			succeed(world, people.owner, "stopflood")
			for _ = 1, 30 do
				world:run(0.1)
				local root = people.bob.Character.HumanoidRootPart
				if root.Position.X > 800 then
					people.bob.Character:PivotTo(root.CFrame - Vector3.new(0, 3, 0))
				end
			end
		else
			runTo(world, params, ebb)
			stay(world, { people.bob }, 0)
			runTo(world, params, gone)
		end
		local place = people.bob.Character.HumanoidRootPart.Position
		assert(math.abs(place.X) < 250, `he is at {place}, stopped: {isStopped}`)
		assert(place.Y > 0 and place.Y < 10, `he is {place.Y} up`)
		world:run(8)
		for _, child in people.bob.Character:GetChildren() do
			assert(not child:IsA("ForceField"), "he keeps a force field")
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("whoever is still in the water when it is stopped lands unharmed", function()
	local world, people = start()
	local params = flood(world, people, "flood")
	runTo(world, params, 25)
	put(people.bob, 40, 0, 14)
	world:run(0.5)
	put(people.bob, 40, 0, 14)
	succeed(world, people.owner, "stopflood")
	world:run(0.1)
	assert(people.bob.Character:FindFirstChildOfClass("ForceField"), "nothing protects from the fall")
	put(people.bob, 40, 0)
	world:run(7)
	assert(not people.bob.Character:FindFirstChildOfClass("ForceField"), "the protection stays")
	world:shutdown()
end)

test("bots run from the wave, and not from standing water", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local params = flood(world, people, "flood")
	local place = people.bob.Character.HumanoidRootPart.Position
	local arrives = arrival(world, params, place)
	runTo(world, params, arrives - 6)
	expect(Dangers.Find(place, 0), nil, "a danger while the wave is far away")
	runTo(world, params, arrives - 0.5)
	assert(Dangers.Find(place, 0), "nobody hears of the wave")
	runTo(world, params, arrives + 20)
	expect(Dangers.Find(place, 0), nil, "a danger when the wave is gone")
	world:shutdown()
end)

test("clones are carried away on the water, and stand on the ground again when it is gone", function()
	local world, people = start()
	local copy = ShowWorld.clone(world, people.owner, people.bob, 20, 30)
	local before = copy.HumanoidRootPart.Position
	local params = flood(world, people, "flood 18 5")
	local arrives = arrival(world, params, before)
	ShowWorld.flow(world, { copy }, params.At + arrives + 8 - now(world))
	local place = copy.HumanoidRootPart.Position
	assert(place.Y > 10 and place.Y < 20, `it is {place.Y} up in water that is 18 high`)
	assert((place - before).Magnitude > 40, "the current doesn't carry it")
	succeed(world, people.owner, "stopflood")
	ShowWorld.flow(world, { copy }, 6)
	assert(copy.Parent, "it is gone")
	assert(copy.HumanoidRootPart.Position.Y < 6, `it is {copy.HumanoidRootPart.Position.Y} up afterwards`)
	assert(
		not copy:FindFirstChildWhichIsA("AlignPosition", true) or copy.HumanoidRootPart.Anchored,
		"something still moves it"
	)
	world:assertNoErrors()
	world:shutdown()
end)

test("a clone of somebody higher doesn't drown, another one does", function()
	for _, maker in { "owner", "mod" } do
		local world, people = start()
		succeed(world, people.owner, "setrole mod admin")
		local copy = ShowWorld.clone(world, people[maker], people.bob, 20, 30)
		local params = flood(world, people, "flood 30 60 yes", people.admin)
		-- Freezing it keeps it on the ground.
		local Copies = world:require(world.root.proxy.Server.Services.Copies)
		Copies.Hold(Copies.GetAll()[1], false, function() end)
		runTo(world, params, 45)
		local humanoid = copy:FindFirstChildOfClass("Humanoid")
		if maker == "owner" then
			expect(humanoid.Health, humanoid.MaxHealth, "the health of the owner's clone")
		else
			assert(not humanoid or humanoid.Health < humanoid.MaxHealth, "it breathes water")
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("leaving, dying, respawning and joining in the middle break nothing", function()
	local world, people = start()
	local params = flood(world, people, "flood 18 20 yes")
	runTo(world, params, 18)
	people.mod.Character:Destroy()
	people.bob.Character.Humanoid.Health = 0
	world:removePlayer(people.owner)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	expect(told(world, late, EFFECT)[1].Params.At, params.At, "the moment")
	world:run(80)
	world:assertNoErrors()
	world:shutdown()
end)

------------------------------------------------------------------------------------------- devices

--- Plays one on a device from a second on, and calls a function in every frame.
local function play(world, client, params, options, look)
	local at = now(world) - (options.began or 0)
	local stop, receive = client:run(function()
		return client:require(world.game.ReplicatedStorage.Keystone.Features.Flood.Client.Effects.Flood)({
			Position = params.Position or Vector3.zero,
			Heading = params.Heading or 1,
			Height = params.Height or 18,
			Seconds = params.Seconds or 20,
			Reach = 450,
			At = at,
			Seed = params.Seed or 5,
			Tier = options.tier,
		})
	end)
	for _ = 1, math.ceil(options.seconds * 30) do
		world:run(1 / 30)
		if look then
			look(now(world) - at)
		end
	end
	client:run(stop)
	world:run(0.1)
	return receive
end

test("a device leaves nothing behind, whether it ends by itself or is stopped", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local params = flood(world, people, "flood 12 5 no")
	world:run(22)
	local counts, base = ShowWorld.made(world, client, BASE)
	assert(base and (counts.Part or 0) > 150 and (counts.ParticleEmitter or 0) > 20, "nothing is drawn")
	succeed(world, people.owner, "stopflood")
	world:run(0.7)
	local _, sinking = ShowWorld.made(world, client, BASE)
	assert(sinking, "a stopped one is gone at once")
	world:run(9)
	put(people.owner, 0, 0)
	world:run(0.2)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	params = flood(world, people, "flood 12 5 no")
	local _, _, _, over = timelineOf(world).times(params)
	world:run(over + 8)
	put(people.owner, 0, 0)
	world:run(0.2)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("a stopped one sinks and fades within a second and a half", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	flood(world, people, "flood")
	world:run(30)
	--- The highest piece of water in sight, and how much of it can be seen through.
	local function look()
		local _, base = ShowWorld.made(world, client, BASE)
		local top, clear = -math.huge, 0
		for _, part in base and base:GetChildren() or {} do
			if part.Name == "Water" and part.Position.Y > -100 then
				top = math.max(top, part.Position.Y)
				clear = math.max(clear, part.Transparency)
			end
		end
		return top, clear
	end
	local before = look()
	succeed(world, people.owner, "stopflood")
	world:run(0.75)
	local middle, clear = look()
	assert(middle < before - 4, `it was {before} high, and is {middle}`)
	-- One would see the edges of all its pieces through it.
	expect(clear, 0, "how clear it is while it sinks")
	world:run(0.55)
	middle, clear = look()
	assert(middle < 1, `it still is {middle} high`)
	assert(clear > 0.2, "it doesn't fade")
	world:run(0.5)
	expect(look(), -math.huge, "what is left")
	world:shutdown()
end)

test("no piece can be touched, and none that waits can be seen", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local far = Vector3.new(3000, 0, 0)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.new(3000, 22, 0)
	end)
	play(world, client, { Position = far }, { tier = "medium", seconds = 45 }, function()
		client:run(function()
			local base = world.game.Workspace:FindFirstChild(BASE)
			for _, part in base and base:GetDescendants() or {} do
				if part:IsA("BasePart") then
					assert(
						part.Anchored and not (part.CanCollide or part.CanTouch or part.CanQuery),
						`{part.Name} gets in the way`
					)
					-- The water reaches that far, everything else is around the camera.
					assert(
						part.Name == "Water" or part.Transparency == 1 or part.Position.Magnitude > 50,
						`{part.Name} can be seen in the middle of the map`
					)
				end
			end
		end)
	end)
	world:assertNoErrors()
	world:shutdown()
end)

--- Starts one on a device at a moment, with the wave along the X axis, and puts the camera somewhere before every frame. Returns
--- what ends it.
local function watch(world, client, options)
	local at = now(world) - options.began
	return client:run(function()
		local workspace = world.game.Workspace
		local camera = workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		world.game:GetService("RunService").PreRender:Connect(function()
			local place = options.eye(now(world) - at)
			camera.CFrame = CFrame.lookAt(place, place + Vector3.new(1, 0, 0.4))
		end)
		return (
			client:require(world.game.ReplicatedStorage.Keystone.Features.Flood.Client.Effects.Flood)({
				Position = Vector3.zero,
				Heading = 0,
				Height = 18,
				Seconds = options.seconds or 30,
				Reach = 450,
				At = at,
				Seed = 9,
				Tier = options.tier,
			})
		)
	end)
end
--- Everything of it with a name that is not out of the way.
local function piecesOf(world, client, name)
	return client:run(function()
		local list = {}
		for _, part in world.game.Workspace:FindFirstChild(BASE):GetChildren() do
			if part.Name == name and part.Position.Y > -100 then
				table.insert(list, part)
			end
		end
		return list
	end)
end
--- Whether a place is in a box, further than so many studs from its sides.
local function isInside(part, place, by)
	local at, half = part.CFrame:PointToObjectSpace(place), part.Size / 2
	return math.abs(at.X) < half.X - by and math.abs(at.Y) < half.Y - by and math.abs(at.Z) < half.Z - by
end

test("strips of water meet without a step, on all devices, in the rush and when it is calm", function()
	for _, tier in { "low", "medium", "high" } do
		for _, began in { 15.5, 30 } do
			local world, people = start()
			local client = world:bootClient(people.owner)
			world:run(1)
			local eye = Vector3.new(0, 24, 40)
			local stop = watch(world, client, {
				tier = tier,
				began = began,
				eye = function()
					return eye
				end,
			})
			world:run(0.3)
			local ends = {}
			for _, part in piecesOf(world, client, "Water") do
				if math.abs(part.Size.Z - 192) < 0.01 then
					local half = Vector3.new(part.Size.X, part.Size.Y, 0) / 2
					table.insert(ends, {
						part.CFrame * Vector3.new(-half.X, half.Y, 0),
						part.CFrame * Vector3.new(half.X, half.Y, 0),
					})
				end
			end
			table.sort(ends, function(a, b)
				return a[1].X < b[1].X
			end)
			assert(#ends > (if began > 20 then 25 else 10), `there are only {#ends} strips`)
			local step, gap, out = 0, 0, 0
			for index = 2, #ends do
				local before, after = ends[index - 1][2], ends[index][1]
				step = math.max(step, math.abs(before.Y - after.Y))
				gap = math.max(gap, after.X - before.X)
				-- How far one of them sticks out of the other, where that would be seen.
				if math.abs(before.X) < 60 then
					local one, other = ends[index - 1], ends[index]
					local long, short = (one[2] - one[1]).Unit, (other[2] - other[1]).Unit
					out = math.max(out, short:Cross(before - after).Z, long:Cross(after - before).Z)
				end
			end
			assert(step < 0.02, `there is a step of {step} studs with {tier} at {began}`)
			assert(out < 0.0015, `one sticks out by {out} studs with {tier} at {began}`)
			assert(gap < 0.001, `there is a gap of {gap} studs with {tier} at {began}`)
			client:run(stop)
			world:shutdown()
		end
	end
end)

test("whoever looks right over or under the surface never looks into a piece of it", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local seconds = 0
	local stop = watch(world, client, {
		tier = "high",
		began = 13,
		-- Up and down through the surface, wherever that is.
		eye = function(t)
			seconds = t
			return Vector3.new(0, (if t < 20 then 13 else 17.9) + 1.4 * math.sin(7 * t), 0)
		end,
	})
	local crossed, last = 0, nil
	for _ = 1, 18 * 30 do
		world:run(1 / 30)
		local eye = client:run(function()
			return world.game.Workspace.CurrentCamera.CFrame.Position
		end)
		local above = false
		for _, name in { "Water", "Wave" } do
			for _, part in piecesOf(world, client, name) do
				if name == "Wave" and part.Size.X == part.Size.Y then
					local radius = part.Size.X / 2
					assert((part.Position - eye).Magnitude > radius, `the camera is in the wave at {seconds}`)
				else
					assert(not isInside(part, eye, 0.03), `the camera is in {name} at {seconds}`)
				end
				local at = part.CFrame:PointToObjectSpace(eye)
				local isHere = math.abs(at.X) < part.Size.X / 2 and math.abs(at.Z) < part.Size.Z / 2
				if name == "Water" and isHere then
					above = above or at.Y < 0
					-- Closer than that, a camera cuts holes into what it sees.
					local away = math.abs(at.Y) - part.Size.Y / 2
					assert(away > 0.35, `the surface is only {away} studs away at {seconds}`)
				end
			end
		end
		if above ~= last then
			crossed, last = crossed + 1, above
		end
	end
	assert(crossed > 12, `the surface was only crossed {crossed} times`)
	client:run(stop)
	world:shutdown()
end)

test("foam lies on the water, and there is none on dry ground ahead of the wave", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local Timeline = timelineOf(world)
	local plan = { Position = Vector3.zero, Heading = 0, Height = 18, Seconds = 30, Reach = 450, Seed = 9 }
	local seconds = 0
	local stop = watch(world, client, {
		tier = "high",
		began = 14,
		eye = function(t)
			seconds = t
			return Vector3.new(0, 34, 0)
		end,
	})
	local seen, highest = 0, 0
	for _ = 1, 16 do
		world:run(1)
		local water = piecesOf(world, client, "Water")
		for _, part in piecesOf(world, client, "Foam") do
			if part.Size.Y > 0.06 then
				continue
			end
			local place = part.Position
			local since = Timeline.since(plan, place.X, place.Z, seconds)
			assert(since > -0.1, `there is foam where the wave comes {-since} seconds later`)
			for _, under in water do
				local at = under.CFrame:PointToObjectSpace(place)
				local isOver = math.abs(at.X) < under.Size.X / 2 and math.abs(at.Z) < under.Size.Z / 2
				if isOver and since > 1.5 then
					local over = at.Y - under.Size.Y / 2
					assert(over > 0.02, `foam is {-over} studs under the water at {seconds}`)
					seen, highest = seen + 1, math.max(highest, over)
				end
			end
		end
	end
	assert(seen > 1000, `only {seen} patches were compared`)
	assert(highest < 1.5, `foam floats {highest} studs over the water`)
	client:run(stop)
	world:shutdown()
end)

test("phones have far less of it, but the same water", function()
	local most, surfaces = {}, {}
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		most[tier] = 0
		play(world, client, {}, { tier = tier, began = 14, seconds = 1 }, function()
			local counts, base = ShowWorld.made(world, client, BASE)
			local total, top = 0, -math.huge
			for _, count in counts do
				total += count
			end
			for _, part in base and base:GetChildren() or {} do
				if part.Name == "Water" then
					top = math.max(top, part.Position.Y)
				end
			end
			most[tier] = math.max(most[tier], total)
			surfaces[tier] = top
		end)
		world:assertNoErrors()
		world:shutdown()
	end
	assert(math.abs(surfaces.low - surfaces.high) < 1.5, "the water isn't equally high")
	assert(most.low < 0.35 * most.high, `a phone has {most.low} of {most.high} instances`)
	assert(most.low < 1000, `a phone has {most.low} instances`)
	assert(most.high < 3000, `there are {most.high} instances`)
end)

test("with less motion the waves are low and the camera stays still", function()
	local heights = {}
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		if isReduced then
			client:run(function()
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end)
		end
		local lowest, highest = math.huge, -math.huge
		local seen = ShakeWatch.start(world, client)
		play(world, client, {}, { tier = "low", began = 8, seconds = 25 }, function(t)
			if t < 30 then
				return
			end
			local _, base = ShowWorld.made(world, client, BASE)
			for _, part in base and base:GetChildren() or {} do
				-- Further out the water is still rising.
				local isStrip = part.Name == "Water" and part.Size.Z == 192
				if isStrip and math.abs(part.Position.X) < 60 and part.Position.Y > -100 then
					lowest, highest = math.min(lowest, part.Position.Y), math.max(highest, part.Position.Y)
				end
			end
		end)
		heights[isReduced] = highest - lowest
		if isReduced then
			expect(seen.Turn + seen.Shift, 0, "how far the picture moves")
		else
			assert(seen.Turn > 0.2, `the picture only turns by {seen.Turn} degrees`)
		end
		world:shutdown()
	end
	assert(heights[true] < 0.5 * heights[false], `waves are {heights[true]} instead of {heights[false]} high`)
end)

test("the water leaves mud on walls up to where it stood, once on every side", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local wall = world:env().Instance.new("Part")
	wall.Name, wall.Anchored = "House", true
	wall.Size, wall.Position = Vector3.new(4, 40, 40), Vector3.new(30, 20, 0)
	wall.Parent = world.game.Workspace
	local params = { Position = Vector3.zero, Heading = 0, Height = 18, Seconds = 5, Reach = 450, Seed = 9 }
	local _, _, gone = timelineOf(world).times(params)
	watch(world, client, {
		tier = "high",
		began = gone - 6,
		seconds = 5,
		eye = function()
			return Vector3.new(0, 30, 0)
		end,
	})
	world:run(9)
	local films = {}
	for _, part in piecesOf(world, client, "Mud") do
		if part.Transparency < 1 then
			table.insert(films, part)
		end
	end
	assert(#films > 0 and #films <= 4, `there are {#films} films on one wall`)
	local seen = {}
	for _, part in films do
		local top = part.Position.Y + part.Size.Y / 2
		assert(math.abs(top - 18) < 0.01, `the mud reaches {top}, and the water stood at 18`)
		assert(math.abs(part.Position.Y - part.Size.Y / 2) < 0.01, "the mud doesn't begin at the ground")
		local key = `{math.round(part.Position.X)} {math.round(part.Position.Z)}`
		expect(seen[key], nil)
		seen[key] = true
	end
	world:shutdown()
end)

test("a game that empties the Workspace ends it cleanly", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	flood(world, people, "flood")
	world:run(20)
	client:run(function()
		world.game.Workspace:FindFirstChild(BASE):Destroy()
	end)
	world:run(3)
	local _, base = ShowWorld.made(world, client, BASE)
	expect(base, nil, "what is left")
	world:assertNoErrors()
	world:shutdown()
end)

test("Fullbright keeps the light under water", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	flood(world, people, "flood 30")
	world:run(30)
	local function grade()
		return client:run(function()
			return world.game.Workspace.CurrentCamera:FindFirstChild(BASE)
		end)
	end
	assert(grade() and grade().Enabled, "under water nothing is different")
	succeed(world, people.owner, "fullbright")
	world:run(0.5)
	expect(grade().Enabled, false, "whether the picture is still tinted")
	world:shutdown()
end)

----------------------------------------------------------------------------------------- swimming

local LAND = { "Freefall", "GettingUp", "Jumping", "Landed", "Running" }

--- A device whose player is in deep water, the constraint that moves them, and their humanoid.
local function swimmer(line)
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local params = flood(world, people, line or "flood 18 60")
	runTo(world, params, 16.5)
	local character = people.owner.Character
	return world, people, client, params, character
end
local function moverOf(client, character)
	return client:run(function()
		local at = character.HumanoidRootPart:FindFirstChild("KeystoneSwim")
		return at and at:FindFirstChildOfClass("LinearVelocity")
	end)
end

test("the water lifts whoever stands in it and carries them along", function()
	local world, people, client, params, character = swimmer()
	local mover = moverOf(client, character)
	assert(mover and mover.Enabled, "nothing moves them")
	for _ = 1, 10 do
		world:run(0.1)
		-- Not into the height, or they would be at the surface soon.
		local way = mover.VectorVelocity * Vector3.new(0.1, 0, 0.1)
		character:PivotTo(character:GetPivot() + way)
		character.HumanoidRootPart.AssemblyLinearVelocity = mover.VectorVelocity
	end
	local along = timelineOf(world).frame(params).XVector
	assert(mover.VectorVelocity.Y > 3, `they go up at {mover.VectorVelocity.Y}`)
	assert(mover.VectorVelocity:Dot(along) > 8, `the current takes them at {mover.VectorVelocity:Dot(along)}`)
	local force = mover.MaxAxesForce
	assert(force.X > 0 and force.X < 1e6 and force.X == force.Y, `it pulls with {force}`)
	expect(
		client:run(function()
			return character.Humanoid:GetState()
		end),
		Enum.HumanoidStateType.Swimming,
		"what the humanoid does"
	)
	-- At the surface they stay.
	runTo(world, params, 45)
	put(people.owner, 0, 0, 14.4)
	world:run(1)
	put(people.owner, 0, 0, 14.4)
	world:run(0.5)
	assert(math.abs(mover.VectorVelocity.Y) < 6, `at the surface they go up at {mover.VectorVelocity.Y}`)
	world:assertNoErrors()
	world:shutdown()
end)

test("out of the water, and when it is stopped, the humanoid is as it was", function()
	local world, people, client, _, character = swimmer()
	-- The game has switched jumping off, which has to stay like that.
	local function enabled(name)
		return client:run(function()
			return character.Humanoid:GetStateEnabled(Enum.HumanoidStateType[name])
		end)
	end
	for _, name in LAND do
		expect(enabled(name), false, `whether {name} is possible in the water`)
	end
	put(people.owner, 0, 0, 40)
	world:run(0.2)
	for _, name in LAND do
		expect(enabled(name), true, `whether {name} is possible above the water`)
	end
	client:run(function()
		character.Humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end)
	put(people.owner, 0, 0)
	world:run(0.5)
	assert(moverOf(client, character).Enabled, "they don't swim again")
	succeed(world, people.owner, "stopflood")
	world:run(3)
	expect(enabled("Jumping"), false, "whether the game's own choice is forgotten")
	expect(enabled("Freefall"), true, "whether falling is possible again")
	expect(moverOf(client, character), nil, "what still moves them")
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever sits, flies, is frozen or is held isn't moved", function()
	local world, people, client, _, character = swimmer()
	local mover = moverOf(client, character)
	local function isMoved()
		put(people.owner, 0, 0)
		world:run(0.6)
		return mover.Enabled
	end
	assert(isMoved(), "nobody swims")
	character.HumanoidRootPart.Anchored = true
	expect(isMoved(), false, "whether somebody frozen is moved")
	character.HumanoidRootPart.Anchored = false
	assert(isMoved(), "they don't swim after that")
	client:run(function()
		character.Humanoid.Sit = true
	end)
	expect(isMoved(), false, "whether somebody who sits is moved")
	client:run(function()
		character.Humanoid.Sit = false
	end)
	assert(isMoved(), "they don't swim after standing up")
	succeed(world, people.owner, "fly")
	expect(isMoved(), false, "whether somebody who flies is moved")
	world:assertNoErrors()
	world:shutdown()
end)

test("a new character swims as well, and the old one is let go", function()
	local world, people, client, params, character = swimmer()
	client:run(function() end)
	character.Humanoid.Health = 0
	world:run(0.3)
	expect(moverOf(client, character), nil, "what moves a dead character")
	succeed(world, people.owner, "respawn me")
	world:run(1.5)
	put(people.owner, 0, 0)
	world:run(0.5)
	assert(params.At and people.owner.Character ~= character, "there is no new character")
	local mover = moverOf(client, people.owner.Character)
	assert(mover and mover.Enabled, "the new one doesn't swim")
	world:assertNoErrors()
	world:shutdown()
end)

test("sounds under water are dull for the game as well, and right again above it", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local function reverb()
		return client:run(function()
			return world.game:GetService("SoundService").AmbientReverb
		end)
	end
	local usual = reverb()
	local params = flood(world, people, "flood 30")
	runTo(world, params, 30)
	expect(reverb(), Enum.ReverbType.UnderWater, "how it sounds under water")
	succeed(world, people.owner, "stopflood")
	world:run(3)
	expect(reverb(), usual, "how it sounds afterwards")
	world:shutdown()
end)

Harness.finish()
