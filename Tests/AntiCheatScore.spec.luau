--[[
	Points, what a place teaches the checks, when a check is suspended, and what follows: notices and kicks.

	Incidents are handed in by the tests. Whether the checks find the right ones is up to their own specs, and nothing
	here shows how any of it goes in Roblox.
]]
local Harness = require("./Harness")
local Place = require("./Fixtures/anticheat/Place")

local test = Harness.test

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

local function near(actual, expected, tolerance, what)
	assert(
		math.abs(actual - expected) <= tolerance,
		`{what or "value"}: got {actual}, expected {expected} within {tolerance}`
	)
end

local STAFF = { owner = 1, admin = 2, moderator = 3 }

--- A place where Ann is the owner, Adam an admin and Mia a moderator, by user ID.
local function newPlace(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		for _, role in config.Roles do
			if STAFF[role.Id] then
				role.Members.Users = { STAFF[role.Id] }
			end
		end
		if configure then
			configure(config)
		end
	end
	return Place.new(options)
end

--- Lets time pass in large steps, for when nothing moves.
local function wait(place, seconds, step)
	local left = seconds
	while left > 0 do
		place.world:step(math.min(left, step or 5))
		left -= step or 5
	end
end

local NUMBERS = { Speed = { 32, 18 }, Rise = { 30, 8 }, Reach = { 40, 10 }, Rate = { 50, 5 } }

local function add(place, player, check, extra)
	local incident = {
		Player = player,
		Check = check,
		Strength = 1,
		Numbers = NUMBERS[check] or {},
		At = place:clock(),
	}
	for key, value in extra or {} do
		incident[key] = value
	end
	return place:module("AntiCheat.Score").Add(incident)
end

function Place:clock()
	return self.world:env().os.clock()
end

local function total(place, player)
	return place:module("AntiCheat.Score").Get(player).Total
end

--- The toasts that a player got since the world began.
local function toasts(place, player)
	local list = {}
	for _, entry in place.world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "toast" then
			table.insert(list, entry.arguments[2])
		end
	end
	return list
end

local function setModes(modes)
	return {
		configure = function(config)
			config.AntiCheat.Checks = modes
		end,
	}
end

------------------------------------------------------------------------------------------- the score

test("points follow the formula, with its floor", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob")
	-- weight * max(0.2, 0.6 ^ n), all in the same moment
	local expected = 0
	for n = 0, 5 do
		same(add(place, bob, "Speed"), true)
		expected += 10 * math.max(0.2, 0.6 ^ n)
		near(total(place, bob), expected, 1e-6, `after {n + 1}`)
	end
end)

test("strength is limited, and what isn't a number can't become a score", function()
	local names = { Ada = { 9, 20 }, Bea = { 0, 2.5 }, Cid = { 0 / 0, 2.5 } }
	local place
	for name, case in names do
		place = newPlace()
		place:arm()
		local player = place:join(name)
		add(place, player, "Speed", { Strength = case[1] })
		near(total(place, player), case[2], 1e-6, name)
	end
	local dan = place:join("Dan")
	add(place, dan, "Report", { Points = 500 })
	same(total(place, dan), 30)
	add(place, dan, "Report", { Points = 0 / 0 })
	same(total(place, dan), 30)
end)

test("every family has a cap, and halves in its own time", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob")
	for _ = 1, 40 do
		add(place, bob, "Rise")
		add(place, bob, "Speed")
	end
	near(total(place, bob), 60, 1e-6)
	add(place, bob, "Decoy")
	near(total(place, bob), 120, 1e-6)
	local Score = place:module("AntiCheat.Score")
	local before = Score.Get(bob).Families
	wait(place, 180)
	local after = Score.Get(bob).Families
	near(after.Movement / before.Movement, 0.5, 0.01)
	near(after.Decoys / before.Decoys, 0.5 ^ 0.1, 0.01)
end)

test("what is left of each entry adds up to the score", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob")
	for _ = 1, 12 do
		add(place, bob, "Rise")
		add(place, bob, "Speed")
		add(place, bob, "Walls")
		wait(place, 20)
	end
	local Score = place:module("AntiCheat.Score")
	local sum = 0
	for _, entry in Score.Find(bob.UserId).Entries do
		sum += entry.Left
	end
	near(sum, total(place, bob), 0.01)
	assert(total(place, bob) <= 60)
end)

test("a check only gives points when it may act", function()
	local place = newPlace(setModes({ Rise = "off", Hover = "watch" }))
	local bob = place:join("Bob")
	same(add(place, bob, "Speed"), false, "not armed")
	same(add(place, bob, "Arguments"), true, "armed from the start")
	place:arm()
	same(add(place, bob, "Speed"), true, "armed")
	same(add(place, bob, "Rise"), false, "off")
	same(add(place, bob, "Hover"), false, "watch")
	same(add(place, bob, "Teleport"), false, "waits for its live test")
	same(add(place, bob, "Drop"), false, "only ever counts")
	same(add(place, bob, "Nothing"), false, "unknown")
	near(total(place, bob), 25, 0.01)
	-- What is off leaves no trace. The rest does.
	local seen = {}
	for _, entry in place:module("AntiCheat.Score").Find(bob.UserId).Entries do
		seen[`{entry.Check} {entry.Verdict}`] = true
	end
	for _, name in
		{
			"Speed learning",
			"Arguments counted",
			"Speed counted",
			"Hover watched",
			"Teleport watched",
			"Drop watched",
		}
	do
		assert(seen[name], name)
	end
	same(seen["Rise off"], nil)
end)

test("nobody who is exempt gets points or is remembered", function()
	local place = newPlace({
		configure = function(config)
			config.AntiCheat.Exempt = { Users = { 77 }, Roles = {} }
		end,
	})
	place:arm()
	local bob = place:join("Bob", { UserId = 77 })
	same(add(place, bob, "Rise"), false)
	same(place:module("AntiCheat.Score").Find(77), nil)
	same(place:module("AntiCheat.Actions").Kick(bob, "K-11"), false)
	same(#place.world.kicks, 0)
end)

test("leaving doesn't clear a score for 30 minutes", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob", { UserId = 50 })
	add(place, bob, "Decoy")
	place.world:removePlayer(bob)
	wait(place, 600)
	local again = place:join("Bob", { UserId = 50 })
	assert(total(place, again) > 40, "still there")
	place.world:removePlayer(again)
	wait(place, 1900)
	same(place:module("AntiCheat.Score").Find(50), nil)
end)

------------------------------------------------------------------------------------------ learning

local function learning(place)
	return place:module("AntiCheat.Learning")
end

local function lesson(teachers, seconds, counts, shared)
	return { Teachers = teachers, Seconds = seconds, Counts = counts or {}, Shared = shared or {} }
end

--- What a teacher adds who did something so many times at a band.
local function habit(Learning, band, count)
	local bin = Learning.GetBin(band)
	local shared = {}
	for _, middle in Learning.GetNeighbours(bin) do
		shared[middle] = 1
	end
	return lesson(1, 1200, { [bin] = count }, shared)
end

test("50 teachers and 10 hours arm a check, unless it goes off for them", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	for _ = 1, 49 do
		Learning.Teach(document, "Speed", lesson(1, 1200), 3)
	end
	same(Learning.IsArmed(document, "Speed", 3), false)
	Learning.Teach(document, "Speed", lesson(1, 1200), 3)
	same(Learning.IsArmed(document, "Speed", 3), true)

	-- Enough people, too little time
	Learning.Teach(document, "Rise", lesson(60, 20000), 3)
	same(Learning.IsArmed(document, "Rise", 3), false)
	-- Once or twice an hour for everybody
	for _ = 1, 60 do
		Learning.Teach(document, "Hover", lesson(1, 3600, { all = 2 }), 3)
	end
	same(Learning.IsArmed(document, "Hover", 3), false)
end)

test("a sprint that everybody has is learned", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	near(Learning.GetFactor(document), 1.12, 1e-9)
	for _ = 1, 50 do
		Learning.Teach(document, "Speed", habit(Learning, 1.5, 200), 3)
	end
	near(Learning.GetFactor(document), 1.6, 1e-9)
	same(Learning.GetQuestion(document, "Speed"), nil)
	same(Learning.IsNormal(document, "Speed", 1.5), true)
	same(Learning.IsNormal(document, "Speed", 1.3), true)
	same(Learning.IsNormal(document, "Speed", 2), false)
	-- Those who are a little faster than the rest aren't something new.
	for _ = 1, 5 do
		Learning.Teach(document, "Speed", habit(Learning, 1.6, 20), 3)
	end
	same(Learning.GetQuestion(document, "Speed"), nil)
	-- None of it speaks against the check.
	same(Learning.IsArmed(document, "Speed", 3), true)
end)

test("a speed that a few have is a question, and never counts until it is answered", function()
	local place = newPlace()
	local Learning = learning(place)
	local function build()
		local document = Learning.new()
		for index = 1, 50 do
			Learning.Teach(
				document,
				"Speed",
				if index % 10 == 0 then habit(Learning, 1.5, 200) else lesson(1, 1200),
				3
			)
		end
		return document
	end
	local document = build()
	local bin = Learning.GetQuestion(document, "Speed")
	near(Learning.GetBand(bin), 1.5, 0.01)
	same(Learning.IsOpen(document, "Speed", 1.5), true)
	same(Learning.IsOpen(document, "Speed", 2.5), false)
	near(Learning.GetFactor(document), 1.12, 1e-9)
	-- Other speeds may already count.
	same(Learning.IsArmed(document, "Speed", 3), true)

	Learning.Answer(document, "Speed", bin, "feature")
	same(Learning.GetQuestion(document, "Speed"), nil)
	same(Learning.IsNormal(document, "Speed", 1.5), true)
	near(Learning.GetFactor(document), 1.6, 1e-9)

	document = build()
	Learning.Answer(document, "Speed", bin, "cheat")
	same(Learning.IsNormal(document, "Speed", 1.5), false)
	same(Learning.IsOpen(document, "Speed", 1.5), false)
	same(document.ByHand.Speed, true)
	-- It isn't asked again.
	Learning.Teach(document, "Speed", habit(Learning, 1.5, 200), 3)
	same(Learning.GetQuestion(document, "Speed"), nil)
end)

test("a speed above the most that is learned is asked about, however many have it", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	for _ = 1, 30 do
		Learning.Teach(document, "Speed", habit(Learning, 3, 50), 3)
	end
	near(Learning.GetBand(Learning.GetQuestion(document, "Speed")), 3, 0.1)
	near(Learning.GetFactor(document), 1.12, 1e-9)
	same(Learning.IsNormal(document, "Speed", 3), false)
end)

test("a new version of the place has to show that a check still fits", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	Learning.Teach(document, "Rise", lesson(50, 60000), 3)
	same(Learning.IsArmed(document, "Rise", 3), true)
	same(Learning.IsArmed(document, "Rise", 4), false)
	Learning.Teach(document, "Rise", lesson(1, 1200), 4)
	-- A server that still runs the old version says nothing about the new one, and goes on as it was.
	Learning.Teach(document, "Rise", lesson(5, 6000), 3)
	same(Learning.IsArmed(document, "Rise", 4), false)
	same(Learning.IsArmed(document, "Rise", 3), true)
	Learning.Teach(document, "Rise", lesson(2, 2400), 4)
	same(Learning.IsArmed(document, "Rise", 4), true)

	-- Something new that throws people up
	Learning.Teach(document, "Rise", lesson(3, 3600, { all = 40 }), 5)
	same(Learning.IsArmed(document, "Rise", 5), false)
end)

test("what is saved survives, and what is broken in it doesn't matter", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	Learning.Teach(document, "Speed", lesson(50, 60000), 3)
	document.Modes.Rise = "kick"
	document.ByHand.Walls = true
	local read = Learning.Read(document)
	same(Learning.IsArmed(read, "Speed", 3), true)
	same(read.Modes.Rise, "kick")
	same(read.ByHand.Walls, true)

	for _, broken in
		{
			"text",
			{ Checks = 5, Modes = "x", ByHand = { 1 }, Vehicles = false },
			{
				Checks = {
					Speed = 1,
					Nothing = {},
					Rise = { Teachers = -5, Seconds = 0 / 0, Counts = { all = "x" } },
				},
			},
			{ Modes = { Speed = "ban", Nothing = "kick" } },
		}
	do
		local result = Learning.Read(broken)
		same(Learning.IsArmed(result, "Speed", 3), false)
		same(Learning.Get(result, "Rise").Teachers, 0)
		same(next(result.Modes), nil)
	end
end)

test("the speed of vehicles is known once several people drove", function()
	local place = newPlace()
	local Learning = learning(place)
	local document = Learning.new()
	local Marks = place:module("AntiCheat.Marks")
	local drivers = {}
	for index = 1, 9 do
		drivers[index] = Marks.Of(index)
	end
	Learning.TeachVehicles(document, { [Learning.GetVehicleBin(200)] = drivers })
	same(Learning.GetVehicleSpeed(document), 500, "too few to know")
	-- The same ones again aren't more.
	Learning.TeachVehicles(document, { [Learning.GetVehicleBin(200)] = drivers })
	same(Learning.GetVehicleSpeed(document), 500, "the same drivers")
	-- One who was thrown doesn't make it the normal speed.
	Learning.TeachVehicles(document, { [Learning.GetVehicleBin(9000)] = { Marks.Of(10) } })
	local speed = Learning.GetVehicleSpeed(document)
	assert(speed > 220 and speed < 400, speed)
	-- However slow or fast they go, there is a limit that fits a fall and one that fits a car.
	for _, case in { { 5, 100 }, { 99999, 1000 } } do
		local other = Learning.new()
		local many = {}
		for index = 1, 30 do
			many[index] = Marks.Of(index)
		end
		Learning.TeachVehicles(other, { [Learning.GetVehicleBin(case[1])] = many })
		same(Learning.GetVehicleSpeed(other), case[2])
	end
end)

--- Lets everybody be active for so many seconds.
local function play(place, players, seconds, each)
	local Calibration = place:module("AntiCheat.Calibration")
	for _ = 1, seconds // 60 do
		for _, player in players do
			Calibration.NoteActive(player, 60)
			if each then
				each(player)
			end
		end
		wait(place, 60, 10)
	end
end

test("one account counts once, over all servers and days, and a set of them stays small", function()
	local place = newPlace()
	local Learning, Marks = learning(place), place:module("AntiCheat.Marks")
	local first, second = Learning.new(), Learning.new()
	local function teach(document, userIds, bin)
		local marks = {}
		for index, userId in userIds do
			marks[index] = Marks.Of(userId)
		end
		local given = lesson(0, 1200)
		given.Marks = { [Learning.TEACHER] = marks }
		if bin then
			given.Marks[bin] = marks
		end
		Learning.Teach(document, "Speed", given, 3)
	end
	for _ = 1, 60 do
		teach(first, { 5 }, "all")
	end
	same(Learning.Get(first, "Speed").Teachers, 1)
	same(Learning.Get(first, "Speed").Shared.all, 1)
	teach(first, { 5, 6, 7 })
	same(Learning.Get(first, "Speed").Teachers, 3)
	-- What is read from a DataStore still knows them.
	second = Learning.Read(first)
	teach(second, { 5, 6, 7 })
	same(Learning.Get(second, "Speed").Teachers, 3)

	local set, count = Marks.new(), 0
	for userId = 1, 300 do
		local mark = Marks.Of(userId * 7919)
		count += if Marks.Has(set, mark) then 0 else 1
		set = Marks.With(set, mark)
	end
	same(Marks.Count(set), count)
	assert(count > 270, `{count} of 300 are told apart`)
	same(#set, 683)
	same(Marks.Read(set), set)
	same(Marks.Count(Marks.Read(string.rep("?", 683))), 0)
	same(Marks.Count(Marks.Join(set, Marks.With(Marks.new(), Marks.Of(-5)))) >= count, true)
end)

test("nothing but speed becomes normal by itself, however many do it", function()
	local place = newPlace()
	local Learning = learning(place)
	for _, check in { "Walls", "Rise", "Hover", "Step", "Reach", "Tools" } do
		local document = Learning.new()
		for _ = 1, 60 do
			Learning.Teach(
				document,
				check,
				{ Teachers = 1, Seconds = 1200, Counts = { all = 20 }, Shared = { all = 1 } },
				3
			)
		end
		same(Learning.IsNormal(document, check), false, check)
		same(Learning.GetQuestion(document, check), "all", check)
		same(Learning.IsOpen(document, check), true, check)
	end
end)

test("one player can't teach that something is usual by doing it all the time", function()
	local place = newPlace()
	local bob = place:join("Bob", { UserId = 5 })
	local Calibration, Learning = place:module("AntiCheat.Calibration"), learning(place)
	local given, most = {}, 0
	local teach = Learning.Teach
	Learning.Teach = function(document, check, taught, version)
		if check == "Walls" then
			for _, count in taught.Counts do
				-- The same is taught to what this server knows and to what is saved.
				given[document] = (given[document] or 0) + count
				most = math.max(most, given[document])
			end
		end
		return teach(document, check, taught, version)
	end
	play(place, { bob }, 1260)
	play(place, { bob }, 3600, function(player)
		for _ = 1, 5 do
			Calibration.Observe(player, "Walls")
		end
	end)
	assert(most >= 3 and most <= 8, `taught {most} times`)
	place.world:assertNoErrors()
end)

test("whoever lets a check act by hand has answered its question", function()
	local place = newPlace({ gameId = 9, placeId = 79 })
	local Calibration, Learning = place:module("AntiCheat.Calibration"), learning(place)
	local bob = place:join("Bob")
	place.world:await(function()
		return place:module("Store").Update("anticheat/79", function()
			local document = Learning.new()
			Learning.Teach(
				document,
				"Walls",
				{ Teachers = 40, Seconds = 50000, Counts = { all = 30 }, Shared = { all = 3 } },
				1
			)
			return document
		end)
	end)
	place.world:await(function()
		return Calibration.SetMode("Rise", "notice")
	end)
	same(Calibration.Judge("Walls"), "asked")
	place.world:await(function()
		return Calibration.Arm("Walls")
	end)
	same(Calibration.Judge("Walls"), "counted")
	same(add(place, bob, "Walls"), true)
end)

test("only people who played for 20 minutes with an old account teach", function()
	local place = newPlace()
	local bob, new = place:join("Bob"), place:join("New", { AccountAge = 5 })
	local Calibration = place:module("AntiCheat.Calibration")
	play(place, { bob, new }, 1140)
	same(Calibration.IsTeacher(bob, "Speed"), false)
	play(place, { bob, new }, 120)
	same(Calibration.IsTeacher(bob, "Speed"), true)
	same(Calibration.IsTeacher(new, "Speed"), false)
	same(Calibration.GetStatus("Speed").Teachers, 1)
	-- Points of other checks make somebody untrustworthy, but not those of the check itself.
	add(place, bob, "Arguments")
	same(Calibration.IsTeacher(bob, "Speed"), false)
	same(Calibration.IsTeacher(bob, "Arguments"), true)
	-- Rejoining doesn't make another one.
	wait(place, 60)
	place.world:removePlayer(bob)
	local again = place:join("Bob", { UserId = bob.UserId })
	wait(place, 1200, 10)
	play(place, { again }, 1260)
	same(Calibration.IsTeacher(again, "Speed"), true)
	same(Calibration.GetStatus("Speed").Teachers, 1)
	place.world:assertNoErrors()
end)

test("a client-side sprint costs nobody a point, and the question reaches the owner once", function()
	local place = newPlace()
	local players = {}
	for index = 1, 13 do
		players[index] = place:join(`Player{index}`, { UserId = 100 + index })
	end
	-- Three of them move at 24 studs/s where 16 is set. Nobody who could be asked is here.
	play(place, players, 1260, function(player)
		if player.UserId <= 103 then
			same(add(place, player, "Speed", { Band = 1.5, Numbers = { 24, 18 } }), false)
		end
	end)
	local Calibration = place:module("AntiCheat.Calibration")
	same(
		Calibration.GetQuestion("Speed"),
		"3 trusted players moved at about 24 studs/s; allowed is 18. Feature of your game, or cheating?"
	)
	place:arm("Speed")
	same(add(place, players[1], "Speed", { Band = 1.5 }), false)
	same(total(place, players[1]), 0)
	same(add(place, players[1], "Speed", { Band = 2.5 }), true)

	local function countQuestions(player)
		local count = 0
		for _, toast in toasts(place, player) do
			count += if string.find(toast.Text, "Feature of your game", 1, true) then 1 else 0
		end
		return count
	end
	local mia, ann = place:join("Mia", { UserId = 3 }), place:join("Ann", { UserId = 1 })
	place.world:run(7)
	same(countQuestions(ann), 1)
	same(countQuestions(mia), 0)
	local adam = place:join("Adam", { UserId = 2 })
	place.world:run(7)
	same(countQuestions(adam), 0)
	place.world:assertNoErrors()
end)

test("what a server learned is there for the next one, without anybody's ID", function()
	local options = { datastores = {}, gameId = 9, placeId = 77 }
	local place = newPlace(table.clone(options))
	local bob = place:join("Bob", { UserId = 987654 })
	play(place, { bob }, 1260)
	local Calibration = place:module("AntiCheat.Calibration")
	local ok = place.world:await(function()
		return Calibration.SetMode("Rise", "notice")
	end)
	same(ok, true)
	place.world:shutdown()
	local saved = place.world:await(function()
		return select(2, place:module("Store").Get("anticheat/77"))
	end)
	same(saved.Checks.Speed.Teachers, 1)
	local function search(value)
		assert(not string.find(tostring(value), "987654", 1, true), "a user ID was saved")
		if type(value) == "table" then
			for key, entry in value do
				search(key)
				search(entry)
			end
		end
	end
	search(saved)

	options.datastores = place.world.datastores or options.datastores
	local second = newPlace(options)
	second.world:run(1)
	local status = second:module("AntiCheat.Calibration").GetStatus("Speed")
	same(status.Teachers, 1)
	same(second:module("AntiCheat.Calibration").GetMode("Rise"), "notice")
end)

test("a change that can't be saved still holds here, and is saved later", function()
	local place = newPlace({ gameId = 9, placeId = 78 })
	local Calibration = place:module("AntiCheat.Calibration")
	place.world:run(1)
	place.world.failDataStores = true
	local ok = place.world:await(function()
		return Calibration.SetMode("Speed", "watch")
	end)
	same(ok, false)
	same(Calibration.GetMode("Speed"), "watch")
	place.world:clearErrors()
	place.world.failDataStores = nil
	same(
		place.world:await(function()
			return Calibration.SetMode("Rise", "notice")
		end),
		true
	)
	local saved = place.world:await(function()
		return select(2, place:module("Store").Get("anticheat/78"))
	end)
	same(saved.Modes.Speed, "watch")
	same(saved.Modes.Rise, "notice")
end)

------------------------------------------------------------------------------------------ mass-fire

--- Lets somebody have played for a few minutes. Their account is a year old unless a test says something else.
local function settle(place, player)
	for _ = 1, 3 do
		place:module("AntiCheat.Calibration").NoteActive(player, 60)
	end
	return player
end

test("a check that goes off for many at once is suspended, with its points on hold", function()
	local place = newPlace()
	place:arm()
	local ann, mia = place:join("Ann", { UserId = 1 }), place:join("Mia", { UserId = 3 })
	local players = {}
	for index = 1, 5 do
		players[index] = settle(place, place:join(`Player{index}`, { UserId = 100 + index }))
	end
	local Calibration, Score = place:module("AntiCheat.Calibration"), place:module("AntiCheat.Score")
	add(place, players[1], "Reach")
	for _ = 1, 3 do
		same(add(place, players[1], "Speed"), true)
	end
	same(add(place, players[2], "Speed"), true)
	same(add(place, players[3], "Speed"), false, "the third")
	same(Calibration.GetStatus("Speed").Suspended, true)
	same(Calibration.Allows("Speed", "notice"), false)
	near(total(place, players[1]), 8, 0.01, "only the other check")
	local _, _, frozen = Score.Sum(Score.Find(101))
	assert(frozen > 15, "kept")
	place.world:run(1)
	-- Everyone who gets alerts, with the names, since only somebody who looks can tell whether they did it together.
	for _, member in { ann, mia } do
		local said = toasts(place, member)
		local text = said[#said].Text
		assert(string.find(text, '"Too fast" went off for 3 players', 1, true), text)
		assert(string.find(text, "Player1, Player2, Player3", 1, true), text)
	end

	wait(place, 1860)
	same(Calibration.GetStatus("Speed").Suspended, false)
	-- The second time in a day it takes longer, but not for ever.
	local function again()
		for index = 1, 3 do
			add(place, settle(place, players[index]), "Speed")
		end
	end
	again()
	wait(place, 5 * 3600, 30)
	same(Calibration.GetStatus("Speed").Suspended, true)
	wait(place, 3700, 30)
	same(Calibration.GetStatus("Speed").Suspended, false, "after six hours")
	again()
	same(Calibration.GetStatus("Speed").Suspended, true)
	place.world:await(function()
		return Calibration.Arm("Speed")
	end)
	same(Calibration.GetStatus("Speed").Suspended, false)
	place.world:assertNoErrors()
end)

test("a few accounts that were made for it can't suspend a check", function()
	local place = newPlace()
	place:arm()
	local Calibration = place:module("AntiCheat.Calibration")
	local bob = settle(place, place:join("Bob"))
	for index = 1, 9 do
		settle(place, place:join(`Player{index}`))
	end
	-- What a device can really do: be at a place that is none, once, and leave.
	for index = 1, 3 do
		local eve = place:join(`Eve{index}`, { AccountAge = 0 })
		place.world:run(1)
		eve.Character.HumanoidRootPart.CFrame = Harness.types.CFrame.new(0 / 0, 0, 0)
		place.world:run(0.5)
		assert(place:count("Invalid", eve) > 0, "it wasn't seen")
		place.world:removePlayer(eve)
	end
	same(Calibration.GetStatus("Invalid").Suspended, false, "Invalid")
	same(add(place, bob, "Invalid"), true, "it still counts")

	local lastId = 9000
	local function goesOff(check, count, age, isPlaying, isLeaving)
		for index = 1, count do
			lastId += 1
			local player = place:join(`Mallory{index}`, { UserId = lastId, AccountAge = age })
			if isPlaying then
				settle(place, player)
			end
			add(place, player, check)
			if isLeaving then
				place.world:removePlayer(player)
			end
		end
		local isSuspended = Calibration.GetStatus(check).Suspended
		for index = 1, count do
			local player = place.world.game:GetService("Players"):FindFirstChild(`Mallory{index}`)
			if player then
				place.world:removePlayer(player)
			end
		end
		return isSuspended
	end
	same(goesOff("Speed", 5, 29, true), false, "new accounts")
	same(goesOff("Rise", 5, 365, false), false, "who have only just come")
	same(goesOff("Hover", 5, 365, true, true), false, "who are gone")
	same(goesOff("Step", 3, 365, true), true, "three who play here")
	-- No honest player is known to set these off, so it takes more of them.
	same(goesOff("Flood", 4, 365, true), false, "four")
	same(goesOff("Direction", 5, 365, true), true, "five")
	-- What the game's own scripts report acts from the start too, but they can be wrong about everyone.
	same(goesOff("Report", 3, 365, true), true, "reports")
	place.world:assertNoErrors({ allowWarnings = true })
end)

test("when half of the server sets off a check, it doesn't matter who they are", function()
	local place = newPlace()
	place:arm()
	for index = 1, 6 do
		settle(place, place:join(`Player{index}`))
	end
	local Calibration = place:module("AntiCheat.Calibration")
	for index = 1, 6 do
		same(Calibration.GetStatus("Speed").Suspended, false, `{index - 1} new ones`)
		local new = place:join(`New{index}`, { AccountAge = 1 })
		add(place, new, "Speed")
		add(place, new, "Invalid")
	end
	same(Calibration.GetStatus("Speed").Suspended, true, "six of twelve")
	same(Calibration.GetStatus("Invalid").Suspended, false, "what only cheats do")
end)

test("two cheaters, or three of many, don't suspend a check", function()
	local place = newPlace()
	place:arm()
	local players = {}
	for index = 1, 16 do
		players[index] = settle(place, place:join(`Player{index}`))
	end
	for index = 1, 3 do
		same(add(place, players[index], "Rise"), true)
	end
	same(add(place, players[4], "Rise"), false)
end)

-------------------------------------------------------------------------------------------- notices

test("staff hear of a high score in the server's words, and the player doesn't", function()
	local place = newPlace()
	place:arm()
	local mia, bob = place:join("Mia", { UserId = 3 }), place:join("Bob")
	place.world:run(1)
	local Score = place:module("AntiCheat.Score")
	add(place, bob, "Rise", { Strength = 2 })
	place.world:run(1)
	same(#toasts(place, mia), 0, "one incident")
	for _ = 1, 4 do
		add(place, bob, "Speed", { Numbers = { 31, 18 } })
	end
	Score.NoteOutcome(bob, "back")
	place.world:run(1)
	local said = toasts(place, mia)
	same(#said, 1)
	same(said[1].Title, "Bob may be cheating")
	same(said[1].Text, "Flying up: 30 studs up where 8 is possible, and one other thing.")
	same(said[1].IsUrgent, true)
	local logged = place:module("Log").Read("anticheat", 5)[1].Text
	assert(
		string.find(
			logged,
			"^Flying up: 30 studs up where 8 is possible; too fast: 31 studs/s where 18 is possible, 4 times in a minute%. Score %d+%. Put back once%.$"
		),
		logged
	)
	same(said[1].UserId, bob.UserId)
	same(#toasts(place, bob), 0)
	same(place:module("Log").Read("anticheat", 5)[1].Name, "Bob")

	-- Going on isn't told every time.
	for _ = 1, 20 do
		add(place, bob, "Speed")
		wait(place, 5)
	end
	assert(#toasts(place, mia) <= 3, #toasts(place, mia))
	same(#toasts(place, bob), 0)
	place.world:assertNoErrors()
end)

test("several notices about one player within a minute become one, and can be turned off", function()
	local place = newPlace()
	local mia, ann = place:join("Mia", { UserId = 3 }), place:join("Ann", { UserId = 1 })
	local bob = place:join("Bob")
	place.world:run(1)
	local Notices = place:module("AntiCheat.Notices")
	add(place, bob, "Direction")
	place.world:run(0.5)
	same(#toasts(place, mia), 1)
	add(place, bob, "Direction")
	add(place, bob, "Report", { Points = 5, Label = "sold an item twice" })
	wait(place, 30)
	same(#toasts(place, mia), 1)
	Notices.SetAlerts(ann, false)
	wait(place, 35)
	same(#toasts(place, mia), 2)
	same(#toasts(place, ann), 1)
	local second = toasts(place, mia)[2]
	same(toasts(place, mia)[1].Title, "Bob did something odd")
	same(toasts(place, mia)[1].IsUrgent, false)
	same(second.Title, "Bob may be cheating")
	same(second.IsUrgent, true)
	assert(string.find(second.Text, ", and one other thing.", 1, true), second.Text)
	local logged = place:module("Log").Read("anticheat", 1)[1].Text
	assert(string.find(logged, "sold an item twice", 1, true), logged)
	-- Staff who are found themselves aren't told.
	add(place, mia, "Direction")
	place.world:run(0.5)
	same(#toasts(place, mia), 2)
end)

test("somebody who is put back twice is told that they were moved", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob")
	local Score = place:module("AntiCheat.Score")
	add(place, bob, "Speed")
	Score.NoteOutcome(bob, "back")
	place.world:run(0.2)
	same(#toasts(place, bob), 0)
	Score.NoteOutcome(bob, "back")
	Score.NoteOutcome(bob, "back")
	place.world:run(0.2)
	same(#toasts(place, bob), 1)
	same(toasts(place, bob)[1].Text, "You were moved back.")
	-- Somebody who can't move is told each time.
	for _ = 1, 2 do
		Score.NoteOutcome(bob, "held")
	end
	place.world:run(0.2)
	same(#toasts(place, bob), 3)
	assert(string.find(toasts(place, bob)[3].Text, "stopped for a moment", 1, true))
end)

test("staff hear that somebody goes on although nothing stops them, but not all the time", function()
	local place = newPlace()
	place:arm()
	local mia, bob = place:join("Mia", { UserId = 3 }), place:join("Bob")
	place.world:run(1)
	local Notices = place:module("AntiCheat.Notices")
	Notices.TellSpent(bob)
	Notices.TellSpent(bob)
	place.world:run(0.5)
	same(#toasts(place, mia), 1)
	same(toasts(place, mia)[1].Title, "Bob")
	assert(string.find(toasts(place, mia)[1].Text, "Only a kick stops them", 1, true))
	wait(place, 310)
	Notices.TellSpent(bob)
	place.world:run(0.5)
	same(#toasts(place, mia), 2)
end)

test("clearing takes the points and keeps what was found", function()
	local place = newPlace()
	place:arm()
	local mia, bob = place:join("Mia", { UserId = 3 }), place:join("Bob")
	place.world:run(1)
	local Score = place:module("AntiCheat.Score")
	for _ = 1, 6 do
		add(place, bob, "Rise", { Strength = 2 })
	end
	place.world:run(1)
	same(#toasts(place, mia), 1)
	place:module("AntiCheat.Staff").Clear(bob, mia)
	near(total(place, bob), 0, 1e-6)
	local record = Score.Find(bob.UserId)
	same(#record.Entries, 1)
	same(record.Entries[1].IsCleared, true)
	same(record.Entries[1].Left, 0)
	same(record.Cleared.By, "Mia")
	-- What comes next is counted from the start, beside the old one, and staff hear of it again.
	for _ = 1, 6 do
		add(place, bob, "Rise", { Strength = 2 })
	end
	place.world:run(1)
	assert(total(place, bob) > 30, total(place, bob))
	same(#record.Entries, 2)
	same(record.Entries[2].IsCleared, false)
	same(#toasts(place, mia), 2)
	place.world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- kicks

local KICKING = { Speed = "kick", Rise = "kick", Arguments = "kick", Direction = "kick", Reach = "kick" }

--- Gives a player a high score from two kinds of signs.
local function makeCheater(place, player)
	for _ = 1, 30 do
		add(place, player, "Rise")
	end
	for _ = 1, 4 do
		add(place, player, "Arguments")
	end
end

test("a score of two kinds kicks, after a second look", function()
	local place = newPlace(setModes(KICKING))
	place:arm()
	local mia, bob = place:join("Mia", { UserId = 3 }), place:join("Bob", { UserId = 60 })
	place.world:run(1)
	makeCheater(place, bob)
	assert(total(place, bob) >= 85, total(place, bob))
	place.world:run(4)
	same(#place.world.kicks, 0)
	place.world:run(7)
	same(#place.world.kicks, 1)
	same(
		place.world.kicks[1].message,
		"You were removed by the game's anti-cheat. If this was a mistake, contact the owner. Code K-10."
	)
	place.world:run(1)
	local said = toasts(place, mia)
	same(said[#said].Title, "Bob")
	assert(string.find(said[#said].Text, "Was removed with code K-10", 1, true), said[#said].Text)

	local saved = place.world:await(function()
		return select(2, place:module("Store").Get("user/60"))
	end)
	same(saved.AntiCheat.Code, "K-10")
	near(saved.AntiCheat.Until - saved.AntiCheat.At, 30 * 86400, 1)
	local count = 0
	for _ in saved.AntiCheat do
		count += 1
	end
	same(count, 3, "only code and dates")
	place.world:assertNoErrors()
end)

test("no single kind of evidence kicks, however much there is", function()
	local place = newPlace(setModes(KICKING))
	place:arm()
	for id in KICKING do
		local player = place:join(`Only{id}`)
		for _ = 1, 60 do
			add(place, player, id)
		end
	end
	place.world:run(12)
	same(#place.world.kicks, 0)
end)

test("what a device says never helps to kick", function()
	local place = newPlace(setModes(KICKING))
	local Checks = place:module("AntiCheat.Checks")
	for id in Checks.All do
		Checks.LiveTested[id] = true
	end
	place:arm()
	local bob = place:join("Bob")
	for _ = 1, 30 do
		add(place, bob, "Rise")
		add(place, bob, "C1")
		add(place, bob, "Forged")
	end
	assert(total(place, bob) >= 105, total(place, bob))
	place.world:run(12)
	same(#place.world.kicks, 0)
end)

test("checks that may only correct don't lead to a kick, which is how Keystone comes", function()
	local place = newPlace()
	place:arm()
	local bob = place:join("Bob")
	makeCheater(place, bob)
	place.world:run(12)
	same(#place.world.kicks, 0)
	local Actions, Score = place:module("AntiCheat.Actions"), place:module("AntiCheat.Score")
	same(Actions.IsPossible(), false)
	same(Actions.GetProgress(Score.Find(bob.UserId)).Points, 0)
end)

test("a suspended check doesn't count for a kick either", function()
	local place = newPlace(setModes(KICKING))
	place:arm()
	local bob = place:join("Bob")
	local others = { settle(place, place:join("Cid")), settle(place, place:join("Dan")) }
	makeCheater(place, settle(place, bob))
	for _, other in others do
		add(place, other, "Rise")
	end
	place.world:run(12)
	same(#place.world.kicks, 0)
end)

test("movement alone kicks only when Config says so", function()
	local place = newPlace({
		configure = function(config)
			config.AntiCheat.KickForMovement = true
		end,
	})
	place:arm()
	local bob, cid = place:join("Bob"), place:join("Cid")
	for _ = 1, 30 do
		add(place, bob, "Rise")
	end
	for _ = 1, 4 do
		add(place, cid, "Rise")
	end
	place.world:run(12)
	same(#place.world.kicks, 1)
	same(place.world.kicks[1].Name, "Bob")
end)

test("the decider can stop a kick, and can't break one", function()
	local answers = {
		{
			function()
				return false
			end,
			0,
		},
		{
			function()
				return true
			end,
			1,
		},
		{ function() end, 1 },
		{
			function()
				error("broken on purpose")
			end,
			1,
		},
	}
	for index, case in answers do
		local place = newPlace()
		local bob = place:join("Bob")
		local Actions = place:module("AntiCheat.Actions")
		Actions.SetDecider(case[1])
		local kicked = place.world:await(function()
			return Actions.Kick(bob, "K-11")
		end)
		same(kicked, case[2] == 1, `case {index}`)
		same(#place.world.kicks, case[2], `case {index}`)
	end
	-- One that never answers
	local place = newPlace()
	local bob = place:join("Bob")
	local Actions = place:module("AntiCheat.Actions")
	Actions.SetDecider(function()
		place.world:env().task.wait(30)
		return false
	end)
	local before = place:clock()
	same(
		place.world:await(function()
			return Actions.Kick(bob, "K-11")
		end),
		true
	)
	near(place:clock() - before, 1, 0.2)
end)

--- Kicks somebody who has just joined, and returns how that ended.
local function kick(place, player, code)
	place.world:run(1)
	local Actions = place:module("AntiCheat.Actions")
	local result = place.world:await(function()
		return Actions.Kick(player, code)
	end)
	place.world:run(1)
	return result
end

test("the second K-10 in 30 days bans when Config says so, and nothing else does", function()
	for _, isOn in { true, false } do
		local place = newPlace({
			configure = function(config)
				config.AntiCheat.Ban = isOn
			end,
		})
		local bans = 0
		local Moderation = place:module("Services.Moderation")
		local ban = Moderation.Ban
		Moderation.Ban = function(executor, user, reason, seconds)
			bans += 1
			same(executor, nil)
			same(seconds, 7 * 86400)
			return ban(executor, user, reason, seconds)
		end
		same(kick(place, place:join("Bob", { UserId = 60 }), "K-11"), true)
		same(kick(place, place:join("Bob", { UserId = 60 }), "K-10"), true)
		same(bans, 0)
		same(kick(place, place:join("Bob", { UserId = 60 }), "K-10"), true)
		same(bans, if isOn then 1 else 0)
		place.world:assertNoErrors()
	end
end)

test("a kick is forgotten after 30 days", function()
	local place = newPlace()
	local Moderation = place:module("Services.Moderation")
	local record = place.world:await(function()
		place:module("Store").Update("user/60", function()
			return { AntiCheat = { Code = "K-10", At = 5, Until = 10 }, Warnings = {} }
		end)
		return select(2, Moderation.GetRecord(60))
	end)
	same(record.AntiCheat, nil)
end)

test(
	"what is saved of a kick stays when something else about them changes, and is erased with the rest",
	function()
		local place = newPlace()
		local Moderation, Names = place:module("Services.Moderation"), place:module("Names")
		local world = place.world
		local ann = place:join("Ann", { UserId = 61 })
		world:await(Moderation.SaveAntiCheatKick, 60, "K-10", 1000)
		world:await(Moderation.Warn, ann, { UserId = 60, Name = "Bob" }, "Too loud")
		local record = select(2, world:await(Moderation.GetRecord, 60))
		same(record.AntiCheat and record.AntiCheat.Code, "K-10")
		same(#record.Warnings, 1)
		world:await(Moderation.Ban, nil, { UserId = 60, Name = "Bob" }, "Cheating", 7 * 86400)
		record = select(2, world:await(Moderation.GetRecord, 60))
		same(world:await(Names.Of, { record.Ban.By })[record.Ban.By], "Anti-cheat")
		same(record.AntiCheat.Code, "K-10")
		world:await(Moderation.Erase, 60)
		record = select(2, world:await(Moderation.GetRecord, 60))
		same(record.AntiCheat, nil)
		same(record.Ban, nil)
		world:assertNoErrors()
	end
)

test("a device that doesn't answer is removed once a day at most", function()
	local place = newPlace()
	same(kick(place, place:join("Bob", { UserId = 60 }), "K-12"), true)
	same(kick(place, place:join("Bob", { UserId = 60 }), "K-12"), false)
	same(#place.world.kicks, 1)
	assert(string.find(place.world.kicks[1].message, "couldn't check your client", 1, true))
end)

Harness.finish()
