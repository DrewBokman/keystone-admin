--!strict
--[[
	Replays that wait in memory which all servers share, so that staff can watch in one server what somebody did in
	another, also when that one is gone.

	Not all of them: 5000 busy servers could make a million in a few hours, 4 GB of them, and Roblox gives the whole
	experience 64 KB and 1.2 KB for each player. So Keystone takes less than half of that for them, and leaves the rest to
	reports, which come first, and to the game. When it is full, the oldest make room, those that belong to reports last,
	and what was only found has to wait while everything there is younger than half an hour.

		KeystoneReplays       the replays, packed, in pieces
		KeystoneReplayList    by user ID, what there is of somebody
		KeystoneReplayOrder   all of them, the ones to give up first at the front
		KeystoneServers       the servers that run now and how many players they have, to know how much room there is

	Everything has the same time to live, Config.AntiCheat.ReplayHours. The list of somebody is written again for each new
	one, so what it says about one has its own end. It is written last, so that nobody finds one that isn't there completely.
]]

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent.Parent
local Bus = require(Server.Bus)
local Pack = require(script.Parent.Pack)
local Settings = require(Server.Settings)

--- Characters of one replay at most, which is about 24 seconds of somebody and of five others, and of one piece. Roblox
--- takes 32 KB for one value.
local MAX_SIZE, PIECE = 9000, 20000
--- Replays of one player.
local MOST_EACH = 4
--- The part of the memory that they may take, what Roblox gives an experience, and for each player.
local PART = 0.4
local BASE_BYTES, USER_BYTES = 64 * 1024, 1.2 * 1024
--- What one takes on top: its names, its place in the list and in the order.
local EXTRA_BYTES = 700
--- What is assumed of one whose size isn't known.
local USUAL_BYTES = 5000
--- Up to so many are looked at one by one. When there are more, so many of the oldest say how large they are.
local FEW, SAMPLE = 12, 3
--- Most that make room for one.
local MAX_EVICTED = 3
--- Seconds that one counts as younger: for a report, and when what was found counted.
local WORTH: { [string]: number } = { report = 3 * 3600, found = 3600, asked = 0 }
--- Seconds that what is there stays before something that was only found takes its place, and until that is tried again.
local LEAST_STAY = 1800
local FULL_SECONDS = 300
--- Replays that a server can send at once, and seconds until it can send one more.
local BURST, REGAIN_SECONDS = 3, 60
--- Seconds between two notes that a server runs, and until it counts as gone. How many others are asked how large they
--- are, and how long that counts.
local ALIVE_SECONDS, GONE_SECONDS = 600, 1500
local CENSUS_SAMPLE, CENSUS_SECONDS = 10, 600
--- Most seconds that a closing server waits for replays that are on their way.
local CLOSE_SECONDS = 15
--- Seconds that a list counts.
local KNOWN_SECONDS = 45
--- Lists that are remembered.
local MAX_LISTS = 200
--- Most hours, whatever the setting says.
local MAX_HOURS = 24

export type Why = "found" | "report" | "asked"

--- What the list says about one.
export type Info = {
	Key: string,
	At: number,
	Why: Why,
	Text: string,
	Findings: number,
	--- When it goes, in Unix time. The memory forgets the recording by itself then.
	Until: number,
	--- Of the role that they had there.
	Level: number,
	PlaceId: number,
	JobId: string,
	--- Of the place.
	Version: number,
	Pieces: number,
	--- Whether that server still runs, as far as is known.
	IsRunning: boolean,
}

type Waiting = {
	Info: Info,
	UserId: number,
	Replay: Pack.Replay,
	--- Whether somebody waits for it, or it belongs to a report.
	IsUrgent: boolean,
	Done: (isSent: boolean) -> (),
}

local Archive = {}

--- Called with a user ID when more is known about their replays.
Archive.OnLoaded = nil :: ((userId: number) -> ())?

local replays: MemoryStoreHashMap? = nil
local lists: MemoryStoreHashMap? = nil
local order: MemoryStoreSortedMap? = nil
local servers: MemoryStoreSortedMap? = nil

