--!strict
--[[
	What a place has taught the checks, as plain data that can be saved and added up from many servers.

	Only trusted players teach, see Calibration.IsTeacher. For every check there is how many of them there were, how
	long they played and how often each kind of incident happened to them. There is nothing in it about who they
	were: a lesson only has numbers. So that nobody counts twice by going from server to server, there also are marks
	that thousands of accounts share, see Marks.

	Incidents of the same kind share a bin. For Speed a bin is a speed, relative to WalkSpeed, and each is 7 % above
	the one before, so a bin and its neighbours are what lies within about 10 %. All other checks have one bin.
]]

local Checks = require(script.Parent.Checks)
local Marks = require(script.Parent.Marks)
local Types = require(script.Parent.Types)

type CheckId = Types.CheckId
type Mode = Types.Mode

export type Answer = "feature" | "cheat"
--- Numbers by bin.
export type Counts = { [string]: number }

--- What teachers add since the last time.
export type Lesson = {
	--- Teachers who weren't counted before.
	Teachers: number,
	Seconds: number,
	--- Incidents by bin.
	Counts: Counts,
	--- Teachers for whom it is a habit, by the bin in the middle of what they do.
	Shared: Counts,
	--- More of both, by their marks, who only count when nobody with that mark did before: by bin, and under TEACHER
	--- for being a teacher at all.
	Marks: { [string]: { number } }?,
}

export type Entry = {
	Teachers: number,
	Seconds: number,
	Counts: Counts,
	Shared: Counts,
	--- Who counted already, as sets of marks by the same names as in a lesson.
	Marks: { [string]: string },
	--- What many do, so that it is how the game works.
	Habits: { [string]: boolean },
	--- What some do, so that only the owner can tell. Whether somebody has been asked yet.
	Open: { [string]: boolean },
	Answers: { [string]: Answer },
	--- The version of the place that the check was armed for. Later versions have to show that it still fits.
	ArmedFor: number?,
	--- What teachers did in a newer version than that.
	Fresh: { Version: number, Seconds: number, Counts: Counts }?,
}

--- Sets of marks: of everyone who drove, and of those whose top speed is in each bin.
export type Vehicles = { Drivers: string, Tops: { [string]: string } }

export type Document = {
	Checks: { [CheckId]: Entry },
	--- Set with ;acmode.
	Modes: { [CheckId]: Mode },
	--- Armed with ;acmode, whatever was learned.
	ByHand: { [CheckId]: boolean },
	Vehicles: Vehicles,
	--- Whether the scripts on players' devices are used.
	Client: boolean,
	--- Stays of players in one version of the place, and how many of them had a device that was silent for minutes
	--- while they played.
	Sessions: { Version: number, Total: number, Silent: number },
}

local Learning = {}

--- What it takes to arm a check: this many teachers, this long together, and fewer incidents per hour of theirs.
Learning.TEACHERS = 50
Learning.SECONDS = 36000
local MAX_RATE = 1
--- After a new version of the place: how long teachers have to play before a check is armed again.
Learning.FRESH_SECONDS = 3600

--- How often something has to happen to one teacher to be a habit. Once or twice may be an accident.
Learning.HABIT = 3
--- Teachers with the same habit before it means something, and the share that makes it how the game works.
local FEW = 3
local MANY = 0.25
--- A share says nothing among fewer teachers than this.
local MIN_TEACHERS = 20

--- Above this many stays of players, all count half.
local MAX_SESSIONS = 2000

--- Above this many teachers, old lessons count half, so that a place can change its mind.
local MAX_TEACHERS = 400

local STEP = 1.07
local WHOLE = "all"
--- Limits of the factor for WalkSpeed: before anything was learned, and at most.
local FIRST_FACTOR = 1.12
local MAX_FACTOR = 1.6

--- Vehicles: how finely their top speeds are told apart, how many people have to have driven, and how much faster
--- than what several of them reached is still fine.
local VEHICLE_STEP = 1.2
local VEHICLE_TEACHERS = 10
local VEHICLE_MARGIN = 1.25
local MIN_VEHICLE_SPEED = 100
--- What is fine until that is known, and the most that anyone can teach.
local FIRST_VEHICLE_SPEED = 500
local MAX_VEHICLE_SPEED = 1000

