--!nocheck
--[[
	What tools, disasters and devices do with many bots: they are numbers on the server, so whatever hits them has to work without
	a body, whatever holds them gets one for that long, and a device draws them where they are. With the real tools, the real
	disasters and a real client.
]]
local BotMap = require("./BotMap")
local Harness = require("./Harness")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} should be {tostring(expected)} and is {tostring(actual)}`, 2)
	end
end

local function flat(way)
	return Vector3.new(way.X, 0, way.Z).Magnitude
end

--- Runs a command that has to work.
local function run(map, text)
	local ok, message = map.run(map.owner, text)
	assert(ok, `"{text}" failed: {message}`)
	return message
end

local function get(map, name)
	return map.world:require(Harness.find(map.world.root.proxy, "Server", name))
end

--- Many who stand around on open ground.
local function crowd(count, behavior)
	local map = BotMap.new({ furniture = false, floor = Vector3.new(700, 4, 700) })
	run(map, `bot me {count} {behavior or "stay"}`)
	map.live(4)
	expect(#map.bodies(), count, "bots at first")
	return map
end

--- Puts a tool into the hand of the owner.
local function arm(map, command)
	run(map, `{command} me`)
	for _, tool in map.owner:FindFirstChild("Backpack"):GetChildren() do
		if tool:IsA("Tool") then
			map.owner.Character.Humanoid:EquipTool(tool)
			map.live(0.1)
			return tool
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
	return map.world:invokeRemote(map.owner, Harness.remotes(map.world).Request, kind, payload)
end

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
	local name = string.match(line, "^%a+")
	test(`300 bots in the middle of ;{name}: their rays have a limit, and nobody is lost`, function()
		local map = crowd(300)
		-- Rocks come down anywhere, so for those it counts who stood where one did.
		local Dangers = get(map, "Services/Dangers")
		local note, zones, since = Dangers.Note, {}, 0
		Dangers.Note = function(key, place, radius, seconds)
			if since < 22 then
				table.insert(zones, { Place = place, Radius = radius })
			end
			return note(key, place, radius, seconds)
		end
		local ok, message = map.run(map.owner, line)
		assert(ok, message)
		local Rays = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Rays)
		local worst, moved, bodies = 0, 0, 0
		local before = {}
		for _, body in map.bodies() do
			before[body.Copy] = body.HumanoidRootPart.Position
		end
		-- Whoever was thrown or ran away may be back at the end, so it counts how far they ever were.
		local noticed = {}
		map.live(25, function()
			since += 1 / 60
			worst = math.max(worst, Rays.Used)
			bodies = math.max(bodies, #map.real())
			for _, body in map.bodies() do
				local place = before[body.Copy]
				if
					not noticed[body.Copy] and (not place or flat(body.HumanoidRootPart.Position - place) > 4)
				then
					noticed[body.Copy] = true
					moved += 1
				end
			end
		end, 1 / 60)
		if name == "meteors" then
			assert(#zones > 5, `only {#zones} rocks were announced`)
			for copy, place in before do
				for _, zone in zones do
					assert(
						noticed[copy] or (place - zone.Place).Magnitude >= zone.Radius,
						`one stayed at {place}, where a rock came down`
					)
				end
			end
		else
			assert(moved > 20, `only {moved} noticed it`)
		end
		assert(bodies <= get(map, "Services/Copies").MOST_HELD, `{bodies} real bodies at once`)
		-- Those that were defeated come back after a while.
		map.live(40, function()
			worst = math.max(worst, Rays.Used)
		end, 1 / 60)
		assert(worst <= Rays.MOST, `{worst} rays in one frame`)
		print(`        {name}: {moved} noticed it, {bodies} bodies, worst {worst} rays`)
		expect(#map.service().GetAll(), 300, "bots after it")
		-- It may have lasted until just now.
		for _ = 1, 30 do
			if #map.bodies() == 300 then
				break
			end
			map.live(1)
		end
		expect(#map.bodies(), 300, "bots that are back")
		for _, body in map.bodies() do
			assert(body.HumanoidRootPart.Position.Y > 2, `one is at {body.HumanoidRootPart.Position}`)
		end
		run(map, "clearbots")
		map.live(6)
		expect(#map.real(), 0, "bodies in the end")
		map.world:assertNoErrors()
	end)
end

test(
	"the tools: ice and the gravity gun give one a body for a while, a rocket throws many without any",
	function()
		local map = crowd(200)
		map.put(map.owner, 0, 0)
		local function nearest()
			local best, away = nil, math.huge
			for _, body in map.bodies() do
				local far =
					flat(body.HumanoidRootPart.Position - map.owner.Character.HumanoidRootPart.Position)
				if far > 5 and far < away then
					best, away = body, far
				end
			end
			return best
		end
		arm(map, "freezeray")
		local body = nearest()
		local place = body.HumanoidRootPart.Position
		local answer = use(map, "freeze", place)
		expect(answer.Message, nil, "what the freeze ray says")
		map.live(0.5)
		expect(#map.real(), 1, "real bodies in the ice")
		assert((map.real()[1].HumanoidRootPart.Position - place).Magnitude < 1, "the body is somewhere else")
		map.live(8)
		expect(#map.real(), 0, "real bodies after the ice")
		expect(#map.bodies(), 200, "bots after the ice")

		run(map, "unfreezeray me")
		arm(map, "gravitygun")
		body = nearest()
		answer = use(map, "grab", body.HumanoidRootPart.Position, { Do = "grab" })
		expect(answer.Message, nil, "what the gravity gun says")
		expect(#map.real(), 1, "real bodies that are carried")
		map.live(0.3)
		use(map, "grab", Vector3.new(0, 20, -60), { Do = "throw" })
		map.live(8)
		expect(#map.real(), 0, "real bodies after the throw")
		expect(#map.bodies(), 200, "bots after the throw")

		run(map, "ungravitygun me")
		arm(map, "rocketlauncher")
		body = nearest()
		local before = {}
		for _, one in map.bodies() do
			before[one.Copy] = one.HumanoidRootPart.Position
		end
		use(map, "rocket", body.HumanoidRootPart.Position)
		local thrown, most = {}, 0
		map.live(2, function(list)
			most = math.max(most, #map.real())
			for _, one in list do
				if one.HumanoidRootPart.Position.Y > 4.5 then
					thrown[one.Copy] = true
				end
			end
		end)
		local count = 0
		for _ in thrown do
			count += 1
		end
		assert(count >= 3, `the rocket throws {count}`)
		expect(most, 0, "real bodies for a rocket")
		map.live(25)
		expect(#map.service().GetAll(), 200, "bots after the rocket")
		map.world:assertNoErrors()
	end
)

test("all 400 defeated at once: they come back within the limits of each frame", function()
	local map = crowd(400, "wander")
	local Rays = map.world:require(map.world.root.proxy.Features.Bots.Server.Bots.Rays)
	for _, body in map.bodies() do
		get(map, "Services/Copies").Hurt(body.Copy, math.huge)
	end
	local worst = 0
	map.live(25, function()
		worst = math.max(worst, Rays.Used)
	end, 1 / 60)
	assert(worst <= Rays.MOST, `{worst} rays in one frame`)
	expect(#map.bodies(), 400, "bots that are back")
	map.world:assertNoErrors()
end)

test("a device draws them where they are, also one that comes later, and none after clearbots", function()
	local map = BotMap.new({ furniture = false, floor = Vector3.new(700, 4, 700) })
	local world = map.world
	local client = world:bootClient(map.owner)
	world:run(1)
	run(map, "bot me 40 wander")
	local function drawn()
		local folder = world.game.Workspace:FindFirstChild(Harness.nameOf(world, "KeystoneBots"))
		local places = {}
		for _, model in if folder then folder:GetChildren() else {} do
			local part = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
			if part and part.Position.Y < 5e4 then
				table.insert(places, part.Position)
			end
		end
		return places
	end
	--- Each one that is drawn is next to where a bot was a moment ago.
	local function check(what)
		local places = drawn()
		assert(#places >= 36, `{what} draws only {#places}`)
		for _, place in places do
			local away = math.huge
			for _, body in map.bodies() do
				away = math.min(away, flat(body.HumanoidRootPart.Position - place))
			end
			assert(away < 5, `{what} draws one {away} studs from the next bot`)
		end
	end
	for _ = 1, 5 do
		map.live(2, nil, 1 / 60)
		check("the device")
	end
	assert(client, "there is no device")
	run(map, "clearbots")
	map.live(5, nil, 1 / 60)
	expect(#drawn(), 0, "bots that are drawn after all are gone")
	-- And again, under another epoch.
	run(map, "bot me 40 follow")
	map.live(3, nil, 1 / 60)
	check("the device after others were cleared")
	world:assertNoErrors()
end)

test("with a slow server some ticks are left out, and devices know how much later it is", function()
	local map = crowd(60, "wander")
	local world = map.world
	local Sender = world:require(world.root.proxy.Features.Bots.Server.Bots.Sender)
	local send, ticks = Sender.Step, {}
	Sender.Step = function(tick, untilWhen)
		if ticks[#ticks] ~= tick then
			table.insert(ticks, tick)
		end
		return send(tick, untilWhen)
	end
	local began, first = world.scheduler.now, nil
	map.live(6, nil, 0.25)
	first = ticks[1]
	local passed = (ticks[#ticks] - first) / 10
	assert(math.abs(passed - (world.scheduler.now - began)) < 0.7, `{passed} seconds of ticks passed in 6`)
	expect(#map.bodies(), 60, "bots with four frames a second")
	world:assertNoErrors()
end)

Harness.finish()