local known: { [number]: { At: number, List: { Info } } } = {}
local loading: { [number]: boolean } = {}
local waiting: { Waiting } = {}
local isSending = false
local tokens, tokensAt = BURST, os.clock()
local fullUntil, brokenUntil = -math.huge, -math.huge
local users, usersAt = 0, -math.huge
--- Whether the others were told that this server runs, or by now that it closes.
local isNoted = false
local problem: string? = nil

--- Whether replays go to other servers at all.
function Archive.IsOn(): boolean
	return replays ~= nil and Settings.AntiCheat.Replays and Settings.AntiCheat.ReplayHours > 0
end

--- Why it doesn't work right now, or nil.
function Archive.GetProblem(): string?
	return problem
end

local function getSeconds(): number
	return math.floor(math.clamp(Settings.AntiCheat.ReplayHours, 0, MAX_HOURS) * 3600)
end

--- Does one request. The second result is what it gave.
local function try(action: () -> ...any): (boolean, any)
	local ok, result = pcall(action)
	problem = if ok then nil else tostring(result)
	return ok, result
end

------------------------------------------------------------------------------------------- reading

local function readNumber(value: any, least: number, most: number): number?
	return if type(value) == "number" and value >= least and value <= most then value else nil
end

local function readText(value: any, longest: number, pattern: string): string?
	return if type(value) == "string"
			and #value > 0
			and #value <= longest
			and utf8.len(value)
			and not string.find(value, pattern)
		then value
		else nil
end

local function readInfo(value: any, now: number): Info?
	if type(value) ~= "table" then
		return nil
	end
	local key, jobId = readText(value.Key, 40, "[^%w]"), readText(value.JobId, 64, "[^%w%-]")
	local at, level =
		readNumber(value.At, now - MAX_HOURS * 3600, now + 60), readNumber(value.Level, 0, 2 ^ 53)
	local ends = readNumber(value.Until, now + 1, now + MAX_HOURS * 3600 + 60)
	local placeId, version = readNumber(value.PlaceId, 1, 2 ^ 53), readNumber(value.Version, 0, 2 ^ 53)
	local text, pieces = readText(value.Text, 300, "%c"), readNumber(value.Pieces, 1, 4)
	local why = value.Why
	if not (key and jobId and at and ends and level and placeId and version and text and pieces) then
		return nil
	elseif why ~= "found" and why ~= "report" and why ~= "asked" then
		return nil
	end
	return {
		Key = key,
		At = at,
		Until = ends,
		Why = why,
		Text = text,
		Findings = math.floor(readNumber(value.Findings, 0, 1000) or 0),
		Level = level,
		PlaceId = placeId,
		JobId = jobId,
		Version = version,
		Pieces = math.floor(pieces),
		IsRunning = false,
	}
end

local function readList(raw: any): { Info }
	local list = {}
	local now = os.time()
	for _, value in if type(raw) == "table" then raw else {} do
		local info = if #list < MOST_EACH then readInfo(value, now) else nil
		if info then
			table.insert(list, info)
		end
	end
	return list
end

--- What is known about the replays of somebody in other servers, newest first. Load finds out.
function Archive.Get(userId: number): { Info }
	local entry = known[userId]
	if not entry or not Archive.IsOn() then
		return {}
	end
	local list, now = entry.List, os.time()
	for index = #list, 1, -1 do
		if list[index].Until <= now then
			table.remove(list, index)
		end
	end
	return list
end

--- Finds out what there is of somebody, unless that was a moment ago. With isNow, in any case. Yields.
function Archive.Load(userId: number, isNow: boolean?)
	local store, running = lists, servers
	if not store or not running or not Archive.IsOn() then
		return
	end
	while loading[userId] do
		task.wait()
	end
	local entry = known[userId]
	if entry and not isNow and os.clock() - entry.At < KNOWN_SECONDS then
		return
	end
	loading[userId] = true
	local ok, raw = try(function()
		return store:GetAsync(tostring(userId))
	end)
	if ok then
		local list = {}
		local alive: { [string]: boolean } = { [Bus.Id] = true }
		for _, info in readList(raw) do
			if info.JobId == Bus.Id then
				-- This server has that one itself, with more people on it.
				continue
			elseif alive[info.JobId] == nil then
				local isKnown, count = try(function()
					return running:GetAsync(info.JobId)
				end)
				alive[info.JobId] = isKnown and count ~= nil
			end
			info.IsRunning = alive[info.JobId]
			table.insert(list, info)
		end
		table.sort(list, function(a: Info, b: Info)
			return a.At > b.At
		end)
		local count = 0
		for other, one in known do
			count += 1
			if os.clock() - one.At >= KNOWN_SECONDS * 4 or count > MAX_LISTS then
				known[other] = nil
			end
		end
		known[userId] = { At = os.clock(), List = list }
	elseif entry then
		-- Not again right away.
		entry.At = os.clock()
	end
	loading[userId] = nil
	if ok and Archive.OnLoaded then
		Archive.OnLoaded(userId)
	end
