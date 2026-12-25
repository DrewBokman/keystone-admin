--!strict
--[[
	The reports that call staff of other servers, in memory that all servers of the experience share.

	They are one list under one key. Reading it costs one request however many are on it, and changing it is all or
	nothing, so two people can't take the same report and the limit counts for the whole experience. What it costs is
	worked out in docs/ARCHITECTURE.md.

		Board.Read()                         what is on it now
		Board.Change(function(board, now)    changes it. May run again when another server was faster
			board.Entries[1].Claim = nil
			return true                      nil or false leaves everything as it was
		end)

	Everything is checked on the way in. Other scripts of the game can write there too, and older or newer versions of
	Keystone.
]]

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent.Parent
local Bus = require(Server.Bus)
local ReportReasons = require(Server.Parent.Shared.ReportReasons)

local MAP, KEY = "KeystoneCalls", "board"
--- The message that something changed.
local MESSAGE = "calls"

--- Seconds that a report waits for staff, and that one which is done with stays known to the server that it came from.
local WAIT_SECONDS = 12 * 3600
local DONE_SECONDS = 600
--- Seconds until somebody who said that they are coming has to be there, and until a claim counts no more that nobody
--- renewed, because its server is gone.
local COMING_SECONDS = 60
local CLAIM_SECONDS = 600
--- Reports on the list, and characters of all of them together. Roblox takes 32 KB for one value.
local MAX_ENTRIES = 40
local MAX_SIZE = 28000
--- Reasons that go along, the latest ones.
local MAX_REASONS = 3
--- People who can be on their way at once, and seconds that they are expected. Longer than a claim lasts: whoever loads
--- slowly still arrives as somebody who came for a reason.
local MAX_GUESTS, GUEST_SECONDS = 20, 300
--- Servers that can say how many more they have, and seconds that this counts.
local MAX_MORE, MORE_SECONDS = 40, 600
--- Seconds between two messages about changes, of all servers together.
local TELL_SECONDS = 2

--- Longest name, text, and ID that is taken.
local MAX_NAME = 80
local MAX_TEXT = ReportReasons.MAX_LENGTH * 4
local MAX_ID = 64
local MAX_NUMBER = 2 ^ 53

export type Actor = { UserId: number, Name: string, Level: number, WasHidden: boolean }
export type Reason = Actor & { Text: string, At: number }
--- Where a server is. Nobody gets into a reserved one from outside, and into a private one only who may.
export type Kind = "public" | "private" | "reserved"
export type Address = { PlaceId: number, JobId: string }
export type Home = Address & { Kind: Kind, Players: number, Max: number }
export type Claim = Actor & {
	At: number,
	--- The server that they are in, or are on their way to.
	JobId: string,
	IsComing: boolean,
}
--- A member of staff who goes to another server, for that one to know when they arrive.
export type Guest = {
	UserId: number,
	--- The server that they go to, and whom it is about.
	JobId: string,
	Target: number,
	At: number,
	--- The report that they come for, unless they only look for somebody.
	Key: string?,
	--- Where they came from.
	Back: Address?,
}
export type Closed = { By: Actor, At: number, Outcome: string }

export type Entry = {
	--- A random name that is the same in every server.
	Key: string,
	--- Whom it is about, with the level of their role where they were reported.
	UserId: number,
	Name: string,
	DisplayName: string,
	Level: number,
	Count: number,
	Reasons: { Reason },
	From: number,
	Until: number,
	--- The server where it happened.
	Home: Home,
	--- "left" when the player has left that server, "closed" when the server is gone.
	State: ("left" | "closed")?,
	Claim: Claim?,
	Closed: Closed?,
	--- Whether a replay of it waits for them, see AntiCheat/Replay/Archive.
	HasReplay: boolean,
}

export type Board = {
	Entries: { Entry },
	Guests: { Guest },
	--- Reports that a server has and that don't fit, by its JobId.
	More: { [string]: { Count: number, At: number } },
	--- Unix time of the last message about a change, and of one that is about to be sent.
	Told: number,
	Due: number,
}

local Board = {}

