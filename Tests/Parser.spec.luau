--[[
	What typed text means: the command grammar, durations, argument types and player selectors.
	The last two run on the real server modules.
]]

local Harness = require("./Harness")
local Sandbox = require("./Harness/Sandbox")

local CFrame, Color3 = Harness.types.CFrame, Harness.types.Color3
local test = Harness.test

local OWNER, ADMIN, MOD, HELPER = 1, 10, 20, 30

local function start(options)
	options = options or {}
	options.configure = function(config)
		local members = { admin = ADMIN, moderator = MOD, helper = HELPER }
		for _, role in config.Roles do
			if members[role.Id] then
				role.Members.Users = { members[role.Id] }
			end
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	return world
end

--- A server module, by path inside src.
local function load(world, path)
	return world:awaitAs(world.server, function()
		local module = world.game.ServerScriptService.Keystone
		for _, name in string.split(path, "/") do
			module = module[name]
		end
		return Sandbox.require(world.server, module)
	end)
end

local function equal(actual, expected, what)
	assert(actual == expected, `{what or "value"}: expected {expected}, got {actual}`)
end

local function list(values)
	return `[{table.concat(values, "|")}]`
end

local plain = Harness.new()
local Parser = load(plain, "Shared/Parser")
local Duration = load(plain, "Shared/Duration")

----------------------------------------------------------------------------------------------- grammar

local function words(text)
	local values = {}
	for _, token in Parser.Tokenize(text) do
		table.insert(values, token.Value)
	end
	return list(values)
end

test("words, quotes and escapes", function()
	equal(words("kick bob"), "[kick|bob]")
	equal(words("  kick \t bob  "), "[kick|bob]")
	equal(words(""), "[]")
	equal(words("   "), "[]")
	equal(words('say "hello there" bob'), "[say|hello there|bob]")
	equal(words('say "a \\"b\\" c"'), '[say|a "b" c]')
	equal(words('say "a \\\\ b"'), "[say|a \\ b]")
	equal(words('say "a \\n b"'), "[say|a \\n b]", "other escapes stay as typed")
	equal(words('say ""'), "[say|]")
	equal(words("say “hello there” bob"), "[say|hello there|bob]", "curly quotes")
	equal(words('it"s fine'), '[it"s|fine]', "a quote inside a word is only a character")
	equal(words('"a""b"'), "[a|b]")
	equal(words("say héllo wörld"), "[say|héllo|wörld]")
end)

