--!strict
--[[
	What it means when scripts on a device don't answer, and what to do about it.

	Only an answer whose tag is right counts as one, once for each script and round. Nothing counts while the player
	isn't doing anything: a phone in the background answers nothing. But a question stays open until there is an answer,
	so standing still while it arrives doesn't help.

	Whatever stops answering is sent again first, since games clear PlayerGui and connections stall. A script that has
	worked on a device, but whose new copies start and then stop without a single answer, is being blocked. One that never
	worked there may not be able to. That says nothing about anyone, unless another one did work: see GetNeverRan.

	  Link, Body   blocked after two such copies: 6 points, or 10 when two or more scripts are
	  Engine       sent again once, then left out: Actors may not work on the device
	  Face         sent again three times, then left out: a game that clears PlayerGui takes it first
	  all of them  silence, see Liveness.IsSilent

	The first copy that stops outside of PlayerGui counts for none of this, see Hiding and NoteStay.

	This only works things out. Beat asks and sends, and tells the score.
]]

local Types = require(script.Parent.Parent.Types)
local Verify = require(script.Parent.Verify)

type Slot = Types.Slot

export type Part = {
	--- Questions in a row without an answer, while the player was active or before they were again.
	Misses: number,
	--- State.Seconds when the oldest question that isn't answered yet became late. Nil when there is none.
	OwedFrom: number?,
	--- When it last answered. Nil while it never did in this visit.
	AnsweredAt: number?,
	--- Copies that failed since it last worked for long.
	Failed: number,
	--- New copies in a row that started and then stopped without having answered once.
	Stopped: number,
	--- When the newest copy started to answer.
	HealthySince: number?,
	--- How often in a row a respawn was taken as the reason for stopping.
	Forgiven: number,
	--- When the next copy may be sent, while there is none.
	SendAt: number?,
	--- Why it isn't sent any more, in words for staff.
	LeftOut: string?,
	--- Whether another script said that this one was removed or turned off on the device. Only for staff to know.
	IsGone: boolean?,
	--- What its first copy found odd as soon as it started, as bits. See scripts/blocks/Beat.luau.
	FirstOdd: number?,
	--- How often a copy said that it starts although it had already.
	Restarts: number,
	--- Whether the newest copy left PlayerGui, and whether the next ones have to stay there.
	IsAway: boolean?,
	Stays: boolean?,
	--- Whether a copy that never said that it leaves was sent again for free.
	IsRetried: boolean?,
}

export type State = {
	Parts: { [Slot]: Part },
	--- Seconds in which the player was active, in all.
	Seconds: number,
	LastActive: number,
	--- When it was first noticed that nothing answers any more, and Seconds at that time.
	SilentSince: number?,
	SilentFrom: number,
	--- Whether the time of silence started again, see Liveness.NoteStay.
	IsExcused: boolean?,
	--- How often all copies failed since it was noticed, and when that was last.
	SilentFails: number,
	FailedAt: number,
	--- When the scripts said that they are being tampered with.
	PanicAt: number?,
	--- The last time that a script turned out to be blocked, or an answer to be forged.
	SuspectAt: number?,
	--- The last answer of any script. Nil while there never was one in this visit.
	AnsweredAt: number?,
	--- Rounds in a row in which several scripts didn't see each other.
	Cuts: number,
	--- For rounds that could have been answered: when, how many answered in time and how many should have.
	Shares: { { At: number, Answered: number, Asked: number } },
}

--- What a round leads to.
export type Outcome = {
	--- Scripts to send again.
	Replace: { Slot },
	--- Scripts that aren't sent any more from now on.
	Remove: { Slot },
	--- Scripts to send again that stay in PlayerGui from now on.
	Stay: { Slot },
	--- How many scripts are being blocked, and the points for it.
	Blocked: number,
	Points: number,
}

local Liveness = {}

local LINK, BODY, ENGINE, FACE = 1, 2, 3, 4

