--[[
	Features/Sandstorm/Server/Commands, Features/Sandstorm/Server/Sand and Gust, and
	Features/Sandstorm/Client/Effects/Sandstorm and Gale. The harness has no physics and draws nothing, so these check
	where the wall is and when, whom the wind pushes and how hard, that the anti-cheat is told, that shelter works, that
	nobody is moved while they stand, that no more than the allowed flashes are seen, that joints are given back, and
	that nothing is left over. What it looks and feels like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test
local create, expect, put, refuse, succeed, told =
	ShowWorld.create, ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

local function start(options)
	options = options or {}
	options.cooldowns = { "sandstorm", "tornado", "fly" }
	return ShowWorld.start(options)
end

local function timelineOf(world)
	return world:require(world.root.proxy.Features.Sandstorm.Shared.SandstormTimeline)
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts one and returns what devices were told.
local function storm(world, people, line)
	succeed(world, people.owner, line)
	local updates = told(world, people.owner, "Sandstorm")
	return updates[#updates].Params
end

local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

--- What pushes somebody in the wind, or nil.
local function gale(player)
	local attachment = player.Character.HumanoidRootPart:FindFirstChild("KeystoneGale")
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity"), attachment
end

local function pullOf(player)
	local _, attachment = gale(player)
	return attachment and attachment:GetAttribute("Pull")
end

test("the wall comes at a steady speed, and gusts and the end are smooth", function()
	local world = start()
	local Timeline = timelineOf(world)
	local one =
		{ Heading = Vector3.xAxis, Place = Vector3.new(50, 0, 0), Seconds = 20, Strength = 2, Seed = 3 }
	expect(Timeline.distance(one, one.Place, 0), Timeline.FROM, "how far away it begins")
	assert(math.abs(Timeline.distance(one, one.Place, Timeline.ARRIVES)) < 1e-6, "it is late")
	-- Whoever is nearer to where it comes from is in it sooner, but nobody has to wait for ever.
	local near = Timeline.distance(one, Vector3.new(-250, 0, 0), 5)
	assert(math.abs(near - (Timeline.FROM - 300 - 5 * Timeline.SPEED)) < 1e-6, `it is {near} studs away`)
	assert(
		Timeline.distance(one, Vector3.new(90000, 0, 0), 30) < 0,
		"it never gets to the end of a large map"
	)
	local _, over = Timeline.times(one.Seconds)
	local last, lastGust = 0, Timeline.gust(3, 0)
	local most, least = 0, 1
	for step = 0, over * 30 do
		local t = step / 30
		local density, gust = Timeline.density(one, one.Place, t), Timeline.gust(3, t)
		assert(math.abs(density - last) < 0.02 and math.abs(gust - lastGust) < 0.05, `it jumps at {t}`)
		assert(density >= 0 and density <= 1 and gust > 0.4 and gust <= 1, `{density} and {gust} at {t}`)
		last, lastGust, most, least = density, gust, math.max(most, gust), math.min(least, gust)
	end
	assert(last < 1e-4, "something of it is left")
	assert(most - least > 0.2, "the wind always blows the same")
end)

test("who may run them, and what they take", function()
	local world, people = start()
	refuse(world, people.bob, "sandstorm", "")
	refuse(world, people.bob, "stopsandstorm", "")
	refuse(world, people.owner, "stopsandstorm", "no sandstorm")
	refuse(world, people.owner, "sandstorm mud", "")
	refuse(world, people.owner, "sandstorm strong me 5", "15")
	refuse(world, people.owner, "sandstorm strong me 5000", "300")
	refuse(world, people.owner, "sandstorm strong me nan", "")
	local before = people.owner.Character
	people.owner.Character = nil
	refuse(world, people.owner, "sandstorm", "")
	people.owner.Character = before
	expect(#told(world, people.owner, "Sandstorm"), 0, "storms so far")
	succeed(world, people.owner, "haboob 3 bob 20", "gets to Bob in 17 seconds")
	refuse(world, people.owner, "sandstorm", "stopsandstorm")
	local params = told(world, people.bob, "Sandstorm")[1].Params
	expect(params.Strength, 3, "the strength")
	assert(
		math.abs(params.Heading.Magnitude - 1) < 1e-6 and params.Heading.Y == 0,
		`it blows to {params.Heading}`
	)
	-- From in front of them.
	assert(
		params.Heading:Dot(people.bob.Character.HumanoidRootPart.CFrame.LookVector) < -0.9,
		"it comes from behind"
	)
	world:assertNoErrors()
end)

test("the wind slows down whoever is out in it, and nobody else", function()
	local world, people = start()
	local Effects = world:require(world.root.proxy.Server.Effects)
	local params = storm(world, people, "sandstorm extreme me 30")
	local Timeline = timelineOf(world)
	local kind = Timeline.KINDS[3]
	runTo(world, params, Timeline.ARRIVES - 3)
	expect(pullOf(people.bob), nil, "the wind before it is there")

	-- Admin has a wall between them and the wind, Other only a roof, Mod flies, and Bob stands in the open.
	put(people.admin, 100, 0)
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(14, 20, 14),
		Position = Vector3.new(100, 8, 0) - params.Heading * 16,
		Parent = world.game.Workspace,
	})
	put(people.other, -100, 0)
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(12, 1, 12),
		Position = Vector3.new(-100, 11, 0),
		Parent = world.game.Workspace,
	})
	succeed(world, people.owner, "fly mod")
	runTo(world, params, Timeline.ARRIVES + 6)
	local pull = pullOf(people.bob)
	assert(pull, "Bob doesn't feel the wind")
	assert(pull.Y == 0 and pull:Dot(params.Heading) > 0.9 * pull.Magnitude, `it blows to {pull}`)
	assert(
		pull.Magnitude <= kind.Push + 1e-6 and pull.Magnitude > 0.35 * kind.Push,
		`it blows with {pull.Magnitude}`
	)
	-- They can always walk against it.
	assert(pull.Magnitude < 0.9 * 16, "nobody gets on against it")
	expect(gale(people.bob).MaxAxesForce.Y, 0, "the force upwards")
	expect(pullOf(people.admin), nil, "the wind behind a wall")
	assert(pullOf(people.other).Magnitude < 0.75 * pull.Magnitude, "a roof is no help")
	expect(pullOf(people.mod), nil, "the wind on somebody who flies")

	-- Whoever dies, comes back or leaves.
	succeed(world, people.owner, "respawn bob")
	world:run(1)
	assert(pullOf(people.bob), "the wind forgot Bob after he came back")
	expect(#people.bob.Character.HumanoidRootPart:GetChildren() > 0, true, "Bob")
	people.other:Kick()
	world:run(0.5)

	-- A tornado is stronger.
	Effects.StartOnBoth(people.bob, "Wind", function()
		return function() end
	end, {}, { Limits = { Speed = 40 } })
	world:run(0.5)
	expect(pullOf(people.bob), nil, "two winds at once")
	Effects.Stop(people.bob, "Wind")
	world:run(0.5)
	assert(pullOf(people.bob), "the wind doesn't come back")

	expect(ShowWorld.health(people.bob), 100, "the health of Bob")
	succeed(world, people.owner, "stopsandstorm", "clears up")
	refuse(world, people.owner, "stopsandstorm", "no sandstorm")
	world:run(Timeline.STOP + 1)
	for _, player in { people.owner, people.admin, people.mod, people.bob } do
		expect(gale(player), nil, "what is left of the wind")
		expect(Effects.Has(player, "Sandstorm"), false, "the show after its end")
		expect(Effects.Has(player, "Gale"), false, "the wind after its end")
	end
	world:assertNoErrors()
end)

test("somebody who stands stays there, and walking adds to the wind at once", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local params = storm(world, people, "sandstorm strong me 30")
	runTo(world, params, timelineOf(world).ARRIVES + 5)
	local function pusher()
		return client:run(function()
			local found = gale(people.bob)
			return { Enabled = found.Enabled, Velocity = found.VectorVelocity }
		end)
	end
	expect(pusher().Enabled, false, "the push on somebody who stands")
	client:run(function()
		people.bob.Character.Humanoid:Move(-params.Heading)
	end)
	world:run(0.1)
	local against = pusher()
	expect(against.Enabled, true, "the push on somebody who walks")
	local speed = against.Velocity:Dot(-params.Heading)
	assert(speed > 5 and speed < 0.9 * 16 - 2, `against it they walk with {speed}`)
	client:run(function()
		people.bob.Character.Humanoid:Move(params.Heading)
	end)
	world:run(0.1)
	assert(pusher().Velocity:Dot(params.Heading) > 16, "nobody is faster with the wind")
	client:run(function()
		people.bob.Character.Humanoid:Move(Vector3.zero)
	end)
	world:run(0.1)
	expect(pusher().Enabled, false, "the push after stopping")
	world:assertNoErrors()
end)

test("the light, the camera and the joints are as they were, also when it is stopped", function()
	for _, clock in { 14, 0 } do
		for _, newJoints in { false, true } do
			local world, people = start({
				newJoints = newJoints,
				build = function(world)
					world.game.Lighting.ClockTime = clock
				end,
			})
			local client = world:bootClient(people.bob)
			world:run(1)
			local before = ShowWorld.snapshot(world, client)
			local params = storm(world, people, "sandstorm extreme bob 15")
			local Timeline = timelineOf(world)
			runTo(world, params, 10)
			assert(
				client:run(function()
					return world.game.Workspace.KeystoneSandstorm:FindFirstChild("Wall") ~= nil
				end),
				"there is no wall"
			)
			runTo(world, params, Timeline.ARRIVES + 8)
			client:run(function()
				expect(
					world.game.Workspace.KeystoneSandstorm:FindFirstChild("Wall"),
					nil,
					"the wall after it has passed"
				)
			end)
			assert(#ShowWorld.told(world, people.bob, "Sandstorm") == 1, "it was sent more than once")
			local changed = 0
			for path, value in ShowWorld.snapshot(world, client) do
				if before[path] ~= value and string.find(path, "%.Transform$") and before[path] then
					changed += 1
				end
			end
			assert(changed >= 3, `{changed} joints lean into the wind`)
			if newJoints then
				succeed(world, people.owner, "stopsandstorm")
				world:run(Timeline.STOP + 4)
			else
				world:run(15 + Timeline.CLEARS)
			end
			ShowWorld.same(before, ShowWorld.snapshot(world, client))
			world:assertNoErrors()
		end
	end
end)

test("whoever faces the wind leans into it, and has a hand in front of the face, but not in it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local params = storm(world, people, "sandstorm extreme bob 30")
	local character = people.bob.Character
	character:PivotTo(CFrame.lookAlong(character:GetPivot().Position, -params.Heading))
	runTo(world, params, timelineOf(world).ARRIVES + 8)
	-- The harness moves no limbs, so this adds the joints up as the engine does, from where they are in a usual body.
	local function turned(part, joint)
		return client:run(function()
			return client:getDrawn(character[part][joint])
		end)
	end
	local waist = turned("UpperTorso", "Waist")
	local neck = waist * CFrame.new(0, 1.05, 0) * turned("Head", "Neck")
	local elbow = waist
		* CFrame.new(1.25, 0.9, 0)
		* turned("RightUpperArm", "RightShoulder")
		* CFrame.new(0, -0.9, 0)
		* turned("RightLowerArm", "RightElbow")
	local head, hand = neck * Vector3.new(0, 0.6, 0), elbow * Vector3.new(0, -0.9, 0)
	assert(head.Z < -0.2 and head.Z > -1, `the head is {head.Z} ahead`)
	assert(neck.LookVector.Y < -0.3, "they don't look down")
	local place = neck:PointToObjectSpace(hand)
	assert(math.abs(place.X) < 0.6 and place.Y > 0 and place.Y < 1.2, `the hand is at {place}`)
	assert(place.Z < -0.6 and place.Z > -1.5, `the hand is at {place}`)
	world:assertNoErrors()
end)

test("the wall has no holes, whatever its shape, and none of it gets into the air around us", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Timeline = timelineOf(world)
	local effects = world.game.ReplicatedStorage.Keystone.Client.Effects
	local effect =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Sandstorm.Client.Effects.Sandstorm)
	local Air, Tiers =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Sandstorm.Client.Effects.Sandstorm.Air),
		client:require(
			world.game.ReplicatedStorage.Keystone.Features.Sandstorm.Client.Effects.Sandstorm.Tiers
		)
	local heading = Vector3.new(0.6, 0, 0.8)
	local side = heading:Cross(Vector3.yAxis)
	for strength, kind in Timeline.KINDS do
		for tier, tiers in { low = Tiers.All.low, high = Tiers.All.high } do
			local place = people.bob.Character.HumanoidRootPart.Position
			local at = now(world)
			local stop = client:run(function()
				return effect({
					At = at,
					Heading = heading,
					Place = place,
					Seconds = 15,
					Strength = strength,
					Seed = 41 * strength + #tier,
					Tier = tier,
				})
			end)
			for _, t in { 6, 11, Timeline.ARRIVES - 0.4 } do
				world:run(at + t - now(world))
				client:run(function()
					local eye = world.game.Workspace.CurrentCamera.CFrame.Position
					local balls = {}
					for _, part in world.game.Workspace.KeystoneSandstorm.Wall:GetChildren() do
						if part:IsA("BasePart") and part.Name == "Mass" then
							local radius = part.Size.X / 2
							local away = part.Position - eye
							assert(
								away.Magnitude - radius > Air.Edge(tiers.Shells, kind.Sight),
								`a part of it is {away.Magnitude - radius} studs away after {t} seconds`
							)
							table.insert(balls, { Away = away, Radius = radius })
						end
					end
					assert(#balls <= 400, `it is made of {#balls} balls`)
					-- Up to half of its height, where nobody may see the sky through it.
					local distance =
						math.max(Timeline.distance({ Heading = heading, Place = place }, eye, t), 200)
					local top = math.deg(math.atan(0.45 * kind.Height / (distance + 0.6 * kind.Height)))
					for turn = -48, 48, 4 do
						for up = 0.5, top * math.cos(math.rad(turn)), 2 do
							local level = -heading * math.cos(math.rad(turn))
								+ side * math.sin(math.rad(turn))
							local ray = (level * math.cos(math.rad(up)) + Vector3.yAxis * math.sin(
								math.rad(up)
							)).Unit
							local isHit = false
							for _, ball in balls do
								local along = ball.Away:Dot(ray)
								if along > 0 and (ball.Away - ray * along).Magnitude < ball.Radius then
									isHit = true
									break
								end
							end
							assert(
								isHit,
								`{kind.Name}, {tier}: a hole at {turn} and {up} degrees after {t} seconds`
							)
						end
					end
				end)
			end
			client:run(stop)
		end
	end
	world:assertNoErrors()
end)

test("the front comes at the same speed all the way, through us and on behind us", function()
	for _, tier in { "low", "high" } do
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		local Timeline = timelineOf(world)
		local heading = Vector3.new(0.6, 0, 0.8)
		local at, place = now(world), people.bob.Character.HumanoidRootPart.Position
		client:run(function()
			client:require(world.game.ReplicatedStorage.Keystone.Features.Sandstorm.Client.Effects.Sandstorm)({
				At = at,
				Heading = heading,
				Place = place,
				Seconds = 15,
				Strength = 2,
				Seed = 5,
				Tier = tier,
			})
		end)
		world:run(Timeline.ARRIVES - 4)
		local last, wasSeen, closest = nil, 0, math.huge
		for _ = 1, 24 do
			world:run(0.25)
			client:run(function()
				local eye = world.game.Workspace.CurrentCamera.CFrame.Position
				local base = world.game.Workspace.KeystoneSandstorm:FindFirstChild("Front")
				assert(base, "the front is gone before it is behind us")
				local ahead = (base.Position - eye):Dot(-heading)
				if last then
					local speed = (last - ahead) / 0.25
					assert(math.abs(speed - Timeline.SPEED) < 8, `it goes {speed} studs per second`)
				end
				last = ahead
				local seen = 0
				for _, beam in base:GetChildren() do
					if beam:IsA("Beam") and beam.Enabled then
						seen += 1
						-- What goes through the camera must be gone just then.
						local away = math.abs((beam.Attachment0.WorldPosition - eye):Dot(heading))
						local hides = 1 - beam.Transparency.Keypoints[2].Value
						assert(away > 60 or hides < 0.35, `one that is {away} studs away hides {hides}`)
						closest = math.min(closest, away)
					end
				end
				wasSeen = math.max(wasSeen, seen)
			end)
		end
		assert(last < -120, `it is still {last} studs away`)
		assert(wasSeen >= 4 and closest < 60, `{wasSeen} curtains were seen, {closest} studs away at least`)
		world:run(5)
		expect(
			world.game.Workspace.KeystoneSandstorm:FindFirstChild("Front"),
			nil,
			"what is left of the front"
		)
		world:assertNoErrors()
	end
end)

test("somebody who stops it on its way sees the wall sink, and nothing of it is left", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local params = storm(world, people, "sandstorm strong bob 30")
	local function top()
		return client:run(function()
			local highest = 0
			for _, part in world.game.Workspace.KeystoneSandstorm.Wall:GetChildren() do
				if part.Name == "Mass" then
					highest = math.max(highest, part.Position.Y + part.Size.Y / 2)
				end
			end
			return highest
		end)
	end
	runTo(world, params, 9)
	local high = top()
	assert(high > 300, `it is {high} studs high`)
	succeed(world, people.owner, "stopsandstorm")
	local last = high
	for _ = 1, 11 do
		world:run(0.5)
		local now = top()
		assert(now < last + 12, `it grows from {last} to {now}`)
		last = now
	end
	assert(last < 0.25 * high, `it is still {last} studs high at the end`)
	-- A thunder that was on its way is heard to its end.
	world:run(14)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
end)

test(
	"lightning in it is never more than three flashes a second, together with others, and none with less motion",
	function()
		for _, reduced in { false, true } do
			local world, people = start()
			local client = world:bootClient(people.bob)
			client:set(world:service("GuiService"), "ReducedMotionEnabled", reduced)
			world:run(1)
			local noted = {}
			local Flashes =
				client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Lightning.Flashes)
			local note = Flashes.Note
			Flashes.Note = function(at)
				table.insert(noted, at)
				return note(at)
			end
			local params = storm(world, people, "sandstorm extreme bob 40")
			runTo(world, params, timelineOf(world).ARRIVES + 40)
			if reduced then
				expect(#noted, 0, "flashes with less motion")
			else
				assert(#noted >= 5, `there were only {#noted} flashes`)
				table.sort(noted)
				for index = 4, #noted do
					assert(noted[index] - noted[index - 3] > 1, "too many flashes")
				end
			end
			world:assertNoErrors()
		end
	end
)

test("there is no new lightning in a storm that somebody has stopped", function()
	for seed = 1, 3 do
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		local noted = {}
		local Flashes = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Lightning.Flashes)
		local note = Flashes.Note
		Flashes.Note = function(at)
			table.insert(noted, at)
			return note(at)
		end
		local params = storm(world, people, "sandstorm extreme bob 60")
		-- Until just before one is due again: they are 4 to 8 seconds apart.
		runTo(world, params, 20)
		local count = #noted
		repeat
			world:run(0.1)
		until #noted > count
		world:run(3.8)
		succeed(world, people.owner, "stopsandstorm")
		local stopped = now(world)
		world:run(timelineOf(world).STOP + 1)
		for _, at in noted do
			assert(at < stopped + 0.2, `one {at - stopped} seconds after it was stopped, with {seed}`)
		end
		world:assertNoErrors()
	end
end)

test("with less motion few clouds come at us, and no sand flies past", function()
	local function rates(reduced)
		local world, people = start()
		local client = world:bootClient(people.bob)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", reduced)
		world:run(1)
		local params = storm(world, people, "sandstorm strong bob 30")
		local function sum(names)
			return client:run(function()
				local all = 0
				for _, thing in world.game.Workspace.KeystoneSandstorm:GetDescendants() do
					if thing:IsA("ParticleEmitter") and table.find(names, thing.Name) then
						all += Instances.read(Instances.record(thing), "Rate", client.side)
					end
				end
				return all
			end)
		end
		runTo(world, params, timelineOf(world).ARRIVES - 1)
		local rush = sum({ "Rush" })
		runTo(world, params, timelineOf(world).ARRIVES + 8)
		world:assertNoErrors()
		return rush, sum({ "Streak", "Grain" })
	end
	local rush, sand = rates(false)
	assert(rush > 0 and sand > 0, `there is no dust, {rush} and {sand}`)
	local fewer, calm = rates(true)
	assert(fewer < 0.5 * rush, `{fewer} clouds a second come at us instead of {rush}`)
	expect(calm, 0, "the sand that flies past")
end)

test("a phone draws less, and a room is calm", function()
	local counts = {}
	for _, platform in { "desktop", "touch" } do
		local world, people = start({
			platform = platform,
			viewport = if platform == "touch" then Types.Vector2.new(844, 390) else nil,
		})
		local client = world:bootClient(people.bob)
		world:run(1)
		local params = storm(world, people, "sandstorm strong me 60")
		runTo(world, params, timelineOf(world).ARRIVES + 8)
		local function rates()
			return client:run(function()
				local sum = 0
				for _, thing in world.game.Workspace.KeystoneSandstorm:GetDescendants() do
					if thing:IsA("ParticleEmitter") then
						sum += Instances.read(Instances.record(thing), "Rate", client.side)
					end
				end
				return sum
			end)
		end
		counts[platform] = rates()
		-- A house around the camera.
		local eye = client:run(function()
			return world.game.Workspace.CurrentCamera.CFrame.Position
		end)
		for _, offset in
			{
				Vector3.new(0, 20, 0),
				Vector3.new(30, 0, 0),
				Vector3.new(-30, 0, 0),
				Vector3.new(0, 0, 30),
				Vector3.new(0, 0, -30),
			}
		do
			create(world, "Part", {
				Anchored = true,
				Size = if offset.Y > 0
					then Vector3.new(62, 1, 62)
					elseif offset.X ~= 0 then Vector3.new(1, 60, 62)
					else Vector3.new(62, 60, 1),
				CFrame = CFrame.new(eye + offset),
				Parent = world.game.Workspace,
			})
		end
		world:run(2)
		expect(rates(), 0, "the sand in a room")
		world:assertNoErrors()
	end
	assert(
		counts.touch < 0.7 * counts.desktop,
		`a phone has {counts.touch} per second, a computer {counts.desktop}`
	)
end)

Harness.finish()
