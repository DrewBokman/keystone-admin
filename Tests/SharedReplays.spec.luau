--[[
	Replays that go from one server to another: how exactly they arrive, what happens to damaged and missing ones, who may
	see them, how much memory they take, and asking another server for one.
]]
local Harness = require("./Harness")
local Servers = require("./Fixtures/Servers")
local Walk = require("./ReplayWalk")

local Vector3, CFrame, Enum = Harness.types.Vector3, Harness.types.CFrame, Harness.types.Enum
local test = Harness.test

local OWNER, ADMIN, SECOND, HELPER, BOB, CLEO = 1, 7, 8, 4, 30, 101

local start, succeed, refuse = Servers.start, Servers.succeed, Servers.refuse
local list, report, clean = Servers.list, Servers.report, Servers.clean

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- Lets somebody walk in one server while time passes in all of them.
local function walk(all, server, player, from)
	return Walk.new(server.world, player, from, function()
		for _, one in all.servers do
			if not one.world.isClosed then
				one.world:step(1 / 60)
			end
		end
	end)
end

--- The last replay that somebody's device was told to play.
local function lastSent(server, player)
	local traffic = server.world.traffic
	for index = #traffic, 1, -1 do
		local entry = traffic[index]
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			local payload = entry.arguments[2]
			local params = payload.Params or payload
			if params.Main then
				return params
			end
		end
	end
	return nil
end

--- What is in shared memory: how many of each kind, and of what size.
local function count(server, name)
	local amount, size = 0, 0
	for key, entry in server.world.memory[name] or {} do
		amount += 1
		size += #key + (if type(entry.value) == "string" then #entry.value else 0)
	end
	return amount, size
end

local function replaysOf(all, server, viewer, userId)
	return Servers.send(all, server, viewer, "query", {
		Name = "acperson",
		Params = { UserId = userId, Follow = false },
	}).Data.Replays or {}
end

local function modules(world)
	local replay = world.root.proxy.Features.Replays.Server.Replay
	return world:require(replay.Pack),
		world:require(world.root.proxy.Features.Replays.Shared.ReplayFormat),
		world:require(replay.Archive)
end

