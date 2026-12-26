--!strict
--[[
	Calls staff of other servers for a report that nobody here looks into, and brings them here.

	Each server decides by itself when a report of its own calls others: at once when nobody here may look into it, and
	after Moderation.CallAfter seconds when nobody took it. Then it goes on the board, which is one list in memory that
	all servers share, see Board. Servers with staff read it and put what is on it into their own list in Reports, where
	the same rules decide who sees it as for their own reports.

		player reports ─ Reports.Added ─ flush ─ board ─ "something changed" ─ look ─ Reports.AddFromElsewhere ─ notice

	The message only says that something changed. When it gets lost, a look every two minutes finds it. All reads and
	changes of the board go one after another through exclusive, so that an older answer can't undo a newer one.

	Whoever joins takes the report first, on the board, so that the others see it. That lapses unless they arrive within
	a minute. The server that they arrive in reads who is coming for what from the board, by user ID, and expects them for
	some minutes. Nothing about it is taken from a device.
]]

local Players = game:GetService("Players")

local Board = require("@self/Board")
local Bus = require("@Server/Bus")
local Filter = require("@Server/Filter")
local Invisible = require("@Server/Services/Invisible")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Places = require("@Server/Places")
local Poll = require("@Features/Polls/Server/Poll")
local ReportReasons = require("@Features/Reports/Shared/ReportReasons")
local Replay = require("@Features/Replays/Server/Replay")
local Reports = require("./Reports")
local Settings = require("@Server/Settings")
local Travel = require("@Server/Services/Travel")
local Undo = require("@Features/Undo/Server/Undo")

type Report = Reports.Report
type Entry = Board.Entry
type Settle = (entry: Entry, now: number) -> ()

--- The question to another server who is there.
local LOOK = "calls.look"
--- The message to forget somebody.
local FORGET = "calls.forget"

--- Reports of one server that can call others at the same time. More are told as a number.
local MAX_OWN = 5
--- Seconds between looks at what this server has to do.
local TICK_SECONDS = 5
--- Seconds between two looks at the board without a message, and up to how many more so that not all servers look at once.
local SAFETY_SECONDS, SAFETY_SPREAD = 120, 20
--- Least seconds between two looks because of messages, and most until the first one.
local LOOK_SECONDS, LOOK_SPREAD = 5, 0.6
--- Seconds until it is tried again after the memory didn't answer, twice as many each time.
local RETRY_SECONDS, MAX_RETRY_SECONDS = 5, 120
--- Seconds until a report that found no room is tried again.
local ROOM_SECONDS = 60
--- Reports older than this many seconds don't make a sound any more. They are in the list, and staff who come are told.
local FRESH_SECONDS = 300
--- Seconds until another server has to answer.
local ANSWER_SECONDS = 4
--- Seconds after which a claim is noted again, long before it counts no more.
local RENEW_SECONDS = 240
--- Seconds that the role of a reported player counts who isn't here.
local LEVEL_SECONDS = 600
--- Seconds after somebody came for a report until they are shown it, so that the interface is there.
local ARRIVE_SECONDS = 3
--- How often it is tried to send the replay of a report.
local MAX_SEND_TRIES = 3
--- Most seconds that a closing server waits for its last message.
local CLOSE_SECONDS = 10

local Calls = {}

