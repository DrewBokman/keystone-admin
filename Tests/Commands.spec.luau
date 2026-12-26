--[[
	Every registered command, run once by the owner and once by someone who may not use it.

	The list below has to name each command, so a new one fails here until it is added.
]]

local CommandLines = require("./CommandLines")
local Harness = require("./Harness")
local Enum = Harness.types.Enum
local test = Harness.test

local OWNER, ADMIN, MODERATOR, HELPER = 1, 2, 3, 4
local PEOPLE = {
	{ Name = "Olivia", UserId = OWNER },
	{ Name = "Adam", UserId = ADMIN },
	{ Name = "Mia", UserId = MODERATOR },
	{ Name = "Hugo", UserId = HELPER },
	{ Name = "Bob", UserId = 10 },
	{ Name = "Cleo", UserId = 11 },
	{ Name = "Dan", UserId = 12 },
}

--- In an order where whatever a command undoes was done before.
local LINES = {
	-- General
	"roll 20",
	"coinflip",
	"choose pizza, pasta",
	"eightball will it work?",
	"help",
	"help kick",
	"panel",
	"ping",
	"serverinfo",
	"whois bob",
	"rules",
	"theme paper",
	"capes simple",
	"screenshake low",
	"sounds quiet",
	"undo",
	-- Characters
	"god bob",
	"ungod bob",
	"speed bob 30",
	"jumppower bob 60",
	"hipheight bob 3",
	"resetstats bob",
	"freeze bob",
	"thaw bob",
	"sit bob",
	"jump bob",
	"trip bob",
	"stun bob",
	"unstun bob",
	"size bob 1.5",
	"invisible bob",
	"visible bob",
	"forcefield bob",
	"unforcefield bob",
	"damage bob 10",
	"heal bob",
	"health bob 50",
	"team bob red",
	"become bob Offline",
	"unbecome bob",
	"removehats bob",
	"refresh bob",
	"respawn bob",
	"kill bob",
	"respawn bob",
	-- Movement
	"fly bob 80",
	"flyspeed bob 90",
	"unfly bob",
	"noclip bob",
	"clip bob",
	"infinitejump bob",
	"uninfinitejump bob",
	"float bob",
	"unfloat bob",
	-- Teleporting
	"goto bob",
	"bring bob",
	"send bob mia",
	"return bob",
	"position 10 20 30",
	"offset 0 5 0",
	"coords bob",
	"setwarp Tower",
	"warp tower bob",
	"warps",
	"removewarp tower",
	"spawnpoint bob",
	"unspawnpoint bob",
	"place dan 5000",
	-- World
	"time 18:30",
	"day",
	"night",
	"brightness 3",
	"ambient red",
	"fog 200",
	"nofog",
	"gravity 100",
	"restorelighting",
	"rain",
	"snow",
	"storm",
	"clearweather",
	"music 1837",
	"musicvolume 40",
	"stopmusic",
	"cleartools",
	-- Camera
	"view bob",
	"unview",
	"freecam",
	"unfreecam",
	"film",
	"unfilm",
	"films",
	"photo",
	"unphoto",
	"fov 90",
	"resetfov",
	"track bob",
	"untrack",
	"esp",
	"esp bob names",
	"unesp",
	"inspect bob",
	"uninspect",
	"trace bob 10",
	"untrace",
	"hitboxes",
	"unhitboxes",
	"xray 0.5",
	"unxray",
	"fullbright",
	"unfullbright",
	-- Tools
	"tools",
	"give bob sword",
	"backpack bob",
	"copytools bob",
	"removetools bob",
	-- Fun
	"explode bob",
	"respawn bob",
	"smite bob 10",
	"lightningtool bob",
	"unlightningtool bob",
	"gravitygun bob",
	"ungravitygun bob",
	"freezeray bob 8",
	"unfreezeray bob",
	"rocketlauncher bob 20",
	"unrocketlauncher bob",
	"portalgun bob",
	"unportalgun bob",
	"grapple bob",
	"ungrapple bob",
	"hoverboard bob",
	"unhoverboard bob",
	"jetpack bob",
	"unjetpack bob",
	"fire bob",
	"unfire bob",
	"smoke bob",
	"unsmoke bob",
	"sparkles bob",
	"unsparkles bob",
	"spin bob",
	"unspin bob",
	"light bob blue",
	"unlight bob",
	"emote bob wave",
	"unemote bob",
	"rainbow bob",
	"unrainbow bob",
	"color bob red",
	"uncolor bob",
	"material bob ghost",
	"unmaterial bob",
	"trail bob blue",
	"untrail bob",
	"headsize bob 2",
	"bighead bob",
	"unheadsize bob",
	"width bob 1.5",
	"unwidth bob",
	"paper bob",
	"unpaper bob",
	"giant bob",
	"tiny bob",
	"unsize bob",
	"hearts bob",
	"unhearts bob",
	"bubbles bob",
	"unbubbles bob",
	"halo bob",
	"unhalo bob",
	"crown bob",
	"uncrown bob",
	"cape bob",
	"uncape bob",
	"balloon bob",
	"unballoon bob",
	"noface bob",
	"face bob",
	"title bob Champion",
	"untitle bob",
	"hat bob 1001",
	"unhat bob",
	"confetti bob",
	"fireworks bob",
	"stopfireworks",
	"nuke bob small",
	"stopnuke",
	"tornado e2 bob",
	"stoptornado",
	"meteors 2 bob",
	"stopmeteors",
	"volcano 1 bob",
	"stopvolcano",
	"earthquake 6 bob",
	"stopearthquake",
	"blackhole bob",
	"stopblackhole",
	"boss bob 2",
	"stopboss",
	"flood 12 10",
	"stopflood",
	"tsunami 1 east",
	"stoptsunami",
	"avalanche 2",
	"stopavalanche",
	"eclipse 10",
	"stopeclipse",
	"aurora violet 30",
	"stopaurora",
	"sandstorm light bob 20",
	"stopsandstorm",
	"clone bob",
	"clearclones bob",
	"bot bob 2",
	"bots",
	"unbot bob",
	"hearts bob",
	"clearfx bob",
	"launch cleo 50",
	"rocket hugo",
	"bounce bob",
	"unbounce bob",
	"moongravity bob",
	"unmoongravity bob",
	"slippery bob",
	"unslippery bob",
	"swap bob",
	"conga me bob",
	"unconga bob",
	"dance bob 1",
	"undance bob",
	"dizzy bob",
	"undizzy bob",
	"disco 30",
	"party",
	"unparty",
	"hideandseek bob,cleo 1",
	"stopgame",
	"tag me,bob 1 classic",
	"leavegame",
	"joingame",
	"stopgame",
	"position 5 3 5",
	"racepoint",
	"position 45 3 5",
	"racepoint",
	"race me,bob",
	"startgame",
	"stopgame",
	"zombies me,bob 5 1",
	"stopgame",
	"army red blue 5",
	"stoparmy",
	-- Server
	"announce Hello everyone",
	"broadcast Hello everywhere",
	"message bob Hello",
	"countdown 30",
	"stopcountdown",
	"poll Which map? | Desert | Forest",
	"vote 1",
	"endpoll",
	-- Moderation
	"warn bob Too loud",
	"warnings bob",
	"unwarn bob",
	"mute bob 10m",
	"mutes",
	"unmute bob",
	"jail bob",
	"unjail bob",
	"lock moderator",
	"unlock",
	"ban Offline 7d Cheating",
	"baninfo Offline",
	"bans",
	"unban Offline",
	"report bob Flying",
	"reports",
	"takereport {report}",
	"dropreport {report}",
	"closereport {report} nothing",
	"reopenreport {report}",
	"note bob Said sorry",
	"notes bob",
	"pinnote bob 1",
	"unpinnote bob 1",
	"unnote bob 1",
	"staffstats",
	-- Roles
	"role bob",
	"roles",
	"setrole bob helper",
	"removerole bob",
	"temprole bob helper 1h",
	-- Logs
	"logs",
	"chatlogs",
	"joinlogs",
	-- Data
	"eraseuser 50",
	-- Anti-cheat
	"acstatus",
	"why bob",
	"acalerts off",
	"acclear bob",
	"allow bob 5",
	"acmode speed watch",
	"acanswer walls feature",
	"doctor",
	"replay bob",
	"rewatch {replay}",
	"unreplay",
	-- Shortcuts
	"shortcuts",
	"pin night",
	"pin heal me",
	"movepin 1 2",
	"unpin 1",
	"bindkey K fly me",
	"unbindkey K",
	-- Automation
	"customcommands",
	"savecommand new 0 show - night && day",
	"show",
	"deletecommand show",
	"restorecommand show",
	"testcommand night && wait 60 && day",
	"stopcustom",
	"events",
	'saveevent new 0 Evening "every 60" no night',
	"pauseevent Evening",
	"resumeevent Evening",
	"runevent Evening",
	"deleteevent Evening",
	"restoreevent 1",
	-- Developer
	"dex",
	"undex",
	-- These send people away.
	"kick cleo Bye",
	"rejoin",
	"shutdown Maintenance",
}

