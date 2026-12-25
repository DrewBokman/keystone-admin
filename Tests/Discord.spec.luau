--[[
	Alerts that are posted to Discord: what is sent and what never is, that names and reasons can't do anything there, that
	the address stays secret, and what happens when Discord says no.

	Discord is played by the handler for HTTP requests. Nothing here reaches it, or shows that the real one agrees.
]]
local Harness = require("./Harness")
local SettingsClient = require("./SettingsClient")
local SettingsServer = require("./SettingsServer")
local serde = require("@lune/serde")

local test = Harness.test

local ID = "123456789012345678"
--- As long as the real ones.
local TOKEN = "s3cr3t-Token_abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRS"
local ADDRESS = `https://discord.com/api/webhooks/{ID}/{TOKEN}`
local KNOWN_AT = `https://discord.com/api/v10/webhooks/{ID}/{TOKEN}`
local POSTED_TO = `{KNOWN_AT}?wait=true`

local GRACE = 1

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

local function hasNot(text, part)
	assert(not string.find(text or "", part, 1, true), `"{text}" has "{part}" in it`)
end

--- Plays Discord. Everything that was posted is in the list that it returns. answer(request, posted) can give other
--- answers, for one request each.
local function playDiscord(world, answer)
	local posted = {}
	world.httpHandler = function(request)
		local other = if answer then answer(request, posted) else nil
		if other then
			return other
		elseif not (request.Url == ADDRESS or string.find(request.Url, KNOWN_AT, 1, true) == 1) then
			return { StatusCode = 404, Body = '{"message":"Unknown Webhook","code":10015}' }
		elseif request.Method == "GET" then
			return { Body = serde.encode("json", { type = 1, id = ID, token = TOKEN, name = "Hook" }) }
		end
		table.insert(posted, {
			Url = request.Url,
			Text = request.Body,
			Body = serde.decode("json", request.Body),
			At = world.scheduler.now,
		})
		return { Body = '{"id":"1"}' }
	end
	return posted
end

--- A server with alerts, and Grace who owns the game. Options are those of SettingsServer.new, and Discord with what
--- Config.Discord has.
local function start(options, answer)
	options = options or {}
	if options.secrets == nil then
		options.secrets = { DiscordWebhook = ADDRESS }
	end
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		config.Discord.Enabled = true
		for name, value in options.Discord or {} do
			config.Discord[name] = value
		end
		if configure then
			configure(config)
		end
	end
	local world, grace = SettingsServer.withCreator(options)
	return world, grace, playDiscord(world, answer)
end

local function run(world, player, line)
	local ok, message = SettingsServer.run(world, player, line)
	assert(ok, message)
	return message
end

local function alerts(world)
	return SettingsServer.module(world, "Services.Alerts")
end

--- A field of an embed by its name.
local function field(embed, name)
	for _, one in embed.fields or {} do
		if one.name == name then
			return one.value
		end
	end
	return nil
end

--- Everything that a table has in it, as one text.
local function flatten(value, seen)
	seen = seen or {}
	if type(value) ~= "table" then
		return tostring(value)
	elseif seen[value] then
		return ""
	end
	seen[value] = true
	local parts = {}
	for key, inner in value do
		table.insert(parts, tostring(key))
		table.insert(parts, flatten(inner, seen))
	end
	return table.concat(parts, "\n")
end

------------------------------------------------------------------------------------------ what is sent