end

--- Gets a replay. Nil and a sentence when it isn't there any more or can't be read. Yields.
function Archive.Fetch(info: Info): (Pack.Replay?, string?)
	local store = replays
	if not store or not Archive.IsOn() then
		return nil, "Replays of other servers are turned off in this game."
	end
	local pieces = {}
	for index = 1, info.Pieces do
		local ok, text = try(function()
			return store:GetAsync(`{info.Key}/{index}`)
		end)
		if not ok then
			return nil, "Other servers can't be reached right now. Try again in a moment."
		elseif type(text) ~= "string" then
			return nil, "That replay isn't kept any more. Old ones make room for new ones."
		end
		table.insert(pieces, text)
	end
	local replay = Pack.Read(table.concat(pieces))
	if not replay then
		return nil, "That replay is damaged and can't be played."
	end
	return replay, nil
end

------------------------------------------------------------------------------------------- sending

--- Estimates how many players the experience has: how many servers there are, and how many players a few of them have.
local function countUsers(): number
	local store = servers
	local own = #Players:GetPlayers()
	if not store then
		return own
	elseif os.clock() - usersAt < CENSUS_SECONDS then
		return math.max(users, own)
	end
	usersAt = os.clock()
	local ok, count = try(function()
		return store:GetSizeAsync()
	end)
	if ok and type(count) == "number" and count > 1 then
		-- From anywhere in the middle: they are in the order of their IDs, which are random.
		local from = string.lower(string.sub(HttpService:GenerateGUID(false), 1, 4))
		local found, list = try(function()
			return store:GetRangeAsync(Enum.SortDirection.Ascending, CENSUS_SAMPLE, { key = from })
		end)
		local sum, amount = own, 1
		for _, item in if found and type(list) == "table" then list else {} do
			if type(item.value) == "number" and item.value >= 0 and item.value <= 1000 then
				sum += item.value
				amount += 1
			end
		end
		users = math.floor(count * sum / amount)
	else
		users = own
	end
	return math.max(users, own)
end

local function getSize(value: any): number
	return EXTRA_BYTES
		+ (readNumber(if type(value) == "table" then value.Size else nil, 0, MAX_SIZE) or USUAL_BYTES)
end

--- Whether some still wait or are on their way.
function Archive.IsSending(): boolean
	return isSending
end

--- Deletes one: from the order last, so that it is found again when something fails. Yields.
local function evict(key: string, value: any): boolean
	local store, index, line = replays, lists, order
	if not store or not index or not line then
		return false
	end
	local userId = if type(value) == "table" then readNumber(value.UserId, 1, 2 ^ 53) else nil
	local pieces = if type(value) == "table" then readNumber(value.Pieces, 1, 4) or 1 else 1
	local ok = true
	if userId then
		ok = try(function()
			index:UpdateAsync(tostring(userId), function(raw: any): any
				local list = {}
				local isFound = false
				local now = os.time()
				for _, info in if type(raw) == "table" then raw else {} do
					if type(info) == "table" and info.Key == key then
						isFound = true
					elseif readInfo(info, now) then
						table.insert(list, info)
					end
				end
				return if isFound then list else nil
			end, getSeconds())
		end)
		known[userId] = nil
	end
	for piece = 1, pieces do
		ok = try(function()
			store:RemoveAsync(`{key}/{piece}`)
		end) and ok
	end
	return ok and try(function()
		line:RemoveAsync(key)
	end)
end

