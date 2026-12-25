--!strict
--[[
	Learns what is normal in this place, and decides from that whether a check may act.

	Most checks only count at first. One is armed once enough long-standing players have played for long enough
	without setting it off. What many of them do is how the game works, and never counts against anyone. What a few
	do is a question for the owner, and doesn't count until it is answered. See Learning for the numbers.

	A check that suddenly goes off for many players at once is suspended in this server, since that is more likely
	a mistake of ours, or something new in the game, than so many cheaters. A few accounts that were made for it can't
	do that to a check: only those count who are here, have played for a while and don't have a new account.

	What is learned is saved for the place, in anticheat/<PlaceId>, and has nothing about single players in it.

	Everything that finds something uses this module, so it can't use any of those. They tell it what it needs.
]]

local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

local Server = script.Parent.Parent
local Bus = require(Server.Bus)
local Checks = require(script.Parent.Checks)
local Learning = require(script.Parent.Learning)
local Marks = require(script.Parent.Marks)
local Saved = require(Server.Saved)
local Settings = require(Server.Settings)
local Signal = require(Server.Parent.Shared.Signal)
local Store = require(Server.Store)
local Types = require(script.Parent.Types)

type CheckId = Types.CheckId
type Mode = Types.Mode

--- What the experience's own scripts say is normal, such as the top speed of a sprint.
export type Normal = { Speed: number?, JumpHeight: number? }

--- What becomes of an incident. Only "counted" ones give points and may lead to anything.
---   off        the check is turned off
---   watched    the check only counts here, by its mode or because it can't work
---   learning   the check isn't armed yet
---   normal     it is how the game works
---   asked      only the owner can tell, and hasn't yet
---   suspended  the check went off for too many players at once
export type Verdict = "counted" | "off" | "watched" | "learning" | "normal" | "asked" | "suspended"

--- Something about a check that those who may configure the anti-cheat should know. Players are those for whom it went
--- off when it was suspended.
export type News = {
	Check: CheckId,
	Kind: "question" | "learned" | "suspended",
	Text: string,
	Players: { Player }?,
}

--- Progress of a check that is still learning.
export type Progress = {
	Teachers: number,
	TeachersNeeded: number,
	Seconds: number,
	SecondsNeeded: number,
	--- After a new version of the place, when it only has to show that it still fits.
	IsRecheck: boolean,
}

--- What one player did in this server, per check.
type Taught = {
	--- Seconds of their play that are used up, by teaching or because the check was armed.
	Seconds: number,
	--- Incidents by bin: all of them, those that were looked at, and how many of those were taught.
	Counts: Learning.Counts,
	Told: Learning.Counts,
	Taught: Learning.Counts,
}
type Session = {
	Active: number,
	Checks: { [CheckId]: Taught },
	--- Bin of their top speed in a vehicle, and the one that was taught.
	Top: string?,
	ToldTop: string?,
}
type Suspension = { Until: number, Times: { number } }
type Edit = (document: Learning.Document) -> ()

local Calibration = {}

--- Fires with what those who may configure the anti-cheat should be told.
Calibration.Told = Signal.new() :: Signal.Signal<News>

--- Who teaches: how long they have to be active, how old their account is in days, and the score they stay below.
local TEACHER_SECONDS = 1200
local TEACHER_AGE = 30
local TEACHER_SCORE = 15

--- Incidents of one kind that one player may teach at once, and for each hour. A single one who sets off a check all
--- the time would otherwise keep it from ever being armed.
local MOST_AT_ONCE = 3
local MOST_PER_HOUR = 3

--- When many players set off a check at once: how many, which part of the server, and within how many seconds. They have
--- to be as old as teachers, and active for so many seconds here. Of the checks that no honest player is known to set off
--- it takes more. What a developer's scripts report isn't among those, nor that devices are silent: a change of the game
--- can do that to everyone.
local MASS_PLAYERS = 3
local MASS_PLAYERS_SURE = 5
local MASS_SHARE = 0.2
local MASS_SECONDS = 600
local MASS_ACTIVE = 180
local SURE: { [CheckId]: boolean } =
	{ Invalid = true, Arguments = true, Direction = true, Flood = true, Decoy = true }
