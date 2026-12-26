--!nocheck
--[[
	A line to type for every command, and how to take it back, for specs that run all of them.

	Lines act on "bob", or on "me" where a second person is needed. Arguments are made up from their types, so a new
	command is covered without touching this file unless it needs a special line or has an undo command that isn't
	called "un" and its name.

	The lines expect a tool named Sword, a team named Blue, somebody named Ann, a user named Offline and the hat below.
]]

local CommandLines = {}

--- The catalog ID of a hat.
CommandLines.HAT = 1001

--- Values for arguments, by type. Numbers come from their limits.
local VALUES = {
	players = "bob",
	player = "bob",
	user = "bob",
	color = "red",
	text = "Hello there",
	string = "Hello",
	boolean = "on",
	duration = "1h",
	role = "helper",
	team = "blue",
	theme = "paper",
	tool = "sword",
	warp = "home",
	film = "trailer",
	steps = "night && day",
	clone = "bob",
	bot = "bob",
}

--- What makes a custom command and an event for the commands about them.
local COMMAND = "savecommand new 0 testing - night && wait 1 && day"
local EVENT = 'saveevent new 0 tester "every 600" no night && day'

--- Lines for commands whose arguments mean more than their type.
local LINES = {
	undo = "undo",
	help = "help kick",
	film = "film",
	time = "time 18:30",
	music = "music 1837",
	offset = "offset 1 0 1",
	position = "position 5 3 5",
	hat = `hat bob {CommandLines.HAT}`,
	poll = "poll Which map? | Desert | Forest",
	choose = "choose pizza, pasta",
	conga = "conga me bob",
	become = "become bob Offline",
	ban = "ban Offline 7d Cheating",
	unban = "unban Offline",
	baninfo = "baninfo Offline",
	jumppower = "jumppower bob 80",
	size = "size bob 2",
	health = "health bob 60",
	damage = "damage bob 10",
	fov = "fov 90",
	launch = "launch bob 50",
	gravity = "gravity 100",
	copytools = "copytools bob me",
	send = "send bob ann",
	swap = "swap bob ann",
	hideandseek = "hideandseek me,bob 1 seek now",
	tag = "tag me,bob 1 infection now",
	race = "race me,bob 1 now",
	zombies = "zombies me,bob 5 1 now",
	army = "army red blue 5",
	racepoint = "racepoint",
	savecommand = COMMAND,
	deletecommand = "deletecommand testing",
	restorecommand = "restorecommand testing",
	saveevent = EVENT,
	deleteevent = "deleteevent tester",
	restoreevent = "restoreevent 1",
	pauseevent = "pauseevent tester",
	resumeevent = "resumeevent tester",
	runevent = "runevent tester",
	unpin = "unpin 1",
	movepin = "movepin 1 2",
	clone = "clone bob 2",
	bindkey = "bindkey K night",
	unbindkey = "unbindkey K",
	bot = "bot bob 2",
	unnote = "unnote bob",
	pinnote = "pinnote bob",
	unpinnote = "unpinnote bob",
}

--- What takes a command back, where that isn't "un" and its name.
local UNDO = {
	speed = "resetstats bob",
	jumppower = "resetstats bob",
	hipheight = "resetstats bob",
	damage = "heal bob",
	health = "respawn bob",
	kill = "respawn bob",
	removehats = "respawn bob",
	sit = "jump bob",
	team = "team bob red",
	give = "removetools bob",
	copytools = "removetools me && removetools bob",
	invisible = "visible bob",
	explode = "respawn bob",
	smite = "respawn bob",
	flyspeed = "unfly bob",
	clone = "clearclones bob",
	setwarp = "removewarp hello",
	time = "restorelighting",
	day = "restorelighting",
	night = "restorelighting",
	brightness = "restorelighting",
	ambient = "restorelighting",
	fog = "restorelighting",
	nofog = "restorelighting",
	gravity = "restorelighting",
	musicvolume = "musicvolume 50",
	rain = "clearweather",
	snow = "clearweather",
	storm = "clearweather",
	bighead = "unheadsize bob",
	countdown = "stopcountdown",
	nuke = "stopnuke",
	fireworks = "stopfireworks",
	tornado = "stoptornado",
	meteors = "stopmeteors",
	volcano = "stopvolcano",
	earthquake = "stopearthquake",
	blackhole = "stopblackhole",
	boss = "stopboss",
	flood = "stopflood",
	tsunami = "stoptsunami",
	avalanche = "stopavalanche",
	eclipse = "stopeclipse",
	aurora = "stopaurora",
	sandstorm = "stopsandstorm",
	poll = "endpoll",
	vote = "endpoll",
	setrole = "removerole bob",
	temprole = "removerole bob",
	theme = "theme graphite",
	capes = "capes smooth",
	screenshake = "screenshake low",
	sounds = "sounds full",
	hideandseek = "stopgame",
	tag = "stopgame",
	race = "stopgame",
	zombies = "stopgame",
	army = "stoparmy",
	racepoint = "racepoint clear",
	report = "closereport {report} handled",
	savecommand = "deletecommand testing",
	testcommand = "restorelighting",
	saveevent = "deleteevent tester",
}

--- A short course for a race.
local COURSE = "position 5 3 5 && racepoint && position 45 3 5 && racepoint"

--- What staff wrote about Bob.
local NOTE = "note bob Said sorry"

