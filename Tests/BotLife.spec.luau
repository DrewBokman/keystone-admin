--!nocheck
--[[
	The whole life of bots, from the command to the picture, with the real server and two real devices, a computer and a phone: they
	come, follow around a corner, wander, greet, are hit by every tool, held, defeated, blown about, taken away, and whom they follow
	leaves. All the time both devices have to show each of them once, about where the server has it, and in the end nothing.
]]
local BotMap = require("./BotMap")
local Harness = require("./Harness")
local HordeSender = require("./HordeSender")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test

--- Studs that a device may draw somebody away from the way that a bot went on the server in the last so many seconds.
--- News of those farther than SELDOM from their character come once a second. It takes a little longer than that to get there, and
--- whoever turns or stops in between is drawn as far from that way as somebody runs in half a second.
local BEHIND, BEFORE = 2.5, 1.5
local SELDOM, BEHIND_FAR = 200, 11
--- From how many studs on a device leaves out those that aren't on its screen, and the cosine of the angle to its corner.
local UNSEEN, EDGE = 100, 0.55
--- Seconds until devices have made a body for somebody new.
local COMES = 1

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} should be {tostring(expected)} and is {tostring(actual)}`, 2)
	end
end

local function flat(way)
	return Vector3.new(way.X, 0, way.Z).Magnitude
end

local function run(map, text)
	local ok, message = map.run(map.owner, text)
	if not ok then
		error(`"{text}" failed: {message}`, 2)
	end
	return message
end

local function get(map, name)
	return map.world:require(Harness.find(map.world.root.proxy, "Server", name))
end

--- A map with two people who have a device each, and a third player who has none.
local function start(options)
	options = options or {}
	options.floor = options.floor or Vector3.new(400, 4, 400)
	local map = BotMap.new(options)
	local world = map.world
	map.bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(0.5)
	map.put(map.bob, 12, 0)
	map.devices = {
		computer = world:bootClient(map.owner),
		phone = world:bootClient(map.bob, { platform = "touch", viewport = Types.Vector2.new(844, 390) }),
	}
	map.made = {}
	for _, device in map.devices do
		map.made[device] = HordeSender.watch(world, device)
	end
	world:run(1)
	return map
end

--- What a device draws of light bots: where each one is, and its model. Without those that only stay for a moment where another one
--- took over.
local function drawn(map, device)
	local list = {}
	device:run(function()
		local folder = map.world.game.Workspace:FindFirstChild(Harness.nameOf(map.world, "KeystoneBots"))
		for _, model in if folder then folder:GetChildren() else {} do
			local part = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
			local body = map.made[device][model]
			if body and body.IsLeaving then
				continue
			end
			if part and part.Position.Y < 5e4 then
				table.insert(list, { Place = part.Position, Model = model })
			end
		end
	end)
	return list
end

--- Returns a function that looks at both devices: everybody has to be there once, and nobody far from where they are. While some
--- are defeated their pieces count, too.
local function watch(map)
	local broken, came, trails = 0, {}, {}
	local since, last = 0, -math.huge
	return function()
		local now = map.world.scheduler.now
		local bodies, alive = map.bodies(), 0
		-- After a pause nobody knows where they went in it.
		if now - last > 0.2 then
			since = now
		end
		last = now
		local isCalm = true
		for _, body in bodies do
			came[body.Copy] = came[body.Copy] or now
			isCalm = isCalm and now - came[body.Copy] > COMES
			alive += 1
			local trail = trails[body.Copy] or {}
			trails[body.Copy] = trail
			table.insert(trail, { At = now, Place = body.HumanoidRootPart.Position })
			while now - trail[1].At > BEFORE do
				table.remove(trail, 1)
			end
		end
		local all = #map.service().GetAll()
		broken = all - alive
		local held = map.real()
		for name, device in map.devices do
			local character = (if name == "phone" then map.bob else map.owner).Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local list = drawn(map, device)
			local count = #list + #held
			local eye
			device:run(function()
				eye = map.world.game.Workspace.CurrentCamera.CFrame
			end)
			local hidden = 0
			for _, body in bodies do
				local way = body.HumanoidRootPart.Position - eye.Position
				if way.Magnitude > UNSEEN and way.Unit:Dot(eye.LookVector) < EDGE then
					hidden += 1
				end
			end
			if isCalm and broken == 0 then
				assert(
					count <= alive and count >= alive - hidden,
					`{name} shows {count} of {alive}, and {hidden} are far away and out of sight`
				)
			else
				assert(count <= all + 1, `{name} shows {count} of {all}`)
			end
			for _, one in if broken == 0 and now - since > BEFORE then list else {} do
				local away = math.huge
				for _, trail in trails do
					for _, spot in trail do
						away = math.min(away, (spot.Place - one.Place).Magnitude)
					end
				end
				local isFar = not root or flat(one.Place - root.Position) > SELDOM - BEHIND_FAR
				assert(
					away < if isFar then BEHIND_FAR else BEHIND,
					`{name} shows one {away} studs from where any bot was, at {one.Place}`
				)
			end
		end
	end
end

--- Lets somebody walk from place to place at so many studs a second.
local function lead(map, player, places, speed, after)
	local root = player.Character.HumanoidRootPart
	for _, spot in places do
		while true do
			local place = root.Position
			local way = Vector3.new(spot[1] - place.X, 0, spot[2] - place.Z)
			if way.Magnitude < 0.6 then
				break
			end
			local step = way.Unit * math.min(speed / 60, way.Magnitude)
			root.CFrame = CFrame.lookAt(place + step, place + step + way.Unit)
			root.AssemblyLinearVelocity = way.Unit * speed
			map.live(1 / 60, after, 1 / 60)
		end
	end
	root.AssemblyLinearVelocity = Vector3.zero
end

--- Puts a tool into the hand of the owner.
local function arm(map, command)
	run(map, `{command} me`)
	for _, tool in map.owner:FindFirstChild("Backpack"):GetChildren() do
		if tool:IsA("Tool") then
			map.owner.Character.Humanoid:EquipTool(tool)
			map.live(0.2)
			return
		end
	end
	error(`{command} gives no tool`, 2)
end

--- What the device of the owner sends when they use a tool on a place.
local function use(map, kind, place, more)
	local from = map.owner.Character.HumanoidRootPart.Position + Vector3.new(0, 4, 0)
	local payload = { Origin = from, Direction = (place - from).Unit }
	for name, value in more or {} do
		payload[name] = value
	end
	local answer = map.world:invokeRemote(map.owner, Harness.remotes(map.world).Request, kind, payload)
	expect(answer.Message, nil, `what {kind} says`)
	return answer
end

--- The bot that is nearest to the owner, but not too near.
local function nearest(map)
	local best, least = nil, math.huge
	for _, body in map.bodies() do
		local far = flat(body.HumanoidRootPart.Position - map.owner.Character.HumanoidRootPart.Position)
		if far > 5 and far < least then
			best, least = body, far
		end
	end
	return best
end

test(
	"made for somebody they follow around a corner, and both devices show all of them all the way",
	function()
		local map = start({ furniture = false })
		-- The corner of a house.
		BotMap.part(map.world, "House", Vector3.new(0, 6, 60), Vector3.new(60, 12, 60))
		map.put(map.bob, -50, 0)
		map.put(map.owner, -50, 8)
		expect(
			run(map, "bot bob 14 follow"),
			"Made 14 bots that look like Bob, and follow them. Take them away with clearbots.",
			"the answer"
		)
		local look = watch(map)
		map.live(3, look, 1 / 60)
		lead(map, map.bob, { { -50, 110 }, { 40, 110 }, { 60, 20 } }, 16, look)
		map.live(6, look, 1 / 60)
		for _, body in map.bodies() do
			local far = flat(body.HumanoidRootPart.Position - map.bob.Character.HumanoidRootPart.Position)
			assert(far < 25, `one is still {far} studs away from whom it follows`)
		end
		-- Whoever comes now sees them, too.
		local late = map.world:addPlayer({ Name = "Late", UserId = 40 })
		map.world:run(0.5)
		map.put(late, 70, 10)
		map.devices.late = map.world:bootClient(late)
		map.made[map.devices.late] = HordeSender.watch(map.world, map.devices.late)
		map.live(2, nil, 1 / 60)
		map.live(2, look, 1 / 60)
		map.world:assertNoErrors()
	end
)

test("nobody stops on a device while the server lets them walk, next to it and far away", function()
	local map = start({ furniture = false, floor = Vector3.new(1000, 4, 1000) })
	map.put(map.bob, -100, 0)
	map.put(map.owner, -100, 40)
	run(map, "bot bob 14 follow")
	map.live(4, nil, 1 / 60)
	-- Devices draw simple bodies less often than in every frame, so this looks at a quarter of a second at a time.
	local trails, count, slowest, fastest = { computer = {}, phone = {} }, 0, math.huge, 0
	local began = map.world.scheduler.now
	lead(map, map.bob, { { 60, 60 } }, 16, function()
		-- Whoever is out of sight is moved less often.
		local there = map.bob.Character.HumanoidRootPart.Position
		for name, device in map.devices do
			local from = if name == "phone"
				then there + Vector3.new(-40, 25, 0)
				else Vector3.new(-100, 25, 60)
			device:run(function()
				map.world.game.Workspace.CurrentCamera.CFrame = CFrame.lookAt(from, there)
			end)
		end
		if map.world.scheduler.now - began < 2 then
			return
		end
		for name, device in map.devices do
			local before, present = trails[name], {}
			trails[name] = present
			for _, one in drawn(map, device) do
				local trail = before[one.Model] or {}
				present[one.Model] = trail
				table.insert(trail, one.Place)
				if #trail > 15 then
					local speed = flat(one.Place - table.remove(trail, 1)) * 4
					count += 1
					slowest, fastest = math.min(slowest, speed), math.max(fastest, speed)
				end
			end
		end
	end)
	assert(count > 5000, `only {count} were seen`)
	assert(slowest > 5, `one goes {slowest} studs a second for a quarter of a second`)
	assert(fastest < 27, `one goes {fastest} studs a second for a quarter of a second`)
	map.world:assertNoErrors()
end)

test("they wander, greet and talk, and devices show it", function()
	local map = start()
	run(map, "bot me 10 wander")
	local look = watch(map)
	local waves, seen = {}, { computer = false, phone = false }
	local sets = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Looks).Params.Looks
	for _, id in sets[1].Set.wave do
		waves[id] = true
	end
	local kinds, since = {}, 0
	map.live(70, function()
		look()
		since += 1
		if since % 10 > 0 then
			return
		end
		for _, report in map.service().GetAll() do
			kinds[report.Doing] = true
		end
		for name, device in map.devices do
			for _, one in drawn(map, device) do
				device:run(function()
					local animator = one.Model:FindFirstChildWhichIsA("Animator", true)
					for _, track in if animator then animator:GetPlayingAnimationTracks() else {} do
						seen[name] = seen[name] or waves[track.Animation.AnimationId] == true
					end
				end)
			end
		end
	end, 1 / 30)
	for _, doing in { "Looking around", "Walking around", "Saying hello", "Standing with another bot" } do
		assert(kinds[doing], `nobody was "{doing}" in 70 seconds`)
	end
	assert(seen.computer and seen.phone, "a device never showed anybody wave")
	map.world:assertNoErrors()
end)

test("every tool: ice, gravity gun, rocket and staff, and each bot is there once on both devices", function()
	local map = start({ furniture = false })
	run(map, "bot me 16 stay")
	map.live(3, nil, 1 / 60)
	local look = watch(map)
	map.live(0.5, look, 1 / 60)

	arm(map, "freezeray")
	use(map, "freeze", nearest(map).HumanoidRootPart.Position)
	map.live(0.5, look, 1 / 60)
	expect(#map.real(), 1, "bodies in the ice")
	local isFrozen = false
	for _, report in map.service().GetAll() do
		isFrozen = isFrozen or report.Doing == "Frozen"
	end
	assert(isFrozen, "the list says nothing about the ice")
	map.live(8, look, 1 / 60)
	expect(#map.real(), 0, "bodies after the ice")
	run(map, "unfreezeray me")

	arm(map, "gravitygun")
	use(map, "grab", nearest(map).HumanoidRootPart.Position, { Do = "grab" })
	map.live(1, look, 1 / 60)
	expect(#map.real(), 1, "bodies that are carried")
	use(map, "grab", Vector3.new(0, 20, -60), { Do = "throw" })
	map.live(8, look, 1 / 60)
	expect(#map.real(), 0, "bodies after the throw")
	run(map, "ungravitygun me")

	for _, tool in { { "rocketlauncher", "rocket" }, { "lightningtool", "strike" } } do
		arm(map, tool[1])
		-- As often as it takes until somebody falls apart.
		local fewest = 16
		for _ = 1, 8 do
			local target = nearest(map)
			if not target then
				break
			end
			use(map, tool[2], target.HumanoidRootPart.Position)
			map.live(5, function(bodies)
				look()
				fewest = math.min(fewest, #bodies)
			end, 1 / 60)
			if fewest < 16 then
				break
			end
		end
		assert(fewest < 16, `the {tool[1]} defeats nobody`)
		run(map, `un{tool[1]} me`)
		for _ = 1, 30 do
			if #map.bodies() == 16 then
				break
			end
			map.live(1, look, 1 / 60)
		end
		expect(#map.bodies(), 16, `bots that are back after the {tool[1]}`)
		map.live(2, look, 1 / 60)
	end
	map.world:assertNoErrors()
end)

for _, line in
	{
		"nuke me small on",
		"tornado e3 me on",
		"meteors 5 me on",
		"volcano 2 me",
		"earthquake 7",
		"blackhole me",
		"flood 20 15 on",
	}
do
	test(`;{line}: both devices show what it does to them, and all of them after it`, function()
		local map = start({ furniture = false })
		run(map, "bot me 24 wander")
		map.live(3, nil, 1 / 30)
		local look = watch(map)
		run(map, line)
		map.live(25, look, 1 / 30)
		for _ = 1, 90 do
			if #map.bodies() == 24 and #map.real() == 0 then
				break
			end
			map.live(1, look, 1 / 30)
		end
		map.live(2, nil, 1 / 30)
		map.live(1, look, 1 / 30)
		expect(#map.bodies(), 24, "bots after it")
		map.world:assertNoErrors()
	end)
end

test("the end: whom they follow leaves, a full server, unbot, clearbots, and nothing is left", function()
	local map = start({
		furniture = false,
		configure = function(config)
			config.Limits.Bots = 30
		end,
	})
	local world = map.world
	run(map, "bot bob 10 follow")
	run(map, "bot me 10 stay")
	local ok, message = map.run(map.owner, "bot me 20")
	assert(ok, message)
	expect(#map.service().GetAll(), 30, "bots at the limit")
	ok, message = map.run(map.owner, "bot me")
	expect(ok, false, "one more")
	assert(string.find(message, "Make room with clearbots", 1, true), message)
	local look = watch(map)
	map.live(3, nil, 1 / 60)
	map.live(1, look, 1 / 60)

	-- Bob leaves. His bots stay and go their own way.
	map.devices.phone = nil
	world:removePlayer(map.bob)
	map.live(4, look, 1 / 60)
	expect(#map.bodies(), 30, "bots after he left")
	for _, report in map.service().GetAll() do
		assert(not string.find(report.Doing, "Following", 1, true), report.Doing)
	end
	-- People come until the server is full, each with a character among them.
	for index = 1, 8 do
		local player = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
		world:run(0.1)
		map.put(player, index * 5 - 20, 10)
	end
	map.live(4, look, 1 / 60)

	-- By whom they look like, also when that one isn't here any more, and then all of them, one of them frozen.
	expect(run(map, "unbot Bob"), "Took away 10 bots.", "the answer to unbot")
	map.live(1.2, nil, 1 / 60)
	map.live(1, look, 1 / 60)
	arm(map, "freezeray")
	use(map, "freeze", nearest(map).HumanoidRootPart.Position)
	map.live(0.2, look, 1 / 60)
	expect(run(map, "clearbots"), "Took away 20 bots.", "the answer to clearbots")
	map.live(0.3, nil, 1 / 60)
	expect(#map.real(), 0, "bodies in the end")
	expect(#drawn(map, map.devices.computer), 0, "bots that are drawn in the end")
	-- Devices stay ready for a while.
	map.live(36, nil, 1 / 20)
	map.devices.computer:run(function()
		expect(
			world.game.Workspace:FindFirstChild(Harness.nameOf(world, "KeystoneBots")),
			nil,
			"the folder of the device"
		)
	end)
	-- The owner leaves with bots around, and the server goes on.
	run(map, "bot me 5 follow")
	map.live(1, nil, 1 / 60)
	map.devices.computer = nil
	world:removePlayer(map.owner)
	map.live(5, nil, 1 / 60)
	expect(#map.service().GetAll(), 5, "bots after the owner left")
	world:assertNoErrors()
end)

Harness.finish()
