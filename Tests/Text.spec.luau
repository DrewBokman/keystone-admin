-- Text that people write for others: one a minute from each person, filtered when it is written and again when
-- it is shown later. And what Keystone says to people it kicks and bans.

local fs = require("@lune/fs")

local Harness = require("./Harness")
local test = Harness.test

local OWNER, ADMIN, MODERATOR, BOB = 1, 2, 3, 10
local STORE = "Keystone_v1/global"
local LIMIT = "Roblox allows one text for others a minute."

local function start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		config.CodeExecution.Enabled = options.code == true
		for _, role in config.Roles do
			if role.Id == "admin" then
				role.Members.Users = { ADMIN }
			elseif role.Id == "moderator" then
				role.Members.Users = { MODERATOR }
			end
		end
		if configure then
			configure(config)
		end
	end
	options.placeId = 4999
	options.users = { { Name = "Gone", UserId = 50 } }
	local world = Harness.new(options)
	world:bootServer()
	local people = {
		olga = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		adam = world:addPlayer({ Name = "Adam", UserId = ADMIN }),
		mia = world:addPlayer({ Name = "Mia", UserId = MODERATOR }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB }),
	}
	world:run(1)
	return world, people
end

local function request(world, player, kind, payload)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function run(world, player, line)
	local results = request(world, player, "run", line).Results
	local last = results[#results]
	return last.Ok, last.Message or "", results
end

local function succeed(world, player, line)
	local ok, message = run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message
end

local function refuse(world, player, line, expected)
	local ok, message = run(world, player, line)
	assert(not ok and string.find(message, expected, 1, true), `"{line}" answered "{message}"`)
end

local function query(world, player, name, params)
	return request(world, player, "query", { Name = name, Params = params }).Data
end

local function pushed(world, player, kind)
	local found = {}
	for _, sent in world.traffic do
		if sent.direction == "client" and sent.player == player.Name and sent.arguments[1] == kind then
			table.insert(found, sent.arguments[2])
		end
	end
	return found
end

local function expect(actual, wanted, what)
	assert(actual == wanted, `{what} is "{actual}", not "{wanted}"`)
end

------------------------------------------------------------------------------------- one text a minute

test("one minute counts for every command that shows typed text", function()
	local lines = {
		"announce Hello",
		"broadcast Hello",
		"message bob Hello",
		"title bob Hello",
		"setwarp Hello",
		"poll Hello?",
		"savescript Hello return 1",
	}
	local world, people = start({ code = true })
	for index, first in lines do
		succeed(world, people.olga, first)
		for _, second in lines do
			if not string.find(first, "^poll") or not string.find(second, "^poll") then
				-- Moving a warp needs no minute.
				refuse(world, people.olga, (string.gsub(second, "^setwarp Hello", `%0{index}`)), LIMIT)
			end
		end
		world:run(61)
		run(world, people.olga, "endpoll")
	end
	succeed(world, people.olga, "announce Hello")
	refuse(world, people.olga, "renamescript Hello Bye", LIMIT)
	refuse(world, people.olga, "copyscript Hello Bye", LIMIT)
	refuse(world, people.olga, "describescript Hello It greets", LIMIT)
	-- Nothing is typed for others here.
	succeed(world, people.olga, "describescript Hello")
	succeed(world, people.olga, "choose a, b")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("joining commands, leaving and settings don't get around the minute", function()
	local world, people = start({
		configure = function(config)
			config.Commands = { announce = { Cooldown = 0 }, title = { Cooldown = 0 } }
		end,
	})
	local ok, message, results = run(world, people.adam, "announce One && announce Two")
	assert(not ok and results[1].Ok and #results == 2, message)
	assert(string.find(message, `{LIMIT} You can send the next one in 60 s.`, 1, true), message)
	refuse(world, people.adam, "title me Two", LIMIT)

	world:removePlayer(people.adam)
	world:run(1)
	local adam = world:addPlayer({ Name = "Adam", UserId = ADMIN })
	world:run(1)
	refuse(world, adam, "announce Two", LIMIT)
	-- Everyone has their own.
	succeed(world, people.olga, "announce Three")
	world:run(50)
	refuse(world, adam, "announce Two", LIMIT)
	world:run(10)
	succeed(world, adam, "announce Two")
	expect(#pushed(world, people.bob, "announce"), 3, "the number of announcements")
	world:assertNoErrors()
end)

test("the minute goes along to another server", function()
	local shared = { datastores = {}, memory = {}, bus = {} }
	local world, people = start(table.clone(shared))
	local other, others = start(table.clone(shared))
	other:removePlayer(others.adam)
	succeed(world, people.adam, "announce One")
	world:run(20)
	other:run(20)
	world:removePlayer(people.adam)
	world:run(1)
	other:run(5)
	local adam = other:addPlayer({ Name = "Adam", UserId = ADMIN })
	other:run(1)
	local ok, message = run(other, adam, "announce Two && title me Two")
	local left = tonumber(string.match(message, "(%d+) s%.$"))
	assert(not ok and left and left > 25 and left < 40, message)
	refuse(other, adam, "title me Two", LIMIT)
	other:run(left)
	succeed(other, adam, "announce Two")
	-- Nobody else has to wait.
	succeed(other, others.olga, "announce Three")
	expect(#pushed(other, others.bob, "announce"), 2, "the number of announcements")
	world:assertNoErrors()
	other:assertNoErrors()
end)

test("a MemoryStore that fails holds nobody up", function()
	local world, people = start()
	world.failing["MemoryStore.GetAsync"] = true
	world.failing["MemoryStore.SetAsync"] = true
	succeed(world, people.adam, "announce One")
	refuse(world, people.adam, "announce Two", LIMIT)
	world:removePlayer(people.adam)
	world:run(1)
	refuse(world, world:addPlayer({ Name = "Adam", UserId = ADMIN }), "announce Two", LIMIT)
	world:assertNoErrors()
end)

test("requests sent at the same time share one minute", function()
	local world, people = start()
	local Dispatcher = world:require(world.game.ServerScriptService.Keystone.Server.Dispatcher)
	local finished = 0
	for index = 1, 5 do
		world.scheduler:spawn(world.server, function()
			Dispatcher.Execute(people.olga, `announce {index}`)
			finished += 1
		end)
	end
	world:run(2)
	expect(finished, 5, "the number of answers")
	expect(#pushed(world, people.bob, "announce"), 1, "the number of announcements")
	world:assertNoErrors()
end)

test("a mistake or a failure doesn't cost the minute", function()
	local world, people = start()
	refuse(world, people.adam, "title nobody Hello", "nobody")
	people.bob.Character.Humanoid.Health = 0
	world:run(0.1)
	refuse(world, people.adam, "title bob Hello", "have a living character")
	refuse(world, people.adam, "message olga Hello", "not below your role")
	refuse(world, people.adam, 'announce "  "', "Write a message first")
	refuse(world, people.adam, "setwarp badword", "does not allow")
	refuse(world, people.adam, "poll What? | One", "2 to 6 options")
	refuse(world, people.adam, "poll |", "Write a question")
	succeed(world, people.olga, "poll First?")
	refuse(world, people.adam, "poll Second?", "There is a poll already")
	world.failing["MessagingService.PublishAsync"] = true
	refuse(world, people.adam, "broadcast Hello", "can't be reached")
	world.failing["MessagingService.PublishAsync"] = nil
	world.failing["TextService"] = true
	refuse(world, people.adam, "announce Hello", "could not be checked by the text filter")
	world.failing["TextService"] = nil
	world.failDataStores = true
	refuse(world, people.adam, "setwarp Tower", "could not be saved")
	world.failDataStores = nil
	succeed(world, people.adam, "announce Hello")
	refuse(world, people.adam, "announce Hello", LIMIT)
	world:assertNoErrors({ allowWarnings = true })
end)

test("a warp can be moved right away, as nobody sees a new text", function()
	local world, people = start()
	succeed(world, people.adam, "setwarp Tower")
	people.adam.Character:PivotTo(people.adam.Character:GetPivot() + Harness.types.Vector3.new(50, 0, 0))
	expect(succeed(world, people.adam, "setwarp Tower"), "Moved Tower to this spot.", "the answer")
	local saved = world.datastores[STORE].warps_4999.value.tower
	assert(saved.X > 40, `the warp is still at {saved.X}`)
	-- Written differently it is a new text.
	refuse(world, people.adam, "setwarp TOWER", LIMIT)

	-- Moving doesn't make a name allowed again.
	local later, others = start({ datastores = world.datastores, filteredWords = { "tower" } })
	expect(succeed(later, others.adam, "setwarp Tower"), "Moved (hidden) to this spot.", "the answer")
	succeed(later, others.olga, "warps")
	expect(pushed(later, others.olga, "listing")[1].Rows[1].Label, "(hidden)", "the name in the list")
	world:assertNoErrors()
	later:assertNoErrors()
end)

test("a copy with a number needs no minute, and one with another name does", function()
	local world, people = start({ code = true })
	succeed(world, people.olga, "savescript Lamp return 1")
	succeed(world, people.olga, 'copyscript Lamp "Lamp 2"')
	succeed(world, people.olga, 'copyscript "Lamp 2" "Lamp 2 2"')
	refuse(world, people.olga, 'copyscript Lamp "Lamp 123"', LIMIT)
	refuse(world, people.olga, 'copyscript Lamp "Hello 3"', LIMIT)
	refuse(world, people.olga, "copyscript Lamp Hello", LIMIT)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("reasons and what Keystone says itself don't need the minute", function()
	local world, people = start()
	succeed(world, people.olga, "announce Hello")
	succeed(world, people.olga, "warn bob spam")
	succeed(world, people.olga, "mute bob 1h spam")
	succeed(world, people.olga, "unmute bob")
	succeed(world, people.olga, "countdown 3")
	succeed(world, people.olga, "kick bob spam")
	succeed(world, people.olga, "ban gone 1d spam")
	succeed(world, people.olga, "shutdown Update")
	assert(string.find(world.kicks[#world.kicks].message, "Reason: Update", 1, true))
end)

test("muted people can't write to others in any way", function()
	local world, people = start()
	succeed(world, people.olga, "mute adam")
	for _, line in
		{
			"announce Hello",
			"broadcast Hello",
			"message bob Hello",
			"title bob Hello",
			"setwarp Tower",
			"poll Hello?",
			"shutdown Hello",
		}
	do
		refuse(world, people.adam, line, "You are muted, so others can't see what you write.")
	end
	world:assertNoErrors()
end)

test("a game that Roblox has limited shows and saves no stopwatches", function()
	local world, people = start()
	world.filterText = function()
		return "\u{23F1}\u{FE0F}\u{23F1}\u{FE0F}\u{23F1}\u{FE0F}"
	end
	refuse(
		world,
		people.adam,
		"announce Hello",
		"Try again in a minute. It ends after the owner publishes an update"
	)
	refuse(world, people.adam, "setwarp Tower", "Roblox is limiting text")
	refuse(world, people.mia, "kick bob rude", "Nothing was done. Roblox is limiting text")
	expect(#pushed(world, people.bob, "announce"), 0, "the number of announcements")
	expect(#world.kicks, 0, "the number of kicks")
	-- Moderation doesn't have to wait for it.
	refuse(world, people.mia, "ban gone 1d rude", "It works right away without a reason.")
	refuse(world, people.mia, "mute bob 1h rude", "It works right away without a reason.")
	refuse(world, people.adam, "shutdown Bye", "It works right away without a reason.")
	refuse(world, people.mia, "warn bob rude", "says why.")
	succeed(world, people.mia, "kick bob")
	expect(#world.kicks, 1, "the number of kicks")
	world.filterText = nil
	succeed(world, people.adam, "announce Hello \u{23F1}")
	world:assertNoErrors()
end)

test("other scripts of the game can share the minute", function()
	local world, people = start()
	local api = world:require(world.game.ServerScriptService.Keystone.API)
	local text, problem = world:await(api.SubmitText, people.bob, "a badword sign")
	assert(text == "a ####### sign" and problem == nil)
	text, problem = world:await(api.SubmitText, people.bob, "another")
	assert(text == nil and string.find(problem, LIMIT, 1, true), problem)
	world:assertNoErrors()
end)

test("no command filters text on its own way to others", function()
	-- Reasons, the log and what the creator types as a setting are the only ones that may do without the minute.
	-- SettingsAbuse.spec makes sure that everyone else who may change settings needs it.
	local allowed = {
		["src/Features/Settings/Server/Configure/init.luau"] = true,
		["src/Server/Filter.luau"] = true,
		["src/Features/Logs/Server/Commands.luau"] = true,
		["src/Features/Moderation/Server/Commands.luau"] = true,
		["src/Features/Announcements/Server/Commands.luau"] = true,
		-- Names of commands and events, which only logs and those who may change them show. What the steps send to others takes
		-- the minute when they run, and is only looked at when they are saved.
		["src/Features/Automation/Server/Checks.luau"] = true,
		["src/Features/Automation/Server/CustomCommands.luau"] = true,
		["src/Features/Automation/Server/Events.luau"] = true,
		-- Reports and notes only go to staff, and have limits of their own.
		["src/Features/Reports/Server/Reports.luau"] = true,
		["src/Features/Notes/Server/Commands.luau"] = true,
	}
	local function search(folder)
		for _, name in fs.readDir(folder) do
			local path = `{folder}/{name}`
			if fs.isDir(path) then
				if name ~= "Lumen" then
					search(path)
				end
			elseif string.find(fs.readFile(path), "ForBroadcast", 1, true) then
				assert(allowed[path], `{path} uses Filter.ForBroadcast instead of Filter.Submit`)
			end
		end
	end
	search("src")
end)

----------------------------------------------------------------------------------------- saved text

test("saved reasons go through the filter again before anyone reads them", function()
	local world, people = start()
	succeed(world, people.mia, "warn bob being awful")
	succeed(world, people.mia, "mute bob 1h being awful")
	succeed(world, people.mia, "ban gone 7d being awful")
	succeed(world, people.adam, "setwarp Awful")
	succeed(world, people.adam, "warp awful")
	world:run(1)

	-- Another server, some time later, when Roblox no longer allows the word.
	local later, others =
		start({ datastores = world.datastores, filteredWords = { "awful" }, bans = world.bans })
	later:run(1)
	local toast = pushed(later, others.bob, "toast")[1]
	assert(string.find(toast.Text, "Reason: being #####", 1, true), toast.Text)
	local profile = query(later, others.mia, "profile", { UserId = BOB })
	expect(profile.Warnings[1].Reason, "being #####", "the warning")
	expect(profile.Mute.Reason, "being #####", "the mute")
	expect(query(later, others.mia, "bans").Bans[1].Reason, "being #####", "the ban")
	for _, line in { "warnings bob", "mutes", "baninfo gone", "warps" } do
		succeed(later, others.olga, line)
		local lists = pushed(later, others.olga, "listing")
		for _, row in lists[#lists].Rows do
			local text = `{row.Label} {row.Detail or ""}`
			assert(not string.find(string.lower(text), "awful", 1, true), `"{line}" shows "{text}"`)
		end
	end

	-- The warp keeps working for whoever knows its name.
	expect(succeed(later, others.olga, "warp awful me"), "Took Olga to (hidden).", "the answer")
	local lists = request(later, others.olga, "hello").Catalog.Lists
	assert(not table.find(lists.warp, "Awful"), "the name is suggested")
	later:assertNoErrors()
end)

test("without the filter, saved reasons are hidden and warps still work", function()
	local world, people = start()
	succeed(world, people.mia, "warn bob spamming")
	succeed(world, people.adam, "setwarp Tower")
	local later, others = start({ datastores = world.datastores })
	later.failing["TextService"] = true
	local reason = query(later, others.mia, "profile", { UserId = BOB }).Warnings[1].Reason
	expect(reason, "(hidden)", "the reason without the filter")
	request(later, others.mia, "hello")
	later:run(1)
	local lists = request(later, others.mia, "hello").Catalog.Lists
	assert(table.find(lists.warp, "Tower"), "a warp is gone because the filter failed")
	succeed(later, others.mia, "warp tower")
	-- It is tried again, rather than hidden for good.
	later.failing["TextService"] = nil
	reason = query(later, others.mia, "profile", { UserId = BOB }).Warnings[1].Reason
	expect(reason, "spamming", "the reason once the filter works")
	later:assertNoErrors({ allowWarnings = true })
end)

test("the command log is filtered once, in the name of who wrote it", function()
	local world, people = start()
	local calls = {}
	local filterText = world.filterText
	world.filterText = function(self, text)
		table.insert(calls, text)
		return filterText(self, text)
	end
	succeed(world, people.adam, "announce hello badword")
	succeed(world, people.adam, "warn bob badword again")
	run(world, people.adam, "nonsense badword")
	world:run(1)
	world:removePlayer(people.adam)
	world:run(1)
	for _ = 1, 3 do
		local entries = query(world, people.olga, "logs").Entries
		expect(entries[1].Text, "nonsense #######", "a line that failed")
		expect(entries[2].Text, "warn bob ####### again", "a warning")
		expect(entries[3].Text, "announce hello #######", "an announcement")
	end
	expect(table.concat(calls, "|"), "hello badword|badword again|nonsense badword", "what was filtered")
	world:assertNoErrors()
end)

test("code in the command log isn't filtered, and lines without code still are", function()
	local world, people = start({ code = true })
	succeed(world, people.olga, "savescript Lamp return 'badword'")
	succeed(world, people.olga, "run return 'badword'")
	run(world, people.adam, `"warn" bob badword {string.rep("a", 300)}`)
	run(world, people.bob, "run badword")
	world:run(1)
	local own = query(world, people.olga, "logs").Entries
	expect(own[1].Text, "run #######", "what someone without the right typed")
	assert(string.find(own[2].Text, '"warn" bob ####### a', 1, true), own[2].Text)
	expect(own[3].Text, "run return 'badword'", "one's own code")
	expect(own[4].Text, "savescript Lamp return 'badword'", "one's own saved code")
	expect(
		query(world, people.adam, "logs").Entries[3].Text,
		"run (code with 16 characters)",
		"other people's code"
	)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

------------------------------------------------------------------------------- words, rules and appeals

local APPEAL = "Appeal in our group."

test("kicks and bans speak for the game and say where to appeal", function()
	local world, people = start({
		configure = function(config)
			config.Moderation.AppealText = APPEAL
			config.Moderation.WarningsBeforeKick = 2
		end,
	})
	succeed(world, people.mia, "ban gone 1d")
	expect(
		world.bans[50][1].DisplayReason,
		`You were banned by a moderator of this game.\n\n{APPEAL}`,
		"the ban"
	)
	succeed(world, people.mia, `ban gone 1d {string.rep("漢", 150)}`)
	local reason = world.bans[50][2].DisplayReason
	assert(#reason <= 400 and utf8.len(reason) and string.sub(reason, -#APPEAL) == APPEAL, reason)

	succeed(world, people.mia, "kick bob rude")
	expect(
		world.kicks[1].message,
		`You were kicked from this server by a moderator of this game.\n\nReason: rude\n\n{APPEAL}`,
		"the kick"
	)
	world:run(1)
	world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.mia, "warn bob one")
	succeed(world, people.mia, "warn bob two")
	world:run(1)
	assert(string.sub(world.kicks[2].message, -#APPEAL) == APPEAL, world.kicks[2].message)
	-- Nothing to appeal: they can come back once it is open.
	succeed(world, people.mia, "lock")
	world:addPlayer({ Name = "Cat", UserId = 11 })
	world:run(1)
	assert(not string.find(world.kicks[3].message, APPEAL, 1, true), world.kicks[3].message)
	world:assertNoErrors()
end)

test("an appeal text that Roblox forbids is left out with a warning", function()
	for _, text in
		{ "See https://example.com", "Go to example.com", "discord.gg/abc", "Ask @bob", string.rep("a", 201) }
	do
		local world, people = start({
			configure = function(config)
				config.Moderation.AppealText = text
			end,
		})
		succeed(world, people.mia, "ban gone 1d x")
		expect(world.bans[50][1].DisplayReason, "x", `the ban with "{text}"`)
		local warned = false
		for _, line in world.output do
			warned = warned or string.find(line.message, "AppealText", 1, true) ~= nil
		end
		assert(warned, `nothing is said about "{text}"`)
	end
end)

test("everyone can read the rules", function()
	local world, people = start({
		configure = function(config)
			config.Rules = { "Be kind.", "", 5, "Don't cheat." }
		end,
	})
	succeed(world, people.bob, "rules")
	local list = pushed(world, people.bob, "listing")[1]
	expect(list.Title, "Rules", "the title")
	expect(
		`{#list.Rows} {list.Rows[1].Label} {list.Rows[2].Label}`,
		"2 1. Be kind. 2. Don't cheat.",
		"the rules"
	)

	local empty, others = start()
	succeed(empty, others.bob, "rules")
	list = pushed(empty, others.bob, "listing")[1]
	assert(#list.Rows == 0 and string.find(list.Empty, "description of this game", 1, true))
	empty:assertNoErrors()
end)

test("a ban asks for a reason and warns about subscriptions before it runs", function()
	local world, people = start()
	local client = world:bootClient(people.mia)
	world:run(1)
	local stores = world.game.ReplicatedStorage.Keystone.Client.Stores
	local Runner = client:require(stores.Runner)
	local Questions = client:require(stores.Questions)
	local REASON = "Give a reason, so that they know why."
	local SUBSCRIPTION =
		"A ban of more than 14 days cancels their subscription to this game, without a refund."
	for line, wanted in
		{
			["ban gone"] = { REASON, SUBSCRIPTION },
			["ban gone 7d"] = { REASON },
			["ban gone 14d cheating"] = {},
			["ban gone 15d cheating"] = { SUBSCRIPTION },
			["ban gone perm cheating"] = { SUBSCRIPTION },
			["ban gone 30d cheating && ban bob 1d"] = { SUBSCRIPTION, REASON },
			["ban gone 1d cheating && ban bob perm spam"] = { SUBSCRIPTION },
		}
	do
		world.scheduler:spawn(client.side, function()
			Runner.Run(line)
		end)
		world:run(0.5)
		local question = Questions.Current:get()
		assert(question, `"{line}" doesn't ask`)
		for _, sentence in { REASON, SUBSCRIPTION } do
			local isThere = string.find(question.Text, sentence, 1, true) ~= nil
			expect(isThere, table.find(wanted, sentence) ~= nil, `"{sentence}" for "{line}"`)
		end
		client:run(function()
			Questions.Answer(false)
		end)
		world:run(0.5)
	end
	assert(not world.bans[50], "banned anyway")
	world:assertNoErrors()
end)

Harness.finish()
