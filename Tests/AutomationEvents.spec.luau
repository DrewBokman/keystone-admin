--[[
	Scheduled events: when they run, with whose rights, what can be in them, and what happens when one fails, when its
	author loses the role, or when a server stood still.
]]

local Harness = require("./Harness")
local Sandbox = require("./Harness/Sandbox")
local Server = require("./AutomationServer")

local test = Harness.test
local start, succeed, refuse, query = Server.start, Server.succeed, Server.refuse, Server.query

--- Wednesday, 1 January 2025, 12:00 UTC.
local NOON = 1735732800

local function contains(text, part)
	assert(type(text) == "string" and string.find(text, part, 1, true), `"{text}" does not contain "{part}"`)
end

local function equal(actual, expected, what)
	assert(actual == expected, `{what or "value"}: expected {expected}, got {actual}`)
end

local function getEvent(world, player, name)
	return Server.find(query(world, player, "events").Events, "Name", name)
end

--- Lets time pass in big steps, as nothing here goes by frames.
local function pass(world, seconds)
	world:run(seconds, 1)
end

local function loadWhen(world)
	return world:awaitAs(world.server, function()
		return Sandbox.require(
			world.server,
			world.game.ServerScriptService.Keystone.Features.Automation.Shared.When
		)
	end)
end

