--[[
	Reports that call staff of other servers: when others are called, who is told, joining, arriving and going back, one
	at a time, and what happens when servers, messages or Roblox's memory fail. Several servers run side by side and share
	messages and memory, with the limits of Roblox.
]]
local Harness = require("./Harness")
local Servers = require("./Fixtures/Servers")
local SettingsServer = require("./SettingsServer")

local Enum = Harness.types.Enum
local test = Harness.test

local OWNER, ADMIN, SECOND, HELPER, BOB = 1, 7, 8, 4, 30
local START = Servers.START

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

local start = Servers.start
local send = Servers.send
local run = Servers.run
local succeed = Servers.succeed
local refuse = Servers.refuse
local report = Servers.report
local list = Servers.list
local flatten = Servers.flatten
local wasTold = Servers.wasTold
local arrive = Servers.arrive
local clean = Servers.clean

--- What is on the list that all servers share.
local function board(server)
	local entry = (server.world.memory["map:KeystoneCalls"] or {}).board
	return if entry then entry.value else { Entries = {}, More = {} }
end

test("a report where no staff is reaches staff in another server, who join, handle it and go back", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN, Dan = 102 })
	local answer = report(all, here, here.people.Cleo, here.people.Bob, "flying over the map")
	has(answer.Message, "also to those in other servers")
	all.run(6)
	local adam = there.people.Adam
	assert(
		wasTold(there, adam, "Bob was reported in another server"),
		"staff in the other server weren't told"
	)
	assert(wasTold(there, adam, "2 players there"), "how many players are there wasn't said")
	assert(not wasTold(there, there.people.Dan, "Bob"), "a player in the other server was told")
	assert(not wasTold(here, here.people.Bob, "report"), "whom it is about was told")

	local one = list(all, there, adam).Reports[1]
	expect(one.Name, "Bob", "whom it is about")
	expect(one.Reasons[1].Text, "flying over the map", "what was said")
	expect(one.IsHere, false, "whether they are here")
	expect(one.Elsewhere.CanJoin, true, "whether it can be joined")
	expect(one.Elsewhere.Players, 2, "how many are there")

	has(succeed(all, there, adam, `joinreport {one.Id}`), "Taking you to the server of Bob")
	local teleport = there.world.teleports[1]
	expect(teleport.instanceId, here.world.game.JobId, "the server that they are sent to")
	expect(teleport.placeId, here.world.game.PlaceId, "the place")
	expect(teleport.data, nil, "what the device gets along")
	all.run(2)
	local arrived = arrive(here, "Adam", ADMIN)
	local from = #here.world.traffic
	all.run(6)
	assert(
		wasTold(here, arrived, "You are here for the report about Bob"),
		"nobody told them that they arrived"
	)
	assert(wasTold(here, arrived, "You are invisible", from), "they weren't told that they are invisible")
	expect(arrived.Character.Head.Transparency, 1, "how much their head can be seen through")
	local own = list(all, here, arrived)
	expect(own.Back, true, "whether they can go back")
	expect(own.Reports[1].Claim.IsMe, true, "whether it is theirs")
	succeed(all, here, arrived, `closereport {own.Reports[1].Id} handled`)
	all.run(4)
	expect(#board(here).Entries, 1, "entries that are left")
	expect(board(here).Entries[1].Closed.Outcome, "handled", "what came of it")
	has(succeed(all, here, arrived, "lastserver"), "Taking you back")
	expect(here.world.teleports[1].instanceId, there.world.game.JobId, "the server that they go back to")
	clean(all)
end)

test("staff in the same server have the first go, and others are told when they don't take it", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB, Helga = HELPER }, { Adam = ADMIN })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(60)
	expect(#board(here).Entries, 0, "reports that call others after a minute")
	assert(not wasTold(there, there.people.Adam, "Bob"), "others were told too early")
	all.run(40)
	assert(wasTold(there, there.people.Adam, "Bob was reported in another server"), "others were never told")
	-- One that somebody takes in time stays here.
	report(all, here, here.people.Bob, here.people.Cleo)
	succeed(all, here, here.people.Helga, `takereport {list(all, here, here.people.Helga).Reports[1].Id}`)
	all.run(100)
	assert(not wasTold(there, there.people.Adam, "Cleo was reported"), "one that somebody has called others")
	-- Until they leave it to others.
	here.world:removePlayer(here.people.Helga)
	all.run(12)
	assert(wasTold(there, there.people.Adam, "Cleo was reported"), "nobody has it now, and nobody was told")
	clean(all)
end)