--- These need another server, which Summon.spec.luau has, or a film that was saved, see Film.spec.luau. Here it is only
--- whether somebody may.
local ELSEWHERE = {
	"joinreport 5",
	"joinplayer Offline",
	"lastserver",
	"playfilm trailer",
	"stopfilm",
	"removefilm trailer",
}

local function configure(config)
	local users = { owner = OWNER, admin = ADMIN, moderator = MODERATOR, helper = HELPER }
	for _, role in config.Roles do
		if users[role.Id] then
			role.Members.Users = { users[role.Id] }
		end
	end
end

local function newGame()
	local world = Harness.new({
		configure = configure,
		gameId = 99,
		placeId = 4999,
		users = { { Name = "Offline", UserId = 50 } },
		places = { [5000] = { Name = "Other place" } },
		products = { [1001] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value } },
	})
	local env = world:env()
	local team = env.Instance.new("Team")
	team.Name, team.AutoAssignable = "Red", false
	team.Parent = world:service("Teams")
	local sword = env.Instance.new("Tool")
	sword.Name = "Sword"
	sword.Parent = world:service("ServerStorage")

	world:bootServer()
	local players, clients = {}, {}
	for _, person in PEOPLE do
		local player = world:addPlayer(table.clone(person))
		players[person.Name] = player
		clients[person.Name] = world:bootClient(player)
	end
	world:run(1)
	return world, players, clients