--- Seconds in which the player has to be active until an open question counts as one without an answer.
local ACTIVE_SECONDS = 2
--- Questions without an answer until a script counts as stopped.
local MISSES = 2
--- New copies that stopped without an answer until it is no accident.
local BLOCKED_COPIES = 2
local ENGINE_COPIES, FACE_COPIES, UNSTARTED_COPIES = 2, 4, 3
local ONE_POINTS, SEVERAL_POINTS = 6, 10
--- Seconds after which a copy that answers makes up for those before it.
local HEALTHY_SECONDS = 600
--- Seconds to wait before a copy, for each one that failed before it, and at most.
local WAIT_SECONDS, MAX_WAIT_SECONDS = 15, 300
--- Respawns in a row that may be why a script stopped. Whoever respawns again and again would never be asked otherwise.
local MAX_FORGIVEN = 3

--- Rounds in a row with two or more scripts that don't see each other.
local CUT_ROUNDS = 3

--- Silence: seconds since it began, separate ones with movement on foot, and times that all copies failed, which is once
--- for those that were there and then for two new ones.
Liveness.SILENT_SECONDS = 300
local SILENT_ACTIVE = 10
local SILENT_FAILS = 3
--- Copies that fail within this time failed together.
local TOGETHER_SECONDS = 30

--- Answering now and then, or always too late: seconds to look back, the least that must have been asked, and the part
--- that must have been answered in time.
local SHARE_SECONDS, SHARE_ASKED, MIN_SHARE = 1200, 60, 0.6

--- Whether what became of a script's part is an answer of that script.
local function isAnswer(finding: Verify.Finding): boolean
	return finding == "ok" or finding == "cut" or finding == "twice"
end

function Liveness.new(): State
	return {
		Parts = {},
		Seconds = 0,
		LastActive = -math.huge,
		SilentFrom = 0,
		SilentFails = 0,
		FailedAt = -math.huge,
		Cuts = 0,
		Shares = {},
	}
end

function Liveness.GetPart(state: State, slot: Slot): Part
	local known = state.Parts[slot]
	if known then
		return known
	end
	local part: Part = { Misses = 0, Failed = 0, Stopped = 0, Forgiven = 0, Restarts = 0 }
	state.Parts[slot] = part
	return part
end

--- Notes that a script answered, also when that was late. Nothing is silent any more then.
function Liveness.NoteAnswer(state: State, slot: Slot, now: number)
	local part = Liveness.GetPart(state, slot)
	part.Misses, part.Stopped, part.Forgiven = 0, 0, 0
	part.OwedFrom, part.IsGone = nil, nil
	part.AnsweredAt = now
	part.HealthySince = part.HealthySince or now
	if now - (part.HealthySince :: number) >= HEALTHY_SECONDS then
		part.Failed = 0
	end
	state.AnsweredAt = now
	if not state.PanicAt then
		state.SilentSince, state.SilentFails = nil, 0
	end
end

--- Notes that the player is active, once a second at most.
function Liveness.NoteActive(state: State, now: number)
	if now - state.LastActive >= 1 then
		state.LastActive = now
		state.Seconds += 1
	end
end

--- Starts the time after which a device counts as silent, unless it runs already.
function Liveness.NoteSilent(state: State, now: number)
	if not state.SilentSince then
		state.SilentSince, state.SilentFrom = now, state.Seconds
	end
end

--- Notes that copies failed while nothing else answers either.
local function noteSilentFail(state: State, now: number)
	if state.SilentSince and now - state.FailedAt >= TOGETHER_SECONDS then
		state.FailedAt = now
		state.SilentFails += 1
	end
end

