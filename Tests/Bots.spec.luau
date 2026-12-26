--!nocheck
--[[
	Features/Bots/Server/Bots, on the small map of BotMap: that bots get everywhere people get and nowhere else, that
	nothing stops them for long, that they are in nobody's way, and that nothing is left of them. How they look when
	they walk has to be seen in Studio.
]]

local process = require("@lune/process")

local BotMap = require("./BotMap")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

--- How long the crowd of the last test walks around. BOT_MINUTES=10 is a good look at what seldom happens.
local MINUTES = tonumber(process.env.BOT_MINUTES or "") or 3

local ADMIN, MOD, BOB = 10, 20, 30
--- The farthest that one gets in a thirtieth of a second, falling included.
local LONGEST_STEP = 4

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} should be {expected} and is {actual}`, 2)
	end
end

local function flat(offset)
	return (offset * Vector3.new(1, 0, 1)).Magnitude
end

local function flat3(offset)
	return offset * Vector3.new(1, 0, 1)
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

--- Runs a command that has to work, and returns what it says.
local function run(map, text)
	local ok, message = map.run(map.owner, text)
	if not ok then
		error(`{text}: {message}`, 2)
	end
	return message
end

local function join(map, name, userId, x, z)
	local player = map.world:addPlayer({ Name = name, UserId = userId })
	map.world:run(0.5)
	map.put(player, x, z)
	return player
end

local function copies(map)
	return map.world:require(map.world.root.proxy.Server.Services.Copies)
end

local function poses(map)
	return map.world:require(map.world.root.proxy.Features.Bots.Shared.HordeWire).Pose
end

--- The real body of the only bot that something holds.
local function realOf(map)
	local bodies = map.real()
	expect(#bodies, 1, "the number of real bodies")
	return bodies[1]
end

--- The only bot.
local function only(map)
	local bodies = map.bodies()
	expect(#bodies, 1, "the number of bodies")
	return bodies[1]
end

--- Returns a function for map.live that fails when somebody is in a wall, jumps through the air without a way, or could
--- touch anybody. Longest is how many studs one may go between two calls.
local function watch(map, longest)
	longest = longest or LONGEST_STEP
	local last = {}
	return function(bodies)
		for _, body in bodies do
			local root = body.HumanoidRootPart
			local place = root.Position
			if last[body] then
				local step = (place - last[body]).Magnitude
				assert(step < longest, `one went {step} studs at once, from {last[body]} to {place}`)
			end
			last[body] = place
			local params = Types.OverlapParams.new()
			params.FilterDescendantsInstances = map.real()
			params.FilterType = Enum.RaycastFilterType.Exclude
			for _, part in map.world.game.Workspace:GetPartBoundsInRadius(place, 0.4, params) do
				if part.CanCollide and not part.Parent:FindFirstChildOfClass("Humanoid") then
					error(`one is in {part.Name} at {place}`, 0)
				end
			end
		end
		for _, body in map.real() do
			for _, part in body:GetChildren() do
				if part:IsA("BasePart") then
					assert(
						not part.CanCollide and not part.CanTouch and not part.CanQuery,
						`{part.Name} can touch`
					)
				end
			end
		end
	end
end

--- Lets time pass until something is so, and returns the seconds that took.
local function untilSo(map, most, what, check, after)
	local passed = 0
	while not check() do
		if passed >= most then
			error(`{what}: not within {most} seconds`, 2)
		end
		map.live(0.5, after)
		passed += 0.5
	end
	return passed
end

test("a bot looks like somebody, says what it is, and is no player", function()
	local map = BotMap.new()
	local bob = join(map, "Bob", BOB, 10, -5)
	bob.Character:ScaleTo(1.5)
	expect(
		run(map, "bot bob"),
		"Made a bot that looks like Bob. Take them away with clearbots.",
		"the answer"
	)
	map.live(1, watch(map))
	local bot = only(map)
	assert(flat(bot.HumanoidRootPart.Position - rootOf(bob).Position) < 30, "it isn't near them")
	expect(#map.real(), 0, "the number of bodies in the world, which only devices have")
	local size = 0
	for _, instance in map.world.game.Workspace:GetDescendants() do
		size += if instance:IsDescendantOf(bob.Character) then 0 else 1
	end
	-- Something takes it, so it gets a body.
	local release = copies(map).Hold(bot.Copy, false, function() end)
	local body = realOf(map)
	expect(body:GetScale(), 1.5, "how large it is")
	assert(
		(body.HumanoidRootPart.Position - bot.HumanoidRootPart.Position).Magnitude < 0.5,
		"it is elsewhere"
	)
	local tag
	for _, instance in body:GetDescendants() do
		assert(not instance:IsA("LuaSourceContainer"), "it has scripts")
		if instance:IsA("TextLabel") then
			tag = instance
		end
	end
	expect(tag.Text, "Bob's bot", "its tag")
	expect(body.Humanoid.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.None, "Roblox's own name")
	expect(body.Humanoid.EvaluateStateMachine, false, "whether Roblox moves it")
	expect(#map.world.game.Players:GetPlayers(), 2, "the number of players")
	expect(map.world.game.Players:GetPlayerFromCharacter(body), nil, "whose character it is")
	release()
	map.live(2)
	expect(#map.real(), 0, "the number of bodies once nobody holds it any more")
	expect(only(map), bot, "who it is after that")
	local after = 0
	for _, instance in map.world.game.Workspace:GetDescendants() do
		after += if instance:IsDescendantOf(bob.Character) then 0 else 1
	end
	expect(after, size, "the number of things in the world after that")
	map.world:assertNoErrors()
end)

test("a camera in somebody's hair doesn't come along, which no device would ever get", function()
	local map = BotMap.new()
	local Copies = copies(map)
	local build = Copies.Build
	Copies.Build = function(...)
		local parts = build(...)
		local hair = map.world:env().Instance.new("Accessory")
		hair.Parent = parts.Character
		local camera = map.world:env().Instance.new("Camera")
		camera.Name = "ThumbnailCamera"
		camera.Parent = hair
		return parts
	end
	run(map, "bot me")
	map.live(1)
	local Looks = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Looks)
	local Disguise = map.world:require(map.world.root.proxy.Shared.Disguise)
	local shown = Looks.Params.Looks[1]
	local model
	for _, instance in map.world.game.ReplicatedStorage:GetDescendants() do
		if instance.Name == shown.Body then
			model = instance
		end
	end
	assert(model:FindFirstChildOfClass("Accessory"), "the hair is gone")
	expect(model:FindFirstChildWhichIsA("Camera", true), nil, "the camera")
	expect(model:GetAttribute(Disguise.Get("Size")), #model:GetDescendants(), "how much a device waits for")
	map.world:assertNoErrors()
end)

test("it gets through a door, a gap, up stairs and up a ladder, one step after the other", function()
	local map = BotMap.new()
	run(map, "bot me 1 follow")
	local root = only(map).HumanoidRootPart
	for _, spot in
		{
			{ "the house", -42, 3, -36 },
			{ "the platform", 45, 15, -44 },
			{ "behind the wall", -40, 3, 20 },
			{ "the roof with the ladder", 45, 13, 45 },
			{ "the start", 0, 3, 0 },
		}
	do
		map.put(map.owner, spot[2], spot[4], spot[3])
		untilSo(map, 40, spot[1], function()
			local offset = root.Position - rootOf(map.owner).Position
			return offset.Magnitude < 11 and math.abs(offset.Y) < 1.5
		end, watch(map))
	end
	map.world:assertNoErrors()
end)

test("one right below whom it follows goes up to them, but not after somebody who flies", function()
	local map = BotMap.new()
	run(map, "bot me 1 follow")
	map.live(1)
	local body = only(map)
	local root = body.HumanoidRootPart
	map.put(map.owner, 42, -42, 15)
	-- Put down under the platform that she is on, as with a gravity gun.
	local release = copies(map).Hold(body.Copy, true, function() end)
	realOf(map):PivotTo(CFrame.new(42, 3, -39))
	map.live(0.2)
	release()
	untilSo(map, 40, "it is on the platform", function()
		return root.Position.Y > 14
	end, watch(map))

	map.put(map.owner, 0, 0)
	untilSo(map, 40, "it is back", function()
		return flat(root.Position - rootOf(map.owner).Position) < 11
	end)
	map.put(map.owner, 0, 0, 40)
	map.live(3)
	local place = root.Position
	map.live(10)
	assert((root.Position - place).Magnitude < 1, "it walks around below somebody who flies")
	map.world:assertNoErrors()
end)

test("it closes the distance to whoever runs, and stands still next to them when they do", function()
	local map = BotMap.new({ furniture = false })
	run(map, "bot me 3 follow")
	local t = 0
	map.live(20, function(_, step)
		t += step
		map.put(map.owner, math.sin(t * 0.32) * 50, math.cos(t * 0.32) * 50)
		rootOf(map.owner).AssemblyLinearVelocity = Vector3.new(math.cos(t * 0.32), 0, -math.sin(t * 0.32))
			* 16
	end)
	for _, body in map.bodies() do
		local away = flat(body.HumanoidRootPart.Position - rootOf(map.owner).Position)
		assert(away < 20, `one is {away} studs behind`)
	end
	rootOf(map.owner).AssemblyLinearVelocity = Vector3.zero
	map.live(6)
	local places = {}
	for index, body in map.bodies() do
		places[index] = body.HumanoidRootPart.Position
		local away = flat(places[index] - rootOf(map.owner).Position)
		assert(away > 2.5 and away < 11, `one stands {away} studs away`)
		for other = 1, index - 1 do
			assert(flat(places[index] - places[other]) > 1.5, "two stand in each other")
		end
	end
	map.live(6)
	for index, body in map.bodies() do
		expect(body.Entry.Shown.Pose, poses(map).Stands, "what devices show")
		assert(flat(body.HumanoidRootPart.Position - places[index]) < 1, "it walks on the spot")
	end
	map.world:assertNoErrors()
end)

test("neither a closed door nor somebody in an open one stops them for long", function()
	local map = BotMap.new()
	local bob = join(map, "Bob", BOB, -40, -28)
	run(map, "bot me 1 follow")
	map.live(1)
	local root = only(map).HumanoidRootPart
	map.put(map.owner, -40, -42)
	-- Bob stands right in the door, and is neither touched nor asked to go.
	untilSo(map, 20, "it is in the house", function()
		return root.Position.Z < -31 and root.Position.X > -54 and root.Position.X < -26
	end, watch(map))
	expect(flat(rootOf(bob).Position - Vector3.new(-40, 0, -28)), 0, "how far he was pushed")
	run(map, "unbot")

	-- Pathfinding is told to go through doors like this one, which only open for players.
	map.put(bob, 60, 70)
	map.put(map.owner, 0, -35)
	local door = BotMap.part(map.world, "Door", Vector3.new(-40, 4, -28), Vector3.new(6, 8, 0.6))
	BotMap.create(map.world, "PathfindingModifier", { PassThrough = true, Parent = door })
	run(map, "bot me 6")
	map.put(map.owner, -40, -42)
	local last, stood = {}, {}
	local check = watch(map)
	map.live(90, function(bodies, step)
		check(bodies)
		for index, report in map.service().GetAll() do
			local place = report.Place
			local isIn = place.X > -54 and place.X < -26 and place.Z > -52 and place.Z < -28
			assert(not isIn, "one is behind the closed door")
			local isTrying = report.Doing == "Walking around"
				and last[index]
				and flat(place - last[index]) < 0.05
			stood[index] = if isTrying then stood[index] + step else 0
			assert(stood[index] < 6, `one tries for {stood[index]} seconds at {place}`)
			last[index] = place
		end
	end)
	map.world:assertNoErrors()
end)

test("one turns to who comes near, waves, and makes room", function()
	local map = BotMap.new({ furniture = false })
	-- Not whoever they look like, whom they have just met.
	local bob = join(map, "Bob", BOB, 70, 70)
	local waved, turned = 0, 0
	for _ = 1, 10 do
		map.put(map.owner, 0, 0)
		run(map, "bot me 1 stay")
		map.put(map.owner, 70, 70)
		map.put(bob, -70, 70)
		map.live(2)
		local body = only(map)
		local root = body.HumanoidRootPart
		local place = root.Position
		-- From behind.
		local behind = place - root.CFrame.LookVector * 7
		map.put(bob, behind.X, behind.Z)
		local hasWaved, hasTurned = false, false
		map.live(5, function()
			hasWaved = hasWaved or body.Entry.Shown.Pose == poses(map).wave
			hasTurned = hasTurned or root.CFrame.LookVector:Dot((behind - place).Unit) > 0.6
		end)
		waved += if hasWaved then 1 else 0
		turned += if hasTurned then 1 else 0
		map.put(bob, root.Position.X + 0.4, root.Position.Z)
		map.live(4)
		local away = flat(root.Position - rootOf(bob).Position)
		assert(away > 2, `one only is {away} studs away from who came close`)
		run(map, "unbot")
	end
	assert(turned >= 7, `only {turned} of 10 turned around`)
	assert(waved >= 2, `only {waved} of 10 waved`)
	map.world:assertNoErrors()
end)

test("a group of people isn't greeted by everybody at once", function()
	local map = BotMap.new({ furniture = false })
	run(map, "bot me 12 stay")
	map.put(map.owner, 70, 70)
	map.live(2)
	for index = 1, 5 do
		join(map, `Person{index}`, 100 + index, index * 1.5 - 4, 2)
	end
	local most = 0
	map.live(8, function()
		local count = 0
		for _, report in map.service().GetAll() do
			count += if report.Doing == "Saying hello" then 1 else 0
		end
		most = math.max(most, count)
	end)
	assert(most > 0 and most <= 3, `{most} said hello at once`)
	map.world:assertNoErrors()
end)

test("two that stop in the same place don't stand in each other", function()
	local map = BotMap.new({ furniture = false })
	local places = {}
	for _, behavior in { "stay", "follow" } do
		run(map, `bot me 2 {behavior}`)
		map.live(4)
		local first, second = map.bodies()[1], map.bodies()[2]
		local release = copies(map).Hold(second.Copy, true, function() end)
		realOf(map):PivotTo(first.HumanoidRootPart.CFrame)
		map.live(0.1)
		release()
		map.live(6)
		for index, body in { first, second } do
			places[index] = body.HumanoidRootPart.Position
		end
		local studs = flat(places[1] - places[2])
		assert(studs > 2, `two that {behavior} stand {studs} studs apart`)
		run(map, "unbot")
	end
	map.world:assertNoErrors()
end)

test("no body goes through the corner of a crate, however it is sent past it or over it", function()
	local map = BotMap.new({ furniture = false })
	BotMap.part(map.world, "Crate", Vector3.new(12, 1.5, -45), Vector3.new(6, 3, 6))
	local parts = map.world.root.proxy.Features.Bots.Server.Bots
	local legs, mind = map.world:require(parts.Legs), map.world:require(parts.Mind)
	local all, make = {}, legs.new
	legs.new = function(...)
		local made = make(...)
		table.insert(all, made)
		return made
	end
	-- They only go where this test sends them.
	mind.Think = function() end
	mind.IsTrapped = function()
		return false
	end
	run(map, "bot me 15")
	map.live(0.5)
	math.randomseed(7)
	for _ = 1, 16 do
		for _, one in all do
			local from = math.random() * 2 * math.pi
			local to = from + math.pi + math.random() * 1.4 - 0.7
			one.Mode, one.Leap = "stands", nil
			one.Place = Vector3.new(12 + math.cos(from) * 6.5, 3, -45 + math.sin(from) * 6.5)
			legs.Stop(one)
			local place = Vector3.new(12 + math.cos(to) * 14, 0, -45 + math.sin(to) * 14)
			legs.Go(one, { { Place = place, How = "walk" } }, if math.random() < 0.5 then 17 else 8)
		end
		map.live(4, function()
			for _, one in all do
				one.Others = {}
				local offset = one.Place - Vector3.new(12, 0, -45)
				local x, z = math.max(math.abs(offset.X) - 3, 0), math.max(math.abs(offset.Z) - 3, 0)
				local studs = math.sqrt(x * x + z * z)
				-- Its feet are 3 studs below its middle, so it stands on the crate at 6.
				local least = if one.Mode == "jumps" then 0.25 else 0.5
				assert(
					offset.Y > 5.5 or studs > least,
					`one that {one.Mode} is {studs} studs from the crate at {one.Place}`
				)
			end
		end)
	end
	map.world:assertNoErrors()
end)

test("nobody hops through the end of a tall wall", function()
	local map = BotMap.new({ furniture = false })
	BotMap.part(map.world, "Tall", Vector3.new(27, 5, -45), Vector3.new(30, 10, 1))
	-- Which they can hop over, if they stay clear of the wall.
	BotMap.part(map.world, "Low", Vector3.new(8, 1.25, -44.5), Vector3.new(8, 2.5, 2))
	local parts = map.world.root.proxy.Features.Bots.Server.Bots
	local legs, mind = map.world:require(parts.Legs), map.world:require(parts.Mind)
	local all, make = {}, legs.new
	legs.new = function(...)
		local made = make(...)
		table.insert(all, made)
		return made
	end
	-- They only go where this test sends them.
	mind.Think = function() end
	mind.IsTrapped = function()
		return false
	end
	run(map, "bot me 15")
	map.live(0.5)
	math.randomseed(7)
	local nearest = math.huge
	for _ = 1, 10 do
		for _, one in all do
			one.Mode, one.Leap = "stands", nil
			local x = 10 + math.random() * 1.8
			one.Place = Vector3.new(x, 3, -48)
			legs.Stop(one)
			local place = Vector3.new(x + math.random() - 0.5, 0, -38)
			legs.Go(one, { { Place = place, How = "walk" } }, 8)
		end
		map.live(2, function()
			for _, one in all do
				one.Others = {}
				local x, z = math.max(12 - one.Place.X, 0), math.max(math.abs(one.Place.Z + 45) - 0.5, 0)
				local studs = math.sqrt(x * x + z * z)
				nearest = if one.Mode == "jumps" then math.min(nearest, studs) else nearest
			end
		end)
	end
	assert(nearest > 0.7 and nearest < math.huge, `one jumps {nearest} studs from the wall`)
	map.world:assertNoErrors()
end)

test("nobody is pushed into a crate that they walk past, however others press", function()
	local map = BotMap.new({ furniture = false })
	BotMap.part(map.world, "Crate", Vector3.new(12, 1.5, -45), Vector3.new(6, 3, 6))
	local parts = map.world.root.proxy.Features.Bots.Server.Bots
	local legs, mind, apart =
		map.world:require(parts.Legs), map.world:require(parts.Mind), map.world:require(parts.Apart)
	local all, make = {}, legs.new
	legs.new = function(...)
		local made = make(...)
		table.insert(all, made)
		return made
	end
	mind.Think = function() end
	mind.IsTrapped = function()
		return false
	end
	run(map, "bot me 15")
	map.live(0.5)
	math.randomseed(11)
	-- Now and then everybody feels a strong push to where the crate is.
	local places = {}
	apart.Feel = function(_, id)
		local offset = Vector3.new(12, 3, -45) - (places[id] or Vector3.zero)
		local push = if math.random() < 0.3 then offset.Unit * (0.5 + math.random()) else Vector3.zero
		return push.X, push.Z, math.huge
	end
	for _ = 1, 24 do
		for _, one in all do
			local from = math.random() * 2 * math.pi
			local to = from + math.pi + math.random() * 2 - 1
			one.Mode, one.Leap = "stands", nil
			one.Place = Vector3.new(12 + math.cos(from) * 8, 3, -45 + math.sin(from) * 8)
			places[one.Id] = one.Place
			legs.Stop(one)
			local place = Vector3.new(12 + math.cos(to) * 14, 0, -45 + math.sin(to) * 14)
			legs.Go(one, { { Place = place, How = "walk" } }, if math.random() < 0.5 then 17 else 8)
		end
		map.live(3, function()
			for _, one in all do
				one.Others = {}
				places[one.Id] = one.Place
				local offset = one.Place - Vector3.new(12, 0, -45)
				local x, z = math.max(math.abs(offset.X) - 3, 0), math.max(math.abs(offset.Z) - 3, 0)
				assert(
					offset.Y > 5.5 or one.Mode == "jumps" or math.sqrt(x * x + z * z) > 0.45,
					`one that {one.Mode} is {math.sqrt(x * x + z * z)} studs from the crate at {one.Place}`
				)
			end
		end)
	end
	map.world:assertNoErrors()
end)

test("one that stays gets back to its place, wherever it was put", function()
	local map = BotMap.new()
	run(map, "bot me 1 stay")
	map.live(1)
	local body = only(map)
	local home = body.HumanoidRootPart.Position
	map.put(map.owner, 60, 60)
	map.live(30)
	assert(flat(body.HumanoidRootPart.Position - home) < 0.1, "it walked away")
	-- As a gravity gun does.
	local release = copies(map).Hold(body.Copy, true, function() end)
	realOf(map):PivotTo(CFrame.new(-40, 5, 0))
	map.live(1)
	release()
	untilSo(map, 25, "it is back", function()
		return flat(body.HumanoidRootPart.Position - home) < 1.5
	end, watch(map))
	map.world:assertNoErrors()
end)

test("without PathfindingService they walk where they see, and nobody stands around for ever", function()
	local map = BotMap.new()
	map.world.failing["Path.ComputeAsync"] = true
	run(map, "bot me 4")
	map.put(map.owner, 0, 60)
	local walked, last, stood = {}, {}, {}
	local check = watch(map, math.huge)
	map.live(150, function(bodies, step)
		check(bodies)
		for index, body in bodies do
			local place = body.HumanoidRootPart.Position
			local studs = if last[index] then flat(place - last[index]) else 0
			walked[index] = (walked[index] or 0) + studs
			stood[index] = if studs > 0 then 0 else (stood[index] or 0) + step
			assert(stood[index] < 60, `number {index} stands at {place}`)
			last[index] = place
		end
	end)
	for index, studs in walked do
		assert(studs > 60, `number {index} only walked {studs} studs`)
	end
	map.world:assertNoErrors()
end)

test("whoever can't get to the one they follow, or out of a corner, is put next to them", function()
	local map = BotMap.new()
	run(map, "bot me 1 follow")
	map.live(1)
	-- On top of a pillar that nothing leads up to.
	BotMap.part(map.world, "Pillar", Vector3.new(-65, 20, -70), Vector3.new(26, 40, 16))
	map.put(map.owner, -65, -70, 43)
	untilSo(map, 40, "it is on the pillar", function()
		return only(map).HumanoidRootPart.Position.Y > 40
	end)

	run(map, "unbot")
	map.put(map.owner, 0, 0)
	run(map, "bot me")
	map.live(0.5)
	local body = only(map)
	local place = body.HumanoidRootPart.Position
	for _, wall in { { 2.5, 0, 1, 6 }, { -2.5, 0, 1, 6 }, { 0, 2.5, 6, 1 }, { 0, -2.5, 6, 1 } } do
		BotMap.part(
			map.world,
			"Cage",
			Vector3.new(place.X + wall[1], 8, place.Z + wall[2]),
			Vector3.new(wall[3], 16, wall[4])
		)
	end
	map.live(3)
	untilSo(map, 150, "it is out of the cage", function()
		return flat(only(map).HumanoidRootPart.Position - place) > 4
	end)
	map.world:assertNoErrors()
end)

test("without ground there is no bot, and when it goes away nothing is left of them", function()
	local map = BotMap.new()
	map.put(map.owner, 300, 300, 40)
	local ok, message = map.run(map.owner, "bot me")
	expect(ok, false, "whether there is one over nothing")
	expect(message, "There is no ground near Olga that a bot could stand on.", "the answer")
	expect(#map.bodies(), 0, "the number of bodies")

	map.put(map.owner, 0, 0)
	run(map, "bot me 3")
	map.live(3)
	-- The map is emptied, as between two rounds.
	for _, child in map.world.game.Workspace:GetChildren() do
		if child:IsA("BasePart") and not child:IsA("Terrain") then
			child:Destroy()
		end
	end
	map.live(20)
	expect(#map.bodies(), 0, "the number of bodies that fell")
	-- The next map comes, and so do they.
	map.floor = BotMap.part(map.world, "Floor", Vector3.new(0, -2, 0), Vector3.new(100, 4, 100))
	map.live(12)
	expect(#map.bodies(), 3, "the number of bodies in the next map")
	map.floor:Destroy()
	map.live(90)
	expect(#map.service().GetAll(), 0, "bots that wait for a map that never comes")
	expect(#copies(map).GetAll(), 0, "copies that are left")
	map.world:assertNoErrors()
end)

test(
	"where there is hardly any room they come next to somebody, and never onto the roof beside them",
	function()
		for _ = 1, 3 do
			-- A small platform, and a house whose edge is near and whose middle is far away.
			local map = BotMap.new({ furniture = false, floor = Vector3.new(9, 4, 9) })
			BotMap.part(map.world, "House", Vector3.new(36, 8, 0), Vector3.new(60, 24, 60))
			run(map, "bot me 15 stay")
			local center = rootOf(map.owner).Position
			assert(#map.bodies() > 0, "there are no bots")
			for _, body in map.bodies() do
				local way = body.HumanoidRootPart.Position - center
				assert(way.Y < 10 and flat(way) < 26, `one appeared at {way} from them`)
			end
			map.world:assertNoErrors()
		end
	end
)

test("frozen, thrown and put down elsewhere they go on from there, and defeated ones come back", function()
	local map = BotMap.new()
	run(map, "bot me")
	map.live(4)
	local body = only(map)
	local copy = body.Copy
	local thaw = copies(map).Hold(copy, false, function() end)
	map.live(0.1)
	local place = body.HumanoidRootPart.Position
	map.live(8, watch(map))
	expect(body.HumanoidRootPart.Position, place, "where it is while it is frozen")
	for _, track in realOf(map).Humanoid.Animator:GetPlayingAnimationTracks() do
		expect(track.Speed, 0, `how fast {track.Animation and track.Animation.AnimationId} plays in the ice`)
	end
	thaw()
	untilSo(map, 40, "it walks after the ice", function()
		return flat(body.HumanoidRootPart.Position - place) > 5
	end, watch(map))

	copies(map).Hurt(copy, 40, Vector3.new(20, 45, 0))
	map.live(0.5)
	assert(body.HumanoidRootPart.Position.Y > 5, "it isn't thrown")
	map.live(5)
	expect(copy.State, "stands", "what it does after it was thrown")
	place = body.HumanoidRootPart.Position
	map.live(20)
	expect(copies(map).HealthOf(copy), 100, "its health some time later")

	copies(map).Hurt(copy, 500)
	local died = body.HumanoidRootPart.Position
	map.live(5)
	expect(#map.bodies(), 0, "the old body")
	local took = untilSo(map, 10, "a new one", function()
		return #map.bodies() == 1
	end)
	assert(took > 1, "it is back at once")
	local new = only(map)
	assert(flat(new.HumanoidRootPart.Position - died) > 6, "it is back where it was defeated")
	expect(copies(map).HealthOf(new.Copy), 100, "the health of the new one")
	map.world:assertNoErrors()
end)

test("a script of the experience that hurts or clears them away is no fight", function()
	local map = BotMap.new()
	run(map, "bot me")
	map.live(1)
	-- They only can while something holds it: otherwise it is no instance.
	local function hold()
		return copies(map).Hold(only(map).Copy, false, function() end)
	end
	hold()
	realOf(map).Humanoid.Health = 0
	map.live(16)
	only(map)
	expect(#map.real(), 0, "what is left of its body")
	local seen = 0
	for _ = 1, 400 do
		map.live(0.5)
		if #map.bodies() == 1 then
			hold()
			realOf(map):Destroy()
			seen += 1
		end
		if #map.service().GetAll() == 0 then
			break
		end
	end
	expect(#map.service().GetAll(), 0, "bots that go on for ever")
	assert(seen >= 2 and seen <= 6, `it came back {seen} times`)
	map.world:assertNoErrors()
end)

test("they run from rockets, bolts, storms and nukes, and look after that is over", function()
	local map = BotMap.new({ furniture = false })
	local dangers = map.world:require(map.world.root.proxy.Server.Services.Dangers)
	run(map, "bot me 5 stay")
	map.live(2)
	local before = {}
	for index, body in map.bodies() do
		before[index] = body.HumanoidRootPart.Position
	end
	dangers.Note("test", Vector3.new(0, 0, 0), 20, 4)
	map.live(3, watch(map))
	for index, body in map.bodies() do
		local away = flat(body.HumanoidRootPart.Position)
		assert(away > flat(before[index]) + 12 and away > 20, `one is only {away} studs away`)
	end
	untilSo(map, 40, "they are back", function()
		for index, body in map.bodies() do
			if flat(body.HumanoidRootPart.Position - before[index]) > 3.5 then
				return false
			end
		end
		return true
	end)
	run(map, "nuke me")
	map.live(0.5)
	assert(dangers.Find(Vector3.new(30, 0, 0), 0), "nobody hears of the nuke")
	run(map, "stopnuke")
	expect(dangers.Find(Vector3.new(30, 0, 0), 0), nil, "the nuke that was stopped")
	run(map, "smite me")
	assert(dangers.Find(rootOf(map.owner).Position, 0), "nobody hears of the lightning")
	run(map, "respawn me")
	map.live(1)
	map.put(map.owner, 0, 0)
	run(map, "tornado e1 me")
	untilSo(map, 20, "they hear of the tornado", function()
		return dangers.Find(rootOf(map.owner).Position, 60) ~= nil
	end)
	map.world:assertNoErrors()
end)

test("nobody finds out from a bot where somebody invisible is", function()
	local map = BotMap.new({ furniture = false })
	local bob = join(map, "Bob", BOB, 30, 30)
	run(map, "invisible bob")
	local ok, message = map.run(map.owner, "bot bob")
	expect(ok, false, "whether there can be a bot of him")
	expect(message, "Bob is invisible, and this would show where.", "the answer")
	map.put(map.owner, 70, 70)
	run(map, "bot me 1 stay")
	map.live(3)
	local root = only(map).HumanoidRootPart
	map.put(map.owner, -70, -70)
	local place = root.Position
	-- Right in front of it, in it and behind it.
	for _, offset in { Vector3.new(6, 0, 0), Vector3.new(0.5, 0, 0), Vector3.new(0, 0, -6) } do
		map.put(bob, place.X + offset.X, place.Z + offset.Z)
		map.live(6)
		assert(flat(root.Position - place) < 0.1, "it makes room")
	end
	assert(only(map).Entry.Shown.Pose ~= poses(map).wave, "it waves at him")
	assert(math.abs(only(map).Entry.Shown.Yaw) < 1, "it looks around for him")
	run(map, "visible bob")
	map.put(bob, place.X + 0.5, place.Z)
	map.live(4)
	assert(
		flat(root.Position - rootOf(bob).Position) > 2,
		"it doesn't make room for somebody who can be seen"
	)
	-- Its head doesn't follow him any more either, once he can't be seen.
	local Mind = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Mind)
	local mind = nil
	local gaze = Mind.Gaze
	Mind.Gaze = function(bot, sight)
		mind = bot
		return gaze(bot, sight)
	end
	local function follows()
		return mind ~= nil and mind.Watches == bob
	end
	map.put(
		bob,
		root.Position.X + root.CFrame.LookVector.X * 6,
		root.Position.Z + root.CFrame.LookVector.Z * 6
	)
	untilSo(map, 20, "it looks at him", follows)
	run(map, "invisible bob")
	map.live(0.6)
	expect(follows(), false, "whether its head follows somebody invisible")
	map.world:assertNoErrors()
end)

test("its head follows whoever goes around it, and it only turns when head and waist can't", function()
	local map = BotMap.new({ furniture = false })
	run(map, "bot me 1 stay")
	map.live(3)
	local bot = only(map)
	local root, shown = bot.HumanoidRootPart, bot.Entry.Shown
	local start = root.Position
	local widest, bent, off, turned = 0, 0, 0, 0
	local before = shown.Facing
	for index = 1, 500 do
		-- Around it twice, near enough to be looked at.
		local angle = index / 500 * 4 * math.pi
		map.put(map.owner, start.X + math.sin(angle) * 7, start.Z + math.cos(angle) * 7)
		map.live(1 / 15)
		if flat(root.Position - start) > 0.5 then
			start = root.Position
		end
		widest, bent = math.max(widest, math.abs(shown.Yaw)), math.max(bent, math.abs(shown.Pitch))
		if bot.Entry.Shown.Yaw ~= 0 then
			local way = rootOf(map.owner).Position - root.Position
			local to = math.atan2(-way.X, -way.Z)
			local miss = (to - shown.Facing - shown.Yaw + math.pi) % (2 * math.pi) - math.pi
			off += if math.abs(miss) < 0.5 then 0 else 1
		end
		turned += math.abs((shown.Facing - before + math.pi) % (2 * math.pi) - math.pi)
		before = shown.Facing
	end
	-- The neck does 1.1 of that and the waist the rest, see Features/Bots/Client/Effects/Horde.
	assert(widest > 1.15 and widest <= 1.65, `it looked {widest} to the side`)
	assert(bent < 0.42, `it looked up or down by {bent}`)
	assert(off < 100, `it looked elsewhere for {off} of 500 steps`)
	assert(turned > 1, "all of it never turned")
	map.world:assertNoErrors()
end)

test("nobody disappears by turning their head, and an error costs nobody their body", function()
	local map = BotMap.new({ furniture = false })
	run(map, "bot me 8")
	map.live(40)
	expect(#map.bodies(), 8, "the number of bodies after a while")
	map.world:assertNoErrors()
	local before = map.bodies()
	local bots = map.world.root.proxy.Features.Bots.Server.Bots
	local mind, legs = map.world:require(bots.Mind), map.world:require(bots.Legs)
	mind.Gaze = function()
		error("no such neck")
	end
	map.live(20)
	expect(#map.bodies(), 8, "the number of bodies with broken necks")
	expect(#map.world.errors, 1, "how often that is told")
	-- Whatever goes wrong with their thoughts and their legs, again and again.
	mind.Think = function()
		error("no thought")
	end
	map.live(60)
	expect(#map.bodies(), 8, "the number of bodies without a thought")
	expect(#map.world.errors, 2, "how often that is told")
	legs.Step = function()
		error("no legs")
	end
	map.live(60)
	expect(#map.world.errors, 3, "how often that is told with bad legs")
	for index, body in map.bodies() do
		expect(body, before[index], "who is there")
	end
	expect(#map.bodies(), 8, "the number of bodies with bad legs")
end)

test("there are only so many, however they are asked for, and only from who may", function()
	local map = BotMap.new({
		configure = function(config)
			-- Fewer than there may be.
			config.Limits.Bots = 15
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MOD }
				end
			end
		end,
	})
	local admin, mod = join(map, "Ada", ADMIN, 10, 0), join(map, "Moe", MOD, 20, 0)
	expect(map.run(mod, "bot me"), false, "whether a moderator can")
	expect(map.run(admin, "bot me 2"), true, "whether an admin can")
	for _, line in
		{ "bot me 3001", "bot me 0", "bot me -1", "bot me nan", "bot me 1 fight", "bot me 1 stay 1s" }
	do
		expect(map.run(map.owner, line), false, line)
	end
	expect(
		select(2, map.run(map.owner, "bot me 16")),
		"There can be at most 15 bots in this server. "
			.. "For a time, write it after how many and what they do, as in bot bob 1 wander 5m.",
		"the answer to more than that"
	)
	expect(
		string.find(select(2, map.run(map.owner, "bot me 5m")), "as in bot bob 1 wander 5m", 1, true) ~= nil,
		true,
		"whether a time in the wrong place is explained"
	)
	-- Several at once, while Roblox still makes the avatars.
	local request = Harness.remotes(map.world).Request
	for _ = 1, 4 do
		map.world:startRemote({}, map.owner, request, "run", "bot all 4")
	end
	map.live(3)
	assert(#map.bodies() <= 15, `there are {#map.bodies()}`)
	local ok, message = map.run(map.owner, "bot me 15")
	if ok then
		ok, message = map.run(map.owner, "bot me")
	end
	expect(#map.bodies(), 15, "the number of bodies")
	expect(ok, false, "one more")
	expect(
		message,
		"There are 15 bots in this server already, which is the most. Make room with clearbots.",
		"the answer"
	)
	expect(run(map, "unbot moe") ~= nil, true, "those of one")
	assert(#map.bodies() < 15, "nobody went")
	run(map, "unbot")
	expect(#map.bodies(), 0, "the number of bodies in the end")
	map.world:assertNoErrors()
end)

test("they go with unbot and with their time, and stay when people leave or refresh", function()
	local map = BotMap.new()
	local bob = join(map, "Bob", BOB, 10, 0)
	run(map, "bot bob 2 follow")
	expect(
		run(map, "bot bob 1 wander 12s"),
		"Made a bot that looks like Bob for 12 seconds.",
		"the answer with a time"
	)
	map.live(3)
	expect(#map.bodies(), 3, "all of them")
	run(map, "refresh bob")
	map.live(1)
	expect(#map.bodies(), 3, "after a refresh")
	map.live(10)
	expect(#map.bodies(), 2, "when the time is over")
	map.world:removePlayer(bob)
	map.live(3)
	expect(#map.bodies(), 2, "when he has left")
	local places = {}
	for index, body in map.bodies() do
		places[index] = body.HumanoidRootPart.Position
	end
	map.live(40)
	for index, body in map.bodies() do
		assert(body.HumanoidRootPart.Position ~= places[index], "one waits for him for ever")
	end
	expect(run(map, "clearbots"), "Took away 2 bots.", "the answer")
	expect(#map.bodies(), 0, "what is left")
	expect(select(2, map.run(map.owner, "unbot")), "There are no bots.", "the answer without any")
	map.world:assertNoErrors()
end)

test("they sit down on free benches, and get up when somebody wants to", function()
	local map = BotMap.new()
	map.put(map.owner, 60, -5)
	-- The seat of a car, one that is used, and one that somebody waits at.
	map.seats[2].Anchored = false
	run(map, "bot me 6")
	map.put(map.owner, 5, 0)
	local seat, sitter
	untilSo(map, 400, "one sits", function()
		for index, report in map.service().GetAll() do
			if report.Doing == "Sitting" then
				for _, bench in map.seats do
					if (report.Place - bench.Position).Magnitude < 3.5 then
						seat, sitter = bench, index
					end
				end
			end
		end
		return seat ~= nil
	end)
	map.live(1)
	assert(seat ~= map.seats[2], "it sits in something that moves")
	expect(seat.Occupant, nil, "who the experience thinks is on it")
	expect(#seat:GetChildren(), 0, "what is in the seat")
	map.put(map.owner, seat.Position.X, seat.Position.Z + 3)
	map.live(1.5)
	assert(map.service().GetAll()[sitter].Doing ~= "Sitting", "it doesn't get up")
	map.world:assertNoErrors()
end)

test("the list says who they are and what they do", function()
	local map = BotMap.new()
	local client = map.world:bootClient(map.owner)
	map.world:run(1)
	run(map, "bot me 1 stay")
	run(map, "bot me 1 follow 10m")
	map.live(2)
	run(map, "bots")
	map.world:run(1)
	assert(client, "she has a client")
	local found = 0
	for _, instance in map.owner.PlayerGui:GetDescendants() do
		if instance:IsA("TextLabel") and string.find(instance.Text, "made by Olga") then
			found += 1
		end
	end
	expect(found, 2, "the lines about bots")
	map.world:assertNoErrors()
end)

test("with hidden names nothing of a bot says whose it is", function()
	local map = BotMap.new({ hidden = true })
	run(map, "bot me 2")
	map.live(5)
	copies(map).Hold(map.bodies()[1].Copy, false, function() end)
	local body = realOf(map)
	assert(not string.find(string.lower(body.Name), "keystone"), body.Name)
	for name in body:GetAttributes() do
		assert(not string.find(string.lower(name), "bot") and #name > 8, name)
	end
	for _, instance in body:GetDescendants() do
		assert(not string.find(string.lower(instance.Name), "keystone"), instance.Name)
	end
	map.world:assertNoErrors()
end)

test("what looks deadly is only taken for safe when somebody stands on it unhurt", function()
	local map = BotMap.new()
	local places = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Places)
	local function isBad(x, z)
		return places.IsBad(places.Below(Vector3.new(x, 1, z), 4))
	end
	run(map, "bot me")
	expect(isBad(-45, 45), true, "whether lava is bad")
	-- In the middle of a jump over it, and somebody whom it burns.
	map.put(map.owner, -45, 45, 6)
	map.live(5)
	expect(isBad(-45, 45), true, "whether it is after a jump over it")
	map.put(map.owner, -45, 45, 3.2)
	local humanoid = map.owner.Character.Humanoid
	map.live(5, function()
		humanoid.Health -= 0.2
	end)
	expect(isBad(-45, 45), true, "whether it is after it burned somebody")
	-- A pad that does nothing to anybody is a floor.
	expect(isBad(-10, 40), true, "whether a pad is bad")
	map.put(map.owner, -10, 40, 3.2)
	map.live(5)
	expect(isBad(-10, 40), false, "whether it is after somebody stood there")
	for name, isDeadly in
		{
			KillBrick = true,
			RedKill = true,
			killpart = true,
			Void = true,
			["Big Lava"] = true,
			SkillBoard = false,
			Avoidance = false,
			Bootstrap = false,
		}
	do
		local part = BotMap.part(map.world, name, Vector3.new(60, 0.1, 0), Vector3.new(4, 0.2, 4))
		expect(isBad(60, 0), isDeadly, `whether {name} is bad`)
		part:Destroy()
	end
	map.world:assertNoErrors()
end)

test("they get around where everything is small, and where every floor waits for touches", function()
	for _, isTiled in { false, true } do
		local map = BotMap.new({ furniture = false })
		map.floor:Destroy()
		-- Platforms of 9 studs with gaps of 6 over nothing, or a floor of tiles.
		local size = if isTiled then 15 else 9
		for x = -3, 3 do
			for z = -3, 3 do
				local part = BotMap.part(
					map.world,
					"Block",
					Vector3.new(x * 15, -1, z * 15),
					Vector3.new(size, 2, size)
				)
				if isTiled then
					BotMap.waitsForTouch(map.world, part)
				end
			end
		end
		run(map, "bot me 3")
		local walked, last, lowest = { 0, 0, 0 }, {}, 0
		map.live(60, function()
			for index, report in map.service().GetAll() do
				if report.Place and last[index] then
					walked[index] += flat(report.Place - last[index])
				end
				last[index] = report.Place
				lowest = math.min(lowest, if report.Place then report.Place.Y else -100)
			end
		end)
		for index, studs in walked do
			assert(studs > 40, `number {index} only walked {studs} studs, {isTiled}`)
		end
		if not isTiled then
			assert(lowest > -3, `one fell to {lowest}`)
		end
		map.world:assertNoErrors()
	end
end)

test("a body that a script takes apart ends with a new one, and the others don't notice", function()
	local map = BotMap.new({ furniture = false })
	run(map, "bot me 3")
	map.live(2)
	local bots = map.bodies()
	copies(map).Hold(bots[1].Copy, false, function() end)
	realOf(map).Humanoid:Destroy()
	map.live(1)
	expect(#map.bodies(), 2, "the number of bodies")
	expect(#map.real(), 0, "what is left of the one")
	-- They may stand together for half a minute, or end up where they were.
	local walked, last = { 0, 0 }, {}
	map.live(60, function()
		for index in walked do
			local place = bots[index + 1].HumanoidRootPart.Position
			walked[index] += flat(place - (last[index] or place))
			last[index] = place
		end
	end)
	expect(#map.bodies(), 3, "the number of bodies some time later")
	for index, studs in walked do
		assert(studs > 10, `number {index} only walked {studs} studs`)
	end
	-- Whoever is defeated has no tag any more while they fall apart.
	copies(map).Hold(bots[2].Copy, false, function() end)
	realOf(map).Humanoid.Health = 0
	map.live(1)
	expect(bots[2].Copy.State, "broken", "what it does")
	expect(bots[2].Entry.Shown.Pose, poses(map).Broken, "what devices are told")
	map.world:assertNoErrors()
end)

test("where Roblox destroys nothing for a long way down, whoever falls comes back all the same", function()
	local map = BotMap.new({ furniture = false })
	Instances.record(map.world.game.Workspace).props.FallenPartsDestroyHeight = -50000
	run(map, "bot me 2")
	map.live(1)
	map.floor:Destroy()
	map.live(12)
	expect(#map.bodies(), 0, "the number of bodies that fall")
	map.floor = BotMap.part(map.world, "Floor", Vector3.new(0, -2, 0), Vector3.new(100, 4, 100))
	map.live(12)
	expect(#map.bodies(), 2, "the number of bodies on the new floor")
	map.world:assertNoErrors()
end)

test("whoever becomes invisible while Roblox makes the avatar gets no bot", function()
	local map = BotMap.new({ furniture = false })
	local bob = join(map, "Bob", BOB, 40, 40)
	local request = Harness.remotes(map.world).Request
	map.world:startRemote({}, map.owner, request, "run", "bot bob")
	map.world:step(1 / 60)
	expect(#map.bodies(), 0, "the number of bodies before the avatar is there")
	map.world:startRemote({}, map.owner, request, "run", "invisible bob")
	map.live(3)
	expect(#map.bodies(), 0, "the number of bodies next to somebody invisible")
	run(map, "visible bob")
	run(map, "bot bob 15")
	expect(#map.bodies(), 15, "whether there is room for all")
	assert(bob.Parent, "he is here")
	map.world:assertNoErrors()
end)

test("bots for many at once take turns, and none come to somebody who hides meanwhile", function()
	local map = BotMap.new({ furniture = false, floor = Vector3.new(900, 4, 900) })
	local world = map.world
	for index = 1, 5 do
		join(map, `Guest{index}`, 100 + index, index * 120 - 360, 100)
	end
	local bob = join(map, "Bob", BOB, 0, -200)
	local Rays = world:require(world.root.proxy.Features.Bots.Server.Bots.Rays)
	local request = Harness.remotes(world).Request
	-- Bob is the last one, so his have to wait for the others.
	world:startRemote({}, map.owner, request, "run", "bot all 100 stay")
	world:step(1 / 60)
	world:startRemote({}, map.owner, request, "run", "invisible bob")
	local worst, last = 0, Rays.Total
	for _ = 1, 240 do
		world:step(1 / 60)
		worst, last = math.max(worst, Rays.Total - last), Rays.Total
	end
	assert(worst <= Rays.MOST + 260, `{worst} rays in one frame`)
	expect(#map.bodies(), 600, "bots of all but him")
	for _, body in map.bodies() do
		local away = flat(body.HumanoidRootPart.Position - rootOf(bob).Position)
		assert(away > 60, `one is {away} studs from somebody invisible`)
	end
	world:assertNoErrors()
end)

test("bots forget who has left, so that hours of people coming and going leave nothing in them", function()
	local map = BotMap.new({ furniture = false })
	local Mind = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Mind)
	local think, bots = Mind.Think, {}
	Mind.Think = function(bot, ...)
		bots[bot] = true
		return think(bot, ...)
	end
	run(map, "bot me 6 stay")
	map.live(1)
	local center = rootOf(map.owner).Position
	local met = 0
	for index = 1, 3 do
		local guest = join(map, `Guest{index}`, 100 + index, center.X + 4, center.Z + 4)
		map.live(12)
		for bot in bots do
			met += if bot.Greeted[guest.UserId] then 1 else 0
		end
		map.world:removePlayer(guest)
		map.live(1)
	end
	assert(met > 0, "nobody met them")
	for bot in bots do
		for id in bot.Greeted do
			expect(id, map.owner.UserId, "whom a bot remembers")
		end
	end
	map.world:assertNoErrors()
end)

test("an error while they are made is told once, and costs nobody the room for others", function()
	local map = BotMap.new({ furniture = false })
	local Mind = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Mind)
	local make, count = Mind.NewNature, 0
	Mind.NewNature = function(index)
		count += 1
		if count == 4 then
			error("no nature")
		end
		return make(index)
	end
	local message = run(map, "bot me 10 stay")
	assert(string.find(message, "Made 3 bots", 1, true), message)
	expect(map.service().Count(), 3, "how much room is taken")
	expect(#map.world.errors, 1, "how often it is told")
	run(map, "bot me 10 stay")
	expect(#map.bodies(), 13, "bots after another try")
end)

test("one that is defeated while whom it follows leaves comes back and goes its own way", function()
	local map = BotMap.new({ furniture = false })
	local bob = join(map, "Bob", BOB, 10, 10)
	run(map, "bot bob 1 follow")
	map.live(2)
	copies(map).Hurt(only(map).Copy, math.huge)
	map.live(1)
	map.world:removePlayer(bob)
	map.live(15)
	local root = only(map).HumanoidRootPart
	local place = root.Position
	untilSo(map, 40, "it walks", function()
		return flat(root.Position - place) > 5
	end)
	map.world:assertNoErrors()
end)

test("nobody takes away what a higher role made", function()
	local map = BotMap.new({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				end
			end
		end,
	})
	local admin = join(map, "Ada", ADMIN, 10, 0)
	run(map, "bot me 2")
	local ok, message = map.run(admin, "unbot")
	expect(ok, false, "whether an admin can take away those of the owner")
	expect(message, "2 bots stay, because whoever made them ranks above you.", "the answer")
	expect(map.run(admin, "bot me 3"), true, "whether an admin can make some")
	ok, message = map.run(admin, "unbot")
	expect(ok, true, "whether an admin can take away their own")
	expect(message, "Took away 3 bots.", "the answer to that")
	expect(#map.bodies(), 2, "those that are left")
	run(map, "unbot")
	expect(#map.bodies(), 0, "what the owner leaves")
	map.world:assertNoErrors()
end)

test("15 of them walk around for minutes: nobody is stuck, lost or in a wall, and nothing is left", function()
	local map = BotMap.new()
	local bob, cleo = join(map, "Bob", BOB, 30, 60), join(map, "Cleo", 31, 10, 10)
	run(map, "bot me 15")
	local service = map.service()
	local paths = map.world.paths
	-- What is in walls is looked at now and then, and how far they go every time: nobody gets faster than in a jump off the
	-- platform, which is 12 studs down after 1.4 up, and 24 studs per second to the side.
	local check = watch(map, math.huge)
	local fastest = math.sqrt(2 * 196.2 * 13.4 + 24 * 24)
	local last = {}
	local t, count = 0, 0
	--- Where each was the last time that it had gone a few studs, and when.
	local marks, hopeless, doing = {}, {}, {}
	map.live(MINUTES * 60, function(bodies, step)
		t += step
		count += 1
		-- Bob walks through the south, and Cleo stands in the gap of the wall half of the time.
		map.put(bob, 35 + math.cos(t * 0.12) * 25, 62 + math.sin(t * 0.12) * 6)
		if count % 1800 == 0 then
			map.put(cleo, 20, if count % 3600 == 0 then 10 else 25)
		end
		for _, body in bodies do
			local place = body.HumanoidRootPart.Position
			local studs = if last[body] then (place - last[body]).Magnitude else 0
			-- They move ten times a second here, and devices let them glide in between.
			assert(
				studs < fastest * 2 * step + 0.1,
				`one went {studs} studs at once, from {last[body]} to {place}`
			)
			last[body] = place
		end
		if count % 5 ~= 0 then
			return
		end
		check(bodies)
		local reports = service.GetAll()
		expect(#reports, 15, "the number of bots")
		for index, report in reports do
			local place = report.Place
			assert(place, "one is gone")
			assert(math.abs(place.X) < 79 and math.abs(place.Z) < 79 and place.Y > 2.9, `one is at {place}`)
			doing[report.Doing] = (doing[report.Doing] or 0) + 1
			local mark = marks[index]
			if not mark or flat(place - mark.Place) > 2 then
				marks[index] = { Place = place, At = t }
				hopeless[index] = 0
				continue
			end
			if report.Doing == "Walking around" then
				hopeless[index] += step * 5
			end
			assert(hopeless[index] < 12, `one tries to walk at {place} for {hopeless[index]} seconds`)
			assert(t - mark.At < 100, `one is at {place} for {t - mark.At} seconds, {report.Doing}`)
		end
	end, 1 / 15)
	for _, what in
		{
			"Looking around",
			"Walking around",
			"Walking with somebody",
			"Standing with another bot",
			"Sitting",
		}
	do
		assert((doing[what] or 0) > 0, `nobody was ever {what}`)
	end
	paths = map.world.paths - paths
	assert(paths < MINUTES * 180, `they asked for {paths} ways`)
	run(map, "unbot")
	map.live(1)
	expect(#map.bodies(), 0, "what is left of them")
	paths = map.world.paths
	map.live(5)
	expect(map.world.paths, paths, "ways that are asked for without them")
	map.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- following

--- Lets the owner walk along places at a speed while bots follow, and returns how many studs each bot went away from
--- the way that it should go, in all, and how far each is from the owner when they have rested for some seconds.
local function lead(map, places, speed, rest)
	local root = rootOf(map.owner)
	local before, back, went = {}, {}, {}
	local function look(bodies)
		for index, body in bodies do
			local place = body.HumanoidRootPart.Position
			local last = before[index]
			if last then
				local step = flat3(place - last)
				local toward = flat3(root.Position - last)
				went[index] = (went[index] or 0) + step.Magnitude
				if
					toward.Magnitude > 8
					and step.Magnitude > 0.01
					and step:Dot(toward.Unit) < -0.2 * step.Magnitude
				then
					back[index] = (back[index] or 0) + step.Magnitude
				end
			end
			before[index] = place
		end
	end
	for _, place in places do
		local way = flat3(place - root.Position)
		local count = math.ceil(way.Magnitude / speed * 30)
		local from = root.Position
		for index = 1, count do
			map.owner.Character:PivotTo(CFrame.new(from + way * (index / count)))
			root.AssemblyLinearVelocity = way.Unit * speed
			map.live(1 / 30, look)
		end
		root.AssemblyLinearVelocity = Vector3.zero
	end
	map.live(rest, look)
	local far = {}
	for index in before do
		back[index] = back[index] or 0
		far[index] = flat(before[index] - root.Position)
	end
	return back, far, went
end

--- Studs that a way back may be in all, such as around another bot.
local MOST_BACK = 2

for _, case in { "open", "far", "wall" } do
	test(`whoever follows never goes back: {case}`, function()
		local map = BotMap.new({ furniture = false, floor = Vector3.new(600, 4, 600) })
		-- About what Roblox takes for a way.
		map.world.latency = 0.4
		if case == "wall" then
			BotMap.part(map.world, "Wall", Vector3.new(60, 8, 0), Vector3.new(2, 16, 60))
		end
		run(map, "bot me 4 follow")
		map.live(2)
		if case == "far" then
			map.put(map.owner, 150, 40)
		end
		local places = if case == "far"
			then { Vector3.new(170, 3, 40) }
			elseif case == "wall" then {
				Vector3.new(50, 3, 45),
				Vector3.new(75, 3, 40),
				Vector3.new(75, 3, 0),
			}
			else { Vector3.new(60, 3, 0), Vector3.new(60, 3, 40), Vector3.new(0, 3, 40) }
		local back, far = lead(map, places, 16, if case == "far" then 13 else 5)
		for index, studs in back do
			assert(studs < MOST_BACK, `bot {index} went {studs} studs back`)
			assert(far[index] < 14, `bot {index} is {far[index]} studs away`)
		end
		map.world:assertNoErrors()
	end)
end

Harness.finish()
