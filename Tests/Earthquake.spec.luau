--[[
	Features/Earthquake/Server/Commands, Features/Earthquake/Server/Tremor, Services/Stumble and
	Features/Earthquake/Client/Effects/Earthquake. The harness has no physics and draws nothing, so these check who is
	told what and when, who loses their balance and who can't, which things hop and that they are put back, that devices
	stay within their limits, and that nothing is left over. What it looks and feels like has to be seen in Studio.
]]

local Harness = require("./Harness")
local ShakeWatch = require("./ShakeWatch")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Color3, Enum, Vector3 = Types.CFrame, Types.Color3, Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

local EFFECT, BASE = "Earthquake", "KeystoneEarthquake"

local function start(options)
	options = options or {}
	options.cooldowns = { "earthquake" }
	return ShowWorld.start(options)
end

local function timeline(world)
	return world:require(world.root.proxy.Features.Earthquake.Shared.QuakeTimeline)
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts one and returns what devices were told.
local function shake(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

--- Runs until so many seconds after its beginning.
local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

--- When it is still, begins to close, and is over.
local function timesOf(world, params)
	local Timeline = timeline(world)
	return Timeline.times(params.Strength, Timeline.shocks(params.Strength, params.Seed))
end

--- How often somebody was made to stagger and to fall.
local function count(world, player)
	return #told(world, player, "Stagger"), #told(world, player, "Trip")
end

--- A part on the ground.
local function thing(world, name, x, z, properties)
	local all =
		{ Name = name, Size = Vector3.new(2, 2, 2), Position = Vector3.new(x, 1, z), Anchored = false }
	for key, value in properties or {} do
		all[key] = value
	end
	all.Parent = all.Parent or world.game.Workspace
	return ShowWorld.create(world, "Part", all)
end

test("earthquake tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(
		world,
		people.owner,
		"earthquake",
		"An earthquake of strength 6 begins: people stumble. The ground cracks in front of you. 2 aftershocks follow."
	)
	local first
	for name, player in people do
		local updates = told(world, player, EFFECT)
		expect(#updates, 1, `the number of messages to {name}`)
		first = first or updates[1].Params
		expect(updates[1].Params.Seed, first.Seed, "the seed")
		expect(updates[1].Params.At, first.At, "the moment")
	end
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local _, _, over = timesOf(world, first)
	runTo(world, first, over + 1)
	refuse(world, people.owner, "stopearthquake", "There is no earthquake to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test(
	"the plan follows from the seed: a tremble first, then the large jolts, then weaker aftershocks",
	function()
		local world = start()
		local Timeline = timeline(world)
		local longest = 0
		for strength, kind in Timeline.KINDS do
			local total = 0
			for seed = 1, 30 do
				local shocks = Timeline.shocks(strength, seed)
				local again = Timeline.shocks(strength, seed)
				expect(#shocks, 1 + kind.Aftershocks, "the number of shocks")
				local main = shocks[1]
				for index, shock in shocks do
					expect(again[index].At, shock.At, "the moment of the same shock")
					assert(shock.Lead > 0.5, "no tremble comes before a shock")
					assert(
						index == 1 or shock.Power < 0.9 * main.Power,
						"an aftershock is as strong as the main one"
					)
					if index > 1 then
						local before = shocks[index - 1]
						assert(
							shock.At - shock.Lead > before.At + before.Seconds,
							"two shocks run into each other"
						)
					end
				end
				local still, closes, over = Timeline.times(strength, shocks)
				assert(still <= closes and closes <= over, "it is over before it has closed")
				total += over
				local mid = main.At - 0.5 * main.Lead
				local tremble, roll = Timeline.shaking(kind, shocks, mid, 0)
				assert(tremble > 0 and roll < 0.2 * kind.Power, `it rolls by {roll} before the first jolt`)
				tremble, roll = Timeline.shaking(kind, shocks, still + 0.1, 5000)
				assert(tremble + roll < 0.01, "it isn't still in the end")
				for step = 0, 100 do
					tremble, roll = Timeline.shaking(kind, shocks, step / 100 * over, step * 20)
					assert(tremble >= 0 and tremble <= 1 and roll >= 0 and roll <= 1, `{tremble} and {roll}`)
				end
				local last = 0
				for _, jolt in Timeline.jolts(shocks) do
					assert(jolt.At >= last, "a jolt is out of turn")
					assert(
						math.abs(jolt.Way.Y) < 0.01 and jolt.Power <= 1,
						"a jolt goes up, or is too strong"
					)
					last = jolt.At
				end
			end
			assert(total > longest, "a stronger one is over sooner")
			longest = total
		end
		assert(longest / 30 < 110, `the largest takes {longest / 30} seconds`)
		assert(Timeline.delay(100) < Timeline.delay(300), "it gets everywhere at once")
		expect(Timeline.delay(5000), Timeline.delay(800), "how long somebody far away waits at most")
		world:shutdown()
	end
)

test("it cracks in front of whoever is chosen, at an angle, and closer where there is no ground", function()
	local world, people = start({ floor = 120 })
	put(people.bob, 20, 0)
	local params = shake(world, people, "earthquake 9 bob")
	local offset = params.Position - Vector3.new(20, 0, 0)
	assert(math.abs(offset.X) < 0.1 and offset.Z < -20 and offset.Z > -60, `it is at {params.Position}`)
	assert(math.abs(params.Position.Y) < 0.1, "it isn't on the ground")
	-- He looks along -Z.
	local askew = math.abs(math.cos(params.Heading))
	assert(askew > 0.4 and askew < 0.8, `the crack lies at {params.Heading}`)
	succeed(world, people.owner, "stopearthquake")
	world:run(2)
	put(people.bob, 0, -55)
	params = shake(world, people, "earthquake 9 bob")
	assert(params.Position.Z > -60, "it cracks in the air")
	world:assertNoErrors()
	world:shutdown()
end)

test("people stagger and fall from 6 on, with pauses, and nobody gets hurt", function()
	local world, people = start()
	shake(world, people, "earthquake 5")
	world:run(40)
	local staggers, falls = count(world, people.bob)
	expect(staggers + falls, 0, "how often somebody stumbles at 5")
	succeed(world, people.owner, "stopearthquake")
	world:run(2)

	local params = shake(world, people, "earthquake 9")
	runTo(world, params, (timesOf(world, params)))
	local anyFalls = 0
	for name, player in people do
		staggers, falls = count(world, player)
		-- Each start also has an end.
		assert(staggers + falls > 0, `{name} stands through the strongest`)
		anyFalls += falls
		assert(falls <= 6, `{name} falls {falls / 2} times`)
		expect(ShowWorld.health(player), 100, `the health of {name}`)
	end
	assert(anyFalls > 0, "nobody falls")
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever sits, flies, floats, is held or is protected keeps their balance", function()
	for _, line in { "god bob", "ff bob", "fly bob", "freeze bob", "float bob", "sit bob", "seat", "far" } do
		local world, people = start()
		if line == "seat" then
			local seat = ShowWorld.create(
				world,
				"Seat",
				{ Anchored = true, Position = Vector3.new(6, 1, 0), Parent = world.game.Workspace }
			)
			seat:Sit(people.bob.Character.Humanoid)
		elseif line == "far" then
			put(people.bob, 6, 0, 30)
		else
			succeed(world, people.owner, line)
			world:run(1)
		end
		local params = shake(world, people, "earthquake 9")
		runTo(world, params, 30)
		local staggers, falls = count(world, people.bob)
		if line == "sit bob" then
			-- On the ground it is up to the harness, but it must not raise.
			world:assertNoErrors()
		else
			expect(staggers + falls, 0, `how often he stumbles after "{line}"`)
		end
		world:shutdown()
	end
end)

test("loose things hop and are put back, and nothing else is touched", function()
	local world, people = start()
	local workspace = world.game.Workspace
	local crate = thing(world, "Crate", 14, 30)
	local heavy = thing(world, "Heavy", 24, 30, { Size = Vector3.new(8, 8, 8) })
	local wall = thing(world, "Wall", 34, 0, { Anchored = true })
	local far = thing(world, "Far", 400, 0)
	local moving = thing(world, "Moving", 14, 14)
	moving.AssemblyLinearVelocity = Vector3.new(20, 0, 0)
	local door = thing(world, "Door", -14, 0)
	local hinge = ShowWorld.create(world, "Attachment", { Parent = door })
	ShowWorld.create(world, "HingeConstraint", {
		Attachment0 = hinge,
		Attachment1 = ShowWorld.create(world, "Attachment", { Parent = wall }),
		Parent = door,
	})
	local npc = ShowWorld.create(world, "Model", { Name = "Shopkeeper", Parent = workspace })
	local body = thing(world, "HumanoidRootPart", -24, 0, { Parent = npc })
	ShowWorld.create(world, "Humanoid", { Parent = npc })
	local owned = thing(world, "Owned", 0, 24)
	owned:SetNetworkOwner(people.bob)

	local params = shake(world, people, "earthquake 7")
	local home = crate.CFrame
	runTo(world, params, 14)
	assert(crate.AssemblyLinearVelocity.Y > 1, `the crate has {crate.AssemblyLinearVelocity}`)
	assert(heavy.AssemblyLinearVelocity.Y > 0, "a heavy one lies there as if nothing was")
	assert(crate.AssemblyLinearVelocity.Y < 40, "the crate flies away")
	for _, other in { wall, far, door, body, owned } do
		expect(other.AssemblyLinearVelocity.Magnitude, 0, `the speed of {other.Name}`)
	end
	expect(moving.AssemblyLinearVelocity.X, 20, "the speed of something that moved already")
	expect(owned:GetNetworkOwner(), people.bob, "who simulates something that belongs to somebody")

	-- As if it had tumbled away, no further than it can have come since the last look.
	crate.CFrame = CFrame.new(crate.Position + Vector3.new(2, 0, 1.5)) * CFrame.Angles(0, 1, 0)
	crate.AssemblyLinearVelocity = Vector3.zero
	local still = timesOf(world, params)
	runTo(world, params, still + 0.5)
	assert((crate.Position - home.Position).Magnitude < 0.01, `the crate is left at {crate.Position}`)
	assert(crate:GetNetworkOwnershipAuto(), "the server keeps simulating it")
	world:assertNoErrors()
	world:shutdown()
end)

test("things that somebody took, that are gone, or whose place is taken are left alone", function()
	local world, people = start()
	local fixed = thing(world, "Fixed", 14, 0)
	local gone = thing(world, "Gone", 24, 0)
	local blocked = thing(world, "Blocked", -20, 0)
	local taken = thing(world, "Taken", -30, 20)
	local params = shake(world, people, "earthquake 6")
	runTo(world, params, 8)
	taken:SetNetworkOwner(people.bob)
	taken.CFrame = CFrame.new(-60, 1, 20)
	fixed.Anchored = true
	fixed.CFrame = CFrame.new(50, 1, 0)
	gone:Destroy()
	blocked.CFrame = CFrame.new(-40, 1, 0)
	put(people.bob, -20, 0)
	succeed(world, people.owner, "stopearthquake", "Stopped the earthquake.")
	expect(taken.Position.X, -60, "where something is that a script gave to somebody")
	expect(taken:GetNetworkOwner(), people.bob, "who simulates it")
	expect(fixed.Position.X, 50, "where something is that a script has fixed")
	expect(blocked.Position.X, -40, "where something is on whose place somebody stands")
	put(people.bob, 60, 60)
	world:run(4)
	expect(blocked.Position.X, -20, "where it is once they have left")
	assert(blocked:GetNetworkOwnershipAuto(), "the server keeps simulating it")
	world:assertNoErrors()
	world:shutdown()
end)

test("nothing that falls off the map is lost", function()
	local world, people = start({ floor = 80 })
	local crate = thing(world, "Crate", 14, 0)
	local params = shake(world, people, "earthquake 7")
	runTo(world, params, 7)
	-- The harness has no physics, so it slides over the edge and falls by hand.
	crate.AssemblyLinearVelocity = Vector3.new(60, 0, 0)
	for step = 1, 12 do
		crate.CFrame = CFrame.new(14 + 3 * step, 1, 0)
		world:run(0.05)
	end
	crate.AssemblyLinearVelocity = Vector3.new(0, -80, 0)
	for step = 1, 8 do
		if crate.Position.X > 40 then
			crate.CFrame = CFrame.new(50, 1 - 4 * step, 0)
		end
		world:run(0.05)
	end
	assert((crate.Position - Vector3.new(14, 1, 0)).Magnitude < 0.01, `it is at {crate.Position}`)
	world:shutdown()
end)

test("what somebody carries or a script puts elsewhere is theirs from then on", function()
	local world, people = start()
	local workspace = world.game.Workspace
	local coin, box = thing(world, "Coin", 14, 10), thing(world, "Box", 18, 16)
	local tool = ShowWorld.create(world, "Tool", { Name = "Sword", Parent = workspace })
	local handle = thing(world, "Handle", 10, 14, { Parent = tool })
	local params = shake(world, people, "earthquake 7")
	runTo(world, params, 2)
	-- An NPC takes the box, as games do it.
	local npc = ShowWorld.create(world, "Model", { Name = "Porter", Parent = workspace })
	local body = thing(world, "HumanoidRootPart", -24, 0, { Parent = npc })
	ShowWorld.create(world, "Humanoid", { Parent = npc })
	box.CFrame = CFrame.new(-24, 3, 0)
	ShowWorld.create(world, "WeldConstraint", { Part0 = box, Part1 = body, Parent = box })
	handle.CFrame = CFrame.new(200, 3, 0)
	put(people.bob, 200, 0)
	people.bob.Character.Humanoid:EquipTool(tool)
	coin.CFrame = CFrame.new(150, 1, 150)
	runTo(world, params, 12)
	for _, one in { coin, box, handle } do
		expect(one.AssemblyLinearVelocity.Magnitude, 0, `the speed of {one.Name}`)
	end
	succeed(world, people.owner, "stopearthquake")
	world:run(4)
	expect(coin.Position.X, 150, "where a coin is that the game has put elsewhere")
	expect(box.Position.X, -24, "where the box is that an NPC carries")
	expect(handle.Position.X, 200, "where the sword is that somebody holds")
	world:assertNoErrors()
	world:shutdown()
end)

test("what others knock over is put back as well, and what stood on something waits for that", function()
	local world, people = start()
	local bricks = {}
	for index = 1, 200 do
		bricks[index] = thing(world, "Brick", index % 20 * 3 - 30, 20 + math.floor(index / 20) * 3)
	end
	local lower = thing(world, "Lower", -40, 0)
	local upper = thing(world, "Upper", -40, 0, { Position = Vector3.new(-40, 3, 0) })
	local params = shake(world, people, "earthquake 9")
	runTo(world, params, 9)
	local hop = 0
	for _, brick in bricks do
		hop += if brick.AssemblyLinearVelocity.Magnitude > 0 then 1 else 0
		brick.AssemblyLinearVelocity = Vector3.zero
		brick.CFrame += Vector3.new(0, 0, 3.5)
	end
	assert(hop > 40 and hop <= 90, `{hop} bricks hop`)
	for index, one in { lower, upper } do
		one.AssemblyLinearVelocity = Vector3.zero
		one.CFrame = CFrame.new(-44, 1, 2 * index)
	end
	put(people.bob, -40, 0)
	succeed(world, people.owner, "stopearthquake")
	for index, brick in bricks do
		expect(brick.Position.Z, 20 + math.floor(index / 20) * 3, `where brick {index} is`)
		assert(brick:GetNetworkOwnershipAuto(), "the server keeps simulating a brick")
	end
	expect(
		upper.Position.X,
		-44,
		"where the upper one is while somebody stands in the place of the lower one"
	)
	put(people.bob, 60, 60)
	world:run(4)
	expect(lower.Position.Y, 1, "the height of the lower one")
	expect(upper.Position.Y, 3, "the height of the upper one")
	world:assertNoErrors()
	world:shutdown()
end)

test("on a map full of loose things none hops, since not all of them could be put back", function()
	local world, people = start()
	local bricks = {}
	for index = 1, 620 do
		bricks[index] = thing(world, "Brick", index % 25 * 2.5 - 30, 8 + math.floor(index / 25) * 2.2)
	end
	local params = shake(world, people, "earthquake 9")
	runTo(world, params, 9)
	for _, brick in bricks do
		expect(brick.AssemblyLinearVelocity.Magnitude, 0, "the speed of a brick")
	end
	world:assertNoErrors()
	world:shutdown()
end)

--- Lets Tremor go through several of strength 9 at a place at once, and returns how somebody is pushed: { t, seed, kind,
--- push }.
local function pushesOf(world, player, position)
	local services = world.root.proxy.Server.Services
	local Tremor, Stumble =
		world:require(world.root.proxy.Features.Earthquake.Server.Tremor), world:require(services.Stumble)
	local pushes = {}
	local t, seed = 0, 0
	for _, kind in { "Fall", "Stagger" } do
		Stumble[kind] = function(who, push)
			if who == player then
				table.insert(pushes, { t = t, seed = seed, kind = kind, push = push })
			end
		end
	end
	for index = 1, 12 do
		seed = index
		local tremor = Tremor.new({ Position = position, Strength = 9, Seed = seed })
		for step = 0, 450 do
			t = step / 10
			tremor:Step(t)
		end
		tremor:Finish()
	end
	return pushes
end

test("nobody is pushed over an edge", function()
	for _, width in { 4, 400 } do
		local world, people = start({
			build = function(world)
				-- Bob stands on a pole, or two studs from the edge of a roof that goes on to the right.
				ShowWorld.create(world, "Part", {
					Anchored = true,
					Size = Vector3.new(width, 60, width),
					Position = Vector3.new(38 + width / 2, 30, 0),
					Parent = world.game.Workspace,
				})
			end,
		})
		put(people.bob, 40, 0, 60)
		local pushes = pushesOf(world, people.bob, Vector3.zero)
		if width == 4 then
			expect(#pushes, 0, "how often somebody on a pole is pushed")
		else
			assert(#pushes > 60, `somebody at an edge only stumbles {#pushes} times`)
			for _, one in pushes do
				-- As far as they slide.
				local slide = one.push.X * if one.kind == "Fall" then 0.45 else 0.25
				assert(slide > -2, `somebody is pushed off a roof, by {one.push}`)
			end
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("the pause after a fall begins when somebody falls, however far away they are", function()
	local world, people = start()
	put(people.bob, 700, 0)
	local pushes = pushesOf(world, people.bob, Vector3.zero)
	local seed, falls, rests = 0, 0, 0
	for _, one in pushes do
		if one.seed ~= seed then
			seed, falls, rests = one.seed, 0, 0
		end
		assert(one.t >= rests - 0.11, `something happens to him {rests - one.t} seconds too soon`)
		if one.kind == "Fall" then
			falls, rests = falls + 1, one.t + 6
			assert(falls <= 3, `he falls {falls} times`)
		end
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("the anti-cheat leaves room for a fall while somebody runs fast", function()
	local world, people = start()
	succeed(world, people.owner, "speed bob 60")
	local params = shake(world, people, "earthquake 9")
	local Allowances = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Allowances)
	local seen = 0
	while now(world) < params.At + 34 do
		world:run(0.1)
		local updates = told(world, people.bob, "Trip")
		if #updates > seen and updates[#updates].Enabled then
			local push = updates[#updates].Params.Push.Magnitude
			local limits = Allowances.Get(people.bob, os.clock())
			assert(limits.Speed >= 60 + push, `he may only move at {limits.Speed}`)
			assert(limits.Speed < 90, `he may move at {limits.Speed}`)
		end
		seen = #updates
	end
	assert(seen > 0, "he never falls")
	world:shutdown()
end)

test("when something goes wrong the rest goes on, and there can be another one", function()
	local world, people = start()
	local crate = thing(world, "Crate", 14, 30)
	local Tremor = world:require(world.root.proxy.Features.Earthquake.Server.Tremor)
	local step = Tremor.Step
	Tremor.Step = function(self, t)
		if t > 5 then
			error("a problem")
		end
		step(self, t)
	end
	local params = shake(world, people, "earthquake 4")
	local _, _, over = timesOf(world, params)
	runTo(world, params, over + 1)
	assert(crate:GetNetworkOwnershipAuto(), "the server keeps simulating the crate")
	Tremor.Step = step
	shake(world, people, "earthquake 4")
	world:shutdown()
end)

test("clones fall over but are not lost, and bots keep away from where it cracks", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local clone = ShowWorld.clone(world, people.owner, people.bob, 30, 30)
	local params = shake(world, people, "earthquake 9")
	assert(Dangers.Find(params.Position, 0), "nobody hears of it")
	local Copies = world:require(world.root.proxy.Server.Services.Copies)
	local fell = false
	for _ = 1, 260 do
		world:run(0.1)
		fell = fell or not Copies.Stands(Copies.GetAll()[1])
	end
	assert(fell, "a clone stands through the strongest")
	assert(clone.Parent, "a clone is gone")
	succeed(world, people.owner, "stopearthquake")
	expect(Dangers.Find(params.Position, 0), nil, "what bots hear of it after a stop")
	world:assertNoErrors()
	world:shutdown()
end)

test("there is one at a time, and a new one may start while a stopped one fades", function()
	local world, people = start()
	local first = shake(world, people, "earthquake 8")
	refuse(world, people.owner, "earthquake 3", "There is an earthquake already.")
	succeed(world, people.owner, "stopearthquake", "Stopped the earthquake.")
	refuse(world, people.owner, "stopearthquake", "There is no earthquake to stop.")
	local second = shake(world, people, "earthquake 3")
	assert(second.At > first.At and second.Strength == 3, "the second one doesn't begin")
	world:run(3)
	refuse(world, people.owner, "earthquake 3", "There is an earthquake already.")
	local updates = told(world, people.bob, EFFECT)
	assert(updates[#updates].Params, "the end of the first one ends the second")
	world:assertNoErrors()
	world:shutdown()
end)

test("wrong words, dead people, the chat and people without the permission are refused", function()
	local world, people = start()
	refuse(world, people.owner, "earthquake 10", "strength")
	refuse(world, people.owner, "earthquake 0", "strength")
	refuse(world, people.owner, "earthquake nan", "strength")
	refuse(world, people.mod, "earthquake 1", "")
	refuse(world, people.mod, "stopearthquake", "")
	people.owner.Character.Humanoid.Health = 0
	refuse(world, people.owner, "earthquake", "")
	expect(#told(world, people.bob, EFFECT), 0, "the number of earthquakes")
	world:shutdown()
end)

test("a stop lets everybody up, and ends what was still to come", function()
	local world, people = start()
	local params = shake(world, people, "earthquake 9")
	runTo(world, params, 9)
	succeed(world, people.owner, "stopearthquake")
	for _, player in people do
		for _, name in { "Stagger", "Trip" } do
			local updates = told(world, player, name)
			assert(#updates % 2 == 0, `{player.Name} still has {name}`)
		end
	end
	local before = {}
	for _, player in people do
		before[player] = { count(world, player) }
	end
	world:run(12)
	for _, player in people do
		local staggers, falls = count(world, player)
		expect(staggers + falls, before[player][1] + before[player][2], "what happens after a stop")
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("leaving, dying and joining in the middle break nothing", function()
	local world, people = start()
	local params = shake(world, people, "earthquake 9")
	runTo(world, params, 6)
	people.mod.Character:Destroy()
	people.bob.Character.Humanoid.Health = 0
	world:removePlayer(people.owner)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	expect(told(world, late, EFFECT)[1].Params.At, params.At, "the moment")
	world:run(110)
	world:assertNoErrors()
	world:shutdown()
end)

--- Plays one on a device from a second on, and calls a function in every frame.
local function play(world, client, params, options, look)
	local at = now(world) - (options.began or 0)
	local stop, receive = client:run(function()
		return client:require(
			world.game.ReplicatedStorage.Keystone.Features.Earthquake.Client.Effects.Earthquake
		)({
			Position = params.Position or Vector3.zero,
			At = at,
			Strength = params.Strength,
			Heading = params.Heading or 0.3,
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

--- Calls a function with every part of a name that can be seen.
local function visible(world, client, name)
	local _, base = ShowWorld.made(world, client, BASE)
	local found = {}
	for _, one in base and base:GetDescendants() or {} do
		if one.Name == name and one.Transparency < 1 then
			table.insert(found, one)
		end
	end
	return found
end

test("the ground tears open from one end to the other, in its own color, and nothing is solid", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local early, late = 0, 0
	local params = { Strength = 7, Position = Vector3.new(0, 0, -30) }
	play(world, client, params, { tier = "high", seconds = 12 }, function(t)
		if t < 4 then
			expect(#visible(world, client, "Slab"), 0, "the number of slabs before the first jolt")
		elseif t > 5 and early == 0 then
			early = #visible(world, client, "Slab")
		end
	end)
	-- What is there right after a late start is what somebody sees who joins in the middle.
	play(world, client, params, { tier = "high", began = 12, seconds = 0.2 }, function()
		late = #visible(world, client, "Slab")
		local _, base = ShowWorld.made(world, client, BASE)
		for _, one in base:GetDescendants() do
			if one:IsA("BasePart") then
				assert(one.Anchored, `{one.Name} is loose`)
				assert(not one.CanCollide and not one.CanTouch and not one.CanQuery, `{one.Name} can be felt`)
				if one.Name == "Slab" and one.Transparency < 1 then
					assert(math.abs(one.Position.Y) < 4, `a slab is {one.Position.Y} up`)
				end
			end
		end
	end)
	assert(early > 4, `{early} slabs stand up when it begins to tear`)
	assert(late > 1.3 * early, `{early} slabs become {late}`)
	world:assertNoErrors()
	world:shutdown()
end)

test("the far side of a crack stands up more, so that its near side doesn't hide it", function()
	for _, side in { 1, -1 } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(Vector3.new(0, 8, 45 * side), Vector3.new(0, 2, 0))
		end)
		local params = { Strength = 8, Heading = 0 }
		play(world, client, params, { tier = "high", began = 16, seconds = 0.2 }, function()
			local near, far, nears, fars = 0, 0, 0, 0
			for _, slab in visible(world, client, "Slab") do
				-- The upper edge.
				local top = slab.Position.Y + math.abs(slab.CFrame.XVector.Y) * slab.Size.X / 2
				if math.abs(slab.Position.X) < 40 and math.abs(slab.Position.Z) < 14 then
					if slab.Position.Z * side > 0 then
						near, nears = near + top, nears + 1
					else
						far, fars = far + top, fars + 1
					end
				end
			end
			assert(nears > 3 and fars > 3, "too few slabs")
			assert(far / fars > 1.6 * near / nears, `it is {near / nears} up here and {far / fars} there`)
		end)
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("cracks go on behind a wall, but nothing of them stands in it", function()
	local world, people = start({
		build = function(world)
			ShowWorld.create(world, "Part", {
				Name = "Wall",
				Anchored = true,
				Size = Vector3.new(1, 20, 200),
				Position = Vector3.new(20, 10, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	local client = world:bootClient(people.owner)
	world:run(1)
	local params = { Strength = 7, Heading = 0 }
	play(world, client, params, { tier = "high", began = 14, seconds = 0.2 }, function()
		local before, behind = 0, 0
		for _, one in visible(world, client, "Bottom") do
			-- Without what overlaps with the next one.
			local half = math.abs(one.CFrame.ZVector.X) * (one.Size.Z - 0.9) / 2
			assert(
				one.Position.X - half > 19.4 or one.Position.X + half < 20.6,
				`a crack goes through the wall at {one.Position}`
			)
			if one.Position.X < 20 then
				before += 1
			else
				behind += 1
			end
		end
		assert(before > 5 and behind > 5, `{before} pieces before the wall, {behind} behind it`)
	end)
	world:assertNoErrors()
	world:shutdown()
end)

test("cracks end where the ground does, and go around nothing in the air", function()
	local world, people = start({ floor = 90 })
	local client = world:bootClient(people.owner)
	world:run(1)
	play(world, client, { Strength = 9 }, { tier = "high", began = 14, seconds = 0.2 }, function()
		local bottoms = visible(world, client, "Bottom")
		assert(#bottoms > 5, `only {#bottoms} pieces`)
		for _, one in bottoms do
			local place = one.Position
			assert(math.max(math.abs(place.X), math.abs(place.Z)) < 47, `a crack hangs in the air at {place}`)
			assert(math.abs(place.Y) < 1.2, `a crack is {place.Y} up`)
		end
	end)
	world:assertNoErrors()
	world:shutdown()
end)

test("weak ones don't crack anything, and all of them fit any place without ground", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	for strength = 1, 3 do
		play(world, client, { Strength = strength }, { tier = "high", began = 6, seconds = 0.2 }, function()
			expect(#visible(world, client, "Bottom"), 0, `the number of cracks at {strength}`)
		end)
	end
	play(
		world,
		client,
		{ Strength = 9, Position = Vector3.new(0, 900, 5000) },
		{ tier = "high", seconds = 8 }
	)
	world:assertNoErrors()
	world:shutdown()
end)

test("a stopped one fades and is gone within moments", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	succeed(world, people.owner, "earthquake 8")
	world:run(11)
	assert(#visible(world, client, "Slab") > 10, "the ground isn't open")
	succeed(world, people.owner, "stopearthquake")
	world:run(1)
	local _, base = ShowWorld.made(world, client, BASE)
	assert(base, "a stopped one is gone at once")
	for _, slab in visible(world, client, "Slab") do
		assert(slab.Transparency > 0.2, `a slab is still at {slab.Transparency}`)
	end
	world:run(5)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("a device leaves nothing behind when it ends by itself, and cracks close first", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local params = shake(world, people, "earthquake 5")
	local _, _, over = timesOf(world, params)
	runTo(world, params, over - 0.15)
	expect(#visible(world, client, "Slab"), 0, "the number of slabs right before it is over")
	runTo(world, params, over + 3)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("phones have far less of it, but the same large crack", function()
	local most, ends = {}, {}
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		play(world, client, { Strength = 9 }, { tier = tier, began = 12, seconds = 1 })
		play(world, client, { Strength = 9 }, { tier = tier, began = 12, seconds = 0.4 }, function()
			local counts = ShowWorld.made(world, client, BASE)
			local total = 0
			for _, one in counts do
				total += one
			end
			most[tier] = total
			local least = math.huge
			for _, slab in visible(world, client, "Slab") do
				least = math.min(least, slab.Position.X)
			end
			ends[tier] = least
		end)
		print(`  {tier}: {most[tier]} instances`)
		world:assertNoErrors()
		world:shutdown()
	end
	assert(
		math.abs(ends.low - ends.high) < 15,
		`it ends at {ends.low} on a phone and at {ends.high} on a computer`
	)
	assert(most.low < 0.4 * most.high, `a phone has {most.low} of {most.high} instances`)
	assert(most.low < 520, `a phone has {most.low} instances`)
	assert(most.high < 1700, `there are {most.high} instances`)
end)

test("lights flash at most three times in a second, only by night, and not with reduced motion", function()
	for _, case in { "night", "day", "reduced" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world.game:GetService("Lighting").ClockTime = if case == "day" then 13 else 0
		world:run(1)
		if case == "reduced" then
			client:run(function()
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end)
		end
		local times, last = {}, nil
		play(world, client, { Strength = 9 }, { tier = "low", began = 4, seconds = 24 }, function(t)
			local _, base = ShowWorld.made(world, client, BASE)
			local far = base and base:FindFirstChild("Horizon")
			if far and far.Position ~= (last or Vector3.zero) then
				last = far.Position
				table.insert(times, t)
			end
		end)
		if case == "night" then
			assert(#times >= 5, `only {#times} lights`)
			for index = 4, #times do
				assert(times[index] - times[index - 3] > 1, "four lights within a second")
			end
		else
			expect(#times, 0, `the number of lights in the case "{case}"`)
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test(
	"the camera trembles first and rolls after that, within the limits, and is still with reduced motion",
	function()
		for _, isReduced in { false, true } do
			local world, people = start()
			local client = world:bootClient(people.owner)
			world:run(1)
			local camera, frame = client:run(function()
				if isReduced then
					client
						:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced
						:set(true)
				end
				local camera = world.game.Workspace.CurrentCamera
				camera.CameraType = Enum.CameraType.Scriptable
				camera.CFrame = CFrame.new(0, 10, 40)
				return camera, camera.CFrame
			end)
			local seen = ShakeWatch.start(world, client)
			local began = now(world)
			play(world, client, { Strength = 8 }, { tier = "low", seconds = 14 }, function() end)
			if isReduced then
				expect(seen.Turn + seen.Shift, 0, "how far the picture moves with reduced motion")
			else
				local first, after = 0, 0
				for _, one in seen.List do
					local t = one.At - began
					if t < 4 then
						first = math.max(first, one.Turn)
					elseif t > 4.5 then
						after = math.max(after, one.Turn)
					end
				end
				assert(first > 0.02 and first < 0.7, `it trembles by {first} degrees`)
				assert(after > 2 * first and after <= 2.01, `then it rolls by {after} degrees`)
				assert(
					client:run(function()
						return (camera.CFrame.Position - frame.Position).Magnitude < 0.01
					end),
					"the camera isn't put back"
				)
			end
			world:shutdown()
		end
	end
)

test("somebody who staggers is pushed the way they are told, and only on the ground", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local root, humanoid = people.owner.Character.HumanoidRootPart, people.owner.Character.Humanoid
	client:run(function()
		local effect = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Stagger)
		root.AssemblyLinearVelocity = Vector3.zero
		effect({ Push = Vector3.new(9, 0, 0) })
		local isOn = humanoid.FloorMaterial ~= Enum.Material.Air
		expect(root.AssemblyLinearVelocity.X, if isOn then 9 else 0, "the push")
		effect({})
		effect({ Push = "far" })
	end)
	world:assertNoErrors()
	world:shutdown()
end)

test("colors of the ground are those of the map", function()
	local world, people = start({
		build = function(world)
			ShowWorld.create(world, "Part", {
				Name = "Sand",
				Anchored = true,
				Color = Color3.new(1, 0, 0),
				Material = Enum.Material.Sand,
				Size = Vector3.new(300, 1, 300),
				Position = Vector3.new(0, 0, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	local client = world:bootClient(people.owner)
	world:run(1)
	play(
		world,
		client,
		{ Strength = 6, Position = Vector3.new(0, 0.5, -30) },
		{ tier = "medium", began = 10, seconds = 0.2 },
		function()
			local slabs = visible(world, client, "Slab")
			assert(#slabs > 5, "no slabs")
			for _, slab in slabs do
				expect(slab.Material, Enum.Material.Sand, "the material of a slab")
				assert(slab.Color.R > 0.7 and slab.Color.G < 0.1, "a slab has another color")
			end
		end
	)
	world:assertNoErrors()
	world:shutdown()
end)

Harness.finish()
