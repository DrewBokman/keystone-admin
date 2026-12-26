--[[
	What staff see of the anti-cheat and what they can do about it: queries, live updates, commands and the log. Asked
	for the way a client would, through the Request remote.
]]
local Harness = require("./Harness")
local Place = require("./Fixtures/anticheat/Place")

local test = Harness.test

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

local STAFF = { owner = 1, admin = 2, moderator = 3, helper = 4 }

--- A place with one member of each role, an ordinary player named Bob, and all checks armed.
local function newPlace(configure)
	local place = Place.new({
		configure = function(config)
			for _, role in config.Roles do
				if STAFF[role.Id] then
					role.Members.Users = { STAFF[role.Id] }
				end
			end
			if configure then
				configure(config)
			end
		end,
	})
	place:arm()
	place.ann = place:join("Ann", { UserId = 1 })
	place.adam = place:join("Adam", { UserId = 2 })
	place.mia = place:join("Mia", { UserId = 3 })
	place.hugo = place:join("Hugo", { UserId = 4 })
	place.bob = place:join("Bob", { UserId = 50 })
	place.world:run(1)
	return place
end

local function request(place, player, kind, payload)
	-- Regains the allowance used by earlier requests.
	place.world:run(0.5)
	return place.world:invokeRemote(player, Harness.remotes(place.world).Request, kind, payload)
end

local function query(place, player, name, params)
	local response = request(place, player, "query", { Name = name, Params = params or {} })
	assert(response.Ok, response.Message)
	return response.Data
end

local function run(place, player, line)
	local response = request(place, player, "run", line)
	assert(response.Ok, response.Message)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