--- What was on the board last.
local latest: Board.Board? = nil
--- Reports of this server that call others, and those among them that changed since they were noted.
local wanted: { [Report]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local dirty: { [Report]: boolean } = setmetatable({}, { __mode = "k" }) :: any
--- By os.clock: since when nobody looks into a report, and when one without room is tried again.
local freeSince: { [Report]: number } = setmetatable({}, { __mode = "k" }) :: any
local triedAt: { [Report]: number } = setmetatable({}, { __mode = "k" }) :: any
--- The replays that were sent along with reports, and how often that was tried.
local sent: { [Report]: number } = setmetatable({}, { __mode = "k" }) :: any
local sendTries: { [Report]: number } = setmetatable({}, { __mode = "k" }) :: any
--- What still has to be noted about entries, by key.
local owed: { [string]: Settle } = {}
--- Where staff came from who are here for a report.
local backs: { [Player]: Board.Address } = {}
local joining: { [Player]: boolean } = {}
--- Reports that somebody here is closing right now.
local closing: { [Report]: boolean } = {}
local levels: { [number]: { Level: number, At: number } } = {}

local isBusy = false
local queue: { thread } = {}
local isClosing = false
local failures, failedAt = 0, -math.huge
local lookedAt, safetyAt = -math.huge, -math.huge
local isLookQueued, isFlushQueued = false, false
--- How many reports of all servers found no room.
local more = 0

------------------------------------------------------------------------------------------- the board

--- Whether reports of this game call staff in other servers, and that can work here.
function Calls.IsOn(): boolean
	return Reports.IsOn() and Settings.Moderation.CallStaff and Board.IsPossible()
end

--- Runs one thing with the board after another. Yields.
local function exclusive(action: () -> ())
	if isBusy then
		table.insert(queue, coroutine.running())
		coroutine.yield()
	end
	isBusy = true
	local ok, problem = pcall(action)
	local nextThread = table.remove(queue, 1)
	if nextThread then
		task.defer(nextThread)
	else
		isBusy = false
	end
	if not ok then
		warn(`[Keystone] Reports in other servers: {problem}`)
	end
end

local function isStaffHere(): boolean
	for _, player in Players:GetPlayers() do
		if Permissions.Has(player, Reports.VIEW) then
			return true
		end
	end
	return false
end

--- What this server is for others.
local function describeHere(): Board.Home
	return {
		PlaceId = game.PlaceId,
		JobId = Bus.Id,
		Kind = if game.PrivateServerId == ""
			then "public"
			elseif game.PrivateServerOwnerId ~= 0 then "private"
			else "reserved",
		Players = #Players:GetPlayers(),
		Max = Players.MaxPlayers,
	}
end

local function find(board: Board.Board, matches: (entry: Entry) -> boolean): Entry?
	for _, entry in board.Entries do
		if matches(entry) then
			return entry
		end
	end
	return nil
end

local function findByKey(board: Board.Board, key: string?): Entry?
	return if key
		then find(board, function(entry)
			return entry.Key == key
		end)
		else nil
end

--- What goes on the board about a report.
local function describeReport(report: Report): Entry
	local reasons = {}
	for _, reason in report.Reasons do
		table.insert(reasons, {
			UserId = reason.UserId,
			Name = reason.Name,
			Level = reason.Level,
			WasHidden = reason.WasHidden,
			Text = reason.Text,
			At = reason.At,
		})
	end
	return {
		Key = Board.NewKey(),
		UserId = report.UserId,
		Name = report.Name,
		DisplayName = report.DisplayName,
		Level = report.Level,
		Count = report.Count,
		Reasons = reasons,
		From = report.From,
		Until = report.Until,
		Home = report.Elsewhere or describeHere(),
		State = report.State,
		Claim = nil,
		Closed = nil,
		HasReplay = report.HasReplay == true,
	}
end

--- Works out before anything is shown what takes time: the roles that reported players have here, since another place can
--- have other settings, and what the text filter says of players' own words now. Yields.
local function prepare(board: Board.Board): { [string]: string }
	local reader: Player? = nil
	for _, player in Players:GetPlayers() do
		if Permissions.Has(player, Reports.VIEW) then
			reader = player
		end
	end
	local texts: { string } = {}
	local running, isOtherPlace = 0, false
	for userId, known in levels do
		if os.clock() - known.At >= LEVEL_SECONDS * 2 then
			levels[userId] = nil
		end
	end
	for _, entry in board.Entries do
		if entry.Closed or entry.Home.JobId == Bus.Id then
			continue
		end
		isOtherPlace = isOtherPlace or entry.Home.PlaceId ~= game.PlaceId
		for _, reason in entry.Reasons do
			if not ReportReasons.Find(reason.Text) then
				table.insert(texts, reason.Text)
			end
		end
		local known = levels[entry.UserId]
		if known and os.clock() - known.At < LEVEL_SECONDS then
			continue
		end
		running += 1
		task.spawn(function()
			local ok, role = pcall(Permissions.ResolveUser, entry.UserId)
			if ok then
				levels[entry.UserId] = { Level = role.Level, At = os.clock() }
			end
			running -= 1
		end)
	end
	local shown = if reader and #texts > 0 then Filter.Saved(reader, texts) else {}
	if isOtherPlace then
		Places.Load()
	end
	while running > 0 do
		task.wait()
	end
	return shown
end

--- The higher one of the role that they had there and the one that they have here.
local function levelOf(entry: Entry): number
	local known = levels[entry.UserId]
	return math.max(entry.Level, if known then known.Level else 0)
end

--- Takes over who looks at a report. Returns whether that is news.
local function applyClaim(report: Report, entry: Entry): boolean
	local claim, old = entry.Claim, report.Claim
	if not claim then
		if old and old.IsAway then
			report.Claim = nil
			return true
		end
		-- One of somebody who is here and that isn't noted yet, because the memory didn't answer.
		return false
	end
	local isHere = claim.JobId == Bus.Id and not claim.IsComing
	if isHere and not Players:GetPlayerByUserId(claim.UserId) then
		return false
	elseif
		old
		and old.UserId == claim.UserId
		and (old.IsAway == true) == not isHere
		and (old.IsComing == true) == claim.IsComing
	then
		return false
	end
	Reports.TellHolder(report, claim)
	report.Claim = {
		UserId = claim.UserId,
		Name = claim.Name,
		Level = claim.Level,
		WasHidden = claim.WasHidden,
		IsAway = not isHere,
		IsComing = claim.IsComing,
	}
	return true
end

--- Leaves of the reasons on an entry only what the text filter lets through now.
local function hideUnchecked(entry: Entry, shown: { [string]: string })
	for _, reason in entry.Reasons do
		if not ReportReasons.Find(reason.Text) then
			reason.Text = shown[reason.Text] or Filter.HIDDEN
		end
	end
end

--- Takes over what another server noted about its report.
local function applyEntry(report: Report, entry: Entry, shown: { [string]: string })
	local home = report.Elsewhere
	local isNews = applyClaim(report, entry)
		or report.Count ~= entry.Count
		or report.Until ~= entry.Until
		or report.State ~= entry.State
		or home == nil
		or home.JobId ~= entry.Home.JobId
		or home.Players ~= entry.Home.Players
	report.Elsewhere, report.State = entry.Home, entry.State
	report.Level = levelOf(entry)
	report.HasReplay = entry.HasReplay
	report.Count, report.Until = entry.Count, entry.Until
	hideUnchecked(entry, shown)
	Reports.SetReasons(report, entry.Reasons)
	if isNews then
		Reports.Update(report)
	end
end

--- Brings the list of this server in line with the board. Yields.
local function apply(board: Board.Board)
	latest = board
	more = 0
	for jobId, entry in board.More do
		more += if jobId == Bus.Id then 0 else entry.Count
	end
	local hasStaff = isStaffHere()
	local shown = if hasStaff then prepare(board) else {}
	local known: { [string]: boolean } = {}
	for _, report in table.clone(Reports.GetAll()) do
		local key = report.Key
		if not key then
			continue
		end
		known[key] = true
		if closing[report] then
			continue
		end
		local entry = findByKey(board, key)
		if report.Elsewhere and entry and entry.Home.JobId ~= Bus.Id then
			if entry.Closed then
				-- Whoever closed it here still sees that they did.
				if not report.Closed then
					Reports.Remove(report)
				end
			elseif not report.Closed then
				applyEntry(report, entry, shown)
			end
		elseif report.Elsewhere then
			if not report.Closed then
				Reports.Remove(report)
			end
		elseif not entry then
			-- It had to make room, or waited too long.
			report.Key = nil
			triedAt[report] = os.clock()
		elseif entry.Closed then
			if not report.Closed then
				Reports.CloseAs(report, entry.Closed.By, entry.Closed.Outcome :: any)
			end
		elseif entry.Home.JobId ~= Bus.Id then
			-- They were reported again where they went.
			wanted[report] = nil
			applyEntry(report, entry, shown)
		elseif applyClaim(report, entry) then
			Reports.Update(report)
		end
	end
	for _, entry in board.Entries do
		if known[entry.Key] or entry.Closed then
			continue
		elseif entry.Home.JobId == Bus.Id then
			-- Somebody opened one of ours again that was closed.
			local own = Reports.FindLatest(entry.UserId)
			if own and own.Key == nil then
				own.Key = entry.Key
				wanted[own] = true
				if own.Closed then
					Reports.Reopen(own)
				end
			end
		elseif hasStaff then
			hideUnchecked(entry, shown)
			local isFresh = os.time() - entry.Until < FRESH_SECONDS and entry.Claim == nil
			local report = Reports.AddFromElsewhere(entry, levelOf(entry), isFresh)
			if applyClaim(report, entry) then
				Reports.Update(report)
			end
		end
	end
end

local function noteResult(ok: boolean)
	if ok then
		failures = 0
	else
		failures += 1
		failedAt = os.clock()
	end
end

--- Whether the memory didn't answer a moment ago.
local function isResting(): boolean
	return failures > 0
		and os.clock() - failedAt < math.min(MAX_RETRY_SECONDS, RETRY_SECONDS * 2 ^ (failures - 1))
end

--- Reads the board. Yields.
local function look()
	exclusive(function()
		lookedAt = os.clock()
		local board = Board.Read()
		noteResult(board ~= nil)
		if board then
			apply(board)
		end
	end)
end

--- Whether anything on the board matters to this server.
local function isInterested(): boolean
	return next(wanted) ~= nil or isStaffHere()
end

--- Reads the board soon, once for any number of messages.
local function lookSoon()
	if isLookQueued or not Calls.IsOn() then
		return
	end
	isLookQueued = true
	task.delay(math.max(math.random() * LOOK_SPREAD, lookedAt + LOOK_SECONDS - os.clock()), function()
		isLookQueued = false
		if Calls.IsOn() and isInterested() and not isResting() then
			look()
		end
	end)
end

------------------------------------------------------------------------------------------- calling

--- Whether an entry of this server says about a claim what isn't so any more: they left, or left it to others.
local function isStale(report: Report, entry: Entry): boolean
	local noted, claim = entry.Claim, report.Claim
	return noted ~= nil
		and noted.JobId == Bus.Id
		and not noted.IsComing
		and (claim == nil or claim.UserId ~= noted.UserId)
end

--- Takes the least of the reports of this server off the board when more players sent another one, so that a few made-up
--- ones can't keep that from others. Returns whether there was one.
local function dropWeaker(board: Board.Board, fresh: Entry): boolean
	local least: number? = nil
	for index, entry in board.Entries do
		if
			entry.Home.JobId == Bus.Id
			and not entry.Closed
			and not entry.Claim
			and entry.Count < fresh.Count
			and (not least or Board.IsLess(entry, board.Entries[least]))
		then
			least = index
		end
	end
	if least then
		table.remove(board.Entries, least)
	end
	return least ~= nil
end

--- Notes on the board what this server has to say: reports that call others and what changed about them, and what is owed.
--- As the last thing of a server that closes, it notes that as well. Yields.
local function flush(isLast: boolean?)
	exclusive(function()
		local reports = Reports.GetAll()
		--- What each report became, for the last time that this ran.
		local keys: { [Report]: string }, refused: { Report } = {}, {}
		local paid: { [string]: Settle } = table.clone(owed)
		local noted: { [Report]: boolean } = table.clone(dirty)
		local ok, changed = Board.Change(function(board, now)
			local hasChanged = false
			keys, refused = {}, {}
			for key, settle in paid do
				local entry = findByKey(board, key)
				if entry then
					settle(entry, now)
					hasChanged = true
				end
			end
			local own = 0
			for _, entry in board.Entries do
				own += if entry.Home.JobId == Bus.Id and not entry.Closed then 1 else 0
			end
			for _, report in reports do
				local entry = findByKey(board, report.Key)
				if entry and isStale(report, entry) then
					entry.Claim = nil
					hasChanged = true
				end
				local isCalled = wanted[report] or (isLast and not report.Elsewhere)
				if report.Closed or not isCalled or now - report.Until >= Board.WAIT_SECONDS then
					continue
				end
				if entry and not entry.Closed then
					if (noted[report] or isLast) and not report.Elsewhere then
						local fresh = describeReport(report)
						entry.Count = math.max(entry.Count, fresh.Count)
						entry.Reasons, entry.Until, entry.Home = fresh.Reasons, fresh.Until, fresh.Home
						entry.State = if isLast then "closed" else fresh.State
						entry.HasReplay = entry.HasReplay or fresh.HasReplay
						hasChanged = true
					end
					continue
				elseif entry then
					continue
				end
				local fresh = describeReport(report)
				if isLast then
					fresh.State = "closed"
				end
				-- One that somebody has here already isn't free elsewhere.
				local claim = report.Claim
				if claim and not claim.IsAway and not isLast then
					fresh.Claim = {
						UserId = claim.UserId,
						Name = claim.Name,
						Level = claim.Level,
						WasHidden = claim.WasHidden,
						At = now,
						JobId = Bus.Id,
						IsComing = false,
					}
				end
				local other = find(board, function(one)
					return one.UserId == report.UserId and one.Closed == nil
				end)
				if other then
					-- The same player was reported in another server before they came here. That is one report.
					other.Count += fresh.Count
					for _, reason in fresh.Reasons do
						table.insert(other.Reasons, reason)
					end
					other.Until, other.Home, other.State = fresh.Until, fresh.Home, fresh.State
					other.Level = math.max(other.Level, fresh.Level)
					other.HasReplay = other.HasReplay or fresh.HasReplay
					keys[report] = other.Key
					hasChanged = true
				elseif
					(own >= MAX_OWN and not report.Elsewhere and not dropWeaker(board, fresh))
					or not Board.HasRoom(board, fresh)
				then
					table.insert(refused, report)
				else
					table.insert(board.Entries, fresh)
					keys[report] = fresh.Key
					own += 1
					hasChanged = true
				end
			end
			-- How many more there are is only a number, so it doesn't have to be exact.
			local old = board.More[Bus.Id]
			if isLast or #refused == 0 then
				board.More[Bus.Id] = nil
				hasChanged = hasChanged or old ~= nil
			elseif not old or old.Count ~= #refused or now - old.At > RENEW_SECONDS then
				board.More[Bus.Id] = { Count = #refused, At = now }
				hasChanged = true
			end
			return hasChanged
		end, if isLast then "last" else nil)
		noteResult(ok)
		if not ok or not changed then
			return
		end
		for key, settle in paid do
			if owed[key] == settle then
				owed[key] = nil
			end
		end
		for report in noted do
			dirty[report] = nil
		end
		for report, key in keys do
			report.Key = key
		end
		for _, report in refused do
			triedAt[report] = os.clock()
		end
		if not isLast then
			apply(changed)
		end
	end)
end

--- Whether there is something to note.
local function hasNews(): boolean
	if next(owed) or next(dirty) then
		return true
	end
	local now, board = os.clock(), latest
	for _, report in Reports.GetAll() do
		if wanted[report] and not report.Key and not report.Closed then
			if now - (triedAt[report] or -math.huge) >= ROOM_SECONDS then
				return true
			end
		end
		local entry = if board then findByKey(board, report.Key) else nil
		if entry and isStale(report, entry) then
			return true
		end
	end
	return false
end

local function flushSoon()
	if isFlushQueued or isClosing then
		return
	end
	isFlushQueued = true
	task.defer(function()
		isFlushQueued = false
		if Calls.IsOn() and not isResting() and hasNews() then
			flush()
		end
	end)
end

--- Sends the replays of reports that call others along, so that staff see what it is about before they come.
local function shareReplays(isLast: boolean?)
	for _, report in Reports.GetAll() do
		local id = report.Replay
		if
			not id
			or report.Closed
			or report.Elsewhere
			or not wanted[report]
			or sent[report] == id
			or (sendTries[report] or 0) >= MAX_SEND_TRIES
		then
			continue
		end
		-- Nil while the seconds after the report are still being recorded.
		local isStarted = Replay.Share(id, function(isSent)
			if isSent then
				report.HasReplay, dirty[report] = true, true
				flushSoon()
			else
				sent[report] = nil
				sendTries[report] = (sendTries[report] or 0) + 1
			end
		end, isLast)
		if isStarted then
			sent[report] = id
		end
	end
end

--- Decides whether a report of this server calls others now.
local function consider(report: Report)
	if report.Closed or report.Elsewhere or wanted[report] or not Calls.IsOn() then
		return
	end
	local now = os.clock()
	if report.Claim then
		freeSince[report] = nil
		return
	end
	local since = freeSince[report] or now
	freeSince[report] = since
	if now - since >= Settings.Moderation.CallAfter or not Reports.IsAnybodyHere(report) then
		wanted[report] = true
		flushSoon()
	end
end

local function considerAll()
	for _, report in Reports.GetAll() do
		consider(report)
	end
end

------------------------------------------------------------------------------------ for commands

--- What a member of staff is on the board while they look at something here.
local function describeClaim(player: Player, now: number): Board.Claim
	local actor = Reports.DescribeActor(player)
	return {
		UserId = actor.UserId,
		Name = actor.Name,
		Level = actor.Level,
		WasHidden = actor.WasHidden,
		At = now,
		JobId = Bus.Id,
		IsComing = false,
	}
end

--- Whether an entry has to be left to somebody else, by the same rule as Reports.IsHeld.
local function isHeldAgainst(entry: Entry, player: Player): boolean
	local claim = entry.Claim
	return claim ~= nil and claim.UserId ~= player.UserId and Permissions.GetRole(player).Level <= claim.Level
end

--- Changes the entry of a report, unless a check says no. Returns whether the memory answered, and what the check said.
--- One of this server can have lost its entry to others that matter more, and then only counts here. Yields.
local function changeEntry(
	report: Report,
	key: string,
	change: (entry: Entry, now: number, board: Board.Board) -> string?
): (boolean, string?)
	local worked, refusal = false, nil :: string?
	exclusive(function()
		local ok, changed = Board.Change(function(board, now)
			local entry = findByKey(board, key)
			if not entry and not report.Elsewhere then
				refusal = nil
				return false
			elseif not entry then
				refusal =
					"It isn't on the list any more. Somebody dealt with it, or others that more players sent took its place."
				return false
			elseif entry.Closed then
				refusal = "It was dealt with in another server already."
				return false
			end
			refusal = change(entry, now, board)
			return refusal == nil
		end)
		noteResult(ok)
		worked = ok
		if changed then
			apply(changed)
		end
	end)
	return worked, refusal
end

--- Notes that somebody looks at a report, or that they don't any more, everywhere. Returns false and a sentence when they
--- can't. When other servers can't be reached it counts here. Yields.
function Calls.Claim(report: Report, by: Player, isOn: boolean): (boolean, string?)
	local key = report.Key
	if key and not isResting() then
		local ok, refusal = changeEntry(report, key, function(entry, now)
			if isHeldAgainst(entry, by) then
				return `{Reports.NameFor(by, entry.Claim :: any)} is looking at it already.`
			end
			entry.Claim = if isOn then describeClaim(by, now) else nil
			return nil
		end)
		if ok and refusal then
			return false, refusal
		end
	end
	if report.Closed or by.Parent ~= Players then
		return false, "That report is closed already."
	elseif not Reports.Claim(report, by, isOn) then
		return false, `{Reports.NameFor(by, report.Claim :: any)} is looking at it already.`
	end
	return true, nil
end

--- Closes a report everywhere. Returns false and a sentence when somebody was faster. Yields.
function Calls.Close(report: Report, by: Player, outcome: Reports.Outcome): (boolean, string?)
	local key = report.Key
	if key then
		local actor = Reports.DescribeActor(by)
		local function settle(entry: Entry, now: number)
			entry.Closed = { By = actor, At = now, Outcome = outcome }
			entry.Claim = nil
		end
		if isResting() then
			owed[key] = settle
		else
			closing[report] = true
			local ok, refusal = changeEntry(report, key, function(entry, now)
				if isHeldAgainst(entry, by) then
					return `{Reports.NameFor(by, entry.Claim :: any)} is looking at it. Ask them first.`
				end
				settle(entry, now)
				return nil
			end)
			closing[report] = nil
			if ok and refusal then
				return false, refusal
			elseif not ok then
				owed[key] = settle
			end
		end
	end
	wanted[report], dirty[report] = nil, nil
	if not report.Closed then
		Reports.Close(report, by, outcome)
	end
	return true, nil
end

--- Opens a report again, for everyone who can see it. False when there is another open one about the same player.
function Calls.Reopen(report: Report): boolean
	if not Reports.Reopen(report) then
		return false
	end
	report.Key, freeSince[report], triedAt[report] = nil, nil, nil
	if report.Elsewhere then
		wanted[report] = true
		flushSoon()
	else
		consider(report)
	end
	return true
end

--- What somebody would leave behind who goes to another server now, as a part of a sentence, or nil.
function Calls.GetBusy(player: Player, except: Report?): string?
	for _, report in Reports.GetAll() do
		local claim = report.Claim
		if
			report ~= except
			and not report.Closed
			and claim
			and claim.UserId == player.UserId
			and not claim.IsAway
		then
			return `are looking at the report about {report.DisplayName}`
		end
	end
	return if Poll.IsBy(player) then "have a poll running here" else nil
end

--- How many reports of other servers aren't in the list.
function Calls.CountMore(): number
	return more
end

--- Where somebody came from for a report, while they can go back.
function Calls.GetBack(player: Player): Board.Address?
	return backs[player]
end

--- Lets a claim go that led nowhere.
local function release(key: string, player: Player, jobId: string)
	-- That somebody closed it can still be owed as well.
	local before = owed[key]
	owed[key] = function(entry: Entry, now: number)
		if before then
			before(entry, now)
		end
		local claim = entry.Claim
		if claim and claim.UserId == player.UserId and claim.JobId == jobId then
			entry.Claim = nil
		end
	end
	flushSoon()
end

--- Lets go of everything that somebody looks at from here, because they leave or may not any more.
local function releaseAll(player: Player)
	local board = latest
	for _, entry in if board then board.Entries else {} do
		local claim = entry.Claim
		if claim and claim.UserId == player.UserId and claim.JobId == Bus.Id and not claim.IsComing then
			release(entry.Key, player, Bus.Id)
		end
	end
end

type Target = { PlaceId: number, JobId: string, VipId: string? }

--- What a server says about itself and somebody in it. Nil when it doesn't answer. Yields.
local function askServer(jobId: string, userId: number): { [string]: any }?
	local ok, answer = Bus.Ask(jobId, LOOK, { UserId = userId }, ANSWER_SECONDS)
	return if ok and type(answer) == "table" then answer else nil
end

--- Finds out where to go for somebody: the server that is given, if they are in it, or where they are now. Returns nil and
--- sentences when that isn't possible. Yields.
local function findTarget(
	userId: number,
	name: string,
	home: Board.Address?,
	isClosed: boolean
): (Target?, string?)
	-- One that said that it closes needn't be asked.
	local answer = if home and not isClosed then askServer(home.JobId, userId) else nil
	local target = home
	if not answer or answer.Here ~= true then
		local found = Places.Locate(userId)
		if not found then
			return nil,
				if answer
					then `{name} has left that server, and isn't in another one that can be found.`
					elseif
						isClosed
					then `That server has closed, and {name} isn't in another one that can be found.`
					elseif
						home
					then `That server doesn't answer, so it is probably gone, and {name} isn't in another one that can be found.`
					else `{name} isn't in a server of this game that can be found.`
		elseif found.JobId == Bus.Id then
			return nil, `{name} is in this server by now.`
		end
		target = found
		if not home or found.JobId ~= home.JobId then
			answer = askServer(found.JobId, userId)
		end
	end
	local there = target :: Board.Address
	local target_ = { PlaceId = there.PlaceId, JobId = there.JobId, VipId = nil :: string? }
	if not answer then
		-- Roblox says that they are there, so it is worth a try.
		return target_, nil
	elseif answer.Kind == "reserved" then
		return nil,
			`{name} is in a reserved server, and Roblox lets nobody into those from outside. A replay may still show what they do.`
	end
	local count, most = answer.Players, answer.Max
	if type(count) == "number" and type(most) == "number" and count >= most then
		return nil,
			`That server is full, with {count} of {most} players. Try again in a moment, or ask for a replay.`
	end
	if answer.Kind == "private" and type(answer.Private) == "string" and #answer.Private <= 100 then
		target_.VipId = answer.Private
	end
	return target_, nil
end

local function describeGoal(goal: Target): TeleportOptions
	local options = Instance.new("TeleportOptions")
	if goal.VipId then
		-- Roblox decides whether they may.
		options.VipServerId = goal.VipId
	else
		options.ServerInstanceId = goal.JobId
	end
	return options
end

--- Notes who goes to which server because of whom, so that it knows what they come for.
local function expectGuest(
	board: Board.Board,
	player: Player,
	now: number,
	jobId: string,
	target: number,
	key: string?
)
	Board.Expect(board, {
		UserId = player.UserId,
		JobId = jobId,
		Target = target,
		At = now,
		Key = key,
		-- Roblox lets nobody back into a private or reserved server by its ID.
		Back = if game.PrivateServerId == "" then { PlaceId = game.PlaceId, JobId = Bus.Id } else nil,
	})
end

--- Brings somebody to the server that a player is in, without a report. Returns false and why when that can't work.
--- Yields.
function Calls.JoinPlayer(player: Player, userId: number, name: string): (boolean, string)
	if Players:GetPlayerByUserId(userId) then
		return false, `{name} is in this server.`
	elseif not Board.IsPossible() then
		return false, "This only works in a published game, and not in Studio."
	elseif joining[player] then
		return false, "You are on your way already."
	end
	joining[player] = true
	local target, problem = findTarget(userId, name, nil, false)
	local isSent, why = false, problem
	if target and player.Parent == Players then
		local goal: Target = target
		-- Without it they arrive like anybody else.
		if not isResting() then
			exclusive(function()
				noteResult((Board.Change(function(board, now)
					expectGuest(board, player, now, goal.JobId, userId, nil)
					return true
				end)))
			end)
		end
		if player.Parent == Players then
			isSent, why = Travel.ToPlace(player, { player }, goal.PlaceId, describeGoal(goal))
		end
	end
	joining[player] = nil
	return isSent, if isSent then `Taking you to the server of {name}.` else why or "You left."
end

--- Brings a member of staff to where a report is from. The report is theirs until they arrive or a minute is over.
--- Returns false and why when that can't work. Failures that come later are told to them. Yields.
function Calls.Join(player: Player, report: Report): (boolean, string)
	local home, key = report.Elsewhere, report.Key
	if not home or Players:GetPlayerByUserId(report.UserId) then
		return false, `{report.DisplayName} is in this server. Use watch to look at them.`
	elseif not key or not Calls.IsOn() then
		return false, "That report isn't from a server that you can go to."
	elseif joining[player] then
		return false, "You are on your way already."
	end
	joining[player] = true
	local isOnTheWay = false
	local function stop(message: string): (boolean, string)
		joining[player] = nil
		return false, message
	end
	local ok, refusal = changeEntry(report, key, function(entry, now, board)
		if isHeldAgainst(entry, player) then
			local claim = entry.Claim :: Board.Claim
			return `{Reports.NameFor(player, claim)} is {if claim.IsComing
				then "on their way there"
				else "looking at it"} already.`
		end
		local claim = describeClaim(player, now)
		claim.IsComing = true
		claim.JobId = entry.Home.JobId
		-- They are going to be invisible, so lower roles there don't learn that they come either.
		claim.WasHidden = claim.WasHidden
			or (Settings.Moderation.ArriveInvisible and Invisible.MayUse(player))
		entry.Claim = claim
		expectGuest(board, player, now, claim.JobId, entry.UserId, key)
		return nil
	end)
	if not ok then
		return stop("Other servers can't be reached right now. Try again in a moment.")
	elseif refusal then
		return stop(refusal)
	end

	local target, problem = findTarget(report.UserId, report.DisplayName, home, report.State == "closed")
	if not target then
		release(key, player, home.JobId)
		return stop(`{problem} The report stays here.`)
	elseif player.Parent ~= Players then
		joining[player] = nil
		return false, "You left."
	elseif not Reports.MaySee(player, report) then
		-- Their role can have changed meanwhile.
		release(key, player, home.JobId)
		return stop("You can't look into that report any more.")
	end
	local goal: Target = target
	if goal.JobId ~= home.JobId then
		-- That server has to know that they are coming.
		local _, late = changeEntry(report, key, function(entry, now, board)
			local claim = entry.Claim
			if not claim or claim.UserId ~= player.UserId then
				return "Somebody else took that report meanwhile."
			end
			claim.JobId = goal.JobId
			expectGuest(board, player, now, goal.JobId, entry.UserId, key)
			return nil
		end)
		if late then
			return stop(late)
		end
	end
	local options = describeGoal(goal)
	local function fail(reason: string)
		if not joining[player] then
			return
		end
		joining[player] = nil
		isOnTheWay = false
		release(key, player, goal.JobId)
		Network.Toast(
			player,
			`You couldn't join the server of {report.DisplayName}: {string.gsub(
				reason,
				"^they are",
				"you are"
			)}. The report is free for others again.`,
			"error"
		)
	end
	isOnTheWay = true
	local isSent, why = Travel.ToPlace(player, { player }, goal.PlaceId, options, fail)
	if not isSent then
		release(key, player, goal.JobId)
		return stop(why :: string)
	end
	task.delay(Board.COMING_SECONDS, function()
		if isOnTheWay and player.Parent == Players then
			fail("it took too long")
		end
	end)
	return true, `Taking you to the server of {report.DisplayName}. The report is yours for a minute.`
end

--- Brings somebody back to the server that they came from. Returns false and why when that isn't possible. Yields.
function Calls.GoBack(player: Player): (boolean, string)
	local back = backs[player]
	if not back then
		return false, "You didn't come here from another server with joinreport or joinplayer."
	end
	local answer = askServer(back.JobId, player.UserId)
	if not answer then
		-- The answer can have got lost as well, so they may try again.
		return false, "The server that you came from doesn't answer, so it has probably closed."
	elseif
		type(answer.Players) == "number"
		and type(answer.Max) == "number"
		and answer.Players >= answer.Max
	then
		return false, "The server that you came from is full now. Try again in a moment."
	end
	local options = Instance.new("TeleportOptions")
	options.ServerInstanceId = back.JobId
	local ok, problem = Travel.ToPlace(player, { player }, back.PlaceId, options)
	return ok, problem or "Taking you back to your server."
end

--- Deletes what other servers know about somebody: reports about them, what they said, and that they took one. Returns
--- whether that worked. Yields.
function Calls.Erase(userId: number): boolean
	Reports.Forget(userId)
	levels[userId] = nil
	if not Board.IsPossible() then
		return true
	end
	local ok = false
	exclusive(function()
		ok = Board.Change(function(board)
			local hasChanged = false
			for index = #board.Entries, 1, -1 do
				local entry = board.Entries[index]
				for place = #entry.Reasons, 1, -1 do
					if entry.Reasons[place].UserId == userId then
						table.remove(entry.Reasons, place)
						hasChanged = true
					end
				end
				if entry.Claim and entry.Claim.UserId == userId then
					entry.Claim = nil
					hasChanged = true
				end
				local isTheirs = entry.Closed ~= nil and entry.Closed.By.UserId == userId
				if entry.Closed and isTheirs then
					entry.Closed.By = { UserId = 0, Name = "Somebody", Level = 0, WasHidden = true }
					hasChanged = true
				end
				if entry.UserId == userId or #entry.Reasons == 0 then
					table.remove(board.Entries, index)
					hasChanged = true
				end
			end
			for index = #board.Guests, 1, -1 do
				if board.Guests[index].UserId == userId or board.Guests[index].Target == userId then
					table.remove(board.Guests, index)
					hasChanged = true
				end
			end
			return hasChanged
		end)
	end)
	return Bus.Send(FORGET, { UserId = userId }) and ok
end

--------------------------------------------------------------------------------------------- arriving

--- Says that somebody arrived, whether whom they look for is here, and whether others see them. The report is the one that
--- they came for, unless they only came for a player.
local function welcome(player: Player, userId: number, report: Report?, isTaken: boolean)
	local target = Players:GetPlayerByUserId(userId)
	local where = if target then "They are in this server." else "They have left this server meanwhile."
	local said = if report then where else ""
	local claim = if report then report.Claim else nil
	if isTaken and claim then
		said ..= ` {Reports.NameFor(player, claim)} is looking at it by now.`
	end
	if Reports.DescribeActor(player).WasHidden then
		said ..= " You are invisible. Use visible to show yourself."
	end
	if report then
		Network.Push(player, "open", { Page = "reports", Report = report.Id })
	end
	Network.Push(player, "toast", {
		Kind = "info",
		Title = if report
			then `You are here for the report about {report.DisplayName}`
			elseif target then `{target.DisplayName} is in this server`
			else "Whom you came for has left this server",
		Text = `{string.gsub(said, "^ ", "")}`,
		Duration = 12,
		UserId = if target then userId else 0,
		Report = if report then report.Id else 0,
		IsArrival = true,
	})
end

--- Hides somebody who comes from another server, so that nobody is warned.
local function hideGuest(player: Player)
	if Settings.Moderation.ArriveInvisible and Invisible.MayUse(player) then
		Invisible.Start(player)
	end
end

--- Looks whether somebody who joined comes for a report or a player. Yields.
local function receive(player: Player)
	-- This server has often heard of it already. Then nothing has to be waited for, since their character may appear any
	-- moment.
	local isHidden = false
	if latest and Board.FindGuest(latest, player.UserId, Bus.Id) then
		isHidden = true
		hideGuest(player)
	end
	local found: Board.Guest? = nil
	local isTaken = false
	exclusive(function()
		if player.Parent ~= Players then
			return
		end
		lookedAt = os.clock()
		local current = Board.Read()
		noteResult(current ~= nil)
		-- What was known a moment ago is better than letting them stand there.
		local board = current or latest
		if not board then
			return
		end
		local guest = Board.FindGuest(board, player.UserId, Bus.Id)
		if not guest or player.Parent ~= Players then
			if current then
				apply(board)
			end
			return
		end
		found = guest
		backs[player] = guest.Back
		if not isHidden then
			hideGuest(player)
		end
		local ok, changedBoard = Board.Change(function(newest, now)
			local isNew = Board.TakeGuest(newest, player.UserId)
			local entry = findByKey(newest, guest.Key)
			if entry and not entry.Closed then
				local claim = entry.Claim
				isTaken = claim ~= nil and claim.UserId ~= player.UserId
				-- Theirs, or free again because it took them longer than a minute.
				if not isTaken then
					entry.Claim = describeClaim(player, now)
					return true
				end
			end
			return isNew
		end)
		noteResult(ok)
		apply(if ok and changedBoard then changedBoard else board)
	end)
	local guest = found
	if not guest or player.Parent ~= Players then
		return
	end
	Reports.SkipGreeting(player)
	task.delay(ARRIVE_SECONDS, function()
		if player.Parent ~= Players then
			return
		end
		for _, report in if guest.Key then Reports.GetAll() else {} do
			if report.Key == guest.Key and not report.Closed and Reports.MaySee(player, report) then
				welcome(player, guest.Target, report, isTaken)
				return
			end
		end
		welcome(player, guest.Target, nil, false)
	end)
end

--------------------------------------------------------------------------------------------- following

--- What happens every few seconds: calls that are due, what is still owed, and a look when it is time for one.
local function tick()
	if not Calls.IsOn() then
		return
	end
	considerAll()
	if isResting() then
		return
	end
	shareReplays()
	local hasStaff = isStaffHere()
	if not hasStaff then
		-- Nobody sees them, and nobody would notice when they are over.
		for _, report in table.clone(Reports.GetAll()) do
			if report.Elsewhere and not wanted[report] then
				Reports.Remove(report)
			end
		end
	end
	local board = latest
	local now = os.time()
	for _, entry in if board then board.Entries else {} do
		local claim = entry.Claim
		if
			claim
			and claim.JobId == Bus.Id
			and not claim.IsComing
			and now - claim.At >= RENEW_SECONDS
			and Players:GetPlayerByUserId(claim.UserId)
		then
			local userId = claim.UserId
			claim.At = now
			owed[entry.Key] = owed[entry.Key]
				or function(current: Entry, moment: number)
					local other = current.Claim
					if other and other.UserId == userId and other.JobId == Bus.Id then
						other.At = moment
					end
				end
		end
	end
	if hasNews() then
		flush()
		safetyAt = os.clock() + SAFETY_SECONDS + math.random() * SAFETY_SPREAD
	elseif os.clock() >= safetyAt and isInterested() then
		safetyAt = os.clock() + SAFETY_SECONDS + math.random() * SAFETY_SPREAD
		look()
	end
end

--- Notes that somebody left who was reported here, or that they are back.
local function noteWhereabouts(player: Player, state: "left" | nil)
	for _, report in Reports.GetAll() do
		if
			report.UserId == player.UserId
			and not report.Closed
			and not report.Elsewhere
			and report.State ~= state
		then
			report.State = state
			if wanted[report] then
				dirty[report] = true
				flushSoon()
			end
		end
	end
end

--- Why staff in other servers can't be called, for ;doctor. The second result says that it could never work here.
function Calls.GetProblem(): (string?, boolean)
	if not Board.IsPossible() then
		return "This only works in a published game, and not in Studio.", true
	end
	return Board.GetProblem() or Bus.GetProblem(), false
end

--- Follows reports, players and the other servers. Called once, after Reports.Start.
function Calls.Start()
	Board.Start()
	Bus.Answer(LOOK, function(payload)
		local userId = if type(payload) == "table" then payload.UserId else nil
		local here = describeHere()
		return {
			Here = type(userId) == "number" and Players:GetPlayerByUserId(userId) ~= nil,
			Players = here.Players,
			Max = here.Max,
			Kind = here.Kind,
			Private = if here.Kind == "private" then game.PrivateServerId else nil,
		}
	end)
	Bus.On(FORGET, function(payload)
		if type(payload) == "table" and type(payload.UserId) == "number" then
			Reports.Forget(payload.UserId)
			Replay.Forget(payload.UserId)
			Undo.Forget(payload.UserId)
		end
	end)
	Bus.On(Board.MESSAGE, lookSoon)

	Reports.Added:Connect(function(report)
		if wanted[report] then
			dirty[report] = true
			flushSoon()
		elseif report.Key then
			-- It was from another server until now.
			wanted[report], dirty[report] = true, true
			flushSoon()
		else
			consider(report)
		end
	end)
	Reports.Changed:Connect(function(report)
		if report and report.Key and hasNews() then
			flushSoon()
		end
	end)
	Permissions.RoleChanged:Connect(function(player)
		if not Calls.IsOn() then
			return
		end
		considerAll()
		if Permissions.Has(player, Reports.VIEW) then
			receive(player)
		else
			releaseAll(player)
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		noteWhereabouts(player, nil)
	end)
	Players.PlayerRemoving:Connect(function(player)
		backs[player], joining[player] = nil, nil
		releaseAll(player)
		noteWhereabouts(player, "left")
		-- They are still in the list of players right now.
		task.defer(function()
			if Calls.IsOn() and not isClosing then
				considerAll()
				flushSoon()
			end
		end)
	end)
	Settings.Follow({ "Moderation.CallStaff", "Moderation.CallAfter", "Moderation.Reports" }, function()
		if Calls.IsOn() then
			return
		end
		local hasNoted = next(wanted) ~= nil or isStaffHere()
		for _, list in { wanted, dirty, freeSince, triedAt, owed } :: { any } do
			table.clear(list)
		end
		for _, report in table.clone(Reports.GetAll()) do
			report.Key = nil
			if report.Elsewhere then
				Reports.Remove(report)
			end
		end
		latest = nil
		if hasNoted and Board.IsPossible() then
			-- Or they would be back when it is turned on again.
			task.spawn(exclusive, function()
				Board.Change(function(board)
					local hadAny = #board.Entries > 0 or next(board.More) ~= nil
					table.clear(board.Entries)
					table.clear(board.More)
					return hadAny
				end)
			end)
		end
	end)
	game:BindToClose(function()
		isClosing = true
		if not Calls.IsOn() then
			return
		end
		local hasOwn = next(owed) ~= nil
		for _, report in Reports.GetAll() do
			if not report.Closed and not report.Elsewhere then
				hasOwn = true
				wanted[report] = true
			end
		end
		if hasOwn then
			shareReplays(true)
			for report in sent do
				-- It is on the way. Should it not arrive, there just is none in the list.
				report.HasReplay, dirty[report] = true, true
			end
			local isDone = false
			task.spawn(function()
				flush(true)
				isDone = true
			end)
			local deadline = os.clock() + CLOSE_SECONDS
			while not isDone and os.clock() < deadline do
				task.wait()
			end
		end
	end)
	task.spawn(function()
		while not isClosing do
			task.wait(TICK_SECONDS)
			local ok, problem = pcall(tick)
			if not ok then
				warn(`[Keystone] Reports in other servers: {problem}`)
			end
		end
	end)
end

return Calls
