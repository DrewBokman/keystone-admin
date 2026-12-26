--[[
	What a flood does to people: Shared/Surge/FloodBody, FloodCourse and FloodTumble, Services/Surge/WaterPeople and
	WaterCopies, and Client/Effects/Surge/Swim, Carry, Reel and Breath. Tests/FloodMap has the houses and moves bodies
	by what pulls them. Tests/Flood.spec has the flood itself. How any of it feels has to be tried in Studio.
]]

local FloodMap = require("./FloodMap")
local Harness = require("./Harness")
local ShakeWatch = require("./ShakeWatch")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local State = Enum.HumanoidStateType
local test, succeed = Harness.test, ShowWorld.succeed

local LEVEL = Vector3.new(1, 0, 1)
--- States that swimming and tumbling switch off.
local LAND = { "FallingDown", "Freefall", "GettingUp", "Jumping", "Landed", "Running" }

local function shared(world, name)
	return world:require(Harness.find(world.root.proxy, "Shared", name))
end

local function near(actual, wanted, most, what)
	assert(math.abs(actual - wanted) <= most, `{what} is {actual}, not {wanted}`)
end

--- Where the water is at a place in a flood: how high it stands there with its waves, how fast it runs, and how long ago the wave
--- came.
local function waterAt(map, position, t)
	local Timeline, flood = map.Timeline, map.params
	local place = Timeline.frame(flood):PointToObjectSpace(position)
	local since = Timeline.since(flood, place.X, place.Z, t)
	local wave = Timeline.rough(flood, since, t)
		* Timeline.wave(Timeline.swells(flood), place.X, place.Z, t, 3)
	return Timeline.level(flood, since, t) + wave, Timeline.stream(flood, since, t), since
end

--- What a flood of a height is like, for what only does sums.
local function plan(height)
	return { Position = Vector3.zero, Heading = 0, Height = height, Seconds = 30, Reach = 450, Seed = 5 }
end

------------------------------------------------------------------------------------------- the rules

test("what takes the feet away is how fast and how deep the water is, not one of them", function()
	local world = ShowWorld.start()
	local Body = shared(world, "Surge/FloodBody")
	local still, runs = Vector3.zero, Vector3.new(12, 0, 0)
	assert(Body.load(1.6, runs, still) > Body.TOPPLES, "knee-deep water that runs doesn't knock anybody over")
	assert(
		Body.load(3.5, still, Vector3.new(16, 0, 0)) == 0,
		"standing water knocks over whoever walks in it"
	)
	-- It still drifts when it is high and calm, and people walk in all directions there.
	local Timeline = shared(world, "Surge/FloodTimeline")
	local flood = { Position = still, Heading = 0, Height = 18, Seconds = 30, Reach = 450, Seed = 7 }
	local calm = Vector3.new(Timeline.current(flood, 20, Timeline.WARN + 30), 0, 0)
	assert(calm.X > 3, "it doesn't drift")
	for angle = 0, 2 * math.pi, math.pi / 8 do
		for depth = 1, 3.5, 0.5 do
			local walks = Vector3.new(math.cos(angle), 0, math.sin(angle)) * 16 * Body.slows(depth)
			local load = Body.load(depth, calm, walks)
			assert(load < 0.75 * Body.TOPPLES, `walking in {depth} studs of calm water has a load of {load}`)
		end
	end
	assert(Body.load(0.3, runs * 3, still) == 0, "wet shoes are enough")
	assert(Body.load(0.8, Vector3.new(4, 0, 0), still) < Body.UNSTEADY, "a trickle moves people")
	local with = Body.load(1.2, runs, Vector3.new(6, 0, 0))
	local across = Body.load(1.2, runs, Vector3.new(0, 0, 6))
	local against = Body.load(1.2, runs, Vector3.new(-6, 0, 0))
	assert(with < Body.load(1.2, runs, still), "walking with the water doesn't help")
	assert(across > with and against > across, `with it {with}, across it {across}, against it {against}`)
	local before = 1.01
	for depth = 0, 5, 0.25 do
		local slows = Body.slows(depth)
		assert(slows < before and slows > 0.1, `in {depth} studs they walk at {slows}`)
		before = slows
	end
	world:shutdown()
end)

test(
	"the wave is strongest at its foot, does nothing on a roof, and is deadly only when it is high",
	function()
		local world = ShowWorld.start()
		local Body, Timeline = shared(world, "Surge/FloodBody"), shared(world, "Surge/FloodTimeline")
		local usual = plan(18)
		local crest = Timeline.crest(usual)
		local before = 1.01
		for feet = 0, crest * 1.5, 0.5 do
			local hit = Body.reach(usual, feet)
			assert(hit <= before and hit >= 0, `{feet} studs up it hits with {hit}`)
			before = hit
		end
		local middle, isSpray = Body.reach(usual, 0.7 * crest)
		assert(middle < Body.SPRAY and isSpray, "half way up there is more than spray")
		local top, reaches = Body.reach(usual, crest + 3)
		assert(top == 0 and not reaches, "it reaches a roof above it")
		-- A jump is no way out.
		assert(Body.reach(usual, Body.feet(7.2, 0)) > Body.SPRAY, "whoever jumps gets over it")
		for id = 1, 40 do
			local function costs(height)
				return Body.blow(plan(height), 1) * Body.luck(plan(height), id)
			end
			assert(costs(6) < 0.12, `a small one costs {costs(6)}`)
			assert(costs(18) > 0.2 and costs(18) < 0.5, `a usual one costs {costs(18)}`)
			assert(costs(45) > 0.95, `a very high one only costs {costs(45)}`)
		end
		for _, height in { 6, 18, 60 } do
			local seconds = Body.tumbles(plan(height), 1)
			assert(
				seconds >= 1.5 and seconds <= 3,
				`one that is {height} high tumbles them for {seconds} seconds`
			)
		end
		world:shutdown()
	end
)

test("a breath lasts, comes back in some seconds, and slower for the weak", function()
	local world = ShowWorld.start()
	local Body = shared(world, "Surge/FloodBody")
	local function recover(health)
		local air, seconds = 0, 0
		while air < Body.AIR do
			air = Body.breathe(air, false, 0.1, health)
			seconds += 0.1
		end
		return seconds
	end
	local air = Body.AIR
	for _ = 1, 140 do
		air = Body.breathe(air, true, 0.1, 1)
	end
	near(air, 1, 0.05, "what is left after 14 seconds")
	assert(recover(1) > 2 and recover(1) < 5, `it takes {recover(1)} seconds`)
	assert(recover(0.1) > 1.8 * recover(1), "it isn't slower for the weak")
	-- With god mode both are infinite.
	assert(recover(math.huge / math.huge) < 5, "whoever can't be hurt never breathes again")
	world:shutdown()
end)