Board.MESSAGE = MESSAGE
Board.WAIT_SECONDS = WAIT_SECONDS
Board.COMING_SECONDS = COMING_SECONDS
Board.CLAIM_SECONDS = CLAIM_SECONDS
Board.MAX_ENTRIES = MAX_ENTRIES

local map: MemoryStoreHashMap? = nil
local problem: string? = nil

------------------------------------------------------------------------------------------- checking

local function readNumber(value: any, least: number?, most: number?): number?
	-- NaN isn't within any range.
	return if type(value) == "number"
			and value >= (least or 0)
			and value <= (most or MAX_NUMBER)
		then value
		else nil
end

local function readText(value: any, longest: number): string?
	return if type(value) == "string"
			and #value <= longest
			and utf8.len(value)
			and not string.find(value, "%c")
		then value
		else nil
end

local function readId(value: any): string?
	return if type(value) == "string"
			and #value > 0
			and #value <= MAX_ID
			and not string.find(value, "[^%w%-]")
		then value
		else nil
end

local function readActor(value: any): Actor?
	if type(value) ~= "table" then
		return nil
	end
	local userId, name, level =
		readNumber(value.UserId), readText(value.Name, MAX_NAME), readNumber(value.Level)
	return if userId
			and name
			and level
		then { UserId = userId, Name = name, Level = level, WasHidden = value.WasHidden ~= false }
		else nil
end

--- A place and a server from memory, or nil when it isn't one.
function Board.ReadAddress(value: any): Address?
	if type(value) ~= "table" then
		return nil
	end
	local placeId, jobId = readNumber(value.PlaceId, 1), readId(value.JobId)
	return if placeId and jobId and placeId % 1 == 0 then { PlaceId = placeId, JobId = jobId } else nil
end

local function readHome(value: any): Home?
	local address = Board.ReadAddress(value)
	if not address then
		return nil
	end
	local kind = value.Kind
	return {
		PlaceId = address.PlaceId,
		JobId = address.JobId,
		Kind = if kind == "private" or kind == "reserved" then kind else "public",
		Players = math.floor(readNumber(value.Players, 0, 1000) or 0),
		Max = math.floor(readNumber(value.Max, 0, 1000) or 0),
	}
end

local function readReason(value: any): Reason?
	local actor = readActor(value)
	local text = if actor then readText(value.Text, MAX_TEXT) else nil
	local at = if actor then readNumber(value.At) else nil
	return if actor
			and text
			and at
		then {
			UserId = actor.UserId,
			Name = actor.Name,
			Level = actor.Level,
			WasHidden = actor.WasHidden,
			Text = text,
			At = at,
		}
		else nil
end

local function readEntry(value: any, now: number): Entry?
	if type(value) ~= "table" then
		return nil
	end
	local key, home = readId(value.Key), readHome(value.Home)
	local userId, level = readNumber(value.UserId, 1), readNumber(value.Level)
	local name, displayName = readText(value.Name, MAX_NAME), readText(value.DisplayName, MAX_NAME)
	local from, latest = readNumber(value.From), readNumber(value.Until, 0, now + 60)
	if not (key and home and userId and level and name and displayName and from and latest) then
		return nil
	end
	local reasons = {}
	for index, raw in if type(value.Reasons) == "table" then value.Reasons else {} do
		local reason = if type(index) == "number" and index <= MAX_REASONS then readReason(raw) else nil
		if reason then
			table.insert(reasons, reason)
		end
	end
	if not reasons[1] then
		return nil
	end
	local claim: Claim? = nil
	local actor = readActor(value.Claim)
	if actor then
		local at, jobId = readNumber(value.Claim.At, 0, now + 60), readId(value.Claim.JobId)
		if at and jobId then
			claim = {
				UserId = actor.UserId,
				Name = actor.Name,
				Level = actor.Level,
				WasHidden = actor.WasHidden,
				At = at,
				JobId = jobId,
				IsComing = value.Claim.IsComing == true,
			}
		end
	end
	local closed: Closed? = nil
	if type(value.Closed) == "table" then
		local by, at = readActor(value.Closed.By), readNumber(value.Closed.At, 0, now + 60)
		local outcome = value.Closed.Outcome
		if by and at then
			closed = {
				By = by,
				At = at,
				Outcome = if outcome == "handled" or outcome == "nothing" then outcome else "unclear",
			}
		end
	end
	return {
		Key = key,
		UserId = userId,
		Name = name,
		DisplayName = displayName,
		Level = level,
		Count = math.floor(readNumber(value.Count, 1, 10000) or 1),
		Reasons = reasons,
		From = from,
		Until = latest,
		Home = home,
		State = if value.State == "left" or value.State == "closed" then value.State else nil,
		Claim = claim,
		Closed = closed,
		HasReplay = value.HasReplay == true,
	}