--- Makes room for one of a size and a rank. False when there is none, or the memory doesn't answer. Yields.
local function makeRoom(size: number, rank: number, isUrgent: boolean): boolean
	local line = order
	if not line then
		return false
	end
	local limit = PART * (BASE_BYTES + USER_BYTES * countUsers())
	local isCounted, count = try(function()
		return line:GetSizeAsync()
	end)
	if not isCounted or type(count) ~= "number" then
		return false
	end
	local isListed, oldest = try(function()
		return line:GetRangeAsync(Enum.SortDirection.Ascending, if count <= FEW then FEW else SAMPLE)
	end)
	if not isListed or type(oldest) ~= "table" then
		return false
	end
	local taken = 0
	for _, item in oldest do
		taken += getSize(item.value)
	end
	if count > #oldest then
		taken = taken / math.max(1, #oldest) * count
	end
	local now = os.time()
	-- First which ones, so that none goes for nothing.
	local going = {}
	for _, item in oldest do
		if taken + size + EXTRA_BYTES <= limit then
			break
		end
		local other = readNumber(item.sortKey, 0, 2 ^ 53) or 0
		local isForReport = type(item.value) == "table" and item.value.Why == "report"
		local mayGo = if isUrgent
			then not isForReport or other < rank
			else other < rank and other + LEAST_STAY <= now
		if mayGo and #going < MAX_EVICTED then
			table.insert(going, item)
			taken -= getSize(item.value)
		end
	end
	if taken + size + EXTRA_BYTES > limit then
		return false
	end
	for _, item in going do
		if not evict(item.key, item.value) then
			return false
		end
	end
	return true
end

--- Notes that this server runs, or that it doesn't any more. Yields.
local function note(isRunning: boolean)
	local store = servers
	if not store then
		return
	end
	isNoted = true
	try(function()
		if isRunning then
			store:SetAsync(Bus.Id, #Players:GetPlayers(), GONE_SECONDS)
		else
			store:RemoveAsync(Bus.Id)
		end
	end)
end

--- Sends one. Returns whether it is where others find it. Yields.
local function send(entry: Waiting): boolean
	local store, index, line = replays, lists, order
	if not store or not index or not line then
		return false
	end
	local info, userId = entry.Info, entry.UserId
	if not isNoted then
		-- It has just started. Others would take it for one that is gone.
		note(true)
	end
	local text, others = Pack.Write(entry.Replay, MAX_SIZE)
	if not text then
		return false
	end
	local rank = info.At + (if info.Why == "found" and info.Findings == 0 then 0 else WORTH[info.Why])
	if not makeRoom(#text, rank, entry.IsUrgent) then
		if not entry.IsUrgent then
			fullUntil = os.clock() + FULL_SECONDS
		end
		return false
	end
	local seconds = getSeconds()
	info.Pieces, info.Until = math.ceil(#text / PIECE), os.time() + seconds
	local on = {}
	for place = 1, others do
		table.insert(on, entry.Replay.Others[place].UserId)
	end
	-- Into the order first: what is in there gets deleted at some time, whatever happens to the rest of this.
	local ok = try(function()
		line:SetAsync(
			info.Key,
			{ UserId = userId, Why = info.Why, Pieces = info.Pieces, Size = #text, On = on },
			seconds,
			rank
		)
	end)
	for piece = 1, info.Pieces do
		ok = ok
			and try(function()
				local first = (piece - 1) * PIECE + 1
				store:SetAsync(`{info.Key}/{piece}`, string.sub(text, first, first + PIECE - 1), seconds)
			end)
	end
	local dropped: { Info } = {}
	ok = ok
		and try(function()
			index:UpdateAsync(tostring(userId), function(raw: any): any
				local list = readList(raw)
				table.insert(list, info)
				table.sort(list, function(a: Info, b: Info)
					return a.At + WORTH[a.Why] > b.At + WORTH[b.Why]
				end)
				dropped = {}
				while #list > MOST_EACH do
					table.insert(dropped, table.remove(list) :: Info)
				end
				return list
			end, seconds)
		end)
	for _, old in dropped do
		evict(old.Key, { Pieces = old.Pieces })
	end
	return ok
end

--- Sends what waits, one after another, the urgent ones first.
local function sendAll()
	if isSending then
		return
	end
	isSending = true
	while waiting[1] do
		local first = 1
		for index, entry in waiting do
			if entry.IsUrgent and not waiting[first].IsUrgent then
				first = index
			end
		end
		local entry = table.remove(waiting, first) :: Waiting
		local ok, isSent = pcall(send, entry)
		if not ok then
			warn(`[Keystone] A replay could not be shared: {isSent}`)
		end
		if ok and not isSent and problem then
			brokenUntil = os.clock() + FULL_SECONDS / 5
		end
		entry.Done(ok and isSent == true)
	end
	isSending = false
end

--- Whether another one can be sent now. Urgent ones are for a report, or somebody waits for them.
local function maySend(isUrgent: boolean): boolean
	local now = os.clock()
	tokens = math.min(BURST, tokens + (now - tokensAt) / REGAIN_SECONDS)
	tokensAt = now
	if not isUrgent and (now < fullUntil or now < brokenUntil) then
		return false
	end
	-- One is always left for those.
	return tokens >= (if isUrgent then 1 else 2)
end

--- Sends a replay to where all servers find it, and says how it went. Returns its key, or nil when nothing can be sent
--- right now. Doesn't yield.
function Archive.Share(
	userId: number,
	about: { At: number, Why: Why, Text: string, Findings: number, Level: number },
	replay: Pack.Replay,
	isUrgent: boolean,
	done: (isSent: boolean) -> ()
): string?
	if not Archive.IsOn() or not maySend(isUrgent) then
		return nil
	end
	tokens -= 1
	local info: Info = {
		Key = string.lower((string.gsub(HttpService:GenerateGUID(false), "%-", ""))),
		At = about.At,
		-- Counts from when it is sent.
		Until = 0,
		Why = about.Why,
		Text = about.Text,
		Findings = about.Findings,
		Level = math.min(about.Level, 1e9),
		PlaceId = game.PlaceId,
		JobId = Bus.Id,
		Version = game.PlaceVersion,
		Pieces = 1,
		IsRunning = true,
	}
	table.insert(waiting, {
		Info = info,
		UserId = userId,
		Replay = replay,
		IsUrgent = isUrgent,
		Done = done,
	})
	task.spawn(sendAll)
	return info.Key
end

--- Forgets what is known about the replays of somebody, but deletes nothing.
function Archive.Forget(userId: number)
	known[userId] = nil
end

--- Deletes all replays of somebody, and those that they are on. Returns whether that worked. Yields.
function Archive.Erase(userId: number): boolean
	known[userId] = nil
	local line = order
	if not line then
		return true
	end
	local ok = true
	local after: any = nil
	while true do
		local isListed, list = try(function()
			return line:GetRangeAsync(Enum.SortDirection.Ascending, 100, after)
		end)
		if not isListed or type(list) ~= "table" then
			return false
		end
		for _, item in list do
			local value = item.value
			local isOn = type(value) == "table"
				and (
					value.UserId == userId
					or (type(value.On) == "table" and table.find(value.On, userId) ~= nil)
				)
			if isOn then
				ok = evict(item.key, value) and ok
			end
		end
		local last = list[#list]
		if #list < 100 then
			break
		end
		after = { key = last.key, sortKey = last.sortKey }
	end
	local index = lists
	return ok and index ~= nil and try(function()
		index:RemoveAsync(tostring(userId))
	end)
end

--- Called once.
function Archive.Start()
	if game.GameId == 0 or game.JobId == "" or RunService:IsStudio() then
		return
	end
	replays = MemoryStoreService:GetHashMap("KeystoneReplays")
	lists = MemoryStoreService:GetHashMap("KeystoneReplayList")
	order = MemoryStoreService:GetSortedMap("KeystoneReplayOrder")
	servers = MemoryStoreService:GetSortedMap("KeystoneServers")
	local isClosing = false
	task.spawn(function()
		task.wait(5 + math.random() * 10)
		while not isClosing do
			if Archive.IsOn() then
				note(true)
			end
			task.wait(ALIVE_SECONDS * (0.9 + math.random() * 0.2))
		end
	end)
	game:BindToClose(function()
		isClosing = true
		if Archive.IsOn() then
			note(false)
		end
		-- What is on its way still arrives. Roblox waits for 30 seconds.
		local deadline = os.clock() + CLOSE_SECONDS
		while isSending and os.clock() < deadline do
			task.wait()
		end
	end)
end

return Archive