test("nobody is turned over with less motion, and everybody is upright in the end", function()
	local world = ShowWorld.start()
	local Tumble = shared(world, "Surge/FloodTumble")
	for _, isCalm in { false, true } do
		for seed = 1, 12 do
			local way = Vector3.new(math.cos(seed), 0, math.sin(seed))
			local tumble = {
				Began = 0,
				Seconds = 2.4,
				Strength = 1,
				IsShallow = false,
				From = CFrame.Angles(0, seed, 0),
				To = Tumble.settled(way, false),
				Way = way,
				Seed = seed,
				IsCalm = isCalm,
			}
			local lowest, deepest = 1, 0
			for t = 0, 2.4, 0.02 do
				local rotation = Tumble.rotation(tumble, t)
				assert(rotation.X == rotation.X, "it turns to nowhere")
				lowest = math.min(lowest, rotation.UpVector.Y)
				deepest = math.max(deepest, Tumble.depth(tumble, t))
			end
			near(Tumble.rotation(tumble, 0).UpVector.Y, 1, 0.1, "how upright they begin")
			near(Tumble.rotation(tumble, 2.4).UpVector.Y, 1, 0.01, "how upright they are in the end")
			assert(deepest > 4 and deepest < 11, `they are dragged {deepest} studs down`)
			if isCalm then
				assert(lowest > 0.5, `with less motion they lean by {lowest}`)
			else
				assert(lowest < -0.8, `they never turn over, only to {lowest}`)
			end
			local lies = Tumble.settled(way, true)
			near(lies.UpVector:Dot(way), 1, 0.01, "how much the head shows the way of the water")
		end
	end
	world:shutdown()
end)

test("water runs around whatever stands in it, and nobody is pressed against a wall or into it", function()
	local map = FloodMap.new()
	local world = map.world
	local Course = shared(world, "Surge/FloodCourse")
	local Readings = world:require(world.root.proxy.Server.Services.Readings)
	local workspace = world.game.Workspace
	local function cast(from, way)
		return workspace:Raycast(from, way, Readings.SolidParams())
	end
	local function isInside(place)
		return math.abs(place.X) < 13 and math.abs(place.Z) < 13
	end
	local around, still = 0, 0
	for z = -16, 16 do
		for _, speed in { 6, 18, 42 } do
			local place, velocity = Vector3.new(-50, 5, z), Vector3.new(speed, 0, 0)
			local way = Course.new()
			local at, quiet = 0, 0
			while at < 90 / speed + 12 and place.X < 40 do
				at += 0.1
				local flow, normal, distance =
					Course.around(way, cast, place, Vector3.new(speed, 0, 0), at, 1.3)
				near(flow.Y, 0, 0.001, "how much it turns up")
				assert(flow.Magnitude <= speed + 0.01, `it runs at {flow.Magnitude} there`)
				velocity = velocity:Lerp(flow, 1 - math.exp(-3 * 0.1))
				if normal and distance < 1.6 then
					velocity -= normal * math.min(velocity:Dot(normal), 0)
				end
				-- The way itself never goes through anything.
				local hit = cast(place, velocity * 0.1)
				velocity = if hit then Vector3.zero else velocity
				place += velocity * 0.1
				assert(not isInside(place), `they are in the house at {place}`)
				quiet = if velocity.Magnitude < 0.15 * speed then quiet + 0.1 else 0
				still = math.max(still, quiet)
			end
			assert(place.X >= 40, `from {z} at {speed} they only get to {place}`)
			around += 1
		end
	end
	assert(around == 99 and still < 1.2, `somebody hangs at the wall for {still} seconds`)
	-- Behind the house it is calm, and next to it isn't.
	local flow = Vector3.new(30, 0, 0)
	assert(Course.lee(cast, Vector3.new(16, 5, 0), flow) < 0.5, "it runs as fast behind the house")
	near(Course.lee(cast, Vector3.new(16, 5, 30), flow), 1, 0.001, "how fast it is next to it")
	near(Course.lee(cast, Vector3.new(-16, 5, 0), flow), 1, 0.001, "how fast it is in front of it")
	-- The end of the map.
	assert(Course.hasGround(cast, Vector3.new(400, 5, 0), flow, 300), "there is no ground on the map")
	assert(not Course.hasGround(cast, Vector3.new(490, 5, 0), flow, 300), "they are taken off the map")
	world:shutdown()
end)

----------------------------------------------------------------------------------------- in the wave

--- What a body did in a flood, watched in every step.
local function watch(map, body)
	local seen = { Tumbled = 0, Over = 1, Swam = 0, Lay = 0, Deepest = 0, Worst = 0, Least = 100, Path = {} }
	return seen,
		function(t)
			local player = body.Player
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if not root then
				return
			end
			local state = player.Character.Humanoid:GetState()
			local place = map.Timeline.frame(map.params):PointToObjectSpace(root.Position)
			local since = map.Timeline.since(map.params, place.X, place.Z, t)
			local surface = if since < 0 then 0 else map.Timeline.level(map.params, since, t)
			if state == State.Physics then
				if surface > 5 then
					seen.Tumbled += FloodMap.STEP
					seen.Deepest = math.max(seen.Deepest, surface - place.Y)
				else
					seen.Lay += FloodMap.STEP
				end
				seen.Over = math.min(seen.Over, root.CFrame.UpVector.Y)
			elseif state == State.Swimming then
				seen.Swam += FloodMap.STEP
			end
			local isIn = math.abs(root.Position.X) < 12.5 and math.abs(root.Position.Z) < 12.5
			assert(not isIn or root.Position.Y > 22, `he is in the house at {root.Position}`)
			assert(root.Position.Y > 0.3, `he is in the ground at {root.Position}`)
			seen.Least = math.min(seen.Least, body.Health())
			table.insert(seen.Path, root.Position)
		end
end