--- The name of the marks of all teachers in a lesson.
Learning.TEACHER = "teacher"

--- The bin for a band, see Types.Incident. Without one it is the bin for all incidents of the check.
function Learning.GetBin(band: number?): string
	-- Written so that a band that isn't a number has none either.
	if not band or not (band > 0 and band < math.huge) then
		return WHOLE
	end
	return tostring(math.round(math.log(band) / math.log(STEP)))
end

--- The band in the middle of a bin, or nil for the bin of a whole check.
function Learning.GetBand(bin: string): number?
	local index = tonumber(bin)
	return if index then STEP ^ index else nil
end

--- The bins that are about the same as this one, itself included.
function Learning.GetNeighbours(bin: string): { string }
	local index = tonumber(bin)
	return if index then { tostring(index - 1), bin, tostring(index + 1) } else { bin }
end

local function hasNear(set: { [string]: any }, bin: string): boolean
	for _, near in Learning.GetNeighbours(bin) do
		if set[near] ~= nil then
			return true
		end
	end
	return false
end

local function newEntry(): Entry
	return {
		Teachers = 0,
		Seconds = 0,
		Counts = {},
		Shared = {},
		Marks = {},
		Habits = {},
		Open = {},
		Answers = {},
	}
end

--- What is known about a check that nobody taught anything about yet. Shared, since movement asks for it all the time.
local NOTHING: Entry = newEntry()
for _, field in NOTHING :: any do
	if type(field) == "table" then
		table.freeze(field)
	end
end
table.freeze(NOTHING :: any)

function Learning.newLesson(): Lesson
	return { Teachers = 0, Seconds = 0, Counts = {}, Shared = {} }
end

function Learning.new(): Document
	return {
		Checks = {},
		Modes = {},
		ByHand = {},
		Vehicles = { Drivers = Marks.new(), Tops = {} },
		Client = true,
		Sessions = { Version = 0, Total = 0, Silent = 0 },
	}
end

local function readNumber(value: any): number
	return if type(value) == "number" and value >= 0 and value < math.huge then value else 0
end

local function readTable(value: any): { [any]: any }
	return if type(value) == "table" then value else {}
end

local function readCounts(value: any): Counts
	local counts: Counts = {}
	for bin, count in readTable(value) do
		counts[tostring(bin)] = readNumber(count)
	end
	return counts
end

local function readMarks(value: any): { [string]: string }
	local sets: { [string]: string } = {}
	for name, set in readTable(value) do
		sets[tostring(name)] = Marks.Read(set)
	end
	return sets
end

local function readFlags(value: any): { [string]: boolean }
	local flags: { [string]: boolean } = {}
	for name, flag in readTable(value) do
		flags[tostring(name)] = flag == true
	end
	return flags
end

--- A document from what was saved, whatever that is. What doesn't belong in it is left out.
function Learning.Read(saved: any): Document
	local source = readTable(saved)
	local document = Learning.new()
	for id, value in readTable(source.Checks) do
		if not Checks.All[id] then
			continue
		end
		local raw = readTable(value)
		local entry = newEntry()
		entry.Teachers, entry.Seconds = readNumber(raw.Teachers), readNumber(raw.Seconds)
		entry.Counts, entry.Shared = readCounts(raw.Counts), readCounts(raw.Shared)
		entry.Open = readFlags(raw.Open)
		entry.Marks = readMarks(raw.Marks)
		for bin in readTable(raw.Habits) do
			entry.Habits[tostring(bin)] = true
		end
		for bin, answer in readTable(raw.Answers) do
			if answer == "feature" or answer == "cheat" then
				entry.Answers[tostring(bin)] = answer
			end
		end
		entry.ArmedFor = if type(raw.ArmedFor) == "number" then raw.ArmedFor else nil
		if type(raw.Fresh) == "table" then
			entry.Fresh = {
				Version = readNumber(raw.Fresh.Version),
				Seconds = readNumber(raw.Fresh.Seconds),
				Counts = readCounts(raw.Fresh.Counts),
			}
		end
		document.Checks[id] = entry
	end
	for id, value in readTable(source.Modes) do
		local mode = Checks.ParseMode(value)
		if Checks.All[id] and mode then
			document.Modes[id] = mode
		end
	end
	for id, value in readTable(source.ByHand) do
		if Checks.All[id] and value == true then
			document.ByHand[id] = true
		end
	end
	local vehicles = readTable(source.Vehicles)
	document.Vehicles = { Drivers = Marks.Read(vehicles.Drivers), Tops = readMarks(vehicles.Tops) }
	document.Client = source.Client ~= false
	local sessions = readTable(source.Sessions)
	document.Sessions = {
		Version = readNumber(sessions.Version),
		Total = readNumber(sessions.Total),
		Silent = readNumber(sessions.Silent),
	}
	return document