--- How many it takes, and which part of the server, whoever they are. A mistake shows at once in a new server, or in a
--- game that nobody has known for long.
local CROWD_PLAYERS = 6
local CROWD_SHARE = 0.5
--- How long it is suspended then, and how long from the second time in a day on.
local SUSPEND_SECONDS = 1800
local SUSPEND_AGAIN_SECONDS = 21600
local DAY = 86400

local LESSON_SECONDS = 60
--- Every server saves to the same key, so they wait for a random time in between.
local MIN_SAVE_SECONDS = 300
local MAX_SAVE_SECONDS = 900
--- The most active seconds that one call may add, so that a mistake elsewhere can't make teachers.
local MAX_NOTED_SECONDS = 60

--- What teachers did, in the question for the owner.
local HABITS: { [CheckId]: string } = {
	Rise = "went up higher than a jump does",
	Hover = "stayed in the air",
	Step = "got onto much higher floors at once",
	Teleport = "were somewhere else at once",
	Walls = "went through walls",
	Fling = "spun and threw others",
	Reach = "used things from further away than you allow",
	Rate = "sent more requests than you allow",
	ServerErrors = "caused errors with unusual values",
	Tools = "held several tools at once",
}

local KEY = `anticheat/{game.PlaceId}`

local normal: Normal = {}
local kept: { [CheckId]: string } = {}
local suspended: { [CheckId]: Suspension } = {}
--- By check: when each player set it off last, by user ID.
local hits: { [CheckId]: { [number]: number } } = {}
--- Incidents by check and hour of os.clock.
local incidents: { [CheckId]: { [number]: number } } = {}

--- What is known now, which is what was saved and the edits that weren't yet.
local document = Learning.new()
local edits: { Edit } = {}
--- What was taught since the last edit, so that there aren't thousands of those.
local lessons: { [CheckId]: Learning.Lesson } = {}
local vehicleTops: { [string]: { number } } = {}
local isSaving = false
--- Goes up when something was saved, so that an older read is thrown away.
local revision = 0

local sessions: { [Player]: Session } = {}
--- By user ID: what somebody already counted for in this server, so that rejoining doesn't make another teacher.
--- "Speed" is that they are among its teachers, and "Speed 6" that they are for its bin 6.
local known: { [number]: { [string]: boolean } } = {}
local readScore: (player: Player, without: CheckId) -> number = function(_: Player, _: CheckId)
	return 0
end

--- Whether a check has to learn. The others are armed from the start, or may not act: never, or not before they were
--- tried in Roblox. Until then what they find may be our own mistake, and nobody could say whether it is part of the game.
local function learns(check: CheckId): boolean
	return not Checks.All[check].ArmedFromStart and Checks.IsAtLeast(Checks.GetLimit(check), "notice")
end

--- The mode a check has here now: from ;acmode, else from the settings, else its own, and never stricter than what it
--- may have.
function Calibration.GetMode(check: CheckId): Mode
	return Checks.Clamp(
		check,
		document.Modes[check] or Settings.AntiCheat.Checks[check] or Checks.All[check].Mode
	)
end

--- Whether a check has earned to act in this place, or was armed by hand.
function Calibration.IsArmed(check: CheckId): boolean
	local entry = Checks.All[check]
	if kept[check] or entry.MaxMode == "watch" then
		return false
	end
	return entry.ArmedFromStart
		or document.ByHand[check] == true
		or Learning.IsArmed(document, check, game.PlaceVersion)
end

local function isSuspended(check: CheckId): boolean
	local suspension = suspended[check]
	return suspension ~= nil and suspension.Until > os.clock()
end

--- Whether a check may do this much here and now: it is armed, isn't suspended, and its mode goes this far. Ask
--- before every action, with "correct" for undoing something and "kick" for a kick.
function Calibration.Allows(check: CheckId, mode: Mode): boolean
	-- Until it is known what the creator saved, which can be that this check is off, it only tells staff.
	return Settings.AntiCheat.Enabled
		and (Saved.IsSettled() or Checks.IsAtLeast("notice", mode))
		and Calibration.IsArmed(check)
		and not isSuspended(check)
		and Checks.IsAtLeast(Calibration.GetMode(check), mode)
end

