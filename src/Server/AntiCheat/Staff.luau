--!strict
--[[
	What staff see of the anti-cheat: where the checks stand, who has points, and everything about one player. The
	shapes are in Shared/AntiCheatTypes.luau.

	Staff.Follow keeps a view up to date for one person, with the "anticheat" message. Every time something is sent,
	the permission is checked again.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Actions = require(script.Parent.Actions)
local Beat = require(script.Parent.Beat)
local Calibration = require(script.Parent.Calibration)
local Checks = require(script.Parent.Checks)
local Doctor = require(script.Parent.Doctor)
local Duration = require(Server.Parent.Shared.Duration)
local Moderation = require(Server.Services.Moderation)
local Movement = require(script.Parent.Movement)
local Network = require(Server.Network)
local Notices = require(script.Parent.Notices)
local Permissions = require(Server.Permissions)
local Replay = require(script.Parent.Replay)
local Score = require(script.Parent.Score)
local Settings = require(Server.Settings)
local Types = require(script.Parent.Types)
local Views = require(Server.Parent.Shared.AntiCheatTypes)

type Record = Score.Record

export type View = "Overview" | "People" | "Details"

local Staff = {}

--- Needed to see anything here, to act on players, and to change checks.
Staff.VIEW = "anticheat.view"
Staff.MANAGE = "anticheat.manage"
Staff.CONFIGURE = "anticheat.configure"

--- Points from which somebody is listed.
local LISTED_POINTS = 10
local MAX_LISTED = 60
--- Players that a question names.
local MAX_NAMES = 5
local MAX_TIMELINE = 20
local RECENT_SECONDS = 600
--- How far back a trend looks, in steps of the history, and which change is one.
local TREND_STEPS = 3
local TREND_POINTS = 2
--- How long the setup report and what is saved about somebody are used before they are asked for again.
local SETUP_SECONDS = 300
local SAVED_SECONDS = 120
--- How often followers get news: right after something happened, and otherwise for points that faded.
local LOOK_SECONDS = 1
local FADE_SECONDS = 5

--- In the order of their colours, of which there are six. The rest share a grey one.
local FAMILIES: { Views.Family } = {
	{ Id = "Movement", Name = "Movement", Cap = 0 },
	{ Id = "Hits", Name = "Hits", Cap = 0 },
	{ Id = "Tools", Name = "Tools", Cap = 0 },
	{ Id = "Traffic", Name = "Requests", Cap = 0 },
	{ Id = "Liveness", Name = "Answers", Cap = 0 },
	{ Id = "Client", Name = "Device", Cap = 0 },
	{ Id = "Console", Name = "Console", Cap = 0 },
	{ Id = "Decoys", Name = "Decoys", Cap = 0 },
	{ Id = "Developer", Name = "Your scripts", Cap = 0 },
}

--- What each check looks for.
local ABOUT: { [string]: string } = {
	Speed = "Moves over the ground faster than their speed allows",
	Rise = "Goes up higher than a jump does, such as flying",
	Hover = "Stays in the air instead of falling",
	Step = "Is on a much higher floor from one moment to the next",
	Teleport = "Is somewhere else from one moment to the next",
	Walls = "Goes through walls",
	Fling = "Spins very fast and throws others with it",
	Invalid = "Is at a position that can't exist",
	Drop = "Goes down faster than falling",
	Blink = "Is somewhere else after a pause",
	Reach = "Uses or hits things from too far away",
	Rate = "Uses the game's requests too often",
	Arguments = "Sends the game something that its own scripts never would",
	Direction = "Calls something that only the server uses",
	Flood = "Sends Keystone far too many requests",
	ServerErrors = "Causes errors with unusual values",
	Tools = "Holds several tools at once",
	Decoy = "Calls something that nothing in the game uses",
	Report = "Was reported by one of the game's own scripts",
	Blocked = "Keeps some of Keystone's scripts on their device from running",
	Forged = "Has a device that sends answers which Keystone's scripts didn't give",
	Twice = "Has a device that answers the same question in two ways",
	Panic = "Has a device on which Keystone's scripts notice that they are being tampered with",
	Silence = "Plays, while their device hasn't answered for minutes",
	C1 = "Has a device where functions of Roblox were replaced",
	C2 = "Has a device where something listens to what scripts tell Roblox",
	C3 = "Has a device that holds messages to the server back",
	C4 = "Has a device that throws messages of the server away",
	C5 = "Has a device where the same question to Roblox has two answers",
	C6 = "Has a device where functions of Roblox look different to two scripts",
	C7 = "Has a device where Roblox doesn't fail when it has to",
	C8 = "Has a device where one of Keystone's scripts was changed",
	C9 = "Is somewhere else on their device than on the server",
	C10 = "Has a device that doesn't take over what the server changes",
	C11 = "Has a device where other players have another size, which makes them easier to hit",
	C12 = "Moved too fast, and has another speed or jump on their device than the server gave them",
	C13 = "Has a device that doesn't run an effect they were given",
	C14 = "Has a device where scripts may do more than Roblox lets them",
	Console = "Has a device with an error message that only code from outside of the game causes",
}

--- What the first number of an incident is in. The others have none that means anything to people.
local UNITS: { [string]: string } = {
	Speed = "studs/s",
	Rise = "studs",
	Hover = "studs",
	Step = "studs",
	Teleport = "studs",
	Walls = "studs",
	Fling = "rad/s",
	Drop = "studs",
	Blink = "studs",
	Reach = "studs",
	Rate = "requests/s",
	Flood = "requests/s",
	Tools = "tools",
}

--- Checks whose second number is a rule that somebody made, rather than what is possible.
local RULES: { [string]: boolean } = { Reach = true, Rate = true }

--- Why an incident gave no points, after "No points: ".
local WHY: { [string]: string } = {
	watched = "this check is only watching",
	learning = "this check is still learning this game",
	normal = "it is normal in this game",
	asked = "the owner hasn't said yet whether it is part of the game",
	suspended = "this check went off for many players and is paused",
}

--- What a check does once it may, by its mode.
local ACTING: { [string]: string } = {
	notice = "Tells staff",
	correct = "Undoes it",
	kick = "May lead to a kick",
}

type Allowance = { Until: number, By: string }
type Follower = {
	--- What was sent last, as text, and when. By view.
	Sent: { [View]: string },
	SentAt: { [View]: number },
	Changes: { [View]: number },
	Everyone: boolean,
	UserId: number,
	Views: { [View]: boolean },
}

local followers: { [Player]: Follower } = {}
local isLooking = false

--- By user ID, so that rejoining keeps it.
local allowances: { [number]: Allowance } = {}
--- By user ID: the last kick that is saved, and when this was read.
local saved: { [number]: { Kick: Moderation.AntiCheatKick?, At: number } } = {}

local setup: { Views.Finding }? = nil
local setupAt = -math.huge
local isChecking = false

local function round(value: number): number
	return math.round(value * 10) / 10
end

--- The kinds of signs that something here can find.
local function getFamilies(): { Views.Family }
	local used: { [string]: boolean } = {}
	for _, check in Checks.All do
		used[check.Family] = true
	end
	local families: { Views.Family } = {}
	for _, family in FAMILIES do
		if used[family.Id] then
			table.insert(
				families,
				{ Id = family.Id, Name = family.Name, Cap = Score.Families[family.Id :: any].Cap }
			)
		end
	end
	return families
end

-- The overview

--- "12 of 50 players", with the hours when those are what is missing.
local function describeProgress(progress: Calibration.Progress): (string, number)
	local bySeconds = math.min(1, progress.Seconds / progress.SecondsNeeded)
	if progress.IsRecheck then
		local minutes = progress.SecondsNeeded // 60
		return `New version of the place: {math.min(minutes, progress.Seconds // 60)} of {minutes} minutes`,
			bySeconds
	end
	local byTeachers = math.min(1, progress.Teachers / progress.TeachersNeeded)
	if byTeachers >= 1 and bySeconds < 1 then
		return `{progress.Seconds // 3600} of {progress.SecondsNeeded // 3600} hours played`, bySeconds
	end
	return `{math.min(progress.Teachers, progress.TeachersNeeded)} of {progress.TeachersNeeded} players`,
		math.min(byTeachers, bySeconds)
end

--- The modes that a check may have now.
function Staff.GetModes(id: string): { string }
	local modes = {}
	for _, mode in Checks.Modes do
		if Checks.IsAtLeast(Checks.GetLimit(id), mode) then
			table.insert(modes, mode :: string)
		end
	end
	return modes
end

--- Every check, sorted by family and name.
function Staff.GetCheckIds(): { string }
	local order: { [string]: number } = {}
	for index, family in FAMILIES do
		order[family.Id] = index
	end
	local ids: { string } = {}
	for id in Checks.All do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		local first, second = order[Checks.All[a].Family], order[Checks.All[b].Family]
		return if first ~= second then first < second else a < b
	end)
	return ids
end

--- Whole minutes, since a number that changes every second is hard to read.
local function describeMinutes(seconds: number): string
	return Duration.Format(math.max(1, math.ceil(seconds / 60)) * 60)
end

--- Where a check stands: how it looks, in a few words, and more about it.
local function describeState(id: string, status: any): (Views.Tone, string, string?, number?)
	local mode = status.Mode
	local progress = Calibration.GetProgress(id)
	local text, share = nil :: string?, nil :: number?
	if progress then
		text, share = describeProgress(progress)
	end
	if mode == "off" then
		return "off", "Off", nil, nil
	elseif status.Suspended then
		local untilTime = Calibration.GetSuspendedUntil(id) :: number
		return "warning",
			"Paused",
			if untilTime == math.huge
				then "It went off for many players twice today. It does nothing until somebody lets it act again."
				else `It went off for many players at once, which is more likely a mistake. Acts again in {describeMinutes(
					untilTime - os.time()
				)}.`,
			nil
	elseif status.Question then
		return "warning", "Has a question", text, share
	elseif Calibration.IsNormal(id) then
		return "off", "Part of the game", status.Reason, nil
	elseif mode == "watch" then
		return "off", "Only watching", status.Reason or text, share
	elseif status.Armed then
		-- A decoy doesn't need the score.
		local acting = if id == "Decoy" and mode == "kick" then "Kicks" else ACTING[mode]
		return "good", acting or mode, status.Reason, nil
	elseif progress then
		return "busy", "Learning", status.Reason or text, share
	end
	return "warning", "Can't work here", status.Reason, nil
end

--- Those about whom a check found something lately, by name.
local function getNames(id: string): { string }
	local names: { string } = {}
	for _, record in Score.GetRecords() do
		for _, entry in record.Entries do
			if entry.Check == id then
				table.insert(names, record.DisplayName)
				break
			end
		end
	end
	table.sort(names)
	return if #names > MAX_NAMES then table.move(names, 1, MAX_NAMES, 1, {}) else names
end

--- One check as staff see it.
function Staff.DescribeCheck(id: string): Views.Check
	local info = Checks.All[id]
	local status = Calibration.GetStatus(id)
	local tone, state, detail, progress = describeState(id, status)
	local suspendedUntil = Calibration.GetSuspendedUntil(id)
	return {
		Id = id,
		Name = info.Name,
		About = ABOUT[id] or info.Name,
		Family = info.Family,
		Mode = status.Mode,
		DefaultMode = Checks.Clamp(id, Settings.AntiCheat.Checks[id] or info.Mode),
		Modes = Staff.GetModes(id),
		IsChanged = Calibration.IsChanged(id),
		Tone = tone,
		State = state,
		Detail = detail,
		Progress = progress,
		Incidents = status.Incidents,
		IsSuspended = status.Suspended,
		SuspendedUntil = if suspendedUntil ~= math.huge then suspendedUntil else nil,
		Question = status.Question,
		Players = if status.Question then getNames(id) else nil,
	}
end

--- Runs the setup report again when the last one is old. Doesn't wait for it.
local function refreshSetup()
	if isChecking or os.clock() - setupAt < SETUP_SECONDS then
		return
	end
	isChecking = true
	task.spawn(function()
		Staff.CheckSetup()
		isChecking = false
	end)
end

--- Makes the setup report. Yields.
function Staff.CheckSetup(): { Views.Finding }
	local ok, result = pcall(Doctor.Report)
	if not ok then
		warn(`[Keystone] The setup report failed: {result}`)
	end
	local findings: { Views.Finding } = {}
	for _, finding in if ok then result else {} do
		table.insert(findings, { Kind = finding.Kind :: string, Text = finding.Text, Id = finding.Id })
	end
	if not ok then
		table.insert(findings, { Kind = "problem", Text = "The setup report could not be made." })
	end
	setup, setupAt = findings, os.clock()
	return findings
end

--- What it means when a player's device is in a state, for staff.
local DEVICES: { [string]: { Tone: any, Text: string } } = {
	starting = {
		Tone = "neutral",
		Text = "Nothing has answered yet. That is normal for a minute after joining.",
	},
	unstarted = {
		Tone = "neutral",
		Text = "Nothing on their device has ever answered. A device that can't run Keystone's scripts does that, and so "
			.. "does one that blocks them from the start.",
	},
	healthy = {
		Tone = "good",
		Text = "Their device answers, and nothing in it looks wrong. That doesn't rule out cheating.",
	},
	quiet = {
		Tone = "neutral",
		Text = "Their device hasn't answered for a while, and they aren't walking around. That is normal for a phone in "
			.. "the background.",
	},
	degraded = {
		Tone = "neutral",
		Text = "Some of Keystone's scripts on their device don't answer, or did so only after they were sent again. A bad "
			.. "connection or the game itself can be why.",
	},
	suspicious = {
		Tone = "warning",
		Text = "Keystone's scripts on their device are being blocked, or their answers changed. Watch them to be sure.",
	},
	silent = {
		Tone = "warning",
		Text = "Their device hasn't answered for minutes, although they are playing. Watch them to be sure.",
	},
	panic = {
		Tone = "warning",
		Text = "Keystone's scripts on their device said that they are being tampered with, and stopped. Watch them to be "
			.. "sure.",
	},
}
--- What the scripts are called for staff, by slot.
local SCRIPTS = { "Link", "Body", "Engine", "Face" }

local function describeDevice(state: Types.BeatState): Views.Device
	local info = DEVICES[state.Status]
	local scripts = {}
	for slot, name in SCRIPTS do
		table.insert(scripts, { Name = name, Text = state.Slots[slot] or "" })
	end
	return {
		Tone = if state.Note then "warning" else info.Tone,
		Text = if state.Note then `{info.Text} {state.Note}` else info.Text,
		Scripts = scripts,
	}
end

--- How many devices answer, or nil when Config turns it off.
local function describeDevices(canSwitch: boolean): Views.Devices?
	if not Settings.AntiCheat.Client then
		return nil
	end
	local devices: Views.Devices = {
		IsOn = Calibration.IsClientOn(),
		CanSwitch = canSwitch,
		Total = 0,
		Answering = 0,
		Starting = 0,
		Text = "Turned off in this game. Only what the server sees is checked.",
	}
	local quiet, unstarted = 0, 0
	for _, player in if devices.IsOn then Players:GetPlayers() else {} do
		local status = Beat.GetState(player).Status
		devices.Total += if status ~= "off" then 1 else 0
		devices.Answering += if status == "healthy" or status == "degraded" then 1 else 0
		devices.Starting += if status == "starting" then 1 else 0
		quiet += if status == "quiet" then 1 else 0
		unstarted += if status == "unstarted" then 1 else 0
	end
	if devices.IsOn then
		local rest = devices.Total - devices.Answering - devices.Starting - quiet - unstarted
		local parts = { `{devices.Answering} of {devices.Total} devices answer.` }
		if devices.Starting > 0 then
			table.insert(
				parts,
				`{devices.Starting} {if devices.Starting == 1 then "hasn't" else "haven't"} started yet.`
			)
		end
		if quiet > 0 then
			table.insert(
				parts,
				`{quiet} {if quiet == 1 then "is" else "are"} quiet, as phones in the background are.`
			)
		end
		if unstarted > 0 then
			table.insert(parts, `{unstarted} never answered.`)
		end
		if rest > 0 then
			table.insert(parts, `{rest} {if rest == 1 then "needs" else "need"} a look.`)
		end
		devices.Text = table.concat(parts, " ")
	end
	return devices
end

--- Where everything stands, as one member of staff may see it.
function Staff.GetOverview(reader: Player): Views.Overview
	local isOn = Settings.AntiCheat.Enabled
	local canConfigure = Permissions.Has(reader, Staff.CONFIGURE)
	local overview: Views.Overview = {
		IsOn = isOn,
		CanConfigure = canConfigure,
		Alerts = if Permissions.Has(reader, "anticheat.alerts") then Notices.HasAlerts(reader) else nil,
		Checks = {},
		Families = getFamilies(),
		Acting = 0,
		Learning = 0,
		Questions = 0,
		Suspended = 0,
		IncidentsToday = 0,
		NoticesToday = Notices.CountToday(),
		RemovedToday = Actions.CountToday(),
		Devices = nil,
		Notes = {},
		Setup = nil,
	}
	if not isOn then
		return overview
	end
	for _, id in Staff.GetCheckIds() do
		local check = Staff.DescribeCheck(id)
		table.insert(overview.Checks, check)
		overview.Acting += if check.Tone == "good" then 1 else 0
		overview.Learning += if check.Tone == "busy" then 1 else 0
		overview.Questions += if check.Question then 1 else 0
		overview.Suspended += if check.IsSuspended then 1 else 0
		overview.IncidentsToday += check.Incidents
	end
	overview.Devices = describeDevices(canConfigure)
	if not Actions.IsPossible() then
		table.insert(
			overview.Notes,
			'A score can\'t lead to a kick here, since that takes checks of two kinds with the mode "kick".'
		)
	end
	if canConfigure then
		refreshSetup()
		overview.Setup = setup
	end
	return overview
end

-- People

local function getTrend(record: Record, total: number): Views.Trend
	local before = record.History[#record.History - TREND_STEPS] or 0
	return if total - before >= TREND_POINTS
		then "up"
		elseif before - total >= TREND_POINTS then "down"
		else "steady"
end

--- Unix time until which somebody was allowed everything, or nil.
local function getAllowedUntil(userId: number): number?
	local allowance = allowances[userId]
	return if allowance and allowance.Until > os.time() then allowance.Until else nil
end

--- Whether a reader may clear or allow somebody. Nobody may do that for themselves.
local function canManage(reader: Player, userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	return player ~= nil
		and player ~= reader
		and Permissions.Has(reader, Staff.MANAGE)
		and Permissions.CanManage(reader, player)
end

local function toNotice(record: Record?): Views.Distance
	local total = if record then (Score.Sum(record)) else 0
	local needed = Settings.AntiCheat.NoticeAt
	local missing = Notices.GetMissing(record)
	return {
		Points = round(total),
		Needed = needed,
		-- Not full while something else than points is missing.
		Share = math.min(total / needed, if #missing > 0 then 0.95 else 1),
		Missing = missing,
		IsPossible = true,
	}
end

local function toRemoval(record: Record?): Views.Distance
	local progress = Actions.GetProgress(record)
	return {
		Points = round(progress.Points),
		Needed = progress.Needed,
		Share = math.min(progress.Points / progress.Needed, if #progress.Missing > 0 then 0.95 else 1),
		Missing = progress.Missing,
		IsPossible = progress.IsPossible,
	}
end

local function describePerson(reader: Player, record: Record): Views.Person
	local total, families = Score.Sum(record)
	local shown: { [string]: number } = {}
	for family, points in families do
		if points >= 0.5 then
			shown[family] = math.round(points)
		end
	end
	local history = {}
	for index, points in record.History do
		history[index] = math.round(points)
	end
	local seen = 0
	for _, entry in record.Entries do
		if os.time() - entry.Until < RECENT_SECONDS then
			seen += entry.Times
		end
	end
	local last: Score.Entry? = nil
	for _, entry in record.Entries do
		-- Entries go on for as long as the same thing happens, so the newest one isn't always the last.
		if not last or entry.Until >= last.Until then
			last = entry
		end
	end
	local removal = toRemoval(record)
	return {
		UserId = record.UserId,
		Name = record.Name,
		DisplayName = record.DisplayName,
		IsHere = record.LeftAt == nil,
		Total = math.round(total),
		Families = shown,
		Trend = getTrend(record, total),
		History = history,
		Seen = seen,
		Latest = if last then `{Checks.All[last.Check].Name}: {Checks.Describe(last.Worst)}` else nil,
		LatestAt = if last then last.Until else nil,
		Notice = math.round(toNotice(record).Share * 100) / 100,
		Removal = if removal.IsPossible then math.round(removal.Share * 100) / 100 else nil,
		Back = record.Back,
		Held = record.Held,
		AllowedUntil = getAllowedUntil(record.UserId),
		CanManage = canManage(reader, record.UserId),
	}
end

--- Everyone over 10 points, or everyone about whom anything was found.
function Staff.GetPeople(reader: Player, everyone: boolean): Views.People
	local listed: { Views.Person } = {}
	local others = 0
	for _, record in Score.GetRecords() do
		local total = Score.Sum(record)
		if #record.Entries > 0 and (everyone or total >= LISTED_POINTS) then
			table.insert(listed, describePerson(reader, record))
		elseif #record.Entries > 0 then
			others += 1
		end
	end
	table.sort(listed, function(a: Views.Person, b: Views.Person)
		if a.Total ~= b.Total then
			return a.Total > b.Total
		end
		return if a.Seen ~= b.Seen then a.Seen > b.Seen else a.UserId < b.UserId
	end)
	if #listed > MAX_LISTED then
		others += #listed - MAX_LISTED
		listed = table.move(listed, 1, MAX_LISTED, 1, {})
	end
	return {
		IsOn = Settings.AntiCheat.Enabled,
		People = listed,
		Others = others,
		Families = getFamilies(),
		NoticeAt = Settings.AntiCheat.NoticeAt,
		KickAt = if Actions.IsPossible() then Settings.AntiCheat.KickAt else nil,
		HistoryStep = Score.HISTORY_STEP,
	}
end

--- A number that can be shown, or nil.
local function readable(value: number?): number?
	return if value and value == value and math.abs(value) < math.huge then round(value) else nil
end

local function describeEvent(entry: Score.Entry): Views.Event
	local info = Checks.All[entry.Check]
	local unit = UNITS[entry.Check]
	local numbers = entry.Worst.Numbers
	local isCounted = entry.Verdict == "counted"
	return {
		Id = entry.Id,
		Check = entry.Check,
		Name = info.Name,
		Family = info.Family,
		From = entry.From,
		Until = entry.Until,
		Times = entry.Times,
		Text = Checks.Describe(entry.Worst),
		Measured = if unit then readable(numbers[1]) else nil,
		Possible = if unit then readable(numbers[2]) else nil,
		Unit = unit,
		Limit = if not unit then nil elseif RULES[entry.Check] then "allowed" else "possible",
		Sure = math.clamp(readable(entry.Worst.Strength) or 0, 0, 1),
		HalfLife = Score.Families[info.Family].HalfLife,
		IsCleared = entry.IsCleared,
		Points = round(entry.Points),
		Left = round(entry.Left),
		Counted = isCounted,
		Why = if isCounted then nil else WHY[entry.Verdict],
		Outcome = entry.Outcome,
	}
end

--- Reads what is saved about somebody's last kick, unless it was a moment ago. Yields.
function Staff.LoadSaved(userId: number)
	local known = saved[userId]
	if known and os.clock() - known.At < SAVED_SECONDS then
		return
	end
	-- Not for just any ID that somebody sends.
	if not Players:GetPlayerByUserId(userId) and not Score.Find(userId) then
		return
	end
	local ok, record = Moderation.GetRecord(userId)
	if ok then
		saved[userId] = { Kick = record.AntiCheat, At = os.clock() }
	end
end

--- Everything about one player in this server, or who left it less than 30 minutes ago.
function Staff.GetDetails(reader: Player, userId: number): Views.Details
	local player = Players:GetPlayerByUserId(userId)
	local record = Score.Find(userId)
	local details: Views.Details = {
		IsOn = Settings.AntiCheat.Enabled,
		UserId = userId,
		Problem = nil,
		Person = nil,
		Families = getFamilies(),
		HistoryStep = Score.HISTORY_STEP,
		Timeline = {},
		ToNotice = nil,
		ToRemoval = nil,
		ToldAt = Notices.GetToldAt(userId),
		Cleared = if record then record.Cleared else nil,
		Frozen = 0,
		Allowed = {},
		Exempt = nil,
		LastRemoval = nil,
		Device = nil,
		Replays = if Permissions.Has(reader, Replay.VIEW) and Replay.IsOn()
			then Replay.List(reader, userId)
			else nil,
	}
	if not details.IsOn then
		details.Problem = "The anti-cheat is turned off in the settings of this game."
		return details
	elseif not player and not record then
		details.Problem = "They aren't here, and nothing is known about them in this server."
		return details
	end

	if record then
		details.Person = describePerson(reader, record)
		local entries = table.clone(record.Entries)
		table.sort(entries, function(a: Score.Entry, b: Score.Entry)
			return if a.Until ~= b.Until then a.Until > b.Until else a.Id > b.Id
		end)
		for index = 1, math.min(#entries, MAX_TIMELINE) do
			table.insert(details.Timeline, describeEvent(entries[index]))
		end
		local _, _, frozen = Score.Sum(record)
		details.Frozen = round(frozen)
	elseif player then
		details.Person = {
			UserId = userId,
			Name = player.Name,
			DisplayName = player.DisplayName,
			IsHere = true,
			Total = 0,
			Families = {},
			Trend = "steady" :: Views.Trend,
			History = {},
			Seen = 0,
			Latest = nil,
			LatestAt = nil,
			Notice = 0,
			Removal = if Actions.IsPossible() then 0 else nil,
			Back = 0,
			Held = 0,
			AllowedUntil = getAllowedUntil(userId),
			CanManage = canManage(reader, userId),
		}
	end
	details.ToNotice, details.ToRemoval = toNotice(record), toRemoval(record)
	if player then
		if Score.IsExempt(player) then
			details.Exempt = "Config.AntiCheat.Exempt names them or their role, so nothing is looked at."
		end
		details.Allowed = Movement.Describe(player)
		local device = Beat.GetState(player)
		if device.Status ~= "off" then
			details.Device = describeDevice(device)
		end
	end
	local allowance = allowances[userId]
	if allowance and getAllowedUntil(userId) then
		table.insert(
			details.Allowed,
			1,
			`Movement checks are off for another {describeMinutes(allowance.Until - os.time())}, by {allowance.By}`
		)
	end
	local kick = if saved[userId] then saved[userId].Kick else nil
	if kick then
		details.LastRemoval = { Code = kick.Code, At = kick.At }
	end
	return details
end

-- What staff can do

--- Takes a player's points away and lets go of them.
function Staff.Clear(player: Player, by: Player)
	Score.Clear(player, by.Name)
	Notices.Forget(player.UserId)
	Movement.Release(player)
	Notices.Note(player, "Speed", `score cleared by {by.Name}`)
end

local function applyAllowance(player: Player)
	local allowance = allowances[player.UserId]
	if allowance and allowance.Until > os.time() then
		Movement.Allow(
			player,
			"staff",
			{ Any = true, FreeAir = true, Walls = true },
			`Allowed by {allowance.By}`
		)
		Movement.Release(player)
	end
end

--- Turns the movement checks off for a player for so many minutes, or on again with 0. Returns whether they were
--- off before.
function Staff.Allow(player: Player, minutes: number, by: Player): boolean
	local userId = player.UserId
	local wasAllowed = getAllowedUntil(userId) ~= nil
	if minutes <= 0 then
		allowances[userId] = nil
		Movement.Revoke(player, "staff")
		if wasAllowed then
			Notices.Note(player, "Speed", `movement checks turned on again by {by.Name}`)
		end
		return wasAllowed
	end
	local allowance: Allowance = { Until = os.time() + math.ceil(minutes * 60), By = by.Name }
	allowances[userId] = allowance
	applyAllowance(player)
	Notices.Note(player, "Speed", `movement checks off for {Duration.Format(minutes * 60)} by {by.Name}`)
	task.delay(minutes * 60, function()
		-- It may have been changed since, or they may have left and come back.
		if allowances[userId] == allowance then
			allowances[userId] = nil
			local now = Players:GetPlayerByUserId(userId)
			if now then
				Movement.Revoke(now, "staff")
			end
		end
	end)
	return wasAllowed
end

Players.PlayerAdded:Connect(applyAllowance)

-- Live updates

--- A number that changes when a view has to be sent soon.
local function getChanges(follower: Follower, view: View): number
	if view == "Details" then
		local record = Score.Find(follower.UserId)
		return (if record then record.Revision + 1 else 0)
			+ (getAllowedUntil(follower.UserId) or 0)
			+ Replay.GetNewest(follower.UserId)
	elseif view == "People" then
		local total = 0
		for userId, record in Score.GetRecords() do
			total += record.Revision + 1 + (getAllowedUntil(userId) or 0)
		end
		return total
	end
	return 0
end

local function build(player: Player, follower: Follower, view: View): any
	if view == "Overview" then
		return Staff.GetOverview(player)
	elseif view == "People" then
		return Staff.GetPeople(player, follower.Everyone)
	end
	return Staff.GetDetails(player, follower.UserId)
end

--- Sends a follower what changed since the last time. Returns whether they still follow anything.
local function look(player: Player, follower: Follower): boolean
	if player.Parent ~= Players or not Permissions.Has(player, Staff.VIEW) then
		return false
	end
	local update: { [string]: any } = {}
	local now = os.clock()
	for view in follower.Views do
		local changes = getChanges(follower, view)
		if changes == follower.Changes[view] and now - follower.SentAt[view] < FADE_SECONDS then
			continue
		end
		follower.Changes[view], follower.SentAt[view] = changes, now
		local data = build(player, follower, view)
		local text = HttpService:JSONEncode(data)
		if text ~= follower.Sent[view] then
			follower.Sent[view] = text
			update[view] = data
		end
	end
	if next(update) then
		Network.Push(player, "anticheat", update :: Views.Update)
	end
	return next(follower.Views) ~= nil
end

local function startLooking()
	if isLooking then
		return
	end
	isLooking = true
	task.spawn(function()
		while next(followers) do
			task.wait(LOOK_SECONDS)
			for player, follower in table.clone(followers) do
				local ok, result = pcall(look, player, follower)
				if not ok then
					warn(`[Keystone] The anti-cheat page could not be kept up to date: {result}`)
				end
				if not ok or not result then
					followers[player] = nil
				end
			end
		end
		isLooking = false
	end)
end

--- Gives a view to somebody who may see it. Unless isFollowing is false they get an "anticheat" message whenever it
--- changes from then on, until they leave, lose the permission or ask for it with false. For each view there is
--- one: the latest player for Details, and the latest choice for People.
function Staff.Read(
	player: Player,
	view: View,
	isFollowing: boolean,
	options: { UserId: number?, Everyone: boolean? }
): any
	local follower = followers[player]
	if not follower then
		follower = {
			Sent = {},
			SentAt = {},
			Changes = {},
			Everyone = false,
			UserId = 0,
			Views = {},
		}
	end
	-- Reading once about somebody else must not change what is followed.
	local own = if isFollowing then follower else table.clone(follower)
	own.UserId = options.UserId or own.UserId
	own.Everyone = if options.Everyone ~= nil then options.Everyone else own.Everyone
	local data = build(player, own, view)
	if isFollowing and player.Parent == Players then
		follower.Views[view] = true
		follower.Sent[view] = HttpService:JSONEncode(data)
		follower.SentAt[view] = os.clock()
		follower.Changes[view] = getChanges(follower, view)
		followers[player] = follower
		startLooking()
	elseif followers[player] then
		follower.Views[view] = nil :: any
	end
	return data
end

Players.PlayerRemoving:Connect(function(player)
	followers[player] = nil
end)

return Staff