test("only staff above the reported player are told, by the roles of their own server", function()
	local all, here, low, high, same = start(
		{},
		{ Cleo = 101, Adam = ADMIN },
		{ Helga = HELPER },
		{ Olga = OWNER },
		{ Second = SECOND }
	)
	report(all, here, here.people.Cleo, here.people.Adam)
	all.run(8)
	expect(#board(here).Entries, 1, "entries, since the reported admin can't look into it")
	assert(wasTold(high, high.people.Olga, "Adam was reported"), "the owner wasn't told")
	assert(not wasTold(low, low.people.Helga, "Adam"), "a helper learned of a report about an admin")
	assert(not wasTold(same, same.people.Second, "Adam"), "another admin learned of a report about an admin")
	expect(#list(all, low, low.people.Helga).Reports, 0, "what a helper sees")
	assert(not wasTold(here, here.people.Adam, "Adam was reported"), "they learned of it themselves")
	expect(#list(all, here, here.people.Adam).Reports, 0, "what they see themselves")
	-- Not in another server either.
	here.world:removePlayer(here.people.Adam)
	local again = arrive(same, "Adam", ADMIN)
	all.run(8)
	expect(#list(all, same, again).Reports, 0, "what they see in another server")
	assert(not wasTold(same, again, "report about"), "they learned of it in another server")
	clean(all)
end)

test("two who want the same report don't both arrive, and one who doesn't arrive loses it", function()
	local all, here, first, second = start(
		{},
		{ Cleo = 101, Bob = BOB },
		{ Adam = ADMIN },
		{ Second = SECOND }
	)
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(6)
	local one = list(all, first, first.people.Adam).Reports[1].Id
	local other = list(all, second, second.people.Second).Reports[1].Id
	-- Both at the very same moment.
	local answers = {}
	for _, entry in { { first, first.people.Adam, one }, { second, second.people.Second, other } } do
		local world = entry[1].world
		world:startRemote(
			answers,
			entry[2],
			world.game.ReplicatedStorage.Keystone.Request,
			"run",
			`joinreport {entry[3]}`
		)
	end
	all.run(8)
	expect(#answers, 2, "answers")
	local won = 0
	for _, answer in answers do
		if answer.Results[1].Ok then
			won += 1
		else
			has(answer.Results[1].Message, "on their way there already")
		end
	end
	expect(won, 1, "how many of them go")
	expect(#first.world.teleports + #second.world.teleports, 1, "teleports")
	-- Whoever goes never arrives. The other one can go a minute later.
	local loser = if #first.world.teleports == 0 then first else second
	local player, id = loser.people.Adam or loser.people.Second, if loser == first then one else other
	all.run(20)
	refuse(all, loser, player, `joinreport {id}`, "on their way there already")
	all.run(50)
	succeed(all, loser, player, `joinreport {id}`)
	clean(all)
end)

test("what is dealt with in one server is gone in all, and notices with it", function()
	local all, here, first, second = start(
		{},
		{ Cleo = 101, Bob = BOB },
		{ Adam = ADMIN },
		{ Second = SECOND }
	)
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(6)
	local id = list(all, first, first.people.Adam).Reports[1].Id
	local theirs = list(all, second, second.people.Second).Reports[1].Id
	local from = #second.world.traffic
	succeed(all, first, first.people.Adam, `closereport {id} nothing`)
	all.run(8)
	expect(#list(all, second, second.people.Second).Reports, 0, "reports in the other server")
	assert(wasTold(second, second.people.Second, "Settled", from), "the notice stays")
	assert(
		wasTold(second, second.people.Second, tostring(theirs), from),
		"the number of the notice is missing"
	)
	local mine = list(all, first, first.people.Adam).Reports[1]
	expect(mine.Closed.Name, "Adam", "who closed it, for themselves")
	-- Thanking whoever sent it would say that staff are online somewhere.
	assert(
		not wasTold(here, here.people.Cleo, "Staff looked into"),
		"the reporter learned of staff elsewhere"
	)
	-- A mistake can be taken back, for everyone.
	succeed(all, first, first.people.Adam, `reopenreport {id}`)
	all.run(8)
	expect(#list(all, second, second.people.Second).Reports, 1, "reports after it was opened again")
	clean(all)
end)

test("the reported player leaves, or goes on to another server", function()
	local all, here, there, third = start(
		{ [3] = { placeId = 2000002 } },
		{ Cleo = 101, Bob = BOB },
		{ Adam = ADMIN },
		{ Eve = 103 }
	)
	local adam = there.people.Adam
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(6)
	here.world:removePlayer(here.people.Bob)
	all.run(10)
	local one = list(all, there, adam).Reports[1]
	expect(one.Elsewhere.State, "left", "the note that they left")
	refuse(all, there, adam, `joinreport {one.Id}`, "Bob has left that server, and isn't in another one")
	expect(#there.world.teleports, 0, "teleports")
	all.run(8)
	expect(board(here).Entries[1].Claim, nil, "who has it after that")
	-- They are in another place of the game now.
	arrive(third, "Bob", BOB)
	all.run(2)
	succeed(all, there, adam, `joinreport {one.Id}`)
	expect(there.world.teleports[1].instanceId, third.world.game.JobId, "the server that they are sent to")
	expect(there.world.teleports[1].placeId, 2000002, "the place that they are sent to")
	all.run(2)
	local arrived = arrive(third, "Adam", ADMIN)
	all.run(8)
	assert(wasTold(third, arrived, "You are here for the report about Bob"), "they weren't expected there")
	expect(list(all, third, arrived).Reports[1].IsHere, true, "whether Bob is there")
	clean(all)
end)

test("whoever was reported comes to the server of staff by themselves", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN, Dan = 102 })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(6)
	here.world:removePlayer(here.people.Bob)
	local bob = arrive(there, "Bob", BOB)
	all.run(8)
	local data = list(all, there, there.people.Adam)
	expect(#data.Reports, 1, "reports")
	expect(data.Reports[1].IsHere, true, "whether they are here")
	refuse(all, there, there.people.Adam, `joinreport {data.Reports[1].Id}`, "is in this server")
	-- Reported here as well, it stays one report.
	report(all, there, there.people.Dan, bob, "Being mean to others")
	all.run(8)
	data = list(all, there, there.people.Adam)
	expect(#data.Reports, 1, "reports after another one")
	expect(data.Reports[1].Count, 2, "how many said it")
	expect(data.Reports[1].Elsewhere, nil, "where it is from now")
	expect(#board(here).Entries, 1, "entries that everybody sees")
	clean(all)
end)

test("the server closes, and what nobody looked into waits for staff", function()
	local all, here, later = start({}, { Cleo = 101, Bob = BOB }, { Dan = 102 })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(5)
	here.world:close()
	all.run(3600)
	local adam = arrive(later, "Adam", ADMIN)
	all.run(8)
	assert(wasTold(later, adam, "One open report"), "staff weren't told of what waited")
	local one = list(all, later, adam).Reports[1]
	expect(one.Elsewhere.State, "closed", "the note that the server is gone")
	refuse(all, later, adam, `joinreport {one.Id}`, "That server has closed")
	-- Not for good.
	all.run(1)
	for _, entry in board(later).Entries do
		entry.Until -= 12 * 3600
	end
	all.run(150)
	expect(#list(all, later, adam).Reports, 0, "reports after 12 hours")
	clean(all)
end)

test("servers that are full, private or reserved, and teleports that fail", function()
	local all, full, private, reserved, there = start({
		{ maxPlayers = 2 },
		{ privateServerId = "vip-1", privateServerOwnerId = 55 },
		{ privateServerId = "res-1" },
	}, { Cleo = 101, Bob = BOB }, { Dan = 102, Eve = 103 }, { Finn = 104, Gus = 105 }, { Adam = ADMIN })
	local adam = there.people.Adam
	report(all, full, full.people.Cleo, full.people.Bob)
	report(all, private, private.people.Dan, private.people.Eve)
	report(all, reserved, reserved.people.Finn, reserved.people.Gus)
	all.run(8)
	local ids = {}
	for _, one in list(all, there, adam).Reports do
		ids[one.Name] = one
	end
	refuse(all, there, adam, `joinreport {ids.Bob.Id}`, "That server is full, with 2 of 2 players")
	expect(ids.Gus.Elsewhere.CanJoin, false, "whether a reserved server can be joined")
	all.run(3)
	refuse(all, there, adam, `joinreport {ids.Gus.Id}`, "a reserved server")
	-- Roblox decides about private ones, and says no.
	there.world.failTeleports = Enum.TeleportResult.Unauthorized
	all.run(3)
	local from = #there.world.traffic
	succeed(all, there, adam, `joinreport {ids.Eve.Id}`)
	expect(there.world.teleports[1].vipServerId, "vip-1", "the private server")
	expect(there.world.teleports[1].instanceId, "", "the instance, which must not be given as well")
	all.run(2)
	assert(wasTold(there, adam, "you are not allowed to join it", from), "the failure wasn't told")
	all.run(6)
	for _, entry in board(there).Entries do
		expect(entry.Claim, nil, `who has the report about {entry.Name}`)
	end
	clean(all)
end)

test("staff who are in the middle of something are asked first", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN, Dan = 102, Eve = 103 })
	local adam = there.people.Adam
	report(all, here, here.people.Cleo, here.people.Bob)
	report(all, there, there.people.Dan, there.people.Eve)
	all.run(6)
	local ids = {}
	for _, one in list(all, there, adam).Reports do
		ids[one.Name] = one.Id
	end
	succeed(all, there, adam, `takereport {ids.Eve}`)
	refuse(all, there, adam, `joinreport {ids.Bob}`, "You are looking at the report about Eve")
	expect(#there.world.teleports, 0, "teleports")
	all.run(3)
	succeed(all, there, adam, `joinreport {ids.Bob} now`)
	expect(#there.world.teleports, 1, "teleports after they said so")
	all.run(10)
	-- The one here is free again, and nobody else is here, so it calls others now.
	local entries = {}
	for _, entry in board(here).Entries do
		entries[entry.Name] = entry
	end
	expect(entries.Eve and entries.Eve.Claim, nil, "who has the report that was left behind")
	assert(entries.Eve, "the report that was left behind calls nobody")
	expect(entries.Bob.Claim.UserId, ADMIN, "who has the other one")
	clean(all)
end)

test("without messages it takes longer, and without memory everything works in the one server", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN })
	-- Past the look that every server takes when it starts.
	all.run(15)
	there.world.loseMessages = true
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(10)
	assert(not wasTold(there, there.people.Adam, "Bob"), "the message wasn't lost")
	all.run(140)
	assert(wasTold(there, there.people.Adam, "Bob was reported"), "the look without a message found nothing")

	-- Now everything is down.
	for _, server in all.servers do
		server.world.failing.MemoryStore = true
		server.world.failing.MessagingService = true
	end
	local helga = arrive(here, "Helga", HELPER)
	all.run(8)
	local dan = arrive(here, "Dan", 102)
	all.run(2)
	local answer = report(all, here, dan, here.people.Cleo)
	assert(answer.Ok, answer.Message)
	has(answer.Message, "also to those in other servers")
	all.run(6)
	assert(wasTold(here, helga, "Cleo was reported"), "staff in the same server weren't told")
	local id = list(all, here, helga).Reports[1].Id
	succeed(all, here, helga, `takereport {id}`)
	succeed(all, here, helga, `closereport {id} handled`)
	refuse(
		all,
		there,
		there.people.Adam,
		`joinreport {list(all, there, there.people.Adam).Reports[1].Id}`,
		"can't be reached right now"
	)
	local rows = there.world
	arrive(there, "Olga", OWNER)
	all.run(2)
	succeed(all, there, there.people.Olga, "doctor")
	assert(wasTold({ world = rows }, there.people.Olga, "other servers"), "doctor said nothing")

	-- And back. What was closed meanwhile is closed for all.
	for _, server in all.servers do
		server.world.failing.MemoryStore = nil
		server.world.failing.MessagingService = nil
	end
	succeed(all, here, helga, `closereport {list(all, here, helga).Reports[1].Id} handled`)
	all.run(140)
	for _, one in list(all, there, there.people.Adam).Reports do
		error(`{one.Name} is still open for others`)
	end
	clean(all)
end)

test("what somebody sent in one server counts in the next", function()
	local all, here, there = start(
		{},
		{ Cleo = 101, Bob = BOB, Dan = 102, Eve = 103, Finn = 104 },
		{ Bob2 = 200, Gus = 201 }
	)
	for _, name in { "Bob", "Dan", "Eve" } do
		assert(report(all, here, here.people.Cleo, here.people[name]).Ok)
	end
	assert(not report(all, here, here.people.Cleo, here.people.Finn).Ok, "the fourth was sent")
	here.world:removePlayer(here.people.Cleo)
	all.run(1)
	local cleo = arrive(there, "Cleo", 101)
	all.run(1)
	local answer = report(all, there, cleo, there.people.Gus)
	assert(not answer.Ok, "joining another server started over")
	has(answer.Message, "You sent several reports already")
	-- Nor about somebody whom they reported there.
	here.world:removePlayer(here.people.Bob)
	local bob = arrive(there, "Bob", BOB)
	all.run(150)
	answer = report(all, there, cleo, bob)
	assert(not answer.Ok)
	has(answer.Message, "You already reported Bob")
	assert(report(all, there, cleo, there.people.Gus).Ok, "they got nothing back")
	clean(all)
end)

test("made-up requests of a device call nobody and lead nowhere", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN, Dan = 102 })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(6)
	local dan = there.people.Dan
	refuse(all, there, dan, "joinreport 1", "")
	refuse(all, there, dan, "lastserver", "")
	for id = 1, 8 do
		local ok = run(all, there, dan, `joinreport {id} now`)
		assert(not ok, "a player joined a report")
	end
	for _, payload in
		{
			"calls",
			{ UserId = 0 / 0, Reason = "Cheating or exploiting" },
			{ UserId = BOB, Reason = "Cheating or exploiting" },
			{ UserId = -1, Reason = "x", Elsewhere = { JobId = "x" }, JobId = "y" },
		}
	do
		local answer = send(all, there, dan, "report", payload)
		assert(not answer.Ok, "a made-up report was sent")
	end
	for _, kind in { "calls", "calls.look", "joinreport", "board" } do
		assert(send(all, there, dan, kind, { UserId = BOB }) == nil or not send(all, there, dan, kind, {}).Ok)
	end
	expect(#there.world.teleports, 0, "teleports")
	expect(#board(here).Entries, 1, "entries")
	refuse(all, there, there.people.Adam, "lastserver", "You didn't come here from another server")
	-- Teleport data says nothing: whoever nobody expects isn't let in on anything.
	here.people.Eve = here.world:addPlayer({
		Name = "Eve",
		UserId = 103,
		joinData = { TeleportData = { Report = 1, Key = board(here).Entries[1].Key } },
	})
	all.run(6)
	assert(not wasTold(here, here.people.Eve, "report about"), "teleport data was believed")
	clean(all)
end)

test("damaged and made-up entries in memory hurt nobody", function()
	local all, here, there = start({}, { Cleo = 101 }, { Adam = ADMIN })
	local huge = string.rep("x", 5000)
	local good = {
		Key = "abcdef0123456789",
		UserId = BOB,
		Name = "Bob",
		DisplayName = "Bob",
		Level = 0,
		Count = 1,
		Reasons = {
			{ UserId = 101, Name = "Cleo", Level = 0, WasHidden = false, Text = "badword here", At = START },
		},
		From = START,
		Until = START + 1,
		Home = { PlaceId = 999, JobId = "some-server", Kind = "public", Players = 3, Max = 10 },
	}
	local function with(changes)
		local copy = table.clone(good)
		for key, value in changes do
			copy[key] = if value == "nil" then nil else value
		end
		return copy
	end
	local entries = { good, 5, "text", {}, { Key = 1 } }
	for index, changes in
		{
			{ UserId = "x" },
			{ UserId = -5 },
			{ Name = huge },
			{ Name = { "x" } },
			{ DisplayName = "a\nb" },
			{ Level = "nil" },
			{ Reasons = "nil" },
			{ Reasons = { { Text = huge } } },
			{ Home = "nil" },
			{ Home = { PlaceId = -1, JobId = "x" } },
			{ Home = { PlaceId = 5, JobId = "x y/z" } },
			{ Until = START + 1e9 },
			{ Until = "nil" },
		}
	do
		changes.Key = `bad{index}`
		table.insert(entries, with(changes))
	end
	for index = 1, 100 do
		table.insert(entries, with({ Key = `bad{index}`, UserId = "x" }))
	end
	there.world.memory["map:KeystoneCalls"] = there.world.memory["map:KeystoneCalls"] or {}
	there.world.memory["map:KeystoneCalls"].board = {
		value = { Entries = entries, More = { x = 5, [huge] = {} }, Told = "x", Due = {} },
		expires = START + 1e6,
	}
	all.run(150)
	local data = list(all, there, there.people.Adam)
	expect(#data.Reports, 1, "entries that can be used")
	expect(data.Reports[1].Reasons[1].Text, "####### here", "words that somebody put there past the filter")
	-- A place that isn't of this game leads nowhere.
	refuse(all, there, there.people.Adam, `joinreport {data.Reports[1].Id}`, "doesn't answer")
	expect(#there.world.teleports, 0, "teleports")
	-- And neither do answers that nobody asked for, or that make no sense.
	for _, message in
		{
			"text",
			{ From = "x" },
			{ From = "x", Reply = "nothing" },
			{ From = "x", Ask = "1", Kind = "calls.look" },
			{ From = "x", Ask = "2", Kind = "calls.look", Payload = { UserId = "me" } },
			{ From = "x", Kind = "calls.forget", Payload = "all" },
			{ From = string.rep("x", 200), Kind = "calls" },
		}
	do
		here.world:env().game:GetService("MessagingService")
		all.servers[1].world:await(function()
			here.world.game:GetService("MessagingService"):PublishAsync("Keystone", message)
		end)
	end
	all.run(5)
	clean(all)
end)

test("a flood of reports in one server leaves room for others, and the rest is a number", function()
	local names = {}
	for index = 1, 16 do
		names[`Mob{index}`] = 300 + index
	end
	local all, here, there, other = start({}, names, { Adam = ADMIN }, { Cleo = 101, Bob = BOB })
	for index = 1, 9 do
		assert(report(all, here, here.people[`Mob{index}`], here.people[`Mob{index + 1}`]).Ok)
	end
	report(all, other, other.people.Cleo, other.people.Bob)
	all.run(12)
	local data = list(all, there, there.people.Adam)
	expect(#data.Reports, 6, "reports in the list: five of one server, one of the other")
	expect(data.More, 4, "how many more there are")
	local notices = 0
	for _, entry in there.world.traffic do
		if entry.direction == "client" and entry.arguments[1] == "toast" then
			notices += 1
		end
	end
	assert(notices <= 6, `staff got {notices} notices`)
	clean(all)
end)

test("the list stays below what Roblox takes, whatever is written, and costs little", function()
	local all, here = start({}, { Cleo = 101, Bob = BOB, Adam = ADMIN })
	local Board = here.world:require(here.world.root.proxy.Features.Reports.Server.Calls.Board)
	here.world:await(function()
		for index = 1, 60 do
			local ok = Board.Change(function(board, now)
				local reasons = {}
				for one = 1, 3 do
					reasons[one] = {
						UserId = one,
						Name = string.rep("n", 20),
						Level = 0,
						WasHidden = false,
						Text = string.rep("\u{1F600}", 150),
						At = now,
					}
				end
				table.insert(board.Entries, {
					Key = `key{index}`,
					UserId = 1000 + index,
					Name = "Somebody",
					DisplayName = "Somebody",
					Level = 0,
					Count = 1,
					Reasons = reasons,
					From = now,
					Until = now,
					Home = { PlaceId = 1, JobId = `job{index}`, Kind = "public", Players = 1, Max = 5 },
					HasReplay = false,
				})
				return true
			end)
			assert(ok, `entry {index} wasn't taken`)
		end
	end)
	assert(#board(here).Entries >= 20 and #board(here).Entries <= 40, `{#board(here).Entries} entries`)
	-- An hour with nothing going on.
	table.clear(here.world.memory["map:KeystoneCalls"])
	local before = here.world.experience.units
	all.run(3600)
	local units = here.world.experience.units - before
	assert(units <= 40, `an hour of one server costs {units} units`)
	clean(all)
end)

--- The smallest visible button of a client's layer that says something. A whole card can be one as well.
local function button(client, layer, text)
	local best, least = nil, math.huge
	for _, object in client:gui()[layer]:GetDescendants() do
		if object:IsA("GuiButton") and client:isVisible(object) then
			for _, label in object:GetDescendants() do
				local size = object.AbsoluteSize.X * object.AbsoluteSize.Y
				if label:IsA("TextLabel") and label.Text == text and size < least then
					best, least = object, size
				end
			end
		end
	end
	return best
end

--- Presses the first button that says something, whatever layer it is on.
local function press(all, client, text)
	for _, layer in client:gui():GetChildren() do
		local found = if layer:IsA("ScreenGui") then button(client, layer.Name, text) else nil
		if found then
			client:click(found)
			all.run(1)
			return
		end
	end
	error(`there is no button "{text}" to press`)
end

local function says(client, words)
	for _, object in client:gui():GetDescendants() do
		if
			object:IsA("TextLabel")
			and string.find(object.Text, words, 1, true)
			and client:isVisible(object)
		then
			return true
		end
	end
	return false
end

test("the notice has a way there, and whoever arrives sees the report and the way back", function()
	local all, here, there, third = start(
		{},
		{ Cleo = 101, Bob = BOB },
		{ Adam = ADMIN },
		{ Second = SECOND }
	)
	local client = there.world:bootClient(there.people.Adam)
	local other = third.world:bootClient(third.people.Second)
	all.run(2)
	report(all, here, here.people.Cleo, here.people.Bob, "flying")
	all.run(6)
	assert(says(client, "Bob was reported in another server"), "there is no notice")
	assert(says(other, "Bob was reported in another server"), "there is no notice for the other one")
	press(all, client, "Join")
	all.run(5)
	expect(#there.world.teleports, 1, "teleports")
	assert(not says(other, "Bob was reported in another server"), "the notice stayed after somebody took it")
	local arrived = arrive(here, "Adam", ADMIN)
	local own = here.world:bootClient(arrived)
	all.run(8)
	assert(says(own, "You are here for the report about Bob"), "nothing says why they are here")
	assert(says(own, "You are looking at this."), "the report isn't open")
	assert(button(own, "KeystonePanel", "View"), "there is no way to watch Bob")
	succeed(all, here, arrived, `closereport {list(all, here, arrived).Reports[1].Id} handled`)
	all.run(3)
	assert(button(own, "KeystonePanel", "Back to your server"), "there is no way back")
	press(all, own, "Back to your server")
	expect(here.world.teleports[1].instanceId, there.world.game.JobId, "where they go")
	clean(all)
end)

test("erasing somebody takes them out of what servers share", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB, Dan = 102 }, { Olga = OWNER })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(3)
	report(all, here, here.people.Dan, here.people.Cleo)
	all.run(15)
	expect(#board(there).Entries, 2, "entries")
	succeed(all, there, there.people.Olga, "eraseuser 101")
	all.run(3)
	assert(not (there.world.memory["map:KeystoneReporters"] or {})["101"], "what Cleo sent is still counted")
	-- Dan reported Cleo, which only the time takes away.
	all.run(600)
	for _, name in { "map:KeystoneCalls", "map:KeystoneReporters", "map:KeystoneReplayList" } do
		for key, entry in there.world.memory[name] or {} do
			if entry.expires <= there.world.epoch + there.world.scheduler.now then
				continue
			end
			local words = table.concat(flatten({ key, entry.value }, {}), " ")
			assert(not string.find(words, "Cleo", 1, true), `{name} still has the name of Cleo`)
			assert(not string.find(words, "101", 1, true), `{name} still has the ID of Cleo: {words}`)
		end
	end
	expect(#list(all, there, there.people.Olga).Reports, 0, "reports in the list")
	clean(all)
end)

test("servers that write at the same time don't count anything twice", function()
	local all, here, there = start({}, { Cleo = 101, Dan = 102, Bob = BOB }, { Adam = ADMIN })
	here.world.updateConflicts, there.world.updateConflicts = 3, 3
	report(all, here, here.people.Cleo, here.people.Bob, "flying")
	all.run(2)
	report(all, here, here.people.Dan, here.people.Bob, "flying too")
	all.run(10)
	expect(#board(there).Entries, 1, "entries")
	expect(board(there).Entries[1].Count, 2, "how many players reported Bob")
	expect(#board(there).Entries[1].Reasons, 2, "how many things were said")
	local id = list(all, there, there.people.Adam).Reports[1].Id
	succeed(all, there, there.people.Adam, `closereport {id} nothing`)
	all.run(6)
	expect(board(there).Entries[1].Closed.Outcome, "nothing", "what came of it")
	clean(all)
end)

test("joinplayer leads to whoever is in another server, and says why it can't", function()
	local all, here, there = start(
		{ { maxPlayers = 2 }, {} },
		{ Bob = BOB },
		{ Adam = ADMIN, Helga = HELPER, Dan = 102, Second = SECOND }
	)
	local adam = there.people.Adam
	refuse(all, there, there.people.Dan, "joinplayer 30", "")
	refuse(all, there, adam, "joinplayer Dan", "is in this server")
	all.run(4)
	refuse(all, there, adam, "joinplayer 1", "")
	all.run(4)
	has(succeed(all, there, adam, "joinplayer 30"), "Taking you to the server of Bob")
	expect(there.world.teleports[1].instanceId, here.world.game.JobId, "where they go")
	arrive(here, "Emil", 105)
	refuse(all, there, there.people.Helga, "joinplayer 30", "full")
	clean(all)
end)

--- The number that a report has for somebody.
local function numberFor(all, server, viewer)
	return list(all, server, viewer).Reports[1].Id
end

--- Nobody in the same server has the first go.
local AT_ONCE = {
	configure = function(config)
		config.Moderation.CallAfter = 0
	end,
}

test("lower roles don't learn who comes, or that somebody invisible does", function()
	local all, here, there = start(AT_ONCE, { Cleo = 101, Bob = BOB, Helga = HELPER }, { Adam = ADMIN })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	succeed(all, there, there.people.Adam, `joinreport {numberFor(all, there, there.people.Adam)}`)
	all.run(6)
	local claim = list(all, here, here.people.Helga).Reports[1].Claim
	expect(claim.IsComing, true, "whether somebody is on the way")
	expect(claim.Name, "Somebody", "who comes")
	there.world:removePlayer(there.people.Adam)
	arrive(here, "Adam", ADMIN)
	all.run(6)
	expect(list(all, here, here.people.Helga).Reports[1].Claim.Name, "Somebody", "who is there")
	assert(not wasTold(here, here.people.Helga, "Adam"), "the helper's device was told of Adam")
	clean(all)
end)

test("whoever had a report hears that somebody took it over, from here or elsewhere", function()
	local all, here, there = start(
		AT_ONCE,
		{ Cleo = 101, Bob = BOB, Helga = HELPER, Adam = ADMIN },
		{ Olga = OWNER }
	)
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	succeed(all, here, here.people.Helga, `takereport {numberFor(all, here, here.people.Helga)}`)
	all.run(3)
	succeed(all, here, here.people.Adam, `takereport {numberFor(all, here, here.people.Adam)}`)
	all.run(3)
	assert(wasTold(here, here.people.Helga, "Adam took over the report about Bob"), "the helper wasn't told")
	succeed(all, there, there.people.Olga, `takereport {numberFor(all, there, there.people.Olga)}`)
	all.run(6)
	assert(wasTold(here, here.people.Adam, "Olga took over the report about Bob"), "the admin wasn't told")
	clean(all)
end)

test("a report that had to make room on the list can still be handled where it is from", function()
	local all, here = start(AT_ONCE, { Cleo = 101, Bob = BOB, Adam = ADMIN })
	local adam = here.people.Adam
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	expect(#board(here).Entries, 1, "entries")
	local id = numberFor(all, here, adam)
	here.world.memory["map:KeystoneCalls"].board = nil
	succeed(all, here, adam, `closereport {id} handled`)
	clean(all)
end)

test("turning reports off empties the list that servers share", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Olga = OWNER })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	expect(#board(here).Entries, 1, "entries before")
	SettingsServer.save(there.world, there.people.Olga, { { "Moderation.Reports", false } })
	all.run(15)
	expect(#board(here).Entries, 0, "entries when they are off")
	SettingsServer.save(there.world, there.people.Olga, { { "Moderation.Reports", true } })
	all.run(15)
	expect(#list(all, there, there.people.Olga).Reports, 0, "reports that came back")
	clean(all)
end)

test("whoever takes longer than a minute still arrives invisible, with the report and a way back", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN, Second = SECOND })
	local adam = there.people.Adam
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	succeed(all, there, adam, `joinreport {numberFor(all, there, adam)}`)
	all.run(70)
	there.world:removePlayer(adam)
	local arrived = arrive(here, "Adam", ADMIN)
	all.run(8)
	expect(arrived.Character.Head.Transparency, 1, "how much their head can be seen through")
	local data = list(all, here, arrived)
	expect(data.Back, true, "whether they can go back")
	expect(data.Reports[1].Claim.IsMe, true, "whether it is theirs")
	-- And somebody else is let have it who was faster.
	here.world:removePlayer(arrived)
	all.run(3)
	adam = arrive(there, "Adam", ADMIN)
	all.run(6)
	succeed(all, there, adam, `joinreport {numberFor(all, there, adam)}`)
	all.run(70)
	succeed(all, there, there.people.Second, `takereport {numberFor(all, there, there.people.Second)}`)
	there.world:removePlayer(adam)
	arrived = arrive(here, "Adam", ADMIN)
	all.run(8)
	expect(list(all, here, arrived).Reports[1].Claim.Name, "Second", "whose it is")
	assert(wasTold(here, arrived, "Second is looking at it by now"), "they weren't told that it is taken")
	clean(all)
end)

test("joinplayer arrives invisible as well, once, and leads back", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN })
	succeed(all, there, there.people.Adam, "joinplayer 30")
	all.run(2)
	there.world:removePlayer(there.people.Adam)
	local arrived = arrive(here, "Adam", ADMIN)
	all.run(6)
	expect(arrived.Character.Head.Transparency, 1, "how much their head can be seen through")
	assert(wasTold(here, arrived, "Bob is in this server"), "nobody told them that they arrived")
	assert(wasTold(here, arrived, "You are invisible"), "they weren't told that they are invisible")
	expect(#board(here).Guests, 0, "how many are still on their way")
	expect(list(all, here, arrived).Back, true, "whether they can go back")
	-- The next time they come by themselves.
	here.world:removePlayer(arrived)
	arrived = arrive(here, "Adam", ADMIN)
	all.run(6)
	expect(arrived.Character.Head.Transparency, 0, "how much their head can be seen through later")
	clean(all)
end)

test("staff who arrive are never seen, also when the memory doesn't answer then", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Adam = ADMIN })
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	succeed(all, there, there.people.Adam, `joinreport {numberFor(all, there, there.people.Adam)}`)
	all.run(6)
	there.world:removePlayer(there.people.Adam)
	for _, name in { "GetAsync", "UpdateAsync" } do
		here.world.failing[`MemoryStore.{name}`] = true
	end
	local arrived = arrive(here, "Adam", ADMIN)
	for _ = 1, 100 do
		all.run(0.05)
		local head = arrived.Character and arrived.Character:FindFirstChild("Head")
		assert(not head or head.Transparency == 1, "they could be seen")
	end
	assert(wasTold(here, arrived, "You are here for the report about Bob"), "they weren't shown the report")
	clean(all)
end)

test("what more players say pushes out what one made up", function()
	local names = { Bob = BOB }
	for index = 1, 12 do
		names[`Mob{index}`] = 300 + index
	end
	local all, here, there = start({}, names, { Adam = ADMIN })
	-- Six about others first, and only then the one that matters.
	for index = 1, 6 do
		assert(report(all, here, here.people[`Mob{index}`], here.people[`Mob{index + 1}`]).Ok)
	end
	for index = 7, 9 do
		assert(report(all, here, here.people[`Mob{index}`], here.people.Bob).Ok)
	end
	all.run(12)
	local data = list(all, there, there.people.Adam)
	local found = nil
	for _, one in data.Reports do
		found = if one.Name == "Bob" then one else found
	end
	assert(found, "staff elsewhere don't see what three players say")
	expect(found.Count, 3, "how many say so")
	expect(#data.Reports, 5, "reports of one server")
	clean(all)
end)

test("whoever loses the role loses the report, also when nobody else is there who sees it", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB, Olga = OWNER }, { Dan = 102 })
	succeed(all, here, here.people.Olga, "setrole 102 admin")
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(100)
	succeed(all, there, there.people.Dan, `takereport {numberFor(all, there, there.people.Dan)}`)
	all.run(4)
	assert(board(here).Entries[1].Claim, "it wasn't taken")
	succeed(all, here, here.people.Olga, "removerole 102")
	all.run(12)
	expect(board(here).Entries[1].Claim, nil, "who has it")
	clean(all)
end)

test("what was closed while the memory didn't answer is still written when they leave", function()
	local all, here = start(AT_ONCE, { Cleo = 101, Bob = BOB, Adam = ADMIN })
	local adam = here.people.Adam
	report(all, here, here.people.Cleo, here.people.Bob)
	all.run(8)
	succeed(all, here, adam, `takereport {numberFor(all, here, adam)}`)
	all.run(3)
	for _, name in { "GetAsync", "UpdateAsync" } do
		here.world.failing[`MemoryStore.{name}`] = true
	end
	succeed(all, here, adam, `closereport {numberFor(all, here, adam)} handled`)
	here.world:removePlayer(adam)
	all.run(20)
	for _, name in { "GetAsync", "UpdateAsync" } do
		here.world.failing[`MemoryStore.{name}`] = nil
	end
	all.run(130)
	local closed = board(here).Entries[1].Closed
	expect(closed and closed.Outcome, "handled", "what came of it")
	clean(all)
end)

test("a role that goes while they look for the server takes the way with it", function()
	local all, here, there = start({}, { Cleo = 101, Bob = BOB }, { Dan = 102, Olga = OWNER })
	report(all, here, here.people.Cleo, here.people.Bob)
	succeed(all, there, there.people.Olga, "setrole 102 admin")
	all.run(8)
	local dan, answers = there.people.Dan, {}
	local id = numberFor(all, there, dan)
	-- The other server doesn't answer, which takes some seconds.
	here.world.loseMessages = true
	all.run(4)
	there.world:startRemote(
		answers,
		dan,
		there.world.game.ReplicatedStorage.Keystone.Request,
		"run",
		`joinreport {id}`
	)
	all.run(1)
	succeed(all, there, there.people.Olga, "removerole 102")
	all.run(8)
	expect(answers[1].Results[1].Ok, false, "whether they still go")
	expect(#there.world.teleports, 0, "teleports")
	clean(all)
end)

Harness.finish()