--- What becomes of an incident with this band.
function Calibration.Judge(check: CheckId, band: number?): Verdict
	local mode = Calibration.GetMode(check)
	if mode == "off" then
		return "off"
	elseif kept[check] or mode == "watch" then
		return "watched"
	elseif Learning.IsNormal(document, check, band) then
		return "normal"
	elseif Learning.IsOpen(document, check, band) and not document.ByHand[check] then
		-- Whoever armed it by hand has decided already.
		return "asked"
	elseif not Calibration.IsArmed(check) then
		return "learning"
	end
	return if isSuspended(check) then "suspended" else "counted"
end

--- Whether this is how the game works, which it is when many trusted players share it or the owner said so. For
--- Speed the band is the one of the incident. Without a band: whether the check as a whole is normal, such as
--- Rise in a place with launch pads or Tools in one that lets people hold several.
function Calibration.IsNormal(check: CheckId, band: number?): boolean
	return Learning.IsNormal(document, check, band)
end

--- Lets this module ask for a player's points without those of one check. Score sets it. Somebody whose incidents
--- should never teach anything has infinitely many.
function Calibration.UseScores(reader: (player: Player, without: CheckId) -> number)
	readScore = reader
end

--- Whether a player's incidents say something about the game rather than about them: they have played for 20
--- minutes, their account is 30 days old, and their score without this check is low.
function Calibration.IsTeacher(player: Player, check: CheckId): boolean
	local session = sessions[player]
	return session ~= nil
		and session.Active >= TEACHER_SECONDS
		and player.AccountAge >= TEACHER_AGE
		and readScore(player, check) < TEACHER_SCORE
end

--- What WalkSpeed is multiplied with for the fastest honest speed, from 1.12 to 1.6.
function Calibration.GetFactor(): number
	return Learning.GetFactor(document)
end

local function getSession(player: Player): Session?
	if player.Parent ~= Players then
		return nil
	end
	local current = sessions[player]
	if current then
		return current
	end
	local session: Session = { Active = 0, Checks = {} }
	sessions[player] = session
	return session
end

local function getTaught(session: Session, check: CheckId): Taught
	local taught = session.Checks[check]
	if not taught then
		taught = { Seconds = 0, Counts = {}, Told = {}, Taught = {} }
		session.Checks[check] = taught
	end
	return taught
end

--- Counts an incident of a check that isn't armed. Only Score calls this, for incidents that it was given.
function Calibration.Observe(player: Player, check: CheckId, band: number?)
	local session = getSession(player)
	if session and learns(check) and not kept[check] then
		local counts = getTaught(session, check).Counts
		local bin = Learning.GetBin(band)
		counts[bin] = (counts[bin] or 0) + 1
	end
end

--- Counts an incident for the numbers that staff see. Only Score calls this, for every one.
function Calibration.CountIncident(check: CheckId)
	local hours = incidents[check] or {}
	incidents[check] = hours
	local hour = os.clock() // 3600
	hours[hour] = (hours[hour] or 0) + 1
	hours[hour - 24] = nil :: any
end

--- Those who are here and have set off a check lately, when they are too many to be cheaters, by name. Or nil.
local function findMass(check: CheckId, recent: { [number]: number }, now: number): { Player }?
	local all: { Player }, settled: { Player } = {}, {}
	for userId, at in recent do
		local player = Players:GetPlayerByUserId(userId)
		if now - at > MASS_SECONDS then
			recent[userId] = nil :: any
		elseif player then
			table.insert(all, player)
			local session = sessions[player]
			if session and session.Active >= MASS_ACTIVE and player.AccountAge >= TEACHER_AGE then
				table.insert(settled, player)
			end
		end
	end
	local here = #Players:GetPlayers()
	local isSure = SURE[check] == true
	local mass: { Player }? = nil
	if #settled >= (if isSure then MASS_PLAYERS_SURE else MASS_PLAYERS) and #settled >= here * MASS_SHARE then
		mass = settled
	elseif not isSure and #all >= CROWD_PLAYERS and #all >= here * CROWD_SHARE then
		mass = all
	end
	if mass then
		table.sort(mass, function(a: Player, b: Player)
			return a.Name < b.Name
		end)
	end
	return mass
end