end

local function readGuest(value: any, now: number): Guest?
	if type(value) ~= "table" then
		return nil
	end
	local userId, target = readNumber(value.UserId, 1), readNumber(value.Target, 1)
	local jobId, at = readId(value.JobId), readNumber(value.At, 0, now + 60)
	if not (userId and target and jobId and at) or now - at >= GUEST_SECONDS then
		return nil
	end
	return {
		UserId = userId,
		JobId = jobId,
		Target = target,
		At = at,
		Key = readId(value.Key),
		Back = Board.ReadAddress(value.Back),
	}
end

--- Notes that somebody goes to a server. They can only be on one way.
function Board.Expect(board: Board, guest: Guest)
	Board.TakeGuest(board, guest.UserId)
	table.insert(board.Guests, guest)
	if #board.Guests > MAX_GUESTS then
		table.remove(board.Guests, 1)
	end
end

--- Whether a server expects somebody, and for what.
function Board.FindGuest(board: Board, userId: number, jobId: string): Guest?
	for _, guest in board.Guests do
		if guest.UserId == userId and guest.JobId == jobId then
			return guest
		end
	end
	return nil
end

--- Forgets that somebody is on their way. False when they weren't.
function Board.TakeGuest(board: Board, userId: number): boolean
	for index, guest in board.Guests do
		if guest.UserId == userId then
			table.remove(board.Guests, index)
			return true
		end
	end
	return false
end

--- Whether somebody still has a report: they are on their way and not for too long, or are there.
function Board.IsClaimed(entry: Entry, now: number): boolean
	local claim = entry.Claim
	return claim ~= nil and now - claim.At < (if claim.IsComing then COMING_SECONDS else CLAIM_SECONDS)
end

--- Everything that is in memory and can be used, without what is over.
local function read(raw: any, now: number): Board
	local board: Board = { Entries = {}, Guests = {}, More = {}, Told = 0, Due = 0 }
	if type(raw) ~= "table" then
		return board
	end
	local seen: { [string]: boolean } = {}
	for _, value in if type(raw.Entries) == "table" then raw.Entries else {} do
		local entry = if #board.Entries < MAX_ENTRIES then readEntry(value, now) else nil
		if not entry or seen[entry.Key] then
			continue
		end
		local closed = entry.Closed
		if now - entry.Until >= WAIT_SECONDS or (closed and now - closed.At >= DONE_SECONDS) then
			continue
		elseif not Board.IsClaimed(entry, now) then
			entry.Claim = nil
		end
		seen[entry.Key] = true
		table.insert(board.Entries, entry)
	end
	for _, value in if type(raw.Guests) == "table" then raw.Guests else {} do
		local guest = if #board.Guests < MAX_GUESTS then readGuest(value, now) else nil
		if guest and not Board.FindGuest(board, guest.UserId, guest.JobId) then
			table.insert(board.Guests, guest)
		end
	end
	local servers = 0
	for jobId, value in if type(raw.More) == "table" then raw.More else {} do
		local id = readId(jobId)
		local count = if id and type(value) == "table" then readNumber(value.Count, 1, 1000) else nil
		local at = if count then readNumber(value.At, 0, now + 60) else nil
		if id and count and at and now - at < MORE_SECONDS and servers < MAX_MORE then
			servers += 1
			board.More[id] = { Count = math.floor(count), At = at }
		end
	end
	board.Told = readNumber(raw.Told, 0, now + 60) or 0
	board.Due = readNumber(raw.Due, 0, now + 60) or 0
	return board
end

------------------------------------------------------------------------------------------ changing