test("times are read, written and worked out", function()
	local When = loadWhen(start())
	for text, expected in
		{
			["every 60"] = "every 60",
			["Every 2h"] = "every 120",
			["every 60 minutes"] = "every 60",
			["after 1"] = "after 1",
			["at 8:05"] = "at 08:05",
			["at 6:30 PM"] = "at 18:30",
			["at 6 PM"] = "at 18:00",
			["at 12am mon"] = "at 00:00 mon",
			["at 12:05am mon"] = "at 00:05 mon",
			["at 18:30 Mon, friday"] = "at 18:30 mon,fri",
			["at 18:30 sun,mon,tue,wed,thu,fri,sat"] = "at 18:30",
		}
	do
		equal(When.Format((When.Parse(text))), expected, text)
	end
	for _, text in
		{
			"",
			"every",
			"every 4",
			"every 1441",
			"every nan",
			"every 1.5",
			"every 60s",
			"at 24:00",
			"at 12:60",
			"at 12",
			"at 12:00 noday",
			"at 12:00 m",
			"at 13:00 pm",
			"at 0:10 am",
			"at 6:30 pmx",
			"after 0",
			"never 5",
		}
	do
		local when, problem = When.Parse(text)
		assert(not when and #problem > 0, `"{text}" should not be read`)
	end
	local function next(text, after, startedAt, from)
		return When.Next((When.Parse(text)), after, startedAt or NOON, from)
	end
	equal(next("every 60", NOON), NOON + 3600)
	equal(next("every 60", NOON + 3600), NOON + 7200)
	equal(next("every 60", NOON + 9000), NOON + 10800, "what was missed doesn't come back")
	equal(next("after 10", NOON), NOON + 600)
	equal(next("after 10", NOON + 600), nil)
	equal(next("at 12:00", NOON), NOON + 86400)
	equal(next("at 12:01", NOON), NOON + 60)
	equal(next("at 11:00 wed", NOON), NOON + 7 * 86400 - 3600)
	equal(next("at 11:00 thu", NOON), NOON + 86400 - 3600)
	equal(next("at 11:00 sun", NOON), NOON + 4 * 86400 - 3600)

	-- The same moment elsewhere, with the day before or after.
	equal(When.Format(When.Shift((When.Parse("at 23:30 mon")), 120)), "at 01:30 tue")
	equal(When.Format(When.Shift((When.Parse("at 00:30 sun")), -570)), "at 15:00 sat")
	equal(
		When.Format(When.Shift(When.Shift((When.Parse("at 00:30 sun,wed")), -570), 570)),
		"at 00:30 sun,wed"
	)
	equal(When.Describe((When.Parse("at 18:30 mon,tue,wed,thu,fri"))), "Weekdays at 18:30")
	equal(When.Describe((When.Parse("at 18:30 mon,sun"))), "Mondays and Sundays at 18:30")
	equal(When.Describe((When.Parse("every 90"))), "Every 1 hour 30 minutes")
	equal(When.Describe((When.Parse("every 60"))), "Every hour")
	equal(When.Describe((When.Parse("after 10"))), "10 minutes after a server starts")
end)

test("an event runs by itself, again and again, and says when next", function()
	local world, people = start({ startTime = NOON })
	contains(
		succeed(world, people.olga, 'saveevent new 0 Fireworks "every 5" no fireworks'),
		"Every 5 minutes"
	)
	local event = getEvent(world, people.olga, "Fireworks")
	assert(math.abs(event.Next - (NOON + 300)) <= 3, "the first time isn't 5 minutes later")
	equal(event.Last, nil)
	pass(world, 290)
	equal(Server.count(world, people.olga, "fireworks"), 0)
	pass(world, 14)
	equal(Server.count(world, people.olga, "fireworks"), 1)
	event = getEvent(world, people.olga, "Fireworks")
	assert(event.Last.Ok, event.Last.Text)
	contains(event.Last.Text, "Fireworks start in front of")
	assert(math.abs(event.Next - (NOON + 600)) <= 3)
	pass(world, 300)
	equal(Server.count(world, people.olga, "fireworks"), 2)
	local entry = Server.find(Server.log(world, people.olga), "Text", "fireworks")
	equal(entry.Name, "Olga")
	equal(entry.Note, "Scheduled event: Fireworks")
	world:assertNoErrors()
end)

test("it runs at a time of day and without whoever saved it", function()
	local world, people = start({ startTime = NOON })
	succeed(
		world,
		people.olga,
		'saveevent new 0 "Good night" "at 12:02 wed" no night && wait 5 && announce Good night, all!'
	)
	succeed(world, people.olga, "setrole bob moderator")
	world:removePlayer(people.olga)
	pass(world, 130)
	equal(Server.count(world, people.hugo, "night"), 1)
	local said = Server.pushes(world, people.bob, "announce")
	equal(#said, 1)
	equal(said[1].Text, "Good night, all!")
	pass(world, 300)
	equal(Server.count(world, people.hugo, "night"), 1)
	world:assertNoErrors()
end)

test("a game can begin by itself, and only asks", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Tag "every 5" no tag all 3 classic now')
	refuse(world, people.olga, 'saveevent new 0 Point "every 5" no racepoint', "needs somebody who runs it")
	world:removePlayer(people.olga)
	pass(world, 306)
	local Games = world:require(world.game.ServerScriptService.Keystone.Features.Games.Server.Games)
	assert(Games.IsOn(), "nobody was asked")
	assert(not Games.IsPlaying(people.bob), "somebody was taken along")
	succeed(world, people.bob, "joingame")
	succeed(world, people.hugo, "joingame")
	pass(world, 40)
	assert(Games.IsPlaying(people.bob) and Games.IsPlaying(people.hugo), "the game didn't start")
	assert(not Games.IsPlaying(people.adam), "somebody who didn't answer plays")
	world:assertNoErrors()
end)

test("everyone is everyone below whoever saved it, and themselves", function()
	local world, people = start({
		startTime = NOON,
		configure = function(config)
			config.Roles[1].Members.Users = { 11 }
		end,
	})
	succeed(world, people.olga, 'saveevent new 0 Fast "every 5" no speed all 40')
	pass(world, 310)
	equal(people.adam.Character.Humanoid.WalkSpeed, 40)
	equal(people.olga.Character.Humanoid.WalkSpeed, 40)
	equal(people.cat.Character.Humanoid.WalkSpeed, 16, "another owner")
	world:assertNoErrors()
end)

test("only what makes sense without anybody can be saved", function()
	local world, people = start()
	local olga = people.olga
	succeed(world, olga, "savecommand new 0 show - night && storm")
	succeed(world, olga, "savecommand new 0 shout - announce {text}")
	succeed(world, olga, "savecommand new 0 hurt - kill bob")
	succeed(world, olga, "savecommand new 0 bye - shutdown")
	for steps, expected in
		{
			["heal"] = "Say for whom heal is",
			["heal me"] = '"me" needs somebody who is there',
			["heal bob"] = '"bob" needs somebody who is there',
			["heal @bob"] = "needs somebody who is there",
			["heal all,-bob"] = "needs somebody who is there",
			["heal others"] = "needs somebody who is there",
			["heal nearest"] = "needs somebody who is there",
			["heal friends"] = "needs somebody who is there",
			["heal radius:20"] = "needs somebody who is there",
			["speed {players} 30"] = "Nobody is there to fill in {players}",
			["conga random"] = "Say for whom conga is",
			["kick all"] = "kick needs somebody who runs it",
			["view bob"] = "view needs somebody who runs it",
			["fullbright"] = "fullbright needs somebody who runs it",
			["broadcast Hello"] = "Use announce",
			["shutdown"] = "shutdown asks first",
			["bye"] = "shutdown asks first",
			["hurt"] = "needs somebody who is there",
			["shout Hello"] = "Nobody is there to fill in {text}",
			["dex"] = "for developers",
			["runevent 1"] = "itself",
			["nonsense"] = "no command",
		}
	do
		refuse(world, olga, `saveevent new 0 Test "every 60" no {steps}`, expected)
	end
	refuse(world, olga, 'saveevent new 0 Test "every 1" no night', "from 5 to 1440 minutes")
	refuse(world, olga, 'saveevent new 0 Test "sometimes" no night', "Write when it should run")
	refuse(world, olga, 'saveevent new 0 badword "every 60" no night', "text filter")
	refuse(world, olga, 'saveevent new 0 7 "every 60" no night', "at least one letter")
	equal(#query(world, olga, "events").Events, 0)
	for index, steps in
		{
			"heal all,-staff",
			"heal random",
			"speed #2 30",
			"shutdown Restart",
			"show",
			"bye",
			"smite random && wait 5 && rain",
		}
	do
		succeed(world, olga, `saveevent new 0 Test{index}a "every 60" yes {steps}`)
	end
	world:assertNoErrors()
end)

test("only people with the permission see and change events", function()
	local world, people = start()
	succeed(world, people.olga, 'saveevent new 0 Show "every 60" no night')
	for _, line in
		{
			"events",
			"runevent show",
			"pauseevent show",
			"deleteevent show",
			'saveevent new 0 X "every 60" no night',
		}
	do
		refuse(world, people.adam, line, "")
	end
	local answer = Server.request(world, people.adam, "query", { Name = "events" })
	assert(not answer.Ok)
	assert(not Server.request(world, people.adam, "hello").Catalog.Queries.events)
	assert(Server.request(world, people.adam, "hello").Catalog.Queries.customcommands)
	assert(not Server.request(world, people.mia, "hello").Catalog.Queries.customcommands)
end)

test("an event pauses when whoever saved it lost the right", function()
	local world, people = start({
		startTime = NOON,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					table.insert(role.Permissions, "automation.events")
				end
			end
		end,
	})
	succeed(world, people.olga, "setrole bob admin")
	succeed(world, people.bob, 'saveevent new 0 Show "every 5" no night')
	pass(world, 310)
	equal(Server.count(world, people.olga, "night"), 1)
	succeed(world, people.olga, "removerole bob")
	pass(world, 300)
	equal(Server.count(world, people.olga, "night"), 1)
	local event = getEvent(world, people.olga, "Show")
	contains(event.PausedHere, "Bob may no longer schedule events.")
	equal(event.Next, nil)
	local toasts = Server.pushes(world, people.olga, "toast")
	contains(toasts[#toasts].Text, "Show is paused in this server.")

	-- Whoever saves it again lends it their rights, which have to be enough.
	succeed(world, people.olga, `saveevent {event.Id} {event.Revision} Show "every 5" no night`)
	pass(world, 310)
	equal(Server.count(world, people.olga, "night"), 2)
	event = getEvent(world, people.olga, "Show")
	equal(event.ByName, "Olga")
	equal(event.PausedHere, nil)
	world:assertNoErrors()
end)

test("nobody runs something through an event that they can't use", function()
	local world, people = start({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "helper" then
					table.insert(role.Permissions, "automation.events")
				end
			end
		end,
	})
	succeed(world, people.olga, "savecommand new 0 dark - night")
	succeed(world, people.olga, 'saveevent new 0 Show "every 60" no night')
	succeed(world, people.olga, 'saveevent new 0 Other "every 60" no dark')
	refuse(world, people.hugo, "runevent show", "Show needs night, which you can't use here")
	refuse(world, people.hugo, "runevent other", "Other needs night")
	refuse(world, people.hugo, 'saveevent new 0 Mine "every 60" no night', 'no command "night"')
	refuse(world, people.hugo, 'saveevent new 0 Mine "every 60" no dark', "needs night, which you can't use")
	equal(Server.count(world, people.olga, "night"), 0)
end)

test("a custom command that became risky doesn't run unasked", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, "savecommand new 0 show - night")
	succeed(world, people.olga, 'saveevent new 0 Show "every 5" no show')
	contains(succeed(world, people.olga, "runevent show"), "night")
	local revision = query(world, people.olga, "customcommands").Commands[1].Revision
	succeed(world, people.olga, `savecommand show {revision} show - shutdown`)
	pass(world, 310)
	equal(#world.kicks, 0)
	contains(getEvent(world, people.olga, "Show").PausedHere, "shutdown asks first")
	succeed(world, people.olga, "deletecommand show")
	succeed(world, people.olga, "resumeevent show")
	pass(world, 310)
	contains(getEvent(world, people.olga, "Show").PausedHere, "can't use show any more")
	world:assertNoErrors()
end)

test("an event that keeps failing pauses until somebody lets it go on", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Clear "every 5" no heal %purple')
	pass(world, 610)
	local event = getEvent(world, people.olga, "Clear")
	assert(event.Last and not event.Last.Ok and not event.PausedHere)
	pass(world, 300)
	event = getEvent(world, people.olga, "Clear")
	contains(event.PausedHere, "It failed 3 times in a row: heal:")
	equal(event.Next, nil)
	pass(world, 600)
	equal(Server.count(world, people.olga, "heal %purple"), 3)
	succeed(world, people.olga, "resumeevent clear")
	assert(getEvent(world, people.olga, "Clear").Next)
	pass(world, 310)
	equal(Server.count(world, people.olga, "heal %purple"), 4)
	world:assertNoErrors()
end)

test("an event with nothing to do goes on", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Clean "every 5" no cleartools && respawn dead && day')
	pass(world, 1210)
	local event = getEvent(world, people.olga, "Clean")
	equal(event.PausedHere, nil)
	equal(event.Last.Ok, true)
	equal(Server.count(world, people.olga, "day"), 4)
end)

test("nobody rides on an event by changing a custom command in it", function()
	local world, people = start({
		startTime = NOON,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { 2, 3 }
				end
			end
		end,
	})
	local function revise(player, steps)
		local revision = query(world, people.olga, "customcommands").Commands[1].Revision
		succeed(world, player, `savecommand show {revision} show - {steps}`)
	end
	succeed(world, people.olga, "savecommand new 0 show - night")
	succeed(world, people.olga, 'saveevent new 0 Show "every 5" yes show')
	revise(people.adam, "damage role:admin 50")
	pass(world, 310)
	equal(people.mia.Character.Humanoid.Health, 100, "health")
	contains(getEvent(world, people.olga, "Show").PausedHere, "Adam changed show after this event was saved.")
	-- Deleting it and making another one is the same.
	succeed(world, people.olga, "resumeevent show")
	succeed(world, people.adam, "deletecommand show")
	succeed(world, people.adam, "savecommand new 0 show - damage role:admin 50")
	refuse(world, people.olga, "runevent show", "Adam changed show")
	equal(people.mia.Character.Humanoid.Health, 100, "health")
	-- Changes by whoever saved the event are fine, and so are others once they saved the event again.
	revise(people.olga, "day")
	succeed(world, people.olga, "resumeevent show")
	succeed(world, people.olga, "runevent show")
	equal(Server.count(world, people.olga, "day"), 1)
	revise(people.adam, "night")
	local event = getEvent(world, people.olga, "Show")
	succeed(world, people.olga, `saveevent {event.Id} {event.Revision} Show "every 5" yes show`)
	succeed(world, people.olga, "runevent show")
	equal(Server.count(world, people.olga, "night"), 1)
	world:assertNoErrors()
end)

test("pausing, running now, deleting and bringing back", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Show "every 5" no night && wait 20 && day')
	succeed(world, people.olga, "pauseevent show")
	refuse(world, people.olga, "pauseevent show", "paused already")
	pass(world, 310)
	equal(Server.count(world, people.olga, "night"), 0)
	succeed(world, people.olga, "runevent show")
	refuse(world, people.olga, "runevent show", "running right now")
	equal(getEvent(world, people.olga, "Show").IsRunning, true)
	pass(world, 21)
	equal(Server.count(world, people.olga, "day"), 1)
	succeed(world, people.olga, "resumeevent show")
	succeed(world, people.olga, "runevent show")
	contains(succeed(world, people.olga, "deleteevent show"), "Its number was 1")
	pass(world, 330)
	equal(Server.count(world, people.olga, "day"), 1, "steps after it was deleted")
	-- Commands find events by their name, so there is only one of each.
	succeed(world, people.olga, 'saveevent new 0 show "every 600" no day')
	refuse(world, people.olga, 'saveevent new 0 SHOW "every 600" no day', "already is an event called")
	refuse(world, people.olga, "restoreevent 1", "already is another event")
	succeed(world, people.olga, "deleteevent show")
	succeed(world, people.olga, "restoreevent 1")
	refuse(world, people.olga, "restoreevent 1", "wasn't deleted")
	pass(world, 310)
	equal(Server.count(world, people.olga, "night"), 3)
	world:assertNoErrors()
end)

test("a server that stood still doesn't catch up", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Show "every 5" no night')
	-- One frame that takes half an hour.
	world:step(1800)
	pass(world, 5)
	equal(Server.count(world, people.olga, "night"), 0)
	pass(world, 300)
	equal(Server.count(world, people.olga, "night"), 1)
end)

test("other servers run it as well, and two editors don't overwrite each other", function()
	local first, people = start({ startTime = NOON })
	local second, others = start({ startTime = NOON, datastores = first.datastores, bus = first.bus })
	succeed(first, people.olga, 'saveevent new 0 Show "every 5" no night')
	first:run(1)
	second:run(2)
	local event = getEvent(second, others.olga, "Show")
	succeed(second, others.olga, `saveevent {event.Id} {event.Revision} Show "every 10" no day`)
	refuse(
		first,
		people.olga,
		`saveevent {event.Id} {event.Revision} Show "every 5" no rain`,
		"changed by someone else"
	)
	pass(first, 610)
	equal(Server.count(first, people.olga, "day"), 1)
	-- A server that starts later has it, and one "after" the start only counts there.
	succeed(first, people.olga, 'saveevent new 0 Hello "after 2" no rain')
	pass(first, 130)
	equal(Server.count(first, people.olga, "rain"), 0)
	local third, late = start({ startTime = NOON, datastores = first.datastores })
	pass(third, 130)
	equal(Server.count(third, late.olga, "rain"), 1)
	first:assertNoErrors()
	third:assertNoErrors()
end)

test("a server that missed the message pauses and deletes events all the same", function()
	local first, people = start({ startTime = NOON })
	local second, others = start({ startTime = NOON, datastores = first.datastores, bus = first.bus })
	succeed(first, people.olga, 'saveevent new 0 Show "every 60" no night')
	first:run(1)
	second:run(2)
	equal(getEvent(second, others.olga, "Show").IsPaused, false)
	second.loseMessages = true
	succeed(first, people.olga, "pauseevent Show")
	pass(second, 400)
	equal(getEvent(second, others.olga, "Show").IsPaused, true, "whether it is paused there")
	pass(second, 3600)
	equal(Server.count(second, others.olga, "night"), 0, "how often it ran there")
	succeed(first, people.olga, "deleteevent Show")
	pass(second, 400)
	equal(getEvent(second, others.olga, "Show"), nil)
	first:assertNoErrors()
	second:assertNoErrors()
end)

test("reading the list again doesn't put off what is planned", function()
	local world, people = start({ startTime = NOON })
	succeed(world, people.olga, 'saveevent new 0 Show "every 20" no night')
	pass(world, 1210)
	equal(Server.count(world, people.olga, "night"), 1)
	pass(world, 1200)
	equal(Server.count(world, people.olga, "night"), 2)
	world:assertNoErrors()
end)

test("a warning before a restart ends with everyone out", function()
	local world, people = start({ startTime = NOON })
	succeed(
		world,
		people.olga,
		'saveevent new 0 Restart "at 12:05" yes announce Restart in one minute && wait 60 && shutdown Restart'
	)
	pass(world, 310)
	equal(#world.kicks, 0)
	equal(#Server.pushes(world, people.bob, "announce"), 1)
	pass(world, 60)
	equal(#world.kicks, 6)
	contains(world.kicks[1].message, "Reason: Restart")
	world:assertNoErrors()
end)

Harness.finish()