for _, newJoints in { false, true } do
	test(
		`somebody in the open is run over, tumbled, dragged under, swims, and walks away, {if newJoints
			then "with new joints"
			else "with old ones"}`,
		function()
			local map = FloodMap.new({ newJoints = newJoints })
			local bob = map.join(map.people.bob, -60, 2)
			local character = bob.Player.Character
			local function joints()
				local count = 0
				for _, one in character:GetDescendants() do
					if
						one:IsA("Motor6D")
						or one:IsA("AnimationConstraint")
						or one:IsA("BallSocketConstraint")
					then
						assert(one.Enabled, `{one.Name} is off`)
						count += 1
					end
				end
				return count
			end
			local before = joints()
			map.flood("flood 18 5")
			local arrives = map.arrival(bob.Root().Position)
			local seen, look = watch(map, bob)
			map.liveTo(arrives + 0.5, look)
			assert(bob.Health() < 85 and bob.Health() > 45, `the wave leaves him {bob.Health()} health`)
			-- For a moment nothing helps.
			bob.Walk(Vector3.new(-1, 0, 0))
			map.liveTo(arrives + 1, look)
			assert(bob.Velocity.X > 15, `he gets away against it, at {bob.Velocity}`)
			bob.Walk(nil)
			map.liveTo(select(3, map.Timeline.times(map.params)) + 3, look)
			assert(seen.Tumbled >= 1.4 and seen.Tumbled < 3.4, `he tumbles for {seen.Tumbled} seconds`)
			assert(seen.Over < -0.5, `he never turns over, only to {seen.Over}`)
			assert(seen.Deepest > 5, `he is only dragged {seen.Deepest} studs under`)
			assert(seen.Swam > 15, `he only swims for {seen.Swam} seconds`)
			assert(seen.Lay > 1, `the last of the water doesn't lay him down, only for {seen.Lay} seconds`)
			assert(seen.Least > 25, `whoever does nothing has {seen.Least} health left`)
			local furthest = 0
			for _, place in seen.Path do
				furthest = math.max(furthest, place.X)
			end
			assert(furthest > 60, `he only gets to {furthest}, in front of the house`)
			assert(bob.Root().Position.X < furthest - 40, "the water doesn't pull him back")
			assert(character.Humanoid:GetState() == State.Running, "he doesn't get up")
			assert(joints() == before, "he lost a joint")
			local mover, turner = bob.Movers()
			assert(not mover.Enabled and not turner.Enabled, "something still moves him")
			map.world:assertNoErrors()
			map.world:shutdown()
		end
	)
end

test("with no it is the same without any harm", function()
	local map = FloodMap.new()
	local bob = map.join(map.people.bob, -60, 2)
	map.flood("flood 18 5 no")
	local seen, look = watch(map, bob)
	map.liveTo(map.arrival(bob.Root().Position) + 12, look)
	assert(seen.Tumbled > 1.4 and seen.Over < -0.5, "nothing tumbles him")
	assert(bob.Root().Position.X > 40, "nothing carries him")
	assert(seen.Least == 100, `he has {seen.Least} health`)
	local gui = bob.Client:run(function()
		return bob.Player.PlayerGui:FindFirstChild("KeystoneBreath")
	end)
	assert(not gui, "somebody who can't drown sees how much air they have")
	map.world:shutdown()
end)

test(
	"on a high roof nothing happens, behind a house it is a little better, and jumping doesn't help",
	function()
		local map = FloodMap.new({
			build = function(world)
				ShowWorld.create(world, "Part", {
					Name = "Tower",
					Anchored = true,
					Size = Vector3.new(16, 30, 16),
					Position = Vector3.new(-60, 15, -80),
					Parent = world.game.Workspace,
				})
			end,
		})
		local people = map.people
		local roof = map.join(people.bob, -60, -80, 30)
		-- These have no device here, so only the server says what happens to them.
		ShowWorld.put(people.mod, 17, 0)
		ShowWorld.put(people.other, -60, 60)
		ShowWorld.put(people.admin, -60, 70, 6)
		local before = roof.Root().Position
		map.flood("flood 18 5")
		map.liveTo(map.arrival(Vector3.new(17, 3, 0)) + 0.4)
		assert(roof.Health() == 100, "the wave hits somebody on a tower")
		assert((roof.Root().Position - before).Magnitude < 0.5, `it moves them to {roof.Root().Position}`)
		local open, behind, jumps =
			people.other.Character.Humanoid.Health,
			people.mod.Character.Humanoid.Health,
			people.admin.Character.Humanoid.Health
		assert(open < 80, `in the open somebody still has {open}`)
		assert(behind > open + 10, `behind the house they have {behind}, and in the open {open}`)
		assert(jumps < 90, `whoever jumps still has {jumps}`)
		map.world:shutdown()
	end
)

test("a device that doesn't let the water take its player only makes it worse", function()
	local map = FloodMap.new()
	local people = map.people
	local honest = map.join(people.bob, -60, 60)
	-- He says that he stands there, and says nothing else.
	ShowWorld.put(people.mod, -60, 64)
	map.flood("flood 18 5")
	local before = people.mod.Character.HumanoidRootPart.Position
	map.liveTo(map.arrival(before) + 12)
	assert((people.mod.Character.HumanoidRootPart.Position - before).Magnitude < 0.1, "the server moved him")
	local liar = people.mod.Character.Humanoid.Health
	assert(honest.Health() > 45, `whoever lets go has {honest.Health()}`)
	-- One is luckier with the wave than the other, in every flood.
	local Body = shared(map.world, "FloodBody")
	local function unlucky(player)
		return 100 * Body.blow(map.params, 1) * (Body.luck(map.params, player.UserId) - 1)
	end
	local cheats, lets = liar + unlucky(people.mod), honest.Health() + unlucky(people.bob)
	assert(cheats < lets - 5, `whoever cheats has {cheats} but for luck, whoever doesn't {lets}`)
	map.world:shutdown()
end)

test("the wave hurts those who rank below whoever ran it, once, and nobody who is protected", function()
	local map = FloodMap.new()
	local people = map.people
	ShowWorld.put(people.owner, -60, 80)
	ShowWorld.put(people.mod, -60, 84)
	ShowWorld.put(people.bob, -60, 88)
	ShowWorld.put(people.other, -60, 92)
	succeed(map.world, people.owner, "god bob")
	map.flood("flood 18 5", people.admin)
	local arrives = map.arrival(Vector3.new(-60, 3, 86))
	map.liveTo(arrives + 0.6)
	local function health(player)
		return player.Character.Humanoid.Health
	end
	assert(health(people.owner) == 100, "it hurts somebody above whoever ran it")
	assert(health(people.other) == 100, "it hurts an equal")
	assert(health(people.bob) > 100, "god mode doesn't protect")
	local once = health(people.mod)
	assert(once < 80 and once > 45, `somebody below has {once}`)
	map.world:shutdown()
end)

test("whoever sits, flies, is frozen or anchored is neither moved nor hit", function()
	for _, how in { "freeze bob", "fly bob", "jail bob", "sit" } do
		local map = FloodMap.new()
		local bob = map.join(map.people.bob, -60, 70)
		if how == "sit" then
			local seat = ShowWorld.create(map.world, "Seat", {
				Anchored = true,
				Size = Vector3.new(2, 1, 2),
				Position = Vector3.new(-60, 0.5, 70),
				Parent = map.world.game.Workspace,
			})
			seat:Sit(bob.Player.Character.Humanoid)
			bob.Client:run(function()
				bob.Player.Character.Humanoid.Sit = true
			end)
		else
			succeed(map.world, map.people.owner, how)
		end
		map.live(0.5)
		local before = bob.Root().Position
		map.flood("flood 18 5")
		map.liveTo(map.arrival(before) + 2.5)
		assert(bob.Health() >= 100, `after "{how}" he has {bob.Health()}`)
		local mover = bob.Movers()
		assert(not (mover and mover.Enabled), `after "{how}" the water moves him`)
		map.world:assertNoErrors()
		map.world:shutdown()
	end
end)

