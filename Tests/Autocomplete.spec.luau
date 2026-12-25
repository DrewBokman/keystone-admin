--[[
	Autocomplete, without a Roblox environment: Shared/Autocomplete.luau and what it uses are pure
	functions, so they are loaded directly. The last part runs the same lines through the real
	Dispatcher, with small stand-ins for the services around it, to see that both agree.

	In the texts below, "|" is the caret. Without one it is at the end.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Harness = require("./Harness")

--- Loads modules that require each other through script.Parent. Some can be replaced, by path,
--- and extra globals can be given.
local function newLoader(replaced: { [string]: any }?, globals: { [string]: any }?): (path: string) -> any
	local loaded = table.clone(replaced or {})
	local load

	local function node(path)
		return setmetatable({}, {
			__index = function(_, key)
				if key == "Parent" then
					return node(string.match(path, "^(.*)/[^/]*$") or "")
				end
				return node(`{path}/{key}`)
			end,
			__call = function()
				return path
			end,
		})
	end

	function load(path)
		if loaded[path] == nil then
			local source = fs.readFile(`{path}.luau`)
			local environment = table.clone(globals or {})
			environment.script = node(path)
			environment.require = function(target)
				return load(target())
			end
			local chunk = luau.load(luau.compile(source, { optimizationLevel = 2 }), {
				debugName = path,
				environment = environment,
				injectGlobals = true,
			})
			loaded[path] = chunk()
		end
		return loaded[path]
	end
	return load
end

local load = newLoader()
local Autocomplete = load("src/Shared/Autocomplete")
local Fuzzy = load("src/Shared/Fuzzy")
local Parser = load("src/Shared/Parser")
local Selectors = load("src/Shared/Selectors")

local test = Harness.test

local function show(value)
	return if type(value) == "string" then string.format("%q", value) else tostring(value)
end

local function equal(actual, expected, what)
	if actual ~= expected then
		error(`{what or "value"}: expected {show(expected)}, got {show(actual)}`, 2)
	end
end

local function listEqual(actual, expected, what)
	equal(table.concat(actual, " | "), table.concat(expected, " | "), what)
end

local function command(name, category, description, args, extra)
	return {
		Name = name,
		Aliases = extra and extra.Aliases or {},
		Category = category,
		Description = description,
		Args = args or {},
		Dangerous = extra ~= nil and extra.Dangerous == true,
	}
end

local PLAYERS = { Name = "players", Type = "players" }
local REASON = { Name = "reason", Type = "text", Optional = true, MaxLength = 20 }

local catalog = {
	Role = { Id = "moderator", Name = "Moderator", Level = 200, Color = "#5BA8F5" },
	Roles = {
		{ Id = "owner", Name = "Owner", Level = 1000, Color = "#F2B84B" },
		{ Id = "moderator", Name = "Moderator", Level = 200, Color = "#5BA8F5" },
		{ Id = "helper", Name = "Helper", Level = 100, Color = "#5EC2B7" },
		{ Id = "player", Name = "Player", Level = 0, Color = "#A3ABB8" },
	},
	Commands = {
		command("kick", "Moderation", "Removes players from this server.", { PLAYERS, REASON }, {
			Aliases = { "boot" },
		}),
		command("ban", "Moderation", "Bans someone from the whole experience.", {
			{ Name = "user", Type = "user" },
			{ Name = "duration", Type = "duration", Default = "perm" },
			REASON,
		}, { Dangerous = true }),
		command("clearwarnings", "Moderation", "Deletes every warning.", { PLAYERS }),
		command("goto", "Teleport", "Takes you to a player.", {
			{ Name = "player", Type = "player", Scope = "any" },
		}, { Aliases = { "to" } }),
		command("send", "Teleport", "Sends players to another player.", {
			PLAYERS,
			{ Name = "destination", Type = "player", Scope = "any" },
		}, { Aliases = { "tp", "teleport" } }),
		command("follow", "Teleport", "Walks after one player.", { { Name = "player", Type = "player" } }),
		command("fly", "Movement", "Lets players rise into the air.", {
			{ Name = "players", Type = "players", Default = "me" },
			{
				Name = "speed",
				Type = "number",
				Min = 1,
				Max = 100,
				Default = "16",
				Description = "Studs a second",
			},
		}),
		command("unfly", "Movement", "Stops flight.", {
			{ Name = "players", Type = "players", Default = "me" },
		}),
		command("team", "Character", "Moves players to a team.", {
			PLAYERS,
			{ Name = "team", Type = "team" },
		}),
		command("temprole", "Roles", "Gives someone a role for a while.", {
			{ Name = "user", Type = "user" },
			{ Name = "role", Type = "role" },
			{ Name = "duration", Type = "duration", Min = 60, Max = 86400 * 7 },
		}),
		command("lock", "Server", "Keeps new people out.", {
			{ Name = "state", Type = "boolean", Default = "on" },
			{ Name = "note", Type = "string", Optional = true },
		}),
		command("music", "Server", "Plays a song.", {
			{ Name = "song", Type = "option", Options = { "Calm", "Calm Night", "Party" } },
			{ Name = "times", Type = "integer", Optional = true, Min = 1 },
		}),
		command("wind", "World", "Lets the wind blow.", {
			{
				Name = "strength",
				Type = "option",
				Options = { "weak", "strong" },
				Also = { ["1"] = "weak", ["2"] = "strong", breeze = "weak" },
				Words = { weak = "moves leaves" },
			},
		}),
		command("ambient", "World", "Sets the colour of light in shade.", {
			{ Name = "color", Type = "color" },
		}),
		command("give", "Tools", "Gives players a tool.", { PLAYERS, { Name = "tool", Type = "tool" } }),
		command("explain", "General", "Explains a command.", { { Name = "command", Type = "command" } }),
		command("respawnall", "Character", "Respawns everyone."),
		command("announce", "Server", "Shows a message to everyone.", {
			{ Name = "message", Type = "text", MaxLength = 100, Description = "What to say" },
		}),
	},
	Queries = {},
	Lists = {
		role = { "owner", "moderator", "helper", "player" },
		color = { "blue", "green", "red" },
		tool = { "Sword", "Big Sword", 'The "Blade"', "Say “hi”" },
	},
	Interface = {
		Prefix = ";",
		CommandBarKey = "Semicolon",
		PanelKey = "F4",
		Accent = "#5EC2B7",
		MaxInputLength = 600,
	},
}

local mia = { UserId = 1, Name = "Mia", DisplayName = "Mia", Team = "Red Team", Role = "moderator" }
local PEOPLE = {
	mia,
	{ UserId = 20, Name = "bobby_1", DisplayName = "Bob", Team = "Blue", Role = "player" },
	{ UserId = 3141592, Name = "Bobcat", DisplayName = "Bobcat", Team = "Red Team", Role = "owner" },
	{ UserId = 40, Name = "BuildMaster", DisplayName = "Zoë", Team = "Blue", Role = "helper" },
	{ UserId = 50, Name = "all", DisplayName = "Alan", Role = "player" },
	{ UserId = 60, Name = "Carl", DisplayName = "Alice", Role = "player" },
	{ UserId = 70, Name = "12345", DisplayName = "Digits", Role = "player" },
	{ UserId = 80, Name = "Peer", DisplayName = "Peer", Role = "moderator" },
}
local world = {
	Me = mia,
	People = PEOPLE,
	Teams = { { Name = "Red Team", Color = "#FF0000" }, { Name = "Blue" }, { Name = "Black, White" } },
}

local function split(input)
	local caret = string.find(input, "|", 1, true)
	if caret then
		return string.sub(input, 1, caret - 1) .. string.sub(input, caret + 1), caret
	end
	return input, #input + 1
end

local function complete(input, usage)
	local text, caret = split(input)
	return Autocomplete.Complete({
		Text = text,
		Cursor = caret,
		Catalog = catalog,
		World = world,
		Usage = usage,
	}),
		text
end

local function labels(input, usage)
	local result = {}
	for _, suggestion in complete(input, usage).Suggestions do
		table.insert(result, suggestion.Label)
	end
	return result
end

local function find(input, label)
	local result, text = complete(input)
	for _, suggestion in result.Suggestions do
		if suggestion.Label == label then
			return suggestion, text
		end
	end
	error(`{show(input)} does not suggest {show(label)}, only {table.concat(labels(input), " | ")}`, 3)
end

--- The text after accepting a suggestion, with the caret marked.
local function accept(input, label)
	local suggestion, text = find(input, label)
	local new, caret = Autocomplete.Apply(text, suggestion)
	return `{string.sub(new, 1, caret - 1)}|{string.sub(new, caret)}`
end

local function spans(input)
	local result, text = complete(input)
	local parts = {}
	for _, span in result.Spans do
		local part = string.sub(text, span.Start, span.Finish)
		if string.find(part, "%S") then
			table.insert(parts, `{span.Kind}:{string.match(part, "^%s*(.-)%s*$")}`)
		end
	end
	return parts
end

local function names(people)
	local result = {}
	for _, person in people do
		table.insert(result, person.Name)
	end
	return result
end

-- Commands ---------------------------------------------------------------------------------------

test("command names: exact, then beginning, then inside", function()
	listEqual(labels("fly"), { "fly", "unfly" })
	listEqual(labels("te"), { "team", "temprole", "send" })
	listEqual(labels("war"), { "clearwarnings" })
end)

test("aliases find the real name and say which alias it was", function()
	local suggestion = find("boot", "kick")
	equal(suggestion.Detail, "Also called boot. Removes players from this server.")
	equal(#suggestion.Matches, 0)
	listEqual(labels("to"), { "goto" })
	equal(accept("tel", "send"), "send |")
end)

test("the prefix is optional and stays", function()
	equal(accept(";ki", "kick"), ";kick |")
	equal(accept("  ; ki", "kick"), "  ; kick |")
	equal(accept("|;ki", "kick"), ";kick |")
	listEqual(labels(";ki"), labels("ki"))
end)

test("typing mistakes are guessed only when nothing begins with the text", function()
	for _, typed in { "kikc", "kcik", "kik", "kiick", "kixk" } do
		equal(labels(typed)[1], "kick", typed)
	end
	equal(labels("annuonce")[1], "announce")
	equal(labels("clrwrn")[1], "clearwarnings")
	listEqual(labels("ban"), { "ban" })
end)

test("a misspelled command is still offered after more was typed", function()
	equal(accept("kikc ada", "kick"), "kick ada|")
	equal(accept(";kikc bob some| reason", "kick"), ";kick bob some| reason")
	equal(accept("fly && kikc bob", "kick"), "fly && kick bob|")
	equal(complete("kikc ada").Problem, 'There is no command "kikc" you can use. Did you mean kick?')
	equal(complete("kikc ada").Ready, false)
	for _, typed in { "kikc", "kik", "kiick", "kixk", "kic", "kicj", "kickk", "KIKC" } do
		equal(
			complete(`{typed} ada`).Problem,
			`There is no command "{typed}" you can use. Did you mean kick?`
		)
	end
	for _, typed in { "kjjk", "ckik", "ki", "kicking", "bat" } do
		equal(complete(`{typed} ada`).Problem, `There is no command "{typed}" you can use.`)
	end
	-- Only whole names, not the beginning of one.
	equal(complete("clera bob").Problem, 'There is no command "clera" you can use.')
end)

test("descriptions are searched when no name fits", function()
	equal(labels("make fly")[1], "fly")
	equal(accept("please make me fly", "fly"), "fly |")
	listEqual(labels("everyone"), { "announce", "respawnall" })
	listEqual(labels("song"), { "music" })
	listEqual(labels("qqqq"), {})
	listEqual(labels("make "), {})
end)

test("usage only decides between equally good matches", function()
	listEqual(labels("te", { temprole = 5, send = 99 }), { "temprole", "team", "send" })
	listEqual(labels("fly", { unfly = 1000 }), { "fly", "unfly" })
end)

test("nothing typed: recent, common, then by category", function()
	local groups, order = {}, {}
	for _, suggestion in complete("", { music = 2, kick = 5 }).Suggestions do
		if order[#order] ~= suggestion.Group then
			table.insert(order, suggestion.Group)
		end
		groups[suggestion.Group] = groups[suggestion.Group] or {}
		table.insert(groups[suggestion.Group], suggestion.Label)
	end
	listEqual(groups.Recent, { "kick", "music" })
	listEqual(groups.Common, { "ban", "goto", "fly", "announce" })
	listEqual(order, {
		"Recent",
		"Common",
		"Character",
		"General",
		"Moderation",
		"Movement",
		"Roles",
		"Server",
		"Teleport",
		"Tools",
		"World",
	})
	equal(#complete("").Suggestions, #catalog.Commands)
	equal(complete("k").Suggestions[1].Group, nil)
end)

test("dangerous commands are marked", function()
	equal(find("ban", "ban").Dangerous, true)
	equal(find("kick", "kick").Dangerous, false)
end)

test("a command without arguments gets no space", function()
	equal(accept("respawn", "respawnall"), "respawnall|")
	equal(accept("lo", "lock"), "lock |")
end)

test("the caret can be inside or in front of a command", function()
	equal(accept("k|ack bob", "kick"), "kick| bob")
	equal(accept("|kick bob", "send"), "send| bob")
	equal(accept("fl|", "fly"), "fly |")
	equal(accept("fl| ", "fly"), "fly |")
end)

test("commands after &&", function()
	equal(accept("kick bob && fl", "fly"), "kick bob && fly |")
	equal(accept("kick bob &&", "fly"), "kick bob && fly |")
	equal(accept("kick bob && ", "fly"), "kick bob && fly |")
	equal(accept("kick bo| && fly", "Bob @bobby_1"), "kick bobby_1| && fly")
	equal(accept("fl| && kick bob", "fly"), "fly| && kick bob")
	equal(accept("fly && ki| && goto bob", "kick"), "fly && kick| && goto bob")
	listEqual(labels("fly &|& kick"), {})
	listEqual(labels("fly &&| kick"), {})
end)

-- Players ----------------------------------------------------------------------------------------

test("without anything typed: words, people, then patterns", function()
	local kinds = {}
	for _, suggestion in complete("kick ").Suggestions do
		local kind = if suggestion.KeepOpen then "pattern" else suggestion.Kind
		if kinds[#kinds] ~= kind then
			table.insert(kinds, kind)
		end
	end
	-- The last ones are the people that can't be kicked.
	listEqual(kinds, { "selector", "player", "pattern", "player" })
	equal(labels("kick ")[1], "me")
	equal(#labels("kick "), #Selectors + #PEOPLE)
end)

test("one player: only selectors that can mean one", function()
	for _, suggestion in complete("goto ").Suggestions do
		if suggestion.Kind == "selector" then
			local selector
			for _, candidate in Selectors do
				if candidate.Text == suggestion.Label then
					selector = candidate
				end
			end
			equal(selector.Many, false, suggestion.Label)
		end
	end
	listEqual(labels("goto %"), {})
	listEqual(labels("goto bob,m"), {})
end)

test("people match by username, display name and @username", function()
	equal(accept("kick bob", "Bob @bobby_1"), "kick bobby_1 |")
	equal(accept("kick zoë", "Zoë @BuildMaster"), "kick BuildMaster |")
	equal(accept("kick master", "Zoë @BuildMaster"), "kick BuildMaster |")
	equal(accept("kick @bui", "Zoë @BuildMaster"), "kick @BuildMaster |")
	listEqual(labels("kick @zo"), {})
	equal(accept("goto 31415", "Bobcat"), "goto Bobcat|")
end)

test("part of a name offers the people before any group", function()
	local function firstKind(input)
		return complete(input).Suggestions[1].Kind
	end
	for _, input in { "kick a", "kick al", "kick b", "kick r", "kick c", "kick bob,a", "send n" } do
		local grouped = false
		for index, suggestion in complete(input).Suggestions do
			if suggestion.Kind ~= "player" then
				grouped = true
			elseif suggestion.Detail ~= "Same role or higher" then
				assert(not grouped, `"{input}": {suggestion.Label} is at {index}, behind a group`)
			end
		end
	end
	equal(firstKind("kick al"), "player")
	equal(accept("kick all", labels("kick all")[1]), "kick all |", "a selector that is typed in full")
	equal(labels("kick m")[1], "me")
end)

test("the emphasised letters are the ones that matched", function()
	local function emphasised(input, label)
		local suggestion = find(input, label)
		local letters = {}
		for _, position in suggestion.Matches do
			table.insert(letters, string.sub(suggestion.Label, position, position))
		end
		return table.concat(letters)
	end
	equal(emphasised("kick zo", "Zoë @BuildMaster"), "Zo")
	equal(emphasised("kick zoë", "Zoë @BuildMaster"), "Zoë")
	equal(emphasised("kick mast", "Zoë @BuildMaster"), "Mast")
	equal(emphasised("kick buidl", "Zoë @BuildMaster"), "Build")
	equal(emphasised("kick %bl", "%Blue"), "Bl")
	equal(emphasised("kick role:he", "role:helper"), "he")
	equal(emphasised("clrwrn", "clearwarnings"), "clrwrn")
end)

test("someone called like a selector is named with @", function()
	equal(accept("kick alan", "Alan @all"), "kick @all |")
	equal(accept("ban alan", "Alan @all"), "ban all |")
	equal(accept("ban digits", "Digits @12345"), "ban @12345 |")
	equal(accept("ban @bob", "Bob @bobby_1"), "ban @bobby_1 |")
	equal(accept("ban 70", "Digits @12345"), "ban 70 |")
end)

test("people you can't act on come last and say so", function()
	local suggestions = complete("kick b").Suggestions
	equal(suggestions[#suggestions].Label, "Bobcat")
	equal(suggestions[#suggestions].Detail, "Same role or higher")
	equal(find("kick peer", "Peer").Detail, "Same role or higher")
	equal(find("ban b", "Bobcat").Detail, "Same role or higher")
	-- Going to someone is not acting on them.
	equal(find("goto b", "Bobcat").Detail, "Owner, Red Team")
	-- Neither is leaving them out.
	equal(find("kick all,-b", "Bobcat").Detail, "Owner, Red Team")
	-- Offering someone else first for a name typed in full would be a trap.
	equal(labels("kick bobcat")[1], "Bobcat")
end)

test("yourself", function()
	equal(find("kick m", "me").Detail, "Yourself")
	equal(find("kick m", "Mia").Detail, "You")
end)

test("lists complete one entry and skip the others", function()
	equal(accept("kick mia,bo", "Bob @bobby_1"), "kick mia,bobby_1 |")
	equal(accept("kick bo|,mia", "Bob @bobby_1"), "kick bobby_1|,mia")
	equal(accept('kick "mia, b', "Bob @bobby_1"), 'kick "mia, bobby_1" |')
	equal(table.find(labels("kick mia,"), "Mia"), nil)
	equal(table.find(labels("kick me,"), "Mia"), nil)
	equal(table.find(labels("kick @bobby_1,bo"), "Bob @bobby_1"), nil)
	equal(table.find(labels("kick Bob,bo"), "Bob @bobby_1"), nil)
	equal(table.find(labels("kick others,o"), "others"), nil)
	equal(table.find(labels("kick %blue,%"), "%Blue"), nil)
	equal(table.find(labels("kick role:helper,role:"), "role:helper"), nil)
	equal(table.find(labels("kick bo,mia|,x"), "Mia") ~= nil, true)
end)

test("leaving people out is its own list", function()
	equal(accept("kick all,-bo", "Bob @bobby_1"), "kick all,-bobby_1 |")
	equal(table.find(labels("kick mia,-"), "Mia") ~= nil, true)
	equal(table.find(labels("kick all,-mia,-"), "Mia"), nil)
	equal(table.find(labels("kick all,-"), "-"), nil)
	equal(accept("kick all,-%bl", "%Blue"), "kick all,-%Blue |")
end)

test("teams and roles", function()
	equal(accept("kick re", "%Red Team"), 'kick "%Red Team" |')
	equal(accept("kick mia,%re", "%Red Team"), 'kick "mia,%Red Team" |')
	equal(find("kick %", "%Red Team").Detail, "2 players on this team")
	equal(find("kick %", "%Red Team").Color, "#FF0000")
	equal(accept("kick help", "role:helper"), "kick role:helper |")
	equal(accept("kick ro", "role:"), "kick role:|")
end)

test("a team with a comma in its name is offered by the part before it", function()
	equal(accept("kick %bla", "%Black, White"), "kick %Black |")
	equal(accept("team bob bla", "Black, White"), 'team bob "Black, White"|')
end)

test("selectors with a number", function()
	listEqual(labels("kick radius:"), { "radius:10", "radius:25", "radius:50", "radius:100" })
	equal(find("kick radius:30", "radius:30").Detail, "Players within 30 studs of you")
	equal(find("kick #1", "#1").Detail, "One random player")
	listEqual(labels("kick radius:x"), {})
	listEqual(labels("kick #1.5"), {})
end)

test("everyday words find selectors by description", function()
	equal(labels("kick everyone")[1], "all")
	equal(labels("kick yourself")[1], "me")
	equal(labels("goto closest")[1], "nearest")
end)

test("every selector is offered and understood", function()
	for _, selector in Selectors do
		local input = `kick {selector.Text}`
		local found = find(input, selector.Text == "-" and "me" or labels(input)[1])
		equal(found ~= nil, true)
		if not selector.Takes then
			equal(labels(input)[1], selector.Text)
			equal(spans(input)[2], `selector:{selector.Text}`)
		end
	end
end)

test("user arguments take people who are not here", function()
	equal(complete("ban Someone_Else").Problem, nil)
	equal(complete("ban Someone_Else").Outcome.Vague, "Someone_Else, who isn't in this server")
	equal(complete("ban Someone_Else").Suggestions[1].Kind, "hint")
	equal(complete("ban 987").Outcome.Vague, "User ID 987")
	equal(complete("ban not!a!name").Problem, 'There is no user called "not!a!name".')
	equal(complete("ban 3141592").Problem, "They are Owner, which is not below your role.")
	listEqual(names(complete("ban 20").Outcome.People), { "bobby_1" })
end)

-- Other arguments --------------------------------------------------------------------------------

test("durations", function()
	listEqual(labels("ban bob 7"), { "7m", "7h", "7d", "perm" })
	listEqual(labels("ban bob 1h30"), { "1h30m" })
	listEqual(labels("ban bob 5m30"), { "5m30s" })
	listEqual(labels("ban bob 7d"), { "7d" })
	listEqual(labels("ban bob 2da"), { "2d" })
	listEqual(labels("ban bob fore"), { "perm" })
	equal(find("ban bob 7", "7d").Detail, "7 days")
	-- Limits of the argument apply.
	listEqual(labels("temprole bob helper 9"), { "9m", "9h" })
	equal(table.find(labels("temprole bob helper "), "perm"), nil)
	equal(accept("ban bob 7", "7d"), "ban bob 7d |")
end)

test("numbers explain their range", function()
	local suggestion = complete("fly me ").Suggestions[1]
	equal(suggestion.Kind, "hint")
	equal(suggestion.Label, "Number from 1 to 100")
	equal(suggestion.Detail, "Studs a second. 16 if left out.")
	equal(accept("fly me 5", suggestion.Label), "fly me 5|")
	equal(complete("music Calm ").Suggestions[1].Label, "Whole number, 1 or higher")
end)

test("on and off", function()
	listEqual(labels("lock "), { "on", "off" })
	equal(find("lock ", "on").Detail, "Used if left out")
	listEqual(labels("lock y"), { "on" })
	listEqual(labels("lock fal"), { "off" })
end)

test("options and lists", function()
	listEqual(labels("music calm"), { "Calm", "Calm Night" })
	equal(accept("music cal", "Calm Night"), 'music "Calm Night" |')
	equal(accept('music "calm n', "Calm Night"), 'music "Calm Night" |')
	equal(accept('music "calm n|" 3', "Calm Night"), 'music "Calm Night"| 3')
	equal(find("temprole bob hel", "helper").Color, "#5EC2B7")
	listEqual(labels("ambient r"), { "red" })
	equal(complete("ambient #ff8800").Suggestions[1].Color, "#FF8800")
	equal(complete("ambient 255,0,0").Problem, nil)
	equal(accept("give bob bla", 'The "Blade"'), 'give bob "The \\"Blade\\""|')
	equal(accept("give bob hi", "Say “hi”"), 'give bob "Say \\“hi\\”"|')
	equal(accept("explain fl", "fly"), "explain fly|")
end)

test("options with other spellings and words", function()
	listEqual(labels("wind "), { "weak", "strong" })
	equal(find("wind ", "weak").Detail, "moves leaves")
	listEqual(labels("wind bre"), { "weak" })
	equal(accept("wind 2", "strong"), "wind strong|")
	equal(complete("wind 1").Problem, nil)
	equal(complete("wind breeze").Problem, nil)
	assert(complete("wind 3").Problem, "3 is no strength")
end)

test("an empty list says so", function()
	local empty = table.clone(catalog)
	empty.Lists = { tool = {} }
	local result = Autocomplete.Complete({ Text = "give bob s", Cursor = -1, Catalog = empty, World = world })
	equal(result.Suggestions[1].Kind, "hint")
	equal(result.Suggestions[1].Label, "There is no tool to choose yet")
end)

test("text only gets a hint", function()
	listEqual(labels("announce hello the"), { "What to say" })
	equal(complete("announce ").Suggestions[1].Detail, "Text. Up to 100 characters.")
	equal(complete("announce hello there").ArgIndex, 1)
	equal(accept("announce hello", "What to say"), "announce hello|")
end)

test("text made of pieces goes from one to the next", function()
	local pieces = {}
	for index, name in { "question", "option 1", "option 2", "option 3", "option 4" } do
		pieces[index] = { Name = name, Type = "text", Optional = index > 1, MaxLength = 20 }
	end
	local before = catalog
	catalog = table.clone(before)
	catalog.Commands = table.clone(before.Commands)
	table.insert(catalog.Commands, {
		Name = "survey",
		Aliases = {},
		Category = "Server",
		Description = "Asks everyone",
		Args = { { Name = "question", Type = "text", MaxLength = 200, Pieces = pieces, LeastPieces = 3 } },
		Dangerous = false,
		AsksForGroups = false,
	})
	--- The others mark the caret with a |, which is something else here.
	local function read(text: string, cursor: number?)
		return Autocomplete.Complete({ Text = text, Cursor = cursor or -1, Catalog = catalog, World = world })
	end
	local function goOn(text: string): string
		local new, caret = Autocomplete.Apply(text, read(text).Suggestions[1])
		equal(caret, #new + 1, text)
		return new
	end
	local function check(input: string, index: number?, listed: string?, ghost: string?, isReady: boolean)
		local result = read(input)
		equal(result.PieceIndex, index, input)
		local names = {}
		for _, piece in result.Pieces or {} do
			table.insert(names, piece.Spec.Name)
		end
		equal(if result.Pieces then table.concat(names, ", ") else nil, listed, input)
		equal(result.Ghost, ghost, input)
		equal(result.Ready, isReady, input)
	end
	local first = "question, option 1, option 2"
	check("survey", nil, nil, " <question> | [option 1] | [option 2] | ...", false)
	check("survey ", 1, first, "<question> | [option 1] | [option 2] | ...", false)
	check("survey Which map?", 1, first, " | [option 1] | [option 2]", true)
	check("survey Which map? ", 1, first, "| [option 1] | [option 2]", true)
	check("survey Which map? | ", 2, first, "[option 1] | [option 2]", true)
	check("survey Which map? | A", 2, first, " | [option 2]", false)
	check("survey Which map? | A | ", 3, first .. ", option 3", "[option 2] | [option 3]", false)
	check("survey Which map? | A | B", 3, first .. ", option 3", " | [option 3]", true)
	check("survey Q | A | B | C | D", 5, "option 1, option 2, option 3, option 4", nil, true)
	check("survey Q | A | B | C | D | E", 6, "option 1, option 2, option 3, option 4", nil, false)
	equal(read("survey Which map? | A | B", 11).PieceIndex, 1)
	equal(read("survey Which map? | A | B", 11).Suggestions[1].Kind, "hint")
	equal(read("survey Which map? && kick mia", 18).PieceIndex, 1)

	equal(goOn("survey Which map?"), "survey Which map? | ")
	equal(goOn("survey Which map? "), "survey Which map? | ")
	equal(read("survey A | B").Problem, "Still needs option 2.")
	equal(
		read("survey A | a very long option indeed | C").Problem,
		"option 1 can be at most 20 characters long."
	)
	catalog = before
end)

test("nothing more is offered after the last argument", function()
	listEqual(labels("goto bob "), {})
	listEqual(labels("respawnall "), {})
	equal(complete("goto bob ").ArgIndex, nil)
end)

-- Caret and quotes -------------------------------------------------------------------------------

test("the caret in the middle of a line", function()
	equal(accept("kick bo| being rude", "Bob @bobby_1"), "kick bobby_1| being rude")
	equal(accept("kick b|xyz rude", "Bob @bobby_1"), "kick bobby_1| rude")
	equal(accept("kick | being rude", "me"), "kick me| being rude")
	equal(accept("kick |being rude", "me"), "kick me| being rude")
	equal(accept("send bo| mia", "Bob @bobby_1"), "send bobby_1| mia")
	equal(complete("send bob| mia").ArgIndex, 1)
	equal(complete("send bob mi|").ArgIndex, 2)
end)

test("unfinished quotes only take what is before the caret", function()
	equal(accept('kick "%re', "%Red Team"), 'kick "%Red Team" |')
	equal(accept('kick "%re| && fly', "%Red Team"), 'kick "%Red Team"| && fly')
	equal(accept('kick "bo', "Bob @bobby_1"), "kick bobby_1 |")
	equal(accept('kick "%Red Team,ro', "role:"), 'kick "%Red Team,role:|')
	equal(accept('kick "%Red Team,ro|"', "role:"), 'kick "%Red Team,role:|"')
	equal(accept('kick "ro|,%Red Team"', "role:"), 'kick "role:|,%Red Team"')
	equal(accept('kick "bo|,%Red Team"', "Bob @bobby_1"), 'kick "bobby_1|,%Red Team"')
end)

test("curly quotes", function()
	equal(accept("kick “%re", "%Red Team"), 'kick "%Red Team" |')
	equal(accept("kick “%re|” rude", "%Red Team"), 'kick "%Red Team"| rude')
	equal(accept("give bob “big", "Big Sword"), 'give bob "Big Sword"|')
end)

test("quoted values survive the parser", function()
	for _, value in { "", "&&", "a b", 'a "b"', "“a” b", '"', "\\", "a \\", '\\" x', "it's fine", "”" } do
		local tokens = Parser.Tokenize(Parser.Quote(value))
		equal(#tokens, 1, `words in {show(value)}`)
		equal(tokens[1].Value, value)
	end
end)

test("cursor positions from a TextBox", function()
	local function ask(cursor)
		return Autocomplete.Complete({ Text = "kick zoë", Cursor = cursor, Catalog = catalog, World = world })
	end
	equal(ask(-1).Suggestions[1].Label, "Zoë @BuildMaster")
	equal(ask(1e9).Suggestions[1].Label, "Zoë @BuildMaster")
	equal(ask(0 / 0).Suggestions[1].Label, "Zoë @BuildMaster")
	equal(#ask(0).Suggestions, #catalog.Commands)
	-- Position 9 is inside the last letter.
	equal(ask(9).Suggestions[1].Label, "Zoë @BuildMaster")
end)

-- Ghost, colours, problems -----------------------------------------------------------------------

test("ghost text", function()
	for input, expected in
		{
			["ki"] = "ck <players> [reason]",
			["KI"] = "ck <players> [reason]",
			["kick"] = " <players> [reason]",
			["boot"] = " <players> [reason]",
			["kick "] = "<players> [reason]",
			["kick mi"] = "a [reason]",
			["kick mia "] = "[reason]",
			["kick me"] = " [reason]",
			["kick mia,bui"] = "ldMaster [reason]",
			["kick %re"] = "d Team [reason]",
			['kick "%re'] = "d Team [reason]",
			["kick bob && fl"] = "y [players] [speed]",
			["ban bob 7"] = "m [reason]",
			["respawn"] = "all",
		}
	do
		equal(complete(input).Ghost, expected, input)
	end
	for _, input in { "", ";", "respawnall", "kick bob rude", "tel", "zzz", "goto bob ", "k|i" } do
		equal(complete(input).Ghost, nil, input)
	end
end)

test("colours", function()
	listEqual(spans(";kick bob,%red,xx rude && zz && fly 5"), {
		"prefix:;",
		"command:kick",
		"player:bob",
		"text:,",
		"selector:%red",
		"text:,",
		"invalid:xx",
		"text:rude",
		"chain:&&",
		"unknown:zz",
		"chain:&&",
		"command:fly",
		"invalid:5",
	})
	listEqual(spans("ban me 7d because"), { "command:ban", "selector:me", "value:7d", "text:because" })
	listEqual(spans("respawnall now"), { "command:respawnall", "invalid:now" })
	-- What is still being typed is not wrong yet.
	listEqual(spans("ki"), { "text:ki" })
	listEqual(spans("ki| bob"), { "text:ki bob" })
	listEqual(spans("ki bob|"), { "unknown:ki", "text:bob" })
	listEqual(spans("kick b"), { "command:kick", "text:b" })
	listEqual(spans("kick b rude"), { "command:kick", "invalid:b", "text:rude" })
end)

test("problems", function()
	for input, expected in
		{
			[""] = "Type a command first.",
			["; "] = "Type a command first.",
			["ki"] = "Finish typing the command.",
			["zz"] = 'There is no command "zz" you can use.',
			["kick"] = "Still needs players.",
			["temprole"] = "Still needs user and role and duration.",
			["kick bobcat"] = "You can't do that to Bobcat: Owner is not below your role.",
			["kick nobody"] = 'No player here is called "nobody".',
			["kick bo"] = '"bo" could be @bobby_1, @Bobcat. Type more of the name.',
			["kick role:owner"] = "Everyone that matches has the same role as you or a higher one.",
			["kick mia,-me"] = 'Nobody matches "mia,-me".',
			["kick all,-"] = 'Type a name after "-".',
			["kick role:"] = 'Type a role after "role:".',
			["kick radius:x"] = '"radius:x" needs a number, like radius:50.',
			["fly me 200"] = "speed can't be higher than 100.",
			["fly me 0x10"] = 'speed needs a number, not "0x10".',
			["music Calm 1.5"] = "times needs a whole number.",
			["music pop"] = "song needs to be one of: Calm, Calm Night, Party.",
			["ban bob soon"] = "duration needs a length of time such as 30m, 12h, 7d or perm.",
			["kick bob this reason is too long"] = "reason can be at most 20 characters long.",
			["goto bob now"] = "That's more than goto takes. Usage: goto <player>",
			["fly && kick"] = "Still needs players.",
			["kick bob \0"] = "That command contains characters that can't be used.",
			["kick bob \255"] = "That command contains characters that can't be used.",
		}
	do
		local result = complete(input)
		equal(result.Problem, expected, input)
		equal(result.Ready, false, input)
	end
	equal(complete(`announce {string.rep("a", 700)}`).Problem, "That command is too long.")
	for _, input in
		{ "kick bob", ";fly", "fly &&", "goto bobcat", "music par", 'fly ""', "kick all rude", "lock yes" }
	do
		equal(complete(input).Problem, nil, input)
		equal(complete(input).Ready, true, input)
	end
end)

test("outcomes", function()
	local function outcome(input)
		return complete(input).Outcome
	end
	listEqual(names(outcome("kick all").People), { "Mia", "bobby_1", "BuildMaster", "all", "Carl", "12345" })
	listEqual(names(outcome("kick %blue,-bob").People), { "BuildMaster" })
	listEqual(names(outcome("kick -bob,-role:player").People), { "Mia", "BuildMaster" })
	listEqual(names(outcome("kick staff").People), { "Mia", "BuildMaster" })
	listEqual(names(outcome("fly").People), { "Mia" })
	equal(outcome("fly").Values[1].Text, "16")
	equal(outcome("ban bob").Values[1].Text, "permanently")
	equal(outcome("ban bob 1d").Values[1].Text, "1 day")
	equal(outcome("kick random").Vague, "One random player")
	equal(outcome("kick #3,alive").Vague, "3 random players, Players who are alive")
	equal(outcome("kick all,-friends").Vague, "Except your friends in this server")
	equal(outcome("send all bob").Values[1].Text, "Bob")
	equal(outcome("zz"), nil)
	-- The one the caret is in.
	equal(complete("fly && goto bo|b").Outcome.Command.Name, "goto")
	equal(complete("fl|y && goto bob").Outcome.Command.Name, "fly")
end)

-- Matching ---------------------------------------------------------------------------------------

test("classes of match", function()
	local function class(name, typed)
		local key = Fuzzy.Prepare(name)
		return Fuzzy.Match(key, typed) or (Fuzzy.Guess(key, typed))
	end
	equal(class("BobTheBuilder", "bobthebuilder"), Fuzzy.EXACT)
	equal(class("BobTheBuilder", "bob"), Fuzzy.PREFIX)
	equal(class("BobTheBuilder", "build"), Fuzzy.WORD)
	equal(class("xX_killer_99", "killer"), Fuzzy.WORD)
	equal(class("xX_killer_99", "99"), Fuzzy.WORD)
	equal(class("abab_ab", "ab_"), Fuzzy.CONTAINS)
	equal(class("BobTheBuilder", "uild"), Fuzzy.CONTAINS)
	equal(class("BobTheBuilder", "h"), nil)
	equal(class("announce", "annonce"), Fuzzy.TYPO)
	equal(class("announce", "annnounce"), Fuzzy.TYPO)
	equal(class("announce", "naounce"), nil)
	equal(class("announce", "anonucne"), nil)
	equal(class("kick", "ikck"), Fuzzy.TYPO)
	equal(class("kick", "kicm"), Fuzzy.TYPO)
	equal(class("kick", "kim"), nil)
	equal(class("gravity", "gvt"), Fuzzy.SUBSEQUENCE)
	equal(class("Zoë", "ze\204"), nil)
	equal(class("", "abc"), nil)
end)

-- Properties -------------------------------------------------------------------------------------

local oddMia = { UserId = 1, Name = "Mia", DisplayName = "Mia", Team = "A", Role = "moderator" }
local oddWorld = {
	Me = oddMia,
	People = {
		oddMia,
		{ UserId = 2, Name = "me", DisplayName = "all", Role = "player" },
		{ UserId = 3, Name = "random", DisplayName = "a, b", Role = "player" },
		{ UserId = 4, Name = "Same", DisplayName = "bob", Team = "A B", Role = "player" },
		{ UserId = 5, Name = "bob", DisplayName = "Same", Team = "A", Role = "player" },
		{ UserId = 6, Name = "Zed", DisplayName = "“quoted” &&", Role = "player" },
		{ UserId = 7, Name = "007", DisplayName = "🙂 smile", Role = "player" },
		{ UserId = 8, Name = "Boss", DisplayName = "-boss", Role = "owner" },
		{ UserId = 9, Name = "NewHere", DisplayName = "new:here" },
	},
	Teams = {
		{ Name = "A" },
		{ Name = "A B" },
		{ Name = "A, C" },
		{ Name = '"Q"' },
		{ Name = " padded " },
		{ Name = "&&" },
		{ Name = "Ünï “x” y" },
		{ Name = "," },
		{ Name = "back\\slash \\" },
	},
}

local FRAGMENTS = {
	"kick",
	"ban",
	"goto",
	"fly",
	"send",
	"team",
	"lock",
	"music",
	"ambient",
	"give",
	"temprole",
	"explain",
	"announce",
	"respawnall",
	"te",
	"k",
	"bob",
	"Bobcat",
	"zoë",
	"me",
	"all",
	"others",
	"random",
	"role:",
	"role:helper",
	"radius:",
	"radius:5",
	"#",
	"#2",
	"%",
	"%red",
	"%A",
	"-",
	"@",
	"@bob",
	",",
	",",
	",",
	" ",
	" ",
	" ",
	" ",
	'"',
	'"',
	"“",
	"”",
	"\\",
	"&&",
	" && ",
	";",
	"7",
	"7d",
	"1h",
	"perm",
	"on",
	"Calm",
	"red",
	"Sword",
	"hi",
	"\t",
	"🙂",
	"\n",
	"a",
	"x",
} -- stylua: ignore

local function randomText(random)
	local parts = {}
	if random:NextInteger(1, 4) == 1 then
		for _ = 1, random:NextInteger(0, 12) do
			table.insert(parts, string.char(random:NextInteger(0, 255)))
		end
	else
		for _ = 1, random:NextInteger(0, 9) do
			table.insert(parts, FRAGMENTS[random:NextInteger(1, #FRAGMENTS)])
		end
	end
	return table.concat(parts)
end

--- A list of players that mostly makes sense, such as "bob,-%red".
local function randomTargets(random)
	local entries =
		{ "me", "all", "others", "team", "enemies", "staff", "nonstaff", "%red", "%bl", "%a", "role:player" }
	for _, name in
		{ "role:helper", "role:owner", "bob", "mia", "Bobcat", "same", "carl", "al", "z", "peer", "@Same" }
	do
		table.insert(entries, name)
	end
	local list = {}
	for _ = 1, random:NextInteger(1, 3) do
		local entry = entries[random:NextInteger(1, #entries)]
		table.insert(list, if random:NextInteger(1, 3) == 1 then `-{entry}` else entry)
	end
	return table.concat(list, ",")
end

local function newRandom(seed)
	math.randomseed(seed)
	return {
		NextInteger = function(_, low, high)
			return math.random(low, high)
		end,
	}
end

local function checkCompletion(text, result)
	local covered = 0
	for _, span in result.Spans do
		assert(
			span.Start == covered + 1 and span.Finish >= span.Start,
			`gap or overlap in the spans of {show(text)}`
		)
		covered = span.Finish
	end
	equal(covered, #text, `spans of {show(text)}`)
	equal(result.Ready, result.Problem == nil)
	for _, suggestion in result.Suggestions do
		local previous = 0
		for _, position in suggestion.Matches do
			assert(position > previous and position <= #suggestion.Label, "positions out of order")
			previous = position
		end
	end
end

test("properties: any text, any caret", function()
	local random = newRandom(20)
	for round = 1, 4000 do
		local text = randomText(random)
		local caret = random:NextInteger(-1, #text + 3)
		local people = if round % 2 == 0 then oddWorld else world
		local function ask(input, cursor)
			return Autocomplete.Complete({ Text = input, Cursor = cursor, Catalog = catalog, World = people })
		end
		local where = `{show(text)} at {caret}`

		local ok, problem = pcall(function()
			local result = ask(text, caret)
			checkCompletion(text, result)

			local count = #result.Suggestions
			for pick = 1, math.min(count, 4) do
				local suggestion = result.Suggestions[if pick == 1 then 1 else random:NextInteger(1, count)]
				local after, newCaret = Autocomplete.Apply(text, suggestion)
				local label = `accepting {show(suggestion.Label)} gave {show(after)}`

				-- Everything after the replaced part is still there.
				local tail = string.sub(text, suggestion.ReplaceFinish + 1)
				assert(string.sub(after, #after - #tail + 1) == tail, `{label}, which lost the rest`)
				assert(
					string.sub(after, 1, suggestion.ReplaceStart - 1)
						== string.sub(text, 1, suggestion.ReplaceStart - 1)
				)
				assert(newCaret >= 1 and newCaret <= #after + 1, `{label} with the caret outside`)
				if utf8.len(text) then
					assert(utf8.len(after), `{label}, which is not valid text`)
					assert(utf8.len(string.sub(after, 1, newCaret - 1)), `{label} with the caret in a letter`)
				end
				if suggestion.Kind == "hint" then
					equal(after, text, "a hint changed the text")
				end

				-- Accepting it again changes nothing.
				local again = ask(after, newCaret)
				checkCompletion(after, again)
				if again.ArgIndex == result.ArgIndex and not suggestion.Continues then
					for _, next in again.Suggestions do
						if next.Kind == suggestion.Kind and next.Label == suggestion.Label then
							equal(Autocomplete.Apply(after, next), after, `{label}, and accepting it again`)
						end
					end
				end
			end
		end)
		if not ok then
			error(`{where}: {problem}`)
		end
	end
end)

test("properties: whatever is offered is accepted", function()
	local random = newRandom(7)
	local starts = {
		"kick ",
		"goto ",
		"ban ",
		"team bob ",
		"give bob ",
		"music ",
		"ban bob ",
		"temprole bob helper ",
		"kick bob,",
		'kick "bob,',
		"kick all,-",
		"ambient ",
		"lock ",
		"explain ",
		"temprole bob ",
	}
	for _, people in { world, oddWorld } do
		for _, start in starts do
			for round = 0, 60 do
				local typed = if round == 0 then "" else string.gsub(randomText(random), "%s", "")
				local text = start .. string.sub(typed, 1, 3)
				if not utf8.len(text) then
					continue
				end
				local result = Autocomplete.Complete({
					Text = text,
					Cursor = -1,
					Catalog = catalog,
					World = people,
				})
				-- Only the new part is tested, so everything before it has to be right.
				for _, suggestion in result.Suggestions do
					if suggestion.KeepOpen or suggestion.Detail == "Same role or higher" then
						continue
					end
					local after = Autocomplete.Apply(text, suggestion)
					local again = Autocomplete.Complete({
						Text = after,
						Cursor = 1,
						Catalog = catalog,
						World = people,
					})
					local problem = again.Problem
					local isMissing = problem and string.find(problem, "^Still needs") ~= nil
					local isEmptyGroup = problem
						and (
							string.find(problem, "^Nobody matches")
							or string.find(problem, "^Everyone that matches")
						)
					if
						problem
						and not isMissing
						and not isEmptyGroup
						and not string.find(typed, ",", 1, true)
					then
						error(
							`{show(text)}, then {show(suggestion.Label)}: {show(after)} has the problem {problem}`
						)
					end
				end
			end
		end
	end
end)

test("properties: single spaces stay single", function()
	for _, start in { "", ";", "kick ", "kick bob ", "send mia ", "kick mi", "kick mia rude", "ban 20 7 x" } do
		for caret = 1, #start + 1 do
			for _, rest in { "", " ", " x", " && fly" } do
				local text = start .. rest
				if string.find(text, "  ", 1, true) then
					continue
				end
				local result =
					Autocomplete.Complete({ Text = text, Cursor = caret, Catalog = catalog, World = world })
				for _, suggestion in result.Suggestions do
					local after = Autocomplete.Apply(text, suggestion)
					assert(
						not string.find(after, "  ", 1, true),
						`{show(text)} at {caret} became {show(after)}`
					)
				end
			end
		end
	end
end)

test("the order does not depend on the order of the input", function()
	local reversed = { Me = mia, People = {}, Teams = world.Teams }
	for index = #PEOPLE, 1, -1 do
		table.insert(reversed.People, PEOPLE[index])
	end
	local backwards = table.clone(catalog)
	backwards.Commands = {}
	for index = #catalog.Commands, 1, -1 do
		table.insert(backwards.Commands, catalog.Commands[index])
	end
	for _, text in { "", "t", "kick ", "kick b", "kick xyz", "ban a", "everyone" } do
		local first = complete(text).Suggestions
		local second = Autocomplete.Complete({
			Text = text,
			Cursor = -1,
			Catalog = backwards,
			World = reversed,
		}).Suggestions
		equal(#first, #second)
		for index, suggestion in first do
			equal(second[index].Label, suggestion.Label, text)
		end
	end
end)

test("nothing is invented in an empty server", function()
	local empty = table.clone(catalog)
	empty.Commands, empty.Lists, empty.Roles = {}, {}, {}
	local alone = { Me = mia, People = {}, Teams = {} }
	for _, text in { "", "kick ", "x" } do
		equal(
			#Autocomplete.Complete({ Text = text, Cursor = -1, Catalog = empty, World = alone }).Suggestions,
			0
		)
	end
	local result = Autocomplete.Complete({ Text = "kick %", Cursor = -1, Catalog = catalog, World = alone })
	equal(#result.Suggestions, 0)
end)

-- The server -------------------------------------------------------------------------------------

--- The real Dispatcher, Arguments and Targets for the people of a world.
local function newServer(people)
	local Players = {}
	local Teams = {}
	local players, teams = {}, {}
	for _, team in people.Teams do
		local entry = { Name = team.Name }
		function entry.GetPlayers()
			local members = {}
			for _, player in players do
				if player.Team == entry then
					table.insert(members, player)
				end
			end
			return members
		end
		table.insert(teams, entry)
	end
	for _, person in people.People do
		local player = {
			UserId = person.UserId,
			Name = person.Name,
			DisplayName = person.DisplayName,
			Parent = Players,
			AccountAge = 100,
			Role = person.Role or "player",
		}
		for _, team in teams do
			player.Team = if team.Name == person.Team then team else player.Team
		end
		table.insert(players, player)
	end
	function Players.GetPlayers()
		return table.clone(players)
	end
	function Players.GetNameFromUserIdAsync(_, userId)
		return `User{userId}`
	end
	function Players.GetUserIdFromNameAsync()
		return 999
	end
	function Players.GetPlayerByUserId(_, userId)
		for _, player in players do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end
	function Teams.GetTeams()
		return table.clone(teams)
	end

	local Permissions = {}
	function Permissions.FindRole(id)
		for _, role in catalog.Roles do
			if role.Id == string.lower(id) then
				return role
			end
		end
		return nil
	end
	function Permissions.GetRoles()
		return catalog.Roles
	end
	function Permissions.GetRole(player)
		return Permissions.FindRole(player.Role)
	end
	function Permissions.GetDefaultRole()
		return nil
	end
	function Permissions.AwaitRole(player)
		return Permissions.GetRole(player)
	end
	function Permissions.Has()
		return true
	end
	function Permissions.CanSeeRoles()
		return true
	end
	function Permissions.CanManage(executor, target)
		return executor == target or Permissions.GetRole(executor).Level > Permissions.GetRole(target).Level
	end
	function Permissions.CanManageUser(executor, userId)
		local target = Players.GetPlayerByUserId(nil, userId)
		return target == nil or Permissions.CanManage(executor, target), "They are not below your role."
	end

	--- What the last command was run with.
	local ran = {}
	local commands = {}
	for _, definition in catalog.Commands do
		local copy = table.clone(definition)
		copy.Permission, copy.Cooldown = "", 0
		copy.Run = function(_, ...)
			ran.Command, ran.Values = definition, table.pack(...)
			return nil
		end
		commands[copy.Name] = copy
		for _, alias in copy.Aliases do
			commands[alias] = copy
		end
	end

	local loadServer = newLoader({
		["src/Server/Permissions"] = Permissions,
		["src/Server/Services/Visibility"] = {
			CanFind = function()
				return true
			end,
		},
		["src/Server/Services/Undo"] = {
			Open = function()
				return {}
			end,
			Begin = function() end,
			End = function() end,
			NoteEntry = function() end,
			Close = function() end,
		},
		["src/Server/Log"] = {
			Add = function() end,
			IsStaff = function()
				return true
			end,
		},
		["src/Server/Network"] = {
			GetBlock = function()
				return nil
			end,
		},
		["src/Server/Settings"] = {
			Interface = catalog.Interface,
			Limits = { MaxInputLength = 600, MaxChain = 1000 },
			CodeExecution = { Enabled = false },
		},
		["src/Server/Code"] = {
			IsOn = function()
				return false
			end,
		},
		["src/Server/Registry"] = {
			Find = function(name)
				return commands[string.lower(name)]
			end,
			FindArgs = function(name)
				local found = commands[string.lower(name)]
				return found and found.Args
			end,
			IsDiscreet = function()
				return false
			end,
			GetAvailable = function()
				return catalog.Commands
			end,
		},
	}, {
		game = {
			GetService = function(_, name)
				return if name == "Teams" then Teams else Players
			end,
		},
		Color3 = {
			fromRGB = function()
				return {}
			end,
			fromHex = function()
				return {}
			end,
		},
	})
	local Arguments = loadServer("src/Server/Arguments")
	Arguments.Define("tool", {
		Parse = function()
			return true
		end,
	})
	Arguments.Define("command", {
		Parse = function(_, text)
			return commands[string.lower(text)] ~= nil, `There is no command "{text}" you can use.`
		end,
	})
	return loadServer("src/Server/Dispatcher"), players[1], ran
end

test("the server agrees about what can run and who is meant", function()
	local random = newRandom(3)
	local differences = {}
	local compared = 0
	for _, people in { world, oddWorld } do
		local Dispatcher, me, ran = newServer(people)
		local inputs = {}
		for _ = 1, 2000 do
			local text = randomText(random)
			table.insert(inputs, text)
			table.insert(inputs, `kick {string.gsub(text, "%s", "")}`)
			table.insert(inputs, `goto {string.gsub(text, "%s", "")}`)
			table.insert(inputs, `ban {text}`)
			table.insert(inputs, `kick {randomTargets(random)}`)
			table.insert(inputs, `follow {randomTargets(random)}`)
		end
		for _, text in inputs do
			local result =
				Autocomplete.Complete({ Text = text, Cursor = -1, Catalog = catalog, World = people })
			table.clear(ran)
			local answers = Dispatcher.Execute(me, text)
			local answer = answers[#answers]

			local agrees = answer.Ok == result.Ready
			local outcome = result.Outcome
			if outcome and outcome.Vague then
				-- Only the server can tell. It may still find nobody.
				agrees = result.Ready or not answer.Ok
			elseif agrees and answer.Ok and outcome and ran.Command == outcome.Command then
				compared += 1
				local targets = ran.Values[1]
				if type(targets) == "table" and #outcome.People > 0 then
					local expected = {}
					for _, player in if targets.UserId then { targets } else targets do
						table.insert(expected, tostring(player.UserId))
					end
					local actual = {}
					for _, person in outcome.People do
						table.insert(actual, tostring(person.UserId))
					end
					table.sort(expected)
					table.sort(actual)
					agrees = table.concat(expected, ",") == table.concat(actual, ",")
				end
			end
			if not agrees then
				table.insert(differences, `{show(text)}: {result.Problem} / {answer.Message}`)
			end
		end
	end
	assert(compared > 1500, `only {compared} lines could be compared`)
	if #differences > 0 then
		error(`{#differences} differences:\n{table.concat(differences, "\n", 1, math.min(#differences, 12))}`)
	end
end)

test("every command of Keystone can be completed", function()
	local server = Harness.new({ creatorId = 1 })
	server:bootServer()
	local player = server:addPlayer({ Name = "Mia", UserId = 1 })
	server:run(2)
	local real = server:invokeRemote(player, server.game.ReplicatedStorage.Keystone.Request, "hello").Catalog
	assert(#real.Commands > 50, "the catalog is missing commands")

	local function ask(text)
		local result = Autocomplete.Complete({ Text = text, Cursor = -1, Catalog = real, World = world })
		checkCompletion(text, result)
		return result
	end

	local isCommon = 0
	for _, suggestion in ask("").Suggestions do
		if suggestion.Group == "Common" then
			isCommon += 1
		end
	end
	equal(isCommon, 10, "common commands that exist")

	for _, entry in real.Commands do
		equal(ask(entry.Name).Suggestions[1].Label, entry.Name)
		for _, alias in entry.Aliases do
			equal(ask(alias).Suggestions[1].Label, entry.Name, alias)
		end
		-- Go through the arguments, taking the first thing offered for each.
		local text = `{entry.Name} `
		for index, spec in entry.Args do
			local result = ask(text)
			equal(result.ArgIndex, index, text)
			local best = result.Suggestions[1]
			assert(best, `nothing is offered after {show(text)}`)
			if best.Kind == "hint" then
				text ..= `{math.max(1, spec.Min or 1)} `
			else
				text = Autocomplete.Apply(text, best)
			end
		end
	end
end)

Harness.finish()