test("nothing is sent before it is turned on, and nothing from Studio", function()
	local world, grace = SettingsServer.withCreator({ secrets = { DiscordWebhook = ADDRESS } })
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "warn Bob stop it")
	run(world, grace, "kick Bob")
	world:run(10)
	same(#world.http, 0, "requests while off")
	world:assertNoErrors()

	local studio, owner, posted = start({ isStudio = true })
	alerts(studio).Post("Kick", { People = { { UserId = 10, Name = "Bob" } } })
	studio:run(10)
	same(#studio.http, 0, "requests from Studio")
	SettingsServer.get(studio, owner, "discord", { Test = true })
	same(#posted, 1, "a test from Studio")
end)

test("a ban says who, whom, how long, why and where", function()
	local world, grace, posted = start({ places = { { Name = "Tower [1]", PlaceId = 100 } } })
	SettingsServer.join(world, "Bob", 10, { DisplayName = "Bobby" })
	run(world, grace, "ban Bob 2d bad words")
	world:run(5)
	same(#posted, 1, "messages")
	local message = posted[1]
	same(message.Url, POSTED_TO, "address")
	has(message.Text, '"allowed_mentions":{"parse":[]}')
	local embed = message.Body.embeds[1]
	same(embed.title, "Banned")
	has(embed.description, "**[Bobby](https://www.roblox.com/users/10/profile)**")
	has(embed.description, "\\@Bob, ID 10")
	same(field(embed, "Reason"), "bad words", "reason")
	same(field(embed, "Length"), "2 days", "length")
	has(field(embed, "By"), "Grace")
	hasNot(embed.description, "Join this server")
	assert(
		type(embed.color) == "number"
			and string.find(embed.footer.text, "Tower [1], server ", 1, true)
			and string.match(embed.timestamp, "^%d+%-%d+%-%d+T")
	)
	world:assertNoErrors()
end)

test("kicks, warnings, unbans and shutdowns are posted, and each can be turned off", function()
	local world, grace, posted = start()
	SettingsServer.join(world, "Bob", 10)
	SettingsServer.join(world, "Cleo", 11)
	run(world, grace, "warn Bob spam")
	world:run(8)
	same(posted[1].Body.embeds[1].title, "Warned")
	has(field(posted[1].Body.embeds[1], "Warnings"), "1 of ")
	run(world, grace, "kick Cleo")
	world:run(8)
	same(posted[2].Body.embeds[1].title, "Kicked")
	same(field(posted[2].Body.embeds[1], "Reason"), nil, "a reason that wasn't given")
	run(world, grace, "ban Eve 1d x")
	run(world, grace, "unban Eve")
	world:run(8)
	same(#posted, 3, "the two of them come together")
	same(posted[3].Body.embeds[2].title, "Unbanned")

	SettingsServer.save(world, grace, { { "Discord.Warnings", false } })
	world:run(8)
	same(posted[4].Body.embeds[1].title, "Settings changed")
	run(world, grace, "warn Bob again")
	world:run(8)
	same(#posted, 4, "messages after warnings were turned off")
	run(world, grace, "shutdown Update")
	world:shutdown()
	same(posted[5].Body.embeds[1].title, "Server shut down")
	same(field(posted[5].Body.embeds[1], "Reason"), "Update")
	world:assertNoErrors()
end)

test(
	"reports are posted without who reported, not again for each, and not when they are about staff",
	function()
		local world, _, posted = start()
		SettingsServer.join(world, "Adam", 2)
		SettingsServer.join(world, "Bob", 10)
		local reporters = {}
		for index = 1, 4 do
			reporters[index] = SettingsServer.join(world, `Reporter{index}`, 100 + index)
		end
		world:run(60)
		local request = Harness.remotes(world).Request
		local function report(player, userId, reason)
			world:run(3)
			return world:invokeRemote(player, request, "report", { UserId = userId, Reason = reason })
		end
		local first = report(reporters[1], 10, "is flying")
		assert(first.Ok, first.Message)
		world:run(8)
		same(#posted, 1, "messages")
		local embed = posted[1].Body.embeds[1]
		same(embed.title, "Reported")
		has(embed.description, "Bob")
		has(
			embed.description,
			"[Join this server](https://www.roblox.com/games/start?placeId=100&gameInstanceId="
		)
		same(field(embed, "Reason"), "is flying")
		hasNot(posted[1].Text, "Reporter1")
		hasNot(posted[1].Text, "101")

		report(reporters[2], 10, "flies")
		world:run(8)
		same(#posted, 1, "messages after the second")
		report(reporters[3], 10, "he flies")
		world:run(8)
		same(#posted, 2, "messages after the third")
		same(field(posted[2].Body.embeds[1], "Reported by"), "3 players")

		report(reporters[4], 2, "abuses commands")
		world:run(8)
		same(#posted, 2, "messages after a report about staff")
		world:assertNoErrors()
	end
)

test("a high score is posted once, with what was found, and a kick by the anti-cheat too", function()
	local world, _, posted = start({ Discord = { AntiCheatAt = 20 } })
	local bob = SettingsServer.join(world, "Bob", 10)
	local Checks = SettingsServer.module(world, "AntiCheat.Checks")
	SettingsServer.module(world, "AntiCheat.Calibration").IsArmed = function()
		return true
	end
	local function add(check, numbers, strength)
		SettingsServer.module(world, "AntiCheat.Score").Add({
			Player = bob,
			Check = check,
			Strength = strength or 1,
			Numbers = numbers,
			At = world:env().os.clock(),
		})
	end
	-- One thing alone isn't enough, however bad it looks.
	add("Rise", { 30, 8 }, 2.5)
	world:run(8)
	same(#posted, 0, "messages after one incident")
	add("Speed", { 32, 18 })
	add("Speed", { 32, 18 })
	world:run(8)
	same(#posted, 1, "messages")
	local embed = posted[1].Body.embeds[1]
	same(embed.title, "May be cheating")
	has(field(embed, "Signs, by points"), Checks.All.Rise.Name)
	has(field(embed, "Signs, by points"), Checks.All.Speed.Name)
	assert(tonumber(field(embed, "Points")) >= 20, field(embed, "Points"))
	add("Speed", { 32, 18 })
	world:run(8)
	same(#posted, 1, "messages after a little more")

	world.scheduler:spawn(world.server, function()
		SettingsServer.module(world, "AntiCheat.Actions").Kick(bob, "K-10")
	end)
	world:run(8)
	same(#posted, 2, "messages after the kick")
	same(posted[2].Body.embeds[1].title, "Kicked by the anti-cheat")
	same(field(posted[2].Body.embeds[1], "Code"), "K-10")
	world:assertNoErrors()
end)

test("staff who join are posted when that is on, and not again right away", function()
	local world, _, posted = start({ Discord = { StaffJoins = true, SettingChanges = false } })
	world:run(25)
	local before = #posted
	local adam = SettingsServer.join(world, "Adam", 2)
	SettingsServer.join(world, "Bob", 10)
	world:run(25)
	same(#posted, before + 1, "messages")
	same(posted[#posted].Body.embeds[1].title, "Staff joined")
	has(posted[#posted].Text, "Adam")
	hasNot(posted[#posted].Text, "Bob")
	world:removePlayer(adam)
	SettingsServer.join(world, "Adam", 2)
	world:run(25)
	same(#posted, before + 1, "messages after they came back")
	world:assertNoErrors()
end)

test("staff who arrive invisible aren't given away, unless the game doesn't hide them", function()
	for _, isHiding in { true, false } do
		local world, _, posted = start({
			Discord = { StaffJoins = true },
			configure = function(config)
				config.Moderation.HideInvisibleStaff = isHiding
			end,
		})
		world:run(25)
		local before = #posted
		local adam = SettingsServer.join(world, "Adam", 2)
		run(world, adam, "invisible me")
		world:run(30)
		same(#posted - before, if isHiding then 0 else 1, "messages")
		world:assertNoErrors()
	end
end)

test("the points of staff aren't posted, since they could read them there", function()
	local world, _, posted = start({ Discord = { AntiCheatAt = 20 } })
	SettingsServer.module(world, "AntiCheat.Calibration").IsArmed = function()
		return true
	end
	local Score = SettingsServer.module(world, "AntiCheat.Score")
	for _, person in { SettingsServer.join(world, "Adam", 2), SettingsServer.join(world, "Bob", 10) } do
		for _ = 1, 4 do
			for _, check in { "Speed", "Rise" } do
				Score.Add({
					Player = person,
					Check = check,
					Strength = 1.5,
					Numbers = { 32, 18 },
					At = world:env().os.clock(),
				})
			end
		end
	end
	world:run(8)
	local all = ""
	for _, message in posted do
		all ..= message.Text
	end
	has(all, "Bob")
	hasNot(all, "Adam")
	world:assertNoErrors()
end)

test("what waits is dropped when alerts are turned off, also what is on its way", function()
	local isBlocked, isOnItsWay = true, false
	local Outbox
	local world, grace, posted = start(nil, function(request)
		if request.Method ~= "POST" then
			return nil
		elseif isOnItsWay then
			isOnItsWay = false
			Outbox.Drop()
			return { StatusCode = 503 }
		end
		return if isBlocked then { StatusCode = 429, Headers = { ["Retry-After"] = "60" } } else nil
	end)
	Outbox = SettingsServer.module(world, "Services.Alerts.Outbox")
	alerts(world).Post("Kick", { People = { { UserId = 77, Name = "Late" } } })
	world:run(8)
	SettingsServer.save(world, grace, { { "Discord.Enabled", false } })
	isBlocked = false
	world:run(100)
	same(#posted, 1, "messages")
	same(posted[1].Body.embeds[1].title, "Settings changed")
	same(#posted[1].Body.embeds, 1, "cards")
	same(posted[1].Body.content, nil, "what it says was left out")

	SettingsServer.save(world, grace, { { "Discord.Enabled", true } })
	world:run(30)
	isOnItsWay = true
	alerts(world).Post("Kick", { People = { { UserId = 77, Name = "Late" } } })
	world:run(60)
	same(isOnItsWay, false, "whether something is still to be sent")
	for _, message in posted do
		hasNot(message.Text, "Late")
	end
	world:assertNoErrors()
end)

test("an alert by a scheduled event says so", function()
	local world, _, posted = start()
	local maker = SettingsServer.module(world, "StandIn").New(1, "Grace", {})
	alerts(world).Post("Shutdown", { By = maker, Fields = { { Name = "Players", Value = "3" } } })
	world:run(5)
	same(field(posted[1].Body.embeds[1], "Through"), "A scheduled event")
	world:assertNoErrors()
end)

test("changed settings are posted by name without values, also the change that turns it off", function()
	local world, grace, posted = start()
	SettingsServer.save(
		world,
		grace,
		{ { "Interface.Prefix", "?!" }, { "Moderation.WarningDays", 77 } },
		"all"
	)
	world:run(8)
	local embed = posted[1].Body.embeds[1]
	same(embed.title, "Settings changed")
	same(field(embed, "Changed"), "2 settings for all places")
	hasNot(posted[1].Text, "?!")
	hasNot(posted[1].Text, "77")
	SettingsServer.save(world, grace, { { "Discord.Enabled", false } })
	world:run(8)
	same(#posted, 2, "messages")
	same(field(posted[2].Body.embeds[1], "Which"), "Post to Discord")
	run(world, grace, "ban Eve 1d x")
	SettingsServer.save(world, grace, { { "Moderation.WarningDays", 78 } })
	world:run(8)
	same(#posted, 2, "messages once it is off")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------- what people type does nothing

test("names and reasons can't mention, link or format anything", function()
	local world, grace, posted = start()
	run(
		world,
		grace,
		`ban Eve 1d "@everyone <@123> <@&9> **big** [free](https://bad.example) # x || \`code\` \u{202E}gnp.exe\u{200B}"`
	)
	world:run(5)
	local text = field(posted[1].Body.embeds[1], "Reason")
	-- What is left without everything that has a backslash before it.
	local bare = string.gsub(text, "\\.", "")
	assert(not string.find(bare, "[@<%*%[%]|`_~]") and not string.find(bare, "://", 1, true), bare)
	run(world, grace, `ban Eve 1d "# Big"`)
	run(world, grace, `ban Eve 1d "> quote"`)
	run(world, grace, `ban Eve 1d "1. list"`)
	run(world, grace, `ban Eve 1d ":smile: \\@here"`)
	world:run(8)
	local reasons = {}
	for index = 2, #posted do
		for _, embed in posted[index].Body.embeds do
			table.insert(reasons, field(embed, "Reason"))
		end
	end
	for index, expected in { "\\# Big", "\\> quote", "1\\. list", "\\:smile: \\\\\\@here" } do
		same(reasons[index], expected)
	end
	hasNot(text, "\u{202E}")
	hasNot(text, "\u{200B}")
	has(text, "\\@everyone")
	same(#posted[1].Body.allowed_mentions.parse, 0, "mentions that are allowed")
	world:assertNoErrors()
end)

test("texts in which nothing can be seen don't make Discord refuse the message", function()
	local world, grace, posted = start()
	for _, blank in { "\u{200B}", "\u{3000}", "\u{2800}\u{A0}", "\u{3164}" } do
		run(world, grace, `ban Eve 1d "{blank}"`)
	end
	alerts(world).Post("Kick", {
		People = { { UserId = 5, Name = "abc", DisplayName = "\u{3164}" } },
		By = { UserId = 6, Name = "def", DisplayName = "\u{200B}" },
		Fields = { { Name = "Nothing", Value = "\u{2003}" } },
	})
	world:run(8)
	local cards = 0
	for _, message in posted do
		for _, embed in message.Body.embeds do
			cards += 1
			for _, one in embed.fields or {} do
				assert(string.find(one.value, "%w"), `{one.name} is empty`)
			end
			hasNot(embed.description, "[](")
			assert(string.find(embed.description, "%*%*%[%w"), embed.description)
		end
	end
	same(cards, 5, "cards")
	world:assertNoErrors()
end)

test("a message that isn't valid text or far too long is still one that Discord takes", function()
	local world, _, posted = start()
	local Alerts = alerts(world)
	local people = {}
	for index = 1, 100 do
		people[index] = { UserId = index, Name = string.rep("_", 20), DisplayName = string.rep("*", 20) }
	end
	Alerts.Post("Kick", { People = people, By = people[1], Reason = string.rep("\u{1F600}*", 3000) })
	Alerts.Post("Kick", { People = {}, Reason = "bad \255\254 bytes\0\n> quote" })
	world:run(5)
	local total = 0
	for _, embed in posted[1].Body.embeds do
		assert(#(embed.description or "") <= 4096, "a description is too long")
		total += #embed.title + #(embed.description or "") + #embed.footer.text
		for _, one in embed.fields or {} do
			assert(#one.value <= 1024 and #one.value > 0, "a field has a wrong length")
			total += #one.name + #one.value
		end
	end
	assert(total <= 6000, `{total} characters`)
	has(posted[1].Text, "90 more")
	assert(utf8.len(posted[1].Text), "not valid UTF-8")
	world:assertNoErrors()
end)

test("an unknown kind and wrong data never raise", function()
	local world, _, posted = start()
	local Alerts = alerts(world)
	Alerts.Post("Nonsense", {})
	Alerts.Post("Kick", {})
	Alerts.Post("Kick", { People = { {} }, Reason = 7, Fields = { { Name = "Count", Value = 5 } } })
	Alerts.Post("Kick", { People = { { UserId = 5, Name = "Bob" } } })
	world:run(5)
	same(#posted, 1)
	same(#posted[1].Body.embeds, 3, "cards")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the address

test("the address is nowhere that anybody can look", function()
	for _, case in
		{
			{ secrets = { DiscordWebhook = ADDRESS } },
			{ secrets = {}, Discord = { Webhook = ADDRESS } },
			-- In the wrong place, whose value is shown.
			{ secrets = {}, Discord = { Secret = ADDRESS } },
			{ secrets = {}, Discord = { Secret = `{ID}/{TOKEN}` } },
			{ Discord = { Secret = TOKEN } },
		}
	do
		local world, grace, posted = start(case)
		SettingsServer.join(world, "Bob", 10)
		run(world, grace, "kick Bob")
		world:run(5)
		same(posted[1].Url, POSTED_TO, "address")
		local snapshot = SettingsServer.read(world, grace)
		local status = SettingsServer.get(world, grace, "discord", { Test = true })
		SettingsServer.save(world, grace, { { "Moderation.WarningDays", 78 } }, "all")
		SettingsServer.get(world, grace, "find", { Kind = "user", Text = "Bob" })
		-- And when everything fails.
		world.httpHandler = function(request)
			return { StatusCode = 404, Body = `no {request.Url}` }
		end
		SettingsServer.get(world, grace, "discord", { Test = true })
		world:run(8)
		SettingsServer.get(world, grace, "discord", { Test = true })
		local config = world:require(world.game.ServerScriptService.Keystone.Config)
		for _, place in
			{
				page = snapshot,
				status = status,
				saved = SettingsServer.saved(world) or {},
				config = config,
				output = world.output,
				errors = world.errors,
				log = SettingsServer.module(world, "Log"),
				settings = SettingsServer.module(world, "Settings").GetLayered(),
			}
		do
			local text = flatten(place)
			hasNot(text, TOKEN)
			hasNot(text, ID)
		end
		for _, entry in world.traffic do
			local text = flatten(entry.arguments) .. flatten(entry.results)
			assert(not string.find(text, TOKEN, 1, true), "the address was sent to a device")
		end
	end
end)

test("only addresses of webhooks at Discord are taken from the configuration", function()
	local world = start()
	local Webhook = SettingsServer.module(world, "Services.Alerts.Webhook")
	local good = `{ID}/{TOKEN}`
	same(Webhook.Read(ADDRESS), good)
	same(Webhook.Read(`https://discordapp.com/api/webhooks/{good}`), good)
	same(Webhook.Read(`https://canary.discord.com/api/v9/webhooks/{good}/`), good)
	for _, bad in
		{
			`http://discord.com/api/webhooks/{good}`,
			`https://discord.com.evil.example/api/webhooks/{good}`,
			`https://evil.example/discord.com/api/webhooks/{good}`,
			`https://discord.com@evil.example/api/webhooks/{good}`,
			`https://evildiscord.com/api/webhooks/{good}`,
			`https://discord.com/api/webhooks/{good}/github`,
			`https://discord.com/api/webhooks/{good}?thread_id=1`,
			`https://discord.com/api/webhooks/../users/{TOKEN}`,
			`https://discord.com/api/channels/{good}`,
			`https://discord.com/api/webhooks/{ID}/short`,
			"",
			5,
		}
	do
		same(Webhook.Read(bad), nil, tostring(bad))
	end

	local other, grace =
		start({ secrets = {}, Discord = { Webhook = `https://evil.example/api/webhooks/{good}` } })
	SettingsServer.join(other, "Bob", 10)
	run(other, grace, "kick Bob")
	other:run(5)
	same(#other.http, 0, "requests to another site")
	same(SettingsServer.get(other, grace, "discord", {}).State, "wrong")
end)

test("a secret that leads to another site never gets a message", function()
	local world, grace, posted = start({ secrets = { DiscordWebhook = "https://evil.example/hook" } })
	local seen = {}
	world.httpHandler = function(request)
		table.insert(seen, request)
		return { Body = '{"type":1,"id":"5","token":"nope"}' }
	end
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob for reasons")
	world:run(30)
	same(#posted, 0)
	assert(#seen >= 1, "it wasn't looked at")
	for _, request in seen do
		same(request.Method, "GET", "method")
		same(request.Body, nil, "body")
	end
	same(SettingsServer.get(world, grace, "discord", {}).State, "wrong")
end)

test("one lost request doesn't make a good address a wrong one", function()
	local isLost = true
	local world, grace, posted = start(nil, function()
		if isLost then
			isLost = false
			error("Timedout")
		end
		return nil
	end)
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob")
	world:run(8)
	same(#posted, 1, "messages")
	same(posted[1].Url, POSTED_TO)
	world:assertNoErrors()
end)

test("a secret can have only the end of the address", function()
	local world, grace, posted = start({ secrets = { DiscordWebhook = `{ID}/{TOKEN}` } })
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob")
	world:run(8)
	same(#posted, 1, "messages")
	same(posted[1].Url, POSTED_TO)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- when Discord says no

test("many alerts come together, and nothing slows the commands that made them", function()
	local world, _, posted = start()
	local Alerts = alerts(world)
	local before = world.scheduler.now
	for index = 1, 60 do
		Alerts.Post("Kick", { People = { { UserId = index, Name = `P{index}` } }, Reason = "x" })
	end
	same(world.scheduler.now, before, "time that it took")
	world:run(30)
	assert(#posted <= 2, `{#posted} messages for 60 alerts`)
	local all = ""
	for _, message in posted do
		assert(#message.Body.embeds <= 10, "too many embeds")
		all ..= message.Text
	end
	for index = 1, 60 do
		has(all, `ID {index})`)
	end
	world:assertNoErrors()
end)

test("when there is too much, what matters least is left out, and the message says how many", function()
	local blocked = true
	local world, _, posted = start(nil, function(request)
		return if blocked and request.Method == "POST"
			then { StatusCode = 429, Headers = { ["Retry-After"] = "20" } }
			else nil
	end)
	local Alerts = alerts(world)
	Alerts.Post("Ban", { People = { { UserId = 7, Name = "Important" } } })
	for index = 1, 200 do
		Alerts.Post("Warning", { People = { { UserId = 1000 + index, Name = `P{index}` } }, Reason = "x" })
	end
	world:run(5)
	blocked = false
	world:run(120)
	has(posted[1].Text, "Important")
	has(posted[1].Body.content, "121 alerts were left out")
	world:assertNoErrors()
end)

test("Retry-After is respected, in the header and in the body, and nothing is lost or sent twice", function()
	for _, limit in
		{
			{ StatusCode = 429, Headers = { ["retry-after"] = "30" } },
			{
				StatusCode = 429,
				Body = '{"message":"You are being rate limited.","retry_after":30.5,"global":false}',
			},
		}
	do
		local tries = {}
		local world, grace, posted = start(nil, function(request, _)
			if request.Method == "POST" then
				table.insert(tries, request)
				if #tries == 1 then
					return limit
				end
			end
			return nil
		end)
		SettingsServer.join(world, "Bob", 10)
		run(world, grace, "kick Bob")
		world:run(6)
		same(#tries, 1, "requests")
		same(SettingsServer.get(world, grace, "discord", {}).State, "limited")
		-- The test has to wait as well.
		local answer = SettingsServer.get(world, grace, "discord", { Test = true })
		same(#tries, 1, "requests with a test")
		same(answer.State, "limited")
		world:run(15)
		same(#tries, 1, "requests before the time is over")
		world:run(20)
		same(#tries, 2, "requests after it")
		same(#posted, 1, "messages")
		world:assertNoErrors()
	end
end)

test("a nonsense Retry-After doesn't stop or break anything", function()
	for _, text in { "nan", "-5", "soon", "inf", "99999999999" } do
		local tries = 0
		local world, grace = start(nil, function(request)
			if request.Method == "POST" then
				tries += 1
				return { StatusCode = 429, Headers = { ["Retry-After"] = text } }
			end
			return nil
		end)
		SettingsServer.join(world, "Bob", 10)
		run(world, grace, "kick Bob")
		world:run(60)
		assert(tries >= 1 and tries <= 8, `{tries} requests after "{text}"`)
		world:assertNoErrors()
	end
end)

test("a webhook that is gone is not asked again until somebody tests it", function()
	local isGone = true
	local world, grace, posted = start(nil, function()
		return if isGone then { StatusCode = 404, Body = "{}" } else nil
	end)
	for index = 1, 10 do
		SettingsServer.join(world, `P{index}`, 50 + index)
		run(world, grace, `kick P{index}`)
		world:run(10)
	end
	assert(#world.http <= 2, `{#world.http} requests to a webhook that is gone`)
	same(SettingsServer.get(world, grace, "discord", {}).State, "wrong")
	isGone = false
	same(SettingsServer.get(world, grace, "discord", { Test = true }).State, "sent")
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob")
	world:run(10)
	same(#posted, 2, "messages")
	has(posted[2].Body.content, "left out")
end)

test("no answer is tried again with longer pauses, and given up after some", function()
	local times = {}
	local world
	local grace
	world, grace = start(nil, function(request)
		if request.Method == "POST" then
			table.insert(times, world.scheduler.now)
			return { StatusCode = 503 }
		end
		return nil
	end)
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob")
	world:run(300)
	same(#times, 6, "tries")
	assert(times[6] - times[5] > times[3] - times[2], "the pauses don't grow")
	same(SettingsServer.get(world, grace, "discord", {}).State, "down")
	world:assertNoErrors()
end)

test("without HTTP requests or an address there is one line in the output and a state", function()
	local world, grace = start({ httpEnabled = false })
	SettingsServer.join(world, "Bob", 10)
	run(world, grace, "kick Bob")
	world:run(8)
	run(world, grace, "ban Eve 1d x")
	world:run(8)
	same(SettingsServer.get(world, grace, "discord", {}).State, "off")
	local said = 0
	for _, line in world.output do
		if string.find(line.text or line.message or "", "Discord alerts", 1, true) then
			said += 1
		end
	end
	same(said, 1, "lines about it")

	local other, owner = start({ secrets = {} })
	local status = SettingsServer.get(other, owner, "discord", {})
	same(status.State, "missing")
	same(#status.Steps, 3, "steps")
	same(#other.http, 0, "requests")
end)

test(
	"what waits is sent when the server closes, and closing doesn't take long when Discord is away",
	function()
		local world, _, posted = start()
		alerts(world).Post("Kick", { People = { { UserId = 5, Name = "Bob" } } })
		same(#posted, 0)
		assert(world:shutdown(), "closing took too long")
		same(#posted, 1, "messages")

		local away = start(nil, function()
			return { StatusCode = 429, Headers = { ["Retry-After"] = "600" } }
		end)
		alerts(away).Post("Kick", { People = { { UserId = 5, Name = "Bob" } } })
		away:run(5)
		local before = away.scheduler.now
		assert(away:shutdown(), "closing took too long")
		assert(away.scheduler.now - before < 13, "closing waited for Discord")
	end
)

----------------------------------------------------------------------------------------- the page

test("only creators can ask about it or send tests, and not many at once", function()
	local world, grace, posted = start({ Discord = { Enabled = false } })
	local adam = SettingsServer.join(world, "Adam", 2)
	local bob = SettingsServer.join(world, "Bob", 10)
	for _, player in { adam, bob } do
		for _, params in { {}, { Test = true } } do
			same(SettingsServer.ask(world, player, "discord", params).Ok, false, "answer")
		end
	end
	same(#world.http, 0, "requests by others")
	for _ = 1, 4 do
		SettingsServer.get(world, grace, "discord", { Test = true })
	end
	assert(#posted == 1, `{#posted} tests in 4 seconds`)
	same(posted[1].Body.embeds[1].title, "It works")
	-- Anything but true isn't a test.
	world:run(10)
	SettingsServer.get(world, grace, "discord", { Test = "yes" })
	same(#posted, 1)
	world:assertNoErrors()
end)

test("the page shows how it is, and the button tries it", function()
	local isGone = true
	local world, client, get, _, store =
		SettingsClient.start({ secrets = { DiscordWebhook = ADDRESS }, httpEnabled = true })
	local posted = playDiscord(world, function()
		return if isGone then { StatusCode = 404 } else nil
	end)
	SettingsClient.open(world, client, get)
	client:run(function()
		store.Show("discord")
	end)
	world:run(2)
	assert(SettingsClient.says(client, "Not tried yet"), "it doesn't say that it wasn't tried")
	SettingsClient.press(world, client, "Send a test")
	world:run(2)
	assert(SettingsClient.says(client, "Wrong address"), "it doesn't say that the address is wrong")
	isGone = false
	world:run(6)
	SettingsClient.press(world, client, "Send a test")
	world:run(2)
	assert(SettingsClient.says(client, "It works"), "it doesn't say that it works")
	assert(
		SettingsClient.says(client, "Sent. If it is in your channel, turn on Post to Discord."),
		"it doesn't say what to do"
	)
	same(#posted, 1, "tests that arrived")
	world:assertNoErrors()
end)

test("whoever erases a player's data is told about the messages in Discord", function()
	local world, grace = start()
	run(world, grace, "eraseuser 10")
	world:run(2)
	local isTold = false
	for _, entry in world.traffic do
		if string.find(flatten(entry.arguments), "delete by hand", 1, true) then
			isTold = true
		end
	end
	assert(isTold, "nobody was told")
	same(GRACE, grace.UserId)
end)

Harness.finish()