--- Tells that an incident is about to count against a player, which suspends the check when it does for too many
--- of them. Only Score calls this.
function Calibration.NoteHit(player: Player, check: CheckId)
	local now = os.clock()
	local recent = hits[check] or {}
	hits[check] = recent
	recent[player.UserId] = now
	local mass = findMass(check, recent, now)
	if not mass or isSuspended(check) then
		return
	end

	hits[check] = nil
	local times = { now }
	for _, at in if suspended[check] then suspended[check].Times else {} do
		if now - at < DAY then
			table.insert(times, at)
		end
	end
	local isFirst = #times == 1
	suspended[check] =
		{ Until = now + (if isFirst then SUSPEND_SECONDS else SUSPEND_AGAIN_SECONDS), Times = times }
	local name = Checks.All[check].Name
	Calibration.Told:Fire({
		Check = check,
		Kind = "suspended",
		Text = `"{name}" went off for {#mass} players within 10 minutes{if isFirst
			then ""
			else ", and not for the first time today"}. That is more likely a mistake, so it does nothing in this server for {if isFirst
			then "30 minutes"
			else "6 hours"}. If they were all cheating, ;acmode {string.lower(check)} on ends that.`,
		Players = mass,
	})
end

--- Tells that a player was active for so many more seconds. Movement does, now and then.
function Calibration.NoteActive(player: Player, seconds: number)
	local session = getSession(player)
	if session and seconds > 0 then
		session.Active += math.min(seconds, MAX_NOTED_SECONDS)
	end
end

--- Tells of the speed of somebody in a seat, in studs per second.
function Calibration.NoteVehicle(player: Player, speed: number)
	local session = getSession(player)
	if session and speed > 0 and speed < math.huge then
		local bin = Learning.GetVehicleBin(speed)
		if not session.Top or (tonumber(bin) :: number) > (tonumber(session.Top) :: number) then
			session.Top = bin
		end
	end
end

--- The fastest that anything with seats goes here, from 100 to 1000. 500 while that isn't known.
function Calibration.GetVehicleSpeed(): number
	return Learning.GetVehicleSpeed(document)
end

--- Sets what the experience's own scripts say is normal. Fields that are left out are forgotten.
function Calibration.SetNormal(new: Normal)
	normal = table.clone(new)
end

function Calibration.GetNormal(): Normal
	return normal
end

--- Keeps a check on watch for as long as this server runs, whatever it learned. The reason is shown to staff.
--- For checks that notice that they can't work here.
function Calibration.KeepOnWatch(check: CheckId, reason: string)
	kept[check] = if string.find(reason, "%.$") then reason else `{reason}.`
end

-- For staff

--- How fast a band is for somebody with the place's own WalkSpeed.
local function toSpeed(band: number): string
	return string.format("%.0f", band * StarterPlayer.CharacterWalkSpeed)
end

--- What teachers did, by the bin it is in: "moved at about 24 studs/s".
local function describeHabit(check: CheckId, bin: string): string
	local band = Learning.GetBand(bin)
	if band then
		return `moved at about {toSpeed(band)} studs/s`
	end
	return HABITS[check] or `set off "{Checks.All[check].Name}"`
end

--- What the owner is asked about a check, or nil when there is nothing to ask.
function Calibration.GetQuestion(check: CheckId): string?
	local bin = Learning.GetQuestion(document, check)
	if not bin then
		return nil
	end
	local count = Learning.Get(document, check).Shared[bin] or 0
	local who = if count > 0 then `{count} trusted players` else "Several trusted players"
	local allowed = if Learning.GetBand(bin) then `; allowed is {toSpeed(Calibration.GetFactor())}` else ""
	return `{who} {describeHabit(check, bin)}{allowed}. Feature of your game, or cheating?`
end

--- How far a check is with learning, or nil when it doesn't have to.
function Calibration.GetProgress(check: CheckId): Progress?
	if not learns(check) or kept[check] or Calibration.IsArmed(check) then
		return nil
	end
	local entry = Learning.Get(document, check)
	local fresh = entry.Fresh
	local isRecheck = entry.ArmedFor ~= nil
	return {
		Teachers = entry.Teachers,
		TeachersNeeded = Learning.TEACHERS,
		Seconds = if not isRecheck
			then entry.Seconds
			elseif fresh and fresh.Version == game.PlaceVersion then fresh.Seconds
			else 0,
		SecondsNeeded = if isRecheck then Learning.FRESH_SECONDS else Learning.SECONDS,
		IsRecheck = isRecheck,
	}
end

--- Unix time at which a suspension ends, or nil.
function Calibration.GetSuspendedUntil(check: CheckId): number?
	if not isSuspended(check) then
		return nil
	end
	return math.ceil(os.time() + suspended[check].Until - os.clock())
