--[[
	Features/Blackhole/Server/Commands, Features/Blackhole/Server/Maw and Features/Blackhole/Client/Effects/Blackhole.
	The harness has no physics and draws nothing, so these move people and things the way they are pushed, and check who
	is taken and who isn't, that everybody and everything comes back, that devices stay within their limits, and that
	nothing is left over. What it looks and feels like has to be seen in Studio.
]]

local Harness = require("./Harness")
local ShakeWatch = require("./ShakeWatch")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Color3, Enum, Vector3 = Types.CFrame, Types.Color3, Types.Enum, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

local EFFECT, BASE = "Blackhole", "KeystoneBlackhole"
local SPAWN = Vector3.new(400, 0.5, 400)

--- A server with a spawn far away.
local function start(options)
	options = options or {}
	options.cooldowns = { "blackhole" }
	local build = options.build
	options.build = function(world)
		if options.spawn ~= false then
			ShowWorld.create(world, "SpawnLocation", {
				Anchored = true,
				Size = Vector3.new(12, 1, 12),
				Position = SPAWN,
				Neutral = true,
				Enabled = true,
				Parent = world.game.Workspace,
			})
		end
		if build then
			build(world)
		end
	end
	local world, people = ShowWorld.start(options)
	-- Nobody walks here, so whoever isn't meant has to be far away.
	for index, name in { "admin", "other", "mod", "bob" } do
		put(people[name], 10 * index, 300)
	end
	return world, people
end

local function timeline(world)
	return world:require(world.root.proxy.Features.Blackhole.Shared.BlackholeTimeline)
