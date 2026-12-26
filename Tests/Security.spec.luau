--[[
	The remote boundary, used the way an exploiter would: every request here is made directly on the
	remotes, without Keystone's client. Tests/DexSecurity.spec.luau does the same for Dex.
]]

local Harness = require("./Harness")
local test = Harness.test

local OWNER, ADMIN, MODERATOR, PEER, HELPER = 1, 2, 3, 4, 5
local KINDS = { "hello", "run", "query", "dex", "code" }

--- A server with someone of every rank, two of them moderators, and two ordinary players.
local function newServer(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		local members =
			{ owner = { OWNER }, admin = { ADMIN }, moderator = { MODERATOR, PEER }, helper = { HELPER } }
		for _, role in config.Roles do
			if members[role.Id] then
				role.Members.Users = members[role.Id]
			end
		end
		if configure then
			configure(config)
		end
	end
	options.gameId, options.placeId = 99, 4999
	options.users = { { Name = "Offline", UserId = 50 } }
	local world = Harness.new(options)
	local team = world:env().Instance.new("Team")
	team.Name = "Red"
	team.Parent = world:service("Teams")
	world:bootServer()

	local players = {}
	for _, person in
		{
			{ Name = "Olivia", UserId = OWNER, DisplayName = "Liv", friends = { MODERATOR } },
			{ Name = "Adam", UserId = ADMIN },
			{ Name = "Mia", UserId = MODERATOR, friends = { OWNER, ADMIN, PEER, 10 } },
			{ Name = "Max", UserId = PEER },
			{ Name = "Hugo", UserId = HELPER },
			{ Name = "Bob", UserId = 10 },
			{ Name = "Cleo", UserId = 11 },
		}
	do
		person.Team = team
		players[person.Name] = world:addPlayer(person)
	end
	world:run(1)
	return world, players
end

local function remotes(world)
	return world.game.ReplicatedStorage.Keystone
end

local function request(world, player, ...)
	return world:invokeRemote(player, remotes(world).Request, ...)
end

--- Runs a line with a full allowance. Returns whether all of it worked, the last message and all results.
local function run(world, player, line)
	world:run(0.5)
	local response = request(world, player, "run", line)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message or "", response.Results
end

local function refuse(world, player, line, fragment)
	local ok, message = run(world, player, line)
	assert(
		not ok and string.find(message, fragment, 1, true),
		`{player.Name} ran "{line}" and got "{message}", not "{fragment}"`
	)
end

--- Sends requests at the same moment and returns the answers so far, in any order.
local function together(world, player, count, ...)
	local answers = {}
	for _ = 1, count do
		world:startRemote(answers, player, remotes(world).Request, ...)
	end
	return answers
end

local function deepTable(levels)
	local root = {}
	local current = root
	for _ = 1, levels do
		current.Name = "logs"
		current.Params = {}
		current = current.Params
	end
	return root
end

--- Things that no honest client sends.
local function nonsense(world)
	local types = Harness.types
	local list = {
		0 / 0,
		math.huge,
		-1,
		true,
		"",
		"\0",
		"\255\254",
		string.rep("a", 10000),
		string.rep("a ", 5000),
		{},
		{ {} },
		{ Name = {} },
		{ Name = 5 },
		{ Name = "logs", Params = "text" },
		{ Name = "\255", Params = {} },
		deepTable(100),
		table.create(20000, "x"),
		types.Vector3.new(0 / 0, 0, 0),
		types.Enum.KeyCode.A,
		world.game.Workspace,
		remotes(world),
		buffer.create(1000),
	}
	return list
end

test("nonsense of every type is answered politely and changes nothing", function()
	local world, players = newServer()
	for _, kind in KINDS do
		for _, player in { players.Bob, players.Olivia } do
			for index, value in nonsense(world) do
				world:run(0.4)
				local response = request(world, player, kind, value, value, value)
				assert(type(response) == "table" and type(response.Ok) == "boolean", `{kind} {index}`)
				if kind == "run" then
					assert(not response.Results[1].Ok, `{kind} {index}`)
				elseif kind == "dex" then
					assert(not response.Ok, `{kind} {index}`)
				end
			end
		end
	end
	world:run(5)
	assert(#world:service("Players"):GetPlayers() == 7)
	world:assertNoErrors()
end)

test("a cyclic table doesn't even leave the client", function()
	local world, players = newServer()
	local cyclic = {}
	cyclic.Self = cyclic
	local ok, problem = pcall(request, world, players.Bob, "query", cyclic)
	assert(not ok and string.find(tostring(problem), "cyclic", 1, true))
	world:assertNoErrors()
end)

test("kinds of requests that don't exist are refused, whatever they are called", function()
	local world, players = newServer()
	local kinds =
		{ "", "Run", "HELLO", "hello ", "admin", "__index", "__metatable", "table", "\0run", {}, 5, false }
	table.insert(kinds, { "run" })
	for _, kind in kinds do
		world:run(1)
		local response = request(world, players.Olivia, kind, "kick bob")
		assert(not response.Ok and response.Message == "Not available.", tostring(kind))
	end
	assert(request(world, players.Olivia).Message == "Not available.")
	assert(players.Bob.Parent)
	world:assertNoErrors()
end)

test("hostile parameters don't break any query", function()
	local world, players = newServer()
	local catalog = request(world, players.Olivia, "hello").Catalog
	local asked = 0
	for name in catalog.Queries do
		for _, value in nonsense(world) do
			world:run(0.3)
			local response = request(world, players.Olivia, "query", {
				Name = name,
				Params = { Kind = value, Search = value, Page = value, UserId = value },
			})
			assert(response.Ok and type(response.Data) == "table", `{name}: {response.Message}`)
			asked += 1
		end
	end
	assert(asked >= 4 * 20)
	world:assertNoErrors()
end)

test("text that can't be a command is refused before it is read or logged", function()
	local world, players = newServer()
	local lines = {
		["That command is too long."] = { string.rep("a", 10000), "kick bob " .. string.rep("x", 600) },
		["That command contains characters that can't be used."] = {
			"kick bob \255\255",
			"kick bob \0",
			"kick bob \27[31m",
			"kick bob a\127b",
			"kick bob \u{D7FF}\237\160\128",
		},
		["Type a command first."] = { "", "   ", ";", "&&", ";&& &&", "\n\t" },
		["You can join at most 8 commands."] = { string.rep("kick bob && ", 9) .. "ping" },
	}
	for expected, inputs in lines do
		for _, input in inputs do
			refuse(world, players.Olivia, input, expected)
		end
	end
	assert(players.Bob.Parent)
	world:run(1)
	local logs = request(world, players.Olivia, "query", { Name = "logs" })
	assert(#logs.Data.Entries == 0, "something was logged")
	world:assertNoErrors()
end)

test("flooding is cut off for the one who does it, and only for them", function()
	local world, players = newServer()
	world:run(5)
	local answers = together(world, players.Bob, 300, "run", "ping")
	world:run(0.5)
	assert(#answers == 300)
	local worked = 0
	for _, answer in answers do
		if answer.Ok then
			worked += 1
		else
			assert(string.find(answer.Message, "too fast") or string.find(answer.Message, "still running"))
		end
	end
	assert(worked <= 13, `{worked} of 300 went through`)
	assert(run(world, players.Cleo, "ping"), "someone else was held up")
	world:run(3)
	assert(run(world, players.Bob, "ping"), "the allowance doesn't come back")

	-- Chat shares the allowance, so it isn't a way around it.
	together(world, players.Bob, 100, "run", "ping")
	world:run(0.1)
	world.traffic = {}
	local started = world.scheduler.now
	for _ = 1, 20 do
		world:chat(players.Bob, ";ping")
	end
	local earned = (world.scheduler.now - started) * 3
	local replies = 0
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == "Bob" then
			replies += 1
		end
	end
	assert(replies < 20 and replies <= earned + 1, `{replies} replies to flooding the chat`)
	world:assertNoErrors()
end)

test("requests that take long can't pile up", function()
	local world, players = newServer({ latency = 5 })
	world:run(30)
	local answers = together(world, players.Mia, 12, "run", "unmute SomebodyElse")
	world:run(0.5)
	assert(#answers == 4, `{#answers} answered at once`)
	for _, answer in answers do
		assert(answer.Message == "Your earlier requests are still running.")
	end
	world:run(60)
	assert(#answers == 12)
	assert(run(world, players.Mia, "ping"))
end)

test("a cooldown can't be shared by requests sent at the same moment", function()
	local world, players = newServer({
		latency = 1,
		configure = function(config)
			config.Commands = { unwarn = { Cooldown = 60 } }
		end,
	})
	world:run(10)
	local answers = together(world, players.Mia, 5, "run", "unwarn Offline")
	world:run(30)
	assert(#answers == 5)
	local waiting = 0
	for _, answer in answers do
		if string.find(answer.Results[1].Message, "^Wait %d+s") then
			waiting += 1
		end
	end
	assert(waiting == 4, `{waiting} of 5 had to wait`)
end)

test("queries need their permission and are not even named to others", function()
	local world, players = newServer()
	local all = request(world, players.Olivia, "hello").Catalog.Queries
	for _, name in { "Bob", "Hugo", "Mia" } do
		local allowed = request(world, players[name], "hello").Catalog.Queries
		for query in all do
			world:run(0.5)
			local response = request(world, players[name], "query", { Name = query, Params = {} })
			assert(response.Ok == (allowed[query] == true), `{name} and {query}`)
			if not response.Ok then
				assert(response.Message == "You don't have access to this." and response.Data == nil)
			end
		end
	end
	local bobs = request(world, players.Bob, "hello").Catalog.Queries
	assert(next(bobs) == nil)
	world:assertNoErrors()
end)

test("no selector reaches someone of the same rank or above", function()
	local world, players = newServer()
	local protected = { "Olivia", "Adam", "Max" }
	local function check(line)
		run(world, players.Mia, line)
		for _, name in protected do
			local humanoid = players[name].Character and players[name].Character:FindFirstChild("Humanoid")
			assert(humanoid and humanoid.Health == 100, `"{line}" hurt {name}`)
		end
	end
	for _, targets in
		{
			"all",
			"ALL",
			"others",
			"random",
			"nearest",
			"farthest",
			"team",
			"enemies",
			"staff",
			"nonstaff",
			"friends",
			"alive",
			"dead",
			"%Red",
			"%r",
			"role:owner",
			"role:moderator",
			"radius:100000",
			"newer:100000",
			"#7",
			"#1e300",
			"-bob",
			"-me",
			"all,-bob",
			"-bob,all",
			"@Olivia",
			"olivia",
			"liv",
			"o",
			"me,olivia",
			"bob,@adam",
			"all,olivia",
			"-olivia,olivia",
			'"all , max"',
			'"olivia "',
		}
	do
		check(`damage {targets} 1`)
	end
	assert(players.Bob.Character.Humanoid.Health < 100, "nobody was hurt at all")
	world:assertNoErrors()
end)

--- An argument of each type that works, for commands about someone else.
local EXAMPLES = {
	number = "1",
	integer = "1",
	string = "x",
	text = "x",
	boolean = "on",
	duration = "1h",
	team = "red",
	role = "helper",
	color = "red",
	film = "trailer",
	warp = "home",
	tool = "sword",
	army = "red",
}

test("no command acts on someone who outranks the caller", function()
	local world, players = newServer({
		configure = function(config)
			config.Warps = { Home = Harness.types.Vector3.new(0, 5, 0) }
			for _, role in config.Roles do
				if role.Id == "moderator" then
					role.Permissions = { "*" }
				end
			end
		end,
	})
	local sword = world:env().Instance.new("Tool")
	sword.Name = "sword"
	sword.Parent = world:service("ServerStorage")
	world:run(1)
	local point = { X = 0, Y = 9, Z = 0, Pitch = 0, Yaw = 0, Roll = 0, Fov = 70, Time = 1, Hold = 0 }
	local Films = world:require(world.game.ServerScriptService.Keystone.Features.Films.Server.Films)
	local film = { Points = { point, table.clone(point) }, Speed = 1 }
	for _, choice in { "Even", "Ease", "Loop", "Handheld", "Bars", "Count", "Clean", "Aim", "Along" } do
		film[choice] = false
	end
	assert(world:await(Films.Save, players.Olivia, "Trailer", film))

	-- Only looking at someone, going to them and copying what they have is allowed.
	local harmless = {
		"backpack.player",
		"baninfo.user",
		"become.user",
		-- Those are asked as well.
		"boss.players",
		"coords.player",
		"copytools.player",
		"esp.players",
		"goto.player",
		-- Games only ask those whom the caller couldn't take along.
		"hideandseek.players",
		"hitboxes.players",
		"inspect.player",
		-- Whom the camera follows. The film is shown to the players before it.
		"playfilm.about",
		"race.players",
		-- Players may report staff too, which only a higher role sees.
		"report.player",
		"role.player",
		"send.destination",
		"tag.players",
		"trace.player",
		"track.players",
		"view.player",
		"warnings.user",
		"whois.player",
		"why.player",
		"zombies.players",
	}
	local seen = {}
	local checked = 0
	for _, command in request(world, players.Mia, "hello").Catalog.Commands do
		for index, arg in command.Args do
			if arg.Type ~= "players" and arg.Type ~= "player" and arg.Type ~= "user" then
				continue
			elseif arg.Scope == "any" then
				table.insert(seen, `{command.Name}.{arg.Name}`)
				continue
			end
			for _, target in
				if arg.Type == "user" then { "Olivia", "2", "@Max" } else { "Olivia", "liv", "@max" }
			do
				local words = { command.Name }
				for position, other in command.Args do
					local isPerson = other.Type == "players" or other.Type == "player" or other.Type == "user"
					words[position + 1] = if position == index
						then target
						elseif isPerson then "bob"
						elseif other.Options then other.Options[1]
						elseif
							(other.Type == "number" or other.Type == "integer") and other.Min
						then tostring(other.Min)
						else assert(EXAMPLES[other.Type], other.Type)
				end
				refuse(world, players.Mia, table.concat(words, " "), "below your role")
				checked += 1
			end
		end
	end
	assert(checked > 150, `only {checked} lines were tried`)
	table.sort(seen)
	assert(
		table.concat(seen, " ") == table.concat(harmless, " "),
		`these commands accept anyone: {table.concat(seen, " ")}`
	)
	world:assertNoErrors()
end)

test("roles can't be used to climb", function()
	local world, players = newServer({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "moderator" then
					role.Permissions = { "moderation.*", "roles.*" }
				end
			end
		end,
	})
	local mia = players.Mia
	for _, role in { "owner", "admin", "moderator", "OWNER" } do
		refuse(world, mia, `setrole mia {role}`, "your own role")
		refuse(world, mia, `setrole 3 {role}`, "your own role")
		refuse(world, mia, `setrole me {role}`, "your own role")
		refuse(world, mia, `temprole @mia {role} 1h`, "your own role")
		refuse(world, mia, `setrole bob {role}`, "below your own")
		refuse(world, mia, `setrole Offline {role}`, "below your own")
		refuse(world, mia, `temprole 50 {role} 1h`, "below your own")
	end
	for _, who in { "olivia", "1", "0001", "@Olivia", "liv", "max", "adam" } do
		refuse(world, mia, `setrole {who} helper`, "below your role")
		refuse(world, mia, `setrole {who} player`, "below your role")
		refuse(world, mia, `removerole {who}`, "below your role")
	end
	refuse(world, mia, "removerole me", "your own role")
	refuse(world, mia, 'setrole bob "owner "', "no role called")

	-- What is allowed still can't be passed on to climb higher.
	assert(run(world, mia, "setrole bob helper"))
	refuse(world, players.Bob, "setrole cleo helper", "no command")
	world:run(1)
	for name, id in { Olivia = "owner", Adam = "admin", Mia = "moderator", Max = "moderator", Bob = "helper" } do
		assert(request(world, players[name], "hello").Catalog.Role.Id == id, name)
	end
	world:assertNoErrors()
end)

test("someone demoted halfway through a line can't finish it", function()
	local world, players = newServer({ latency = 0.5 })
	assert(run(world, players.Olivia, "setrole cleo admin"))
	world:run(5)
	-- The ban waits for Roblox, long enough for the owner to react.
	local line = "ban Offline 1d && damage bob 50 && kick bob"
	local answers = together(world, players.Cleo, 1, "run", line)
	world:run(0.25)
	world:await(function()
		local permissions = world:require(world.game.ServerScriptService.Keystone.Server.Permissions)
		assert(permissions.SetAssignment(players.Olivia, { UserId = 11, Name = "Cleo" }, nil))
	end)
	assert(#answers == 0, "the line was already done")
	world:run(20)
	local results = answers[1].Results
	assert(#results == 2 and results[1].Ok, "the ban was meant to be over before the demotion")
	assert(not results[2].Ok and results[2].Command == nil, "the line went on")
	assert(players.Bob.Parent and players.Bob.Character.Humanoid.Health == 100)
end)

test("someone demoted while a command looks up its target can't finish it", function()
	local world, players = newServer({ latency = 0.5 })
	assert(run(world, players.Olivia, "setrole cleo admin"))
	assert(run(world, players.Olivia, "ban Offline 1d"))
	world:run(5)
	local demotion = together(world, players.Olivia, 1, "run", "setrole cleo player")
	world:run(0.3)
	-- It is about people of any rank, so only the second look at the permission can stop it.
	local lookup = together(world, players.Cleo, 1, "run", "baninfo Offline")
	world:run(20)
	assert(demotion[1].Results[1].Ok, demotion[1].Results[1].Message)
	local result = lookup[1].Results[1]
	assert(not result.Ok and result.Command == nil, result.Message)
end)

test("nothing can be done before roles have loaded, by or to anyone", function()
	local world, players = newServer({
		latency = 2,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Groups = { { Id = 7, MinRank = 200 } }
				end
			end
		end,
	})
	world:run(20)
	local late = world:addPlayer({ Name = "Late", UserId = 30, groups = { [7] = 255 } })
	local eve = world:addPlayer({ Name = "Eve", UserId = 31, groups = { [7] = 1 } })

	-- Late turns out to be an admin, which Mia's command can't know yet.
	local kicks = together(world, players.Mia, 1, "run", "kick late")
	local all = together(world, players.Mia, 1, "run", "damage all 10")
	local early = together(world, eve, 1, "run", "kick bob")
	local hello = together(world, eve, 1, "hello")
	local logs = together(world, eve, 1, "query", { Name = "logs" })
	world:run(0.5)
	assert(#kicks == 1 and not kicks[1].Results[1].Ok, "an unknown role was taken for a low one")
	assert(#all == 1 and late.Character.Humanoid.Health == 100)
	assert(#early == 0 and #hello == 0 and #logs == 0, "answered before the role was known")
	world:run(30)
	assert(string.find(early[1].Results[1].Message, "There is no command", 1, true))
	assert(hello[1].Catalog.Role.Id == "player" and not logs[1].Ok)
	assert(late.Parent and players.Bob.Parent)
end)

test("the event that carries messages to clients does nothing in the other direction", function()
	local world, players = newServer()
	local push = remotes(world).Push
	local env = world:env()
	for _, payload in { "toast", "effect", "catalog", "run" } do
		world:fireRemote(players.Bob, push, payload, { Name = "Fly", Enabled = true, Params = {} })
		world:fireRemote(players.Bob, push, "run", "kick cleo")
	end
	world:run(1)
	assert(players.Cleo.Parent and players.Bob:GetAttribute("Keystone_Fly") == nil)
	-- Two remotes and the anti-cheat's two decoys, and nothing else that could be called.
	local names = {}
	for _, instance in remotes(world):GetDescendants() do
		if
			instance:IsA("RemoteEvent")
			or instance:IsA("RemoteFunction")
			or instance:IsA("BindableFunction")
		then
			table.insert(names, instance.Name)
		end
	end
	table.sort(names)
	local found = table.concat(names, " ")
	assert(found == "Channel Push Relay Request" and env.workspace, found)
	world:assertNoErrors()
end)

test("attributes that a client sets on itself don't count as effects", function()
	local world, players = newServer()
	local client = world:bootClient(players.Bob)
	client:execute([[
		local player = game:GetService("Players").LocalPlayer
		player:SetAttribute("Keystone_Fly", true)
		player:SetAttribute("Keystone_God", true)
	]])
	world:run(1)
	local api = world:require(world.game.ServerScriptService.Keystone.API)
	assert(not api.HasEffect(players.Bob, "Fly") and not api.HasEffect(players.Bob, "God"))
	assert(players.Bob:GetAttribute("Keystone_Fly") == nil)
end)

test("forged messages between servers change nothing that matters", function()
	local world, players = newServer()
	local before = request(world, players.Bob, "hello").Catalog.Role.Id
	local payloads = {
		false,
		"text",
		{},
		{ ["10"] = { Role = "owner" } },
		{ UserId = 10, Role = "owner" },
		{ UserId = "10", Ban = true },
		{ UserId = 0 / 0 },
		{ UserId = 1, Mute = { Expires = math.huge } },
		{ Text = {}, From = {} },
		{ Text = string.rep("x", 900), From = "x" },
		{ Text = "hi", From = string.rep("x", 200) },
		{ Text = "\255", From = "x" },
	}
	world.traffic = {}
	world:await(function()
		local service = world:service("MessagingService")
		for _, kind in { "roles", "warps", "broadcast", "user", "bans", "run", "", {}, 5, false } do
			for _, payload in payloads do
				-- Some of these can't be sent at all, which is fine too.
				pcall(
					service.PublishAsync,
					service,
					"Keystone",
					{ Kind = kind, From = "x", Payload = payload }
				)
			end
		end
		pcall(service.PublishAsync, service, "Keystone", "not a table")
		pcall(service.PublishAsync, service, "Keystone", { From = 5 })
	end)
	world:run(5)
	for _, entry in world.traffic do
		assert(entry.arguments[1] ~= "announce", "a malformed announcement was shown")
	end
	assert(before == "player" and request(world, players.Bob, "hello").Catalog.Role.Id == "player")
	assert(#world:service("Players"):GetPlayers() == 7)
	world:assertNoErrors()
end)

test("clients never receive the configuration or any server code", function()
	local world, players = newServer()
	local client = world:bootClient(players.Bob)
	world:run(1)
	local found = client:execute([[
		local found = {}
		for _, instance in game:GetDescendants() do
			if instance:IsA("ModuleScript") or instance:IsA("Script") then
				table.insert(found, instance:GetFullName())
			end
		end
		return found
	]])
	assert(#found > 50, "the client sees no scripts at all")
	-- The four scripts of the anti-cheat are meant for devices. Which they are is in docs/ANTICHEAT.md.
	local own = { KeystoneLink = true, KeystoneBody = true, KeystoneEngine = true, KeystoneFace = true }
	for _, path in found do
		if
			string.find(path, "^Players%.Bob%.PlayerGui%.KeystonePart%d+%.")
			and own[string.match(path, "[^.]+$") :: string]
		then
			continue
		end
		assert(string.find(path, "ReplicatedStorage.Keystone.", 1, true), `clients can see {path}`)
		if path == "ReplicatedStorage.Keystone..config" then
			continue
		end
		local part = string.match(path, "ReplicatedStorage%.Keystone%.Features%.%w+%.(%w+)%.")
			or string.match(path, "ReplicatedStorage%.Keystone%.(%w+)")
		assert(part == "Shared" or part == "Client" or part == "Themes", `clients can see {path}`)
		assert(not string.find(path, "Dex", 1, true), `clients can see {path}`)
	end
	world:assertNoErrors()
end)

--- All text in a value, for finding something that shouldn't be in it.
local function collect(value, texts)
	if type(value) == "table" then
		for key, entry in value do
			collect(key, texts)
			collect(entry, texts)
		end
	elseif type(value) == "string" then
		texts[string.lower(value)] = true
	end
	return texts
end

test("a catalog says nothing about what its reader can't use", function()
	local world, players = newServer({
		configure = function(config)
			config.Warps = { SecretBase = Harness.types.Vector3.zero }
			config.DataStoreName = "SecretStore"
			for _, role in config.Roles do
				if role.Id == "helper" then
					role.Members.Groups = { { Id = 987654, MinRank = 1 } }
				end
			end
		end,
	})
	local tool = world:env().Instance.new("Tool")
	tool.Name = "SecretTool"
	tool.Parent = world:service("ServerStorage")
	world:run(1)
	local everything = request(world, players.Olivia, "hello").Catalog.Commands

	for _, name in { "Bob", "Hugo", "Mia", "Adam" } do
		world:run(3)
		local catalog = request(world, players[name], "hello").Catalog
		local own = {}
		for _, command in catalog.Commands do
			own[command.Name] = true
			assert((command :: any).Permission == nil and (command :: any).Run == nil)
		end
		local texts = collect(catalog, {})
		for _, command in everything do
			if not own[command.Name] then
				assert(not texts[string.lower(command.Description)], `{name} is told about {command.Name}`)
			end
		end
		for _, role in catalog.Roles do
			for key in role do
				assert(table.find({ "Id", "Name", "Level", "Color" }, key), `roles include their {key}`)
			end
		end
		for text in texts do
			for _, secret in { "secretstore", "987654", "moderation.", "general." } do
				assert(not string.find(text, secret, 1, true), `{name} is told "{text}"`)
			end
		end
		assert((texts.secretbase == true) == (own.warp == true), `{name} and the warps`)
		assert((texts.secrettool == true) == (own.give == true), `{name} and the tools`)
	end
	world:assertNoErrors()
end)

test("changing the theme over and over doesn't use up saving for everyone", function()
	local world, players = newServer()
	world:run(5)
	for index = 1, 30 do
		run(world, players.Bob, if index % 2 == 0 then "theme paper" else "theme terminal")
	end
	world:run(30)
	local saved = world.datastores["Keystone_v1/global"].theme_10
	assert(saved.version <= 4, `{saved.version} saves`)
	assert(saved.value == "Paper", "the last choice wasn't saved")
end)

Harness.finish()
