--[[
	Features/Tsunami/Server/Commands, Services/Surge/Surges and Land, Features/Tsunami/Shared/TsunamiTimeline and
	Features/Tsunami/Client/Effects/Tsunami. What water does to a body is that of a flood and is tested in
	FloodPeople.spec. These check what is different: one front that comes, breaks and stops, that it comes from the sea,
	that it runs back out, who may do what, that there is never a second one, that devices stay within their limits, and
	that nothing is left over. What it looks like has to be seen in Studio.
]]

local FloodMap = require("./FloodMap")
local Harness = require("./Harness")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

local EFFECT, BASE = "Tsunami", "KeystoneTsunami"

local function start(options)
	options = options or {}
	options.cooldowns = { "flood", "tsunami", "avalanche" }
	return ShowWorld.start(options)
end

local function timelineOf(world)
	return world:require(world.root.proxy.Features.Tsunami.Shared.TsunamiTimeline)
end

local function plan(strength, seed)
	return {
		Position = Vector3.new(3, 2, 5),
		Heading = 0,
		Strength = strength,
		Reach = 900,
		Seed = seed or 7,
	}
end

--- Starts one and returns what devices were told.
local function tsunami(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

local function sea(world, x, z)
	ShowWorld.create(world, "Part", {
		Name = "Ocean",
		Anchored = true,
		CanCollide = false,
		Size = Vector3.new(700, 2, 700),
		Position = Vector3.new(x, 0.5, z),
		Parent = world.game.Workspace,
	})
end

----------------------------------------------------------------------------------------- the wave

test(
	"one front comes from far away, gets higher, breaks before the middle, gets lower and slower, and stops",
	function()
		local world = start()
		local Timeline = timelineOf(world)
		local before = 0
		for strength = 1, Timeline.STRONGEST do
			for seed = 1, 6 do
				local surge = Timeline.surge(plan(strength, 137 * seed))
				local run = Timeline.run(plan(strength, 137 * seed))
				local arrives = -surge.Since(0, 0, 0)
				assert(arrives > 17 and arrives < 30, `{strength} arrives after {arrives} seconds`)
				assert(surge.Over < 75, `{strength} takes {surge.Over} seconds`)
				-- What everybody sees is where everybody is hit.
				for _, z in { -400, -60, 0, 130, 500 } do
					for _, x in { -700, -300, -100, 0, 40 } do
						local t = -surge.Since(x, z, 0)
						if t < 1e5 then
							local off = math.abs(surge.Front(z, t) - x)
							assert(off < 1.5, `the front is {off} studs away from where it hits at {x}, {z}`)
						end
					end
				end
				local high, speed = 0, math.huge
				for x = -850, Timeline.BREAKS, 25 do
					local tall = surge.At(x, 0).Crest
					assert(tall >= high - 0.01, `it gets lower on its way, at {x}`)
					high = tall
				end
				for x = Timeline.BREAKS + 20, surge.Ends - 30, 20 do
					local tall, t = surge.At(x, 0).Crest, -surge.Since(x, 0, 0)
					assert(tall < high + 0.01, `it gets higher after it broke, at {x}`)
					if t < 1e5 then
						assert(run.Speed(t) < speed, `it doesn't get slower at {x}`)
						high, speed = tall, run.Speed(t)
					end
				end
				expect(run.Speed(run.Stops + 0.1), 0, "its speed when it has stopped")
				assert(surge.Since(surge.Ends + 60, 0, run.Stops + 5) < 0, "it goes on where it should stop")
				assert(surge.Level(0, 0, 30, surge.Gone) < 0, "there is still water when it is gone")
			end
			local surge = Timeline.surge(plan(strength))
			local deep = surge.Mark(0, 0)
			assert(deep > before, `strength {strength} is no deeper than the one below`)
			before = deep
			-- One wave and no flood: the wall is much higher than what follows it.
			assert(surge.Crest > 2.3 * deep, `its wall is {surge.Crest} high and the water {deep}`)
		end
		world:shutdown()
	end
)

test("the water runs in, stands for a moment, and runs back out, the farthest first", function()
	local world = start()
	local surge = timelineOf(world).surge(plan(3))
	local arrives = -surge.Since(0, 0, 0)
	assert(surge.Stream(0, 0, 0.5, arrives + 0.5) > 30, "it doesn't run in")
	assert(math.abs(surge.Stream(0, 0, 1, surge.Ebb - 0.1)) < 2, "it never stands")
	assert(surge.Stream(0, 0, 1, surge.Ebb + 6) < -15, "it doesn't pull anybody out")
	local function dries(x)
		for t = surge.Ebb, surge.Gone, 0.1 do
			if surge.Level(x, 0, 5, t) < 0 then
				return t
			end
		end
		return math.huge
	end
	assert(dries(200) < dries(100) and dries(100) < dries(0), "it isn't dry inland first")
	-- Whoever was carried nearly as far as it gets comes back with it as well.
	for seed = 1, 20 do
		local one = timelineOf(world).surge(plan(3, seed))
		local pulled = 0
		for t = one.Ebb, one.Gone, 0.05 do
			if one.Level(225, 0, 5, t) > 1 then
				pulled -= one.Stream(225, 0, 5, t) * 0.05
			end
		end
		assert(pulled > 45, `it takes back what is there only {pulled} studs`)
	end
	for x = -600, 250, 50 do
		for t = 7, surge.Over, 0.5 do
			local since = surge.Since(x, 20, t)
			local level, stream = surge.Level(x, 20, since, t), surge.Stream(x, 20, since, t)
			assert(level == level and level < surge.Crest, `it is {level} high at {x}`)
			assert(stream == stream and math.abs(stream) <= 40, `it runs at {stream} at {x}`)
		end
	end
	world:shutdown()
end)

test("a flood is told the same through what all of them share", function()
	local world = start()
	local Flood = world:require(world.root.proxy.Shared.Surge.FloodTimeline)
	local flood =
		{ Position = Vector3.new(1, 2, 3), Heading = 1, Height = 18, Seconds = 20, Reach = 500, Seed = 9 }
	local surge = Flood.surge(flood)
	for t = 0, 70, 1.7 do
		for x = -300, 300, 90 do
			local since = Flood.since(flood, x, 40, t)
			expect(surge.Since(x, 40, t), since, "when it came")
			expect(surge.Level(x, 40, since, t), Flood.level(flood, since, t), "how high it is")
			expect(surge.Stream(x, 40, since, t), Flood.stream(flood, since, t), "how fast it is")
			expect(surge.Front(40, t), Flood.front(flood, 40, t), "where it is")
		end
	end
	world:shutdown()
end)

-------------------------------------------------------------------------------------- the command

test("everyone is told the same in one message, and nothing on the map changes", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(world, people.owner, "tsunami", "A tsunami of strength 3 comes and gets here in")
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local first
	for name, player in people do
		local updates = told(world, player, EFFECT)
		expect(#updates, 1, `the number of messages to {name}`)
		first = first or updates[1].Params
		for key, value in first do
			expect(updates[1].Params[key], value, key)
		end
	end
	expect(first.Deadly, false, "whether it is deadly without asking for that")
	-- They look north, and it comes from there.
	local frame = timelineOf(world).surge(first).Frame
	assert(frame.XVector.Z > 0.9, `it runs towards {frame.XVector}`)
	world:run(80)
	refuse(world, people.owner, "stoptsunami", "There is no tsunami to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test("it comes from the sea, from the side that was asked for, or to whom it is for", function()
	local world, people = start({
		build = function(world)
			sea(world, 550, 0)
		end,
	})
	local Timeline = timelineOf(world)
	local params = tsunami(world, people, "tsunami 2")
	local frame = Timeline.surge(params).Frame
	assert(frame.XVector.X < -0.9, `it doesn't come from the sea but runs towards {frame.XVector}`)
	assert(params.Shore < -160 and params.Shore > -260, `the shore is at {params.Shore}`)
	succeed(world, people.owner, "stoptsunami", "The water runs off.")
	for side, way in
		{
			north = Vector3.new(0, 0, 1),
			east = Vector3.new(-1, 0, 0),
			south = Vector3.new(0, 0, -1),
			west = Vector3.new(1, 0, 0),
		}
	do
		succeed(world, people.owner, `tsunami 2 {string.upper(side)}`, `from the {side}`)
		local updates = told(world, people.owner, EFFECT)
		local runs = Timeline.surge(updates[#updates].Params).Frame.XVector
		assert(runs:Dot(way) > 0.99, `from the {side} it runs towards {runs}`)
		succeed(world, people.owner, "stoptsunami")
	end
	put(people.bob, 300, 200)
	params = tsunami(world, people, "tsunami 2 bob")
	assert((params.Position - Vector3.new(300, 0, 200)).Magnitude < 5, `it is for {params.Position}`)
	world:shutdown()
end)

test("only what is called like water is a sea, and around an island the wave comes on top of it", function()
	for name, isSea in
		{
			["Research Facility"] = false,
			Waterfront = false,
			Seat = false,
			OceanWater2 = true,
			["big lake"] = true,
		}
	do
		local world, people = start({
			build = function(world)
				sea(world, 550, 0)
				world.game.Workspace.Ocean.Name = name
			end,
		})
		local params = tsunami(world, people, "tsunami 2")
		expect(params.Shore ~= nil, isSea, `whether "{name}" is a sea`)
		world:shutdown()
	end
	local world, people = start({
		floor = 80,
		build = function(world)
			-- The ground of the sea is 40 studs below the island.
			ShowWorld.create(world, "Part", {
				Name = "Bed",
				Anchored = true,
				Size = Vector3.new(2000, 2, 2000),
				Position = Vector3.new(0, -41, 0),
				Parent = world.game.Workspace,
			})
			sea(world, 0, 0)
			world.game.Workspace.Ocean.Size = Vector3.new(2000, 2, 2000)
			world.game.Workspace.Ocean.Position = Vector3.new(0, -4, 0)
		end,
	})
	local params = tsunami(world, people, "tsunami 2")
	expect(params.Position.Y, -3, "the height that it comes on")
	expect(params.Tide, 0, "how high the sea is over that")
	world:shutdown()
end)

test("a scheduled event can have a side, but still nobody who has to be there", function()
	local world = start()
	local Checks = world:require(world.root.proxy.Features.Automation.Server.Checks)
	expect(Checks.WhyNotAlone({ "tsunami 3 north", "avalanche 2 East" }), nil, "what is wrong with a side")
	assert(Checks.WhyNotAlone({ "tsunami 3 northerner" }), "somebody who may not be there is accepted")
	world:shutdown()
end)

test("whoever the water left high up is looked after while they fall, however high the map is", function()
	local world, people = start({
		build = function(world)
			world.game.Workspace.Floor.Position = Vector3.new(0, 199, 0)
		end,
	})
	for _, player in people do
		put(player, 0, 0, 200)
	end
	put(people.bob, 20, 0, 200)
	world:run(0.5)
	local params = tsunami(world, people, "tsunami 3")
	local surge = timelineOf(world).surge(params)
	world:run(surge.Ebb + 9)
	put(people.bob, 20, 0, 225)
	world:run(0.3)
	assert(people.bob.Character:FindFirstChildOfClass("ForceField"), "he falls from there without any help")
	world:shutdown()
end)

test("a person whose name begins like a side is still found, and a side works on a device as well", function()
	local world, people = start()
	local north = world:addPlayer({ Name = "Northerner", UserId = 91 })
	world:run(0.3)
	put(north, 200, 100)
	local params = tsunami(world, people, "tsunami 1 norther")
	assert(params.Position.X > 190, "she isn't found")
	local Values = world:require(world.root.proxy.Shared.Completion.Values)
	local spec = {
		Name = "target",
		Type = "player",
		Options = { "north", "east" },
	}
	expect(
		Values.Check({ Roles = {} }, { People = {}, Teams = {} }, spec, "EAST").Text,
		"east",
		"what it means"
	)
	world:shutdown()
end)

test("wrong words, the chat, no ground, dead people and people without the permission are refused", function()
	local world, people = start({ floor = 300 })
	for _, line in { "tsunami 0", "tsunami 6", "tsunami nan", "tsunami 3 nobodyhere", "tsunami 3 me maybe" } do
		local ok = ShowWorld.run(world, people.owner, line)
		assert(not ok, `"{line}" is accepted`)
	end
	refuse(world, people.bob, "tsunami", "")
	refuse(world, people.bob, "stoptsunami", "")
	-- It is no way to find or drag in somebody higher.
	refuse(world, people.admin, "tsunami 3 owner", "")
	world:chat(people.owner, ";tsunami 5")
	world:run(0.5)
	expect(#told(world, people.owner, EFFECT), 0, "the number of the strongest from the chat")
	for _, player in people do
		put(player, 1500, 1500, 500)
	end
	refuse(world, people.owner, "tsunami", "There is no ground around you")
	people.owner.Character.Humanoid.Health = 0
	refuse(world, people.owner, "tsunami", "living character")
	world:shutdown()
end)

test("there is only one flood, tsunami or avalanche at a time, and it says which", function()
	local world, people = start()
	succeed(world, people.owner, "tsunami 1")
	refuse(
		world,
		people.admin,
		"tsunami",
		"There is a tsunami already. Wait until it is over, or use stoptsunami."
	)
	refuse(world, people.admin, "flood", "There is a tsunami already.")
	refuse(world, people.admin, "avalanche", "There is a tsunami already.")
	refuse(world, people.admin, "stopflood", "There is no flood to stop.")
	refuse(world, people.admin, "stopavalanche", "There is no avalanche to stop.")
	world:run(25)
	succeed(world, people.admin, "stoptsunami", "The water runs off.")
	refuse(world, people.admin, "stoptsunami", "There is no tsunami to stop.")
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	assert(told(world, late, EFFECT)[1].Params.Ends, "somebody who joins sees one that doesn't end")
	-- The next one may begin while it fades, and its end doesn't end that.
	succeed(world, people.owner, "flood")
	world:run(3)
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether the old one is on")
	updates = told(world, people.bob, "Flood")
	expect(updates[#updates].Enabled, true, "whether the new one is on")
	world:assertNoErrors()
	world:shutdown()
end)

test("bots run from the front while it comes, and not when it stands", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local params = tsunami(world, people, "tsunami 3")
	local surge = timelineOf(world).surge(params)
	local place = surge.Frame.Position
	local arrives = -surge.Since(0, 0, 0)
	world:run(arrives - 7)
	expect(Dangers.Find(place, 0), nil, "a danger while it is far away")
	world:run(5)
	assert(Dangers.Find(place, 0), "nobody hears of the wave")
	world:run(surge.Ebb - arrives + 3)
	expect(Dangers.Find(place, 0), nil, "a danger when it has stopped")
	world:shutdown()
end)

test("leaving, dying, respawning, joining and demotion in the middle break nothing", function()
	local world, people = start()
	succeed(world, people.owner, "setrole bob admin")
	local params = tsunami(world, people, "tsunami 4 me yes", people.bob)
	succeed(world, people.owner, "removerole bob")
	world:run(24)
	people.mod.Character:Destroy()
	people.bob.Character.Humanoid.Health = 0
	local before = ShowWorld.health(people.other)
	world:removePlayer(people.owner)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	expect(told(world, late, EFFECT)[1].Params.At, params.At, "the moment")
	world:run(60)
	expect(
		ShowWorld.health(people.other),
		before,
		"the health of an admin whom a demoted player wanted to hurt"
	)
	world:assertNoErrors()
	world:shutdown()
end)

---------------------------------------------------------------------------------------- in the wave

test("it runs over somebody, carries them in, pulls them back out and lets go, without any harm", function()
	local map = FloodMap.new({ town = false, floor = 1400 })
	local bob = map.join(map.people.bob, -20, 60)
	local surge = map.show("tsunami 3 west", EFFECT)
	local humanoid = bob.Player.Character.Humanoid
	local arrives = map.arrival(bob.Root().Position)
	map.liveTo(arrives - 0.3)
	assert(math.abs(bob.Root().Position.X + 20) < 1, "it moves him before it is there")
	local over, tumbled, furthest = 1, 0, -math.huge
	map.liveTo(surge.Ebb, function()
		local root = bob.Root()
		over = math.min(over, root.CFrame.UpVector.Y)
		tumbled += if humanoid:GetState() == Enum.HumanoidStateType.Physics then FloodMap.STEP else 0
		furthest = math.max(furthest, root.Position.X)
		assert(root.Position.Y > 0.3, "he is in the ground")
	end)
	assert(over < -0.3 and tumbled > 1.2, `he is tumbled for {tumbled} seconds, down to {over}`)
	assert(furthest > 60, `it only carries him to {furthest}`)
	map.liveTo(surge.Gone + 3)
	assert(bob.Root().Position.X < furthest - 40, "it doesn't pull him back out")
	expect(humanoid:GetState(), Enum.HumanoidStateType.Running, "his state")
	expect(bob.Health(), 100, "his health")
	local mover, turner = bob.Movers()
	assert(not mover.Enabled and not turner.Enabled, "something still moves him")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("with deadly it hurts, except on a roof, with god mode, and whoever ranks as high", function()
	local map = FloodMap.new({ floor = 1400 })
	local bob, mod = map.join(map.people.bob, -30, 60), map.join(map.people.mod, 0, 0, 22)
	put(map.people.other, -30, 90)
	map.show("tsunami 3 west yes", EFFECT, map.people.admin)
	local arrives = map.arrival(bob.Root().Position)
	map.liveTo(arrives + 1.5)
	assert(bob.Health() < 90 and bob.Health() > 15, `the wave leaves him {bob.Health()} health`)
	expect(ShowWorld.health(map.people.other), 100, "the health of another admin")
	expect(mod.Health(), 100, "the health of whoever is on the roof")
	assert(mod.Root().Position.Y > 24, "it washes somebody off a roof that is higher than it")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("the smallest one still takes the feet away, and nobody has to swim", function()
	local map = FloodMap.new({ town = false, floor = 1400 })
	local bob = map.join(map.people.bob, 0, 60)
	local surge = map.show("tsunami 1 west", EFFECT)
	local lay, highest = 0, 0
	map.liveTo(surge.Gone + 1, function()
		lay = math.max(lay, 1 - bob.Root().CFrame.UpVector.Y)
		highest = math.max(highest, bob.Root().Position.Y)
	end)
	assert(lay > 0.7, `he keeps standing, and only leans by {lay}`)
	assert(highest < 7, `it lifts him {highest} studs`)
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("the anti-cheat allows being swept along where the water is, and nothing before and after", function()
	local world, people = start()
	local Allowances = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Allowances)
	local function allowed(player)
		return Allowances.Get(player, world:env().os.clock())
	end
	local params = tsunami(world, people, "tsunami 3")
	local surge = timelineOf(world).surge(params)
	local frame = people.bob.Character:GetPivot()
	put(people.mod, 30, 0, 90)
	local high = people.mod.Character:GetPivot()
	local function stay(seconds)
		for _ = 1, seconds * 10 do
			world:run(0.1)
			people.bob.Character:PivotTo(frame)
			people.mod.Character:PivotTo(high)
		end
	end
	local own = surge.Frame:PointToObjectSpace(frame.Position)
	stay(-surge.Since(own.X, own.Z, 0) - 2.5)
	expect(allowed(people.bob).FreeAir, false, "whether he may fly before it is there")
	stay(5)
	assert(allowed(people.bob).FreeAir and allowed(people.bob).Speed >= 30, "being swept away isn't allowed")
	expect(allowed(people.mod).FreeAir, false, "whether somebody far above the water may fly")
	succeed(world, people.owner, "stoptsunami")
	stay(6)
	expect(allowed(people.bob).FreeAir, false, "whether he may still fly after it")
	world:shutdown()
end)

----------------------------------------------------------------------------------------- devices

--- Starts one on a device at a moment and looks at it from a place. Returns what ends it.
local function watch(world, client, began, tier, eye, options)
	options = options or {}
	local at = world.game.Workspace:GetServerTimeNow() - began
	return client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(eye, eye - Vector3.xAxis)
		local params = {
			Position = Vector3.zero,
			Heading = 0,
			Strength = options.strength or 5,
			Reach = 900,
			Seed = 11,
			At = at,
			Deadly = false,
			Shore = -260,
			Tide = -2,
			Tier = tier,
		}
		return client:require(world.game.ReplicatedStorage.Keystone.Features.Tsunami.Client.Effects.Tsunami)(
			params
		)
	end)
end

test("a device leaves nothing behind, whether it ends by itself or is stopped at any moment", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	for _, lasts in { 2, 15, 26, 45 } do
		tsunami(world, people, "tsunami 1")
		world:run(lasts)
		local counts, base = ShowWorld.made(world, client, BASE)
		assert(base and (counts.Part or 0) > 100, `nothing is drawn after {lasts} seconds`)
		succeed(world, people.owner, "stoptsunami")
		world:run(6)
		put(people.owner, 0, 0)
		world:run(0.2)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
	end
	local params = tsunami(world, people, "tsunami 1")
	world:run(timelineOf(world).surge(params).Over + 5)
	put(people.owner, 0, 0)
	world:run(0.2)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("a weak device draws much less of it, and nothing of it can be touched or left where it was", function()
	local parts = {}
	for _, tier in { "low", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local eye = Vector3.new(0, 30, 20)
		local stop = watch(world, client, 15, tier, eye)
		local rates, seen = 0, 0
		for _ = 1, 24 do
			world:run(0.25)
			local rate, count = client:run(function()
				local base = world.game.Workspace:FindFirstChild(BASE)
				local rate, count = 0, 0
				for _, one in base:GetDescendants() do
					if one:IsA("ParticleEmitter") and one.Enabled then
						rate += one.Rate
					elseif one:IsA("BasePart") then
						assert(
							one.Anchored and not (one.CanCollide or one.CanTouch or one.CanQuery),
							`{one.Name} gets in the way`
						)
						count += 1
					end
				end
				return rate, count
			end)
			rates, seen = math.max(rates, rate), math.max(seen, count)
		end
		parts[tier] = { Rate = rates, Parts = seen }
		client:run(stop)
		world:assertNoErrors()
		world:shutdown()
	end
	assert(parts.low.Parts < 700, `a phone gets {parts.low.Parts} parts`)
	assert(parts.high.Parts < 1900, `a computer gets {parts.high.Parts} parts`)
	assert(parts.low.Rate < 2400, `a phone gets {parts.low.Rate} particles per second`)
	assert(parts.low.Parts < 0.6 * parts.high.Parts, "a phone gets nearly as much as a computer")
end)

test("the wall stands where the front is and as high as it says, and has gone when it broke", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local Timeline = timelineOf(world)
	local surge =
		Timeline.surge({ Position = Vector3.zero, Heading = 0, Strength = 5, Reach = 900, Seed = 11 })
	local stop = watch(world, client, 14, "medium", Vector3.new(0, 30, 20))
	--- How far ahead and how high the wall is around the middle.
	local function look()
		return client:run(function()
			local ahead, high, count = -math.huge, 0, 0
			for _, one in world.game.Workspace:FindFirstChild(BASE):GetChildren() do
				if one.Name == "Wall" and one.Position.Y > -100 and math.abs(one.Position.Z) < 60 then
					local top = one.CFrame * Vector3.new(0, one.Size.Y / 2, 0)
					local low = one.CFrame * Vector3.new(0, -one.Size.Y / 2, 0)
					ahead = math.max(ahead, top.X, low.X)
					high = math.max(high, top.Y, low.Y)
					count += 1
				end
			end
			return ahead, high, count
		end)
	end
	world:run(0.2)
	local front, tall = surge.Front(0, 14.2), surge.At(surge.Front(0, 14.2), 0).Crest
	local ahead, high, count = look()
	assert(count > 30, `there are only {count} plates`)
	assert(math.abs(ahead - front) < 0.7 * tall, `it is drawn at {ahead} and hits at {front}`)
	assert(high > 0.8 * tall and high < 1.25 * tall, `it is drawn {high} high instead of {tall}`)
	-- Everyone who joins now has to see this moment.
	world:run(-surge.Since(0, 0, 0) + 1 - 14.2)
	local _, _, left = look()
	expect(left, 0, "the number of plates that are left on land")
	client:run(stop)
	world:assertNoErrors()
	world:shutdown()
end)

Harness.finish()
