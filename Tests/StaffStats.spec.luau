--[[
	The numbers of staff: what counts, that it can't be padded, how several servers are added up, who sees whose, and
	the page in the panel.
]]
local serde = require("@lune/serde")

local Harness = require("./Harness")
local Servers = require("./Fixtures/Servers")

local test = Harness.test

local OWNER, ADMIN, SECOND, HELPER, BOB = 1, 7, 8, 4, 30
local STORE = "Keystone_v1/global"
local DAY = 86400

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- Olga owns the game, Adam and Amy are admins, Helga is a helper. Bob, Cleo and Dan are players.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		datastores = options.datastores,
		startTime = options.startTime,
		guidSeed = options.guidSeed,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN, SECOND }
				elseif role.Id == "helper" then
					role.Members.Users = { HELPER }
				end
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local people = {}
	for name, id in { Olga = OWNER, Adam = ADMIN, Helga = HELPER, Bob = BOB, Cleo = 101, Dan = 102 } do
		people[name] = world:addPlayer({ Name = name, UserId = id })
	end
	world:run(1)
	return world, people
end

local function send(world, player, kind, payload)
	world:run(1)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function succeed(world, player, line)
	local results = send(world, player, "run", line).Results
	local result = results[#results]
	assert(result.Ok, `"{line}" failed: {result.Message}`)
end

local function ask(world, player)
	return send(world, player, "query", { Name = "staffstats", Params = {} }).Data
end

--- The numbers of somebody, as the owner sees them.
local function of(world, reader, userId, range)
	for _, person in ask(world, reader).People do
		if person.UserId == userId then
			return person[range or "Week"], person
		end
	end
	-- Whoever did nothing yet isn't in the list.
	return setmetatable({}, {
		__index = function()
			return 0
		end,
	})
end

local function report(world, by, target)
	world:run(2)
	local answer = send(world, by, "report", { UserId = target.UserId, Reason = "Cheating or exploiting" })
	assert(answer.Ok, answer.Message)
	local Reports = world:require(world.root.proxy.Features.Reports.Server.Reports)
	local latest = 0
	for _, one in Reports.List(world.game.Players:GetPlayerByUserId(OWNER)) do
		latest = math.max(latest, one.Id)
	end
	return latest
end

test("reports, results and times are counted for whoever did the work", function()
	local world, people = start()
	local first = report(world, people.Cleo, people.Bob)
	world:run(40)
	succeed(world, people.Helga, `takereport {first}`)
	world:run(200)
	succeed(world, people.Helga, `closereport {first} handled`)
	local second = report(world, people.Cleo, people.Dan)
	succeed(world, people.Helga, `closereport {second} nothing`)
	local own = of(world, people.Olga, HELPER)
	expect(own.Taken, 1, "taken")
	expect(own.Closed, 2, "closed")
	expect(own.Handled, 1, "dealt with")
	expect(own.Nothing, 1, "nothing wrong")
	assert(own.TakeTime >= 30 and own.TakeTime <= 60, `it took {own.TakeTime} s to take it`)
	assert(own.CloseTime and own.CloseTime < 300, `it took {own.CloseTime} s to close them`)
	expect(own.Active, 1, "active days")
	world:assertNoErrors()
end)

test("a report counts once, however often it is taken, closed and opened again", function()
	local world, people = start()
	local id = report(world, people.Cleo, people.Bob)
	for _ = 1, 3 do
		succeed(world, people.Helga, `takereport {id}`)
		succeed(world, people.Helga, `dropreport {id}`)
	end
	succeed(world, people.Helga, `closereport {id} handled`)
	expect(of(world, people.Olga, HELPER).Taken, 1, "taken")
	-- What they open again themselves is taken back, and counts once in the end.
	succeed(world, people.Helga, `reopenreport {id}`)
	local own = of(world, people.Olga, HELPER)
	assert(own.Closed == 0 and own.Handled == 0 and own.Reopened == 0 and own.CloseTime == nil)
	succeed(world, people.Helga, `closereport {id} nothing`)
	own = of(world, people.Olga, HELPER)
	assert(own.Closed == 1 and own.Nothing == 1 and own.Handled == 0)
	-- By somebody else it is noted for whoever closed it.
	succeed(world, people.Adam, `reopenreport {id}`)
	own = of(world, people.Olga, HELPER)
	assert(own.Closed == 1 and own.Reopened == 1)
	expect(of(world, people.Olga, ADMIN).Reopened, 0, "what counts for whoever opened it")
	world:assertNoErrors()
end)

test("doing the same again, to many at once or to undo it doesn't add up", function()
	local world, people = start()
	for _ = 1, 2 do
		succeed(world, people.Adam, "warn bob Too loud")
	end
	expect(of(world, people.Olga, ADMIN).Warnings, 1, "warnings of one player on one day")
	succeed(world, people.Adam, "warn cleo,dan Too loud")
	expect(of(world, people.Olga, ADMIN).Warnings, 2, "with one command for two")
	succeed(world, people.Adam, "undo")
	expect(of(world, people.Olga, ADMIN).Warnings, 1, "after undoing it")
	succeed(world, people.Adam, "mute bob 1h Too loud")
	succeed(world, people.Adam, "undo")
	succeed(world, people.Adam, "ban bob 1d Too loud")
	succeed(world, people.Adam, "undo")
	local own = of(world, people.Olga, ADMIN)
	assert(own.Mutes == 0 and own.Bans == 0, "what was undone counts")
	succeed(world, people.Adam, "kick dan Too loud")
	expect(of(world, people.Olga, ADMIN).Kicks, 1, "kicks")
	world:assertNoErrors()
end)

test("a report that only they sent themselves doesn't count", function()
	local world, people = start()
	local id = report(world, people.Helga, people.Bob)
	-- Whether they can at all is up to reports; it is no work either way.
	send(world, people.Helga, "run", `takereport {id}`)
	send(world, people.Helga, "run", `closereport {id} handled`)
	local own = of(world, people.Olga, HELPER)
	assert(own.Taken == 0 and own.Closed == 0, "their own report counts")
	world:assertNoErrors()
end)

test("staff see their own, and only those with the permission see others below them", function()
	local world, people = start()
	local amy = world:addPlayer({ Name = "Amy", UserId = SECOND })
	world:run(1)
	succeed(world, amy, "warn bob Too loud")
	succeed(world, people.Olga, "warn cleo Too loud")
	succeed(world, people.Helga, "warn dan Too loud")
	local function seen(player)
		local data = ask(world, player)
		local names = {}
		for _, person in data.People do
			table.insert(names, person.Name)
		end
		table.sort(names)
		return table.concat(names, " "), data
	end
	local names, data = seen(people.Helga)
	expect(names, "Helga", "what a helper sees")
	expect(data.SeesAll, false, "whether she sees all")
	-- What all did together would tell her as well.
	expect(data.Team.Week.Warnings, 1, "the sum that a helper gets")
	names, data = seen(people.Adam)
	expect(names, "Adam Helga", "what an admin sees")
	expect(data.Team.Week.Warnings, 1, "the sum that an admin gets")
	expect((seen(people.Olga)), "Amy Helga Olga", "what the owner sees")
	expect(ask(world, people.Cleo), nil, "what a player gets")
	world:assertNoErrors()
end)

test("servers add up, and a batch whose answer got lost isn't added twice", function()
	local all, here, there = Servers.start(
		{},
		{ Adam = ADMIN, Bob = BOB, Cleo = 101 },
		{ Amy = SECOND, Dan = 102, Olga = OWNER }
	)
	Servers.succeed(all, here, here.people.Adam, "warn bob Too loud")
	Servers.succeed(all, here, here.people.Adam, "warn cleo Too loud")
	here.world.lostAnswers[`staffstats/{ADMIN}`] = 1
	here.world:removePlayer(here.people.Adam)
	all.run(5)
	local adam = there.world:addPlayer({ Name = "Adam", UserId = ADMIN })
	all.run(2)
	Servers.succeed(all, there, adam, "warn dan Too loud")
	all.run(400)
	local days = here.world.datastores[STORE][`staffstats/{ADMIN}`].value.Days
	local warnings, count = 0, 0
	for _, day in days do
		warnings += day.W or 0
		count += 1
	end
	expect(warnings, 3, "warnings in the data store")
	expect(count, 1, "days in it")
	here.world:assertNoErrors({ allowWarnings = true })
	there.world:assertNoErrors({ allowWarnings = true })
end)

test("a data store that fails loses nothing, and a server that closes saves", function()
	local world, people = start()
	succeed(world, people.Adam, "warn bob Too loud")
	world.failDataStores = true
	world:run(400)
	expect(world.datastores[STORE] and world.datastores[STORE][`staffstats/{ADMIN}`], nil, "what was saved")
	world.failDataStores = false
	succeed(world, people.Adam, "warn cleo Too loud")
	world:shutdown()
	local day = select(2, next(world.datastores[STORE][`staffstats/{ADMIN}`].value.Days))
	expect(day.W, 2, "warnings that were saved")
	-- The next server shows them.
	local later, others = start({ datastores = world.datastores, guidSeed = 5 })
	expect(of(later, others.Olga, ADMIN).Warnings, 2, "what the next server shows")
end)

test("days fall away after 30, and people with none left are deleted", function()
	local today = 1767225600 // DAY
	local function entry(value)
		return { value = value, version = 1, userIds = {}, metadata = {} }
	end
	local datastores = {
		[STORE] = {
			staffstats = entry({ People = { [tostring(ADMIN)] = today - 3, ["900"] = today - 40 } }),
			[`staffstats/{ADMIN}`] = entry({
				Days = {
					[tostring(today - 3)] = { W = 2, A = 1 },
					[tostring(today - 20)] = { W = 5, A = 1 },
					[tostring(today - 31)] = { W = 100, A = 1 },
					-- What shouldn't be there is left out instead of breaking the page.
					junk = { W = 1 },
					[tostring(today - 4)] = { W = -5, B = "many", C = 0 / 0 },
					[tostring(today - 5)] = "nothing",
				},
				Batches = {},
			}),
			["staffstats/900"] = entry({ Days = { [tostring(today - 40)] = { W = 1 } }, Batches = {} }),
		},
	}
	local world, people = start({ datastores = datastores })
	local week, adam = of(world, people.Olga, ADMIN)
	expect(week.Warnings, 2, "of 7 days")
	expect(adam.Month.Warnings, 7, "of 30 days")
	expect(adam.Month.Active, 2, "active days")
	expect(#adam.PerDay, 30, "days in the chart")
	expect(adam.PerDay[27], 2, "three days ago")
	succeed(world, people.Adam, "warn bob Too loud")
	world:run(1200)
	local days = world.datastores[STORE][`staffstats/{ADMIN}`].value.Days
	expect(days[tostring(today - 31)], nil, "the old day")
	expect(world.datastores[STORE]["staffstats/900"], nil, "somebody who did nothing for 40 days")
	expect(world.datastores[STORE].staffstats.value.People["900"], nil, "their place in the index")
	world:assertNoErrors()
end)

test("a day counts for staff who are there for five minutes, not for players", function()
	local world, people = start()
	world:run(120)
	expect(of(world, people.Olga, OWNER).Active, 0, "after two minutes")
	world:run(260)
	expect(of(world, people.Olga, OWNER).Active, 1, "after six")
	for _, person in ask(world, people.Olga).People do
		assert(person.UserId ~= BOB and person.UserId ~= 101, "a player is in the list")
	end
end)

test("whoever leaves the staff stays for the owner, without a role, and eraseuser deletes them", function()
	local world, people = start()
	succeed(world, people.Olga, "setrole bob moderator")
	succeed(world, people.Bob, "warn cleo Too loud")
	succeed(world, people.Olga, "removerole bob")
	local own, bob = of(world, people.Olga, BOB)
	expect(own.Warnings, 1, "what bob did")
	expect(bob.Role, nil, "the role of bob")
	expect(ask(world, people.Bob), nil, "what bob still gets")
	world:run(200)
	assert(world.datastores[STORE][`staffstats/{BOB}`], "nothing was saved")
	succeed(world, people.Olga, "eraseuser 30")
	expect(world.datastores[STORE][`staffstats/{BOB}`], nil, "what is saved")
	expect(world.datastores[STORE].staffstats.value.People[tostring(BOB)], nil, "bob in the index")
	for _, person in ask(world, people.Olga).People do
		assert(person.UserId ~= BOB, "bob is still in the list")
	end
	world:assertNoErrors()
end)

test("the setting turns all of it off", function()
	local world, people = start({
		configure = function(config)
			config.Moderation.StaffStats = false
		end,
	})
	succeed(world, people.Adam, "warn bob Too loud")
	expect(ask(world, people.Olga), nil, "the answer")
	local result = send(world, people.Olga, "run", "staffstats").Results[1]
	assert(not result.Ok, "the command is still there")
	world:run(700)
	expect(world.datastores[STORE][`staffstats/{ADMIN}`], nil, "what is saved")
	world:assertNoErrors()
end)

test("a median of ranges is near the real one, and sums of servers give the same", function()
	local world = Harness.new({ creatorId = OWNER })
	world:bootServer()
	local Numbers = world:require(world.root.proxy.Features.StaffStats.Server.StaffStats.Numbers)
	local today = Numbers.Today()
	local all, one, two = {}, {}, {}
	for index, seconds in { 8, 12, 50, 55, 58, 700, 4000 } do
		local range = Numbers.RangeOf(seconds)
		Numbers.CountTime(all, today, "TakeTimes", range, 1)
		Numbers.CountTime(if index % 2 == 0 then one else two, today, "TakeTimes", range, 1)
	end
	local median = Numbers.Sum(all, today, 7).TakeTime
	assert(median >= 45 and median <= 60, `the median is {median}`)
	Numbers.Add(one, two)
	expect(Numbers.Sum(one, today, 7).TakeTime, median, "that of two servers")
	expect(Numbers.Sum({}, today, 7).TakeTime, nil, "that of nothing")
	-- What is saved and read again is the same.
	expect(Numbers.Sum(Numbers.Read(Numbers.Write(all)), today, 7).TakeTime, median, "that of what was saved")
	-- The longest that one person can take in the data store stays far from the limit of 4 MB.
	local full = {}
	for day = today - 29, today do
		for name in Numbers.FIELDS do
			Numbers.Count(full, day, name, 12345)
		end
		for _, seconds in
			{ 1, 7, 12, 17, 25, 40, 50, 80, 100, 150, 200, 280, 400, 500, 800, 1000, 1500, 2000 }
		do
			Numbers.CountTime(full, day, "TakeTimes", Numbers.RangeOf(seconds), 123)
			Numbers.CountTime(full, day, "CloseTimes", Numbers.RangeOf(seconds), 123)
		end
	end
	local size = #serde.encode("json", Numbers.Write(full))
	assert(size < 20000, `one person takes {size} bytes`)
end)

test("a friend who sends the same report again and again doesn't add up", function()
	local world, people = start()
	for _ = 1, 3 do
		local id = report(world, people.Cleo, people.Bob)
		succeed(world, people.Helga, `takereport {id}`)
		succeed(world, people.Helga, `closereport {id} handled`)
		world:run(620)
	end
	local own = of(world, people.Olga, HELPER)
	assert(own.Taken == 1 and own.Closed == 1 and own.Handled == 1, `{own.Taken} taken, {own.Closed} closed`)
	-- Somebody else who saw them do it is news, and so is another player.
	succeed(world, people.Helga, `closereport {report(world, people.Dan, people.Bob)} handled`)
	succeed(world, people.Helga, `closereport {report(world, people.Cleo, people.Dan)} nothing`)
	expect(of(world, people.Olga, HELPER).Closed, 3, "closed")
	world:assertNoErrors()
end)

test("a time begins when others open a report again, and not by leaving for a moment", function()
	local world, people = start()
	local id = report(world, people.Cleo, people.Bob)
	world:run(900)
	-- Helga saw it all the time.
	world:removePlayer(people.Helga)
	world:run(2)
	people.Helga = world:addPlayer({ Name = "Helga", UserId = HELPER })
	world:run(2)
	succeed(world, people.Helga, `takereport {id}`)
	assert(of(world, people.Olga, HELPER).TakeTime >= 900, "it seems that she was fast")
	succeed(world, people.Helga, `closereport {id} nothing`)
	world:run(3000)
	succeed(world, people.Olga, `reopenreport {id}`)
	succeed(world, people.Adam, `takereport {id}`)
	assert(of(world, people.Olga, ADMIN).TakeTime < 60, "it seems that he was slow")
	-- Nor is it hers what came while she was away.
	world:removePlayer(people.Helga)
	world:run(1)
	local second = report(world, people.Cleo, people.Dan)
	world:run(500)
	people.Helga = world:addPlayer({ Name = "Helga", UserId = HELPER })
	world:run(2)
	succeed(world, people.Helga, `closereport {second} handled`)
	assert(of(world, people.Olga, HELPER).CloseTime < 900, "time counts in which she wasn't there")
	world:assertNoErrors()
end)

test(
	"eraseuser reaches the numbers that wait in other servers, and a ban counts once in all of them",
	function()
		local all, here, there = Servers.start(
			{},
			{ Olga = OWNER, Bob = BOB },
			{ Adam = ADMIN, Amy = SECOND, Cleo = 101 }
		)
		Servers.succeed(all, there, there.people.Adam, "warn cleo Too loud")
		Servers.succeed(all, there, there.people.Amy, "ban Bob 1d Too loud")
		Servers.succeed(all, here, here.people.Olga, `eraseuser {ADMIN}`)
		there.world:removePlayer(there.people.Amy)
		there.world:removePlayer(there.people.Adam)
		all.run(2)
		local amy = here.world:addPlayer({ Name = "Amy", UserId = SECOND })
		all.run(1)
		Servers.succeed(all, here, amy, "ban Bob 2d Too loud")
		all.run(200)
		local saved = here.world.datastores[STORE]
		expect(saved[`staffstats/{ADMIN}`], nil, "what is saved of somebody erased")
		expect(saved.staffstats.value.People[tostring(ADMIN)], nil, "their place in the index")
		expect(select(2, next(saved[`staffstats/{SECOND}`].value.Days)).B, 1, "bans")
		here.world:assertNoErrors()
		there.world:assertNoErrors()
	end
)

test("whoever is saved for the first time while a server closes can be found", function()
	local world, people = start()
	succeed(world, people.Helga, "warn bob Too loud")
	world:removePlayer(people.Helga)
	world:shutdown()
	assert(world.datastores[STORE][`staffstats/{HELPER}`], "nothing was saved")
	assert(world.datastores[STORE].staffstats.value.People[tostring(HELPER)], "they aren't in the index")
end)

------------------------------------------------------------------------------------------- the device

local function find(root, name)
	for _, object in root:GetDescendants() do
		if object.Name == name then
			return object
		end
	end
	return nil
end

local function openStaff(world, client)
	client:run(function()
		client
			:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
			.OpenPanel({ Page = "staff" })
	end)
	world:run(2)
	return client:require(world.game.ReplicatedStorage.Keystone.Features.StaffStats.Client.Stores.StaffStats)
end

local function readText(root)
	local all = {}
	for _, object in root:GetDescendants() do
		if object:IsA("TextLabel") then
			table.insert(all, object.Text)
		end
	end
	return table.concat(all, "\n")
end

test("the page sorts by any number and shows somebody's details", function()
	local world, people = start()
	succeed(world, people.Adam, "warn bob Too loud")
	succeed(world, people.Adam, "warn cleo Too loud")
	succeed(world, people.Helga, "warn dan Too loud")
	local client = world:bootClient(people.Olga)
	world:run(1)
	local StaffStats = openStaff(world, client)
	local panel = client:gui().KeystonePanel
	local shown = readText(panel)
	assert(
		string.find(shown, "What these numbers don't say", 1, true),
		"the page doesn't say what they aren't"
	)
	for _, name in { "Adam", "Helga", "Olga", "Everybody" } do
		assert(string.find(shown, name, 1, true), `{name} isn't there`)
	end
	for _, id in { "Warnings", "TakeTime", "CloseTime", "Active", "Name", "Closed" } do
		client:run(function()
			StaffStats.Sort:set(id)
			StaffStats.Range:set(if id == "Name" then "Month" else "Week")
		end)
		world:run(0.5)
	end
	client:run(function()
		StaffStats.Shown:set(ADMIN)
	end)
	world:run(1.5)
	assert(
		string.find(readText(panel), "Open their player page", 1, true) or find(panel, "Player"),
		"no details"
	)
	-- Somebody who disappears from the numbers while they are looked at.
	succeed(world, people.Olga, `eraseuser {ADMIN}`)
	client:run(function()
		StaffStats.List.Load()
	end)
	world:run(2)
	expect(StaffStats.Shown:get(), nil, "who is shown")
	world:assertNoErrors()
end)

test("a helper gets a page with only their own numbers", function()
	local world, people = start()
	succeed(world, people.Adam, "warn bob Too loud")
	succeed(world, people.Helga, "warn dan Too loud")
	local client = world:bootClient(people.Helga)
	world:run(1)
	openStaff(world, client)
	local shown = readText(client:gui().KeystonePanel)
	assert(string.find(shown, "Your numbers", 1, true), "it isn't there")
	assert(
		not string.find(shown, "Adam", 1, true) and not string.find(shown, "Everybody", 1, true),
		"others are"
	)
	world:assertNoErrors()
end)

Harness.finish()