end

local function request(world, player, ...)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, ...)
end

local function catalogOf(world, player)
	-- Long enough for the allowance to be full again.
	world:run(5)
	return request(world, player, "hello").Catalog
end

test("every command works for the owner, with everyone's client running", function()
	local world, players = newGame()
	local left = {}
	for _, command in catalogOf(world, players.Olivia).Commands do
		left[command.Name] = true
	end

	-- For "cleartools", which removes tools that lie around.
	world.game.ServerStorage.Sword:Clone().Parent = world.game.Workspace
	-- For "acanswer", which needs a question. The "acmode" before it reads what is saved.
	local server = world.game.ServerScriptService.Keystone.Server
	local Learning, Store =
		world:require(world.game.ServerScriptService.Keystone.Features.AntiCheat.Server.AntiCheat.Learning),
		world:require(server.Store)
	world:await(Store.Update, "anticheat/4999", function()
		local document = Learning.new()
		local lesson = { Teachers = 40, Seconds = 0, Counts = { all = 30 }, Shared = { all = 3 } }
		Learning.Teach(document, "Walls", lesson, 1)
		return document
	end)

	local Filter = world:require(world.game.ServerScriptService.Keystone.Server.Filter)
	for _, line in LINES do
		world:run(0.5)
		-- Otherwise Olivia would have to wait a minute between texts for others.
		Filter.TakeBack(players.Olivia)
		line = CommandLines.fill(world, players.Olivia, line, players.Bob.UserId)
		local response = request(world, players.Olivia, "run", line)
		assert(response.Ok, `"{line}": {response.Message}`)
		local result = response.Results[1]
		assert(#response.Results == 1 and result.Ok, `"{line}": {result.Message}`)
		left[result.Command] = nil
		world:run(0.2)
		local ok, problem = pcall(world.assertNoErrors, world)
		assert(ok, `after "{line}": {problem}`)
	end
	for _, line in ELSEWHERE do
		left[string.match(line, "^%a+")] = nil
	end
	assert(next(left) == nil, `no line in this test uses {next(left)}`)
end)

test("nobody can run a command that their role doesn't have, or find out that it exists", function()
	local world, players = newGame()
	local usual = string.gsub(
		request(world, players.Bob, "run", "nosuchcommand bob").Results[1].Message,
		"nosuchcommand",
		"NAME"
	)
	local server = world.game.ServerScriptService.Keystone.Server
	local Permissions, Registry = world:require(server.Permissions), world:require(server.Registry)
	local refused = 0
	for _, name in { "Bob", "Hugo", "Mia", "Adam" } do
		local allowed = {}
		for _, command in Registry.GetAvailable(Permissions.GetRole(players[name])) do
			allowed[command.Name] = true
			for _, alias in command.Aliases do
				allowed[alias] = true
			end
		end
		for _, line in table.move(ELSEWHERE, 1, #ELSEWHERE, #LINES + 1, table.clone(LINES)) do
			local word = string.match(line, "^%a+")
			if allowed[word] then
				continue
			end
			world:run(0.35)
			local result = request(world, players[name], "run", line).Results[1]
			local expected = string.gsub(usual, "NAME", word)
			-- A guess is fine, as long as it is something that they may use.
			local guess = string.match(result.Message, " Did you mean (%w+)%?$")
			local message = string.gsub(result.Message, " Did you mean %w+%?$", "")
			assert(not guess or allowed[guess], `{name} was told about {guess}`)
			assert(
				not result.Ok and message == expected and result.Command == nil,
				`{name} got "{result.Message}" for "{line}"`
			)
			refused += 1
		end
	end
	assert(refused > 150, `only {refused} refusals`)
	assert(players.Bob.Character.Humanoid.Health == 100)
	assert(#world:service("Players"):GetPlayers() == #PEOPLE)
	world:assertNoErrors()
end)

test("the command bar and the panel work for every role, and nobody else has them", function()
	local world, _, clients = newGame()
	for name, client in clients do
		if name == "Bob" or name == "Cleo" or name == "Dan" then
			client:tapKey(Enum.KeyCode.Semicolon)
			client:tapKey(Enum.KeyCode.F4)
			world:run(0.5)
			assert(not client:focused() and not client:gui():FindFirstChild("KeystonePanel"), name)
			continue
		end
		client:tapKey(Enum.KeyCode.Semicolon)
		world:run(0.5)
		client:type(assert(client:focused(), `{name} has no command bar`), "ping")
		client:tapKey(Enum.KeyCode.Return)
		world:run(1)
		client:tapKey(Enum.KeyCode.F4)
		world:run(1)
		local windows = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
		assert(windows.PanelOpen:get(), `{name} has no panel`)
	end
	world:assertNoErrors()
end)

Harness.finish()