end

--- Why a check can't act, when that isn't because it is still learning.
local function getReason(check: CheckId): string?
	local entry = Checks.All[check]
	if kept[check] then
		return kept[check]
	elseif entry.MaxMode == "watch" then
		return "This looks the same for honest players on a bad connection, so it only ever counts."
	end
	local limit = Checks.GetLimit(check)
	if limit ~= entry.MaxMode and Checks.IsAtLeast("watch", limit) then
		return "It hasn't been tried in Roblox yet, so it only counts for now."
	elseif Learning.IsNormal(document, check) then
		return `Trusted players {describeHabit(check, "")}, and somebody answered that it is part of your game.`
	end
	if learns(check) and not Calibration.IsArmed(check) then
		local learned = Learning.Get(document, check)
		if
			learned.Teachers >= Learning.TEACHERS
			and learned.Seconds >= Learning.SECONDS
			and not learned.ArmedFor
		then
			local rate = Learning.GetRate(document, check)
			return `It goes off {string.format("%.1f", rate)} times an hour for trusted players, so it can't tell them from cheaters here.`
		end
	end
	return nil
end

--- Where a check stands, for staff.
function Calibration.GetStatus(check: CheckId): Types.CheckStatus
	local total = 0
	local hour = os.clock() // 3600
	for at, count in incidents[check] or {} do
		if hour - at < 24 then
			total += count
		end
	end
	return {
		Check = check,
		Mode = Calibration.GetMode(check),
		Armed = Calibration.IsArmed(check),
		Teachers = Learning.Get(document, check).Teachers,
		TeachersNeeded = Learning.TEACHERS,
		Incidents = total,
		Suspended = isSuspended(check),
		Reason = getReason(check),
		Question = Calibration.GetQuestion(check),
	}
end

--- Whether ;acmode changed a check: its mode, or that it was armed by hand.
function Calibration.IsChanged(check: CheckId): boolean
	return document.Modes[check] ~= nil or document.ByHand[check] == true
end

-- Saving

--- Takes over what was read, and adds what isn't in it yet.
local function adopt(saved: any)
	document = Learning.Read(saved)
	for _, edit in edits do
		edit(document)
	end
	-- What was taught since the last edit isn't one yet.
	for check, lesson in lessons do
		Learning.Teach(document, check, lesson, game.PlaceVersion)
	end
	Learning.TeachVehicles(document, vehicleTops)
end