test("tokens know where they are and whether they are finished", function()
	local text = '  give "Big sword'
	local tokens = Parser.Tokenize(text)
	equal(#tokens, 2)
	equal(string.sub(text, tokens[1].Start, tokens[1].Finish), "give")
	equal(tokens[2].Raw, '"Big sword')
	equal(tokens[2].Value, "Big sword")
	equal(tokens[2].Closed, false)
	equal(tokens[2].Quoted, true)
	equal(tokens[1].Closed, true)

	-- Whatever is typed, tokens cover their own text and nothing overlaps.
	local random = Harness.types.Random.new(7)
	local alphabet = { "a", " ", '"', "\\", "&&", "“", "”", "é", "-", "\t" }
	for _ = 1, 400 do
		local pieces = {}
		for index = 1, random:NextInteger(0, 14) do
			pieces[index] = alphabet[random:NextInteger(1, #alphabet)]
		end
		local sample = table.concat(pieces)
		local last = 0
		for _, token in Parser.Tokenize(sample) do
			assert(token.Start > last and token.Finish >= token.Start, sample)
			equal(string.sub(sample, token.Start, token.Finish), token.Raw, sample)
			last = token.Finish
		end
		assert(last <= #sample, sample)
	end
end)

test("prefix and chains", function()
	local function segments(text)
		local parts = {}
		for _, segment in Parser.Parse(text, ";") do
			local values = {}
			for _, token in segment.Tokens do
				table.insert(values, token.Value)
			end
			table.insert(parts, table.concat(values, " "))
		end
		return list(parts)
	end
	equal(segments(";kick bob"), "[kick bob]")
	equal(segments("  ;kick bob"), "[kick bob]")
	equal(segments("kick bob"), "[kick bob]", "the prefix is optional")
	equal(segments(";;kick"), "[;kick]", "only one prefix is taken off")
	equal(segments("heal me && fly me"), "[heal me|fly me]")
	equal(segments("heal me&&fly me"), "[heal me&&fly me]", "needs to stand alone")
	equal(segments('say "a && b" && fly'), "[say a && b|fly]")
	equal(segments("heal &&"), "[heal|]", "an empty segment is kept for autocomplete")
	equal(segments("&& &&"), "[||]")
	equal(segments(""), "[]")
	equal(#Parser.Parse("", ";"), 1)
end)

test("the rest of a line keeps quotes and spacing", function()
	local function rest(text, index)
		return Parser.Rest(text, Parser.Parse(text, ";")[1], index)
	end
	equal(rest(";say hello   there ", 2), "hello   there")
	equal(rest(';say "hello there"', 2), "hello there")
	equal(rest(';say "a" and "b"', 2), '"a" and "b"')
	equal(rest(";say hi && heal me", 2), "hi")
	equal(rest(";say", 2), "")
end)

test("quoting a value brings it back unchanged", function()
	for _, value in { "bob", "", "Big sword", 'a "b" c', '"', "a\\b c", "\\", "&&", "“x”", "tab\there" } do
		local quoted = Parser.Quote(value)
		local tokens = Parser.Tokenize(`give {quoted} bob`)
		equal(#tokens, 3, quoted)
		equal(tokens[2].Value, value, quoted)
	end
	equal(Parser.Quote("bob"), "bob")
end)

test("usage text", function()
	equal(
		Parser.Usage("kick", {
			{ Name = "players", Type = "players" },
			{ Name = "reason", Type = "text", Optional = true },
			{ Name = "times", Type = "number", Default = "1" },
		}),
		"kick <players> [reason] [times]"
	)
end)

--------------------------------------------------------------------------------------------- durations

test("durations", function()
	for text, seconds in
		{
			["30"] = 1800,
			["45s"] = 45,
			["30m"] = 1800,
			["1h30m"] = 5400,
			["2hrs"] = 7200,
			["7d"] = 604800,
			["1W"] = 604800,
			["2mo"] = 5184000,
			["1year"] = 31536000,
			["3days"] = 259200,
			perm = math.huge,
			Forever = math.huge,
		}
	do
		equal(Duration.Parse(text), seconds, text)
	end
	for _, text in
		{ "", "abc", "5x", "1h30", "-5m", "1.5h", "0", "0s", "h", "1 h", "nan", string.rep("9", 400) }
	do
		equal(Duration.Parse(text), nil, `"{text}"`)
	end

	equal(Duration.Format(0), "0 seconds")
	equal(Duration.Format(1), "1 second")
	equal(Duration.Format(90), "1 minute 30 seconds")
	equal(Duration.Format(3600), "1 hour")
	equal(Duration.Format(3601), "1 hour", "a gap ends it rather than reading 1 hour 1 second")
	equal(Duration.Format(100000), "1 day 3 hours")
	equal(Duration.Format(math.huge), "permanently")
end)

--------------------------------------------------------------------------------------- argument types

--- Parses text as an argument type for a player. Returns the value, or nil and the problem.
local function parser(world, player)
	local Arguments = load(world, "Server/Arguments")
	return function(typeName, text, spec)
		spec = spec or {}
		spec.Name = spec.Name or "value"
		spec.Type = typeName
		local ok, value, note = world:awaitAs(world.server, function()
			return Arguments.Get(typeName).Parse(player, text, spec)
		end)
		if ok then
			return value, note
		end
		assert(type(value) == "string", "a refusal needs a reason")
		return nil, value
	end
end

test("numbers", function()
	local world = start()
	local parse = parser(world, world:addPlayer({ Name = "Owner", UserId = OWNER }))
	equal(parse("number", "12.5"), 12.5)
	equal(parse("number", "-3"), -3)
	equal(parse("number", "+3"), 3)
	equal(parse("number", ".5"), 0.5)
	for _, wrong in { "nan", "inf", "-inf", "0x10", "1e5", "", "-", ".", "1,5", "5 ", "five" } do
		equal(parse("number", wrong), nil, `"{wrong}"`)
	end
	equal(parse("number", "11", { Max = 10 }), nil)
	equal(parse("number", "0", { Min = 1 }), nil)
	equal(parse("number", "10", { Min = 1, Max = 10 }), 10)
	equal(parse("integer", "5"), 5)
	equal(parse("integer", "5.5"), nil)
	equal(parse("integer", "x"), nil)
	-- So many digits that they overflow must not become infinity.
	local huge = parse("number", string.rep("9", 400))
	assert(huge == nil, `400 digits were read as {huge}`)
end)

test("text, switches, options, durations and colours", function()
	local world = start()
	local parse = parser(world, world:addPlayer({ Name = "Owner", UserId = OWNER }))
	equal(parse("string", "ééé", { MaxLength = 3 }), "ééé", "counts characters, not bytes")
	equal(parse("string", "éééé", { MaxLength = 3 }), nil)
	equal(parse("text", string.rep("a", 201)), nil, "has a limit by default")
	equal(parse("string", "bad\255"), nil)

	equal(parse("boolean", "ON"), true)
	equal(parse("boolean", "no"), false)
	equal(parse("boolean", "maybe"), nil)

	local options = { Options = { "Wave", "Walk", "Sit" } }
	equal(parse("option", "sit", options), "Sit")
	equal(parse("option", "wav", options), "Wave")
	local _, problem = parse("option", "wa", options)
	assert(string.find(problem, "Wave, Walk, Sit", 1, true))

	equal(parse("duration", "1h", { Min = 60, Max = 7200 }), 3600)
	equal(parse("duration", "10s", { Min = 60 }), nil)
	equal(parse("duration", "perm", { Max = 7200 }), nil)
	equal(parse("duration", "perm"), math.huge)

	equal(parse("color", "#336699"), Color3.fromHex("#336699"))
	equal(parse("color", "336699"), Color3.fromHex("#336699"))
	equal(parse("color", "255, 128, 0"), Color3.fromRGB(255, 128, 0))
	assert(parse("color", "Red"))
	for _, wrong in { "256,0,0", "#33669", "reddish", "1,2", "" } do
		equal(parse("color", wrong), nil, `"{wrong}"`)
	end

	equal(parse("role", "MODERATOR").Id, "moderator")
	equal(parse("role", "king"), nil)
end)

test("users who are not here are looked up and ranked", function()
	local world = start({
		users = { { Name = "Offline", UserId = 900 }, { Name = "TheAdmin", UserId = ADMIN } },
	})
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	world:addPlayer({ Name = "Bob", UserId = 41 })
	world:addPlayer({ Name = "Bobby", UserId = 42 })
	world:run(1)
	local parse = parser(world, mod)
	equal(parse("user", "bob").UserId, 41, "an exact name wins over a beginning")
	equal(parse("user", "bobb").UserId, 42)
	equal(parse("user", "@bobby").UserId, 42)
	equal(parse("user", "@bobb"), nil, "an at sign means exactly this name")
	equal(parse("user", "me").UserId, MOD)
	equal(parse("user", "offline").UserId, 900)
	equal(parse("user", "900").Name, "Offline")
	equal(parse("user", "41").Player.Name, "Bob")
	local _, problem = parse("user", "bo")
	assert(string.find(problem, "could be", 1, true), "guessed instead of asking")
	equal(parse("user", "nobodyhere"), nil)
	equal(parse("user", "123456789"), nil)
	equal(parse("user", "bad name!"), nil)
	equal(parse("user", "theadmin"), nil, "an absent admin is above a moderator")
	equal(parse("user", "theadmin", { Scope = "any" }).UserId, ADMIN)
	world.failing["Players"] = true
	equal(parse("user", "offline"), nil)
end)

--------------------------------------------------------------------------------------------- targets

--- A server with one person of every kind, and a function that resolves text to sorted names.
local function crowd()
	local world = start()
	local game = world.game
	local function team(name)
		local created = Harness.createInstance and Harness.createInstance(world, "Team")
			or require("./Harness/Instances").new(world, "Team").proxy
		created.Name = name
		created.AutoAssignable = false
		created.Parent = game.Teams
		return created
	end
	local red, redwood = team("Red"), team("Redwood")
	local players = {
		Mod = world:addPlayer({ Name = "Mod", UserId = MOD, Team = red, friends = { 41 } }),
		Boss = world:addPlayer({ Name = "Boss", UserId = ADMIN, Team = red }),
		Helper = world:addPlayer({ Name = "Helper", UserId = HELPER }),
		Joanna = world:addPlayer({ Name = "Joanna", DisplayName = "Ann", UserId = 41, Team = red }),
		Jonas = world:addPlayer({ Name = "Jonas", DisplayName = "Twin", UserId = 42, Team = redwood }),
		Jo = world:addPlayer({ Name = "Jo", DisplayName = "Twin", UserId = 43, AccountAge = 2 }),
	}
	world:run(1)
	for index, name in { "Mod", "Boss", "Helper", "Joanna", "Jonas", "Jo" } do
		players[name].Character:PivotTo(CFrame.new((index - 1) * 10, 3, 0))
	end
	local Targets = load(world, "Server/Targets")

	--- Names, or the problem after a "!". Gives the number left out as a second result.
	local function resolve(text, scope, executor)
		local resolution, problem = world:awaitAs(world.server, function()
			return Targets.Resolve(executor or players.Mod, text, scope or "any")
		end)
		if not resolution then
			return `!{problem}`
		end
		local names = {}
		for _, player in resolution.Players do
			table.insert(names, player.Name)
		end
		table.sort(names)
		return table.concat(names, " "), resolution.Skipped
	end
	return world, players, resolve
end

local function assertProblem(result, fragment)
	assert(string.sub(result, 1, 1) == "!", `expected a refusal, got "{result}"`)
	assert(string.find(result, fragment, 1, true), `"{result}" lacks "{fragment}"`)
end

test("names: exact first, then a unique beginning, never a guess", function()
	local _, _, resolve = crowd()
	equal(resolve("jo"), "Jo", "an exact username wins")
	equal(resolve("JONAS"), "Jonas")
	equal(resolve("joa"), "Joanna")
	equal(resolve("ann"), "Joanna", "display names work")
	assertProblem(resolve("j"), "could be")
	assertProblem(resolve("twin"), "@Jo")
	assertProblem(resolve("nobody"), 'No player here is called "nobody".')
	equal(resolve("@jo"), "Jo")
	assertProblem(resolve("@joa"), "has the username")
	assertProblem(resolve(""), "Nobody matches")
	assertProblem(resolve(",,"), "Nobody matches")
	assertProblem(resolve("oanna"), "No player here", "the middle of a name is not enough")
end)

test("selectors", function()
	local world, players, resolve = crowd()
	equal(resolve("me"), "Mod")
	equal(resolve("all"), "Boss Helper Jo Joanna Jonas Mod")
	equal(resolve("OTHERS"), "Boss Helper Jo Joanna Jonas")
	equal(resolve("nearest"), "Boss")
	equal(resolve("farthest"), "Jo")
	equal(resolve("team"), "Boss Joanna Mod")
	equal(resolve("enemies"), "Helper Jo Jonas")
	equal(resolve("staff"), "Boss Helper Mod")
	equal(resolve("nonstaff"), "Jo Joanna Jonas")
	equal(resolve("friends"), "Joanna")
	equal(resolve("%red"), "Boss Joanna Mod", "an exact team name wins over Redwood")
	equal(resolve("%redw"), "Jonas")
	assertProblem(resolve("%re"), "could be")
	assertProblem(resolve("%blue"), "No team")
	equal(resolve("role:helper"), "Helper")
	assertProblem(resolve("role:king"), "no role")
	equal(resolve("radius:25"), "Boss Helper")
	assertProblem(resolve("radius:x"), "needs a number")
	assertProblem(resolve("radius:-1"), "needs a number")
	assertProblem(resolve("radius:nan"), "needs a number")
	equal(resolve("newer:30"), "Jo")

	equal(#string.split(resolve("#3"), " "), 3)
	equal(resolve("#99"), "Boss Helper Jo Joanna Jonas Mod")
	assertProblem(resolve("#0"), "whole number")
	assertProblem(resolve("#1.5"), "whole number")
	equal(#string.split(resolve("random"), " "), 1)

	players.Jo.Character.Humanoid.Health = 0
	equal(resolve("dead"), "Jo")
	equal(resolve("alive"), "Boss Helper Joanna Jonas Mod")
	world:assertNoErrors()
end)

test("lists and exclusions", function()
	local _, _, resolve = crowd()
	equal(resolve("jo,jonas"), "Jo Jonas")
	equal(resolve(" jo , jonas "), "Jo Jonas")
	equal(resolve("jo,jo,@jo"), "Jo", "nobody counts twice")
	equal(resolve("all,-staff"), "Jo Joanna Jonas")
	equal(resolve("-staff,all"), "Jo Joanna Jonas", "the order does not matter")
	equal(resolve("-jo,-jonas"), "Boss Helper Joanna Mod", "only exclusions start from everyone")
	assertProblem(resolve("jo,-jo"), "Nobody matches")
	assertProblem(resolve("jo,nobody"), "No player here", "one mistake stops the whole list")
	assertProblem(resolve("all,-nobody"), "No player here", "even in an exclusion")
end)

test("hierarchy: naming someone above you is refused, groups leave them out", function()
	local _, players, resolve = crowd()
	assertProblem(resolve("boss", "manage"), "You can't do that to Boss: Admin is not below your role.")
	assertProblem(resolve("@boss,jo", "manage"), "You can't do that to Boss")
	local names, skipped = resolve("all", "manage")
	equal(names, "Helper Jo Joanna Jonas Mod", "acting on yourself is fine")
	equal(skipped, 1)
	assertProblem(resolve("role:admin", "manage"), "same role as you or a higher one")
	assertProblem(resolve("mod", "manage", players.Helper), "You can't do that")
	equal(resolve("staff", "manage", players.Boss), "Boss Helper Mod")
	names = resolve("all,-boss", "manage")
	equal(names, "Helper Jo Joanna Jonas Mod")
	equal(resolve("boss", "any"), "Boss")
end)

test("someone whose role is still loading can't be acted on", function()
	local world, players, _ = crowd()
	local Targets = load(world, "Server/Targets")
	world.latency = 5
	world:addPlayer({ Name = "Newcomer", UserId = 77 })
	local Permissions = load(world, "Server/Permissions")
	local newcomer = world.game.Players.Newcomer
	if not Permissions.CanManage(players.Mod, newcomer) then
		local _, problem = Targets.Resolve(players.Mod, "newcomer", "manage")
		assert(problem and string.find(problem, "You can't do that", 1, true))
	end
	world:run(20)
	assert(Permissions.CanManage(players.Mod, newcomer))
	assert(Targets.Resolve(players.Mod, "newcomer", "manage"))
end)

test("the player type wants exactly one", function()
	local world, players = crowd()
	local parse = parser(world, players.Mod)
	equal(parse("player", "jo").Name, "Jo")
	local _, problem = parse("player", "all", { Scope = "any" })
	equal(problem, 'value takes one player, but "all" matches 6.')
	local everyone, note = parse("players", "all")
	equal(#everyone, 5)
	equal(note, "Left out 1 with your role or higher.")
	equal(parse("team", "redw").Name, "Redwood")
	equal(parse("team", "x"), nil)
end)

Harness.finish()