end

--- What is known about a check. Empty when nothing is. Only for reading, see change.
function Learning.Get(document: Document, check: CheckId): Entry
	return document.Checks[check] or NOTHING
end

--- The same for writing to it.
local function change(document: Document, check: CheckId): Entry
	local entry = document.Checks[check] or newEntry()
	document.Checks[check] = entry
	return entry
end

--- The fastest speed that belongs to the game, as a bin. Slower ones do as well, since nobody is at full speed at
--- once.
local function getTop(entry: Entry): number?
	local top: number? = nil
	local function add(bin: string)
		local index = tonumber(bin)
		if index and (not top or index > top) then
			top = index
		end
	end
	for bin in entry.Habits do
		add(bin)
	end
	for bin, answer in entry.Answers do
		if answer == "feature" then
			add(bin)
		end
	end
	return top
end

--- Whether an incident is how the game works.
function Learning.IsNormal(document: Document, check: CheckId, band: number?): boolean
	local entry = Learning.Get(document, check)
	if entry.Habits[WHOLE] or entry.Answers[WHOLE] == "feature" then
		return true
	end
	local index, top = tonumber(Learning.GetBin(band)), getTop(entry)
	return index ~= nil and top ~= nil and index <= top + 1
end

--- Whether only the owner can say what an incident is, and hasn't yet.
function Learning.IsOpen(document: Document, check: CheckId, band: number?): boolean
	return hasNear(Learning.Get(document, check).Open, Learning.GetBin(band))
end

--- Incidents per hour of teachers, without those that are explained or that the owner was asked about.
local function getRate(document: Document, check: CheckId, seconds: number, counts: Counts): number
	local total = 0
	for bin, count in counts do
		local band = Learning.GetBand(bin)
		if not Learning.IsNormal(document, check, band) and not Learning.IsOpen(document, check, band) then
			total += count
		end
	end
	return total / math.max(seconds, 1) * 3600
end

--- How often a check goes off for teachers, per hour, as far as that isn't explained.
function Learning.GetRate(document: Document, check: CheckId): number
	local entry = Learning.Get(document, check)
	return getRate(document, check, entry.Seconds, entry.Counts)
end

--- Whether a check has earned to act in this version of the place.
function Learning.IsArmed(document: Document, check: CheckId, version: number): boolean
	local armedFor = Learning.Get(document, check).ArmedFor
	return armedFor ~= nil and armedFor >= version
end

--- Whether enough of what makes up a habit isn't explained by another one, slightly slower.
local function isOwnHabit(document: Document, check: CheckId, entry: Entry, bin: string): boolean
	local count = 0
	for _, near in Learning.GetNeighbours(bin) do
		if not Learning.IsNormal(document, check, Learning.GetBand(near)) then
			count += entry.Counts[near] or 0
		end
	end
	return count >= FEW * Learning.HABIT
end