local function succeeds(place, player, line)
	local ok, message = run(place, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message
end

local function fails(place, player, line, expected)
	local ok, message = run(place, player, line)
	assert(not ok, `"{line}" should have failed, but answered: {message}`)
	assert(string.find(message, expected, 1, true), `"{line}" answered "{message}", not "{expected}"`)
end

--- Everything of a kind that the server sent to a player.
local function pushes(place, player, kind)
	local list = {}
	for _, entry in place.world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == kind then
			table.insert(list, entry.arguments[2])
		end
	end
	return list
end

local function add(place, player, check, extra)
	local incident = {
		Player = player,
		Check = check,
		Strength = 1,
		Numbers = if check == "Speed" then { 31, 18 } else { 30, 8 },
		At = place.world:env().os.clock(),
	}
	for key, value in extra or {} do
		incident[key] = value
	end
	return place:module("AntiCheat.Score").Add(incident)
end

local function findCheck(overview, id)
	for _, check in overview.Checks do
		if check.Id == id then
			return check
		end
	end
	error(`{id} is missing`)
end

------------------------------------------------------------------------------------------ who may see

test("nobody without the permission gets any of it, however they ask", function()
	local place = newPlace()
	add(place, place.bob, "Speed")
	for _, player in { place.bob, place.hugo } do
		for _, name in { "acoverview", "acpeople", "acperson" } do
			local response = request(place, player, "query", { Name = name, Params = { UserId = 50 } })
			same(response.Ok, false, name)
			same(response.Data, nil, name)
		end
		for _, line in
			{
				"acstatus",
				"why bob",
				"acalerts off",
				"acclear bob",
				"allow bob",
				"acmode speed off",
				"acanswer speed cheat",
				"doctor",
			}
		do
			fails(place, player, line, "There is no command")
		end
		local catalog = request(place, player, "hello").Catalog
		same(catalog.Queries.acoverview, nil)
		for _, command in catalog.Commands do
			assert(command.Category ~= "Anti-cheat", command.Name)
		end
	end
	-- Moderators look, but change nothing.
	query(place, place.mia, "acoverview")
	for _, line in { "acclear bob", "allow bob", "acmode speed off", "acanswer speed cheat", "doctor" } do
		fails(place, place.mia, line, "There is no command")
	end
	place.world:run(3)
	same(#pushes(place, place.bob, "anticheat"), 0)
	place.world:assertNoErrors()
end)

test("what every client has says nothing about the checks", function()
	local fs = require("@lune/fs")
	local source = fs.readFile("src/Features/AntiCheat/Shared/AntiCheatTypes.luau")
	local Checks = Place.new():module("AntiCheat.Checks")
	for id, check in Checks.All do
		-- Names that are ordinary words can stand in any comment.
		if #id > 5 and id ~= "Report" and id ~= "Invalid" then
			assert(not string.find(source, `"{id}"`, 1, true), id)
		end
		assert(not string.find(source, check.Explain, 1, true), id)
	end
end)

-------------------------------------------------------------------------------------------- overview

test("the overview has every check that exists, and where it stands", function()
	local place = Place.new({ creatorId = 1 })
	local ann = place:join("Ann", { UserId = 1 })
	place.world:run(1)
	local overview = query(place, ann, "acoverview")
	same(overview.IsOn, true)
	same(overview.CanConfigure, true)
	same(overview.Alerts, true)
	same(#overview.Checks, 39)
	for _, check in overview.Checks do
		assert(check.About ~= "" and check.About ~= check.Name, check.Id)
		assert(table.find(check.Modes, check.Mode), check.Id)
		assert(table.find({ "good", "busy", "warning", "off" }, check.Tone), check.Id)
	end
	local speed = findCheck(overview, "Speed")
	same(speed.State, "Learning")
	same(speed.Detail, "0 of 50 players")
	same(speed.Progress, 0)
	same(findCheck(overview, "Arguments").Tone, "good")
	same(findCheck(overview, "Drop").State, "Only watching")
	same(table.concat(findCheck(overview, "Teleport").Modes, " "), "off watch")
	same(#overview.Notes, 1, "that no score can lead to a kick")
	-- The report is made in the background and follows by itself.
	place.world:run(8)
	assert(query(place, ann, "acoverview").Setup, "no setup report")
	place.world:assertNoErrors()
end)

test("only those who may configure it get the setup report", function()
	local place = newPlace()
	query(place, place.ann, "acoverview")
	place.world:run(8)
	assert(query(place, place.adam, "acoverview").Setup)
	local seen = query(place, place.mia, "acoverview")
	same(seen.Setup, nil)
	same(seen.CanConfigure, false)
end)

test("everything answers when the anti-cheat is off", function()
	local place = newPlace(function(config)
		config.AntiCheat.Enabled = false
	end)
	same(add(place, place.bob, "Speed"), false)
	same(query(place, place.ann, "acoverview").IsOn, false)
	same(query(place, place.ann, "acpeople").IsOn, false)
	assert(query(place, place.ann, "acperson", { UserId = 50 }).Problem)
	fails(place, place.ann, "acstatus", "turned off")
	fails(place, place.ann, "why bob", "turned off")
	place.world:run(6)
	place.world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- people

test("the list has everybody over 10 points, the highest first", function()
	local place = newPlace()
	local cid = place:join("Cid", { UserId = 51, DisplayName = "Cidney" })
	local dan = place:join("Dan", { UserId = 52 })
	add(place, place.bob, "Arguments")
	for _ = 1, 3 do
		add(place, cid, "Speed")
	end
	add(place, cid, "Arguments")
	add(place, dan, "Rate", { Strength = 0.5 })
	local people = query(place, place.mia, "acpeople")
	same(#people.People, 2)
	same(people.Others, 1)
	same(people.NoticeAt, 30)
	local first = people.People[1]
	same(first.UserId, 51)
	same(first.DisplayName, "Cidney")
	same(first.Total, 35)
	same(first.Families.Movement, 20)
	same(first.Families.Traffic, 15)
	same(first.Trend, "up")
	same(first.Seen, 4)
	same(first.Notice, 1)
	same(first.Removal, nil)
	same(first.CanManage, false, "a moderator")
	same(query(place, place.adam, "acpeople").People[1].CanManage, true, "an admin")
	same(#query(place, place.mia, "acpeople", { Everyone = true }).People, 3)
	for _, family in people.Families do
		assert(family.Cap > 0 and family.Name ~= "")
	end
end)

test("a trend and a history show where a score goes", function()
	local place = newPlace()
	for _ = 1, 5 do
		add(place, place.bob, "Speed")
	end
	place.world:run(61)
	local person = query(place, place.mia, "acpeople").People[1]
	same(#person.History, 3)
	assert(person.History[1] > person.History[3])
	place.world:run(60)
	same(query(place, place.mia, "acpeople").People[1].Trend, "down")
end)

test("followers are told what changed, until they stop or may not any more", function()
	local place = newPlace()
	query(place, place.mia, "acpeople")
	query(place, place.mia, "acperson", { UserId = 50 })
	place.world:run(6)
	same(#pushes(place, place.mia, "anticheat"), 0, "nothing happened")
	add(place, place.bob, "Arguments")
	place.world:run(1.5)
	local updates = pushes(place, place.mia, "anticheat")
	same(#updates, 1)
	same(updates[1].People.People[1].Total, 15)
	same(updates[1].Details.Timeline[1].Check, "Arguments")
	same(updates[1].Overview, nil)

	-- Fading is told, but not every second.
	place.world:run(30)
	updates = pushes(place, place.mia, "anticheat")
	assert(#updates >= 2 and #updates <= 12, #updates)

	query(place, place.mia, "acpeople", { Follow = false })
	query(place, place.mia, "acperson", { UserId = 50, Follow = false })
	local before = #pushes(place, place.mia, "anticheat")
	add(place, place.bob, "Arguments")
	place.world:run(6)
	same(#pushes(place, place.mia, "anticheat"), before)

	-- Losing the role ends it as well.
	local cid = place:join("Cid", { UserId = 60 })
	place.world:run(1)
	succeeds(place, place.ann, "setrole cid moderator")
	query(place, cid, "acpeople")
	succeeds(place, place.ann, "removerole cid")
	add(place, place.bob, "Arguments")
	place.world:run(6)
	same(#pushes(place, cid, "anticheat"), 0)
	place.world:assertNoErrors()
end)

test("reading about somebody once doesn't change who is followed", function()
	local place = newPlace()
	local cid = place:join("Cid", { UserId = 51 })
	query(place, place.mia, "acpeople")
	query(place, place.mia, "acperson", { UserId = 51, Follow = false })
	add(place, cid, "Arguments")
	place.world:run(2)
	local updates = pushes(place, place.mia, "anticheat")
	same(#updates, 1)
	same(updates[1].Details, nil)
	assert(updates[1].People)
end)

------------------------------------------------------------------------------------------- one person

test("one person has a timeline with numbers, points and what was done", function()
	local place = newPlace()
	local Score = place:module("AntiCheat.Score")
	add(place, place.bob, "Speed", { Numbers = { 25, 18 } })
	add(place, place.bob, "Speed", { Numbers = { 31.44, 17.92 } })
	Score.NoteOutcome(place.bob, "back")
	add(place, place.bob, "Reach")
	add(place, place.bob, "Hover", { Numbers = { 0 / 0 } })
	add(place, place.bob, "Teleport")
	place.world:run(60)
	local details = query(place, place.mia, "acperson", { UserId = 50 })
	same(details.Problem, nil)
	same(#details.Timeline, 4)
	local teleport, hover, reach, speed = table.unpack(details.Timeline)
	same(teleport.Counted, false)
	same(teleport.Why, "this check is only watching")
	same(hover.Measured, nil, "not a number")
	same(reach.Outcome, "refused")
	same(speed.Times, 2)
	same(speed.Text, "31 studs/s where 18 is possible")
	same(speed.Measured, 31.4)
	same(speed.Possible, 17.9)
	same(speed.Unit, "studs/s")
	same(speed.Points, 16)
	assert(speed.Left > 11 and speed.Left < 14, speed.Left)
	same(speed.Outcome, "back")
	same(details.Person.Back, 1)
	same(details.ToNotice.Needed, 30)
	assert(details.ToNotice.Share > 0.5)
	same(details.ToRemoval.IsPossible, false)
	same(details.UserId, 50)
	-- What is needed to say how sure it is, what the number beside it means and how long it counts.
	same(speed.Limit, "possible")
	same(reach.Limit, "allowed")
	same(speed.Sure, 1)
	same(speed.HalfLife, 180)
	same(speed.IsCleared, false)
	place.world:assertNoErrors()
end)

test("it says how far somebody is from being removed", function()
	local place = newPlace(function(config)
		config.AntiCheat.Checks = { Speed = "kick", Arguments = "kick" }
	end)
	for _ = 1, 30 do
		add(place, place.bob, "Speed")
	end
	local distance = query(place, place.mia, "acperson", { UserId = 50 }).ToRemoval
	same(distance.IsPossible, true)
	same(distance.Needed, 80)
	assert(distance.Points > 55 and distance.Points <= 60, distance.Points)
	assert(distance.Share > 0.65 and distance.Share < 0.8, distance.Share)
	same(#distance.Missing, 2)
	assert(string.find(distance.Missing[2], "a second kind of signs", 1, true), distance.Missing[2])
end)

test("unusable user IDs and people nobody knows get an answer", function()
	local place = newPlace()
	for _, userId in { "bob", 1.5, 0 / 0, math.huge, {}, 4711 } do
		assert(query(place, place.mia, "acperson", { UserId = userId }).Problem, tostring(userId))
	end
	assert(query(place, place.mia, "acperson").Problem)
	-- Somebody nothing was ever found about
	local details = query(place, place.mia, "acperson", { UserId = 50 })
	same(details.Person.Total, 0)
	same(#details.Timeline, 0)
	-- And somebody who left
	add(place, place.bob, "Arguments")
	place.world:removePlayer(place.bob)
	details = query(place, place.mia, "acperson", { UserId = 50 })
	same(details.Person.IsHere, false)
	same(#details.Timeline, 1)
	place.world:assertNoErrors()
end)

-------------------------------------------------------------------------------------------- commands

test("acstatus, why and doctor show a list", function()
	local place = newPlace()
	add(place, place.bob, "Speed")
	add(place, place.bob, "Reach")
	succeeds(place, place.mia, "acstatus")
	succeeds(place, place.mia, "why bob")
	succeeds(place, place.ann, "doctor")
	place.world:run(1)
	local lists = pushes(place, place.mia, "listing")
	same(#lists, 2)
	same(#lists[1].Rows, 40, "a line for the devices and one for each check")
	same(lists[1].Rows[1].Label, "Players' devices [client]")
	same(lists[2].Title, "Anti-cheat: Bob")
	same(lists[2].Rows[1].Label, "Score 18")
	same(lists[2].Rows[1].Detail, "Movement 10 of 60, Hits 8 of 40")
	local last = lists[2].Rows[#lists[2].Rows]
	same(last.Label, "Too fast")
	assert(string.find(last.Detail, "31 studs/s where 18 is possible · 10 points, ", 1, true), last.Detail)
	same(#pushes(place, place.ann, "listing"), 1)
	place.world:assertNoErrors()
end)

test("acclear and allow follow the role rules", function()
	local place = newPlace()
	local Movement = place:module("AntiCheat.Movement")
	local allowed, revoked, released = 0, 0, 0
	Movement.Allow = function(player, key, limits)
		same(player.UserId, 50)
		same(key, "staff")
		same(limits.Any, true)
		allowed += 1
	end
	Movement.Revoke = function()
		revoked += 1
	end
	Movement.Release = function()
		released += 1
	end
	add(place, place.bob, "Arguments")
	assert(string.find(succeeds(place, place.adam, "acclear bob"), "Bob", 1, true))
	same(place:module("AntiCheat.Score").Get(place.bob).Total, 0)
	same(released, 1)
	fails(place, place.adam, "acclear ann", "")
	fails(place, place.adam, "acclear me", "Somebody else")
	fails(place, place.adam, "allow me", "Somebody else")
	fails(place, place.adam, "allow bob 61", "60")

	succeeds(place, place.adam, "allow bob 2")
	same(allowed, 1)
	local details = query(place, place.mia, "acperson", { UserId = 50 })
	assert(details.Person.AllowedUntil)
	assert(string.find(details.Allowed[1], "by Adam", 1, true), details.Allowed[1])
	-- Rejoining keeps it, and it ends by itself.
	place.world:removePlayer(place.bob)
	place.bob = place:join("Bob", { UserId = 50 })
	same(allowed, 2)
	place.world:run(125)
	same(revoked, 1)
	same(query(place, place.mia, "acperson", { UserId = 50 }).Person.AllowedUntil, nil)

	succeeds(place, place.adam, "allow bob")
	assert(string.find(succeeds(place, place.adam, "allow bob 0"), "checked again", 1, true))
	same(revoked, 2)
	place.world:assertNoErrors()
end)

test("acmode changes a check for the place, within its limits", function()
	local place = newPlace()
	local Calibration = place:module("AntiCheat.Calibration")
	succeeds(place, place.adam, "acmode speed watch")
	same(Calibration.GetMode("Speed"), "watch")
	same(add(place, place.bob, "Speed"), false)
	local speed = findCheck(query(place, place.mia, "acoverview"), "Speed")
	same(speed.Mode, "watch")
	same(speed.DefaultMode, "correct")
	same(speed.IsChanged, true)
	succeeds(place, place.adam, "acmode speed default")
	same(Calibration.GetMode("Speed"), "correct")
	fails(place, place.adam, "acmode teleport correct", "hasn't been tried")
	fails(place, place.adam, "acmode tools kick", '"correct" at most')
	fails(place, place.adam, "acmode drop on", "can only count")
	fails(place, place.adam, "acmode sped off", "check needs to be one of")
	fails(place, place.adam, "acmode c1 kick", '"notice" at most')
	fails(place, place.adam, "acmode speed ban", "mode needs to be one of")
end)

test("the scripts on devices can be turned off and on, and staff see what they do", function()
	local place = newPlace()
	place.world:run(2)
	local overview = query(place, place.adam, "acoverview")
	same(overview.Devices.IsOn, true)
	same(overview.Devices.CanSwitch, true)
	same(query(place, place.mia, "acoverview").Devices.CanSwitch, false)
	same(overview.Devices.Total, #place.world:service("Players"):GetPlayers())
	assert(string.find(overview.Devices.Text, `0 of {overview.Devices.Total} devices answer.`, 1, true))
	local device = query(place, place.mia, "acperson", { UserId = 50 }).Device
	same(device.Tone, "neutral")
	same(#device.Scripts, 4)
	same(device.Scripts[4].Text, "Is sent a minute after joining")
	succeeds(place, place.mia, "why bob")
	place.world:run(1)
	local lists = pushes(place, place.mia, "listing")
	local labels = {}
	for _, row in lists[#lists].Rows do
		labels[row.Label] = row.Detail
	end
	same(labels["Their device"], device.Text)
	assert(string.find(labels["Scripts there"], "Link: ", 1, true))

	fails(place, place.mia, "acmode client off", "")
	fails(place, place.adam, "acmode client kick", 'only be "on" or "off"')
	assert(string.find(succeeds(place, place.adam, "acmode client off"), "still checked", 1, true))
	place.world:run(1)
	overview = query(place, place.adam, "acoverview")
	same(overview.Devices.IsOn, false)
	assert(string.find(overview.Devices.Text, "Turned off", 1, true))
	same(query(place, place.mia, "acperson", { UserId = 50 }).Device, nil)
	succeeds(place, place.adam, "acmode client on")
	same(query(place, place.adam, "acoverview").Devices.IsOn, true)
	place.world:assertNoErrors()

	local off = newPlace(function(config)
		config.AntiCheat.Client = false
	end)
	same(query(off, off.adam, "acoverview").Devices, nil)
	fails(off, off.adam, "acmode client on", "Config.luau")
end)

test("a check can be armed by hand, in every server", function()
	local shared = {}
	local place = Place.new({ creatorId = 1, gameId = 5, placeId = 6, datastores = shared })
	local ann, bob = place:join("Ann", { UserId = 1 }), place:join("Bob")
	place.world:run(1)
	same(add(place, bob, "Speed"), false)
	assert(string.find(succeeds(place, ann, "acmode speed on"), 'acts now, with the mode "correct"', 1, true))
	same(add(place, bob, "Speed"), true)
	place.world:assertNoErrors()
end)

test("acanswer needs a question", function()
	local place = newPlace()
	fails(place, place.adam, "acanswer speed feature", "no open question")
	local Learning, Calibration = place:module("AntiCheat.Learning"), place:module("AntiCheat.Calibration")
	-- Three teachers who went through walls, among many
	place.world:await(function()
		return place:module("Store").Update(`anticheat/{place.world.game.PlaceId}`, function()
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
	local walls = findCheck(query(place, place.mia, "acoverview"), "Walls")
	same(walls.Question, "3 trusted players went through walls. Feature of your game, or cheating?")
	same(walls.Tone, "warning")
	same(add(place, place.bob, "Walls"), false)
	assert(
		string.find(succeeds(place, place.adam, "acanswer walls cheat"), '"Through walls" acts now', 1, true)
	)
	same(add(place, place.bob, "Walls"), true)
	fails(place, place.adam, "acanswer walls cheat", "no open question")
	place.world:assertNoErrors()
end)

test("acalerts only changes it for whoever asks", function()
	local place = newPlace()
	succeeds(place, place.mia, "acalerts off")
	same(query(place, place.mia, "acoverview").Alerts, false)
	add(place, place.bob, "Direction")
	place.world:run(1)
	same(#pushes(place, place.mia, "toast"), 0)
	same(#pushes(place, place.adam, "toast"), 1)
	succeeds(place, place.mia, "acalerts on")
	same(query(place, place.mia, "acoverview").Alerts, true)
end)

test("the log has what was found and who did what, for those who may see it", function()
	local place = newPlace()
	add(place, place.bob, "Direction")
	place.world:run(1)
	succeeds(place, place.adam, "acclear bob")
	local log = query(place, place.mia, "logs", { Kind = "anticheat" })
	same(log.Kind, "anticheat")
	assert(table.find(log.Kinds, "anticheat"))
	same(log.Entries[1].Text, "Score cleared by Adam")
	same(log.Entries[1].Ok, nil)
	assert(string.find(log.Entries[2].Text, "Called a server remote: one that only the server uses", 1, true))
	same(log.Entries[2].Name, "Bob")

	local other = newPlace(function(config)
		for _, role in config.Roles do
			if role.Id == "moderator" then
				role.Permissions = { "logs.*" }
			end
		end
	end)
	log = query(other, other.mia, "logs", { Kind = "anticheat" })
	same(#log.Entries, 0)
	same(table.find(log.Kinds, "anticheat"), nil)
end)

Harness.finish()
