--!nocheck
--[[
	Client/Effects/Horde, which draws bots that have no body on the server, with a real client and news from HordeSender. Also the
	bytes of Shared/HordeWire. The harness has no physics and no animations, so these check where things are put, how joints are
	turned and what is played, and count what there is. How it looks and what it costs in Roblox they can't tell.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local HordeSender = require("./HordeSender")

local CFrame, Vector3 = Datatypes.CFrame, Datatypes.Vector3
local test = Harness.test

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

local function folderOf(world)
	return world.game.Workspace:FindFirstChild(Harness.nameOf(world, "KeystoneBots"))
end

--- What is drawn where: a list of { Kind, Model, Place, At } of everything that isn't put away. Place is where its root or trunk is.
local function drawn(world)
	local list = {}
	local folder = folderOf(world)
	for _, model in if folder then folder:GetChildren() else {} do
		local root = model:FindFirstChild("HumanoidRootPart")
		local part = root or model:FindFirstChild("Torso")
		if part.Position.Y < 5e4 then
			local kind = if not root
				then "speck"
				elseif model:FindFirstChildWhichIsA("Animator", true) then "full"
				else "figure"
			table.insert(
				list,
				{ Kind = kind, Model = model, Place = part.Position, At = part.CFrame, Root = part }
			)
		end
	end
	return list
end

local function countKinds(world)
	local counts = { full = 0, figure = 0, speck = 0, all = 0 }
	for _, one in drawn(world) do
		counts[one.Kind] += 1
		counts.all += 1
	end
	return counts
end

--- A world with a camera at a height that looks north, and a sender with one look.
local function start(options, more)
	local world, owner, client = HordeSender.world(options)
	local sender = HordeSender.new(world, options and options.sender)
	local look = sender.Look(owner, more)
	HordeSender.look(world, client, Vector3.new(0, 10, 20), Vector3.new(0, 3, -30))
	return world, owner, client, sender, look
end

test("a bot is shown where the server says", function()
	local world, owner, _, sender = start()
	sender.Put(1, { X = 3, Y = 0, Z = -10, Facing = 1 })
	sender.Start(owner)
	sender.Run(1)
	local list = drawn(world)
	expect(#list, 1, "how many are drawn")
	expect(list[1].Kind, "full", "how it is drawn")
	near(list[1].Place, Vector3.new(3, 3, -10), 0.1, "its place")
	sender.Stop()
	world:run(0.2)
	expect(folderOf(world), nil, "the folder after the end")
	world:assertNoErrors()
end)

--- What Book, Levels and the others know, without a client.
local function modules()
	local world = Harness.new({})
	local shared, horde = world.root.proxy.Shared, world.root.proxy.Client.Effects.Horde
	return {
		World = world,
		Wire = world:require(shared.HordeWire),
		Book = world:require(horde.Book),
		Levels = world:require(horde.Levels),
		Turn = world:require(horde.Turn),
		Walk = world:require(horde.Walk),
	}
end

--- A packet with one bot.
local function packetOf(Wire, tick, every, shown, epoch)
	local bot = { Id = 1, X = 0, Y = 0, Z = 0, Facing = 0, Yaw = 0, Pitch = 0, Pose = 0, Look = 1 }
	for name, value in shown do
		bot[name] = value
	end
	local chunk = Wire.Chunk(bot.X // Wire.TILE, bot.Z // Wire.TILE, every, { bot }, 1, 1)
	return Wire.Pack(epoch or 1, tick, { chunk })[1]
end

--- The one that is drawn at a place, give or take some studs, or nil.
local function at(world, x, z, reach: number?)
	local found = nil
	for _, one in drawn(world) do
		if (one.Place - Vector3.new(x, one.Place.Y, z)).Magnitude < (reach or 1) then
			assert(not found, `two are drawn at {x} {z}`)
			found = one
		end
	end
	return found
end

------------------------------------------------------------------------------------------ bytes

test("bots come out of their bytes as they went in", function()
	local Wire = modules().Wire
	local random = Datatypes.Random.new(3)
	local function between(a, b)
		return random:NextNumber(a, b)
	end
	local all, tiles = {}, {}
	for index = 1, 1000 do
		local bot = {
			Id = index * 65,
			X = between(-150, 150),
			Y = between(-900, 900),
			Z = between(-150, 150),
			Facing = between(-20, 20),
			Yaw = between(-1.65, 1.65),
			Pitch = between(-0.4, 0.4),
			Pose = random:NextInteger(0, 15),
			Look = random:NextInteger(0, 255),
		}
		local isLeaning = bot.Pose == Wire.Pose.Thrown or bot.Pose == Wire.Pose.Lies
		if isLeaning then
			bot.Yaw, bot.Pitch = between(-3, 3), 0
		end
		all[bot.Id] = bot
		local key = `{bot.X // 32} {bot.Z // 32}`
		tiles[key] = tiles[key] or { X = bot.X // 32, Z = bot.Z // 32 }
		table.insert(tiles[key], bot)
	end
	local chunks = {}
	for _, tile in tiles do
		for first = 1, #tile, Wire.CROWD do
			table.insert(
				chunks,
				Wire.Chunk(tile.X, tile.Z, 3, tile, first, math.min(first + Wire.CROWD - 1, #tile))
			)
		end
	end
	local seen = 0
	local function turned(a, b)
		return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
	end
	for _, packet in Wire.Pack(7, 65535, chunks) do
		assert(buffer.len(packet) <= 900, `a packet has {buffer.len(packet)} bytes`)
		local epoch, tick = Wire.Head(packet)
		expect(epoch, 7, "the epoch")
		expect(tick, 65535, "the tick")
		Wire.Read(packet, function(bot, every)
			local was = all[bot.Id]
			seen += 1
			expect(every, 3, "ticks until the next one")
			expect(bot.Pose, was.Pose, "the pose")
			expect(bot.Look, was.Look, "the look")
			near(Vector3.new(bot.X, bot.Y, bot.Z), Vector3.new(was.X, was.Y, was.Z), 0.05, "the place")
			assert(turned(bot.Facing, was.Facing) < 0.013, "it faces another way")
			assert(turned(bot.Yaw, was.Yaw) < 0.013, `it looks to {bot.Yaw}, not {was.Yaw}`)
			near(bot.Pitch, was.Pitch, 0.032, "how far it looks up")
		end)
	end
	expect(seen, 1000, "how many came out")
	assert(
		Wire.IsNewer(1, 65535) and not Wire.IsNewer(65535, 1) and not Wire.IsNewer(4, 4),
		"ticks don't start over"
	)
end)

test("damaged packets and those of others do nothing", function()
	local world, owner, _, sender, look = start()
	sender.Put(1, { X = 3, Z = -10, Look = look })
	sender.Start(owner)
	sender.Run(1)
	local stream = world.game.ReplicatedStorage:FindFirstChild(Harness.nameOf(world, "Stream"), true)
	local whole = sender.Write(1)[1]
	for length = 0, buffer.len(whole) - 1 do
		local part = buffer.create(length)
		buffer.copy(part, 0, whole, 0, length)
		stream:FireClient(owner, part)
	end
	local random = Datatypes.Random.new(1)
	for _ = 1, 200 do
		local noise = buffer.create(random:NextInteger(0, 200))
		for index = 0, buffer.len(noise) - 1 do
			buffer.writeu8(noise, index, random:NextInteger(0, 255))
		end
		-- One of another kind, and one of an epoch that is over.
		if buffer.len(noise) > 1 then
			buffer.writeu8(noise, 0, if random:NextNumber() < 0.5 then 1 else 9)
			buffer.writeu8(noise, 1, if buffer.readu8(noise, 0) == 1 then 250 else 1)
		end
		stream:FireClient(owner, noise)
	end
	sender.Run(0.5)
	expect(#drawn(world), 1, "how many are drawn")
	assert(at(world, 3, -10), "it isn't where it was")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------ between two news

--- Lets one bot walk east and stop, with news that are lost, late, swapped and doubled. Returns what was drawn in each frame.
local function walk(all, options)
	local Book, Wire = all.Book, all.Wire
	local random = Datatypes.Random.new(options.Seed or 1)
	local every, speed = options.Every or 1, 14
	local book = Book.new(1)
	local coming, shown = {}, {}
	local stops = options.Seconds or 12
	local place = function(now)
		return math.clamp(now - 1, 0, stops) * speed
	end
	for frame = 0, (stops + 8) * 60 do
		local now = frame / 60
		if frame % 6 == 0 then
			local tick = frame // 6
			local isWalking = now > 1 and now < stops + 1
			-- As the server does: every so many ticks, three more times after it stopped, and all 2 seconds.
			if
				tick % every == 0 and now < stops + 1 + 0.3 * every + 0.05
				or (tick // every * every) % (20 * every) == 0 and tick % every == 0
			then
				local packet = packetOf(Wire, 65500 + tick, every, {
					X = place(now),
					Pose = if isWalking then Wire.Pose.Walks else Wire.Pose.Stands,
				})
				for _ = 1, if options.Doubles then 2 else 1 do
					if random:NextNumber() >= (options.Loss or 0) then
						table.insert(
							coming,
							{ At = now + 0.05 + random:NextNumber(0, options.Late or 0), Packet = packet }
						)
					end
				end
			end
		end
		for index = #coming, 1, -1 do
			if coming[index].At <= now then
				Book.Read(book, coming[index].Packet, now)
				table.remove(coming, index)
			end
		end
		local entry = book.ById[1]
		if entry then
			entry.Level = options.Level or 3
			Book.Ease(entry, now)
			table.insert(shown, { Now = now, X = entry.X, Speed = entry.Speed, Real = place(now) })
		end
	end
	return shown, book
end

for name, options in
	{
		["all news come"] = {},
		["a fifth is lost"] = { Loss = 0.2 },
		["they come late, swapped and doubled"] = { Late = 0.15, Doubles = true },
		["all of that at once"] = { Loss = 0.2, Late = 0.15, Doubles = true },
		["a figure and a third as many"] = { Every = 3, Loss = 0.2, Late = 0.1, Level = 2 },
		["a speck and a tenth as many"] = { Every = 10, Loss = 0.1, Late = 0.1, Level = 1 },
	}
do
	test(`it walks smoothly and never back when {name}`, function()
		local all = modules()
		for seed = 1, 6 do
			options.Seed = seed
			local shown = walk(all, options)
			local worst, worstAt, back, behind, stands = 0, 0, 0, 0, 0
			for index = 2, #shown do
				local step = shown[index].X - shown[index - 1].X
				if step > worst then
					worst, worstAt = step, shown[index].Now
				end
				back = math.max(back, -step)
				local now = shown[index].Now
				if now > 4 and now < 13 then
					behind = math.max(behind, shown[index].Real - shown[index].X)
					stands += if step < 14 / 60 * 0.2 then 1 else 0
				end
			end
			local every = options.Every or 1
			assert(
				worst < 14 / 60 * 1.6,
				`seed {seed}: at {worstAt} it goes {worst * 60} studs a second instead of 14`
			)
			-- It can't know that the server stopped it, and slides back a little then.
			assert(back < 0.08, `a frame moves it {back} studs back`)
			assert(behind < 14 * (0.35 + every * 0.35), `it is {behind} studs behind`)
			if not options.Loss and not options.Late then
				expect(stands, 0, "frames in which it stood")
			elseif every == 1 then
				assert(stands < 540 * 0.05, `it stood in {stands} of 540 frames`)
			end
			near(shown[#shown].X, 168, 0.01, "where it ends")
			expect(shown[#shown].Speed, 0, "how fast it goes in the end")
		end
	end)
end

test("it is there at once when it was taken far away", function()
	local all = modules()
	local Book, Wire = all.Book, all.Wire
	local book = Book.new(1)
	Book.Read(book, packetOf(Wire, 1, 1, { X = 0 }), 0)
	Book.Read(book, packetOf(Wire, 2, 1, { X = 100 }), 0.1)
	local entry = book.ById[1]
	Book.Ease(entry, 0.11)
	near(entry.X, 100, 0.01, "its place")
	expect(entry.Speed, 0, "its speed")
end)

test("who is gone stays gone, whatever comes late", function()
	local world, owner, _, sender, look = start()
	for id = 1, 5 do
		sender.Put(id, { X = id * 4, Z = -10, Look = look })
	end
	sender.Start(owner)
	sender.Run(1)
	expect(#drawn(world), 5, "how many there are")
	local stream = world.game.ReplicatedStorage:FindFirstChild(Harness.nameOf(world, "Stream"), true)
	sender.TickNow += 5
	local late = sender.Write(1)
	sender.Gone({ 2, 4 })
	world:run(0.1)
	expect(#drawn(world), 3, "how many are left")
	for _, packet in late do
		stream:FireClient(owner, packet)
	end
	sender.Run(0.5)
	expect(#drawn(world), 3, "how many are left after late news")
	assert(not at(world, 8, -10) and not at(world, 16, -10), "the wrong ones are gone")
	-- Much later the number belongs to another one.
	sender.Run(3)
	sender.Put(2, { X = 8, Z = -20, Look = look })
	sender.Run(0.5)
	assert(at(world, 8, -20), "one with a number that was free again isn't there")
	world:assertNoErrors()
end)

test("a new epoch ends all of the last one, whichever message comes first", function()
	local world, owner, _, sender, look = start()
	for id = 1, 5 do
		sender.Put(id, { X = id * 4, Z = -10, Look = look })
	end
	sender.Start(owner)
	sender.Run(1)
	local old = sender.Write(1)[1]
	sender.Restart()
	world:run(0.1)
	expect(#drawn(world), 0, "how many are left")
	local stream = world.game.ReplicatedStorage:FindFirstChild(Harness.nameOf(world, "Stream"), true)
	stream:FireClient(owner, old)
	world:run(0.2)
	expect(#drawn(world), 0, "how many are left after late news")
	sender.Put(1, { X = 0, Z = -10, Look = look })
	sender.Run(0.5)
	expect(#drawn(world), 1, "how many there are of the new ones")
	-- This time the first news overtake the message.
	sender.Restart(true)
	sender.Put(3, { X = 5, Z = -12, Look = look })
	sender.Run(0.5)
	expect(#drawn(world), 1, "how many there are of the newest")
	assert(at(world, 5, -12), "it is the wrong one")
	world:assertNoErrors()
end)

test("news that begin to come more or less often don't make it stand, crawl or run", function()
	local all = modules()
	local Book, Wire = all.Book, all.Wire
	local speed = 14
	for _, level in { 2, 3 } do
		for _, rates in { { 1, 3, 1 }, { 3, 1, 3 }, { 1, 10, 1 }, { 3, 10, 3 } } do
			local book = Book.new(1)
			local last, lowest, highest = nil, math.huge, 0
			local due = 0
			for frame = 0, 18 * 60 do
				local now = frame / 60
				local every = rates[math.min(now // 6 + 1, 3)]
				local tick = frame // 6
				-- Whoever changes is told of at once, and then with all others.
				if frame % 6 == 0 and (tick >= due or tick % 60 == 0) then
					due = (tick // every + 1) * every
					Book.Read(
						book,
						packetOf(Wire, tick, every, { X = now * speed, Pose = Wire.Pose.Walks }),
						now
					)
				end
				local entry = book.ById[1]
				entry.Level = level
				Book.Ease(entry, now)
				if last and now > 2 then
					lowest = math.min(lowest, (entry.X - last) * 60)
					highest = math.max(highest, (entry.X - last) * 60)
				end
				last = entry.X
			end
			local case = `level {level}, every {table.concat(rates, ", ")}`
			assert(
				lowest > speed * 0.4,
				`{case}: at times it goes {lowest} studs a second instead of {speed}`
			)
			assert(highest < speed * 1.6, `{case}: at times it goes {highest} studs a second`)
		end
	end
end)

----------------------------------------------------------------------------------------- coming late

test("whoever joins late sees the same", function()
	local world, owner, client, sender, look = start()
	for id = 1, 60 do
		sender.Put(id, {
			X = id % 10 * 5 - 25,
			Z = -10 - id // 10 * 5,
			Facing = id,
			Look = look,
			Pose = sender.Pose.dance,
		})
	end
	sender.Put(61, { X = 0, Z = 0, Look = look, Pose = sender.Pose.Broken })
	sender.Start(owner)
	sender.Run(1)
	local late = world:addPlayer({ Name = "Late", UserId = 9 })
	local other = world:bootClient(late)
	world:run(0.5)
	HordeSender.look(world, other, Vector3.new(0, 10, 20), Vector3.new(0, 3, -30))
	sender.Start(late)
	sender.Run(3)
	local function places(device)
		local list = {}
		device:run(function()
			for _, one in drawn(world) do
				table.insert(list, string.format("%.1f %.1f %.1f", one.Place.X, one.Place.Y, one.Place.Z))
			end
		end)
		table.sort(list)
		return list
	end
	local mine, theirs = places(client), places(other)
	expect(#mine, 60, "how many the first one sees")
	expect(table.concat(theirs, "|"), table.concat(mine, "|"), "what the late one sees")
	world:assertNoErrors()
end)

test("a model that comes late, and in pieces, is waited for", function()
	local world, owner, _, sender = start()
	local index, bring, model = sender.Look(owner, { HasNoModel = true, Tag = "Late's bot" })
	sender.Put(1, { X = 0, Z = -10, Look = index })
	sender.Start(owner)
	sender.Run(0.2)
	expect(#drawn(world), 0, "how many there are at first")
	sender.Run(1)
	expect(countKinds(world).speck, 1, "a gray one that stands for it")
	-- Everything but the head.
	local head = model.Head
	head.Parent = nil
	bring()
	sender.Run(0.5)
	expect(countKinds(world).speck, 1, "a gray one that still stands for it")
	head.Parent = model
	local lowest = math.huge
	sender.Run(1, nil, function()
		lowest = math.min(lowest, #drawn(world))
	end)
	expect(lowest, 1, "the least that were drawn")
	expect(countKinds(world).full, 1, "how many have their own body")
	world:assertNoErrors()
end)

test("a look that is another one now changes those that have it", function()
	local world, owner, _, sender, look = start(nil, { Tag = "First" })
	sender.Put(1, { X = 0, Z = -10, Look = look })
	sender.Start(owner)
	sender.Run(1)
	local second = sender.Look(owner, { Tag = "Second" })
	sender.Put(1, { Look = second })
	local fewest = 9
	sender.Run(1, nil, function()
		fewest = math.min(fewest, #drawn(world))
	end)
	expect(fewest, 1, "the least that were drawn")
	expect(drawn(world)[1].Model:FindFirstChildWhichIsA("TextLabel", true).Text, "Second", "its tag")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------ real bodies

test("a bot that something holds is never there twice and never missing", function()
	local world, owner, _, sender, look = start({ sender = { Loss = 0.2, Shuffles = true } })
	for id = 1, 12 do
		sender.Put(id, { X = id * 5 - 30, Z = -12, Look = look })
	end
	sender.Start(owner)
	sender.Run(2)
	local real = {}
	--- How many stand for each, of those that this device draws and those of the server.
	local function check()
		for id = 1, 12 do
			local bot = sender.Bots[id]
			local count = if real[id] then 1 else 0
			for _, one in drawn(world) do
				if math.abs(one.Place.X - bot.X) < 2 then
					count += 1
				end
			end
			expect(count, 1, `how many there are of {id}`)
		end
	end
	check()
	local random = Datatypes.Random.new(4)
	for _ = 1, 40 do
		local id = random:NextInteger(1, 12)
		if real[id] then
			real[id]:Destroy()
			real[id] = nil
		else
			real[id] = sender.MakeReal(id)
		end
		world:flush()
		check()
		sender.Run(random:NextInteger(0, 12) / 60, nil, check)
	end
	-- One of the last epoch doesn't stand for one of the next.
	for _, body in real do
		body:Destroy()
	end
	world:assertNoErrors()
end)

test("one that is put down elsewhere is drawn there in the same moment", function()
	local world, owner, _, sender, look = start()
	sender.Put(1, { X = 0, Z = -12, Look = look })
	sender.Start(owner)
	sender.Run(1)
	local body = sender.MakeReal(1)
	sender.Run(1, function(now)
		sender.Put(1, { X = now * 20, Y = 5, Pose = sender.Pose.Thrown, Yaw = 1 })
	end)
	expect(#drawn(world), 0, "how many this device draws of one that is held")
	-- The news of where it is now come after it was let go.
	sender.Put(1, { X = 22, Y = 0, Pose = sender.Pose.Stands, Yaw = 0 })
	body.HumanoidRootPart.CFrame = CFrame.new(22, 3, -12)
	world:run(0.1)
	body:Destroy()
	world:flush()
	local list = drawn(world)
	expect(#list, 1, "how many there are after it was let go")
	near(list[1].Place * Vector3.new(1, 0, 1), Vector3.new(22, 0, -12), 0.1, "where it is")
	sender.Run(0.5)
	near(drawn(world)[1].Place, Vector3.new(22, 3, -12), 0.1, "where it is after that")
	world:assertNoErrors()
end)

test("a real body that was there before its bot counts too", function()
	local world, owner, _, sender, look = start()
	sender.Put(7, { X = 0, Z = -12, Look = look })
	local body = sender.MakeReal(7)
	sender.Start(owner)
	sender.Run(1)
	expect(#drawn(world), 0, "how many this device draws")
	body:Destroy()
	sender.Run(0.1)
	expect(#drawn(world), 1, "how many it draws then")
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------- falling apart

test("one that falls apart flies off in pieces, fades and doesn't come back", function()
	local world, owner, _, sender, look = start()
	for id = 1, 3 do
		sender.Put(id, { X = id * 6 - 12, Z = -12, Look = look })
	end
	sender.Start(owner)
	sender.Run(2)
	sender.Put(2, { Pose = sender.Pose.Broken })
	sender.Run(0.3)
	local broken = at(world, 0, -12)
	assert(broken, "nothing is left of it at once")
	expect(broken.Kind, "figure", "what flies apart")
	local far = 0
	for _, joint in broken.Model:GetDescendants() do
		if joint:IsA("Motor6D") then
			far = math.max(far, joint.Transform.Position.Magnitude)
		end
	end
	assert(far > 2, `its parts are only {far} studs away`)
	-- That the server is done with it doesn't end that.
	sender.Gone({ 2 })
	sender.Run(1)
	expect(#drawn(world), 3, "how many there are meanwhile")
	sender.Run(2.2)
	local list = drawn(world)
	expect(#list, 2, "how many are left after that")
	assert(not at(world, 0, -12), "it came back")
	sender.Run(3)
	expect(#drawn(world), 2, "how many are left much later")
	-- The body that flew apart is whole for the next one.
	for _, joint in broken.Model:GetDescendants() do
		if joint:IsA("BasePart") and joint.Name ~= "HumanoidRootPart" then
			expect(joint.Transparency, 0, `how much {joint.Name} can be seen through`)
		end
	end
	world:assertNoErrors()
end)

test("a hundred that fall apart at once leave nothing", function()
	local world, owner, _, sender, look = start()
	for id = 1, 100 do
		sender.Put(id, { X = id % 10 * 4 - 20, Z = -id // 10 * 4 - 5, Look = look })
	end
	sender.Start(owner)
	sender.Run(3)
	for id = 1, 100 do
		sender.Put(id, { Pose = sender.Pose.Broken })
	end
	sender.Run(4)
	expect(#drawn(world), 0, "how many are drawn after they fell apart")
	world:assertNoErrors()
end)

test("with reduced motion it only fades", function()
	local world, owner, client, sender, look = start()
	client:require(Harness.tree(world).Client.Core.Device).ReducedMotion:set(true)
	sender.Put(1, { X = 0, Z = -12, Look = look })
	sender.Start(owner)
	sender.Run(1)
	sender.Put(1, { Pose = sender.Pose.Broken })
	sender.Run(0.3)
	local one = at(world, 0, -12)
	assert(one, "it is gone at once")
	near(one.Place, Vector3.new(0, 3, -12), 0.1, "where it is while it fades")
	assert(one.Model.Head.Transparency > 0.1, "it doesn't fade")
	sender.Run(1)
	expect(#drawn(world), 0, "how many are left")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- levels

--- A list of bots in rows, as Levels wants them.
local function crowd(count, apart)
	local list = {}
	for index = 1, count do
		table.insert(list, {
			-- From the middle to both sides.
			X = (index % 50 // 2) * (if index % 2 == 0 then 1 else -1) * apart,
			Y = 0,
			Z = -(index // 50) * apart,
			Pose = 0,
			Level = 0,
			Want = 0,
			LevelSince = -10,
			IsStale = false,
		})
	end
	return list
end
local NORTH = { X = 0, Y = 8, Z = 10, LookX = 0, LookY = 0, LookZ = -1, Edge = 0.5, Zoom = 1 }

test("the nearest get the most, and never more than the step allows", function()
	local Levels = modules().Levels
	for _, steps in { Levels.Computer, Levels.Touch } do
		for _, details in steps do
			for _, count in { 1, 10, 200, 3000 } do
				local list, queue = crowd(count, 4), {}
				local total = Levels.Assign(Levels.NewState(), list, NORTH, details, 1, 0, queue)
				local counts, nearest, farthest = { 0, 0, 0 }, {}, {}
				for _, entry in list do
					local want = entry.Want
					if want > 0 then
						counts[want] += 1
						farthest[want] = math.max(farthest[want] or 0, entry.Ring)
					end
					nearest[want] = math.min(nearest[want] or math.huge, entry.Ring)
				end
				for level = 1, 3 do
					local most = details.Kinds[level].Most
					assert(counts[level] <= most, `{counts[level]} have level {level}, not {most}`)
					for lower = 0, level - 1 do
						assert(
							(farthest[level] or 0) <= (nearest[lower] or math.huge) + 8,
							"one that is farther away has a better level"
						)
					end
				end
				expect(total, counts[1] + counts[2] + counts[3], "how many need a body")
				for index = 2, total do
					assert(queue[index].Ring >= queue[index - 1].Ring - 8, "the nearest don't come first")
				end
				if count <= 1 then
					expect(counts[3], 1, "full ones of a single bot")
				end
			end
		end
	end
end)

test("a camera that is zoomed in sees them as if they were nearer", function()
	local world, owner, client, sender, look = start()
	for id = 1, 40 do
		sender.Put(id, { X = (id % 8 - 4) * 4, Z = -120 - id // 8 * 4, Look = look })
	end
	sender.Start(owner)
	sender.Run(1.5)
	expect(countKinds(world).full, 0, "how many are full from far away")
	client:run(function()
		world.game.Workspace.CurrentCamera.FieldOfView = 15
	end)
	sender.Run(1.5)
	assert(countKinds(world).full > 20, `only {countKinds(world).full} are full after zooming in`)
	world:assertNoErrors()
end)

test("nobody changes back and forth at the edge of a level", function()
	local Levels = modules().Levels
	local list, queue, state = crowd(300, 6), {}, Levels.NewState()
	local changes = 0
	for turn = 1, 200 do
		local now = turn * 0.25
		-- Somebody shifts from one foot to the other.
		local view = table.clone(NORTH)
		view.Edge = -1
		view.X, view.Z = math.sin(turn) * 2, 10 + math.cos(turn * 1.7) * 2
		local total = Levels.Assign(state, list, view, Levels.Computer[3], 1, now, queue)
		for index = 1, total do
			local entry = queue[index]
			if turn > 8 then
				changes += 1
			end
			entry.Level, entry.LevelSince = entry.Want, now
		end
	end
	assert(changes <= 4, `{changes} times somebody got another body`)
end)

test("bots that take too long become fewer at once, and more again later", function()
	local Levels = modules().Levels
	local details, load = Levels.Computer[3], Levels.NewLoad()
	for _ = 1, 120 do
		Levels.Measure(load, details, details.Budget * 2, 1 / 60)
	end
	assert(load.Share <= 0.5, `after 2 seconds {load.Share} of them are left`)
	for _ = 1, 60 * 60 do
		Levels.Measure(load, details, details.Budget * 0.2, 1 / 60)
	end
	expect(load.Share, 1, "how many there are again")
	for _ = 1, 60 * 60 do
		Levels.Measure(load, details, details.Budget * 50, 1 / 60)
	end
	assert(load.Share > 0, "nothing is left")
end)

test("a camera that flies through a crowd never finds one missing, doubled or jumping", function()
	local world, owner, client, sender = start({ viewport = Harness.types.Vector2.new(1280, 720) })
	local looks =
		{ 1, sender.Look(owner, { Tag = "Two", IsR6 = true }), sender.Look(owner, { Tag = "Three" }) }
	local COUNT = 240
	for id = 1, COUNT do
		sender.Put(id, { X = (id % 16 - 8) * 7, Z = -(id // 16) * 7 - 5, Look = looks[id % 3 + 1] })
	end
	sender.Start(owner)
	sender.Run(3)
	expect(#drawn(world), COUNT, "how many there are at first")
	local last, changes, kinds = {}, 0, {}
	local function key(place)
		return `{math.round(place.X / 7)} {math.round((place.Z + 5) / 7)}`
	end
	local walks = 0
	sender.Run(6, function(now)
		walks = now
		for id = 1, COUNT do
			sender.Put(id, { X = (id % 16 - 8) * 7 + math.sin(now) * 2 })
		end
	end, function(now)
		-- There and back, and all the way around within a second.
		local turn = now * 2 * math.pi
		local from = Vector3.new(math.sin(now * 2) * 40, 8, 20 - now * 40)
		HordeSender.look(world, client, from, from + Vector3.new(math.sin(turn), -0.1, -math.cos(turn)))
		local seen, count = {}, 0
		for _, one in drawn(world) do
			local where = key(one.Place - Vector3.new(math.sin(math.max(walks - 0.1, 0)) * 2, 0, 0))
			assert(not seen[where], `two are at {where} after {now} s`)
			seen[where] = one
			count += 1
			local before = last[where]
			if before and before.Kind ~= one.Kind then
				changes += 1
				kinds[one.Kind] = (kinds[one.Kind] or 0) + 1
				local moved = (before.Place - one.Place) * Vector3.new(1, 0, 1)
				assert(
					moved.Magnitude < 0.7,
					`after {now} s it jumps {moved.Magnitude} studs from {before.Kind} {before.Place} to {one.Kind} {one.Place}`
				)
				-- Simple ones bounce while they walk.
				near(one.Place.Y, before.Place.Y, 0.31, "its height")
			end
		end
		expect(count, COUNT, `how many are drawn after {now} s`)
		last = seen
	end)
	assert(changes > 100, `only {changes} changed their level`)
	assert(kinds.full and kinds.figure and kinds.speck, "not every level was there")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------ head and waist

--- How far the joint of a drawn body is turned from where its animation has it, as a CFrame of the upper part's axes.
local function turnOf(joint, pose)
	local isMotor = joint:IsA("Motor6D")
	local rest = if isMotor then joint.C0.Rotation else joint.Attachment0.CFrame.Rotation
	local back = if isMotor then joint.C1.Rotation else joint.Attachment1.CFrame.Rotation
	local whole = rest * joint.Transform * back:Inverse()
	return whole * (rest * pose * back:Inverse()):Inverse()
end

for name, more in
	{
		["R15, older joints"] = {},
		["R15, newer joints"] = { HasConstraints = true },
		["R6"] = { IsR6 = true },
		["R6, newer joints"] = { IsR6 = true, HasConstraints = true },
		["a body without a waist"] = { NoWaist = true },
	}
do
	for _, isAnimated in { true, false } do
		local how = if isAnimated then "played" else "paused"
		test(`the head turns first, then the waist, and nothing adds up: {name}, {how}`, function()
			local world, owner, client, sender, look = start(nil, more)
			sender.Put(1, { X = 0, Z = -10, Look = look })
			sender.Start(owner)
			sender.Run(1)
			local model = drawn(world)[1].Model
			local neck = model.Head:FindFirstChild("Neck")
				or model:FindFirstChild("Torso") and model.Torso:FindFirstChild("Neck")
			local upper = model:FindFirstChild("UpperTorso")
			local waist = upper and upper:FindFirstChild("Waist")
			assert(neck, "it has no neck")
			-- What an animation does with them. When Roblox takes a rest it leaves them as they are.
			local pose = CFrame.identity
			local frame = 0
			client:run(function()
				world:service("RunService").PreAnimation:Connect(function()
					frame += 1
					if isAnimated or frame % 5 == 0 then
						pose = CFrame.Angles(math.sin(frame / 20) * 0.1, 0.05, 0)
						neck.Transform = pose
						if waist then
							waist.Transform = pose
						end
					end
				end)
			end)
			local function angles(joint)
				local x, y, z = turnOf(joint, pose):ToOrientation()
				near(z, 0, 0.01, "how far it leans to the side")
				return x, y
			end
			local yaw, last, lastWaist = 0, 0, 0
			sender.Run(12, function(now)
				yaw = math.sin(now) * 1.65
				sender.Put(1, { Yaw = yaw, Pitch = math.sin(now * 1.3) * 0.4 })
			end, function()
				local up, side = angles(neck)
				assert(math.abs(side) < 1.11, `the head turns {side}`)
				assert(math.abs(up) < 0.42, `the head bends {up}`)
				assert(math.abs(side - last) < 0.08, `the head jerks by {side - last}`)
				last = side
				if waist then
					local bends, turns = angles(waist)
					near(bends, 0, 0.01, "how far the back bends")
					assert(math.abs(turns) < 0.56, `the waist turns {turns}`)
					assert(math.abs(turns) < 0.01 or math.abs(side) > 1.09, "the waist turns before the head")
					assert(math.abs(turns - lastWaist) < 0.08, `the waist jerks by {turns - lastWaist}`)
					lastWaist = turns
				end
			end)
			-- It looks ahead again, as if nothing had been.
			sender.Put(1, { Yaw = 0, Pitch = 0 })
			sender.Run(2)
			local up, side = angles(neck)
			near(side, 0, 0.01, "how far the head is turned in the end")
			near(up, 0, 0.01, "how far it is bent in the end")
			expect(waist ~= nil, more.IsR6 ~= true and more.NoWaist ~= true, "whether there is a waist")
			world:assertNoErrors()
		end)
	end
end

----------------------------------------------------------------------------------- on the ground

test("its feet stay on slopes and stairs, without a jerk", function()
	local world, owner, _, sender, look = start()
	local Instances = require("./Harness/Instances")
	local function part(size, frame)
		local new = Instances.new(world, "Part").proxy
		new.Anchored, new.Size, new.CFrame, new.Parent = true, size, frame, world.game.Workspace
	end
	-- Eight steps up, one stud each, and a slope down again.
	for index = 1, 8 do
		part(Vector3.new(2, index, 12), CFrame.new(index * 2 + 9, index / 2, -12))
	end
	local slope = math.atan2(8, 24)
	part(
		Vector3.new(24 / math.cos(slope), 1, 12),
		CFrame.new(38, 4, -12) * CFrame.Angles(0, 0, -slope) * CFrame.new(0, -0.5, 0)
	)
	local function ground(x)
		if x < 10 or x > 50 then
			return 0
		elseif x < 26 then
			return (x - 10) // 2 + 1
		end
		return 8 - (x - 26) / 3
	end
	local function said(x)
		-- The server has the height in between for steps.
		return if x > 9 and x < 25 then (x - 9) / 2 else ground(x)
	end
	sender.Put(1, { X = 0, Z = -12, Look = look })
	sender.Start(owner)
	sender.Run(1)
	local lowest, highest, last, lastStep, jerk = 0, 0, nil, nil, 0
	sender.Run(5, function(now)
		local x = now * 12
		sender.Put(1, { X = x, Y = said(x), Pose = sender.Pose.Walks, Facing = -math.pi / 2 })
	end, function()
		local place = drawn(world)[1].Place
		local over = place.Y - 3 - ground(place.X)
		lowest, highest = math.min(lowest, over), math.max(highest, over)
		if last then
			local step = place.Y - last
			jerk = math.max(jerk, math.abs(step - (lastStep or step)))
			lastStep = step
		end
		last = place.Y
	end)
	print(
		string.format(
			"        feet from %.2f to %.2f studs over the ground, changes of speed up to %.2f studs/s",
			lowest,
			highest,
			jerk * 60
		)
	)
	assert(lowest > -0.95 and highest < 0.95, `its feet are {lowest} to {highest} studs over the ground`)
	assert(jerk < 0.12, `it jerks by {jerk} studs in a frame`)
	-- It stands on a step then, a bit lower than the server says.
	sender.Put(1, { X = 14.8, Y = said(14.8), Pose = sender.Pose.Stands })
	sender.Run(3)
	near(drawn(world)[1].Place.Y, 3 + ground(14.8), 0.05, "its height on a step")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- limits

test("2000 bots on a phone keep to its numbers, and nothing is left in the end", function()
	local world, owner, client, sender, look = start({
		device = { platform = "touch", viewport = Harness.types.Vector2.new(844, 390) },
	})
	local before = #world.game.Workspace:GetDescendants()
	for id = 1, 2000 do
		sender.Put(id, { X = (id % 50 - 25) * 4, Z = -(id // 50) * 4, Look = look })
	end
	sender.Start(owner)
	sender.Run(1)
	local Levels = client:require(Harness.tree(world).Client.Effects.Horde.Levels)
	local most = Levels.Touch[3].Kinds
	local highest = 0
	for turn = 1, 6 do
		-- Back and forth, so that bodies are needed elsewhere again and again.
		HordeSender.look(
			world,
			client,
			Vector3.new(if turn % 2 == 0 then -90 else 90, 10, if turn % 3 == 0 then 10 else -150),
			Vector3.new(0, 0, -80)
		)
		sender.Run(1.5, nil, nil, 5)
		local counts = countKinds(world)
		assert(counts.full <= most[3].Most, `{counts.full} are full`)
		assert(counts.figure <= most[2].Most, `{counts.figure} are figures`)
		assert(counts.speck <= most[1].Most, `{counts.speck} are specks`)
		assert(counts.all >= 350, `only {counts.all} are drawn`)
		highest = math.max(highest, #folderOf(world):GetChildren())
	end
	assert(
		highest <= 1.25 * (most[1].Most + most[2].Most + most[3].Most) + 3,
		`there are {highest} bodies, with those that wait`
	)
	sender.Stop()
	world:run(0.5)
	expect(folderOf(world), nil, "the folder after the end")
	expect(#world.game.Workspace:GetDescendants(), before, "what is in the world after the end")
	world:assertNoErrors()
end)

test("bodies that nobody needs any more go", function()
	local world, owner, _, sender, look = start()
	for id = 1, 200 do
		sender.Put(id, { X = (id % 20 - 10) * 4, Z = -(id // 20) * 4, Look = look })
	end
	sender.Start(owner)
	sender.Run(3)
	local ids = {}
	for id = 6, 200 do
		table.insert(ids, id)
	end
	sender.Gone(ids)
	sender.Run(60, nil, nil, 10)
	expect(#drawn(world), 5, "how many are drawn")
	local left = #folderOf(world):GetChildren()
	assert(left < 45, `{left} bodies are still there after a minute`)
	world:assertNoErrors()
end)

test("looks that come and go for hours leave nothing behind", function()
	local world, owner, _, sender = start()
	sender.Start(owner)
	sender.Run(0.5)
	local sizes = {}
	for turn = 1, 40 do
		local index, _, model = sender.Look(owner, { Tag = `Look {turn}` })
		for id = 1, 4 do
			sender.Put(turn * 4 + id, { X = id * 5, Z = -12, Look = index })
		end
		sender.Run(1.5)
		expect(countKinds(world).full, 4, "how many are full")
		sender.Gone({ turn * 4 + 1, turn * 4 + 2, turn * 4 + 3, turn * 4 + 4 })
		model:Destroy()
		sender.Run(1.5)
		expect(#drawn(world), 0, "how many are left")
		sizes[turn] = #folderOf(world):GetChildren()
	end
	assert(
		sizes[40] <= sizes[5] + 2,
		`after 40 looks there are {sizes[40]} bodies, after 5 there were {sizes[5]}`
	)
	world:assertNoErrors()
end)

test("names say nothing when Keystone hides", function()
	local world, owner, _, sender, look = start({ hidden = true }, { Tag = "Olga's bot" })
	for id = 1, 60 do
		sender.Put(id, { X = (id % 10 - 5) * 4, Z = -(id // 10) * 5, Look = look })
	end
	sender.Start(owner)
	sender.Run(2)
	local folder = folderOf(world)
	assert(folder, "the folder isn't there")
	local checked = 0
	local all = folder:GetDescendants()
	table.insert(all, folder)
	for _, instance in all do
		checked += 1
		local name = string.lower(instance.Name)
		for _, word in { "keystone", "horde", "bot", "speck", "figure", "clone", "fake" } do
			assert(
				not string.find(name, word, 1, true) or name == "bottomattachment",
				`something is called {instance.Name}`
			)
		end
		for attribute in instance:GetAttributes() do
			assert(
				not string.find(string.lower(attribute), "bot", 1, true),
				`an attribute is called {attribute}`
			)
		end
	end
	assert(checked > 500, `only {checked} instances were there`)
	world:assertNoErrors()
end)

test("a few bots are all full, stand out of step and have their tags", function()
	local world, owner, _, sender, look = start(nil, { Tag = "Olga's bot" })
	for id = 1, 15 do
		sender.Put(id, { X = (id - 8) * 6, Z = -30, Look = look })
	end
	sender.Start(owner)
	local worst = 0
	sender.Run(1, nil, function(now)
		local counts = countKinds(world)
		worst = math.max(worst, counts.speck + counts.figure)
	end)
	expect(countKinds(world).full, 15, "how many are full")
	expect(worst, 0, "how many were simpler at first")
	for _, one in drawn(world) do
		local tag = one.Model.Head:FindFirstChildWhichIsA("TextLabel", true)
		expect(tag and tag.Text, "Olga's bot", "its tag")
		expect(
			one.Model.Head:FindFirstChildOfClass("BillboardGui").MaxDistance,
			70,
			"from how far that can be read"
		)
		expect(
			one.Model:FindFirstChildOfClass("Humanoid").DisplayDistanceType.Name,
			"None",
			"how its own name is shown"
		)
		expect(
			one.Model:FindFirstChildOfClass("Humanoid").EvaluateStateMachine,
			false,
			"whether it has a mind of its own"
		)
	end
	-- In a crowd they would be over each other.
	for id = 16, 90 do
		sender.Put(id, { X = (id % 15 - 8) * 6, Z = -30 - id // 15 * 5, Look = look })
	end
	sender.Run(2)
	local read = 0
	for _, one in drawn(world) do
		local tag = one.Model.Head:FindFirstChildOfClass("BillboardGui")
		if tag then
			read += 1
			expect(tag.MaxDistance, 25, "from how far a tag can be read in a crowd")
		end
	end
	expect(read, 30, "how many have a tag")
	world:assertNoErrors()
end)

test("nothing of a bot can be touched, hit or found", function()
	local world, owner, _, sender, look = start()
	for id = 1, 60 do
		sender.Put(id, { X = (id % 10 - 5) * 4, Z = -(id // 10) * 5, Look = look })
	end
	sender.Start(owner)
	sender.Run(2)
	for _, part in folderOf(world):GetDescendants() do
		if part:IsA("BasePart") then
			assert(
				not part.CanCollide and not part.CanTouch and not part.CanQuery,
				`{part:GetFullName()} is in the way`
			)
		elseif part:IsA("LuaSourceContainer") then
			error(`there is a script: {part:GetFullName()}`)
		end
	end
	world:assertNoErrors()
end)

Harness.finish()