--- Looks for habits that teachers share. New ones become a question. Only a speed that a quarter of them reach is
--- how the game works without asking, since it can't be far above the usual one. Otherwise a few accounts that cheat
--- together could turn a check off without anyone noticing.
local function findHabits(document: Document, check: CheckId, entry: Entry)
	local bins: { string } = {}
	for bin, count in entry.Shared do
		if count >= FEW then
			table.insert(bins, bin)
		end
	end
	-- The clearest first, so that its neighbours are taken as the same thing.
	table.sort(bins, function(a, b)
		if entry.Shared[a] ~= entry.Shared[b] then
			return entry.Shared[a] > entry.Shared[b]
		end
		local first, second = entry.Counts[a] or 0, entry.Counts[b] or 0
		return if first ~= second then first > second else a < b
	end)
	local seen: { [string]: boolean } = {}
	for _, bin in bins do
		local isSeen = hasNear(seen, bin)
		seen[bin] = if isSeen then nil :: any else true
		if
			isSeen
			or hasNear(entry.Habits, bin)
			or hasNear(entry.Answers, bin)
			or not isOwnHabit(document, check, entry, bin)
		then
			continue
		end
		local band = Learning.GetBand(bin)
		-- Up to the upper edge of the bin that the most falls into.
		local isPossible = band ~= nil and band <= MAX_FACTOR * math.sqrt(STEP)
		local isMany = entry.Shared[bin] >= entry.Teachers * MANY
		if isMany and isPossible and entry.Teachers >= MIN_TEACHERS then
			entry.Habits[bin] = true
			for _, near in Learning.GetNeighbours(bin) do
				entry.Open[near] = nil
			end
		elseif not hasNear(entry.Open, bin) and not (isMany and isPossible) then
			-- Many among too few teachers says nothing yet, and the next ones will show it.
			entry.Open[bin] = false
		end
	end
end

local function addCounts(to: Counts, from: Counts)
	for bin, count in from do
		to[bin] = (to[bin] or 0) + count
	end
end

local function halve(counts: Counts)
	for bin, count in counts do
		counts[bin] = if count >= 2 then count // 2 else nil :: any
	end
end

--- Adds those whose marks are new.
local function addMarked(entry: Entry, name: string, marks: { number })
	local set = entry.Marks[name] or Marks.new()
	for _, mark in marks do
		if Marks.Has(set, mark) then
			continue
		end
		set = Marks.With(set, mark)
		if name == Learning.TEACHER then
			entry.Teachers += 1
		else
			entry.Shared[name] = (entry.Shared[name] or 0) + 1
		end
	end
	entry.Marks[name] = set
end

--- Adds what teachers did in a version of the place, and arms the check when that is enough.
function Learning.Teach(document: Document, check: CheckId, lesson: Lesson, version: number)
	local entry = change(document, check)
	entry.Teachers += lesson.Teachers
	entry.Seconds += lesson.Seconds
	addCounts(entry.Counts, lesson.Counts)
	addCounts(entry.Shared, lesson.Shared)
	for name, marks in lesson.Marks or {} do
		addMarked(entry, name, marks)
	end
	findHabits(document, check, entry)

	local armedFor = entry.ArmedFor
	if not armedFor then
		if
			entry.Teachers >= Learning.TEACHERS
			and entry.Seconds >= Learning.SECONDS
			and Learning.GetRate(document, check) < MAX_RATE
		then
			entry.ArmedFor = version
		end
	elseif armedFor < version then
		local fresh = entry.Fresh
		if not fresh or fresh.Version < version then
			fresh = { Version = version, Seconds = 0, Counts = {} }
			entry.Fresh = fresh
		end
		-- Servers of an older version may still run, and what happens there says nothing about the new one.
		if fresh and fresh.Version == version then
			fresh.Seconds += lesson.Seconds
			addCounts(fresh.Counts, lesson.Counts)
			if
				fresh.Seconds >= Learning.FRESH_SECONDS
				and getRate(document, check, fresh.Seconds, fresh.Counts) < MAX_RATE
			then
				entry.ArmedFor, entry.Fresh = version, nil
			end
		end
	end

	if entry.Teachers > MAX_TEACHERS then
		entry.Teachers //= 2
		entry.Seconds //= 2
		halve(entry.Counts)
		halve(entry.Shared)
		-- Those who still play count again, or nobody new would be left after a while.
		entry.Marks = {}
	end
end