local function needsNew(state: State, slot: Slot, hasStarted: boolean, now: number): Part
	local part = Liveness.GetPart(state, slot)
	if hasStarted and part.AnsweredAt and not part.HealthySince then
		part.Stopped += 1
	end
	part.Misses, part.OwedFrom, part.HealthySince = 0, nil, nil
	part.Failed += 1
	part.SendAt = now + math.min(WAIT_SECONDS * (part.Failed - 1), MAX_WAIT_SECONDS)
	local again = "It worked here at first and then stopped each time, so it isn't sent any more."
	if slot == ENGINE and part.Failed >= ENGINE_COPIES then
		part.LeftOut = if part.AnsweredAt
			then again
			else "It doesn't work on this device, which is no sign of anything."
	elseif slot == FACE and part.Failed >= FACE_COPIES then
		part.LeftOut = if part.AnsweredAt then again else "It keeps being removed, most likely by the game."
	elseif not part.AnsweredAt and part.Failed >= UNSTARTED_COPIES then
		part.LeftOut = "It never worked on this device."
	end
	return part
end

--- Notes that a copy was sent and didn't start in time, although the player was active.
function Liveness.NoteUnstarted(state: State, slot: Slot, now: number)
	noteSilentFail(state, now)
	needsNew(state, slot, false, now)
end

--- Notes that a copy which left PlayerGui doesn't work, so that the next ones stay. It happens once for each script and
--- counts for nothing: neither as a copy that failed nor towards silence, for which the time starts again. That happens
--- once for all scripts together, or stopping one after another would put it off for as long as there are some left.
function Liveness.NoteStay(state: State, slot: Slot, now: number)
	local part = Liveness.GetPart(state, slot)
	part.Stays, part.IsAway = true, nil
	part.Misses, part.OwedFrom, part.HealthySince = 0, nil, nil
	part.SendAt = now
	state.Cuts = 0
	if state.SilentSince and not state.PanicAt and not state.IsExcused then
		state.IsExcused = true
		state.SilentSince, state.SilentFrom = now, state.Seconds
	end
end

--- Notes that a copy which may leave PlayerGui didn't start, and whether it said that it leaves. When it didn't, it was
--- most likely removed before it could, which says nothing about leaving. So the next one may leave as well, once.
function Liveness.NoteUnmoved(state: State, slot: Slot, isLeaving: boolean, now: number)
	local part = Liveness.GetPart(state, slot)
	if isLeaving or part.IsRetried then
		Liveness.NoteStay(state, slot, now)
	else
		part.IsRetried = true
		part.SendAt = now
	end
end

--- Notes a round that came to its end. sentAt is when each copy was sent, and activeFrom is State.Seconds when an answer
--- became late. A copy that was sent before the last respawn and stopped then was most likely cleared by the game.
function Liveness.NoteRound(
	state: State,
	findings: { [Slot]: Verify.Finding },
	sentAt: { [Slot]: number },
	spawnedAt: number,
	activeFrom: number,
	now: number
): Outcome
	local outcome: Outcome = { Replace = {}, Remove = {}, Stay = {}, Blocked = 0, Points = 0 }
	local asked, answered, missed, forgiven, cuts = 0, 0, 0, 0, 0
	local stopped: { Slot } = {}
	for slot, finding in findings do
		-- Nobody can tell for one that follows an entry which got lost.
		if finding == "unlinked" then
			continue
		end
		asked += 1
		if isAnswer(finding) then
			answered += 1
			cuts += if finding == "cut" then 1 else 0
			Liveness.NoteAnswer(state, slot, now)
			continue
		end
		local part = Liveness.GetPart(state, slot)
		local owedFrom = part.OwedFrom or activeFrom
		part.OwedFrom = owedFrom
		if state.Seconds - owedFrom < ACTIVE_SECONDS then
			continue
		end
		part.OwedFrom = state.Seconds
		missed += 1
		part.Misses += 1
		if part.IsAway then
			-- Whatever empties PlayerGui doesn't reach it, so a respawn is no reason either.
			if part.Misses >= MISSES then
				forgiven += 1
				table.insert(outcome.Stay, slot)
			end
		elseif
			spawnedAt > (part.AnsweredAt or -math.huge)
			and sentAt[slot] < spawnedAt
			and part.Forgiven < MAX_FORGIVEN
		then
			forgiven += 1
			part.Forgiven += 1
			part.Misses, part.OwedFrom, part.HealthySince = 0, nil, nil
			part.SendAt = now
			table.insert(outcome.Replace, slot)
		elseif part.Misses >= MISSES then
			table.insert(stopped, slot)
		end
	end
	if asked == 0 then
		return outcome
	end
	state.Cuts = if cuts >= 2 then state.Cuts + 1 else 0
	if missed > 0 or answered == asked then
		table.insert(state.Shares, { At = now, Answered = answered, Asked = asked - forgiven })
	end
	if missed > 0 and answered == 0 then
		Liveness.NoteSilent(state, now)
	end
	if state.Cuts >= CUT_ROUNDS then
		-- Those outside of PlayerGui may not be able to see each other.
		for slot in findings do
			if Liveness.GetPart(state, slot).IsAway and not table.find(outcome.Stay, slot) then
				state.Cuts = 0
				table.insert(outcome.Stay, slot)
			end
		end
	end
	for _, slot in outcome.Stay do
		Liveness.NoteStay(state, slot, now)
	end

	local blocked = 0
	for _, slot in stopped do
		local part = needsNew(state, slot, true, now)
		table.insert(if part.LeftOut then outcome.Remove else outcome.Replace, slot)
		blocked += if not part.LeftOut and part.Stopped >= BLOCKED_COPIES then 1 else 0
	end
	if #stopped > 0 and answered == 0 then
		-- All of them is silence, which has its own rules.
		noteSilentFail(state, now)
	elseif blocked > 0 then
		outcome.Blocked = blocked
		outcome.Points = if blocked > 1 then SEVERAL_POINTS else ONE_POINTS
	elseif state.Cuts >= CUT_ROUNDS then
		state.Cuts = 0
		outcome.Blocked, outcome.Points = cuts, ONE_POINTS
	end
	return outcome