end
local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts one and returns what devices were told.
local function open(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	return updates[#updates].Params
end

--- One of another length, over the same place as usual.
local function openFor(world, people, seconds, by)
	put(people.other, 0, 0)
	local params = open(world, people, `blackhole other {seconds}`, by)
	put(people.other, 20, 300)
	return params
end

local function pusherOf(world, player, name)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local attachment = root and root:FindFirstChild(Harness.nameOf(world, name))
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity"), attachment
end
local function isHeld(world, player)
	return pusherOf(world, player, "KeystoneDevour") ~= nil
end
local function isPulled(world, player)
	return pusherOf(world, player, "KeystoneTide") ~= nil
end
local function placeOf(player)
	return player.Character.HumanoidRootPart.Position
end

--- Lets time pass in which people and things go where they are pushed. Look is called in every step.
local function flow(world, params, t, look, things)
	local step = 1 / 30
	while now(world) < params.At + t do
		world:run(step)
		for _, player in world.game.Players:GetPlayers() do
			local held = pusherOf(world, player, "KeystoneDevour")
			local _, tide = pusherOf(world, player, "KeystoneTide")
			local speed = if held and held.Enabled
				then held.VectorVelocity
				else tide and tide:GetAttribute("Pull") or nil
			if speed then
				player.Character:PivotTo(player.Character:GetPivot() + speed * step)
			end
		end
		for _, thing in things or {} do
			if not thing.Anchored and thing.Parent then
				thing.CFrame += thing.AssemblyLinearVelocity * step
			end
		end
		if look then
			look(now(world) - params.At)
		end
	end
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

--- What devices were told besides the start and the end: who was eaten.
local function eaten(world, player)
	local found = {}
	for _, entry in world.traffic do
		local data = entry.arguments[2]
		if
			entry.direction == "client"
			and entry.player == player.Name
			and entry.arguments[1] == "effectData"
			and data.Name == EFFECT
			and data.Data.At
		then
			table.insert(found, data.Data)
		end
	end
	return found
end

test("a black hole tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(
		world,
		people.owner,
		"blackhole",
		"A black hole opens in front of you and stays for 20 seconds. It pulls in everybody below your role."
	)
	local first
	for name, player in people do
		local updates = told(world, player, EFFECT)
		expect(#updates, 1, `the number of messages to {name}`)
		first = first or updates[1].Params
		expect(updates[1].Params.Seed, first.Seed, "the seed")
		expect(updates[1].Params.At, first.At, "the moment")
	end
	-- The owner looks along -Z.
	assert(first.Position.Z < -50 and math.abs(first.Position.Y) < 0.1, `it opens over {first.Position}`)
	expect(first.Scale, 1, "how large it is under the open sky")
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local _, _, over = timeline(world).times(first.Seconds)
	world:run(over + 1)
	refuse(world, people.owner, "stopblackhole", "There is no black hole to stop.")
	world:assertNoErrors()
	world:shutdown()
end)

test("it grows, stays, falls in ever faster, and is gone before the flash, for any length", function()
	local world = start()
	local Timeline = timeline(world)
	for _, seconds in { 10, 20, 60 } do
		local falls, flash, over = Timeline.times(seconds)
		assert(falls < flash and flash < over, "the moments are in the wrong order")
		expect(Timeline.size(0, seconds), 0, "the size at the beginning")
		assert(Timeline.size(1, seconds) < 0.1, "it isn't a speck at first")
		assert(Timeline.size(falls, seconds) > 1.05, "it doesn't grow by what it eats")
		assert(Timeline.size(flash - 0.3, seconds) < 0.1, "it is still there before the flash")
		local last = Timeline.size(falls, seconds)
		for step = 1, 40 do
			local size = Timeline.size(falls + Timeline.COLLAPSE * step / 40, seconds)
			assert(size <= last, "it grows while it falls in")
			last = size
		end
		for step = -10, 500 do
			local t = step / 500 * over
			for _, name in { "size", "glow", "pull" } do
				local value = Timeline[name](t, seconds)
				assert(value >= 0 and value < 2 and value == value, `{name} is {value} at {t}`)
			end
			assert(Timeline.pull(t, seconds) <= 1, "it pulls too hard")
			assert(Timeline.turned(t + 0.1, seconds) > Timeline.turned(t, seconds), "it turns back")
		end
		expect(Timeline.pull(flash, seconds), 0, "the pull at the flash")
	end
	world:shutdown()
end)

test("whoever is close is carried up to it, is gone for a moment, and is at a spawn then", function()
	local world, people = start()
	put(people.bob, 14, -66)
	local params = open(world, people, "blackhole")
	local highest, sinceEaten, back = 0, nil, nil
	flow(world, params, 14, function(t)
		highest = math.max(highest, placeOf(people.bob).Y)
		if #eaten(world, people.mod) > 0 then
			sinceEaten = sinceEaten or t
		end
		if sinceEaten and not back and (placeOf(people.bob) - SPAWN).Magnitude < 12 then
			back = t
		end
	end)
	assert(highest > 30 and highest < 60, `he gets {highest} studs up`)
	assert(sinceEaten and sinceEaten < 11, `he is at the edge after {sinceEaten}`)
	assert(back, `he is at {placeOf(people.bob)}`)
	assert(math.abs(back - sinceEaten - timeline(world).GONE) < 0.4, `he is gone for {back - sinceEaten}`)
	expect(eaten(world, people.mod)[1].Eaten, people.bob.Character, "whom devices are told about")
	expect(#eaten(world, people.mod), 1, "how often they are told")
	expect(ShowWorld.health(people.bob), 100, "his health")
	expect(isHeld(world, people.bob), false, "whether he is still held")
	world:run(3)
	expect(people.bob.Character:FindFirstChildOfClass("ForceField"), nil, "the force field")
	world:assertNoErrors()
	world:shutdown()
end)

test("only people below the role of whoever started it are pulled", function()
	local world, people = start()
	local params = open(world, people, "blackhole", people.admin)
	-- All of them right below it.
	local index = 0
	for _, player in people do
		index += 1
		put(player, params.Position.X + 4 * index, params.Position.Z + 6)
	end
	local touched = {}
	flow(world, params, 5, function()
		for name, player in people do
			if isHeld(world, player) or isPulled(world, player) then
				touched[name] = true
			end
		end
	end)
	assert(touched.bob and touched.mod, "nobody below an admin is taken")
	for _, name in { "owner", "admin", "other" } do
		expect(touched[name], nil, `whether it takes the {name}`)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever names themself is taken as well, and nobody else gets more than before", function()
	local world, people = start()
	local params = open(world, people, "blackhole me 10", people.admin)
	expect(params.Seconds, 10, "how long it stays")
	put(people.admin, params.Position.X + 5, params.Position.Z)
	put(people.other, params.Position.X - 5, params.Position.Z)
	flow(world, params, 5)
	expect(isHeld(world, people.admin), true, "whether it takes them")
	expect(isHeld(world, people.other), false, "whether it takes somebody of the same role")
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever sits, flies, is held, protected, indoors or behind a wall is left alone", function()
	for _, line in
		{ "god bob", "ff bob", "fly bob", "freeze bob", "jail bob", "noclip bob", "seat", "roof", "wall" }
	do
		local world, people = start()
		put(people.bob, 14, -66)
		if line == "seat" then
			local seat = ShowWorld.create(
				world,
				"Seat",
				{ Anchored = true, Position = Vector3.new(14, 1, -66), Parent = world.game.Workspace }
			)
			seat:Sit(people.bob.Character.Humanoid)
		elseif line == "roof" or line == "wall" then
			local isRoof = line == "roof"
			ShowWorld.create(world, "Part", {
				Anchored = true,
				Size = if isRoof then Vector3.new(14, 1, 14) else Vector3.new(1, 40, 14),
				Position = if isRoof then Vector3.new(14, 10, -66) else Vector3.new(11, 20, -66),
				Parent = world.game.Workspace,
			})
		else
			succeed(world, people.owner, line)
			world:run(1)
		end
		local params = open(world, people, "blackhole")
		-- Under the roof there is no room for a large one. This is about bob.
		flow(world, params, 7, function()
			assert(not isHeld(world, people.bob), `he is taken after "{line}"`)
			assert(not isPulled(world, people.bob), `he is pulled after "{line}"`)
		end)
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("from farther away it only pulls, no faster than somebody can walk", function()
	local world, people = start()
	put(people.bob, 75, -66)
	put(people.mod, 180, -66)
	local params = open(world, people, "blackhole")
	local fastest = 0
	flow(world, params, 9, function()
		local _, tide = pusherOf(world, people.bob, "KeystoneTide")
		local pull = tide and tide:GetAttribute("Pull")
		if pull then
			fastest = math.max(fastest, pull.Magnitude)
			assert(pull.X < 0.01 and pull.Y == 0, `it pulls him by {pull}`)
		end
		assert(not isPulled(world, people.mod), "somebody far away is pulled")
		-- He walks against it once it is strong.
		if pull and now(world) > params.At + 5.5 then
			people.bob.Character:PivotTo(people.bob.Character:GetPivot() + Vector3.new(16 * 0.9 / 30, 0, 0))
		end
	end)
	assert(fastest > 3 and fastest < 14.4, `it pulls at {fastest}`)
	assert(placeOf(people.bob).X > 70, `he can't get away and is at {placeOf(people.bob).X}`)
	expect(#eaten(world, people.owner), 0, "how many it takes")
	world:assertNoErrors()
	world:shutdown()
end)

test("when whoever started it leaves it takes nobody any more, and lets go of whom it holds", function()
	local world, people = start()
	local params = open(world, people, "blackhole", people.admin)
	put(people.bob, params.Position.X + 6, params.Position.Z)
	flow(world, params, 3.8)
	expect(isHeld(world, people.bob), true, "whether it takes him")
	world:removePlayer(people.admin)
	world:run(0.3)
	expect(isHeld(world, people.bob), false, "whether it still holds him")
	put(people.bob, params.Position.X + 6, params.Position.Z)
	flow(world, params, 20)
	expect(isHeld(world, people.bob) or isPulled(world, people.bob), false, "whether it takes him again")
	expect(#eaten(world, people.owner), 0, "how many it has eaten")
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever is promoted, dies, leaves or is moved elsewhere on the way in is let go of", function()
	for _, case in { "dies", "leaves", "moves", "god" } do
		local world, people = start()
		put(people.bob, 6, -66)
		local params = open(world, people, "blackhole")
		flow(world, params, 3.8)
		expect(isHeld(world, people.bob), true, "whether it takes him")
		if case == "dies" then
			people.bob.Character.Humanoid.Health = 0
		elseif case == "leaves" then
			world:removePlayer(people.bob)
		elseif case == "moves" then
			succeed(world, people.owner, "bring bob")
		else
			succeed(world, people.owner, "god bob")
		end
		world:run(0.4)
		if case ~= "leaves" then
			assert(not people.bob.Character or not isHeld(world, people.bob), `it holds him when he {case}`)
		end
		if case == "moves" then
			assert(
				(placeOf(people.bob) - placeOf(people.owner)).Magnitude < 20,
				"he isn't where he was brought"
			)
		end
		flow(world, params, 14)
		expect(#eaten(world, people.owner), 0, `how many it has eaten when he {case}`)
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("whoever dies or leaves in the black breaks nothing, and a stop brings everybody back", function()
	for _, case in { "dies", "leaves", "stop" } do
		local world, people = start()
		put(people.bob, 14, -66)
		local params = open(world, people, "blackhole")
		while #eaten(world, people.owner) == 0 do
			flow(world, params, now(world) - params.At + 0.1)
			assert(now(world) < params.At + 15, "it never gets him")
		end
		if case == "dies" then
			people.bob.Character.Humanoid.Health = 0
		elseif case == "leaves" then
			world:removePlayer(people.bob)
		else
			succeed(world, people.owner, "stopblackhole", "Stopped the black hole.")
			world:run(0.1)
			assert((placeOf(people.bob) - SPAWN).Magnitude < 12, `he is left at {placeOf(people.bob)}`)
			expect(isHeld(world, people.bob), false, "whether he is still held")
		end
		world:run(5)
		if case == "stop" then
			assert((placeOf(people.bob) - SPAWN).Magnitude < 12, `he is moved to {placeOf(people.bob)}`)
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("without a spawn they come back to where they stood", function()
	local world, people = start({ spawn = false })
	for _, item in world.game.Workspace:GetDescendants() do
		if item:IsA("SpawnLocation") then
			item:Destroy()
		end
	end
	put(people.bob, 14, -66)
	local params = open(world, people, "blackhole")
	local isBack = false
	flow(world, params, 14, function()
		if #eaten(world, people.owner) == 1 and not isHeld(world, people.bob) and not isBack then
			isBack = true
			assert(placeOf(people.bob).Y < 6, `he comes back {placeOf(people.bob).Y} studs up`)
		end
	end)
	assert(isBack, "he never comes back")
	world:assertNoErrors()
	world:shutdown()
end)

test("spawns of other teams are not for them, and several people don't stand in each other", function()
	local world, people = start({
		build = function(world)
			ShowWorld.create(world, "SpawnLocation", {
				Anchored = true,
				Size = Vector3.new(12, 1, 12),
				Position = Vector3.new(-500, 0.5, -500),
				Neutral = false,
				Enabled = true,
				Parent = world.game.Workspace,
			})
			ShowWorld.create(world, "SpawnLocation", {
				Anchored = true,
				Size = Vector3.new(12, 1, 12),
				Position = Vector3.new(500, 0.5, -500),
				Neutral = true,
				Enabled = false,
				Parent = world.game.Workspace,
			})
		end,
	})
	local params = open(world, people, "blackhole")
	for index, name in { "bob", "mod", "admin", "other" } do
		put(people[name], params.Position.X + 5 * index, params.Position.Z)
	end
	flow(world, params, 14)
	local places = {}
	for _, name in { "bob", "mod", "admin", "other" } do
		local place = placeOf(people[name])
		assert((place - SPAWN).Magnitude < 30, `{name} is at {place}`)
		for _, other in places do
			assert((other - place).Magnitude > 2, "two of them stand in each other")
		end
		table.insert(places, place)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("somebody who gets no closer, such as under something, is let go after a moment", function()
	local world, people = start()
	put(people.bob, 14, -66)
	local params = open(world, people, "blackhole")
	local held, times, was = 0, 0, false
	while now(world) < params.At + 20 do
		world:run(0.1)
		local is = isHeld(world, people.bob)
		held += if is then 0.1 else 0
		times += if is and not was then 1 else 0
		was = is
	end
	assert(held > 1 and held < 6, `he hangs there for {held} seconds`)
	expect(times, 2, "how often it takes the same person")
	world:assertNoErrors()
	world:shutdown()
end)

test("the anti-cheat leaves room for all of it, and nothing more than that", function()
	local world, people = start()
	put(people.bob, 14, -66)
	local params = open(world, people, "blackhole")
	local Allowances = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Allowances)
	flow(world, params, 12, function()
		local pusher = pusherOf(world, people.bob, "KeystoneDevour")
		if pusher and pusher.Enabled and #eaten(world, people.owner) == 0 then
			local limits = Allowances.Get(people.bob, os.clock())
			local speed = pusher.VectorVelocity
			assert(limits.FreeAir, "he may not be in the air")
			assert(
				limits.Speed >= (speed * Vector3.new(1, 0, 1)).Magnitude,
				`he may only move at {limits.Speed}`
			)
			assert(limits.Rise >= placeOf(people.bob).Y, `he may only rise {limits.Rise}`)
			assert(limits.Speed < 100, `he may move at {limits.Speed}`)
		end
	end)
	world:shutdown()
end)

test("loose things fly into it, and are where they were in the end, as they were", function()
	local world, people = start()
	local crate = thing(world, "Crate", 20, -66)
	local ghost = thing(world, "Ghost", -20, -66, { CanTouch = false })
	local wall = thing(world, "Wall", 30, -66, { Anchored = true })
	local house = thing(world, "House", 0, -90, { Size = Vector3.new(30, 20, 30) })
	local owned = thing(world, "Owned", 0, -40)
	owned:SetNetworkOwner(people.bob)
	local all = { crate, ghost, wall, house, owned }
	local homes = {}
	for _, one in all do
		homes[one] = one.CFrame
	end
	local params = openFor(world, people, 10)
	local middle = params.Position + Vector3.new(0, timeline(world).HEIGHT, 0)
	local closest, solid = math.huge, false
	flow(world, params, 11, function()
		closest = math.min(closest, (crate.Position - middle).Magnitude)
		solid = solid or (crate.Position.Y > 8 and (crate.CanCollide or crate.CanTouch))
	end, all)
	assert(closest < 8, `the crate only gets to {closest} studs`)
	assert((crate.Position - middle).Magnitude < 8, "the crate doesn't stay in the black")
	expect(solid, false, "whether it hits anybody on the way")
	for _, one in { wall, house, owned } do
		expect(one.CFrame, homes[one], `where {one.Name} is`)
		expect(one.CanCollide, true, `whether {one.Name} is solid`)
	end
	local _, flash = timeline(world).times(params.Seconds)
	flow(world, params, flash + 0.3, nil, all)
	for _, one in { crate, ghost } do
		assert((one.Position - homes[one].Position).Magnitude < 0.01, `{one.Name} is left at {one.Position}`)
		expect(one.AssemblyLinearVelocity.Magnitude, 0, `the speed of {one.Name}`)
		expect(one.CanCollide, true, `whether {one.Name} is solid`)
		expect(one.CanTouch, one == crate, `whether {one.Name} can be touched`)
		expect(one.Anchored, false, `whether {one.Name} is anchored`)
		assert(one:GetNetworkOwnershipAuto(), "the server keeps simulating it")
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("a thing whose place is taken waits there without touching anybody", function()
	local world, people = start()
	local crate = thing(world, "Crate", 20, -66)
	local params = openFor(world, people, 10)
	flow(world, params, 9, nil, { crate })
	put(people.owner, 20, -66)
	succeed(world, people.owner, "stopblackhole")
	expect(crate.Position.X, 20, "where it is")
	expect(crate.CanCollide, false, "whether it is solid while somebody stands in it")
	put(people.owner, 80, 80)
	world:run(1)
	expect(crate.CanCollide, true, "whether it is solid after that")
	expect(crate.Anchored, false, "whether it is anchored after that")
	assert(crate:GetNetworkOwnershipAuto(), "the server keeps simulating it")
	world:assertNoErrors()
	world:shutdown()
end)

--- Lets loose things fall that have nothing below them, since the harness has no physics. What doesn't collide falls through
--- the ground.
local function fall(things, step)
	for _, one in things do
		local isUp = not one.CanCollide and one.Position.Y > 20
		if one.Anchored or not one.Parent or isUp or one.AssemblyLinearVelocity.Y > 0 then
			continue
		end
		local isHeld = one.CanCollide and one.Position.Y - one.Size.Y / 2 <= 0.01
		for _, other in things do
			local offset = one.Position - other.Position
			isHeld = isHeld
				or one.CanCollide
					and other.CanCollide
					and math.abs(offset.Y - (one.Size.Y + other.Size.Y) / 2) < 0.4
					and math.abs(offset.X) < (one.Size.X + other.Size.X) / 2
					and math.abs(offset.Z) < (one.Size.Z + other.Size.Z) / 2
		end
		one.AssemblyLinearVelocity = if isHeld then Vector3.zero else Vector3.new(0, -12, 0)
		one.CFrame += one.AssemblyLinearVelocity * step
	end
end

test("a pile comes back as it was, and nothing is pulled away from below something that stays", function()
	for _, seconds in { 10, 14 } do
		local world, people = start()
		local all, homes = {}, {}
		for level = 1, 4 do
			table.insert(
				all,
				thing(world, `Pile{level}`, 24, -66, { Position = Vector3.new(24, 2 * level - 1, -66) })
			)
		end
		for index, x in { -30, -14 } do
			table.insert(all, thing(world, `Leg{index}`, x, -66))
		end
		-- Too large for it.
		table.insert(
			all,
			thing(
				world,
				"Plank",
				0,
				0,
				{ Size = Vector3.new(20, 1, 3), Position = Vector3.new(-22, 2.5, -66) }
			)
		)
		for _, one in all do
			homes[one] = one.CFrame
		end
		local params = openFor(world, people, seconds)
		local _, flash = timeline(world).times(seconds)
		local highest = 0
		flow(world, params, flash + 2, function(t)
			fall(all, 1 / 30)
			highest = math.max(highest, all[1].Position.Y)
			for _, one in all do
				if t > flash + 0.1 or one.Name == "Plank" or string.find(one.Name, "Leg") then
					local away = (one.Position - homes[one].Position).Magnitude
					assert(
						away < 0.01,
						`{one.Name} is {away} studs from its place at {t}, with {seconds} seconds`
					)
				end
			end
		end, all)
		assert(highest > 20, `the lowest one only gets {highest} studs up`)
		for _, one in all do
			expect(one.CanCollide and not one.Anchored, true, `whether {one.Name} is as it was`)
			assert(one:GetNetworkOwnershipAuto(), "the server keeps simulating it")
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("the upper things of a pile wait as long as somebody is next to a lower one", function()
	local world, people = start()
	local all = {}
	for level = 1, 6 do
		table.insert(
			all,
			thing(world, `Pile{level}`, 24, -66, { Position = Vector3.new(24, 2 * level - 1, -66) })
		)
	end
	local params = openFor(world, people, 20)
	flow(world, params, 17, function()
		fall(all, 1 / 30)
	end, all)
	assert(all[1].Position.Y > 20, "the lowest one stays")
	put(people.owner, 29, -66)
	succeed(world, people.owner, "stopblackhole")
	for _ = 1, 60 do
		world:run(1 / 30)
		fall(all, 1 / 30)
		for level, one in all do
			local away = math.abs(one.Position.Y - (2 * level - 1))
			assert(away < 0.01, `{one.Name} falls {away} studs while somebody is next to the pile`)
		end
	end
	put(people.owner, 90, 90)
	for _ = 1, 60 do
		world:run(1 / 30)
		fall(all, 1 / 30)
	end
	for level, one in all do
		expect(one.Position.Y, 2 * level - 1, `the height of {one.Name}`)
		expect(one.CanCollide and not one.Anchored, true, `whether {one.Name} is as it was`)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("what a script takes, fixes or destroys on the way is left to it", function()
	local world, people = start()
	local fixed, gone, taken =
		thing(world, "Fixed", 14, -66), thing(world, "Gone", 18, -60), thing(world, "Taken", 10, -70)
	local params = openFor(world, people, 10)
	flow(world, params, 7, nil, { fixed, gone, taken })
	fixed.Anchored = true
	fixed.CFrame = CFrame.new(50, 1, 0)
	gone:Destroy()
	taken:SetNetworkOwner(people.bob)
	taken.CFrame = CFrame.new(-60, 1, 20)
	taken.AssemblyLinearVelocity = Vector3.zero
	world:run(20)
	expect(fixed.Position.X, 50, "where something is that a script has fixed")
	expect(taken.Position.X, -60, "where something is that a script gave to somebody")
	expect(taken:GetNetworkOwner(), people.bob, "who simulates it")
	for _, one in { fixed, taken } do
		expect(one.CanCollide, true, `whether {one.Name} is solid`)
	end
	world:assertNoErrors()
	world:shutdown()
end)

test("nobody is told that it got somebody invisible, apart from themselves", function()
	local world, people = start()
	succeed(world, people.owner, "invisible mod")
	put(people.mod, 14, -66)
	local params = open(world, people, "blackhole")
	flow(world, params, 14)
	assert((placeOf(people.mod) - SPAWN).Magnitude < 12, `they are at {placeOf(people.mod)}`)
	expect(#eaten(world, people.mod), 1, "how often they are told")
	expect(#eaten(world, people.bob), 0, "how often others are told")
	world:assertNoErrors()
	world:shutdown()
end)

test("a tornado leaves whoever is held to the black hole", function()
	local world, people = start()
	put(people.bob, 6, -66)
	local params = open(world, people, "blackhole")
	flow(world, params, 4)
	expect(isHeld(world, people.bob), true, "whether it holds him")
	local proxy = world.root.proxy
	local Whirl = world:require(proxy.Features.Tornado.Server.Whirl)
	local Tornado = world:require(proxy.Features.Tornado.Shared.TornadoTimeline)
	local kind = Tornado.KINDS[5]
	local points = {}
	for index = 1, (Tornado.steps(kind)) do
		points[index] = Vector3.new(6, 0, -66)
	end
	local whirl =
		Whirl.new({ Owner = people.owner, Level = 1000, Strength = 5, Deadly = false, Points = points })
	world:await(function()
		whirl.Look(Tornado.TOUCH + 5)
	end)
	expect(pusherOf(world, people.bob, "KeystoneWhirl"), nil, "whether the tornado holds him as well")
	expect(
		isPulled(world, people.bob) or pusherOf(world, people.bob, "KeystoneWind") ~= nil,
		false,
		"the wind"
	)
	whirl.Finish()
	world:shutdown()
end)

test("clones are taken a few at a time, by whoever ranks high enough, and stand there again", function()
	for _, by in { "owner", "mod" } do
		local world, people = start({
			configure = function(config)
				for _, role in config.Roles do
					if role.Id == "moderator" then
						role.Permissions = { "*" }
					end
				end
			end,
		})
		put(people.mod, 0, 0)
		local clone = ShowWorld.clone(world, people.owner, people.bob, 12, -66)
		local Copies = world:require(world.root.proxy.Server.Services.Copies)
		local params = (function()
			put(people.bob, 0, 0)
			local params = open(world, people, "blackhole bob 10", people[by])
			put(people.bob, 900, 900)
			return params
		end)()
		local highest = 0
		while now(world) < params.At + 12 do
			world:run(1 / 30)
			local root = clone.HumanoidRootPart
			local pusher = root:FindFirstChildWhichIsA("LinearVelocity", true)
			if pusher and pusher.Enabled then
				clone:PivotTo(clone:GetPivot() + pusher.VectorVelocity / 30)
			end
			highest = math.max(highest, root.Position.Y)
		end
		if by == "owner" then
			assert(highest > 25, `it only gets {highest} studs up`)
			expect(#eaten(world, people.admin), 1, "how many are eaten")
		else
			assert(highest < 5, "a moderator takes the clone of an owner")
		end
		ShowWorld.flow(world, { clone }, 14)
		assert(Copies.Stands(Copies.GetAll()[1]), "it doesn't stand again")
		local place = clone.HumanoidRootPart.Position
		assert((place - Vector3.new(12, 3, -66)).Magnitude < 12, `it is at {place}`)
		expect(clone.HumanoidRootPart:FindFirstChildWhichIsA("LinearVelocity", true), nil, "what pushes it")
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("there is one at a time, a new one may start while a stopped one fades, and bots hear of it", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local first = open(world, people, "blackhole")
	assert(Dangers.Find(first.Position, 0), "nobody hears of it")
	refuse(world, people.owner, "blackhole", "There is a black hole already.")
	succeed(world, people.owner, "stopblackhole", "Stopped the black hole.")
	expect(Dangers.Find(first.Position, 0), nil, "what bots hear of it after a stop")
	refuse(world, people.owner, "stopblackhole", "There is no black hole to stop.")
	local second = openFor(world, people, 12)
	assert(second.At > first.At and second.Seconds == 12, "the second one doesn't begin")
	world:run(3)
	refuse(world, people.owner, "blackhole", "There is a black hole already.")
	local updates = told(world, people.bob, EFFECT)
	assert(updates[#updates].Params, "the end of the first one ends the second")
	world:assertNoErrors()
	world:shutdown()
end)

test("wrong numbers, dead people and people without the permission are refused", function()
	local world, people = start()
	for _, seconds in { "9", "61", "nan", "inf", "-5" } do
		refuse(world, people.owner, `blackhole me {seconds}`, "")
	end
	refuse(world, people.mod, "blackhole", "")
	refuse(world, people.mod, "stopblackhole", "")
	refuse(world, people.bob, "blackhole", "")
	people.owner.Character.Humanoid.Health = 0
	refuse(world, people.owner, "blackhole", "")
	expect(#told(world, people.bob, EFFECT), 0, "the number of black holes")
	world:shutdown()
end)

test("under a roof it is smaller, and where there is no ground it opens closer", function()
	local world, people = start({
		build = function(world)
			ShowWorld.create(world, "Part", {
				Anchored = true,
				Size = Vector3.new(600, 1, 600),
				Position = Vector3.new(0, 40, 0),
				Parent = world.game.Workspace,
			})
		end,
	})
	local params = open(world, people, "blackhole")
	assert(params.Scale < 0.7 and params.Scale > 0.3, `its size is {params.Scale}`)
	world:shutdown()
	world, people = start({ floor = 80 })
	params = open(world, people, "blackhole")
	assert(params.Position.Z > -40 and params.Position.Z < 0, `it opens over {params.Position}`)
	assert(math.abs(params.Position.Y) < 0.1, "it opens over nothing")
	world:assertNoErrors()
	world:shutdown()
end)

test("when something goes wrong everybody is let go, and there can be another one", function()
	local world, people = start()
	put(people.bob, 14, -66)
	local crate = thing(world, "Crate", 20, -66)
	local Maw = world:require(world.root.proxy.Features.Blackhole.Server.Maw)
	local look = Maw.Look
	Maw.Look = function(self, t)
		if t > 6 then
			error("a problem")
		end
		look(self, t)
	end
	local params = openFor(world, people, 10)
	flow(world, params, 7, nil, { crate })
	expect(isHeld(world, people.bob), false, "whether he is still held")
	expect(crate.Position.X, 20, "where the crate is")
	expect(crate.CanCollide, true, "whether the crate is solid")
	local _, _, over = timeline(world).times(params.Seconds)
	flow(world, params, over + 1)
	Maw.Look = look
	openFor(world, people, 10)
	world:shutdown()
end)

test("whoever joins in the middle sees the same moment", function()
	local world, people = start()
	local params = open(world, people, "blackhole")
	world:run(6)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	expect(told(world, late, EFFECT)[1].Params.At, params.At, "the moment")
	world:removePlayer(people.owner)
	world:run(30)
	world:assertNoErrors()
	world:shutdown()
end)

------------------------------------------------------------------------------------- devices

--- Plays one on a device from a second on, and calls a function in every frame.
local function play(world, client, options, look)
	local at = now(world) - (options.began or 0)
	local stop, receive = client:run(function()
		return client:require(
			world.game.ReplicatedStorage.Keystone.Features.Blackhole.Client.Effects.Blackhole
		)({
			Position = options.position or Vector3.new(0, 0, -66),
			At = at,
			Seconds = options.stays or 20,
			Scale = options.scale or 1,
			Seed = options.seed or 5,
			Tier = options.tier,
		})
	end)
	for _ = 1, math.ceil(options.seconds * 30) do
		world:run(1 / 30)
		if look then
			look(now(world) - at, receive)
		end
	end
	client:run(stop)
	world:run(0.1)
end

local function baseOf(world, client)
	local _, base = ShowWorld.made(world, client, BASE)
	return base
end

test("the far half of the disk stands over the black like an arch, and the near half goes across", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	client:run(function()
		local Lens = client:require(
			world.game.ReplicatedStorage.Keystone.Features.Blackhole.Client.Effects.Blackhole.Lens
		)
		for _, tilt in { math.rad(8), math.rad(14), math.rad(20) } do
			for _, distance in { 2, 5, 12, 60 } do
				for step = 0, 72 do
					local angle = step / 72 * 2 * math.pi
					for _, radius in { 1.4, 2, 3.6 } do
						local place = Lens.onDisk(radius, angle, tilt)
						local seen = Lens.bend(place, distance)
						assert(seen == seen, "it is nowhere")
						expect(seen.Z, place.Z, "how far away it is")
						if place.Z >= 0 then
							expect(seen, place, "something in front of it")
						else
							local far = math.max(distance, 3.2)
							local onPlane = (seen * Vector3.new(1, 1, 0)).Magnitude * far / (far - place.Z)
							assert(
								onPlane > 1.02,
								`light from behind gets here through the black, at {onPlane}`
							)
						end
					end
				end
				local top = Lens.bend(Lens.onDisk(2, math.pi / 2, tilt), distance)
				assert(top.Y > 1, `the far side is only {top.Y} up`)
			end
		end
	end)
	world:shutdown()
end)

test("nothing of it is solid or stays in the way, and it is over the place", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	play(world, client, { tier = "high", began = 12, seconds = 0.4 }, function()
		local base = baseOf(world, client)
		for _, one in base:GetDescendants() do
			if one:IsA("BasePart") then
				assert(one.Anchored, `{one.Name} is loose`)
				assert(not one.CanCollide and not one.CanTouch and not one.CanQuery, `{one.Name} can be felt`)
			end
		end
		local black = base:FindFirstChild("Black")
		expect(black.Color, Color3.new(0, 0, 0), "the color of the black")
		expect(black.Transparency, 0, "how clear the black is")
		assert((black.Position - Vector3.new(0, 46, -66)).Magnitude < 1, `it is at {black.Position}`)
		assert(black.Size.X > 20 and black.Size.X < 27, `it is {black.Size.X} studs across`)
	end)
	world:assertNoErrors()
	world:shutdown()
end)

test("the arms of dust hang together, and nothing of them is in front of the black", function()
	local ahead = 0
	for _, from in { Vector3.new(0, 6, 14), Vector3.new(40, 6, -96), Vector3.new(-30, 8, -20) } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(from, Vector3.new(0, 46, -66))
		end)
		play(world, client, { tier = "high", began = 12, seconds = 1.5 }, function()
			local base = baseOf(world, client)
			local toBlack = base.Black.Position - from
			-- How it is where two pieces meet, by the name of the ribbon and the joint.
			local met = { Arm = {}, Wisp = {} }
			for _, beam in base:GetDescendants() do
				if not beam:IsA("Beam") or not met[beam.Name] then
					continue
				end
				expect(beam.Enabled, true, "whether a piece is there")
				local keys = beam.Transparency.Keypoints
				for joint, look in
					{
						[beam.Attachment0] = { Width = beam.Width0, Clear = keys[1].Value },
						[beam.Attachment1] = { Width = beam.Width1, Clear = keys[#keys].Value },
					}
				do
					local other = met[beam.Name][joint]
					assert(not other or math.abs(other.Width - look.Width) < 0.01, "the width jumps")
					assert(not other or math.abs(other.Clear - look.Clear) < 0.01, "it is cut off")
					met[beam.Name][joint] = look
					local to = joint.WorldPosition - from
					if
						to.Magnitude < toBlack.Magnitude
						and to:Dot(toBlack) > 0
						and to.Unit:Cross(toBlack).Magnitude < 0.45 * base.Black.Size.X
					then
						ahead += 1
						assert(look.Clear > 0.98, `it is a stain on the black, at {look.Clear}`)
					end
				end
			end
			assert(next(met.Arm) ~= nil and next(met.Wisp) ~= nil, "there are no arms")
		end)
		world:assertNoErrors()
		world:shutdown()
	end
	assert(ahead > 0, "none ever came in front of it")
end)

test("phones have far less of it, but the same black and the same disk", function()
	local most, sizes, wide = {}, {}, {}
	for _, tier in { "low", "medium", "high" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		play(world, client, { tier = tier, began = 12, seconds = 0.5 }, function()
			local counts, base = ShowWorld.made(world, client, BASE)
			local total = 0
			for _, one in counts do
				total += one
			end
			most[tier] = total
			sizes[tier] = base.Black.Size.X
			local reach = 0
			for _, item in base.Lens:GetChildren() do
				if item:IsA("Attachment") then
					reach = math.max(reach, math.abs(item.Position.X))
				end
			end
			wide[tier] = reach
		end)
		print(`  {tier}: {most[tier]} instances`)
		world:assertNoErrors()
		world:shutdown()
	end
	expect(math.abs(sizes.low - sizes.high) < 0.2, true, "whether the black is as large on a phone")
	assert(math.abs(wide.low - wide.high) < 0.15 * wide.high, `the disk is {wide.low} and {wide.high} wide`)
	assert(most.low < 0.4 * most.high, `a phone has {most.low} of {most.high} instances`)
	assert(most.low < 330, `a phone has {most.low} instances`)
	assert(most.high < 1100, `there are {most.high} instances`)
end)

test("somebody who gets to it is stretched out towards it, and can be seen again after that", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	put(people.bob, 6, -60, 28)
	local head = people.bob.Character.Head
	local longest, wasHidden, stretched = 0, false, 0
	local isTold = false
	play(world, client, { tier = "high", began = 12, seconds = 4 }, function(t, receive)
		if not isTold then
			isTold = true
			client:run(function()
				receive({ Eaten = people.bob.Character, At = now(world) })
				-- Twice is once.
				receive({ Eaten = people.bob.Character, At = now(world) })
			end)
		end
		local base = baseOf(world, client)
		local count = 0
		for _, item in base:GetChildren() do
			if item.Name == "Stretched" then
				count += 1
				for _, part in item:GetChildren() do
					if part:IsA("BasePart") then
						local size = part.Size
						assert(part.Anchored and not part.CanCollide, "a copy can be felt")
						longest = math.max(
							longest,
							math.max(size.X, size.Y, size.Z)
								/ math.max(math.min(size.X, size.Y, size.Z), 0.001)
						)
					end
				end
			end
		end
		stretched = math.max(stretched, count)
		local modifier = client:run(function()
			return head.LocalTransparencyModifier
		end)
		wasHidden = wasHidden or modifier == 1
		if t > 13.6 and t < 13.7 then
			put(people.bob, 400, 400)
		end
	end)
	expect(stretched, 1, "how many are drawn")
	assert(longest > 8, `he only gets {longest} times as long as thin`)
	expect(wasHidden, true, "whether he himself is hidden meanwhile")
	expect(
		client:run(function()
			return head.LocalTransparencyModifier
		end),
		0,
		"what hides him afterwards"
	)
	world:assertNoErrors()
	world:shutdown()
end)

test("whoever is in first person when it gets them still doesn't see their own head after that", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	put(people.owner, 6, -60, 28)
	local head = people.owner.Character.Head
	local function modifier(value)
		return client:run(function()
			if value then
				head.LocalTransparencyModifier = value
			end
			return head.LocalTransparencyModifier
		end)
	end
	modifier(1)
	local isBack = false
	play(world, client, { began = 12, seconds = 4 }, function(t, receive)
		if t < 12.05 then
			client:run(function()
				receive({ Eaten = people.owner.Character, At = now(world) })
			end)
		elseif t > 13.8 and t < 13.9 then
			put(people.owner, 400, 400)
		elseif t > 14.3 and not isBack then
			isBack = true
			expect(modifier(), 1, "how clear their head is once they are back")
			-- They look at themselves from behind now.
			modifier(0)
		end
	end)
	expect(modifier(), 0, "how clear it is in the end")
	world:assertNoErrors()
	world:shutdown()
end)

test(
	"whoever it happens to sees it go dark and light again, and a stop in the middle leaves nothing",
	function()
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local darkest = 1
		local function tint()
			return client:run(function()
				local grade = world.game.Workspace.CurrentCamera:FindFirstChild(BASE)
				return if grade then grade.TintColor.R else 1
			end)
		end
		put(people.owner, 6, -60, 28)
		play(world, client, { began = 12, seconds = 1.7 }, function(t, receive)
			if t < 12.05 then
				client:run(function()
					receive({ Eaten = people.owner.Character, At = now(world) })
				end)
			end
			darkest = math.min(darkest, tint())
		end)
		assert(darkest < 0.05, `it only gets as dark as {darkest}`)
		expect(tint(), 1, "the picture after a stop")
		expect(
			client:run(function()
				return people.owner.Character.Head.LocalTransparencyModifier
			end),
			0,
			"what hides them"
		)
		world:assertNoErrors()
		world:shutdown()
	end
)

test("the flash counts for the limit, and is only a glow with reduced motion", function()
	for _, case in { "usual", "full", "reduced" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local flash
		client:run(function()
			local Keystone = world.game.ReplicatedStorage.Keystone
			local _, at = client:require(Keystone.Features.Blackhole.Shared.BlackholeTimeline).times(10)
			flash = at
			if case == "reduced" then
				client:require(Keystone.Client.Theme.Motion).Reduced:set(true)
			elseif case == "full" then
				local Flashes = client:require(Keystone.Client.Effects.Lightning.Flashes)
				for index = 1, 3 do
					Flashes.Note(now(world) + 1 - 0.1 * index)
				end
			end
		end)
		local brightest, sparks = -1, false
		play(world, client, { tier = "high", stays = 10, began = flash - 1, seconds = 2 }, function()
			client:run(function()
				local grade = world.game.Workspace.CurrentCamera:FindFirstChild(BASE)
				brightest = math.max(brightest, grade and grade.Brightness or -1)
			end)
		end)
		if case == "usual" then
			assert(brightest > 0.2, `it only gets {brightest} brighter`)
			client:run(function()
				local Flashes =
					client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Lightning.Flashes)
				local at = now(world) - 1.1
				Flashes.Claim(at)
				Flashes.Claim(at)
				sparks = Flashes.Claim(at)
			end)
			expect(sparks, false, "whether there may be three more at the same time")
		else
			assert(brightest <= 0.001, `it gets {brightest} brighter in the case "{case}"`)
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("the camera feels the pull and the flash, and is still with reduced motion", function()
	for _, isReduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		if isReduced then
			client:run(function()
				client:require(world.game.ReplicatedStorage.Keystone.Client.Theme.Motion).Reduced:set(true)
			end)
		end
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.new(0, 10, 0)
		end)
		local seen = ShakeWatch.start(world, client)
		play(world, client, { tier = "low", stays = 10, began = 9, seconds = 7 })
		if isReduced then
			expect(seen.Turn + seen.Shift, 0, "how far the picture moves with reduced motion")
		else
			assert(seen.Turn > 0.05 and seen.Turn <= 2.01, `it turns by {seen.Turn} degrees`)
			assert(seen.Shift < 0.6, `it moves by {seen.Shift} studs`)
		end
		world:assertNoErrors()
		world:shutdown()
	end
end)

test(
	"a device leaves nothing behind when it ends by itself or is stopped, wherever it is seen from",
	function()
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local before = ShowWorld.snapshot(world, client)
		local params = openFor(world, people, 10)
		local angle = 0
		local _, _, over = timeline(world).times(params.Seconds)
		flow(world, params, over + 3, function()
			-- From all sides, from right below it and from inside.
			angle += 0.05
			client:run(function()
				local camera = world.game.Workspace.CurrentCamera
				camera.CameraType = Enum.CameraType.Scriptable
				local away = 40 * (1 + math.sin(0.37 * angle * 8))
				camera.CFrame = CFrame.new(
					params.Position
						+ Vector3.new(
							away * math.cos(angle),
							23 + 23 * math.sin(3 * angle),
							away * math.sin(angle)
						)
				)
			end)
		end)
		client:run(function()
			world.game.Workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
		end)
		world:run(1)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
		openFor(world, people, 10)
		world:run(8)
		assert(baseOf(world, client), "there is none")
		succeed(world, people.owner, "stopblackhole")
		world:run(0.7)
		assert(baseOf(world, client), "a stopped one is gone at once")
		world:run(4)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
		world:assertNoErrors()
		world:shutdown()
	end
)

Harness.finish()