test("knee-deep water that runs knocks somebody over, and deep water that stands doesn't", function()
	local map = FloodMap.new({
		town = false,
		build = function(world)
			-- The water still runs when it gets on the first one. On the second there are two to three studs in the end, and the
			-- third stays dry.
			for z, height in { [0] = 13.6, [80] = 15.4, [130] = 26 } do
				ShowWorld.create(world, "Part", {
					Name = "Deck",
					Anchored = true,
					Size = Vector3.new(500, height, 40),
					Position = Vector3.new(100, height / 2, z),
					Parent = world.game.Workspace,
				})
			end
		end,
	})
	local bob = map.join(map.people.bob, 0, 0, 13.6)
	map.flood("flood 18 20")
	local fell, fast, walked = 0, 0, 0
	local wasLimp = false
	local arrives = map.arrival(bob.Root().Position)
	map.liveTo(arrives + 13, function()
		local isLimp = bob.Player.Character.Humanoid:GetState() == State.Physics
		if isLimp and not wasLimp then
			fell += 1
		end
		wasLimp = isLimp
		fast = math.max(fast, bob.Velocity.Magnitude)
	end)
	assert(fell >= 1 and fell <= 5, `the running water knocks him over {fell} times`)
	assert(bob.Health() == 100, `that costs him {100 - bob.Health()}`)
	map.liveTo(arrives + 24)
	fell = 0
	-- Whoever swims goes on swimming in such water, so he has to come from where he stood.
	bob.Player.Character:PivotTo(CFrame.new(100, 29, 130))
	map.live(1)
	bob.Walk(Vector3.new(0, 0, 1))
	bob.Player.Character:PivotTo(CFrame.new(100, 18.4, 65))
	map.live(2, function()
		local state = bob.Player.Character.Humanoid:GetState()
		assert(state ~= State.Physics, "it knocks him over when it stands")
		if state ~= State.Swimming then
			walked = math.max(walked, math.abs(bob.Velocity.Z))
		end
	end)
	assert(walked > 3 and walked < 13, `in so much water he walks at {walked}`)
	assert(bob.Player.Character.Humanoid.WalkSpeed == 16, "his walking speed was changed")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("in the rush they can steer and hold on, swim up to a roof in time, and jump out onto it", function()
	local map = FloodMap.new({
		build = function(world)
			ShowWorld.create(world, "Part", {
				Name = "Roof",
				Anchored = true,
				Size = Vector3.new(30, 17, 30),
				Position = Vector3.new(170, 8.5, 90),
				Parent = world.game.Workspace,
			})
		end,
	})
	local bob = map.join(map.people.bob, -60, 40)
	map.flood("flood 18 20")
	local arrives = map.arrival(bob.Root().Position)
	map.liveTo(arrives + 3)
	-- Along the water and across it, since every flood comes from a slightly different side.
	local frame = map.Timeline.frame(map.params)
	local from = frame:PointToObjectSpace(bob.Root().Position)
	bob.Walk(Vector3.new(0, 0, 1))
	map.live(1)
	local went = frame:PointToObjectSpace(bob.Root().Position) - from
	assert(went.Z > 1.5 and went.Z < 9, `in a second in the rush he gets {went.Z} studs to the side`)
	assert(went.X > 12, "he stops the water")
	bob.Walk(Vector3.new(-1, 0, 0))
	map.live(1)
	assert(bob.Velocity.X > 8, `he swims against the rush, at {bob.Velocity.X}`)
	-- Later it is calm enough to get to the roof, where there is hardly any water.
	map.liveTo(arrives + 17)
	bob.Player.Character:PivotTo(CFrame.new(150, 16, 90))
	bob.Walk(Vector3.new(1, 0, 0))
	bob.Client:holdJump(true)
	local place, isUp = nil, false
	map.live(3, function()
		place = bob.Root().Position
		if not isUp and place.X > 160 and place.X < 180 and place.Y > 19.9 and place.Y < 20.2 then
			isUp = true
			bob.Walk(nil)
			bob.Client:holdJump(false)
		end
	end)
	assert(isUp and place.Y > 19.5, `he doesn't get onto the roof, but to {place}`)
	assert(
		bob.Client:run(function()
			return bob.Player.Character.Humanoid:GetStateEnabled(State.Freefall)
		end),
		"he can't fall up there"
	)
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("whoever the water leaves in a yard without a way out is put back, and nobody else is", function()
	local map = FloodMap.new()
	local people = map.people
	map.flood("flood 18 5")
	map.liveTo(map.arrival(Vector3.new(0, 3, 260)) + 8)
	ShowWorld.put(people.bob, 0, 260, 14)
	ShowWorld.put(people.mod, 40, 120, 14)
	map.live(1)
	local _, _, gone, over = map.Timeline.times(map.params)
	map.liveTo(gone - 6)
	ShowWorld.put(people.bob, 0, 260)
	ShowWorld.put(people.mod, 40, 120)
	map.liveTo(over)
	local place = people.bob.Character.HumanoidRootPart.Position
	assert((place * LEVEL - Vector3.new(0, 0, 260)).Magnitude > 30, `he is still in there at {place}`)
	assert(place.Y < 5, `he is {place.Y} up`)
	local other = people.mod.Character.HumanoidRootPart.Position
	near(other.X, 40, 1, "where somebody in the open is")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

---------------------------------------------------------------------------------- honest people and others

local function build(world, name, size, position)
	ShowWorld.create(world, "Part", {
		Name = name,
		Anchored = true,
		Size = size,
		Position = position,
		Parent = world.game.Workspace,
	})
end

test("nobody stays locked in a yard, whether they run around or the flood is stopped", function()
	for _, isStopped in { false, true } do
		local map = FloodMap.new()
		local bob = map.people.bob
		map.flood("flood 18 5")
		map.liveTo(map.arrival(Vector3.new(0, 3, 260)) + 8)
		ShowWorld.put(bob, 0, 260, 14)
		map.live(1)
		if isStopped then
			succeed(map.world, map.people.owner, "stopflood")
		else
			map.liveTo(select(3, map.Timeline.times(map.params)) - 6)
		end
		local angle = 0
		map.live(18, function()
			local place = bob.Character.HumanoidRootPart.Position
			if (place * LEVEL - Vector3.new(0, 0, 260)).Magnitude < 16 then
				angle += 1.2 * FloodMap.STEP
				ShowWorld.put(bob, 11 * math.cos(angle), 260 + 11 * math.sin(angle))
			end
		end)
		local place = bob.Character.HumanoidRootPart.Position
		assert((place * LEVEL - Vector3.new(0, 0, 260)).Magnitude > 30, `he is still in there at {place}`)
		map.world:assertNoErrors()
		map.world:shutdown()
	end
end)

test("nobody drowns in a closed room, where air is left below the ceiling", function()
	local map = FloodMap.new({
		town = false,
		build = function(world)
			build(world, "Room", Vector3.new(20, 1, 20), Vector3.new(-60, 10.5, 0))
			for _, side in { -1, 1 } do
				build(world, "Room", Vector3.new(1, 10, 20), Vector3.new(-60 + 10 * side, 5, 0))
				build(world, "Room", Vector3.new(20, 10, 1), Vector3.new(-60, 5, 10 * side))
			end
		end,
	})
	local bob = map.join(map.people.bob, -60, 0)
	map.flood("flood 18 25")
	map.liveTo(map.arrival(bob.Root().Position) + 4)
	local before = bob.Health()
	map.live(22)
	local place = bob.Root().Position
	assert(math.abs(place.X + 60) < 10 and place.Y < 10, `he isn't in the room any more, but at {place}`)
	assert(bob.Health() == before, `in the room he goes from {before} to {bob.Health()}`)
	map.world:shutdown()
end)

test(
	"whoever the water can't move isn't hurt for that, and what only could move them is no excuse",
	function()
		local function constraint(world, root, className, isEnabled, isTheirs)
			local other = ShowWorld.create(world, "Part", {
				Anchored = true,
				CanCollide = false,
				Position = Vector3.new(-60, 60, 70),
				Parent = world.game.Workspace,
			})
			local at = ShowWorld.create(world, "Attachment", { Parent = root })
			local away = ShowWorld.create(world, "Attachment", { Parent = other })
			ShowWorld.create(world, className, {
				Attachment0 = if isTheirs then at else away,
				Attachment1 = if isTheirs then away else at,
				Enabled = isEnabled,
				Parent = root,
			})
		end
		for name, case in
			{
				[";float"] = { Line = "float bob", IsLeft = true },
				[";noclip"] = { Line = "noclip bob", IsLeft = true },
				["a black hole that has swallowed him"] = { Effect = "Devour", IsLeft = true },
				["what the game holds him with"] = { Joint = { "AlignPosition", true, true }, IsLeft = true },
				[";bounce"] = { Line = "bounce bob" },
				["something of the game that is off"] = { Joint = { "LinearVelocity", false, true } },
				["a pet"] = { Joint = { "AlignPosition", true, false } },
				["what only holds him as the wave comes"] = {
					Joint = { "LinearVelocity", false, true },
					Holds = 0.25,
				},
			}
		do
			local map = FloodMap.new({ town = false })
			local bob = map.join(map.people.bob, -60, 70)
			if case.Line then
				succeed(map.world, map.people.owner, case.Line)
			elseif case.Effect then
				local Effects = map.world:require(map.world.root.proxy.Server.Effects)
				Effects.Start(map.people.bob, case.Effect, function() end, false, {
					Limits = { Any = true, FreeAir = true },
				})
			else
				constraint(map.world, bob.Root(), table.unpack(case.Joint))
			end
			map.live(0.4)
			map.flood("flood 18 14")
			local arrives = map.arrival(bob.Root().Position)
			if case.IsLeft then
				-- Longer than a breath.
				map.liveTo(arrives + 20)
				assert(bob.Health() == 100, `with {name} he has {bob.Health()}`)
			else
				local joint = bob.Root():FindFirstChildWhichIsA("LinearVelocity")
				map.liveTo(arrives + 4, function(t)
					if case.Holds then
						joint.Enabled = math.abs(t - arrives) < case.Holds
					end
				end)
				local x = bob.Root().Position.X
				assert(x > 0, `with {name} the water only takes him to {x}`)
				assert(bob.Health() > 45 and bob.Health() < 85, `with {name} he has {bob.Health()}`)
			end
			map.world:assertNoErrors()
			map.world:shutdown()
		end
	end
)

test("on a phone the button for jumping stays there, swims up and gets out", function()
	local map = FloodMap.new({ town = false, platform = "touch" })
	local bob = map.join(map.people.bob, -60, 70)
	local humanoid = bob.Player.Character.Humanoid
	map.flood("flood 18 20 no")
	local arrives = map.arrival(bob.Root().Position)
	-- Roblox takes the button away in the moment in which this is off.
	local function hasButton()
		return bob.Client:run(function()
			return humanoid:GetStateEnabled(State.Jumping)
		end)
	end
	map.liveTo(arrives + 7, function()
		assert(hasButton(), "there is no button for jumping")
	end)
	bob.Player.Character:PivotTo(CFrame.new(60, 5, 70))
	bob.Client:holdJump(true)
	-- Over the water, since every flood has other waves.
	local highest = -math.huge
	map.live(4, function(t)
		assert(hasButton(), "there is no button for jumping while he swims up")
		local place = bob.Root().Position
		highest = math.max(highest, place.Y - waterAt(map, place, t))
	end)
	assert(highest > 2.8 and highest < 5.5, `he gets {highest} studs over the water`)
	assert(bob.Jumps == 0, `he jumped {bob.Jumps} times out of a swim`)
	bob.Client:holdJump(false)
	map.live(2)
	assert(humanoid:GetState() == State.Swimming, "he doesn't swim any more")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("a jump out of the water is as high with little gravity, and is no force field", function()
	for _, gravity in { 40, 196.2 } do
		local map = FloodMap.new({ town = false })
		map.world.game.Workspace.Gravity = gravity
		local bob = map.join(map.people.bob, -60, 70)
		map.flood("flood 18 20 no")
		map.liveTo(map.arrival(bob.Root().Position) + 14)
		bob.Client:holdJump(true)
		local highest = -math.huge
		map.live(4, function(t)
			local place = bob.Root().Position
			highest = math.max(highest, place.Y - waterAt(map, place, t))
			for _, child in bob.Player.Character:GetChildren() do
				assert(not child:IsA("ForceField"), "whoever jumps in the water can't be hurt")
			end
		end)
		assert(
			highest > 2.8 and highest < 5.5,
			`with a gravity of {gravity} he gets {highest} studs over the water`
		)
		map.world:shutdown()
	end
end)

test("whoever was knocked over in shallow water gets up again and doesn't swim in it", function()
	local map = FloodMap.new({
		town = false,
		build = function(world)
			-- Low enough that the water there takes everybody's feet away, whatever the flood is like, and wide enough that
			-- it carries nobody over the side, where it is deep.
			build(world, "Deck", Vector3.new(500, 14, 240), Vector3.new(100, 7, 0))
		end,
	})
	local bob = map.join(map.people.bob, 0, 0, 14)
	map.flood("flood 18 20")
	local Body = shared(map.world, "FloodBody")
	local fell, swam = false, 0
	map.liveTo(map.arrival(bob.Root().Position) + 20, function(t)
		local state = bob.Player.Character.Humanoid:GetState()
		fell = fell or state == State.Physics
		local surface, speed, since = waterAt(map, bob.Root().Position, t)
		local depth = surface - 14
		-- Water that would take his feet away again at once carries him for a little longer.
		local load = Body.load(depth, Vector3.new(speed, 0, 0), Vector3.zero)
		local isLow = since > 0 and depth < (if load < Body.UNSTEADY then 2.4 else 1.7)
		swam += if isLow and state == State.Swimming then FloodMap.STEP else 0
	end)
	assert(fell, "nothing knocks him over")
	assert(math.abs(bob.Root().Position.Z) < 120, "he isn't on the deck any more")
	assert(swam < 0.3, `he swims for {swam} seconds where the water isn't up to his hips`)
	map.world:shutdown()
end)

test("whoever comes to life in the flood isn't lost beyond the end of the map", function()
	local map = FloodMap.new({ town = false })
	local bob = map.people.bob
	map.flood("flood 18 5")
	map.liveTo(map.arrival(Vector3.new(400, 3, 0)) + 4)
	map.world:await(function()
		bob:LoadCharacter()
	end)
	map.live(0.5)
	local _, _, gone = map.Timeline.times(map.params)
	-- The floor ends at 500.
	bob.Character:PivotTo(CFrame.new(530, 17, 0))
	map.liveTo(gone - 1)
	local place = bob.Character.HumanoidRootPart.Position
	assert(place.X < 500, `the water leaves him at {place}`)
	map.world:shutdown()
end)

test("being elsewhere for a moment is no way around the wave", function()
	local map = FloodMap.new({ town = false })
	local cheat = map.people.mod
	ShowWorld.put(cheat, -200, 0)
	map.flood("flood 18 20")
	local steps = 0
	map.liveTo(map.arrival(Vector3.new(-200, 3, 0)) - 0.2)
	map.live(1.2, function()
		steps += 1
		ShowWorld.put(cheat, if steps // 3 % 2 == 0 then -200 else -186, 0)
	end)
	assert(cheat.Character.Humanoid.Health < 85, "whoever jumps to and fro isn't hit by the wave")
	map.world:shutdown()
end)

test("being thrown against a wall hurts, and a gap in the connection right before it doesn't", function()
	for _, hasGap in { false, true } do
		local map = FloodMap.new({
			town = false,
			build = function(world)
				build(world, "Wall", Vector3.new(2, 30, 60), Vector3.new(0, 15, 100))
			end,
		})
		local bob = map.people.bob
		-- Over the water, so that nothing has hit him before.
		ShowWorld.put(bob, -40, 100, 60)
		map.flood("flood 18 20")
		map.liveTo(map.arrival(Vector3.new(-40, 3, 100)) + 1.6)
		local steps = 0
		-- Thirty studs a second, and then he either stays there, or nothing is heard until he has gone past it.
		map.live(1.8, function()
			steps += 1
			if steps <= 34 then
				bob.Character:PivotTo(CFrame.new(-40 + steps, 12, 100 + 0.01 * steps))
			elseif not hasGap then
				bob.Character:PivotTo(CFrame.new(-6, 12, 100 + 0.02 * steps))
			elseif steps > 46 then
				bob.Character:PivotTo(CFrame.new(-6, 12, 100 + steps - 34))
			end
		end)
		local health = bob.Character.Humanoid.Health
		if hasGap then
			assert(health == 100, `a gap costs him {100 - health}`)
		else
			assert(health < 96 and health > 60, `the wall costs him {100 - health}`)
		end
		map.world:shutdown()
	end
end)

---------------------------------------------------------------------------------- nothing is left over

local function humanoidOf(body)
	return body.Client:run(function()
		local humanoid = body.Player.Character.Humanoid
		local states = {}
		for _, name in LAND do
			states[name] = humanoid:GetStateEnabled(State[name])
		end
		return states, humanoid:GetState()
	end)
end

test("flying, dying and stopping in the middle of a tumble leave the humanoid as it was", function()
	for _, how in { "fly bob", "freeze bob", "stopflood", "kill bob", "gravity" } do
		local map = FloodMap.new()
		local bob = map.join(map.people.bob, -60, 70)
		local character = bob.Player.Character
		-- What Roblox gives every avatar, with how it falls.
		local animate = ShowWorld.create(map.world, "LocalScript", { Name = "Animate", Disabled = true })
		local fall = ShowWorld.create(map.world, "StringValue", { Name = "fall", Parent = animate })
		ShowWorld.create(map.world, "Animation", { AnimationId = "rbxassetid://1", Parent = fall })
		animate.Parent = character
		if not character.Humanoid:FindFirstChild("Animator") then
			ShowWorld.create(map.world, "Animator", { Parent = character.Humanoid })
		end
		local function flails()
			return bob.Client:run(function()
				local count = 0
				for _, track in character.Humanoid:GetPlayingAnimationTracks() do
					count += if track.Priority == Enum.AnimationPriority.Action then 1 else 0
				end
				return count
			end)
		end
		bob.Client:run(function()
			character.Humanoid:SetStateEnabled(State.FallingDown, false)
		end)
		local before = humanoidOf(bob)
		map.flood("flood 18 5 no")
		map.liveTo(map.arrival(bob.Root().Position) + 0.8)
		local during, state = humanoidOf(bob)
		assert(state == State.Physics and not during.GettingUp, "he isn't tumbled")
		assert(flails() == 1, "he doesn't flail")
		if how == "gravity" then
			-- Something of the server holds the body, as a gravity gun does.
			local pull = ShowWorld.create(map.world, "AlignPosition", { Parent = bob.Root() })
			local at = ShowWorld.create(map.world, "Attachment", { Parent = bob.Root() })
			pull.Attachment0 = at
		else
			succeed(map.world, map.people.owner, how)
		end
		map.live(if how == "stopflood" then 3 else 0.4)
		local after = humanoidOf(bob)
		for name, isEnabled in before do
			assert(after[name] == isEnabled, `after "{how}" {name} is {after[name]}`)
		end
		local mover, turner = bob.Movers()
		assert(
			not (mover and mover.Enabled) and not (turner and turner.Enabled),
			`after "{how}" he is still moved`
		)
		assert(flails() == 0, `after "{how}" he still flails`)
		map.world:assertNoErrors()
		map.world:shutdown()
	end
end)

test("a second flood right after the first one does the same, and leaves as little", function()
	local map = FloodMap.new()
	local bob = map.join(map.people.bob, -60, 70)
	local before = ShowWorld.snapshot(map.world, bob.Client)
	for round = 1, 2 do
		bob.Player.Character:PivotTo(CFrame.new(-60, 3, 70))
		bob.Player.Character.Humanoid.Health = 100
		map.flood("flood 18 5")
		local seen, look = watch(map, bob)
		map.liveTo(map.arrival(bob.Root().Position) + 4, look)
		assert(seen.Tumbled > 1.4, `the wave of round {round} doesn't tumble him`)
		succeed(map.world, map.people.owner, "stopflood")
		map.live(2.5)
	end
	map.live(9)
	for _, player in map.people do
		player.Character.Humanoid.Health = 100
	end
	bob.Player.Character:PivotTo(CFrame.new(-60, 3, 70))
	map.live(0.2)
	ShowWorld.same(before, ShowWorld.snapshot(map.world, bob.Client))
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test(
	"whoever is fast swims fast, joining late finds the water as it is, and a new life has a full breath",
	function()
		local map = FloodMap.new({ town = false })
		local world, owner = map.world, map.people.owner
		local bob = map.join(map.people.bob, -60, 70)
		map.flood("flood 18 40")
		map.liveTo(map.arrival(bob.Root().Position) + 25)
		-- Somebody who joins now is in calm water at once, and nothing hits them.
		world:await(function()
			map.people.mod:LoadCharacter()
		end)
		local late = map.join(map.people.mod, 60, 90)
		late.Client:run(function()
			late.Player.Character.Humanoid.Health = 100
		end)
		map.live(3)
		near(late.Root().Position.Y, 17, 2.5, "how high somebody floats who joined late")
		assert(late.Health() >= 100, `the wave that is long gone took him down to {late.Health()}`)
		assert(late.Player.Character.Humanoid:GetState() == State.Swimming, "he doesn't swim")
		local function speed()
			local from = bob.Root().Position
			bob.Walk(Vector3.new(0, 0, -1))
			map.live(1.5)
			local way = math.abs(bob.Root().Position.Z - from.Z) / 1.5
			bob.Walk(nil)
			map.live(0.5)
			return way
		end
		local usual = speed()
		assert(usual > 7 and usual < 16, `he swims at {usual}`)
		succeed(world, owner, "speed bob 40")
		map.live(0.3)
		assert(speed() > 1.7 * usual, "speed doesn't help in the water")
		near(bob.Player.Character.Humanoid.WalkSpeed, 40, 0.01, "his speed")
		-- Under water until nearly nothing is left, and then somewhere else as somebody new.
		local function under(seconds)
			for _ = 1, seconds * 10 do
				bob.Player.Character:PivotTo(CFrame.new(-60, 5, 70))
				bob.Player.Character.HumanoidRootPart.Anchored = false
				world:run(0.1)
			end
		end
		bob.Player.Character.Humanoid.Health = 100
		under(13)
		world:await(function()
			bob.Player:LoadCharacter()
		end)
		world:run(0.2)
		bob.Player.Character.Humanoid.Health = 100
		under(8)
		assert(bob.Health() >= 100, `after a respawn he still has the old breath, and {bob.Health()} left`)
		world:assertNoErrors()
		world:shutdown()
	end
)

--- How many degrees the picture is tilted at most, with a camera that Roblox sets anew in every frame.
local function rollOf(map, body)
	local seen = { Most = 0 }
	body.Client:run(function()
		local RunService = map.world.game:GetService("RunService")
		local workspace = map.world.game.Workspace
		RunService:BindToRenderStep("TestCamera", Enum.RenderPriority.Camera.Value, function()
			workspace.CurrentCamera.CFrame = CFrame.lookAlong(body.Root().Position, Vector3.xAxis)
		end)
		RunService:BindToRenderStep("TestLook", Enum.RenderPriority.Last.Value, function()
			local right = workspace.CurrentCamera.CFrame.RightVector
			seen.Most = math.max(seen.Most, math.deg(math.asin(math.clamp(math.abs(right.Y), 0, 1))))
		end)
	end)
	return seen
end

test("the view rolls while they are tumbled, is level afterwards, and still with less motion", function()
	for _, isReduced in { false, true } do
		local map = FloodMap.new()
		local bob = map.join(map.people.bob, -60, 70)
		bob.Client:run(function()
			local keystone = map.world.game.ReplicatedStorage.Keystone
			bob.Client:require(keystone.Client.Theme.Motion).Reduced:set(isReduced)
			map.world.game.Workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
		end)
		map.flood("flood 18 20 no")
		local arrives = map.arrival(bob.Root().Position)
		map.liveTo(arrives - 0.5)
		local rolled, bumped = rollOf(map, bob), ShakeWatch.start(map.world, bob.Client)
		map.liveTo(arrives + 2.5)
		if isReduced then
			assert(rolled.Most < 0.01, `it rolls by {rolled.Most} degrees with less motion`)
			assert(bumped.Turn + bumped.Shift < 0.01, "it shakes with less motion")
			assert(bob.Velocity.X > 12, "with less motion the water doesn't carry him")
		else
			assert(rolled.Most > 8 and rolled.Most < 45, `it rolls by {rolled.Most} degrees`)
			map.liveTo(arrives + 8)
			rolled.Most = 0
			map.live(0.5)
			assert(rolled.Most < 1.5, `later it still rolls by {rolled.Most}`)
		end
		map.world:shutdown()
	end
end)

test("nobody looks elsewhere after being tumbled", function()
	local map = FloodMap.new()
	local bob = map.join(map.people.bob, -60, 70)
	map.flood("flood 18 20 no")
	map.liveTo(map.arrival(bob.Root().Position) - 0.5)
	local pitch, most = 0, 0
	bob.Client:run(function()
		local RunService = map.world.game:GetService("RunService")
		local camera = map.world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		camera.CFrame = CFrame.lookAlong(bob.Root().Position, Vector3.xAxis)
		-- As Roblox's camera scripts do: it follows the player and goes on from where it looks.
		RunService:BindToRenderStep("TestCamera", Enum.RenderPriority.Camera.Value, function()
			local look = camera.CFrame.LookVector
			pitch = math.deg(math.asin(math.clamp(look.Y, -1, 1)))
			most = math.max(most, math.abs(pitch))
			camera.CFrame = CFrame.lookAlong(bob.Root().Position, look)
		end)
	end)
	map.live(6)
	assert(most < 0.1, `the camera is turned by up to {most} degrees, and by {pitch} afterwards`)
	map.world:shutdown()
end)

------------------------------------------------------------------------------------------------- air

--- What the sign for the air says, or nil while there is none.
local function readSign(body)
	return body.Client:run(function()
		local gui = body.Player.PlayerGui:FindFirstChild("KeystoneBreath")
		local root = gui and gui:FindFirstChild("Breath")
		if not root or not root.Visible then
			return nil
		end
		for _, label in root:GetDescendants() do
			if label:IsA("TextLabel") and label.Text ~= "" then
				return label.Text
			end
		end
		return ""
	end)
end

test("whoever stays under sees their air run out, is told what to do, and gets it back", function()
	local map = FloodMap.new()
	-- Bob has no role, so he has nothing else of Keystone.
	local bob = map.join(map.people.bob, -60, 70)
	map.flood("flood 30 20 no", map.people.owner)
	succeed(map.world, map.people.owner, "stopflood")
	map.live(3)
	map.flood("flood 30 20")
	local arrives = map.arrival(bob.Root().Position)
	map.liveTo(arrives - 1)
	assert(readSign(bob) == nil, "there is a sign on dry ground")
	map.liveTo(arrives + 14)
	local function under(seconds, y)
		map.live(seconds, function()
			bob.Player.Character:PivotTo(CFrame.new(100, y, 70))
		end)
	end
	under(3, 6)
	assert(readSign(bob) == "Air", `the sign says {readSign(bob)}`)
	under(7, 6)
	assert(readSign(bob) == "Hold jump to swim up", `with little left it says {readSign(bob)}`)
	local function dark()
		return bob.Client:run(function()
			local effect = map.world.game.Workspace.CurrentCamera:FindFirstChild("KeystoneBreath")
			return if effect and effect.Enabled then -effect.Brightness else 0
		end)
	end
	assert(dark() > 0.02, "the picture isn't darker")
	local before = bob.Health()
	under(1, 29.5)
	assert(readSign(bob) == "Catching your breath", `at the top it says {readSign(bob)}`)
	under(9, 29.5)
	assert(readSign(bob) == nil, "the sign stays when all of it is back")
	assert(dark() == 0, "the picture stays dark")
	assert(bob.Health() == before, "whoever comes up in time is hurt")
	succeed(map.world, map.people.owner, "stopflood")
	map.live(2)
	local gui = bob.Client:run(function()
		return bob.Player.PlayerGui:FindFirstChild("KeystoneBreath")
	end)
	assert(not gui, "the sign is still there after the flood")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

------------------------------------------------------------------------------------- clones and bots

test("a clone is tumbled, carried around the house, hurt, laid down, and stands up again", function()
	local map = FloodMap.new()
	local world, people = map.world, map.people
	local copy = ShowWorld.clone(world, people.owner, people.bob, -60, 1)
	map.flood("flood 18 5")
	local humanoid, root = copy:FindFirstChildOfClass("Humanoid"), copy.HumanoidRootPart
	local over, furthest, lay = 1, -60, 0
	local _, _, gone = map.Timeline.times(map.params)
	map.liveTo(gone + 2, function(t)
		local place = root.Position
		assert(
			math.abs(place.X) > 12.5 or math.abs(place.Z) > 12.5 or place.Y > 22,
			`it is in the house at {place}`
		)
		assert(place.Y > 0.2, `it is in the ground at {place}`)
		over = math.min(over, root.CFrame.UpVector.Y)
		furthest = math.max(furthest, place.X)
		if t > gone - 8 and math.abs(root.CFrame.UpVector.Y) < 0.3 and place.Y < 2 then
			lay += FloodMap.STEP
		end
	end)
	assert(over < -0.5, `it never turns over, only to {over}`)
	assert(furthest > 60, `it only gets to {furthest}`)
	assert(lay > 0.5, `it lies there for {lay} seconds`)
	assert(root.Position.X < furthest - 30, "nothing pulls it back")
	assert(root.CFrame.UpVector.Y > 0.99 and root.Position.Y < 5, "it doesn't stand again")
	assert(humanoid.Health < 85 and humanoid.Health > 20, `it has {humanoid.Health} health`)
	world:assertNoErrors()
	world:shutdown()
end)

test("a crowd is moved in turns, so a step never does more than so much", function()
	local map = FloodMap.new({ town = false, floor = 2200 })
	local world, people = map.world, map.people
	local WaterCopies = world:require(world.root.proxy.Server.Services.Surge.WaterCopies)
	WaterCopies.MOST, WaterCopies.MOVES, WaterCopies.LOOKS = 14, 4, 6
	local copies = {}
	for index = 1, 20 do
		ShowWorld.put(people.bob, -40, 248)
		copies[index] = ShowWorld.clone(world, people.owner, people.bob, -60 + index, 8 * index - 80)
	end
	map.flood("flood 18 5 no")
	local arrives = map.arrival(Vector3.new(-50, 3, 0))
	map.liveTo(arrives + 2)
	local casts = 0
	local Readings = world:require(world.root.proxy.Server.Services.Readings)
	local before = Readings.SolidParams
	Readings.SolidParams = function()
		casts += 1
		return before()
	end
	local where = {}
	for index, copy in copies do
		where[index] = copy.HumanoidRootPart.Position
	end
	map.live(3)
	local moved = 0
	for index, copy in copies do
		moved += if (copy.HumanoidRootPart.Position - where[index]).Magnitude > 15 then 1 else 0
	end
	assert(moved >= 14, `only {moved} are carried along`)
	-- Thirty steps, in which at most four are moved and six are looked at, and people.
	assert(casts < 30 * (4 * 14 + 6 * 4 + 12), `{casts} rays in 3 seconds`)
	succeed(world, people.owner, "stopflood")
	map.live(5)
	for _, copy in copies do
		local root = copy.HumanoidRootPart
		assert(root.Position.Y < 5 and root.CFrame.UpVector.Y > 0.99, `one is left at {root.Position}`)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("a clone of somebody higher is carried along unharmed", function()
	local map = FloodMap.new({ town = false })
	local world, people = map.world, map.people
	local copy = ShowWorld.clone(world, people.owner, people.bob, -60, 1)
	map.flood("flood 40 5", people.admin)
	map.liveTo(map.arrival(Vector3.new(-60, 3, 1)) + 3)
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	assert(humanoid.Health == humanoid.MaxHealth, "it is hurt")
	local way = copy.HumanoidRootPart.Position - Vector3.new(-60, 3, 1)
	assert(way.Magnitude > 40, "it isn't carried along")
	world:shutdown()
end)

Harness.finish()