--- Writes down everything that wasn't yet. Returns whether it worked. Yields.
local function save(): boolean
	while isSaving do
		task.wait(0.1)
	end
	if next(lessons) or next(vehicleTops) then
		local taught, tops = lessons, vehicleTops
		lessons, vehicleTops = {}, {}
		table.insert(edits, function(target)
			for check, lesson in taught do
				Learning.Teach(target, check, lesson, game.PlaceVersion)
			end
			Learning.TeachVehicles(target, tops)
		end)
	end
	if #edits == 0 then
		return true
	end

	isSaving = true
	local batch = table.clone(edits)
	local ok, saved = Store.Update(KEY, function(current)
		local latest = Learning.Read(current)
		for _, edit in batch do
			edit(latest)
		end
		return latest
	end)
	isSaving = false
	if not ok then
		return false
	end
	edits = table.move(edits, #batch + 1, #edits, 1, {})
	revision += 1
	adopt(saved)
	return true
end

--- Reads what other servers saved. Yields.
local function load(): boolean
	local before = revision
	local ok, saved = Store.Get(KEY)
	-- What was saved here in the meantime is newer than what was read, and already in use.
	if ok and revision == before and not isSaving then
		adopt(saved)
	end
	return ok
end

--- Changes what is saved, here at once and then for every server. Returns whether it could be saved. Yields.
local function change(edit: Edit): boolean
	table.insert(edits, edit)
	edit(document)
	local ok = save()
	if ok then
		task.spawn(Bus.Send, "anticheat", { PlaceId = game.PlaceId })
	end
	return ok
end

--- Sets the mode of a check in this place, or with nil goes back to what Config says and to what was learned.
--- Ends its suspension. The mode has to be one that the check may have. Returns whether it could be saved, since
--- it only applies to this server otherwise. Yields.
function Calibration.SetMode(check: CheckId, mode: Mode?): boolean
	suspended[check] = nil
	return change(function(target)
		target.Modes[check] = mode :: any
		if not mode then
			target.ByHand[check] = nil
		end
	end)
end

--- The mode that ;acmode gave a check in this place, or nil.
function Calibration.GetOwnMode(check: CheckId): Mode?
	return document.Modes[check]
end

--- Forgets what ;acmode set for some checks in this place, because the settings say something newer. What was learned
--- or armed by hand stays. Yields.
function Calibration.ForgetModes(checks: { CheckId }): boolean
	return change(function(target)
		for _, check in checks do
			target.Modes[check] = nil
		end
	end)
end

--- Arms a check in this place without waiting for it to learn, and ends its suspension. Yields like SetMode.
function Calibration.Arm(check: CheckId): boolean
	suspended[check] = nil
	return change(function(target)
		target.ByHand[check] = true
	end)
end

--- Answers the question about a check. Also takes back what was learned without asking, when the owner says that it
--- is cheating. Returns what was answered, such as "moved at about 24 studs/s", or nil when there was no question,
--- and whether it could be saved. Yields.
function Calibration.Answer(check: CheckId, answer: Learning.Answer): (string?, boolean)
	local bin = Learning.GetQuestion(document, check)
		or (if answer == "cheat" then Learning.GetHabit(document, check) else nil)
	if not bin then
		return nil, false
	end
	local found = bin
	return describeHabit(check, found),
		change(function(target)
			Learning.Answer(target, check, found, answer)
		end)
end

--- Notes that somebody was asked about a check, so that no other server does it again.
function Calibration.NoteAsked(check: CheckId)
	local bin = Learning.GetQuestion(document, check)
	if bin then
		local function edit(target: Learning.Document)
			local entry = target.Checks[check]
			if entry and entry.Open[bin] ~= nil then
				entry.Open[bin] = true
			end
		end
		edit(document)
		table.insert(edits, edit)
	end
end

--- The checks with a question that nobody was asked yet.
function Calibration.GetUnasked(): { CheckId }
	local checks: { CheckId } = {}
	for check in Checks.All do
		local bin = Learning.GetQuestion(document, check)
		if bin and Learning.Get(document, check).Open[bin] == false then
			table.insert(checks, check)
		end
	end
	table.sort(checks)
	return checks
end

-- Players' devices

--- Stays that say something about how often devices are silent here, and the part of them that may have been.
local MIN_SESSIONS = 200
local MAX_SILENT = 0.001

--- Whether the scripts on players' devices are used in this place. Only ;acmode client off says no.
function Calibration.IsClientOn(): boolean
	return document.Client
end

--- Turns the scripts on players' devices on or off in this place, for every server. Returns whether it could be saved.
--- Yields.
function Calibration.SetClient(isOn: boolean): boolean
	return change(function(target)
		target.Client = isOn
	end)
end

--- Counts the stay of a player whose device answered, and whether it was silent for minutes while they played.
function Calibration.NoteSession(wasSilent: boolean)
	local function edit(target: Learning.Document)
		Learning.NoteSession(target, game.PlaceVersion, wasSilent)
	end
	edit(document)
	table.insert(edits, edit)
end

--- Whether devices answered in earlier servers of this version of the place.
function Calibration.HasSessions(): boolean
	return document.Sessions.Version == game.PlaceVersion
		and document.Sessions.Total > document.Sessions.Silent
end

--- Whether enough people have played this version of the place, and so few devices were silent, that it means something
--- when one is.
function Calibration.IsSilenceRare(): boolean
	local stays = document.Sessions
	return stays.Version == game.PlaceVersion
		and stays.Total >= MIN_SESSIONS
		and stays.Silent < stays.Total * MAX_SILENT
end

-- Learning

--- Adds a lesson to what is known and to what will be saved. Tells staff when it changed something.
local function teach(check: CheckId, lesson: Learning.Lesson)
	local question, habit = Learning.GetQuestion(document, check), Learning.GetHabit(document, check)
	Learning.Teach(document, check, lesson, game.PlaceVersion)
	local waiting = lessons[check] or Learning.newLesson()
	lessons[check] = waiting
	waiting.Teachers += lesson.Teachers
	waiting.Seconds += lesson.Seconds
	for bin, count in lesson.Counts do
		waiting.Counts[bin] = (waiting.Counts[bin] or 0) + count
	end
	for bin, count in lesson.Shared do
		waiting.Shared[bin] = (waiting.Shared[bin] or 0) + count
	end
	local waitingMarks = waiting.Marks or {}
	waiting.Marks = waitingMarks
	for name, marks in lesson.Marks or {} do
		local list = waitingMarks[name] or {}
		waitingMarks[name] = list
		table.move(marks, 1, #marks, #list + 1, list)
	end

	local name = Checks.All[check].Name
	local newHabit = Learning.GetHabit(document, check)
	if newHabit and newHabit ~= habit then
		Calibration.Told:Fire({
			Check = check,
			Kind = "learned",
			Text = `"{name}": many trusted players {describeHabit(check, newHabit)}, so that is allowed now. If it isn't part of your game, run ;acanswer {string.lower(
				check
			)} cheat.`,
		})
	end
	local text = Calibration.GetQuestion(check)
	if text and not question then
		Calibration.Told:Fire({ Check = check, Kind = "question", Text = text })
	end
end

--- What a player adds to a check since the last time, or nil when that is nothing. Marks it as used.
local function takeLesson(player: Player, session: Session, check: CheckId): Learning.Lesson?
	local taught = getTaught(session, check)
	if Calibration.IsArmed(check) or kept[check] then
		-- Nobody counted what they did in this time, so it can't be used as time without incidents either.
		taught.Seconds = session.Active
		taught.Told = table.clone(taught.Counts)
		return nil
	end
	if not Calibration.IsTeacher(player, check) or session.Active <= taught.Seconds then
		return nil
	end
	local lesson = Learning.newLesson()
	local marks: { [string]: { number } } = {}
	lesson.Marks = marks
	local mark = Marks.Of(player.UserId)
	lesson.Seconds = math.floor(session.Active - taught.Seconds)
	taught.Seconds += lesson.Seconds
	local own = known[player.UserId] or {}
	known[player.UserId] = own
	if not own[check] then
		own[check] = true
		marks[Learning.TEACHER] = { mark }
	end
	for bin, count in taught.Counts do
		if count > (taught.Told[bin] or 0) then
			local before = taught.Taught[bin] or 0
			local most = MOST_AT_ONCE + math.floor(MOST_PER_HOUR * session.Active / 3600)
			local new = math.clamp(count - (taught.Told[bin] or 0), 0, math.max(0, most - before))
			taught.Told[bin], taught.Taught[bin] = count, before + new
			if new > 0 then
				lesson.Counts[bin] = new
			end
		end
		for _, middle in Learning.GetNeighbours(bin) do
			local times = 0
			for _, near in Learning.GetNeighbours(middle) do
				times += taught.Counts[near] or 0
			end
			local id = `{check} {middle}`
			if times >= Learning.HABIT and not own[id] then
				own[id] = true
				marks[middle] = { mark }
			end
		end
	end
	return lesson
end

local function learn()
	for player, session in sessions do
		for check in Checks.All do
			local lesson = if learns(check) then takeLesson(player, session, check) else nil
			if lesson then
				teach(check, lesson)
			end
		end
		-- Any check will do for whether they can be trusted, and no single one is about vehicles.
		if session.Top and session.Top ~= session.ToldTop and Calibration.IsTeacher(player, "Speed") then
			session.ToldTop = session.Top
			local tops = { [session.Top] = { Marks.Of(player.UserId) } }
			Learning.TeachVehicles(document, tops)
			local list = vehicleTops[session.Top] or {}
			vehicleTops[session.Top] = list
			table.insert(list, tops[session.Top][1])
		end
	end
end

--- Starts reading what earlier servers of this place learned, and saving what this one does. Doesn't wait for it.
function Calibration.Start()
	Bus.On("anticheat", function(payload)
		if type(payload) == "table" and payload.PlaceId == game.PlaceId then
			load()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
	task.spawn(function()
		while not load() do
			task.wait(MIN_SAVE_SECONDS)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(LESSON_SECONDS)
			learn()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(math.random(MIN_SAVE_SECONDS, MAX_SAVE_SECONDS))
			-- A message from another server may have been lost, so this also reads when there is nothing to save.
			if #edits == 0 and next(lessons) == nil and next(vehicleTops) == nil then
				load()
			else
				save()
			end
		end
	end)
	game:BindToClose(function()
		save()
	end)
end

return Calibration