--- Whether an entry should make room before another: those that are done, then what the fewest players said, then what
--- has waited longest. Nobody loses one that somebody has just taken.
function Board.IsLess(entry: Entry, other: Entry): boolean
	if (entry.Closed ~= nil) ~= (other.Closed ~= nil) then
		return entry.Closed ~= nil
	elseif (entry.Claim ~= nil) ~= (other.Claim ~= nil) then
		return entry.Claim == nil
	elseif entry.Count ~= other.Count then
		return entry.Count < other.Count
	end
	return entry.Until < other.Until
end

local function dropLeast(board: Board)
	local least = 1
	for index, entry in board.Entries do
		if Board.IsLess(entry, board.Entries[least]) then
			least = index
		end
	end
	table.remove(board.Entries, least)
end

--- Whether a new entry finds room without pushing out one that matters more.
function Board.HasRoom(board: Board, entry: Entry): boolean
	if #board.Entries < MAX_ENTRIES then
		return true
	end
	for _, other in board.Entries do
		if Board.IsLess(other, entry) then
			return true
		end
	end
	return false
end

--- Makes everything fit: reasons go before reports do.
local function fit(board: Board)
	while #board.Entries > MAX_ENTRIES do
		dropLeast(board)
	end
	for _, entry in board.Entries do
		while #entry.Reasons > MAX_REASONS do
			table.remove(entry.Reasons, 1)
		end
	end
	for _ = 1, MAX_REASONS - 1 do
		if #HttpService:JSONEncode(board) <= MAX_SIZE then
			return
		end
		for _, entry in board.Entries do
			if #entry.Reasons > 1 then
				table.remove(entry.Reasons, 1)
			end
		end
	end
	while #board.Entries > 0 and #HttpService:JSONEncode(board) > MAX_SIZE do
		dropLeast(board)
	end
end

--- Whether other servers can be called at all from here. Not from Studio, and not from a place that isn't published.
function Board.IsPossible(): boolean
	return map ~= nil
end

--- Why it doesn't work right now, or nil.
function Board.GetProblem(): string?
	return problem
end

local function note(ok: boolean, result: any)
	problem = if ok then nil else tostring(result)
end

--- What is on it, or nil when it couldn't be read. Yields.
function Board.Read(): Board?
	local store = map
	if not store then
		return nil
	end
	local ok, raw = pcall(store.GetAsync, store, KEY)
	note(ok, raw)
	return if ok then read(raw, os.time()) else nil
end

--- Changes what is on it, and tells the other servers. The function gets the board and the time, changes it, and returns
--- whether it did. It must not yield, and can run several times. Returns whether that worked, which it also did when
--- there was nothing to change, and what is on it now. "last" is for a server that closes: it waits until the others are
--- told, since nothing runs in it later. Yields.
function Board.Change(change: (board: Board, now: number) -> boolean?, mode: "last"?): (boolean, Board?)
	local store = map
	if not store then
		return false, nil
	end
	local latest: Board? = nil
	local tellIn: number? = nil
	local ok, result = pcall(store.UpdateAsync, store, KEY, function(raw: any): any
		local now = os.time()
		local board = read(raw, now)
		latest, tellIn = board, nil
		if not change(board, now) then
			return nil
		end
		fit(board)
		if board.Due <= now or board.Due > now + TELL_SECONDS + 1 then
			-- Nobody is about to send one that comes after this change.
			local wait = math.max(0, board.Told + TELL_SECONDS - now)
			board.Told, board.Due = now + wait, now + wait
			tellIn = wait
		end
		return board
	end, WAIT_SECONDS)
	note(ok, result)
	if not ok then
		return false, nil
	end
	if tellIn and mode == "last" then
		Bus.Send(MESSAGE)
	elseif tellIn then
		task.delay(tellIn, Bus.Send, MESSAGE)
	end
	return true, latest
end

--- A new random name for an entry.
function Board.NewKey(): string
	return string.lower(string.sub(string.gsub(HttpService:GenerateGUID(false), "%-", ""), 1, 16))
end

--- Called once.
function Board.Start()
	if game.GameId ~= 0 and game.JobId ~= "" and not RunService:IsStudio() then
		map = MemoryStoreService:GetHashMap(MAP)
	end
end

return Board
