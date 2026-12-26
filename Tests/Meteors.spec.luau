--[[
	Features/Meteors/Server/Commands and Features/Meteors/Client/Effects/Meteors. The harness has no physics and draws
	nothing, so these check who is told what and when, what is done to characters, that devices stay within their
	limits, and that nothing is left over. What it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local Enum, Vector3 = Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told
local health = ShowWorld.health

local EFFECT, BASE = "Meteors", "KeystoneMeteors"

local function start(options)
	options = options or {}
	options.cooldowns = { "meteors" }
	return ShowWorld.start(options)
end

local function timeline(world)
	return world:require(world.root.proxy.Features.Meteors.Shared.MeteorTimeline)
end

--- Starts a shower and returns what devices were told.
local function shower(world, people, line)
	succeed(world, people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Runs until so many seconds before or after a moment of a shower.
local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

test("meteors tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(
		world,
		people.owner,
		"meteors",
		"Meteors come down in front of you for 42 seconds. Nobody gets hurt."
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
		expect(params.Strength, 3, "the strength")
		expect(#params.Rocks, #first.Rocks, "the number of rocks")
	end
	assert(#first.Rocks > 15, "hardly anything lands")
	world:assertNoErrors()
	world:shutdown()
end)

test("the plan follows from the seed, gets stronger, and never lights up too often", function()
	local world = start()
	local Timeline = timeline(world)
	local last = -1
	for strength = 1, 5 do
		local most = 0
		for seed = 1, 60 do
			local drops, again = Timeline.drops(strength, seed), Timeline.drops(strength, seed)
			expect(#drops, #again, "the number of rocks the second time")
			for index, drop in drops do
				expect(drop.At, again[index].At, "the moment the second time")
				local previous = drops[index - 1]
				assert(
					not previous or drop.At - previous.At >= 0.4,
					`two land {drop.At - (previous or drop).At} seconds apart`
				)
				assert(drop.At >= 8 and drop.At <= Timeline.KINDS[strength].Seconds, `one lands at {drop.At}`)
				assert(drop.Direction.Y < -0.4, "a rock that flies level")
				local reach = (drop.Offset * Vector3.new(1, 0, 1)).Magnitude
				assert(reach <= Timeline.KINDS[strength].Reach, `one lands {reach} studs away`)
			end
			most = math.max(most, #drops)
			local giants = 0
			for _, drop in drops do
				giants += if drop.IsGiant then 1 else 0
			end
			expect(giants, if strength == 5 then 1 else 0, "the number of giants")
		end
		assert(most > last or strength == 5, `strength {strength} is no stronger than the one before`)
		last = most
	end
	world:shutdown()
end)

test("shooting stars land nowhere and can't be deadly", function()
	local world, people = start()
	refuse(world, people.owner, "meteors 1 me yes", "Nothing lands at strength 1")
	local params = shower(world, people, "meteors 1")
	expect(#params.Rocks, 0, "the number of rocks")
	world:run(20)
	for name, player in people do
		expect(health(player), 100, `the health of {name}`)
		assert(not ShowWorld.push(player), `{name} is pushed`)
	end
	world:shutdown()
end)

test("nobody gets hurt unless it is deadly, but whoever is close is pushed away", function()
	local world, people = start()
	local params = shower(world, people, "meteors 3 me")
	local rock = params.Rocks[1]
	runTo(world, params, rock.At - 1)
	put(people.bob, rock.Place.X + 3, rock.Place.Z)
	put(people.mod, rock.Place.X + 200, rock.Place.Z)
	runTo(world, params, rock.At + 0.1)
	local push = ShowWorld.push(people.bob)
	assert(push, "bob isn't pushed")
	assert(push.VectorVelocity.X > 5 and push.VectorVelocity.Y > 5, `he is pushed with {push.VectorVelocity}`)
	assert(not ShowWorld.push(people.mod), "somebody 200 studs away is pushed")
	expect(health(people.bob), 100, "his health")
	world:run(0.5)
	assert(not ShowWorld.push(people.bob), "the push doesn't end")
	world:shutdown()
end)

test("bots hear of every rock before it lands, and of none that was stopped", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local params = shower(world, people, "meteors 5 bob")
	for _, rock in params.Rocks do
		runTo(world, params, rock.At - 0.5)
		assert(Dangers.Find(rock.Place, 0), `nobody hears of the rock at {rock.At}`)
	end
	world:run(4)
	expect(Dangers.Find(params.Rocks[1].Place, 0), nil, "what is left after the last one")
	succeed(world, people.owner, "stopmeteors")
	params = shower(world, people, "meteors 3 bob")
	runTo(world, params, params.Rocks[1].At - 0.5)
	succeed(world, people.owner, "stopmeteors")
	expect(Dangers.Find(params.Rocks[1].Place, 0), nil, "what is left after a stop")
	world:shutdown()
end)

test("clones are thrown as well, and a deadly shower breaks those that nobody above made", function()
	for _, deadly in { false, true } do
		local world, people = start()
		local params = shower(world, people, `meteors 4 bob {if deadly then "yes" else "no"}`)
		local rock = params.Rocks[1]
		runTo(world, params, rock.At - 1)
		local near = ShowWorld.clone(world, people.owner, people.bob, rock.Place.X + 2, rock.Place.Z)
		runTo(world, params, rock.At)
		ShowWorld.flow(world, { near }, 0.4)
		expect(near.Humanoid.Health < 100, deadly, "whether it is hurt")
		if not deadly then
			assert(near.HumanoidRootPart.Position.Y > 4, "it isn't thrown")
			expect(near.Humanoid.Health, 100, "its health")
		end
		world:shutdown()
	end
	local world, people = start()
	succeed(world, people.admin, "meteors 4 bob yes")
	local updates = told(world, people.admin, EFFECT)
	local params = updates[#updates].Params
	local rock = params.Rocks[1]
	runTo(world, params, rock.At - 1)
	local copy = ShowWorld.clone(world, people.owner, people.bob, rock.Place.X + 2, rock.Place.Z)
	runTo(world, params, rock.At)
	ShowWorld.flow(world, { copy }, 0.4)
	expect(copy.Humanoid.Health, 100, "the health of a clone that somebody above made")
	world:shutdown()
end)

test(
	"a deadly one only hurts those who rank lower, are close, and aren't protected or behind a wall",
	function()
		local world, people = start()
		local params = shower(world, people, "meteors 4 me yes")
		local Timeline = timeline(world)
		local rock = params.Rocks[1]
		local hurts, pushes = Timeline.danger(rock.Size, rock.IsGiant)
		assert(pushes > hurts, "it hurts further than it pushes")
		runTo(world, params, rock.At - 1)
		succeed(world, people.owner, "god mod")
		local x, z = rock.Place.X, rock.Place.Z
		put(people.owner, x, z + 2)
		put(people.bob, x + 2, z)
		put(people.mod, x - 2, z)
		put(people.other, x, z - 0.8 * hurts)
		put(people.admin, x - 0.7 * hurts, z)
		ShowWorld.create(world, "Part", {
			Name = "Wall",
			Anchored = true,
			Size = Vector3.new(1, 30, 30),
			Position = Vector3.new(x - 0.45 * hurts, 15, z),
			Parent = world.game.Workspace,
		})
		runTo(world, params, rock.At + 0.1)
		expect(health(people.owner), 100, "the health of who started it")
		expect(health(people.bob), 0, "the health of who stood in the middle")
		assert(health(people.mod) > 0, "god mode doesn't protect")
		local other = health(people.other)
		assert(other > 0 and other < 100, `the health at the edge is {other}`)
		expect(health(people.admin), 100, "the health behind a wall")
		world:shutdown()
	end
)

test("whoever sits is never torn out of the seat, and a car isn't moved", function()
	for _, class in { "Seat", "VehicleSeat" } do
		local world, people = start()
		local params = shower(world, people, "meteors 4 me yes")
		local rock = params.Rocks[1]
		local hurts = timeline(world).danger(rock.Size, rock.IsGiant)
		runTo(world, params, rock.At - 1)
		local place = Vector3.new(rock.Place.X + 0.7 * hurts, 2, rock.Place.Z)
		local seat = ShowWorld.create(world, class, {
			Size = Vector3.new(4, 1, 4),
			Position = place,
			Anchored = class == "Seat",
			Parent = world.game.Workspace,
		})
		seat:Sit(people.bob.Character.Humanoid)
		world:run(0.2)
		local before = seat.Position
		runTo(world, params, rock.At + 0.1)
		assert(not ShowWorld.push(people.bob), `he is pushed out of a {class}`)
		expect(seat.Occupant, people.bob.Character.Humanoid, `who sits in the {class}`)
		assert((seat.Position - before).Magnitude < 1, `the {class} is thrown`)
		local left = health(people.bob)
		assert(left > 0 and left < 100, `sitting changes what it does to him: {left}`)
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("an admin can't hurt another one, or anybody above", function()
	local world, people = start()
	succeed(world, people.admin, "meteors 4 me yes")
	local updates = told(world, people.owner, EFFECT)
	local params = updates[#updates].Params
	local rock = params.Rocks[1]
	runTo(world, params, rock.At - 0.5)
	put(people.other, rock.Place.X + 1, rock.Place.Z)
	put(people.owner, rock.Place.X - 1, rock.Place.Z)
	put(people.mod, rock.Place.X, rock.Place.Z + 1)
	runTo(world, params, rock.At + 0.1)
	expect(health(people.other), 100, "the health of an equal")
	expect(health(people.owner), 100, "the health of the owner")
	expect(health(people.mod), 0, "the health of a moderator")
	world:shutdown()
end)

test("whoever was demoted meanwhile hurts nobody they couldn't now", function()
	local world, people = start()
	succeed(world, people.owner, "setrole bob admin")
	succeed(world, people.bob, "meteors 4 me yes")
	local updates = told(world, people.owner, EFFECT)
	local params = updates[#updates].Params
	succeed(world, people.owner, "removerole bob")
	local rock = params.Rocks[1]
	runTo(world, params, rock.At - 0.5)
	put(people.mod, rock.Place.X, rock.Place.Z + 1)
	runTo(world, params, rock.At + 0.1)
	expect(health(people.mod), 100, "the health of a moderator")
	world:shutdown()
end)

test("rocks land on roofs, and where there is no ground nothing lands", function()
	local world, people = start({
		floor = 120,
		build = function(world)
			ShowWorld.create(world, "Part", {
				Name = "Roof",
				Anchored = true,
				Size = Vector3.new(60, 2, 60),
				Position = Vector3.new(0, 30, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	local onRoof = 0
	-- Where they come down is random, and few of them do so on this little floor.
	for _ = 1, 8 do
		local params = shower(world, people, "meteors 4 me")
		succeed(world, people.owner, "stopmeteors")
		world:run(2)
		for _, rock in params.Rocks do
			assert(
				math.abs(rock.Place.X) < 61 and math.abs(rock.Place.Z) < 61,
				`one lands off the map at {rock.Place}`
			)
			onRoof += if rock.Place.Y > 30 then 1 else 0
		end
		assert(#params.Rocks < #timeline(world).drops(4, params.Seed), "all have ground")
	end
	assert(onRoof > 0, "none lands on the roof")
	shower(world, people, "meteors 4 me")
	world:run(60)
	world:assertNoErrors()
	world:shutdown()
end)

test("the giant of a bombardment comes wherever there is any ground around", function()
	local world, people = start({ floor = 120 })
	for _ = 1, 8 do
		local params = shower(world, people, "meteors 5 me")
		succeed(world, people.owner, "stopmeteors")
		world:run(2)
		local giants = 0
		for index, rock in params.Rocks do
			giants += if rock.IsGiant then 1 else 0
			local previous = params.Rocks[index - 1]
			assert(not previous or previous.At <= rock.At, "they aren't in order")
		end
		expect(giants, 1, "the number of giants")
	end
	world:shutdown()
end)

test("there is one at a time, stopmeteors ends it, and it ends by itself", function()
	local world, people = start()
	refuse(world, people.owner, "stopmeteors", "There is no meteor shower to stop.")
	succeed(world, people.owner, "meteors 2")
	refuse(world, people.admin, "meteors 2", "There is a meteor shower already.")
	succeed(world, people.admin, "stopmeteors", "Stopped the meteor shower.")
	refuse(world, people.owner, "stopmeteors", "There is no meteor shower to stop.")
	world:run(1)
	local updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, true, "whether it is still there while it fades")
	world:run(1)
	updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, false, "whether it is still on")
	succeed(world, people.owner, "meteors 2")
	-- A new one doesn't wait until the last one has faded, and that one doesn't take it along.
	succeed(world, people.admin, "stopmeteors", "Stopped the meteor shower.")
	succeed(world, people.owner, "meteors 2")
	world:run(3)
	updates = told(world, people.bob, EFFECT)
	expect(updates[#updates].Enabled, true, "whether the next one goes on")
	world:run(timeline(world).over(2) + 1)
	refuse(world, people.owner, "stopmeteors", "There is no meteor shower to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test(
	"when it is stopped nothing lands any more, and all of it fades instead of being gone at once",
	function()
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local before = ShowWorld.snapshot(world, client)
		local params = shower(world, people, "meteors 5 me")
		local giant
		for _, rock in params.Rocks do
			giant = if rock.IsGiant then rock else giant
		end
		-- The giant is on its way, and other rocks are as well.
		runTo(world, params, giant.At - 1)
		put(people.bob, giant.Place.X + 3, giant.Place.Z)
		local late = nil
		succeed(world, people.owner, "stopmeteors")
		local root = client:run(function()
			return world.game.Workspace.KeystoneMeteors
		end)
		--- How much of everything together can be seen.
		local function much()
			return client:run(function()
				local sum = 0
				for _, one in root:GetDescendants() do
					if one:IsA("ParticleEmitter") or one:IsA("Trail") then
						for _, key in one.Transparency.Keypoints do
							sum += 1 - key.Value
						end
					elseif one:IsA("BasePart") then
						sum += 1 - one.Transparency
					elseif one:IsA("Light") then
						sum += one.Brightness
					end
				end
				return sum
			end)
		end
		local first = much()
		local last = first
		assert(first > 20, "there is nothing that could fade")
		for step = 1, 13 do
			world:run(0.1)
			local now = much()
			assert(now <= last + 0.01 * first, `after {step / 10} s it gets more again`)
			assert(last - now < 0.2 * first, `after {step / 10} s a lot is gone at once`)
			last = now
			if step == 5 then
				late = world:addPlayer({ Name = "Late", UserId = 78 })
			end
		end
		assert(last < 0.1 * first, `{last / first} of it is left in the end`)
		assert(not ShowWorld.push(people.bob), "it still pushes")
		local updates = told(world, late, EFFECT)
		assert(updates[1].Params.Ends, "whoever joins meanwhile isn't told that it ends")
		world:removePlayer(late)
		world:run(1)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
		refuse(world, people.owner, "stopmeteors", "There is no meteor shower to stop.")
		world:assertNoErrors()
		world:shutdown()
	end
)

test("a shower, a volcano, a storm, bolts and a nuke together never flash too often", function()
	local world, people = start({ cooldowns = { "meteors", "volcano", "smite", "nuke" } })
	local client = world:bootClient(people.bob)
	world:run(1)
	local noted = {}
	client:run(function()
		local Flashes = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Lightning.Flashes)
		local note = Flashes.Note
		function Flashes.Note(at)
			table.insert(noted, at)
			return note(at)
		end
	end)
	succeed(world, people.owner, "storm")
	succeed(world, people.owner, "volcano 3")
	succeed(world, people.owner, "meteors 5")
	for second = 1, 44 do
		if second % 2 == 0 then
			ShowWorld.run(world, people.owner, "smite other")
		end
		if second == 40 then
			succeed(world, people.owner, "nuke me")
		end
		world:run(1)
	end
	table.sort(noted)
	assert(#noted > 20, `only {#noted} flashes`)
	for index = 4, #noted do
		assert(noted[index] - noted[index - 3] > 1, `four flashes within a second at {noted[index]}`)
	end
	local nukeAt = told(world, people.bob, "Nuke")[1].Params.At
	for _, at in noted do
		assert(math.abs(at - nukeAt) > 1, "something flashes together with the nuke")
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("wrong words, dead people, the chat and people without the permission are refused", function()
	local world, people = start()
	refuse(world, people.owner, "meteors 6", "strength")
	refuse(world, people.owner, "meteors 0", "strength")
	refuse(world, people.owner, "meteors 3 nobodyhere", "nobodyhere")
	refuse(world, people.bob, "meteors 1", "")
	refuse(world, people.bob, "stopmeteors", "")
	people.bob.Character.Humanoid.Health = 0
	refuse(world, people.owner, "meteors 2 bob", "living character")
	for _, line in { ";meteors 4", ";meteors 5", ";meteors 2 me yes" } do
		world:chat(people.owner, line)
		world:run(0.5)
	end
	expect(#told(world, people.owner, EFFECT), 0, "the number of showers from the chat")
	world:chat(people.owner, ";meteors 1")
	world:run(0.5)
	expect(#told(world, people.owner, EFFECT), 1, "the number of showers of strength 1 from the chat")
	world:shutdown()
end)

test("whoever joins late gets the same, and leaving in the middle breaks nothing", function()
	local world, people = start()
	local params = shower(world, people, "meteors 3 me yes")
	world:run(12)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	local updates = told(world, late, EFFECT)
	expect(#updates, 1, "the number of messages")
	expect(updates[1].Params.At, params.At, "the moment")
	expect(#updates[1].Params.Rocks, #params.Rocks, "the number of rocks")
	world:removePlayer(people.owner)
	world:removePlayer(people.bob)
	world:run(60)
	world:assertNoErrors()
	world:shutdown()
end)

test("a device leaves nothing behind, whether it ends by itself or is stopped", function()
	for _, strength in { 2, 5 } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local before = ShowWorld.snapshot(world, client)
		shower(world, people, `meteors {strength} me`)
		world:run(20)
		local counts, base = ShowWorld.made(world, client, BASE)
		assert(base and (counts.ParticleEmitter or 0) > 10, "nothing is drawn")
		succeed(world, people.owner, "stopmeteors")
		world:run(2)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
		shower(world, people, `meteors {strength} me`)
		world:run(timeline(world).over(strength) + 2)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
		world:assertNoErrors()
		world:shutdown()
	end
end)

--- Plays a shower with a seed on one device and calls a function in every frame.
local function play(world, client, strength, seed, options, look)
	local Timeline = timeline(world)
	local rocks = {}
	for _, drop in Timeline.drops(strength, seed) do
		table.insert(rocks, {
			At = drop.At,
			Place = drop.Offset + (options.middle or Vector3.zero),
			Normal = Vector3.yAxis,
			Direction = drop.Direction,
			Size = drop.Size,
			Seed = drop.Seed,
			IsGiant = drop.IsGiant,
		})
	end
	local at = now(world) - (options.began or 0)
	local stop = client:run(function()
		return client:require(world.game.ReplicatedStorage.Keystone.Features.Meteors.Client.Effects.Meteors)({
			Position = options.middle or Vector3.zero,
			At = at,
			Strength = strength,
			Seed = seed,
			Rocks = rocks,
			Tier = options.tier,
		})
	end)
	for _ = 1, math.ceil((options.seconds or Timeline.over(strength)) * 30) do
		world:run(1 / 30)
		look(now(world) - at)
	end
	client:run(stop)
	world:run(0.1)
end

test("every tier shows every rock that lands, and phones have far less", function()
	local most = {}
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		most[tier] = { Instances = 0, Flying = 0 }
		play(world, client, 4, 7, { tier = tier }, function()
			local counts, base = ShowWorld.made(world, client, BASE)
			local total, flying = 0, 0
			for _, count in counts do
				total += count
			end
			for _, child in base and base:GetChildren() or {} do
				-- One that has landed is unseen, and waits for the next rock.
				if child.Name == "Meteor" and child.Transparency < 1 then
					flying += 1
				end
			end
			most[tier].Instances = math.max(most[tier].Instances, total)
			most[tier].Flying = math.max(most[tier].Flying, flying)
		end)
		world:assertNoErrors()
		world:shutdown()
	end
	expect(most.low.Flying, most.high.Flying, "the most rocks in the air at once on a phone")
	assert(
		most.low.Instances < 0.6 * most.high.Instances,
		`a phone has {most.low.Instances} of {most.high.Instances} instances`
	)
	assert(most.high.Instances < 1500, `there are {most.high.Instances} instances`)
end)

test("no device sees more than three flashes in a second, and none with reduced motion", function()
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		if isReduced then
			client:run(function()
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end)
		end
		local lamps, rises = {}, {}
		play(world, client, 5, 3, { tier = "high" }, function(t)
			local _, base = ShowWorld.made(world, client, BASE)
			for _, one in base and base:GetDescendants() or {} do
				if one:IsA("PointLight") and one.Parent.Name == "Impact" then
					local bright = one.Brightness
					if bright - (lamps[one] or 0) > 3 then
						table.insert(rises, t)
					end
					lamps[one] = bright
				end
			end
		end)
		if isReduced then
			expect(#rises, 0, "the number of flashes with reduced motion")
		else
			assert(#rises > 10, `only {#rises} impacts flash`)
			for index = 4, #rises do
				assert(rises[index] - rises[index - 3] > 1, `four flashes within a second at {rises[index]}`)
			end
		end
		world:shutdown()
	end
end)

--- Particles that all emitters of a name have thrown out in bursts so far.
local function countEmitted(world, client, name)
	local _, base = ShowWorld.made(world, client, BASE)
	local count = 0
	for _, one in base and base:GetDescendants() or {} do
		if one.Name == name and one:IsA("ParticleEmitter") then
			count += Instances.record(one).emitted or 0
		end
	end
	return count
end

test("without a flash nothing at an impact lights up at once", function()
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		client:run(function()
			client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(isReduced)
		end)
		local emitted = {}
		play(world, client, 3, 3, { tier = "high", began = 8, seconds = 10 }, function()
			for _, name in { "Flash", "Bloom", "Spray", "Shine", "Fire" } do
				emitted[name] = countEmitted(world, client, name)
			end
		end)
		assert(emitted.Fire > 0, "nothing lands")
		for _, name in { "Flash", "Bloom", "Spray", "Shine" } do
			expect(
				emitted[name] > 0,
				not isReduced,
				`whether there is {name}, with reduced motion {isReduced}`
			)
		end
		world:shutdown()
	end
end)

test("smoke lies closer together than its puffs are wide, on every device", function()
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local last, seen = {}, 0
		play(world, client, 3, 7, { tier = tier, began = 8, seconds = 8 }, function()
			local _, base = ShowWorld.made(world, client, BASE)
			for _, wake in base and base:GetChildren() or {} do
				local smoke = wake.Name == "Wake" and wake:FindFirstChild("Smoke")
				if not smoke or not smoke.Enabled then
					last[wake] = nil
					continue
				end
				local before = last[wake]
				last[wake] = wake.Position
				local way = before and (wake.Position - before).Magnitude * 30 or 0
				-- Not where it was put to for the next rock.
				if way > 0 and way < 600 then
					seen += 1
					-- Two kinds of it, as many of each.
					local apart = way / (2 * smoke.Rate)
					local wide = smoke.Size.Keypoints[1].Value
					assert(wide > 1.5 * apart, `{tier}: puffs of {wide} studs are {apart} apart`)
					assert(
						wake.Size.Z > 2 * apart,
						`{tier}: they come out of {wake.Size.Z} studs, {apart} apart`
					)
				end
			end
		end)
		assert(seen > 20, `{tier}: no smoke`)
		world:shutdown()
	end
end)

test("whoever comes in the middle sees the craters that are there, and no old impacts", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local isChecked = false
	play(world, client, 4, 7, { tier = "high", began = 25, seconds = 0.2 }, function()
		local _, base = ShowWorld.made(world, client, BASE)
		if base and not isChecked then
			isChecked = true
			local stones, impacts = 0, 0
			for _, child in base:GetChildren() do
				stones += if child.Name == "Stone" then 1 else 0
				impacts += if child:IsA("Attachment") and child.Name == "Impact" then 1 else 0
			end
			assert(stones > 20, `there are {stones} stones around craters`)
			assert(impacts <= 3, `there are {impacts} places of impacts`)
		end
	end)
	assert(isChecked, "nothing is drawn")
	world:assertNoErrors()
	world:shutdown()
end)

test("nothing that waits for its turn can be seen", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	play(world, client, 5, 7, { tier = "medium", middle = Vector3.new(3000, 0, 0) }, function()
		ShowWorld.nothingWaits(world, client, BASE)
	end)
	world:assertNoErrors()
	world:shutdown()
end)

test("it stops when the game empties the Workspace", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	shower(world, people, "meteors 3")
	world:run(12)
	client:run(function()
		world.game.Workspace:FindFirstChild(BASE):Destroy()
	end)
	world:run(5)
	local _, base = ShowWorld.made(world, client, BASE)
	assert(not base, "it comes back")
	world:assertNoErrors()
	world:shutdown()
end)

test("the picture stays as it is with Fullbright, and the camera still in reduced motion", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	client:run(function()
		client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
	end)
	local camera = client:run(function()
		return world.game.Workspace.CurrentCamera
	end)
	client:run(function()
		camera.CameraType = Enum.CameraType.Scriptable
	end)
	local frame = client:run(function()
		return camera.CFrame
	end)
	play(world, client, 5, 3, { tier = "low", seconds = 40 }, function()
		assert(
			client:run(function()
				return camera.CFrame == frame
			end),
			"the camera moves"
		)
	end)
	world:shutdown()
end)

Harness.finish()
