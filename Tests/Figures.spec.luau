--!nocheck
--[[
	That every bot is seen, all the time: figures, which stand for all who get no better body, and everything on the way from the
	server to the screen that could make one vanish, come twice or flicker. With the real
	Features/Bots/Server/Bots/Sender and a real client. The harness has no pictures and no streaming of its own, so what
	Roblox takes away and brings back is done by hand here.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local HordeSender = require("./HordeSender")
local Instances = require("./Harness/Instances")

local CFrame, Vector3, Color3 = Datatypes.CFrame, Datatypes.Vector3, Datatypes.Color3
local test = Harness.test
local FIGURE, DOLL, FULL = 1, 2, 5

local function expect(actual, expected, what: string)
	if actual ~= expected then
		error(`{what} is {tostring(actual)}, not {tostring(expected)}`, 2)
	end
end

local function near(actual, expected, tolerance: number, what: string)
	local difference = actual - expected
	local distance = if type(difference) == "number" then math.abs(difference) else difference.Magnitude
	if not (distance <= tolerance) then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function levelsOf(world, client)
	return client:require(Harness.tree(world).Features.Bots.Client.Effects.Horde.Levels)
end

--- Lets a device draw everybody in one way.
local function onlyLevel(world, client, level: number)
	local Levels = levelsOf(world, client)
	for _, steps in { Levels.Computer, Levels.Touch } do
		for _, details in steps do
			for index, kind in details.Kinds do
				kind.Most, kind.Least = if index == level then 3000 else 0, 0.001
			end
		end
	end
end

--- A server with the real Sender, a device that looks north, and what stands between them. Options: Loss is the share of packets that
--- get lost, Doubles that of those that come again later. More goes to HordeSender.world.
local function start(options, more)
	options = options or {}
	local world, owner, client = HordeSender.world(more)
	local looks = HordeSender.new(world)
	local server = world.root.proxy.Server
	local Sender, Network =
		world:require(world.root.proxy.Features.Bots.Server.Bots.Sender), world:require(server.Network)
	local bodies = HordeSender.watch(world, client)
	local random = Datatypes.Random.new(options.Seed or 3)
	local all = {
		World = world,
		Owner = owner,
		Client = client,
		Looks = looks,
		Sender = Sender,
		Bodies = bodies,
		Options = options,
		--- By id, what the server has of each bot.
		Bots = {},
		Tick = 0,
		Now = 0,
	}
	local stream, late = Network.Stream, {}
	Network.Stream = function(player, packet)
		if options.Watch then
			options.Watch(packet)
		end
		if random:NextNumber() >= (options.Loss or 0) then
			stream(player, packet)
		end
		if random:NextNumber() < (options.Doubles or 0) then
			table.insert(late, { Player = player, Packet = packet, Waits = random:NextInteger(2, 6) })
		end
	end
	Sender.Begin(1)

	function all.Put(id, shown)
		local entry = all.Bots[id]
		if not entry then
			entry = {
				Shown = { Id = id, X = 0, Y = 0, Z = 0, Facing = 0, Yaw = 0, Pitch = 0, Pose = 0, Look = 1 },
				Changed = 0,
				Slot = 0,
			}
			all.Bots[id] = entry
		end
		for name, value in shown do
			if entry.Shown[name] ~= value then
				entry.Shown[name], entry.Changed = value, all.Tick + 1
			end
		end
		Sender.Put(entry)
	end

	--- Goes on for some seconds in frames of a length, which can be a function, and with ticks as far as a slow server has them.
	--- Update is called before each tick and watch after each frame, both with the time.
	function all.Run(seconds, update, watch, frame, every)
		local ends = all.Now + seconds
		while all.Now < ends - 1e-6 do
			local delta = if type(frame) == "function" then frame(all.Now) else frame or 1 / 60
			local tick = all.Now * 10 // 1
			local ticks = if every then every(all.Now) else 1
			if tick // ticks > all.Tick // ticks then
				all.Tick = tick
				if update then
					update(all.Now)
				end
				Sender.Step(tick, math.huge)
				for index = #late, 1, -1 do
					local one = late[index]
					one.Waits -= 1
					if one.Waits <= 0 then
						table.remove(late, index)
						stream(one.Player, one.Packet)
					end
				end
			end
			world:step(delta)
			all.Now += delta
			if watch then
				watch(all.Now)
			end
		end
	end

	--- Every body that can be seen, as { Body, Place, At }, without those that only stay for a moment where another one took over.
	function all.Drawn()
		local list = {}
		local folder = world.game.Workspace:FindFirstChild(Harness.nameOf(world, "KeystoneBots"))
		for _, model in if folder then folder:GetChildren() else {} do
			local body = bodies[model]
			if body and not body.IsLeaving then
				local at = HordeSender.rootOf(body)
				if at.Position.Y < 5e4 then
					table.insert(list, { Body = body, Place = at.Position, At = at })
				end
			end
		end
		return list
	end
	return all
end

--- Avatars that need all kinds of figures, and more of them for whoever wants many. Returns how many there are.
local function dressUp(all, count: number)
	local looks, world = all.Looks, all.World
	local SHIRT, PANTS = "rbxassetid://7510", "rbxassetid://7511"
	for index = 1, count do
		local kind = index % 6
		local tall = 0.7 + index % 5 * 0.15
		local style = {
			Tall = tall,
			Skin = Color3.fromHSV(index / count, 0.5, 0.7),
			Worn = { "Hair" },
			Shirt = if kind == 1 or kind == 2 then SHIRT else nil,
			Pants = if kind == 1 then PANTS else nil,
			IsPlain = true,
		}
		if kind == 2 then
			table.insert(style.Worn, "Jacket")
		elseif kind == 3 then
			style.Textured = "rbxassetid://7800"
		end
		looks.Look(
			all.Owner,
			if kind == 4
				then { Tag = `Look {index}`, IsR6 = true }
				else {
					Tag = `Look {index}`,
					Foot = 3 * tall,
					Scale = 1,
					HasConstraints = kind == 5,
					Gait = if kind == 0 then "undead" else nil,
					change = HordeSender.Avatar(world, style),
				}
		)
	end
	return count
end

--------------------------------------------------------------------------------------- everybody

--- Says whether every bot is seen exactly once: by its device, or as the body that the server has for it. Real has those by id, and
--- isDue says which bots a device must know by now.
local function checkAll(all, real, isDue, what)
	local found, extra = {}, 0
	local cells = {}
	local function key(x, z)
		return math.floor(x / 8) * 100000 + math.floor(z / 8)
	end
	for id, entry in all.Bots do
		local shown = entry.Shown
		cells[key(shown.X, shown.Z)] = id
	end
	local function note(place)
		-- In the middle of its square, give or take what it is behind the server.
		local id = cells[key(place.X, place.Z)]
		if id then
			found[id] = (found[id] or 0) + 1
		else
			extra += 1
		end
	end
	for _, one in all.Drawn() do
		note(one.Place)
	end
	for _, model in real do
		local root = model.Parent and model:FindFirstChild("HumanoidRootPart")
		if root and model:FindFirstChild("Head") then
			note(root.Position)
		end
	end
	expect(extra, 0, `how many are drawn where nobody is {what}`)
	local count = 0
	for id, entry in all.Bots do
		local times = found[id] or 0
		if times ~= 1 and (times > 1 or isDue(entry.Shown)) then
			local shown = entry.Shown
			error(`bot {id} of look {shown.Look} at {shown.X} {shown.Z} is seen {times} times {what}`, 2)
		end
		count += times
	end
	return count
end

test(
	"in every frame each bot is seen once, whatever the camera, the network, the server and the device do",
	function()
		local all = start({ Loss = 0.15, Doubles = 0.1 })
		local world, client = all.World, all.Client
		local LOOKS, COUNT, WIDE = dressUp(all, 12), 200, 20
		local function placeOf(id)
			-- Each in a square of its own, and no farther than a device is told of.
			return ((id - 1) % WIDE - WIDE // 2) * 8 + 4, -((id - 1) // WIDE) * 16 - 12
		end
		for id = 1, COUNT do
			local x, z = placeOf(id)
			all.Put(id, { X = x, Z = z, Look = id % LOOKS + 1 })
		end
		all.Looks.Start(all.Owner)
		local real = {}
		--- By body of the server, the parts that Roblox has taken away for now.
		local streamed = {}
		local random = Datatypes.Random.new(8)
		local function update(now)
			for id = 1, COUNT do
				local x = placeOf(id)
				local walks = id % 3 > 0
				all.Put(id, {
					X = x + if walks then math.sin(now * 2 + id) * 1.4 else 0,
					Yaw = if walks then math.sin(now) else 0,
					Pose = if walks then 1 else 0,
				})
			end
		end
		--- A computer at first, then one that gets slower and slower, has moments that are worse, and recovers.
		local function frame(now)
			return if now < 5
				then 1 / 60
				elseif now < 9 then 1 / 15
				elseif now < 11 then (if now * 7 % 1 < 0.2 then 0.3 else 1 / 12)
				else 1 / 40
		end
		--- A server that has a tick, or only each third one.
		local function every(now)
			return if now > 6 and now < 12 then 3 else 1
		end
		all.Run(3, update, nil, 1 / 30)
		local kinds, fewest, frames = {}, math.huge, 0
		all.Run(12, update, function(now)
			frames += 1
			-- It flies there and back and turns all the way around every two seconds.
			local turn = now * math.pi
			local from = Vector3.new(math.sin(now) * 120, 12 + math.sin(now * 3) * 8, 30 - now * 20)
			HordeSender.look(world, client, from, from + Vector3.new(math.sin(turn), -0.1, -math.cos(turn)))
			for _, one in all.Drawn() do
				local kind = if one.Body.IsStandIn then "standIn" else one.Body.Level
				kinds[kind] = (kinds[kind] or 0) + 1
			end
			fewest = math.min(
				fewest,
				checkAll(all, real, function()
					return true
				end, `after {now} s`)
			)
			-- Something holds one now and then, and Roblox takes parts of such a body away while it is far, or all of it.
			if random:NextNumber() < 0.15 then
				local id = random:NextInteger(1, COUNT)
				if not real[id] then
					local entry = all.Bots[id].Shown
					all.Looks.Put(id, { X = entry.X, Y = entry.Y, Z = entry.Z, Look = entry.Look })
					real[id] = all.Looks.MakeReal(id)
				end
			end
			for id, model in real do
				local chance = random:NextNumber()
				local head = model:FindFirstChild("Head")
				if chance < 0.03 then
					model:Destroy()
					real[id], streamed[model] = nil, nil
				elseif chance < 0.1 and head then
					head.Parent, streamed[model] = nil, head
				elseif chance < 0.2 and streamed[model] then
					streamed[model].Parent, streamed[model] = model, nil
				end
			end
		end, frame, every)
		expect(fewest, COUNT, "the fewest that were seen in a frame")
		for level = FIGURE, FULL do
			assert(kinds[level], `nobody had level {level}`)
		end
		print(`        {frames} frames, {COUNT} bots in each`)
		world:assertNoErrors()
	end
)

test(
	"no bot is missing for a frame when Roblox draws a body only some frames after it came from far away",
	function()
		local FRAMES, COUNT = 4, 60
		local all = start({ Loss = 0.1 })
		local world, client = all.World, all.Client
		local LOOKS = dressUp(all, 6)
		local function placeOf(id)
			return ((id - 1) % 10 - 5) * 8 + 4, -((id - 1) // 10) * 16 - 12
		end
		for id = 1, COUNT do
			local x, z = placeOf(id)
			all.Put(id, { X = x, Z = z, Look = id % LOOKS + 1 })
		end
		all.Looks.Start(all.Owner)
		all.Run(3)
		--- By body, for how many frames it has been where somebody can see it.
		local there, changes, own = {}, 0, {}
		all.Run(5, function(now)
			for id = 1, COUNT do
				local x = placeOf(id)
				all.Put(id, { X = x + math.sin(now * 2 + id) * 1.4, Pose = 1 })
			end
		end, function(now)
			local from = Vector3.new(math.sin(now * 2) * 50, 10, 20 - now * 9)
			HordeSender.look(
				world,
				client,
				from,
				from + Vector3.new(math.sin(now * 2), -0.1, -math.cos(now * 2))
			)
			local seen, times = 0, {}
			for model, body in all.Bodies do
				local place = HordeSender.rootOf(body).Position
				if not model.Parent or place.Y > 5e4 then
					there[body] = nil
					continue
				end
				there[body] = (there[body] or 0) + 1
				local key = `{place.X // 8} {place.Z // 8}`
				if there[body] > FRAMES and not times[key] then
					seen, times[key] = seen + 1, true
				end
				if not body.IsLeaving then
					changes += if own[key] and own[key] ~= body then 1 else 0
					own[key] = body
				end
			end
			if now > 3.2 then
				expect(seen, COUNT, `how many are drawn after {now} s`)
			end
		end, function(now)
			return if now % 2 < 1 then 1 / 60 else 1 / 20
		end)
		assert(changes > 100, `only {changes} changed their body`)
		world:assertNoErrors()
	end
)

test("a crowd that wanders doesn't change its bodies all the time", function()
	local world = Harness.new({})
	local Levels = world:require(world.root.proxy.Features.Bots.Client.Effects.Horde.Levels)
	local random = Datatypes.Random.new(4)
	for name, details in { Computer = Levels.Computer[1], Touch = Levels.Touch[1] } do
		local list, state, queue = {}, Levels.NewState(), {}
		for id = 1, 1000 do
			local away, way = 200 * math.sqrt(random:NextNumber()), random:NextNumber() * 2 * math.pi
			list[id] = {
				Id = id,
				X = away * math.cos(way),
				Y = 0,
				Z = away * math.sin(way),
				Pose = 1,
				Scale = 1,
				Level = 0,
				LevelSince = -100,
				IsSeen = false,
				Way = random:NextNumber() * 2 * math.pi,
			}
		end
		local up = math.tan(math.rad(35))
		local changes, BEGINS, SECONDS = 0, 10, 30
		for turn = 1, 4 * (BEGINS + SECONDS) do
			local now = turn / 4
			for _, entry in list do
				if random:NextNumber() < 0.05 then
					entry.Way = random:NextNumber() * 2 * math.pi
				end
				entry.X += math.cos(entry.Way) * 3
				entry.Z += math.sin(entry.Way) * 3
			end
			Levels.Assign(state, list, {
				X = math.sin(now * 0.15) * 60,
				Y = 8,
				Z = math.cos(now * 0.15) * 60,
				LookX = math.sin(now * 0.3),
				LookY = 0,
				LookZ = -math.cos(now * 0.3),
				Edge = 1 / math.sqrt(1 + up * up * 4.16),
				Tall = (if name == "Touch" then 390 else 1080) / (2 * up),
			}, details, 1, now, queue)
			for _, entry in list do
				if entry.Want ~= entry.Level then
					changes += if now > BEGINS and entry.IsSeen then 1 else 0
					entry.Level, entry.LevelSince = entry.Want, now
				end
			end
		end
		print(`        {name}: {changes / SECONDS // 0.1 / 10} of 1000 change in a second`)
		assert(changes / SECONDS < 23, `{changes / SECONDS} change in a second`)
	end
end)

test("a thousand new ones are all there soon, also on a slow phone", function()
	local all = start({}, { device = { platform = "touch" } })
	local world, client = all.World, all.Client
	local look = all.Looks.Look(all.Owner)
	for id = 1, 1000 do
		all.Put(id, { X = (id % 40 - 20) * 7, Z = -(id // 40) * 7 - 20, Look = look })
	end
	HordeSender.look(world, client, Vector3.new(0, 20, 0), Vector3.new(0, 0, -100))
	all.Looks.Start(all.Owner)
	local last, since = 0, nil
	all.Run(3.5, nil, function(now)
		local count = #all.Drawn()
		assert(count >= last, `{last} were there, and {count} after {now} s`)
		last = count
		since = since or if count == 1000 then now else nil
	end, 1 / 15)
	assert(since and since < 2.6, `all are there after {since} s`)
	-- And most of them are as cheap as they can be.
	local figures, joints, humanoids = 0, 0, 0
	for _, one in all.Drawn() do
		if one.Body.Level == FIGURE then
			figures += 1
			local count = 0
			for _, instance in one.Body.Instance:GetDescendants() do
				count += if instance:IsA("BasePart") then 1 else 0
				joints += if instance:IsA("JointInstance") then 1 else 0
				humanoids += if instance:IsA("Humanoid") then 1 else 0
			end
			assert(count <= 8, `a figure has {count} parts`)
		end
	end
	assert(figures > 500, `only {figures} are figures`)
	expect(joints, 0, "joints of figures")
	expect(humanoids, 0, "Humanoids of figures without clothes")
	world:assertNoErrors()
end)

test("bodies that something in the game destroys come back at once", function()
	local all = start()
	local world, client = all.World, all.Client
	local look = all.Looks.Look(all.Owner)
	for id = 1, 60 do
		all.Put(id, { X = (id % 10 - 5) * 6, Z = -(id // 10) * 30 - 20, Look = look })
	end
	HordeSender.look(world, client, Vector3.new(0, 20, 0), Vector3.new(0, 0, -100))
	all.Looks.Start(all.Owner)
	all.Run(3)
	expect(#all.Drawn(), 60, "how many are drawn")
	client:run(function()
		for index, one in all.Drawn() do
			if index % 3 == 0 then
				one.Body.Instance:Destroy()
			elseif index % 3 == 1 then
				one.Body.Root:Destroy()
			else
				one.Body.Instance:FindFirstChild("Head"):Destroy()
			end
		end
	end)
	all.Run(0.3)
	expect(#all.Drawn(), 60, "how many are drawn after that")
	all.Run(1.2)
	expect(#all.Drawn(), 60, "how many are drawn a second later")
	for _, one in all.Drawn() do
		assert(one.Body.Root.Parent and one.Body.Instance.Parent, "one has no body")
		assert(one.Body.Instance:FindFirstChild("Head"), "one has no head")
	end
	world:assertNoErrors()
end)

test("a body that is destroyed before anybody saw it takes over from nobody", function()
	local all = start()
	local world, client = all.World, all.Client
	local look = all.Looks.Look(all.Owner)
	for id = 1, 20 do
		all.Put(id, { X = (id % 5 - 2) * 6, Z = -(id // 5) * 6 - 12, Look = look })
	end
	all.Looks.Start(all.Owner)
	onlyLevel(world, client, FIGURE)
	all.Run(2)
	expect(#all.Drawn(), 20, "how many are drawn")
	onlyLevel(world, client, DOLL)
	local lost = 0
	all.Run(3, nil, function(now)
		if lost < 20 then
			client:run(function()
				for model, body in all.Bodies do
					if model.Parent and body.Level == DOLL and body.At == body.Away then
						lost += 1
						model:Destroy()
					end
				end
			end)
		end
		local count = 0
		for _, one in all.Drawn() do
			count += if one.Body.Instance.Parent and one.Body.Root.Parent then 1 else 0
		end
		expect(count, 20, `how many are drawn after {now} s`)
	end)
	assert(lost >= 20, `only {lost} were destroyed`)
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------- what is sent

--- What a device knows of all that is sent, without drawing it. Returns the gaps between two times that it hears of a bot.
local function listen(all)
	local Wire = all.Looks.Wire
	local heard, longest, gaps, sum = {}, 0, 0, 0
	local bytes, packets = 0, 0
	all.Options.Watch = function(packet)
		bytes += buffer.len(packet)
		packets += 1
		assert(buffer.len(packet) <= Wire.MOST, `a packet has {buffer.len(packet)} bytes`)
		local at = Wire.HEAD
		while at < buffer.len(packet) do
			local count = buffer.readu8(packet, at + 7)
			for index = 0, count - 1 do
				local id = buffer.readu16(packet, at + Wire.CHUNK + index * Wire.BOT)
				if heard[id] then
					longest = math.max(longest, all.Now - heard[id])
					gaps, sum = gaps + 1, sum + all.Now - heard[id]
				end
				heard[id] = all.Now
			end
			at += Wire.CHUNK + count * Wire.BOT
		end
	end
	return function()
		for _, at in heard do
			longest = math.max(longest, all.Now - at)
		end
		return { Usual = sum / gaps, Heard = heard, Longest = longest, Bytes = bytes, Packets = packets }
	end
end

test("3000 that walk within reach are all sent, often enough and with a limit", function()
	local all = start()
	local get = listen(all)
	for id = 1, 3000 do
		all.Put(id, { X = (id % 60 - 30) * 9, Z = (id // 60 - 25) * 14 })
	end
	-- Somebody without a device, since nobody has to draw them for this.
	local other = all.World:addPlayer({ Name = "Sam", UserId = 77 })
	other.Character:PivotTo(CFrame.new(0, 5, 0))
	all.Looks.Start(other)
	local seconds = 40
	all.Run(seconds, function(now)
		for id = 1, 3000 do
			all.Put(id, { X = (id % 60 - 30) * 9 + math.sin(now) * 3, Pose = 1 })
		end
	end, nil, 0.1)
	local result, count = get(), 0
	for _ in result.Heard do
		count += 1
	end
	expect(count, 3000, "how many somebody hears of")
	local rate = result.Bytes / seconds
	print(
		`        {rate // 1} bytes a second, {result.Usual // 0.01 / 100} s between two words of one, {result.Longest // 0.1 / 10} at most`
	)
	assert(result.Longest < 16, `somebody isn't heard of for {result.Longest} s`)
	assert(rate < 37000, `it takes {rate} bytes a second`)
end)

test("whoever watches somebody far away gets the bots there, and nobody else can make use of that", function()
	local all = start()
	local world, client, owner, Sender = all.World, all.Client, all.Owner, all.Sender
	local look = all.Looks.Look(owner)
	for id = 1, 40 do
		all.Put(id, { X = (id % 8 - 4) * 6 + 900, Z = -(id // 8) * 6, Look = look })
		all.Put(id + 40, { X = (id % 8 - 4) * 6, Z = -(id // 8) * 6, Look = look })
	end
	local function countAt(x)
		local count = 0
		for _, one in all.Drawn() do
			count += if math.abs(one.Place.X - x) < 100 then 1 else 0
		end
		return count
	end
	HordeSender.look(world, client, Vector3.new(0, 20, 60), Vector3.new(0, 0, 0))
	all.Looks.Start(owner)
	all.Run(2, nil, nil, 1 / 30)
	expect(countAt(0), 40, "bots around the character")
	expect(countAt(900), 0, "bots that are too far away")
	-- The camera flies off, and the character stays.
	HordeSender.look(world, client, Vector3.new(900, 20, 60), Vector3.new(900, 0, 0))
	all.Run(2, nil, nil, 1 / 30)
	expect(countAt(900), 40, "bots around the camera")
	all.Run(30, nil, function(now)
		expect(countAt(900), 40, `bots around the camera after {now} s`)
	end, 1 / 10)
	HordeSender.look(world, client, Vector3.new(0, 20, 60), Vector3.new(0, 0, 0))
	all.Run(1.5, nil, nil, 1 / 30)
	expect(countAt(0), 40, "bots around the character when the camera is back")

	-- Whoever watches somebody there also gets those that come after the last ones were gone.
	HordeSender.look(world, client, Vector3.new(900, 20, 60), Vector3.new(900, 0, 0))
	all.Run(1, nil, nil, 1 / 30)
	Sender.Clear()
	Sender.Begin(1)
	for _, entry in all.Bots do
		entry.Tile = nil
		Sender.Put(entry)
	end
	local packets = 0
	all.Options.Watch = function(packet)
		local Wire = all.Looks.Wire
		packets += 1
		assert(buffer.readu8(packet, Wire.HEAD + 7) > 0, "a packet with nobody")
		Wire.Read(packet, function(bot)
			assert(math.abs(bot.X - 900) < 100, `one at {bot.X} is sent to somebody who looks at 900`)
		end)
	end
	all.Run(0.4, nil, nil, 1 / 30)
	all.Options.Watch = nil
	assert(packets > 0, "nothing is sent")

	-- Who is somewhere else at once isn't told of what is there half a second later.
	HordeSender.look(world, client, Vector3.new(0, 20, 60), Vector3.new(0, 0, 0))
	all.Run(1.5, nil, nil, 1 / 30)
	for turn = 1, 5 do
		all.Run(0.1 * turn, nil, nil, 1 / 30)
		local x = if turn % 2 == 1 then 900 else 0
		local came, from = nil, all.Now
		Sender.Look(owner, if x == 900 then x else nil, 0)
		all.Options.Watch = function(packet)
			all.Looks.Wire.Read(packet, function(bot)
				if math.abs(bot.X - x) < 100 then
					came = came or all.Now - from
				end
			end)
		end
		all.Run(0.3, nil, nil, 1 / 30)
		assert(came and came < 0.2, `turn {turn}: those at the new place are sent after {came} s`)
	end
	all.Options.Watch = nil
	Sender.Look(owner)
	all.Run(1.5, nil, nil, 1 / 30)

	-- What a device can send instead of a place.
	local Request = Harness.remotes(world).Request
	local noted, sees = 0, Sender.Look
	Sender.Look = function(player, x, z)
		noted += 1
		return sees(player, x, z)
	end
	for _, payload in
		{
			{ X = 0 / 0, Z = 0 },
			{ X = math.huge, Z = 0 },
			{ X = 1e12, Z = 0 },
			{ X = "900", Z = 0 },
			{ X = 900 },
			{ Z = {} },
			"900",
			12,
		}
	do
		world:run(0.6)
		local answer = world:invokeRemote(owner, Request, "bots", payload)
		assert(not answer or not answer.Ok, "nonsense is taken for a place")
	end
	expect(noted, 0, "how many of those were noted")
	world:run(2)
	for _ = 1, 100 do
		world:invokeRemote(owner, Request, "bots", { X = 1, Z = 1 })
	end
	assert(noted > 0 and noted <= 12, `{noted} of 100 at once were taken`)
	-- Whoever sees no bots has no such request.
	local stranger = world:addPlayer({ Name = "Sam", UserId = 77 })
	world:run(1)
	noted = 0
	local answer = world:invokeRemote(stranger, Request, "bots", { X = 1, Z = 1 })
	assert(not answer or not answer.Ok, "somebody without the effect is answered")
	expect(noted, 0, "whether their place was noted")
	world:assertNoErrors()
end)

test("silence only counts while there could be news, and longer within reach", function()
	local world = Harness.new({})
	local Wire = world:require(world.root.proxy.Features.Bots.Shared.HordeWire)
	local Book = world:require(world.root.proxy.Features.Bots.Client.Effects.Horde.Book)
	local book = Book.new(1)
	for id, x in { 0, 1000 } do
		local bot = { Id = id, X = x, Y = 0, Z = 0, Facing = 0, Yaw = 0, Pitch = 0, Pose = 0, Look = 1 }
		local chunk = Wire.Chunk(x // Wire.TILE, 0, 1, { bot }, 1, 1)
		Book.Read(book, Wire.Pack(1, id, { chunk })[1], 0)
	end
	expect(#book.List, 2, "how many are known")
	-- An app that slept for a minute.
	Book.Forgive(book, 60)
	expect(#Book.Tidy(book, 70, Vector3.zero), 0, "who is gone after that")
	expect(Book.Tidy(book, 82, Vector3.zero)[1].Id, 2, "who is gone out of reach")
	expect(#Book.Tidy(book, 120, Vector3.zero), 0, "who is gone in plain sight")
	expect(#Book.Tidy(book, 60 + Book.SILENT_NEAR + 1, Vector3.zero), 1, "who is gone in the end")
end)

---------------------------------------------------------------------------------- what they look like

--- One figure of an avatar next to what it was made of.
local function figureOf(more, change)
	local all = start({}, { viewport = Harness.types.Vector2.new(1920, 1080) })
	local world = all.World
	more = more or {}
	more.change = change and change(world)
	local index, _, model = all.Looks.Look(all.Owner, more)
	onlyLevel(world, all.Client, FIGURE)
	all.Put(1, { X = 0, Z = -20, Look = index })
	all.Looks.Start(all.Owner)
	all.Run(2)
	local list = all.Drawn()
	expect(#list, 1, "how many are drawn")
	return all, list[1], model
end

local function colored(part, color, what)
	local own = part.Color
	local away = math.abs(own.R - color.R) + math.abs(own.G - color.G) + math.abs(own.B - color.B)
	assert(away < 0.05, `{what} is {own}, not {color}`)
end

test("a figure has the colors, the size and the hair of its avatar, and its limbs swing", function()
	local skin = Color3.fromRGB(150, 98, 66)
	local all, one = figureOf({ Foot = 3.6 }, function(world)
		return HordeSender.Avatar(world, {
			Tall = 1.2,
			Wide = 0.8,
			Skin = skin,
			Worn = { "Hair", "Back", "Face", "Waist" },
			IsPlain = true,
		})
	end)
	expect(one.Body.Level, FIGURE, "its level")
	assert(not one.Body.IsStandIn, "it only stands in")
	near(one.Place.Y, 3.6, 0.02, "how high its root is")
	local model = one.Body.Instance
	expect(model:FindFirstChildOfClass("Humanoid"), nil, "a Humanoid that it doesn't need")
	local low, high, worn = math.huge, -math.huge, 0
	for _, part in model:GetChildren() do
		assert(
			part:IsA("BasePart") and part.Anchored and not part.CanCollide and not part.CanQuery,
			part.Name
		)
		assert(not part.CastShadow, "it casts a shadow")
		if part.Name:find("^Handle") then
			worn += 1
			continue
		end
		colored(part, skin, part.Name)
		if part.Name:find("Leg") then
			low = math.min(low, part.Position.Y - part.Size.Y / 2)
		elseif part.Name == "Head" then
			high = part.Position.Y + part.Size.X / 2
		end
	end
	expect(worn, 2, "how many things it wears that one can see from afar")
	near(low, 0, 0.1, "where its feet are")
	assert(high > 5 and high < 7, `its head ends {high} studs up`)
	expect(#model:GetChildren(), 8, "what it is made of")

	-- Walking, its legs go one ahead of the other and stay on the hips.
	local widest, joined = 0, 0
	local begins = all.Now + 0.7
	all.Run(2.5, function(now)
		all.Put(1, { X = now * 10 - 20, Pose = 1, Facing = -math.pi / 2 })
	end, function(now)
		if now < begins then
			-- It still turns around.
			return
		end
		local left, right = model:FindFirstChild("Left Leg"), model:FindFirstChild("Right Leg")
		widest = math.max(widest, math.abs(left.Position.X - right.Position.X))
		local torso = model:FindFirstChild("Torso")
		for _, leg in { left, right } do
			local hip = leg.CFrame * Vector3.new(0, leg.Size.Y / 2, 0)
			joined = math.max(joined, math.abs((torso.CFrame:PointToObjectSpace(hip)).Z))
		end
	end)
	assert(widest > 0.8, `its legs are never more than {widest} studs apart`)
	assert(joined < 0.9, `a leg is {joined} studs away from its hip`)
	all.World:assertNoErrors()
end)

test(
	"a shirt and pants are worn by a figure, on six blocks, and pictures on a body stay on its meshes",
	function()
		local shirt, pants = "rbxassetid://7510", "rbxassetid://7511"
		local all, one = figureOf(nil, function(world)
			return HordeSender.Avatar(
				world,
				{ Shirt = shirt, Pants = pants, Worn = { "Hair" }, IsPlain = true }
			)
		end)
		local model = one.Body.Instance
		expect(one.Body.Level, FIGURE, "its level")
		expect(model:FindFirstChildOfClass("Shirt").ShirtTemplate, shirt, "its shirt")
		expect(model:FindFirstChildOfClass("Pants").PantsTemplate, pants, "its pants")
		expect(model:FindFirstChildOfClass("Humanoid").RigType, Datatypes.Enum.HumanoidRigType.R6, "its kind")
		for _, name in { "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg", "Head" } do
			assert(model:FindFirstChild(name), `it has no {name}`)
		end
		all.World:assertNoErrors()

		local other, painted = figureOf(nil, function(world)
			return HordeSender.Avatar(
				world,
				{ Textured = "rbxassetid://7800", Worn = { "Hair" }, IsPlain = true }
			)
		end)
		local pictures = 0
		for _, part in painted.Body.Instance:GetChildren() do
			pictures += if part:IsA("MeshPart") and part.TextureID == "rbxassetid://7800" then 1 else 0
		end
		expect(painted.Body.Level, FIGURE, "the level of one with a picture")
		expect(pictures, 14, "how many of its parts have the picture")
		expect(painted.Body.Instance:FindFirstChildWhichIsA("JointInstance", true), nil, "a joint")
		other.World:assertNoErrors()
	end
)

test(
	"whoever no figure looks like is a doll, however many there are, and something stands in for it",
	function()
		local all = start()
		local world, client = all.World, all.Client
		local index = all.Looks.Look(all.Owner, {
			change = HordeSender.Avatar(world, {
				Shirt = "rbxassetid://7510",
				Skin = Color3.new(1, 0.5, 0),
				Worn = { "Hair", "Jacket" },
				IsPlain = true,
			}),
		})
		onlyLevel(world, client, FIGURE)
		for id = 1, 150 do
			all.Put(id, { X = (id % 15 - 7) * 6, Z = -(id // 15) * 6 - 20, Look = index })
		end
		all.Looks.Start(all.Owner)
		local stoodIn = 0
		all.Run(6, nil, function()
			for _, one in all.Drawn() do
				if one.Body.IsStandIn then
					stoodIn += 1
					colored(
						one.Body.Instance:FindFirstChild("Head"),
						Color3.new(1, 0.5, 0),
						"the head of a stand-in"
					)
				end
			end
		end, 1 / 30)
		assert(stoodIn > 0, "nothing stood in")
		local list = all.Drawn()
		expect(#list, 150, "how many are drawn")
		for _, one in list do
			expect(one.Body.Level, DOLL, "the level of one")
			assert(one.Body.Instance:FindFirstChildWhichIsA("WrapLayer", true), "one has lost its jacket")
		end
		world:assertNoErrors()
	end
)

test("a head that can be seen through, or that isn't there, is the same in a figure", function()
	for _, clear in { 0.5, 1 } do
		local all, one = figureOf(nil, function()
			return function(model)
				model.Head.Transparency = clear
			end
		end)
		expect(one.Body.Level, FIGURE, "its level")
		local head = one.Body.Instance:FindFirstChild("Head")
		if clear == 1 then
			expect(head, nil, "the head of somebody without one")
		else
			near(head.Transparency, clear, 0.01, "how clear its head is")
		end
		assert(one.Body.Instance:FindFirstChild("Torso"), "it has no trunk")
		all.World:assertNoErrors()
	end
end)

for name, more in
	{
		["an R6"] = { IsR6 = true },
		["an undead"] = { Gait = "undead" },
		["a soldier"] = { Gait = "soldier" },
		["a tiny one"] = { Scale = 0.3 },
		["a giant"] = { Scale = 3 },
	}
do
	test(`{name} is a figure of its size that falls apart and leaves nothing`, function()
		local all, one = figureOf(more)
		local world = all.World
		expect(one.Body.Level, FIGURE, "its level")
		near(one.Place.Y, more.Foot or 3 * (more.Scale or 1), 0.02, "how high its root is")
		local model, before = one.Body.Instance, {}
		for _, part in model:GetChildren() do
			before[part] = part.Position
		end
		all.Put(1, { Pose = all.Looks.Pose.Broken })
		local farthest, ways = 0, {}
		all.Run(0.8, nil, function()
			for part, place in before do
				local way = part.Position - place
				if way.Magnitude < 1e3 then
					farthest, ways[part] = math.max(farthest, way.Magnitude), way
				end
			end
		end)
		assert(farthest > 0.8, `its pieces only go {farthest} studs`)
		local head, leg = model:FindFirstChild("Head"), model:FindFirstChild("Left Leg")
		assert((ways[head] - ways[leg]).Magnitude > 0.3, "its pieces stay together")
		all.Run(4)
		expect(#all.Drawn(), 0, "how many are left")
		world:assertNoErrors()
	end)
end

test("a figure takes the place of a doll and gives it back without a gap, a jump or both at once", function()
	local all = start({}, { viewport = Harness.types.Vector2.new(1920, 1080) })
	local world, client = all.World, all.Client
	local LOOKS = dressUp(all, 6)
	for id = 1, 24 do
		all.Put(id, { X = (id % 8 - 4) * 8 + 4, Z = -(id // 8) * 16 - 24, Look = id % LOOKS + 1 })
	end
	all.Looks.Start(all.Owner)
	onlyLevel(world, client, DOLL)
	all.Run(3)
	local last, changes = {}, 0
	for round = 1, 6 do
		onlyLevel(world, client, if round % 2 == 1 then FIGURE else DOLL)
		all.Run(1, function(now)
			for id = 1, 24 do
				all.Put(id, { X = (id % 8 - 4) * 8 + 4 + math.sin(now * 2), Pose = 1 })
			end
		end, function(now)
			local count, places = 0, {}
			for _, one in all.Drawn() do
				count += 1
				local key = `{one.Place.X // 8} {one.Place.Z // 8}`
				assert(not places[key], `two are at {key} after {now} s`)
				places[key] = one
				local before = last[key]
				if before then
					near(one.Place, before.Place, 0.35, "where it is a frame later")
					changes += if before.Body ~= one.Body then 1 else 0
				end
			end
			expect(count, 24, `how many there are after {now} s`)
			last = places
		end)
	end
	assert(changes >= 60, `only {changes} changed`)
	world:assertNoErrors()
end)

Harness.finish()