--- Counts the stay of a player in a version of the place. A new version starts over, since it may be what keeps devices
--- from answering. In between, old stays count less and less, so that one silent device doesn't matter for ever.
function Learning.NoteSession(document: Document, version: number, wasSilent: boolean)
	local sessions = document.Sessions
	if version < sessions.Version then
		return
	elseif version > sessions.Version then
		sessions = { Version = version, Total = 0, Silent = 0 }
		document.Sessions = sessions
	end
	sessions.Total += 1
	sessions.Silent += if wasSilent then 1 else 0
	if sessions.Total >= MAX_SESSIONS then
		sessions.Total //= 2
		sessions.Silent //= 2
	end
end

--- The bin that the owner should be asked about first, or nil. The one that most teachers share.
function Learning.GetQuestion(document: Document, check: CheckId): string?
	local entry = Learning.Get(document, check)
	local best: string? = nil
	for bin in entry.Open do
		local isBetter = not best
			or (entry.Shared[bin] or 0) > (entry.Shared[best] or 0)
			or ((entry.Shared[bin] or 0) == (entry.Shared[best] or 0) and bin < best)
		if isBetter then
			best = bin
		end
	end
	return best
end

--- The fastest habit that was taken as normal without asking, or nil.
function Learning.GetHabit(document: Document, check: CheckId): string?
	local best: string? = nil
	for bin in Learning.Get(document, check).Habits do
		if not best or (tonumber(bin) or 0) > (tonumber(best) or 0) then
			best = bin
		end
	end
	return best
end

--- Notes what the owner said about a bin. Cheating arms the check.
function Learning.Answer(document: Document, check: CheckId, bin: string, answer: Answer)
	local entry = change(document, check)
	for _, near in Learning.GetNeighbours(bin) do
		entry.Open[near] = nil
		entry.Habits[near] = nil
		entry.Answers[near] = nil
	end
	entry.Answers[bin] = answer
	if answer == "cheat" then
		document.ByHand[check] = true
	end
end

--- What WalkSpeed is multiplied with for the fastest honest speed.
function Learning.GetFactor(document: Document): number
	local top = getTop(Learning.Get(document, "Speed"))
	return if top then math.clamp(STEP ^ top * FIRST_FACTOR, FIRST_FACTOR, MAX_FACTOR) else FIRST_FACTOR
end

--- The bin for the top speed of somebody in a vehicle.
function Learning.GetVehicleBin(speed: number): string
	return tostring(math.round(math.log(math.clamp(speed, 1, MAX_VEHICLE_SPEED)) / math.log(VEHICLE_STEP)))
end

--- Adds the top speeds of teachers in vehicles: their marks by Learning.GetVehicleBin.
function Learning.TeachVehicles(document: Document, tops: { [string]: { number } })
	local vehicles = document.Vehicles
	for bin, marks in tops do
		local set = vehicles.Tops[bin] or Marks.new()
		for _, mark in marks do
			vehicles.Drivers = Marks.With(vehicles.Drivers, mark)
			set = Marks.With(set, mark)
		end
		vehicles.Tops[bin] = set
	end
end

--- The fastest that vehicles go, from what several people reached.
function Learning.GetVehicleSpeed(document: Document): number
	local vehicles = document.Vehicles
	if Marks.Count(vehicles.Drivers) < VEHICLE_TEACHERS then
		return FIRST_VEHICLE_SPEED
	end
	local bins: { number } = {}
	for bin in vehicles.Tops do
		table.insert(bins, tonumber(bin) or 0)
	end
	table.sort(bins, function(a: number, b: number)
		return a > b
	end)
	-- Joined, because one person who got faster every day is in several bins.
	local people = Marks.new()
	for _, bin in bins do
		people = Marks.Join(people, vehicles.Tops[tostring(bin)] or Marks.new())
		if Marks.Count(people) >= FEW then
			-- From the upper edge of the bin.
			return math.clamp(
				VEHICLE_STEP ^ (bin + 0.5) * VEHICLE_MARGIN,
				MIN_VEHICLE_SPEED,
				MAX_VEHICLE_SPEED
			)
		end
	end
	return FIRST_VEHICLE_SPEED
end

return Learning