--- A replay as Pack takes it, of so many people for so many seconds, who walk, jump, ride and teleport.
local function make(Format, others, seconds)
	local random = Harness.types.Random.new(5)
	local function person(id)
		local samples = buffer.create(seconds * 20 * Format.SIZE)
		local position, heading =
			Vector3.new(random:NextNumber(-3000, 3000), 5, random:NextNumber(-3000, 3000)), 0
		local at = 0
		for index = 0, seconds * 20 - 1 do
			heading += random:NextNumber(-0.2, 0.2)
			local speed = Vector3.new(math.sin(heading), 0, math.cos(heading)) * 16
			position += speed * 0.05 + Vector3.new(0, math.sin(index / 5) * 0.3, 0)
			if index % 97 == 96 then
				position += Vector3.new(300, 40, -120)
			end
			local offset = index * Format.SIZE
			buffer.writeu32(samples, offset, at)
			at += random:NextInteger(48, 53)
			buffer.writef32(samples, offset + 4, position.X)
			buffer.writef32(samples, offset + 8, position.Y)
			buffer.writef32(samples, offset + 12, position.Z)
			for slot = 0, 2 do
				buffer.writei16(samples, offset + 16 + slot * 2, math.round(math.sin(heading + slot) * 31415))
				buffer.writei16(
					samples,
					offset + 22 + slot * 2,
					random:NextInteger(-32767, 32767) // (slot * 90 + 1)
				)
			end
			buffer.writeu8(samples, offset + 28, index // 30 % 8)
			buffer.writeu8(samples, offset + 29, index % 16)
			buffer.writeu16(samples, offset + 30, 60 + index % 5)
			buffer.writeu16(samples, offset + 32, if index > 200 then 1 else 0)
		end
		return {
			UserId = id,
			Name = `User{id}`,
			DisplayName = `Jörg "{id}"`,
			Level = id % 5,
			WasHidden = id % 2 == 0,
			Body = {
				Head = Vector3.new(1.2, 1.2, 1.2),
				Torso = Vector3.new(2, 2, 1),
				Arm = Vector3.new(1, 2, 1),
				Leg = Vector3.new(1, 2, 1),
				Hip = 3,
			},
			Samples = samples,
			Count = seconds * 20,
			Seats = {
				["1"] = { Name = "Taxi", Size = Vector3.new(6, 4, 12), Offset = CFrame.new(1, -2, 0.5) },
			},
		}
	end
	local people = {}
	for index = 1, others do
		table.insert(people, person(100 + index))
	end
	return {
		At = Servers.START,
		Moment = 11.5,
		Length = seconds,
		Main = person(BOB),
		Others = people,
		Marks = {
			{
				At = 11.5,
				Kind = "check",
				Text = "Speed: 41 studs/s, 18 possible",
				Position = Vector3.new(1, 2, 3),
			},
			{ At = 13, Kind = "back", Text = "Put back" },
		},
	}
end

test("a packed replay comes out as it went in, to a hundredth of a stud", function()
	local all, here = start({}, { Bob = BOB })
	local world = here.world
	local Pack, Format = modules(world)
	local original = make(Format, 5, 16)
	local text, result, waited = world:await(function()
		local clock = world.game:GetService("Workspace")
		local from = clock:GetServerTimeNow()
		local text = Pack.Write(original, 60000)
		return text, Pack.Read(text), clock:GetServerTimeNow() - from
	end)
	assert(result, "it wasn't read")
	assert(waited >= 0.15, `it left time for others in between only for {waited} seconds`)
	expect(#result.Others, 5, "how many others there are")
	local most, turned = 0, 0
	for index = 0, 5 do
		local before = if index == 0 then original.Main else original.Others[index]
		local after = if index == 0 then result.Main else result.Others[index]
		expect(after.UserId, before.UserId, "who it is")
		expect(after.DisplayName, before.DisplayName, "their name")
		expect(after.Level, before.Level, "the level of their role")
		expect(after.WasHidden, before.WasHidden, "whether they were hidden")
		expect(after.Count, before.Count, "how many samples there are")
		expect(after.Seats["1"].Name, "Taxi", "what they sat on")
		for sample = 0, before.Count - 1 do
			local at = sample * Format.SIZE
			for _, slot in { 4, 8, 12 } do
				most = math.max(
					most,
					math.abs(
						buffer.readf32(before.Samples, at + slot) - buffer.readf32(after.Samples, at + slot)
					)
				)
			end
			for _, slot in { 16, 18, 20 } do
				turned = math.max(
					turned,
					math.abs(
						buffer.readi16(before.Samples, at + slot) - buffer.readi16(after.Samples, at + slot)
					)
				)
			end
			expect(buffer.readu32(after.Samples, at), buffer.readu32(before.Samples, at), "a time")
			expect(
				buffer.readstring(after.Samples, at + 22, 12),
				buffer.readstring(before.Samples, at + 22, 12),
				"the rest of a sample"
			)
		end
	end
	print(`        off by {most} studs and {turned / 10000} radians at most, {#text} characters`)
	assert(most <= 0.0042, `a place is off by {most} studs`)
	assert(turned <= 5, `a direction is off by {turned / 10000} radians`)
	expect(result.Marks[1].Text, original.Marks[1].Text, "what was found")
	expect(result.Marks[1].Position, original.Marks[1].Position, "where")
	expect(result.Marks[2].Position, nil, "where, when nobody said")
	clean(all)
end)

test("one that is too large loses those who were far away first, and never who it is about", function()
	local all, here = start({}, { Bob = BOB })
	local world = here.world
	local Pack, Format = modules(world)
	local results = world:await(function()
		local original = make(Format, 8, 16)
		local alone = Pack.Write({
			At = original.At,
			Moment = 1,
			Length = 16,
			Main = original.Main,
			Others = {},
			Marks = original.Marks,
		}, 60000)
		local small, kept = Pack.Write(original, #alone * 3)
		local replay = Pack.Read(small)
		local none = Pack.Write(original, 100)
		return { size = #alone, small = small, kept = kept, replay = replay, isNone = none == nil }
	end)
	assert(#results.small <= results.size * 3, "it is larger than allowed")
	assert(results.kept >= 1 and results.kept < 8, `{results.kept} others are on it`)
	expect(#results.replay.Others, results.kept, "how many others are on it")
	expect(results.replay.Main.UserId, BOB, "whom it is about")
	expect(#results.replay.Marks, 2, "how many marks there are")
	expect(results.replay.Others[1].UserId, 101, "the one who was nearest")
	assert(results.isNone, "something was made of nothing")
	clean(all)
end)

test("damaged and made-up replays are refused", function()
	local all, here = start({}, { Bob = BOB })
	local world = here.world
	local Pack, Format = modules(world)
	local encoding = world.game:GetService("EncodingService")
	local http = world.game:GetService("HttpService")
	local zstd = Enum.CompressionAlgorithm.Zstd
	local function seal(all)
		return buffer.tostring(encoding:Base64Encode(encoding:CompressBuffer(all, zstd, 1)))
	end
	local function withHeader(change)
		local person = {
			UserId = 30,
			Name = "Bob",
			DisplayName = "Bob",
			Level = 0,
			WasHidden = false,
			Count = 1,
			Seats = {},
			Body = { Head = { 1, 1, 1 }, Torso = { 1, 1, 1 }, Arm = { 1, 1, 1 }, Leg = { 1, 1, 1 }, Hip = 3 },
		}
		local header = { Version = 1, At = 5, Moment = 1, Length = 5, Marks = {}, People = { person } }
		change(header, person)
		local text = http:JSONEncode(header)
		local whole = buffer.create(4 + #text + 14)
		buffer.writeu32(whole, 0, #text)
		buffer.writestring(whole, 4, text)
		return seal(whole)
	end
	local outcomes = {}
	world:await(function()
		local good = Pack.Write(make(Format, 1, 5), 60000)
		assert(Pack.Read(good), "the good one was refused")
		assert(Pack.Read(withHeader(function() end)), "the smallest one was refused")
		local cases = {
			{ "nothing", "" },
			{ "no base64", "!!!! not at all" },
			{ "half of it", string.sub(good, 1, #good // 8 * 4) },
			{
				"a few letters in the middle",
				string.sub(good, 1, 400) .. "AAAAAAAA" .. string.sub(good, 409),
			},
			{ "a bomb", seal(buffer.create(5000000)) },
			{ "no samples", withHeader(function(_, person)
				person.Count = 0
			end) },
			{ "too many samples", withHeader(function(_, person)
				person.Count = 1e6
			end) },
			{ "half a sample", withHeader(function(_, person)
				person.Count = 0.5
			end) },
			{ "samples that aren't there", withHeader(function(_, person)
				person.Count = 40
			end) },
			{ "a name as a table", withHeader(function(_, person)
				person.Name = {}
			end) },
			{
				"a long name",
				withHeader(function(_, person)
					person.DisplayName = string.rep("a", 5000)
				end),
			},
			{ "a huge body", withHeader(function(_, person)
				person.Body.Torso = { 1e9, 1, 1 }
			end) },
			{ "a body without legs", withHeader(function(_, person)
				person.Body.Leg = nil
			end) },
			{ "nobody", withHeader(function(header)
				header.People = {}
			end) },
			{
				"people by name",
				withHeader(function(header)
					header.People = { x = header.People[1] }
				end),
			},
			{ "another version", withHeader(function(header)
				header.Version = 2
			end) },
			{ "an endless one", withHeader(function(header)
				header.Length = 1e12
			end) },
		}
		for _, case in cases do
			outcomes[case[1]] = Pack.Read(case[2]) == nil
		end
	end)
	assert(next(outcomes), "nothing was tried")
	for name, isRefused in outcomes do
		assert(isRefused, `{name} was taken for a replay`)
	end
	clean(all)
end)

test("staff watch live what somebody does in another server", function()
	local all, here, there = start({}, { Bob = BOB, Cleo = CLEO }, { Adam = ADMIN, Helga = HELPER })
	here.people.Cleo.Character:PivotTo(CFrame.new(20, 3, 10))
	local bob = walk(all, here, here.people.Bob, Vector3.new(0, 3, 0))
	bob.go(8, 16, 90)
	bob.leap(Vector3.new(60, 0, 0))
	bob.go(1, 16, 90)
	local adam = there.people.Adam
	has(succeed(all, there, adam, "replay 30"), "who is in another server")
	local replay = lastSent(there, adam)
	expect(replay.Main.UserId, BOB, "whom it shows")
	expect(#replay.Others, 1, "how many others it shows")
	expect(replay.Elsewhere.IsSamePlace, true, "whether it is the same place")
	expect(replay.Elsewhere.Version, nil, "what is said about the version")
	expect(replay.Elsewhere.CanJoin, true, "whether going there can work")
	local own = replaysOf(all, there, adam, BOB)
	expect(#own, 1, "how many are in the list")
	expect(own[1].Elsewhere.IsRunning, true, "whether that server runs")
	expect(own[1].Why, "asked", "why there is one")
	refuse(all, there, there.people.Helga, "replay 30", "")
	-- Again from the list, and after the other server closed.
	here.world:close()
	all.run(50)
	own = replaysOf(all, there, adam, BOB)
	all.run(1)
	own = replaysOf(all, there, adam, BOB)
	expect(own[1].Elsewhere.IsRunning, false, "whether that server runs after it closed")
	succeed(all, there, adam, `rewatch {own[1].Id}`)
	succeed(all, there, adam, "replay 30")
	clean(all)
end)

test("one from another place says so, and one from an older version too", function()
	local options = { { placeId = 2000002 }, { placeVersion = 4 }, { placeVersion = 3 } }
	local all, other, here, older = start(options, { Bob = BOB }, { Adam = ADMIN }, { Cleo = CLEO })
	all.run(6)
	local adam = here.people.Adam
	succeed(all, here, adam, "replay 30")
	local replay = lastSent(here, adam)
	expect(replay.Elsewhere.IsSamePlace, false, "whether it is the same place")
	expect(replay.Elsewhere.Place, "Crossroads", "the place")
	expect(replaysOf(all, here, adam, BOB)[1].Elsewhere.Place, "Crossroads", "the place in the list")
	succeed(all, here, adam, "replay 101")
	replay = lastSent(here, adam)
	expect(replay.Elsewhere.IsSamePlace, true, "whether it is the same place")
	expect(replay.Elsewhere.Version, "older", "what is said about the version")
	clean(all)
	assert(other and older)
end)

test("the replay of a report comes along with it", function()
	local all, here, there = start({}, { Cleo = CLEO, Bob = BOB }, { Adam = ADMIN })
	walk(all, here, here.people.Bob, Vector3.new(0, 3, 0)).go(6, 16, 0)
	report(all, here, here.people.Cleo, here.people.Bob, "flying")
	all.run(20)
	local adam = there.people.Adam
	list(all, there, adam)
	all.run(2)
	local one = list(all, there, adam).Reports[1]
	expect(#one.Replays, 1, "how many replays come with it")
	expect(one.Replays[1].Why, "report", "why there is one")
	expect(one.Replays[1].Text, "When they were reported", "what it is about")
	succeed(all, there, adam, `rewatch {one.Replays[1].Id}`)
	expect(lastSent(there, adam).Main.UserId, BOB, "whom it shows")
	clean(all)
end)

test("a server that closes right after a report still sends its replay", function()
	local all, here, there = start({}, { Cleo = CLEO, Bob = BOB }, { Adam = ADMIN })
	walk(all, here, here.people.Bob, Vector3.new(0, 3, 0)).go(6, 16, 0)
	report(all, here, here.people.Cleo, here.people.Bob, "flying")
	all.run(5)
	here.world:close()
	all.run(8)
	list(all, there, there.people.Adam)
	all.run(3)
	local one = list(all, there, there.people.Adam).Reports[1]
	expect(one.Elsewhere.State, "closed", "what became of the server")
	expect(#one.Replays, 1, "how many replays there are")
	succeed(all, there, there.people.Adam, `rewatch {one.Replays[1].Id}`)
	clean(all)
end)

test("nobody sees replays of somebody whose role isn't below theirs, here, there, or since", function()
	local all, here, there = start({}, { Bob = BOB, Sam = SECOND }, { Adam = ADMIN, Olga = OWNER })
	all.run(6)
	local adam, olga = there.people.Adam, there.people.Olga
	refuse(all, there, adam, "replay 8", "not below your role")
	assert(count(here, "map:KeystoneReplays") == 0, "something was sent for somebody who may not")
	succeed(all, there, olga, "replay 8")
	expect(#replaysOf(all, there, adam, SECOND), 0, "what the admin sees of the other one")
	refuse(all, there, adam, "replay 8", "")
	succeed(all, there, adam, "replay 30")
	all.run(1)
	local id = replaysOf(all, there, adam, BOB)[1].Id
	-- Bob becomes an admin.
	succeed(all, there, olga, "setrole 30 admin")
	all.run(125)
	expect(#replaysOf(all, there, adam, BOB), 0, "what is in the list")
	refuse(all, there, adam, `rewatch {id}`, "no such replay")
	expect(#replaysOf(all, there, olga, BOB), 1, "what the owner has in the list")
	clean(all)
end)

test("invisible staff nearby aren't on it for those who may not find them", function()
	local all, here, there = start({}, { Bob = BOB, Olga = OWNER, Cleo = CLEO }, { Adam = ADMIN })
	succeed(all, here, here.people.Olga, "invisible me")
	for _, name in { "Bob", "Olga", "Cleo" } do
		here.people[name].Character:PivotTo(CFrame.new(10, 3, 10))
	end
	all.run(8)
	succeed(all, there, there.people.Adam, "replay 30")
	local replay = lastSent(there, there.people.Adam)
	expect(#replay.Others, 1, "how many others are on it")
	expect(replay.Others[1].UserId, CLEO, "who")
	assert(
		not Servers.wasTold(there, there.people.Adam, "Olga"),
		"the device was told of somebody whom they may not find"
	)
	clean(all)
end)

test("two who ask at the same time get the same one", function()
	local all, here, there = start({}, { Bob = BOB }, { Adam = ADMIN, Sam = SECOND })
	all.run(6)
	local world = there.world
	local first, second = {}, {}
	local remote = world.game.ReplicatedStorage.Keystone.Request
	world:startRemote(first, there.people.Adam, remote, "run", "replay 30")
	world:startRemote(second, there.people.Sam, remote, "run", "replay 30")
	all.run(5)
	for _, answers in { first, second } do
		assert(
			answers[1] and answers[1].Results[1].Ok,
			answers[1] and answers[1].Results[1].Message or "no answer"
		)
	end
	expect((count(here, "sorted:KeystoneReplayOrder")), 1, "how many were sent")
	clean(all)
end)

test("one server can't send more than a few", function()
	local all, here, there = start({}, { Bob = BOB, Cleo = CLEO }, { Adam = ADMIN })
	all.run(6)
	for _ = 1, 3 do
		succeed(all, there, there.people.Adam, "replay 30")
		all.run(4)
	end
	-- The newest is played instead, and they are told why.
	succeed(all, there, there.people.Adam, "replay 30")
	assert(Servers.wasTold(there, there.people.Adam, "sent several replays already"), "nobody said why")
	refuse(all, there, there.people.Adam, "replay 101", "Try again in a minute")
	all.run(62)
	succeed(all, there, there.people.Adam, "replay 101")
	clean(all)
	assert(here)
end)

test(
	"a piece that is missing, one that is damaged and one of somebody else are refused with a reason",
	function()
		local all, here, there = start({}, { Bob = BOB }, { Adam = ADMIN })
		all.run(6)
		local adam = there.people.Adam
		succeed(all, there, adam, "replay 30")
		local id = replaysOf(all, there, adam, BOB)[1].Id
		here.world:close()
		all.run(1)
		-- Another server reads it for the first time.
		local memory = there.world.memory
		local map = memory["map:KeystoneReplays"]
		local lists = memory["map:KeystoneReplayList"]
		local info = lists["30"].value[1]
		info.Key = "f" .. string.sub(info.Key, 2)
		all.run(50)
		replaysOf(all, there, adam, BOB)
		all.run(1)
		id = replaysOf(all, there, adam, BOB)[1].Id
		refuse(all, there, adam, `rewatch {id}`, "isn't kept any more")
		local key, entry = next(map)
		map[`{info.Key}/1`] = { value = "AAAA", expires = entry.expires }
		refuse(all, there, adam, `rewatch {id}`, "damaged")
		map[`{info.Key}/1`] = { value = entry.value, expires = entry.expires }
		succeed(all, there, adam, `rewatch {id}`)
		-- The same under the ID of somebody else.
		lists["55"] = { value = table.clone(lists["30"].value), expires = lists["30"].expires }
		lists["55"].value[1] = table.clone(info)
		lists["55"].value[1].Key = "e" .. string.sub(info.Key, 2)
		map[`e{string.sub(info.Key, 2)}/1`] = { value = entry.value, expires = entry.expires }
		replaysOf(all, there, adam, 55)
		all.run(1)
		refuse(all, there, adam, `rewatch {replaysOf(all, there, adam, 55)[1].Id}`, "damaged")
		-- And a list that somebody made up.
		lists["56"] = {
			value = {
				5,
				"x",
				{ Key = "a/b", At = 0 / 0 },
				table.clone(info),
				{ Key = {}, Level = math.huge },
			},
			expires = lists["30"].expires,
		}
		lists["56"].value[4].Level = 0 / 0
		replaysOf(all, there, adam, 56)
		all.run(1)
		expect(#replaysOf(all, there, adam, 56), 0, "what is taken of a made-up list")
		clean(all)
		assert(key)
	end
)

test("they are gone after the hours of the setting, and with ;eraseuser at once", function()
	local all, here, there = start({
		configure = function(config)
			config.AntiCheat.ReplayHours = 1
		end,
	}, { Bob = BOB, Cleo = CLEO }, { Adam = ADMIN, Olga = OWNER })
	here.people.Cleo.Character:PivotTo(here.people.Bob.Character:GetPivot())
	all.run(6)
	succeed(all, there, there.people.Adam, "replay 30")
	for name, entry in there.world.memory["map:KeystoneReplays"] do
		assert(entry.expires <= Servers.START + 3700, `{name} is kept until {entry.expires - Servers.START}`)
	end
	-- Cleo is only on it, and that counts too.
	succeed(all, there, there.people.Olga, "eraseuser 101")
	for _, name in { "map:KeystoneReplays", "map:KeystoneReplayList", "sorted:KeystoneReplayOrder" } do
		local left = 0
		for key, entry in there.world.memory[name] do
			left += if entry.value ~= nil and (type(entry.value) ~= "table" or next(entry.value))
				then 1
				else 0
			assert(key)
		end
		expect(left, 0, `what is left in {name}`)
	end
	expect(#replaysOf(all, there, there.people.Adam, BOB), 0, "what is in the list")
	clean(all)
end)

test("the list forgets each one with its recording, also when newer ones follow", function()
	local all, _, there = start({
		configure = function(config)
			config.AntiCheat.ReplayHours = 1
		end,
	}, { Bob = BOB }, { Adam = ADMIN })
	local function pass(seconds)
		for _, server in all.servers do
			server.world:step(seconds)
		end
		all.run(1)
	end
	all.run(6)
	succeed(all, there, there.people.Adam, "replay 30")
	pass(3000)
	all.run(6)
	succeed(all, there, there.people.Adam, "replay 30")
	expect(#replaysOf(all, there, there.people.Adam, BOB), 2, "how many are listed")
	pass(900)
	expect(#replaysOf(all, there, there.people.Adam, BOB), 1, "how many are listed when the first is gone")
	local _, _, archive = modules(there.world)
	there.world:await(archive.Load, BOB, true)
	expect(#archive.Get(BOB), 1, "how many the shared list has")
	assert(there.world:await(archive.Fetch, archive.Get(BOB)[1]), "it leads to one that is gone")
	-- Nobody asks the shared memory again, and what is known runs out all the same.
	pass(3000)
	expect(#archive.Get(BOB), 0, "how many are known after their time")
	clean(all)
end)

test("when it is full the oldest make room, and those of reports last", function()
	local all, here = start({}, { Bob = BOB })
	local world = here.world
	local _, Format, Archive = modules(world)
	local function share(userId, why, age)
		local isSent = nil
		local about = { At = world:await(os.time) - age, Why = why, Text = "x", Findings = 1, Level = 0 }
		local replay = make(Format, 3, 16)
		for _ = 1, 130 do
			local key = Archive.Share(userId, about, replay, why ~= "found", function(result)
				isSent = result
			end)
			all.run(1)
			if key then
				break
			end
		end
		all.run(3)
		return isSent
	end
	assert(share(1001, "report", 60), "the first wasn't sent")
	assert(share(1002, "found", 60), "the second wasn't sent")
	local sent, limit = 2, 0.4 * (64 * 1024 + 1.2 * 1024)
	for index = 3, 12 do
		if share(1000 + index, "asked", 0) then
			sent += 1
		end
	end
	local _, size = count(here, "map:KeystoneReplays")
	print(
		`        {sent} were sent, {(count(here, "map:KeystoneReplays"))} are kept with {size} of {limit} bytes`
	)
	expect(sent, 12, "how many were sent")
	assert(size <= limit, `they take {size} bytes`)
	local lists = world.memory["map:KeystoneReplayList"]
	assert(lists["1001"] and #lists["1001"].value == 1, "the one of a report had to go")
	assert(not lists["1003"] or #lists["1003"].value == 0, "the oldest is still there")
	-- What was only found doesn't push out others that are fresh.
	expect(share(1020, "found", 0), false, "whether one was sent into the full memory")
	clean(all)
end)

test("without the setting nothing is sent, and without memory nothing breaks", function()
	local all, here, there = start({
		configure = function(config)
			config.AntiCheat.ReplayHours = 0
		end,
	}, { Bob = BOB, Cleo = CLEO }, { Adam = ADMIN })
	all.run(6)
	refuse(all, there, there.people.Adam, "replay 30", "isn't here")
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(15)
	expect((count(here, "map:KeystoneReplays")), 0, "how many were sent")
	clean(all)
end)

for _, device in { "desktop", "touch", "sideways" } do
	test(`one of another place plays on a plain ground and leaves nothing behind, {device}`, function()
		local all, other, here = start({ { placeId = 2000002 }, {} }, { Bob = BOB }, { Adam = ADMIN })
		local sizes =
			{ touch = Harness.types.Vector2.new(390, 844), sideways = Harness.types.Vector2.new(844, 390) }
		local client = here.world:bootClient(here.people.Adam, {
			platform = if device == "desktop" then nil else "touch",
			viewport = sizes[device],
		})
		local workspace = here.world.game.Workspace
		local function count()
			return client:run(function()
				return #workspace:GetDescendants(), #client:gui():GetDescendants()
			end)
		end
		local bob = walk(all, other, other.people.Bob, Vector3.new(500, 80, 20))
		bob.go(12, 16, 90)
		bob.jump(16, 90)
		bob.go(5, 16, 90)
		succeed(all, here, here.people.Adam, "replay 30")
		all.run(1)
		succeed(all, here, here.people.Adam, "unreplay")
		all.run(8)
		local parts, labels = count()

		local id = replaysOf(all, here, here.people.Adam, BOB)[1].Id
		succeed(all, here, here.people.Adam, `rewatch {id}`)
		all.run(3)
		client:run(function()
			local folder = assert(workspace:FindFirstChild("KeystoneReplay"), "there is no ghost")
			local floor = assert(folder:FindFirstChild("Floor"), "there is no ground")
			assert(floor.Anchored and not floor.CanCollide and not floor.CanQuery and not floor.CanTouch)
			local eye = workspace.CurrentCamera.CameraSubject.Position
			local above = eye.Y - (floor.Position.Y + floor.Size.Y / 2)
			assert(above > 1 and above < 8, `the ghost is {above} studs above the ground`)
			assert(
				math.abs(eye.X - floor.Position.X) <= 30 and math.abs(eye.Z - floor.Position.Z) <= 30,
				"the ground isn't under the ghost"
			)
			assert(eye.X > 20000, "it plays inside of this map")
		end)
		local texts = {}
		for _, one in client:gui():GetDescendants() do
			if one:IsA("TextLabel") and one:FindFirstAncestor("KeystoneReplay") and client:isVisible(one) then
				table.insert(texts, one.Text)
			end
		end
		local shown = table.concat(texts, "\n")
		has(shown, "Recorded in Crossroads. That map isn't here")
		has(shown, "Height ")
		has(shown, "Join")
		succeed(all, here, here.people.Adam, "unreplay")
		all.run(8)
		local partsAfter, labelsAfter = count()
		expect(partsAfter, parts, "how much is in the world")
		expect(labelsAfter, labels, "how much is on the screen")
		clean(all)
	end)
end

test("a replay goes on while others look at somebody else, and ends when a role changes", function()
	local all, here, there = start({}, { Bob = BOB, Cleo = CLEO }, { Adam = ADMIN, Olga = OWNER })
	all.run(6)
	local adam = there.people.Adam
	succeed(all, there, adam, "replay 30")
	local Watching = there.world:require(there.world.root.proxy.Features.Watch.Server.Watching)
	all.run(130)
	-- Whose role was looked up long ago has to stay known, also when another one is looked up now.
	replaysOf(all, there, adam, CLEO)
	all.run(6)
	assert(Watching.Find(adam, "Replay"), "the replay ended in the middle")
	expect(#replaysOf(all, there, adam, BOB), 1, "what is in the list")
	succeed(all, there, there.people.Olga, "setrole 30 admin")
	all.run(130)
	assert(not Watching.Find(adam, "Replay"), "the replay of somebody with the same role goes on")
	clean(all)
end)

test("what is written can always be read, however long the names in it are", function()
	local world = start({}, { Bob = BOB }).servers[1].world
	local Pack, Format = modules(world)
	local replay = make(Format, 8, 3)
	for _, person in replay.Others do
		for index = 1, 24 do
			person.Seats[tostring(index)] = {
				Name = string.rep("Bus", 60),
				Size = Vector3.new(6, 4, 12),
				Offset = CFrame.new(1, -2, 0.5),
			}
		end
	end
	world:await(function()
		local text, others = Pack.Write(replay, 20000)
		assert(text, "it couldn't be written")
		local read = Pack.Read(text)
		assert(read, "it was written and can't be read")
		expect(#read.Others, others, "how many others are on it")
	end)
end)

Harness.finish()
