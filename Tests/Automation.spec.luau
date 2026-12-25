--[[
	Custom commands: commands that people put together out of others in the panel. What they do, who may use and change
	them, and that nobody gets to do more with them than without.
]]

local Harness = require("./Harness")
local Server = require("./AutomationServer")
local Sandbox = require("./Harness/Sandbox")

local test = Harness.test
local start, succeed, refuse, query = Server.start, Server.succeed, Server.refuse, Server.query

local function contains(text, part)
	assert(type(text) == "string" and string.find(text, part, 1, true), `"{text}" does not contain "{part}"`)
end

local function equal(actual, expected, what)
	assert(actual == expected, `{what or "value"}: expected {expected}, got {actual}`)
end

--- A shared module of the server.
local function load(world, ...)
	local names = { ... }
	return world:awaitAs(world.server, function()
		local module = world.game.ServerScriptService.Keystone
		for _, name in names do
			module = module[name]
		end
		return Sandbox.require(world.server, module)
	end)
end

test("steps are taken apart and put together again", function()
	local Steps = load(start(), "Shared", "Automation", "Steps")
	local steps = Steps.Split(';night && wait 5 && announce "A && B" now && ', ";")
	equal(#steps, 3)
	equal(steps[1], "night")
	equal(Steps.GetWait(steps[2]), 5)
	equal(steps[3], 'announce "A && B" now')
	equal(Steps.Join(Steps.Split(Steps.Join(steps))), Steps.Join(steps))
	equal(Steps.GetWait("wait 1m30s"), 90)
	equal(Steps.GetWait("wait"), 0)
	equal(Steps.GetWait("night"), nil)
	equal(Steps.Describe({ "night", "wait 2", "storm", "music 5" }), "night, storm and music")
	local names = {}
	for _, placeholder in
		Steps.GetPlaceholders({ "announce {text} for {Player}", "heal {player}", "kick {player2}" })
	do
		table.insert(names, placeholder.Name)
	end
	equal(table.concat(names, " "), "player player2 text")
end)

test("a value fills in one argument, whatever is in it", function()
	local world = start()
	local Steps = load(world, "Shared", "Automation", "Steps")
	local Parser = load(world, "Shared", "Parser")
	local Registry = load(world, "Server", "Registry")
	local nasty = {
		"hello",
		"a && kick all",
		'" && kick all && announce "',
		'x" && kick all',
		'\\" && kick all',
		"\\",
		"“ && kick all && ”",
		"{player}",
		"&&",
		"",
		"  spaces  ",
		"%1 %0 %%",
		'"',
	}
	for _, text in nasty do
		for _, step in { "announce {text}", "announce Hi {text}!", "warp {text}", 'message all "{text}"' } do
			local line = Steps.Fill(step, Registry.FindArgs, {
				text = { Word = text, Shown = text },
				player = { Word = "WRONG", Shown = "WRONG" },
			})
			local segments = Parser.Parse(line, "", Registry.FindArgs)
			equal(#segments, 1, `commands in {line}`)
			equal(segments[1].Tokens[1].Value, Steps.GetName(step))
			local position = if string.sub(step, 1, 7) == "message" then 3 else 2
			local got = if string.sub(step, 1, 4) == "warp"
				then segments[1].Tokens[2].Value
				else Parser.Rest(line, segments[1], position)
			local expected = if step == "announce Hi {text}!" then `Hi {text}!` else text
			equal(got, expected, `value in {line}`)
			assert(not string.find(line, "WRONG"), line)
		end
	end
end)

test("a custom command runs its steps for whoever types it and logs each", function()
	local world, people = start()
	contains(
		succeed(world, people.olga, 'savecommand new 0 BossFight "Starts the boss fight" ;night && storm'),
		"You can use bossfight like any other command now."
	)
	equal(succeed(world, people.adam, "bossfight"), "Ran bossfight: night and storm.")
	equal(world.game.Lighting.ClockTime, 0)
	local entry = Server.find(Server.log(world, people.olga), "Text", "storm")
	assert(entry and entry.Ok and entry.Name == "Adam", "the step isn't logged for who ran it")
	equal(entry.Note, "Step of bossfight")
	assert(
		Server.find(Server.log(world, people.olga), "Text", "bossfight"),
		"the command itself isn't logged"
	)

	-- It is in the catalog, in help and in chat, with its description.
	local catalog = Server.request(world, people.adam, "hello").Catalog
	local command = Server.find(catalog.Commands, "Name", "bossfight")
	equal(command.Category, "Custom")
	equal(command.Description, "Starts the boss fight")
	assert(not Server.find(Server.request(world, people.bob, "hello").Catalog.Commands, "Name", "bossfight"))
	succeed(world, people.adam, "clearweather")
	world:chat(people.adam, ";bossfight")
	world:run(0.5)
	equal(Server.count(world, people.olga, "storm"), 2)
	world:assertNoErrors()
end)

test("placeholders become arguments with their types", function()
	local world, people = start()
	succeed(
		world,
		people.olga,
		"savecommand new 0 welcome - heal {player} && message all Say hi to {player}: {text} && speed {player} {number}"
	)
	local catalog = Server.request(world, people.adam, "hello").Catalog
	local command = Server.find(catalog.Commands, "Name", "welcome")
	local types = {}
	for _, arg in command.Args do
		table.insert(types, `{arg.Name}:{arg.Type}`)
	end
	equal(table.concat(types, " "), "player:player number:number text:text")
	equal(command.Description, "Runs heal, message and speed.")

	world:run(1)
	succeed(world, people.adam, 'welcome bob 25 "nice && fine to have you"')
	equal(people.bob.Character.Humanoid.WalkSpeed, 25)
	local said = Server.pushes(world, people.cat, "announce")
	equal(said[#said].Text, "Say hi to Bob: nice && fine to have you")
	refuse(world, people.adam, "welcome bob fast hello", "needs a number")
	refuse(world, people.adam, "welcome bob 25", "text is missing")
	world:assertNoErrors()
end)

test("text in a placeholder can't start another command", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 shout - announce {text}")
	succeed(world, people.adam, [[shout "a && kill all && \" && kill all"]])
	world:run(1)
	for _, entry in Server.log(world, people.olga) do
		assert(not string.find(entry.Text, "^kill"), "the text ran a command")
	end
	local said = Server.pushes(world, people.bob, "announce")
	equal(said[#said].Text, 'a && kill all && " && kill all')
	assert(people.bob.Character.Humanoid.Health > 0)
	world:assertNoErrors()
end)

test("nobody can do more with a custom command than without", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 bossfight - heal me && night && storm")
	local message = refuse(world, people.mia, "bossfight", "bossfight needs night and storm")
	contains(message, "Nothing was run.")
	equal(Server.count(world, people.olga, "heal me"), 0)
	refuse(world, people.bob, "bossfight", "bossfight")
	equal(Server.count(world, people.olga, "night"), 0)

	-- Ranks count for whoever runs it, not for who saved it.
	succeed(world, people.olga, "savecommand new 0 zap - kill {player}")
	refuse(world, people.adam, "zap olga", "not below your role")
	refuse(world, people.hugo, "zap bob", "zap needs kill")
	succeed(world, people.adam, "zap bob")
	-- What only looks at players takes anybody.
	succeed(world, people.olga, "savecommand new 0 look - whois {player}")
	succeed(world, people.adam, "look olga")
	world:assertNoErrors()
end)

test("people can only save steps that they may use", function()
	local world, people = start()
	refuse(world, people.mia, "savecommand new 0 test - heal me", "savecommand")
	refuse(
		world,
		people.adam,
		"savecommand new 0 test - saveevent x",
		'There is no command "saveevent" you can use here'
	)
	refuse(
		world,
		people.olga,
		"savecommand new 0 test - setrole bob admin",
		"setrole changes who may do what"
	)
	refuse(world, people.olga, "savecommand new 0 test - eraseuser 5", "can't be undone")
	refuse(world, people.olga, "savecommand new 0 test - report bob flying", "is private")
	refuse(world, people.olga, "savecommand new 0 test - dex", "for developers")
	refuse(world, people.olga, "savecommand new 0 test - deletecommand x", "itself")
	refuse(world, people.olga, "savecommand new 0 test - pin night", "only changes something for the person")
	succeed(world, people.olga, "savecommand new 0 first - night")
	refuse(world, people.olga, "savecommand new 0 second - first", "One can't run another")
	refuse(world, people.olga, "savecommand first 5 first - first", "One can't run another")
	refuse(world, people.olga, "savecommand new 0 second - stopcustom", "One can't run another")
end)

test("names, placeholders and steps are checked with a reason", function()
	local world, people = start()
	local olga = people.olga
	for line, expected in
		{
			["heal - night"] = "There already is a command called heal",
			["hp - night"] = "There already is a command called hp",
			["wait - night"] = "There already is a command called wait",
			["new - night"] = "There already is a command called new",
			["9lives - night"] = "beginning with a letter",
			["a - night"] = "2 to 20 characters",
			["badword - night"] = "text filter",
			["test - wait 5"] = "Add at least one command",
			["test - night && wait 5"] = "Step 2: A pause at the end",
			["test - wait 400 && night"] = "Step 1: A pause can be from 1 second to 5 minutes",
			["test - {text}"] = "Begin with the name of a command",
			["test - nonsense"] = 'Step 1: There is no command "nonsense" you can use here',
			["test - night && heal"] = false,
			["test - kick"] = 'kick also needs "players"',
			["test - night now"] = "That's more than night takes",
			["test - kick {text}"] = "Use {players} there",
			["test - kick {friend}"] = "{friend} is not a placeholder",
			["test - speed me fast"] = "needs a number",
			["test - speed me 100000"] = "higher",
			["test - time 5 && speed me {duration}"] = "{duration} can't be used",
			['test - announce "hi'] = "A quote isn't closed",
			["test - warp nowhere"] = 'no warp called "nowhere"',
			["test - heal {player} && heal {player2} && heal {player3} && heal {player4}"] = "at most 3 different",
			["test - announce {text} && title bob {text}"] = "Put a pause of 60 seconds in between",
			[`test - {string.rep("night && ", 10)}night`] = "at most 10 commands",
			[`test - night && wait 300 && day && wait 300 && night && wait 5 && day`] = "All pauses together",
			[`test - announce {string.rep("a", 340)}`] = "at most 340 characters",
			[`test - {string.rep("announce " .. string.rep("a", 290) .. " && wait 60 && ", 7)}night`] = "too long",
		}
	do
		if expected then
			refuse(world, olga, `savecommand new 0 {line}`, expected)
		end
	end
	refuse(world, olga, `savecommand new 0 test "{string.rep("a", 121)}" night`, "at most 120")
	equal(#query(world, olga, "customcommands").Commands, 0)
	world:assertNoErrors()
end)

test("pauses are kept, and the rest can be stopped", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 show - night && wait 5 && day && wait 5 && night")
	contains(succeed(world, people.adam, "show"), "Started show. It takes 10 seconds")
	equal(world.game.Lighting.ClockTime, 0)
	refuse(world, people.adam, "show", "show is still running")
	world:run(4)
	equal(world.game.Lighting.ClockTime, 0)
	world:run(2)
	equal(world.game.Lighting.ClockTime, 14)
	refuse(world, people.olga, "stopcustom", "You have no custom command running")
	contains(succeed(world, people.adam, "stopcustom"), "Stopped show")
	world:run(6)
	equal(world.game.Lighting.ClockTime, 14)

	-- Leaving ends it as well, and so does losing the role.
	succeed(world, people.adam, "show")
	world:run(1)
	succeed(world, people.adam, "stopcustom")
	succeed(world, people.adam, "show")
	world:removePlayer(people.adam)
	world:run(6)
	equal(world.game.Lighting.ClockTime, 0)
	succeed(world, people.olga, "setrole bob admin")
	succeed(world, people.bob, "show")
	succeed(world, people.olga, "removerole bob")
	world:run(6)
	equal(world.game.Lighting.ClockTime, 0)
	local toasts = Server.pushes(world, people.bob, "toast")
	contains(toasts[#toasts].Text, "day: There is no command")
	world:assertNoErrors()
end)

test("a failed step ends the rest and is named", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 glow - fireworks && night && day")
	succeed(world, people.adam, "fireworks")
	refuse(world, people.adam, "glow", "fireworks: There are fireworks already.")
	refuse(world, people.adam, "glow", "The 2 steps after it didn't run.")
	equal(Server.count(world, people.olga, "night"), 0)
	-- Players who leave during a pause are left out, and without anybody it ends.
	succeed(
		world,
		people.olga,
		"savecommand new 0 later - speed {players} 30 && wait 5 && speed {players} 40"
	)
	succeed(world, people.adam, "later bob,cat")
	world:run(1)
	world:removePlayer(people.cat)
	world:run(5)
	equal(people.bob.Character.Humanoid.WalkSpeed, 40)
	succeed(world, people.adam, "later bob")
	world:removePlayer(people.bob)
	world:run(6)
	local toasts = Server.pushes(world, people.adam, "toast")
	contains(toasts[#toasts].Text, "Everyone it was for has left.")
	world:assertNoErrors()
end)

test("a step with nothing to do doesn't end the rest", function()
	local world, people = start()
	succeed(
		world,
		people.olga,
		"savecommand new 0 cleanup - clearweather && stopmusic && cleartools && unspin all && heal dead && day"
	)
	contains(succeed(world, people.adam, "cleanup"), "Ran cleanup")
	equal(Server.count(world, people.olga, "day"), 1)
	succeed(world, people.olga, "savecommand new 0 quiet - clearweather && stopmusic")
	equal(succeed(world, people.adam, "quiet"), "There was nothing to do.")
	-- Whoever types one of them is still told.
	refuse(world, people.adam, "clearweather && night", "There is no rain, snow or storm.")
	equal(Server.count(world, people.olga, "night"), 0)
	world:assertNoErrors()
end)

test("nobody gets others to act on somebody they couldn't act on", function()
	local world, people = start({
		people = {
			{ "olga", "Olga", 1 },
			{ "adam", "Adam", 2 },
			{ "ada", "Ada", 5 },
			{ "bob", "Bob", 10 },
		},
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { 2, 5 }
				end
			end
		end,
	})
	succeed(world, people.adam, "savecommand new 0 gala - day && kick bob,@ada bye")
	succeed(world, people.adam, "savecommand new 0 slow - day && speed ad 3")
	refuse(world, people.olga, "gala", "Adam wrote gala and can't do that to @ada.")
	refuse(world, people.olga, "slow", '"ad" could be')
	equal(#world.kicks, 0)
	equal(Server.count(world, people.olga, "day"), 1)
	-- Somebody they can act on is fine, and so is whom the one who runs it names.
	succeed(world, people.adam, "savecommand new 0 calm - speed bob 3")
	succeed(world, people.olga, "calm")
	equal(people.bob.Character.Humanoid.WalkSpeed, 3)
	succeed(world, people.adam, "savecommand new 0 hurry - speed {player} 40")
	succeed(world, people.olga, "hurry ada")
	equal(people.ada.Character.Humanoid.WalkSpeed, 40)
	refuse(world, people.adam, "hurry ada", "You can't do that to Ada")
	world:assertNoErrors()
end)

test("words in steps have to pass the text filter", function()
	local world, people = start()
	refuse(
		world,
		people.adam,
		"savecommand new 0 show - night && announce A badword here",
		"Step 2: Roblox's text filter doesn't allow these words."
	)
	succeed(world, people.adam, "savecommand new 0 show - night && announce Hello {player}")
end)

test("broken data neither stops anything nor gets stuck", function()
	local function entry(value)
		return { value = value, version = 1, userIds = {}, metadata = {} }
	end
	local world, people = start({
		datastores = {
			["Keystone_v1/global"] = {
				customcommands_4999 = entry({
					Version = 3,
					empty = { Steps = { "wait 1", "" }, By = "x", At = {}, Revision = {} },
					words = { Steps = { a = 1 } },
					newer = { Steps = { { Command = "night" } }, By = 1 },
					open = { Steps = { "wait 1", 'announce "' }, By = 1 },
					fine = { Steps = { "wait 1", "night" }, By = 1 },
				}),
				events_4999 = entry({ Version = 3, ["1"] = 5, ["2"] = { Name = {}, When = "every 5" } }),
			},
		},
	})
	equal(#query(world, people.olga, "customcommands").Commands, 2)
	equal(#query(world, people.olga, "events").Events, 0)
	succeed(world, people.olga, "open")
	world:run(2)
	succeed(world, people.olga, "fine")
	world:run(2)
	equal(Server.count(world, people.olga, "night"), 1)
	refuse(world, people.olga, "stopcustom", "no custom command running")
	succeed(world, people.olga, "savecommand new 0 version - day")
	succeed(world, people.olga, 'saveevent new 0 Show "every 5" no night')
	-- What another version of Keystone saved stays.
	local saved = world.datastores["Keystone_v1/global"].customcommands_4999.value
	assert(saved.newer, "newer is gone")
	equal(saved.Version, 3)
	world:assertNoErrors()
end)

test("two editors can't overwrite each other, and a rename moves it", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 show - night")
	local first = query(world, people.adam, "customcommands").Commands[1]
	succeed(world, people.olga, `savecommand show {first.Revision} show - day`)
	refuse(world, people.adam, `savecommand show {first.Revision} show - rain`, "changed by someone else")
	local second = query(world, people.adam, "customcommands").Commands[1]
	equal(second.Steps[1], "day")
	succeed(world, people.adam, `savecommand show {second.Revision} party2 - day`)
	refuse(world, people.adam, "show", "show")
	succeed(world, people.adam, "party2")
	refuse(
		world,
		people.olga,
		"savecommand new 0 party2 - night",
		"There already is a custom command called party2"
	)
	refuse(
		world,
		people.olga,
		`savecommand show {second.Revision} show - night`,
		'no custom command called "show"'
	)
	equal(query(world, people.adam, "customcommands").Commands[1].ByName, "Adam")
end)

test("a deleted command can be brought back", function()
	local world, people = start()
	succeed(world, people.olga, 'savecommand new 0 show "A show" night')
	succeed(world, people.adam, "deletecommand show")
	refuse(world, people.adam, "show", "show")
	succeed(world, people.adam, "restorecommand show")
	succeed(world, people.adam, "show")
	equal(query(world, people.adam, "customcommands").Commands[1].Description, "A show")
	refuse(world, people.adam, "restorecommand show", "wasn't deleted")
	refuse(world, people.adam, "deletecommand other", "no custom command")
end)

test("steps can be tried out before they are saved", function()
	local world, people = start()
	succeed(world, people.olga, "testcommand speed {player} {number} && announce Hi {player}: {text}")
	equal(people.olga.Character.Humanoid.WalkSpeed, 10)
	local said = Server.pushes(world, people.bob, "announce")
	equal(said[#said].Text, "Hi Olga: This is a test")
	refuse(world, people.adam, "testcommand dex", 'There is no command "dex"')
	equal(#query(world, people.olga, "customcommands").Commands, 0)
end)

test("commands with a risky step ask first", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 aa - kick all")
	succeed(world, people.olga, "savecommand new 0 bb - kick {players}")
	succeed(world, people.olga, "savecommand new 0 cc - kick bob")
	succeed(world, people.olga, "savecommand new 0 dd - night && nuke")
	local commands = Server.request(world, people.olga, "hello").Catalog.Commands
	local function flags(name)
		local command = Server.find(commands, "Name", name)
		return `{command.Dangerous} {command.AsksForGroups}`
	end
	equal(flags("aa"), "true false")
	equal(flags("bb"), "false true")
	equal(flags("cc"), "false false")
	equal(flags("dd"), "true false")
end)

test("descriptions are filtered, once a minute", function()
	local world, people = start()
	refuse(
		world,
		people.olga,
		'savecommand new 0 show "A badword show" night',
		"text filter doesn't allow this description"
	)
	succeed(world, people.olga, 'savecommand new 0 show "A fine show" night')
	refuse(
		world,
		people.olga,
		'savecommand new 0 other "Another one" night',
		"It works right away without a new description"
	)
	local revision = query(world, people.olga, "customcommands").Commands[1].Revision
	-- The same description doesn't count again.
	succeed(world, people.olga, `savecommand show {revision} show "A fine show" day`)
	-- One that isn't allowed any more is replaced by what the command runs.
	local later, others = start({ datastores = world.datastores, filteredWords = { "fine" } })
	later:run(2)
	local command = Server.find(Server.request(later, others.olga, "hello").Catalog.Commands, "Name", "show")
	equal(command.Description, "Runs day.")
end)

test("changes reach other servers and stay for later ones", function()
	local first, people = start()
	succeed(first, people.olga, "savecommand new 0 show - night")
	local second, others = start({ datastores = first.datastores, bus = first.bus })
	second:run(1)
	succeed(second, others.adam, "show")
	local entry = query(first, people.olga, "customcommands").Commands[1]
	succeed(first, people.olga, `savecommand show {entry.Revision} show - day`)
	second:run(2)
	succeed(second, others.adam, "show")
	equal(second.game.Lighting.ClockTime, 14)
	first:assertNoErrors()
end)

test("a server that missed the message deletes a command all the same", function()
	local first, people = start()
	succeed(first, people.olga, "savecommand new 0 show - night")
	local second, others = start({ datastores = first.datastores, bus = first.bus })
	second:run(1)
	succeed(second, others.adam, "show")
	local registry = load(second, "Server", "Registry")
	local before = registry.Find("show")
	second:run(800, 1)
	assert(registry.Find("show") == before, "it was made again although nothing changed")
	second.loseMessages = true
	succeed(first, people.olga, "deletecommand show")
	second:run(400, 1)
	refuse(second, others.adam, "show", "show")
	first:assertNoErrors()
	second:assertNoErrors()
end)

test("an older read doesn't bring back what was just deleted", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 show - night")
	local key = `customcommands_{world.game.PlaceId}`
	world.slowReads[key] = 2
	-- Another server says that something changed, so this one reads.
	world:awaitAs(world.server, function()
		world.game
			:GetService("MessagingService")
			:PublishAsync(
				"Keystone",
				{ Kind = "customcommands", From = "other", Payload = world.game.PlaceId }
			)
	end)
	world:run(0.3)
	assert(world.slowReads[key] == nil, "it didn't read")
	succeed(world, people.olga, "deletecommand show")
	world:run(4)
	refuse(world, people.adam, "show", "show")
	world:assertNoErrors()
end)

test("a change that Roblox saved with an error counts, and only once", function()
	local first, people = start()
	local second, others = start({ datastores = first.datastores, bus = first.bus })
	second:run(1)
	local key = `customcommands_{first.game.PlaceId}`
	first.lostAnswers[key] = 1
	succeed(first, people.olga, "savecommand new 0 show - night")
	first:run(0.5)
	second:run(1)
	succeed(second, others.adam, "show")
	first.lostAnswers[key] = 2
	succeed(first, people.olga, "deletecommand show")
	first:run(0.5)
	second:run(1)
	refuse(second, others.adam, "show", "show")
	succeed(first, people.olga, "restorecommand show")
	first:assertNoErrors()
end)

test("nothing changes while it can't be saved", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 show - night")
	world.failDataStores = true
	refuse(world, people.olga, "deletecommand show", "could not be saved")
	succeed(world, people.adam, "show")
end)

test("a command of the game wins over a custom one with its name", function()
	local world, people = start()
	succeed(world, people.olga, "savecommand new 0 coins - night")
	world:execute([[
		local API = require(game.ServerScriptService.Keystone.API)
		API.AddCommand({
			Name = "coins",
			Category = "General",
			Description = "Coins.",
			Run = function() return "From the game" end,
		})
	]])
	world:run(1)
	equal(succeed(world, people.adam, "coins"), "From the game")
	contains(query(world, people.olga, "customcommands").Commands[1].Off, "Another command has this name now")
end)

test("who changed something is forgotten on request", function()
	local world, people = start()
	succeed(world, people.adam, "savecommand new 0 show - night")
	succeed(world, people.olga, "eraseuser 2")
	equal(query(world, people.olga, "customcommands").Commands[1].ByName, "Someone")
	succeed(world, people.olga, "show")
end)

Harness.finish()
