--!strict
--[[
	The arithmetic behind Services/StaffStats: counts of single days, adding them up, and times that can be added up over
	many servers.

	A median can't be made of other medians. So a time only counts in a range, such as "from 45 to 60 seconds", and the
	numbers of all servers are added range by range. The median is then taken from those, and is a little rough.
]]

local Numbers = {}

--- Letters keep what is saved small. Every one is a count.
Numbers.FIELDS = {
	Taken = "T",
	Closed = "C",
	Handled = "H",
	Nothing = "N",
	Unclear = "U",
	Reopened = "R",
	Warnings = "W",
	Mutes = "M",
	Kicks = "K",
	Bans = "B",
}
--- What adds up to the height of a column in the chart of single days: things done, and each only once.
local DONE = { "C", "W", "M", "K", "B" }
--- Whether they were there. Several servers can say so of one day, and it stays one.
local ACTIVE = "A"

--- Where the ranges of times end, in seconds. Longer ones are all in one more.
local ENDS = {
	5,
	10,
	15,
	20,
	30,
	45,
	60,
	90,
	120,
	180,
	240,
	300,
	420,
	600,
	900,
	1200,
	1800,
	2700,
	3600,
	5400,
	7200,
	10800,
	21600,
	43200,
}
--- What the last range, which has no end, counts as.
local LONGEST = 86400

--- Days that are kept, with today.
Numbers.KEEP = 30

--- How often each range of time came up, by its number as text, since that is what a data store keeps of it.
export type Times = { [string]: number }

--- One day of one person: counts by the letters above, and the two kinds of times.
export type Day = {
	Counts: { [string]: number },
	--- Until reports were taken, and until they were closed.
	TakeTimes: Times,
	CloseTimes: Times,
}

--- By number of the day as text, in days since 1970. A new one begins at midnight UTC, everywhere at once.
export type Days = { [string]: Day }

export type Summary = {
	Taken: number,
	Closed: number,
	Handled: number,
	Nothing: number,
	Unclear: number,
	Reopened: number,
	Warnings: number,
	Mutes: number,
	Kicks: number,
	Bans: number,
	--- Days on which they were there.
	Active: number,
	--- Medians in seconds, or nil without a single one.
	TakeTime: number?,
	CloseTime: number?,
}

function Numbers.Today(): number
	return os.time() // 86400
end

local function newDay(): Day
	return { Counts = {}, TakeTimes = {}, CloseTimes = {} }
end

--- The day in a list, made when it isn't there yet.
local function dayOf(days: Days, number: number): Day
	local key = tostring(number)
	local day = days[key] or newDay()
	days[key] = day
	return day
end

--- Counts something, or takes it back with -1.
function Numbers.Count(days: Days, number: number, field: string, amount: number)
	local counts = dayOf(days, number).Counts
	local letter = Numbers.FIELDS[field]
	counts[letter] = (counts[letter] or 0) + amount
end

function Numbers.NoteActive(days: Days, number: number)
	dayOf(days, number).Counts[ACTIVE] = 1
end

--- The range that a time is in.
function Numbers.RangeOf(seconds: number): string
	for index, last in ENDS do
		if seconds <= last then
			return tostring(index)
		end
	end
	return tostring(#ENDS + 1)
end

--- Counts a time by its range, or takes it back with -1.
function Numbers.CountTime(
	days: Days,
	number: number,
	kind: "TakeTimes" | "CloseTimes",
	range: string,
	amount: number
)
	local times: Times = (dayOf(days, number) :: any)[kind]
	times[range] = (times[range] or 0) + amount
end

--- Adds the counts of one list to those of another. None goes below 0. What became 0 isn't kept.
local function addCounts(to: { [string]: number }, from: { [string]: number })
	for key, amount in from do
		local sum = if key == ACTIVE then 1 else math.max(0, (to[key] or 0) + amount)
		to[key] = if sum > 0 then sum else nil
	end
end

--- Adds days to others.
function Numbers.Add(to: Days, from: Days)
	for key, day in from do
		local own = dayOf(to, tonumber(key) :: number)
		addCounts(own.Counts, day.Counts)
		addCounts(own.TakeTimes, day.TakeTimes)
		addCounts(own.CloseTimes, day.CloseTimes)
	end
end

--- Takes out days that are too old, and those that say nothing.
function Numbers.Trim(days: Days, today: number)
	for key, day in days do
		local isEmpty = next(day.Counts) == nil and next(day.TakeTimes) == nil and next(day.CloseTimes) == nil
		if isEmpty or (tonumber(key) :: number) <= today - Numbers.KEEP then
			days[key] = nil
		end
	end
end

--- Counts out of saved data. Whatever isn't one is left out.
local function readCounts(saved: any): { [string]: number }
	local counts = {}
	for key, amount in if type(saved) == "table" then saved else {} do
		if type(key) == "string" and type(amount) == "number" and amount > 0 and amount < math.huge then
			counts[key] = math.floor(amount)
		end
	end
	return counts
end

--- Days out of saved data.
function Numbers.Read(saved: any): Days
	local days: Days = {}
	for key, day in if type(saved) == "table" then saved else {} do
		if tonumber(key) and type(day) == "table" then
			days[tostring(key)] = {
				Counts = readCounts(day),
				TakeTimes = readCounts(day.t),
				CloseTimes = readCounts(day.c),
			}
		end
	end
	return days
end

--- Days the way they are saved, without empty tables.
function Numbers.Write(days: Days): any
	local saved: { [string]: any } = {}
	for key, day in days do
		local own: { [string]: any } = table.clone(day.Counts)
		own.t = if next(day.TakeTimes) then table.clone(day.TakeTimes) else nil
		own.c = if next(day.CloseTimes) then table.clone(day.CloseTimes) else nil
		saved[key] = own
	end
	return saved
end

--- The middle one of all times, in seconds. Nil without any.
function Numbers.Median(times: Times): number?
	local total = 0
	for _, amount in times do
		total += math.max(0, amount)
	end
	if total == 0 then
		return nil
	end
	local before, from = 0, 0
	for index = 1, #ENDS + 1 do
		local amount = math.max(0, times[tostring(index)] or 0)
		local last = ENDS[index] or LONGEST
		if before + amount >= total / 2 and amount > 0 then
			-- As if those in the range were spread evenly over it.
			return from + (last - from) * (total / 2 - before) / amount
		end
		before += amount
		from = last
	end
	return LONGEST
end

--- Adds up the last days, today included.
function Numbers.Sum(days: Days, today: number, count: number): Summary
	local counts: { [string]: number } = {}
	local take: Times, close: Times = {}, {}
	local active = 0
	for number = today - count + 1, today do
		local day = days[tostring(number)]
		if day then
			active += if day.Counts[ACTIVE] then 1 else 0
			addCounts(counts, day.Counts)
			addCounts(take, day.TakeTimes)
			addCounts(close, day.CloseTimes)
		end
	end
	local summary: any = {
		Active = active,
		TakeTime = Numbers.Median(take),
		CloseTime = Numbers.Median(close),
	}
	for field, letter in Numbers.FIELDS do
		summary[field] = counts[letter] or 0
	end
	return summary
end

--- How much was done on each of the last days, oldest first: closed reports, warnings, mutes, kicks and bans.
function Numbers.PerDay(days: Days, today: number): { number }
	local list = {}
	for number = today - Numbers.KEEP + 1, today do
		local day = days[tostring(number)]
		local done = 0
		for _, letter in DONE do
			done += if day then day.Counts[letter] or 0 else 0
		end
		table.insert(list, done)
	end
	return list
end

return Numbers
