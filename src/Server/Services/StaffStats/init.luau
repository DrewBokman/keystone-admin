--!strict
--[[
	Counts what staff do: reports that they take and close and how fast, warnings, mutes, kicks, bans, and the days on
	which they were there. For the owner to see how the work is shared, and for everybody to see their own.

	Only numbers of whole days are kept, for 30 days, and never whom something was about. Counting only changes tables in
	this server and never waits. Every few minutes, and when somebody leaves, what came together is added to one small key
	of that person. Each such batch has a name that is saved with it, so none is added twice, whatever a data store
	answers.

	What can be done to look busy doesn't count:

	  * A command for several people is one thing, and so is doing the same to the same person again on that day in this
	    server. No other server is told whom something was about.
	  * A report counts once for each person, however often they take, drop and close it. One that only they sent
	    themselves doesn't count, and neither does one of those whose report about the same player counted for them on
	    that day already. Otherwise a friend could send them one after another.
	  * What is undone, and what they open again themselves, is taken back.
	  * Scheduled events aren't somebody's work.

	Times run from the first report about a player, or from when somebody else opened it again, or from when the person came
	to the server if that was later: nobody is slow because of what happened before they were there. Leaving for a moment
	doesn't begin a new time for a report that they had seen.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Bus = require(Server.Bus)
local Names = require(Server.Names)
local Numbers = require(script.Numbers)
local Permissions = require(Server.Permissions)
local Reports = require(Server.Services.Reports)
local Settings = require(Server.Settings)
local StandIn = require(Server.StandIn)
local Store = require(Server.Store)

--- Lets somebody see the numbers of everybody below them.
local VIEW = "staff.stats"
--- Days count for whoever has one of these. Others can have a role that has nothing to do with it.
local WORK = {
	"moderation.reports",
	"moderation.warn",
	"moderation.mute",
	"moderation.kick",
	"moderation.ban",
}
--- Who there are numbers of, with the last day of each. The numbers themselves have a key for each person below it.
local INDEX = "staffstats"
local PREFIX = "staffstats/"
--- The message to other servers to forget somebody.
local FORGET = "staffstats.forget"

--- Seconds between two times that what came together is saved.
local SAVE_SECONDS = 150
--- Minutes in a server that make a day one on which somebody was there.
local ACTIVE_MINUTES = 5
--- Names of batches that are kept with the numbers. One is only asked for again right after it.
local BATCHES = 6
--- Seconds that numbers from other servers are kept here, and those of people who weren't there today, whose numbers hardly
--- change. Loading all of a large team each time would take much of what a small server may load.
local FRESH_SECONDS = 60
local QUIET_SECONDS = 600
--- Seconds that the roles of people are kept who aren't here.
local ROLE_SECONDS = 600
--- Seconds after which somebody who comes back is new to the reports that they had seen.
local AWAY_SECONDS = 600
--- Most people in one answer, those who were there last first, and how many are loaded at once.
local MAX_PEOPLE = 100
local WORKERS = 8
--- Seconds that a server which closes waits for saving.
local CLOSE_SECONDS = 20

export type Action = "Warnings" | "Mutes" | "Kicks" | "Bans"

--- What came together in this server for one person.
type Pending = {
	Days: Numbers.Days,
	--- What is being saved, under the name that it keeps until that worked.
	Batch: { Id: string, Days: Numbers.Days }?,
	IsSaving: boolean,
}

--- Something that was counted once, for one person or several.
type Deed = { Day: number, IsBack: boolean }

--- A report that somebody closed, to be able to take that back.
type Closing = { Day: number, Outcome: string, Range: string }

--- What somebody did about one report, by their user ID, and who opened it again last.
type Work = {
	Taken: { [number]: boolean },
	Closed: { [number]: Closing },
	Reopened: { [number]: boolean },
	Again: { By: number, At: number }?,
}

--- When somebody came, and from when to when they were here before that, if they were only away for a moment.
type Stay = { From: number, Until: number?, Before: { From: number, Until: number }? }

local StaffStats = {}

StaffStats.VIEW = VIEW

local pending: { [number]: Pending } = {}
--- By day, person, action and whom it was about. Only of today.
local deeds: { [string]: Deed } = {}
--- By person, kind of work, whom a report was about and who sent it: the number of the report that counted. Only of today.
local seen: { [string]: number } = {}
local deedsDay = 0
local work: { [Reports.Report]: Work } = setmetatable({}, { __mode = "k" }) :: any
--- Since when people are in this server, by user ID, and minutes that staff were here today.
local stays: { [number]: Stay } = {}
local minutes: { [Player]: { Day: number, Count: number } } = {}
--- The day that is in the index for people.
local indexed: { [number]: number } = {}

--- What was read last, with the time of os.clock.
local index: { At: number, People: { [number]: number } }? = nil
local loaded: { [number]: { At: number, Days: Numbers.Days } } = {}
local roles: { [number]: { At: number, Role: Permissions.Role, IsCertain: boolean } } = {}

function StaffStats.IsOn(): boolean
	return Settings.Moderation.StaffStats
end

--- Whether somebody with a role has work that is counted.
local function hasWork(role: Permissions.Role): boolean
	for _, permission in WORK do
		if Permissions.RoleHas(role, permission) then
			return true
		end
	end
	return false
end

------------------------------------------------------------------------------------- counting

local function pendingOf(userId: number): Pending
	local own = pending[userId]
	if not own then
		own = { Days = {}, Batch = nil, IsSaving = false } :: Pending
		pending[userId] = own
	end
	return own :: Pending
end

--- Whether what somebody does counts.
local function isCounted(by: Player): boolean
	return StaffStats.IsOn() and not StandIn.Is(by) and Permissions.GetRole(by).Level > 0
end

--- Counts something that a person did just now. Whoever does something was there.
local function count(userId: number, field: string)
	local own, today = pendingOf(userId), Numbers.Today()
	Numbers.Count(own.Days, today, field, 1)
	Numbers.NoteActive(own.Days, today)
end

--- Begins again on a new day with what counts only once a day.
local function forgetOldDay(today: number)
	if deedsDay ~= today then
		deedsDay = today
		table.clear(deeds)
		table.clear(seen)
	end
end

local function nameDeed(userId: number, action: Action, target: number): string
	return `{userId} {action} {target}`
end

--- Notes that somebody warned, muted, kicked or banned people. Call it once for a command, when it worked.
function StaffStats.Count(by: Player, action: Action, targets: { number })
	if not isCounted(by) then
		return
	end
	local today = Numbers.Today()
	forgetOldDay(today)
	local deed: Deed = { Day = today, IsBack = false }
	local isNew = false
	for _, target in targets do
		local name = nameDeed(by.UserId, action, target)
		local known = deeds[name]
		if not known or known.IsBack then
			deeds[name] = deed
			isNew = true
		end
	end
	if isNew then
		count(by.UserId, action)
	end
end

--- Takes something back that was undone by whoever did it. For several people, undoing it for one is enough.
function StaffStats.TakeBack(userId: number, action: Action, target: number)
	local deed = deeds[nameDeed(userId, action, target)]
	if deed and not deed.IsBack then
		deed.IsBack = true
		Numbers.Count(pendingOf(userId).Days, deed.Day, action, -1)
	end
end

--- Whether nobody but this person sent a report.
local function isOwn(report: Reports.Report, userId: number): boolean
	return report.Count == 1 and report.Reasons[1] ~= nil and report.Reasons[1].UserId == userId
end

--- Whether a report is news for somebody today: one of those who sent it hasn't sent them one about the same player that
--- counted. Kind is what they do about it. Call it when nothing else keeps it from counting, since it remembers that.
local function isNews(report: Reports.Report, userId: number, kind: string): boolean
	forgetOldDay(Numbers.Today())
	local names = {}
	local is = false
	for _, reason in report.Reasons do
		if reason.UserId ~= userId then
			local name = `{userId} {kind} {report.UserId} {reason.UserId}`
			is = is or seen[name] == nil or seen[name] == report.Id
			table.insert(names, name)
		end
	end
	for _, name in names do
		seen[name] = seen[name] or report.Id
	end
	return is
end

local function workOf(report: Reports.Report): Work
	local own = work[report]
	if not own then
		own = { Taken = {}, Closed = {}, Reopened = {}, Again = nil } :: Work
		work[report] = own
	end
	return own :: Work
end

--- The range of the time that a report has waited for somebody.
local function rangeOf(report: Reports.Report, by: Player): string
	local from, again = report.From, workOf(report).Again
	if again and again.By ~= by.UserId then
		from = math.max(from, again.At)
	end
	local stay = stays[by.UserId]
	if stay then
		local before = stay.Before
		-- They saw it before they went away for a moment.
		local isKnown = before ~= nil and from <= before.Until
		from = math.max(from, if before and isKnown then before.From else stay.From)
	end
	return Numbers.RangeOf(math.max(0, os.time() - from))
end

--- Notes that somebody took a report.
function StaffStats.Taken(by: Player, report: Reports.Report)
	local done = workOf(report).Taken
	if not isCounted(by) or done[by.UserId] or not isNews(report, by.UserId, "Taken") then
		return
	end
	done[by.UserId] = true
	count(by.UserId, "Taken")
	Numbers.CountTime(pendingOf(by.UserId).Days, Numbers.Today(), "TakeTimes", rangeOf(report, by), 1)
end

--- "handled" is counted as Handled.
local function fieldOf(outcome: string): string
	return (string.gsub(outcome, "^%l", string.upper))
end

--- Notes that somebody closed a report, and what came of it.
function StaffStats.Closed(by: Player, report: Reports.Report, outcome: Reports.Outcome)
	local done = workOf(report).Closed
	if not isCounted(by) or done[by.UserId] or not isNews(report, by.UserId, "Closed") then
		return
	end
	local closing: Closing =
		{ Day = Numbers.Today(), Outcome = fieldOf(outcome), Range = rangeOf(report, by) }
	done[by.UserId] = closing
	count(by.UserId, "Closed")
	count(by.UserId, closing.Outcome)
	Numbers.CountTime(pendingOf(by.UserId).Days, closing.Day, "CloseTimes", closing.Range, 1)
end

--- Notes that a report was opened again that somebody had closed. By themselves, that takes the closing back. By somebody
--- else it counts for whoever closed it, once.
function StaffStats.Reopened(by: Player, report: Reports.Report, closedBy: number)
	local own = workOf(report)
	own.Again = { By = by.UserId, At = os.time() }
	if not isCounted(by) then
		return
	end
	if closedBy ~= by.UserId then
		if not own.Reopened[closedBy] and not isOwn(report, closedBy) then
			own.Reopened[closedBy] = true
			-- Not a day on which they were there.
			Numbers.Count(pendingOf(closedBy).Days, Numbers.Today(), "Reopened", 1)
		end
		return
	end
	local closing = own.Closed[closedBy]
	if closing and not own.Reopened[closedBy] then
		own.Closed[closedBy] = nil
		local days = pendingOf(closedBy).Days
		Numbers.Count(days, closing.Day, "Closed", -1)
		Numbers.Count(days, closing.Day, closing.Outcome, -1)
		Numbers.CountTime(days, closing.Day, "CloseTimes", closing.Range, -1)
	end
end

------------------------------------------------------------------------------------- saving

type Saved = { Days: Numbers.Days, Batches: { string } }

local function read(value: any): Saved
	local saved = if type(value) == "table" then value else {}
	local batches = {}
	for _, name in if type(saved.Batches) == "table" then saved.Batches else {} do
		if type(name) == "string" then
			table.insert(batches, name)
		end
	end
	return { Days = Numbers.Read(saved.Days), Batches = batches }
end

--- The index out of saved data: the last day of each person by user ID.
local function readIndex(value: any): { [number]: number }
	local people: { [number]: number } = {}
	for key, day in if type(value) == "table" and type(value.People) == "table" then value.People else {} do
		local userId = tonumber(key)
		if userId and type(day) == "number" then
			people[userId] = day
		end
	end
	return people
end

local function writeIndex(people: { [number]: number }): any
	local saved = {}
	for userId, day in people do
		saved[tostring(userId)] = day
	end
	return { People = saved }
end

--- Puts somebody into the index, once a day. Without it nobody would find their numbers, nor delete them when they are old.
--- Returns whether they are in it. Yields.
local function noteInIndex(userId: number, today: number): boolean
	if indexed[userId] == today then
		return true
	end
	indexed[userId] = today
	local ok = Store.Update(INDEX, function(current)
		local people = readIndex(current)
		if people[userId] and people[userId] >= today then
			return nil
		end
		people[userId] = today
		return writeIndex(people)
	end)
	if not ok then
		indexed[userId] = nil
	end
	return ok
end

--- Takes somebody out of the index. Returns whether they aren't in it any more. Yields.
local function removeFromIndex(userId: number): boolean
	return (
		Store.Update(INDEX, function(current)
			local people = readIndex(current)
			if not people[userId] then
				return nil
			end
			people[userId] = nil
			return writeIndex(people)
		end)
	)
end

--- Adds what came together for somebody to what is saved. What fails is tried again the next time, under the same name.
--- Yields.
local function save(userId: number)
	local own = pending[userId]
	if not own or own.IsSaving then
		return
	end
	local batch = own.Batch
	if not batch then
		if next(own.Days) == nil then
			if not Players:GetPlayerByUserId(userId) then
				pending[userId] = nil
			end
			return
		end
		batch = { Id = string.sub(HttpService:GenerateGUID(false), 1, 13), Days = own.Days }
		own.Batch, own.Days = batch, {}
	end
	local new = batch :: { Id: string, Days: Numbers.Days }
	own.IsSaving = true
	local today = Numbers.Today()
	-- First, so that there is never a key which nobody finds, however a server ends.
	if not noteInIndex(userId, today) then
		own.IsSaving = false
		return
	end
	local ok, value = Store.Update(PREFIX .. userId, function(current)
		local saved = read(current)
		if table.find(saved.Batches, new.Id) then
			return nil
		end
		Numbers.Add(saved.Days, new.Days)
		Numbers.Trim(saved.Days, today)
		table.insert(saved.Batches, new.Id)
		while #saved.Batches > BATCHES do
			table.remove(saved.Batches, 1)
		end
		return { Days = Numbers.Write(saved.Days), Batches = saved.Batches }
	end, userId)
	own.IsSaving = false
	if pending[userId] ~= own then
		-- They were erased meanwhile, and what was on its way came after that.
		indexed[userId] = nil
		Store.Remove(PREFIX .. userId)
		removeFromIndex(userId)
		return
	elseif not ok then
		return
	end
	own.Batch = nil
	loaded[userId] = { At = os.clock(), Days = read(value).Days }
end

--- Saves everything there is, some at a time. Yields.
local function saveAll()
	local userIds = {}
	for userId in pending do
		table.insert(userIds, userId)
	end
	local nextIndex, running = 1, 0
	for _ = 1, math.min(WORKERS, #userIds) do
		running += 1
		task.spawn(function()
			while nextIndex <= #userIds do
				local userId = userIds[nextIndex]
				nextIndex += 1
				save(userId)
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait()
	end
end

--- Whether something isn't saved yet.
local function hasMore(): boolean
	for _, own in pending do
		if own.IsSaving or own.Batch or next(own.Days) then
			return true
		end
	end
	return false
end

--- Deletes the numbers of those who did nothing for as long as numbers are kept. Yields.
local function tidy()
	local ok, value = Store.Get(INDEX)
	if not ok then
		return
	end
	local today = Numbers.Today()
	local old: { number } = {}
	for userId, day in readIndex(value) do
		if day <= today - Numbers.KEEP then
			table.insert(old, userId)
		end
	end
	local removed: { [number]: boolean } = {}
	for _, userId in old do
		removed[userId] = Store.Remove(PREFIX .. userId) or nil
	end
	if next(removed) then
		Store.Update(INDEX, function(current)
			local people = readIndex(current)
			for userId in removed do
				-- They can have come back meanwhile.
				if people[userId] and people[userId] <= today - Numbers.KEEP then
					people[userId] = nil
				end
			end
			return writeIndex(people)
		end)
	end
end

------------------------------------------------------------------------------------- showing

--- Numbers of one person: what is saved and what came together here since. The first result is false when they couldn't
--- be loaded. IsQuiet is for somebody who wasn't there today. Yields.
local function daysOf(userId: number, isQuiet: boolean): (boolean, Numbers.Days)
	local known = loaded[userId]
	if not known or os.clock() - known.At > (if isQuiet then QUIET_SECONDS else FRESH_SECONDS) then
		local ok, value = Store.Get(PREFIX .. userId)
		if ok then
			known = { At = os.clock(), Days = read(value).Days }
			loaded[userId] = known
		elseif not known then
			return false, {}
		end
	end
	local days: Numbers.Days = {}
	Numbers.Add(days, (known :: any).Days)
	local own = pending[userId]
	if own then
		if own.Batch then
			Numbers.Add(days, own.Batch.Days)
		end
		Numbers.Add(days, own.Days)
	end
	return true, days
end

--- Everybody there are numbers of, with the last day of each. Nil when that couldn't be loaded. Yields.
local function findPeople(): { [number]: number }?
	local known = index
	if not known or os.clock() - known.At > FRESH_SECONDS then
		local ok, value = Store.Get(INDEX)
		if ok then
			known = { At = os.clock(), People = readIndex(value) }
			index = known
		elseif not known then
			return nil
		end
	end
	local people = table.clone((known :: any).People)
	for userId, own in pending do
		if next(own.Days) or own.Batch then
			people[userId] = Numbers.Today()
		end
	end
	return people
end

--- The role of anybody, and whether that is certain. Yields.
local function roleOf(userId: number): (Permissions.Role, boolean)
	local player = Players:GetPlayerByUserId(userId)
	if player and Permissions.IsKnown(player) then
		return Permissions.GetRole(player), true
	end
	local known = roles[userId]
	if not known or not known.IsCertain or os.clock() - known.At > ROLE_SECONDS then
		local role, _, isCertain = Permissions.ResolveUser(userId)
		known = { At = os.clock(), Role = role, IsCertain = isCertain }
		roles[userId] = known
	end
	return (known :: any).Role, (known :: any).IsCertain
end

export type Person = {
	UserId: number,
	Name: string,
	--- Missing for somebody who has no role any more.
	Role: { Id: string, Name: string, Level: number, Color: string }?,
	IsMe: boolean,
	Week: Numbers.Summary,
	Month: Numbers.Summary,
	--- Things done on each of the last 30 days, oldest first.
	PerDay: { number },
}

--- Everybody whom a reader sees together. A day is active when anybody was there. IsAll says that nobody has a role that is
--- too high for the reader.
export type Team = { IsAll: boolean, Week: Numbers.Summary, Month: Numbers.Summary, PerDay: { number } }

--- What a reader may see: themselves, and with the permission also everybody whose role is lower. The highest role sees
--- all. With all of those together, and a sentence when something couldn't be loaded. Yields.
function StaffStats.List(reader: Player): ({ Person }, Team, string?)
	local own = Permissions.GetRole(reader)
	local isHighest = own == Permissions.GetRoles()[1]
	local problem: string? = nil
	local userIds: { number } = { reader.UserId }
	local lastDays: { [number]: number } = {}
	if Permissions.Has(reader, VIEW) then
		local people = findPeople()
		if people then
			lastDays = table.clone(people)
			people[reader.UserId] = nil
			local others = {}
			for userId in people do
				table.insert(others, userId)
			end
			table.sort(others, function(a: number, b: number)
				if people[a] ~= people[b] then
					return people[a] > people[b]
				end
				return a < b
			end)
			table.move(others, 1, math.min(#others, MAX_PEOPLE - 1), 2, userIds)
			if #others >= MAX_PEOPLE then
				problem = `Your staff is large. These are the {MAX_PEOPLE} who were there last.`
			end
		else
			problem = "The numbers of others could not be loaded. Try again in a moment."
		end
	end

	local today = Numbers.Today()
	local found: { Person } = {}
	local all: Numbers.Days = {}
	local nextIndex, running = 1, 0
	for _ = 1, math.min(WORKERS, #userIds) do
		running += 1
		task.spawn(function()
			while nextIndex <= #userIds do
				local userId = userIds[nextIndex]
				nextIndex += 1
				local ran, reason = pcall(function()
					local isMe = userId == reader.UserId
					local role, isCertain = roleOf(userId)
					if not isMe and not isHighest and not (isCertain and role.Level < own.Level) then
						return
					end
					local ok, days = daysOf(userId, (lastDays[userId] or today) < today)
					if not ok then
						problem = problem or "Some numbers could not be loaded. Try again in a moment."
						return
					end
					Numbers.Add(all, days)
					table.insert(found, {
						UserId = userId,
						Name = "",
						Role = if role.Level > 0
							then { Id = role.Id, Name = role.Name, Level = role.Level, Color = role.Color }
							else nil,
						IsMe = isMe,
						Week = Numbers.Sum(days, today, 7),
						Month = Numbers.Sum(days, today, Numbers.KEEP),
						PerDay = Numbers.PerDay(days, today),
					})
				end)
				if not ran then
					warn(`[Keystone] Could not add up the numbers of {userId}: {reason}`)
				end
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait()
	end

	local ids = {}
	for _, person in found do
		table.insert(ids, person.UserId)
	end
	local names = Names.Of(ids)
	for _, person in found do
		person.Name = names[person.UserId]
	end
	return found,
		{
			IsAll = isHighest,
			Week = Numbers.Sum(all, today, 7),
			Month = Numbers.Sum(all, today, Numbers.KEEP),
			PerDay = Numbers.PerDay(all, today),
		},
		problem
end

------------------------------------------------------------------------------------- the rest

--- Forgets what this server knows about a person, both what they did and what was done to them.
local function forget(userId: number)
	pending[userId], loaded[userId], indexed[userId], roles[userId] = nil, nil, nil, nil
	index = nil
	for _, names in { deeds, seen } :: { { [string]: any } } do
		for name in names do
			if string.find(` {name} `, ` {userId} `, 1, true) then
				names[name] = nil
			end
		end
	end
	for _, report in Reports.GetAll() do
		-- Opening it again doesn't count for them any more, or they would have numbers again.
		if report.Closed and report.Closed.By.UserId == userId then
			workOf(report).Reopened[userId] = true
		end
	end
end

--- Deletes the numbers of a person. Returns whether that worked. Yields.
function StaffStats.Erase(userId: number): boolean
	forget(userId)
	-- Before deleting anything, since what another server has would come after that.
	Bus.Send(FORGET, { UserId = userId })
	local isRemoved = Store.Remove(PREFIX .. userId)
	local isListed = removeFromIndex(userId)
	index = nil
	return isRemoved and isListed
end

--- Counts the minutes of staff who are here.
local function tick()
	local today = Numbers.Today()
	for _, player in Players:GetPlayers() do
		if not isCounted(player) or not hasWork(Permissions.GetRole(player)) then
			continue
		end
		local own = minutes[player]
		if not own or own.Day ~= today then
			own = { Day = today, Count = 0 }
			minutes[player] = own
		end
		own.Count += 1
		if own.Count == ACTIVE_MINUTES then
			Numbers.NoteActive(pendingOf(player.UserId).Days, today)
		end
	end
end

--- Follows who comes and goes, and saves from time to time. Called once.
function StaffStats.Start()
	Bus.On(FORGET, function(payload)
		if type(payload) == "table" and type(payload.UserId) == "number" then
			forget(payload.UserId)
		end
	end)
	local function arrive(player: Player)
		local now, old = os.time(), stays[player.UserId]
		if old and not old.Until then
			return
		end
		stays[player.UserId] = {
			From = now,
			Before = if old
					and old.Until
					and now - old.Until < AWAY_SECONDS
				then { From = if old.Before then old.Before.From else old.From, Until = old.Until }
				else nil,
		}
	end
	Players.PlayerAdded:Connect(arrive)
	for _, player in Players:GetPlayers() do
		arrive(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		minutes[player] = nil
		local now = os.time()
		local stay = stays[player.UserId]
		if stay then
			stay.Until = now
		end
		for userId, other in stays do
			if other.Until and now - other.Until >= AWAY_SECONDS then
				stays[userId] = nil
			end
		end
		if pending[player.UserId] then
			-- After what is done because they leave.
			task.defer(save, player.UserId)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(60)
			tick()
		end
	end)
	task.spawn(function()
		-- Not all servers at once after an update.
		task.wait(math.random(20, SAVE_SECONDS))
		tidy()
		while true do
			saveAll()
			task.wait(SAVE_SECONDS)
		end
	end)
	game:BindToClose(function()
		local ends = os.clock() + CLOSE_SECONDS
		while hasMore() and os.clock() < ends do
			saveAll()
			task.wait()
		end
	end)
end

return StaffStats