--- What has to be going on before a command does anything: a line, or a list of them.
local BEFORE = {
	undo = "night",
	flyspeed = "fly bob",
	resetstats = "speed bob 30",
	removetools = "give bob sword",
	copytools = "give bob sword",
	["return"] = "bring bob",
	clearfx = "hearts bob && dance bob && giant bob",
	vote = "poll Shall we?",
	stopcountdown = "countdown 30",
	stopnuke = "nuke bob",
	stopfireworks = "fireworks bob",
	stoptornado = "tornado e1 bob",
	stopmeteors = "meteors 2 bob",
	stopvolcano = "volcano 1 bob",
	stopearthquake = "earthquake 6 bob",
	stopblackhole = "blackhole bob",
	stopboss = "boss bob",
	stopflood = "flood",
	stoparmy = "army red blue 5",
	stoptsunami = "tsunami",
	stopavalanche = "avalanche",
	stopeclipse = "eclipse",
	stopaurora = "aurora",
	stopsandstorm = "sandstorm",
	endpoll = "poll Shall we?",
	restorelighting = "fog 100",
	clearweather = "rain",
	stopmusic = "music 1837",
	removewarp = "setwarp home",
	warp = "setwarp home",
	removerole = "setrole bob helper",
	unwarn = "warn bob Too loud && warn bob Too loud",
	race = COURSE,
	startgame = `{COURSE} && race me,bob 1`,
	joingame = "tag me,bob 1 && leavegame",
	leavegame = "tag me,bob 1",
	restorecommand = { COMMAND, "deletecommand testing" },
	stopcustom = "testcommand night && wait 60 && day",
	restoreevent = { EVENT, "deleteevent tester" },
	pauseevent = EVENT,
	resumeevent = { EVENT, "pauseevent tester" },
	runevent = EVENT,
	movepin = { "pin night", "pin day" },
	unnote = NOTE,
	pinnote = NOTE,
	unpinnote = { NOTE, "pinnote bob" },
}

--- Takes back what BEFORE did, for commands that don't.
CommandLines.AFTER = {
	warp = "removewarp home",
	race = "racepoint clear",
	startgame = "stopgame && racepoint clear",
	joingame = "stopgame",
	leavegame = "stopgame",
	restorecommand = "deletecommand testing",
	stopcustom = "restorelighting",
	restoreevent = "deleteevent tester",
	pauseevent = "deleteevent tester",
	resumeevent = "deleteevent tester",
	runevent = "deleteevent tester && restorelighting",
	movepin = "unpin 1 && unpin 1",
	pinnote = "unnote bob",
	unpinnote = "unnote bob",
}

--- Bodies of the older kind can't be stretched.
CommandLines.ONLY_R15 = { width = true, unwidth = true, paper = true, unpaper = true }

--- These send people or the whole server away, or are about a question, a report, a replay or a film that first has to
--- come up. Commands.spec.luau, Film.spec.luau, AntiCheatStaff.spec.luau, Reports.spec.luau, Replay.spec.luau and Summon.spec.luau run them.
CommandLines.AWAY = {
	kick = true,
	place = true,
	rejoin = true,
	shutdown = true,
	acanswer = true,
	takereport = true,
	dropreport = true,
	closereport = true,
	reopenreport = true,
	rewatch = true,
	joinreport = true,
	joinplayer = true,
	lastserver = true,
	playfilm = true,
	stopfilm = true,
	removefilm = true,
}

--- Puts the number of the latest report in the place of {report} and that of a replay of somebody in that of {replay},
--- as a viewer may see them: those numbers aren't in a row.
function CommandLines.fill(world, viewer, line: string, userId: number?): string
	local server = world.game.ServerScriptService.Keystone.Server
	if string.find(line, "{report}", 1, true) then
		local latest = 0
		for _, report in
			world
				:require(world.game.ServerScriptService.Keystone.Features.Reports.Server.Reports)
				.List(viewer)
		do
			latest = math.max(latest, report.Id)
		end
		line = string.gsub(line, "{report}", tostring(latest))
	end
	if userId and string.find(line, "{replay}", 1, true) then
		local newest = world
			:require(world.game.ServerScriptService.Keystone.Features.Replays.Server.Replay)
			.List(viewer, userId)[1]
		line = string.gsub(line, "{replay}", tostring(if newest then newest.Id else 0))
	end
	return line
end

--- A line for a command, with an argument for everything it takes.
function CommandLines.write(command): string
	if LINES[command.Name] then
		return LINES[command.Name]
	end
	local words = { command.Name }
	for _, arg in command.Args do
		local value = VALUES[arg.Type]
		if arg.Type == "option" then
			value = arg.Options[#arg.Options]
		elseif arg.Type == "number" or arg.Type == "integer" then
			value = arg.Default or tostring(math.clamp(2, arg.Min or -math.huge, arg.Max or math.huge))
		elseif arg.Type == "command" then
			value = "kick"
		end
		assert(
			value,
			`{command.Name} has an argument of the type {arg.Type}, which this test has no value for`
		)
		table.insert(words, value)
	end
	return table.concat(words, " ")
end

--- The lines to run before a command, or nil when it needs none.
function CommandLines.before(name: string): { string }?
	local lines = BEFORE[name]
	return if type(lines) == "string" then { lines } else lines
end

--- The commands with their undo, as a catalog tells them.
function CommandLines.plan(catalog)
	local byName = {}
	for _, command in catalog.Commands do
		byName[command.Name] = command
		for _, alias in command.Aliases do
			byName[alias] = command
		end
	end
	local function undoOf(name: string): string?
		if UNDO[name] then
			return UNDO[name]
		end
		local undo = byName[`un{name}`]
		return if undo then CommandLines.write(undo) else nil
	end
	return byName, undoOf
end

return CommandLines