end

--- Whether a player is somebody whose device doesn't answer although they are playing. One that never answered in this
--- visit may not be able to. After a panic this holds as well, so that keeping the message of it from arriving changes
--- nothing.
function Liveness.IsSilent(state: State, now: number): boolean
	local since = state.SilentSince
	if
		since
		and state.AnsweredAt
		and now - since >= Liveness.SILENT_SECONDS
		and state.Seconds - state.SilentFrom >= SILENT_ACTIVE
	then
		return state.PanicAt ~= nil or state.SilentFails >= SILENT_FAILS
	end
	return false
end

--- Link and Body when they aren't sent any more without ever having answered, although another script did that starts in
--- the same way. So the device can run them, and something there keeps it from that. Engine is left out, since it needs an
--- Actor, and Face, since it comes last.
function Liveness.GetNeverRan(state: State): { Slot }
	local list: { Slot } = {}
	local hasWorked = false
	for _, slot in { LINK, BODY, FACE } do
		local part = state.Parts[slot]
		if part and part.AnsweredAt then
			hasWorked = true
		elseif part and part.LeftOut and slot ~= FACE then
			table.insert(list, slot)
		end
	end
	return if hasWorked then list else {}
end

--- The part of all questions in the last 20 minutes that was answered in time, from 0 to 1. Nil when there were too few
--- to say, which is fewer than 60 if least is left out.
function Liveness.GetShare(state: State, now: number, least: number?): number?
	local asked, answered = 0, 0
	for index = #state.Shares, 1, -1 do
		local share = state.Shares[index]
		if now - share.At > SHARE_SECONDS then
			table.remove(state.Shares, index)
		else
			asked += share.Asked
			answered += share.Answered
		end
	end
	return if asked >= (least or SHARE_ASKED) then answered / asked else nil
end

--- Whether a device only answers now and then, or always too late. A bad connection, or a game that keeps clearing
--- PlayerGui, does the same, so this is only for staff to know. least is as for GetShare.
function Liveness.IsEvading(state: State, now: number, least: number?): boolean
	local share = Liveness.GetShare(state, now, least)
	return state.AnsweredAt ~= nil and share ~= nil and share < MIN_SHARE
end

return Liveness
