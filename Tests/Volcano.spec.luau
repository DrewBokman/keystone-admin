--[[
	Features/Volcano/Server/Commands, Features/Volcano/Server/Mountain and Features/Volcano/Client/Effects/Volcano. The
	harness has no physics and draws nothing, so these check who is told what and when, where it grows, what is done to
	people on it, that devices stay within their limits, and that nothing is left over. What it looks like, and how it
	carries somebody, has to be seen in Studio.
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

local EFFECT, BASE = "Volcano", "KeystoneVolcano"

local function start(options)
	options = options or {}
	options.cooldowns = { "volcano" }
	return ShowWorld.start(options)
end

local function shared(world, name)
	return world:require(Harness.find(world.root.proxy, "Shared", name))
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts one and returns what devices were told.
local function erupt(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

--- Runs until so many seconds after its beginning.
local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

--- The mountain that the server reckons with, and its kind.
local function shapeOf(world, params)
	local Timeline = shared(world, "VolcanoTimeline")
	local kind = Timeline.KINDS[params.Strength]
	return shared(world, "VolcanoShape").new(kind, params.Seed, { Sectors = 25, Rings = 6 }), kind, Timeline
end

--- Puts someone with their feet on the slope, so far from the middle.
local function putOn(world, params, player, angle, out)
	local shape = shapeOf(world, params)
	local place = params.Position + shape.At(angle, out)
	put(player, place.X, place.Z, place.Y)
end

--- An angle where there is no lava, so far from the middle.
local function dryAngle(world, params, out)
	local _, kind, Timeline = shapeOf(world, params)
	local streams = Timeline.streams(kind, params.Seed)
	for step = 0, 71 do
		local angle, nearest = step / 72 * 2 * math.pi, math.huge
		for _, stream in streams do
			local at = Timeline.course(kind, stream, out)
			nearest = math.min(nearest, math.abs((angle - at + math.pi) % (2 * math.pi) - math.pi))
		end
		if nearest * out > 2 * kind.Wide then
			return angle
		end
	end
	error("lava is everywhere")
end

--- Runs for some seconds and keeps people where they are, on the slope or not.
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

test("volcano tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(
		world,
		people.owner,
		"volcano",
		"A large volcano grows out of the ground near you and erupts in 21 seconds. Its lava hurts people who rank below you."
	)
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local first
	for name, player in people do
		local updates = told(world, player, EFFECT)
		expect(#updates, 1, `the number of messages to {name}`)
		local params = updates[1].Params
		first = first or params
		expect(params.Seed, first.Seed, "the seed")
		expect(params.At, first.At, "the moment")
		expect(#params.Bombs, #first.Bombs, "the number of bombs")
	end
	assert(#first.Bombs > 8, "hardly anything is thrown out")
	world:run(95)
	refuse(world, people.owner, "stopvolcano", "There is no volcano to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test("the plan follows from the seed: it grows, erupts in bursts, cools and is gone", function()
	local world = start()
	local Timeline = shared(world, "VolcanoTimeline")
	for _, kind in Timeline.KINDS do
		local wane, sink, over = Timeline.times(kind)
		expect(Timeline.risen(kind, Timeline.GROW), 0, "how far it is out when it begins to grow")
		assert(math.abs(Timeline.risen(kind, Timeline.GROWN) - 1) < 1e-6, "it isn't grown in time")
		expect(Timeline.risen(kind, over), 0, "how far it is out in the end")
		assert(Timeline.sunk(kind, 0) < -kind.Height * 1.13, "its rim sticks out before it grows")
		for seed = 1, 40 do
			local bursts = Timeline.bursts(kind, seed)
			assert(#bursts >= 5, `only {#bursts} bursts`)
			for step = 0, 200 do
				local t = step / 200 * over
				local risen = Timeline.risen(kind, t)
				assert(risen >= 0 and risen <= 1.0001, `it is {risen} out of the ground`)
				local power = Timeline.power(kind, seed, bursts, t)
				assert(power >= 0 and power < 1.6, `its power is {power}`)
				assert(power == 0 or (t >= Timeline.ERUPT and t <= sink), `it erupts at {t}`)
			end
			for _, stream in Timeline.streams(kind, seed) do
				local before = 0
				for t = stream.From, wane, 2 do
					local front = Timeline.front(kind, stream, t)
					assert(
						front >= before and front <= stream.Reach * kind.Radius + 0.01,
						`the front is at {front}`
					)
					before = front
				end
				expect(
					Timeline.heat(kind, stream, kind.Radius * 0.5, sink),
					0,
					"the heat of lava when it sinks"
				)
			end
			local last = 0
			for _, bomb in Timeline.bombs(kind, seed) do
				assert(bomb.At >= last and bomb.At < sink, "a bomb lands out of turn, or on nothing")
				last = bomb.At
			end
			local flashes = Timeline.flashes(kind, seed)
			for index = 2, #flashes do
				assert(flashes[index] - flashes[index - 1] >= 1.9, "two flashes are close together")
			end
		end
	end
	world:shutdown()
end)

test("a bomb begins in the crater and ends where it lands", function()
	local world = start()
	local Timeline = shared(world, "VolcanoTimeline")
	local from, to = Vector3.new(0, 50, 0), Vector3.new(70, 12, -30)
	assert((Timeline.flight(from, to, 4, 4) - from).Magnitude < 0.01, "it doesn't begin there")
	assert((Timeline.flight(from, to, 4, 0) - to).Magnitude < 0.01, "it doesn't land there")
	assert(Timeline.flight(from, to, 4, 2).Y > 70, "it doesn't fly up")
	world:shutdown()
end)

test("the surface is where the faces are, all around", function()
	local world = start()
	local Timeline, Shape = shared(world, "VolcanoTimeline"), shared(world, "VolcanoShape")
	for index, kind in Timeline.KINDS do
		local shape = Shape.new(kind, 90 + index, { Sectors = 19, Rings = 5 })
		expect(#shape.Faces, 19 * 6 * 2, "the number of faces")
		for _, face in shape.Faces do
			local middle = (face.A + face.B + face.C) / 3
			local out = math.sqrt(middle.X ^ 2 + middle.Z ^ 2)
			local place = shape.At(math.atan2(middle.Z, middle.X), out)
			assert(math.abs(place.Y - middle.Y) < 0.05, `a face at {middle} has its surface at {place.Y}`)
		end
		for step = 0, 40 do
			local place = shape.At(step, 1.05 * kind.Radius * 1.2)
			assert(place.Y < 0, "the foot ends above the ground")
		end
	end
	world:shutdown()
end)

test("whoever it grows next to is outside of it, and it keeps away from spawns, gaps and houses", function()
	local world, people = start({
		floor = 700,
		build = function(world)
			ShowWorld.create(world, "SpawnLocation", {
				Anchored = true,
				Size = Vector3.new(12, 1, 12),
				Position = Vector3.new(0, 0.5, -130),
				Parent = world.game.Workspace,
			})
			ShowWorld.create(world, "Part", {
				Name = "House",
				Anchored = true,
				Size = Vector3.new(150, 40, 150),
				Position = Vector3.new(170, 20, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	for _ = 1, 3 do
		local params = erupt(world, people, "volcano 2")
		local _, kind = shapeOf(world, params)
		local place = params.Position
		expect(params.Strength, 2, "the strength")
		assert(math.abs(place.Y) < 0.1, `its foot is at {place.Y}`)
		assert(Vector3.new(place.X, 0, place.Z).Magnitude > kind.Radius, "it grows below the owner")
		assert((place - Vector3.new(0, 0, -130)).Magnitude > kind.Radius, "it grows over a spawn")
		assert(math.max(math.abs(place.X), math.abs(place.Z)) < 350, "it grows in the air")
		assert(place.X < 60, "it grows through the house")
		succeed(world, people.owner, "stopvolcano")
		world:run(3)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("with less room it is smaller, and with none it is refused", function()
	local world, people = start({ floor = 170 })
	local ok, message = ShowWorld.run(world, people.owner, "volcano 3")
	assert(ok, message)
	assert(string.find(message, "There is no room for a larger one.", 1, true), message)
	local updates = told(world, people.owner, EFFECT)
	expect(updates[#updates].Params.Strength, 1, "the strength")
	world:shutdown()

	world, people = start({ floor = 60 })
	refuse(world, people.owner, "volcano 1", "There is no open, level ground for a volcano near you.")
	refuse(world, people.owner, "volcano 1 bob", "near Bob")
	expect(#told(world, people.owner, EFFECT), 0, "the number of volcanoes")
	world:shutdown()
end)

test("whoever stands where the crater will be is put aside before it grows", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1")
	local _, kind = shapeOf(world, params)
	runTo(world, params, 4)
	put(people.bob, params.Position.X + 2, params.Position.Z)
	put(people.mod, params.Position.X + 0.6 * kind.Radius, params.Position.Z)
	local before = people.mod.Character.HumanoidRootPart.Position
	runTo(world, params, 7)
	local offset = people.bob.Character.HumanoidRootPart.Position - params.Position
	assert(
		Vector3.new(offset.X, 0, offset.Z).Magnitude > 1.4 * kind.Crater,
		`he is still {offset} from the middle`
	)
	assert(offset.Y > 0 and offset.Y < 12, `he is {offset.Y} up`)
	assert(
		(people.mod.Character.HumanoidRootPart.Position - before).Magnitude < 1,
		"somebody on the slope is moved as well"
	)
	world:shutdown()
end)

test("bots keep away from it until it is gone", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local params = erupt(world, people, "volcano 1")
	for _, t in { 1, 20, 40 } do
		runTo(world, params, t)
		assert(Dangers.Find(params.Position, 0), `nobody hears of it after {t} seconds`)
	end
	succeed(world, people.owner, "stopvolcano")
	world:run(4)
	expect(Dangers.Find(params.Position, 0), nil, "what is left after a stop")
	world:shutdown()
end)

test("clones where it grows are thrown off it, and none is left inside", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1")
	local _, kind = shapeOf(world, params)
	local copy = ShowWorld.clone(
		world,
		people.owner,
		people.bob,
		params.Position.X + 0.3 * kind.Radius,
		params.Position.Z
	)
	ShowWorld.flow(world, { copy }, 22)
	assert(copy.Parent, "it is gone")
	local offset = (copy.HumanoidRootPart.Position - params.Position) * Vector3.new(1, 0, 1)
	assert(offset.Magnitude > 0.95 * kind.Radius, `it is only {offset.Magnitude} studs from the middle`)
	world:shutdown()
end)

test("whoever ends up inside of it is put on top, but not without end", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1 me no")
	local shape, kind = shapeOf(world, params)
	runTo(world, params, 20)
	local angle, out = dryAngle(world, params, 0.5 * kind.Radius), 0.5 * kind.Radius
	local surface = shape.At(angle, out).Y
	local x, z = params.Position.X + math.cos(angle) * out, params.Position.Z + math.sin(angle) * out
	local times = 0
	for _ = 1, 9 do
		put(people.bob, x, z)
		world:run(1.2)
		local height = people.bob.Character.HumanoidRootPart.Position.Y - 3 - params.Position.Y
		if height > 1 then
			times += 1
			assert(math.abs(height - surface) < 4, `he is put {height} up, and the slope is at {surface}`)
		end
	end
	expect(times, 4, "the number of times")
	world:assertNoErrors()
	world:shutdown()
end)

test("a character that stands on its legs is put on top as well, and not into the slope", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1 me no")
	local shape, kind = shapeOf(world, params)
	runTo(world, params, 20)
	local angle, out = dryAngle(world, params, 0.5 * kind.Radius), 0.5 * kind.Radius
	local surface = shape.At(angle, out).Y
	-- An R6 one, which has no hip height.
	local character = people.bob.Character
	character.Humanoid.RigType, character.Humanoid.HipHeight = Enum.HumanoidRigType.R6, 0
	ShowWorld.create(world, "Part", { Name = "Left Leg", Size = Vector3.new(1, 2, 1), Parent = character })
	character.HumanoidRootPart.Size = Vector3.new(2, 2, 1)
	put(people.bob, params.Position.X + math.cos(angle) * out, params.Position.Z + math.sin(angle) * out)
	world:run(1.2)
	local feet = character.HumanoidRootPart.Position.Y - 3 - params.Position.Y
	assert(feet >= surface and feet < surface + 4, `the feet are at {feet}, and the slope at {surface}`)
	world:shutdown()
end)

test("the anti-cheat allows no more than the mountain does", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 2 me no")
	local _, kind, Timeline = shapeOf(world, params)
	local Allowances = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Allowances)
	local out = 0.5 * kind.Radius
	local function allowed()
		return Allowances.Get(people.bob, world:env().os.clock())
	end
	putOn(world, params, people.bob, dryAngle(world, params, out), out)
	stay(world, { people.bob }, 1)
	runTo(world, params, 15)
	putOn(world, params, people.bob, dryAngle(world, params, out), out)
	stay(world, { people.bob }, 1)
	assert(allowed().FreeAir and allowed().Speed > 0, "being carried up isn't allowed")
	-- It stands still from here on, and so does whoever is on it.
	runTo(world, params, Timeline.GROWN + 1)
	stay(world, { people.bob }, 8)
	assert(allowed().FreeAir, "standing on it isn't allowed")
	expect(allowed().Speed, 0, "the speed that is allowed on a mountain that stands still")
	assert(allowed().Rise < 1.5 * kind.Height + 30, `{allowed().Rise} studs up are allowed`)
	-- Next to it there is only ground.
	put(people.bob, params.Position.X + 1.15 * kind.Radius, params.Position.Z, 18)
	stay(world, { people.bob }, 8)
	expect(allowed().FreeAir, false, "whether flying next to it is allowed")
	world:shutdown()
end)

test("lava hurts those who touch it and rank lower, and nobody beside it", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 2 me")
	local _, kind, Timeline = shapeOf(world, params)
	local stream = Timeline.streams(kind, params.Seed)[1]
	local out = 0.45 * kind.Radius
	local angle = Timeline.course(kind, stream, out)
	runTo(world, params, 20)
	succeed(world, people.owner, "god mod")
	for _, player in { people.owner, people.bob, people.mod } do
		putOn(world, params, player, angle, out)
	end
	putOn(world, params, people.admin, dryAngle(world, params, out), out)
	putOn(world, params, people.other, angle, out)
	people.other.Character:PivotTo(people.other.Character:GetPivot() + Vector3.new(0, 9, 0))
	stay(world, { people.owner, people.bob, people.mod, people.admin, people.other }, 1)
	expect(health(people.bob), 100, "his health before the lava is there")
	runTo(world, params, 38)
	for _, player in { people.owner, people.bob, people.mod } do
		putOn(world, params, player, angle, out)
	end
	local before = health(people.bob)
	stay(world, { people.owner, people.bob, people.mod, people.admin, people.other }, 1.1)
	assert(before < 100 or health(people.bob) < before, "lava doesn't burn")
	expect(health(people.owner), 100, "the health of who started it")
	assert(health(people.mod) > 99, "god mode doesn't protect")
	world:assertNoErrors()
	world:shutdown()
end)

test("lava kills within seconds, and not at once", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1 me")
	local _, kind, Timeline = shapeOf(world, params)
	runTo(world, params, 24)
	-- Into the lake.
	put(
		people.bob,
		params.Position.X,
		params.Position.Z,
		params.Position.Y + shared(world, "VolcanoShape").LAKE * kind.Height
	)
	stay(world, { people.bob }, 0.7)
	local after = health(people.bob)
	assert(after < 100 and after > 40, `his health is {after} after a moment`)
	stay(world, { people.bob }, 2.5)
	expect(health(people.bob), 0, "his health after three seconds")
	assert(Timeline.lake(kind, 24) > 0.9, "the lake is cold")
	world:shutdown()
end)

test("with deadly off, for equals, and for whoever lost their rank, nobody gets hurt", function()
	for _, case in { "off", "equal", "demoted" } do
		local world, people = start()
		local by, line, victim = people.owner, "volcano 1 me no", people.bob
		if case == "equal" then
			by, line, victim = people.admin, "volcano 1 me", people.other
		elseif case == "demoted" then
			succeed(world, people.owner, "setrole bob admin")
			by, line, victim = people.bob, "volcano 1 me", people.mod
		end
		local params = erupt(world, people, line, by)
		if case == "demoted" then
			succeed(world, people.owner, "removerole bob")
		end
		local _, kind = shapeOf(world, params)
		runTo(world, params, 24)
		put(victim, params.Position.X, params.Position.Z, params.Position.Y + 0.8 * kind.Height)
		stay(world, { victim }, 2)
		expect(health(victim), 100, `the health with {case}`)
		world:shutdown()
	end
end)

test("bombs land on the slope or the ground, and hurt only next to them", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 2 me")
	local shape, kind = shapeOf(world, params)
	for _, bomb in params.Bombs do
		local offset = bomb.Place - params.Position
		local out = math.sqrt(offset.X ^ 2 + offset.Z ^ 2)
		local surface = math.max(shape.At(math.atan2(offset.Z, offset.X), out).Y, 0)
		assert(
			math.abs(offset.Y - surface) < 0.6,
			`one lands {offset.Y} up, where the ground is at {surface}`
		)
		assert(out < 1.4 * kind.Radius, `one lands {out} away`)
	end
	-- The first one that lands beyond the foot, where no lava is.
	local far
	for _, bomb in params.Bombs do
		if bomb.Place.Y - params.Position.Y < 0.5 and bomb.At > 24 then
			far = bomb
			break
		end
	end
	if far then
		runTo(world, params, far.At - 0.6)
		put(people.bob, far.Place.X + 1, far.Place.Z, far.Place.Y)
		put(people.mod, far.Place.X + 40, far.Place.Z, far.Place.Y)
		runTo(world, params, far.At + 0.4)
		assert(health(people.bob) < 95 and health(people.bob) > 50, `his health is {health(people.bob)}`)
		expect(health(people.mod), 100, "the health of somebody 40 studs away")
	end
	world:shutdown()
end)

test("there is one at a time, and a stopped one sinks for a moment and is gone", function()
	local world, people = start()
	refuse(world, people.owner, "stopvolcano", "There is no volcano to stop.")
	local params = erupt(world, people, "volcano 2 me")
	refuse(world, people.admin, "volcano 1", "There is a volcano already.")
	local _, kind = shapeOf(world, params)
	runTo(world, params, 26)
	succeed(world, people.admin, "stopvolcano", "Stopped the volcano.")
	refuse(world, people.admin, "stopvolcano", "There is no volcano to stop.")
	refuse(world, people.owner, "volcano", "The last volcano is still sinking. Try again in 3 seconds.")
	put(people.bob, params.Position.X, params.Position.Z, params.Position.Y + 0.8 * kind.Height)
	-- Whoever joins right now is told that it ends.
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	assert(told(world, late, EFFECT)[1].Params.Ends, "somebody who joins sees one that doesn't end")
	world:run(3)
	expect(health(people.bob), 100, "the health of somebody above a stopped one")
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether it is still on")
	succeed(world, people.owner, "volcano 1")
	world:assertNoErrors()
	world:shutdown()
end)

test("a mistake in the middle of one ends it, and there can be a next one", function()
	local world, people = start()
	local Mountain = world:require(world.root.proxy.Features.Volcano.Server.Mountain)
	local make = Mountain.new
	Mountain.new = function(options)
		local mountain = make(options)
		mountain.Step = function()
			error("a mistake")
		end
		return mountain
	end
	erupt(world, people, "volcano 1")
	world:run(0.5)
	Mountain.new = make
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether it is still on")
	assert(world.errors[1], "nobody hears about the mistake")
	world:clearErrors()
	refuse(world, people.owner, "stopvolcano", "There is no volcano to stop.")
	succeed(world, people.owner, "volcano 1")
	world:run(3)
	world:assertNoErrors()
	world:shutdown()
end)

test("wrong words, dead people, the chat and people without the permission are refused", function()
	local world, people = start()
	refuse(world, people.owner, "volcano 4", "strength")
	refuse(world, people.owner, "volcano 0", "strength")
	refuse(world, people.owner, "volcano 1 nobodyhere", "nobodyhere")
	refuse(world, people.bob, "volcano 1", "")
	refuse(world, people.bob, "stopvolcano", "")
	people.bob.Character.Humanoid.Health = 0
	refuse(world, people.owner, "volcano 1 bob", "living character")
	world:chat(people.owner, ";volcano 3")
	world:run(0.5)
	expect(#told(world, people.owner, EFFECT), 0, "the number of volcanoes of strength 3 from the chat")
	succeed(world, people.owner, "volcano small", "A small volcano")
	world:shutdown()
end)

test("leaving, dying and joining in the middle break nothing", function()
	local world, people = start()
	local params = erupt(world, people, "volcano 1 me")
	runTo(world, params, 23)
	people.mod.Character:Destroy()
	people.bob.Character.Humanoid.Health = 0
	world:removePlayer(people.owner)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	expect(told(world, late, EFFECT)[1].Params.At, params.At, "the moment")
	world:run(70)
	world:assertNoErrors()
	world:shutdown()
end)

--- Plays one on a device from a second on, and calls a function in every frame.
local function play(world, client, params, options, look)
	local at = now(world) - (options.began or 0)
	local stop, receive = client:run(function()
		return client:require(world.game.ReplicatedStorage.Keystone.Features.Volcano.Client.Effects.Volcano)({
			Position = params.Position or Vector3.zero,
			At = at,
			Strength = params.Strength,
			Seed = params.Seed or 5,
			Bombs = params.Bombs or {},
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

test("a stopped one fades and cools while it sinks, and is not cut off", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	succeed(world, people.owner, "volcano 1 me")
	world:run(30)
	--- How much of its smoke there is, and whether any lava glows.
	local function look()
		local _, base = ShowWorld.made(world, client, BASE)
		local much, glows = 0, false
		for _, child in base and base:GetDescendants() or {} do
			if child:IsA("ParticleEmitter") and child.Parent.Name == "Puff" and child.Enabled then
				local least = 1
				for _, point in child.Transparency.Keypoints do
					least = math.min(least, point.Value)
				end
				-- Dust around the foot comes when it sinks.
				if child.Parent.Position.Y > 40 then
					much += 1 - least
				end
			elseif
				child.Name == "Lava"
				and child.Material == Enum.Material.Neon
				and child.Transparency < 1
			then
				glows = true
			end
		end
		return much, glows
	end
	local before, glowed = look()
	assert(before > 5 and glowed, `there are only {before} puffs, and lava glows: {glowed}`)
	succeed(world, people.owner, "stopvolcano")
	world:run(2.2)
	local after, glows = look()
	assert(after < 0.15 * before, `{after} of {before} is left right before it is gone`)
	assert(not glows, "the lava still glows")
	world:assertNoErrors()
	world:shutdown()
end)

test("smoke of bombs lies closer together than its puffs are wide", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local bombs = {}
	for index = 1, 4 do
		bombs[index] =
			{ At = 25 + index, Seconds = 4, Place = Vector3.new(60, 0, 10 * index), Size = 1, Seed = index }
	end
	local last, seen = {}, 0
	play(
		world,
		client,
		{ Strength = 1, Bombs = bombs },
		{ tier = "medium", began = 21, seconds = 8 },
		function()
			local _, base = ShowWorld.made(world, client, BASE)
			for _, wake in base and base:GetChildren() or {} do
				local smoke = wake.Name == "Wake" and wake:FindFirstChild("Smoke")
				local before = last[wake]
				last[wake] = wake:IsA("BasePart") and wake.Position or nil
				if smoke and smoke.Enabled and before and wake.Position ~= before then
					local apart = (wake.Position - before).Magnitude * 30 / smoke.Rate
					if apart < 20 then
						seen += 1
						local wide = smoke.Size.Keypoints[1].Value
						assert(wide > 1.2 * apart, `puffs of {wide} studs are {apart} apart`)
						assert(wake.Size.Z > 2 * apart, `they come out of {wake.Size.Z} studs, {apart} apart`)
					end
				end
			end
		end
	)
	assert(seen > 30, "no smoke")
	world:assertNoErrors()
	world:shutdown()
end)

test("a device leaves nothing behind, whether it ends by itself or is stopped", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	--- Whether one of its bombs hits somebody is chance, and what that does to them stays.
	local function heal()
		for _, player in people do
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.Health = humanoid.MaxHealth
			end
		end
	end
	erupt(world, people, "volcano 1 me")
	world:run(27)
	local counts, base = ShowWorld.made(world, client, BASE)
	assert(base and (counts.WedgePart or 0) > 100 and (counts.ParticleEmitter or 0) > 20, "nothing is drawn")
	succeed(world, people.owner, "stopvolcano")
	world:run(1)
	local _, sinking = ShowWorld.made(world, client, BASE)
	assert(sinking, "a stopped one is gone at once")
	world:run(4.5)
	heal()
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	local params = erupt(world, people, "volcano 1 me")
	local _, kind, Timeline = shapeOf(world, params)
	local _, _, over = Timeline.times(kind)
	world:run(over + 3)
	heal()
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("only its slope is solid, and all of it is in the ground before and after", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local Timeline = shared(world, "VolcanoTimeline")
	local kind = Timeline.KINDS[1]
	local highest = {}
	play(world, client, { Strength = 1 }, { tier = "medium", seconds = 24 }, function(t)
		local _, base = ShowWorld.made(world, client, BASE)
		if not base then
			return
		end
		client:run(function()
			local top = -math.huge
			for _, part in base:GetChildren() do
				if part:IsA("BasePart") then
					assert(part.Anchored, `{part.Name} isn't anchored`)
					assert(
						part.CanCollide
							== (
								part.Name == "Slope"
								or (part.Name == "Lava" and not part:FindFirstChildOfClass("SpecialMesh"))
							),
						`{part.Name} has CanCollide {part.CanCollide}`
					)
					if part.CanCollide then
						top = math.max(top, part.Position.Y)
					end
				end
			end
			highest[math.floor(t)] = top
		end)
	end)
	assert(highest[5] < 0, `something of it is {highest[5]} studs up before it grows`)
	assert(highest[22] > 0.8 * kind.Height, `the grown one is {highest[22]} studs high`)
	for t = 8, 18 do
		assert(highest[t] <= highest[t + 1] + 0.01, `it gets lower at {t}`)
	end
	world:shutdown()
end)

test("nothing that waits for its turn can be seen", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local Timeline = shared(world, "VolcanoTimeline")
	local _, _, over = Timeline.times(Timeline.KINDS[1])
	local far = Vector3.new(3000, 0, 0)
	local bombs = {}
	for index = 1, 12 do
		bombs[index] = {
			At = 23 + 2 * index,
			Seconds = 2,
			Place = far + Vector3.new(60, 0, 10 * index),
			Normal = Vector3.yAxis,
			Size = 3,
			Seed = index,
		}
	end
	play(
		world,
		client,
		{ Strength = 1, Position = far, Bombs = bombs },
		{ tier = "medium", seconds = over },
		function()
			ShowWorld.nothingWaits(world, client, BASE)
		end
	)
	world:assertNoErrors()
	world:shutdown()
end)

test("phones have far less of it, but the same streams", function()
	local most, streams = {}, {}
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		most[tier] = 0
		play(world, client, { Strength = 3 }, { tier = tier, began = 38, seconds = 1 }, function()
			local counts, base = ShowWorld.made(world, client, BASE)
			local total, fronts = 0, 0
			for _, count in counts do
				total += count
			end
			for _, one in base and base:GetDescendants() or {} do
				fronts += if one.Name == "Front" then 1 else 0
			end
			most[tier] = math.max(most[tier], total)
			streams[tier] = fronts
		end)
		world:assertNoErrors()
		world:shutdown()
	end
	expect(streams.low, 5, "the number of streams on a phone")
	expect(streams.high, 5, "the number of streams on a computer")
	assert(most.low < 0.45 * most.high, `a phone has {most.low} of {most.high} instances`)
	assert(most.low < 800, `a phone has {most.low} instances`)
	assert(most.high < 2600, `there are {most.high} instances`)
end)

test("lightning flashes at most three times in a second, and not at all with reduced motion", function()
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		if isReduced then
			client:run(function()
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end)
		end
		local rises, before, camera = {}, 0, nil
		play(world, client, { Strength = 3 }, { tier = "high", began = 20, seconds = 45 }, function(t)
			local _, base = ShowWorld.made(world, client, BASE)
			local storm = base and base:FindFirstChild("Storm")
			local lamp = storm and storm:FindFirstChildWhichIsA("PointLight", true)
			local bright = if lamp then lamp.Brightness else 0
			if bright > before + 0.8 and (not rises[1] or t - rises[#rises] > 0.15) then
				table.insert(rises, t)
			end
			before = bright
			camera = camera or client:run(function()
				return world.game.Workspace.CurrentCamera
			end)
		end)
		if isReduced then
			expect(#rises, 0, "the number of flashes with reduced motion")
		else
			assert(#rises >= 5, `only {#rises} flashes`)
			for index = 4, #rises do
				assert(rises[index] - rises[index - 3] > 1, `four flashes within a second at {rises[index]}`)
			end
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("the camera stays still with reduced motion, and shakes without", function()
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local camera, frame = client:run(function()
			if isReduced then
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end
			local camera = world.game.Workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.new(0, 10, 80)
			return camera, camera.CFrame
		end)
		local seen = ShakeWatch.start(world, client)
		play(world, client, { Strength = 2 }, { tier = "low", seconds = 24 }, function() end)
		if isReduced then
			expect(seen.Turn + seen.Shift, 0, "how far the picture moves with reduced motion")
		else
			assert(seen.Turn > 0.2 and seen.Turn <= 2, `the picture turns by {seen.Turn} degrees`)
			assert(
				client:run(function()
					return (camera.CFrame.Position - frame.Position).Magnitude < 0.01
				end),
				"the camera isn't put back"
			)
		end
		world:shutdown()
	end
end)

test("nothing falls under a roof", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local function flakes()
		local _, base = ShowWorld.made(world, client, BASE)
		return base.Air.Ash.Enabled
	end
	local roof
	play(
		world,
		client,
		{ Strength = 3, Position = Vector3.new(0, 0, -100) },
		{ tier = "high", began = 34, seconds = 6 },
		function(t)
			if t > 36 and not roof then
				assert(flakes(), "no ash falls")
				local eye = client:run(function()
					return world.game.Workspace.CurrentCamera.CFrame.Position
				end)
				roof = ShowWorld.create(world, "Part", {
					Anchored = true,
					Size = Vector3.new(60, 1, 60),
					Position = eye + Vector3.new(0, 8, 0),
					Parent = world.game.Workspace,
				})
			elseif t > 39 then
				assert(not flakes(), "ash falls through the roof")
			end
		end
	)
	assert(roof, "it didn't get that far")
	world:shutdown()
end)

Harness.finish()
