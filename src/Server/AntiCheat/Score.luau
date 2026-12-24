--!strict
--[[
	Points per player, in families that each have a cap and fade with time.

	Every incident of every check comes in through Score.Add, whether or not the check may act yet. Kept in this
	server's memory only, for 30 minutes after someone leaves, so that rejoining doesn't clear it.

		points = weight * strength * max(0.2, 0.6 ^ n)   n: recent incidents of the check, halves every minute
		family = min(cap, family + points)               halves every half-life
		total  = sum of the families

	Where the numbers come from is in Tests/Fixtures/anticheat/score.py. The points of a check that is suspended or
	was turned off go on fading, but aren't part of anything until it may act again.
]]

local Players = game:GetService("Players")

local Calibration = require(script.Parent.Calibration)
local Checks = require(script.Parent.Checks)
local Kinds = require(script.Parent.Kinds)
local Permissions = require(script.Parent.Parent.Permissions)
local Settings = require(script.Parent.Parent.Settings)
local Signal = require(script.Parent.Parent.Parent.Shared.Signal)
local Types = require(script.Parent.Types)

type CheckId = Types.CheckId
type Family = Types.Family

export type Summary = {
	Total: number,
	Families: { [Family]: number },
	--- The newest last.
	Recent: { Types.Incident },
}

--- What was done about an incident: put back, held in place, that the request was refused, or that it was undone in
--- another way.
export type Outcome = "back" | "held" | "refused" | "undone"

--- Incidents of one check that followed each other, as one entry of a player's timeline.
export type Entry = {
	Id: number,
	Check: CheckId,
	Verdict: Calibration.Verdict,
	--- Unix time of the first and of the last.
	From: number,
	Until: number,
	Times: number,
	--- The strongest of them.
	Worst: Types.Incident,
	--- Points that they gave together, and what is left of those.
	Points: number,
	Left: number,
	Outcome: Outcome?,
	--- Staff cleared the points since then.
	IsCleared: boolean,
}

--- Everything about one player in this server.
export type Record = {
	UserId: number,
	Name: string,
	DisplayName: string,
	--- Points by check, as they were at Updated. Those of one family together never exceed its cap.
	Tallies: { [CheckId]: number },
	Updated: number,
	--- How many recent incidents a check has, for giving fewer points, and when that was.
	Repeats: { [CheckId]: { Count: number, At: number } },
	--- When the last incidents that count were, by check and os.clock, the newest last.
	Stamps: { [CheckId]: { number } },
	Recent: { Types.Incident },
	--- The newest last.
	Entries: { Entry },
	--- Who cleared the points last, and when in Unix time.
	Cleared: { By: string, At: number }?,
	--- The total every HISTORY_STEP seconds, the newest last.
	History: { number },
	--- How often they were put back, and held.
	Back: number,
	Held: number,
	--- os.clock when they left, nil while they are here.
	LeftAt: number?,
	--- Goes up with every change, except for fading.
	Revision: number,
}

local Score = {}

--- Fires with every incident that is written down, and whether it counts. Many don't while a check is learning.
Score.Seen = Signal.new() :: Signal.Signal<Types.Incident, boolean>
--- Fires after points were added, with the incident and how many it gave.
Score.Noted = Signal.new() :: Signal.Signal<Types.Incident, number>
--- Fires after something was done to a player because of what they did, and how often it was by now.
Score.Undone = Signal.new() :: Signal.Signal<Player, Outcome, number>

--- The most points of each family, and the seconds in which they halve.
Score.Families = Kinds.All

--- Seconds between two numbers of a record's History, and how many there are.
Score.HISTORY_STEP = 20
local HISTORY_LENGTH = 30

--- Each further incident of a check gives this much of the one before, but never less than a part of the first.
local REPEAT_FACTOR = 0.6
local REPEAT_MIN = 0.2
local REPEAT_HALF_LIFE = 60
local MIN_STRENGTH, MAX_STRENGTH = 0.25, 2
--- The most that one Report of the experience's own scripts gives.
local MAX_POINTS = 30

local KEEP_SECONDS = 1800
local MAX_RECENT = 20
local MAX_ENTRIES = 40
local MAX_STAMPS = 40
--- Incidents this far apart are told as one.
local JOIN_SECONDS = 60

--- Checks that find a request, which Guard refuses whatever the score is.
local REFUSED: { [CheckId]: boolean } = { Reach = true, Rate = true, Arguments = true, Flood = true }

local records: { [number]: Record } = {}
local lastEntryId = 0

--- Whether Config.AntiCheat.Exempt names somebody or their role.
function Score.IsExempt(player: Player): boolean
	local exempt = Settings.AntiCheat.Exempt
	return exempt.Users[player.UserId] == true or exempt.Roles[Permissions.GetRole(player).Id] == true
end

local function getRecord(player: Player): Record
	local known = records[player.UserId]
	if known then
		return known
	end
	local record: Record = {
		UserId = player.UserId,
		Name = player.Name,
		DisplayName = player.DisplayName,
		Tallies = {},
		Updated = os.clock(),
		Repeats = {},
		Stamps = {},
		Recent = {},
		Entries = {},
		History = {},
		Back = 0,
		Held = 0,
		Revision = 0,
	}
	records[player.UserId] = record
	return record
end

local function getHalfLife(check: CheckId): number
	return Score.Families[Checks.All[check].Family].HalfLife
end

--- Lets a record's points fade up to now.
local function fade(record: Record)
	local now = os.clock()
	local elapsed = math.max(0, now - record.Updated)
	record.Updated = now
	for check, points in record.Tallies do
		record.Tallies[check] = points * 0.5 ^ (elapsed / getHalfLife(check))
	end
	for _, entry in record.Entries do
		entry.Left *= 0.5 ^ (elapsed / getHalfLife(entry.Check))
	end
end

--- Whether points of a check are part of the score now.
local function isUsed(check: CheckId): boolean
	return Calibration.Allows(check, "notice")
end

--- A record's points: together, by family, and those that don't act because their check may not.
function Score.Sum(record: Record): (number, { [Family]: number }, number)
	fade(record)
	local total, frozen = 0, 0
	local families: { [Family]: number } = {}
	for check, points in record.Tallies do
		if isUsed(check) then
			local family = Checks.All[check].Family
			families[family] = (families[family] or 0) + points
			total += points
		else
			frozen += points
		end
	end
	return total, families, frozen
end

--- Points by check, as far as they are part of the score now.
function Score.GetTallies(record: Record): { [CheckId]: number }
	fade(record)
	local tallies: { [CheckId]: number } = {}
	for check, points in record.Tallies do
		if isUsed(check) then
			tallies[check] = points
		end
	end
	return tallies
end

--- What to multiply an incident's points with, after counting it as one more.
local function countRepeat(record: Record, check: CheckId): number
	local now = os.clock()
	local last = record.Repeats[check]
	local count = if last then last.Count * 0.5 ^ ((now - last.At) / REPEAT_HALF_LIFE) else 0
	record.Repeats[check] = { Count = count + 1, At = now }
	return math.max(REPEAT_MIN, REPEAT_FACTOR ^ count)
end

--- Adds points of a check. Above the cap of its family, those from before make room. Returns how many
--- it gave.
local function addPoints(record: Record, check: CheckId, points: number): number
	local family = Checks.All[check].Family
	local cap = Score.Families[family].Cap
	points = math.min(points, cap)
	local before = 0
	for other, tally in record.Tallies do
		if Checks.All[other].Family == family then
			before += tally
		end
	end
	if before + points > cap then
		local share = (cap - points) / before
		for other, tally in record.Tallies do
			if Checks.All[other].Family == family then
				record.Tallies[other] = tally * share
			end
		end
		for _, entry in record.Entries do
			if Checks.All[entry.Check].Family == family then
				entry.Left *= share
			end
		end
	end
	record.Tallies[check] = (record.Tallies[check] or 0) + points
	return points
end

--- Adds an incident to the timeline, to the entry before when that was the same a moment ago.
local function addEntry(
	record: Record,
	incident: Types.Incident,
	verdict: Calibration.Verdict,
	points: number
)
	local now = os.time()
	local entries = record.Entries
	local entry: Entry? = nil
	for index = #entries, 1, -1 do
		local other = entries[index]
		if now - other.Until > JOIN_SECONDS then
			break
		elseif
			other.Check == incident.Check
			and not other.IsCleared
			and other.Verdict == verdict
			and other.Worst.Label == incident.Label
		then
			entry = other
			break
		end
	end
	if entry then
		entry.Until = now
		entry.Times += 1
		entry.Points += points
		entry.Left += points
		if (incident.Numbers[1] or 0) > (entry.Worst.Numbers[1] or 0) then
			entry.Worst = incident
		end
		return
	end
	local outcome: Outcome? = nil
	if REFUSED[incident.Check] then
		outcome = "refused"
	elseif incident.Check == "Tools" and verdict == "counted" and Calibration.Allows("Tools", "correct") then
		-- The check puts the extra ones away as soon as it hears that it counts.
		outcome = "undone"
	end
	lastEntryId += 1
	local new: Entry = {
		Id = lastEntryId,
		Check = incident.Check,
		Verdict = verdict,
		-- When it began, which can be some seconds ago.
		From = now - math.clamp(math.round(os.clock() - incident.At), 0, 10),
		Until = now,
		Times = 1,
		Worst = incident,
		Points = points,
		Left = points,
		Outcome = outcome,
		IsCleared = false,
	}
	table.insert(entries, new)
	if #entries > MAX_ENTRIES then
		table.remove(entries, 1)
	end
end

--- Takes an incident. Returns whether it counts against the player, which it only does when the check is armed,
--- isn't suspended, off or on watch, what happened isn't normal in this place, and the player isn't exempt.
--- Whoever wants to do something about an incident, such as putting the player back, may only do so when this is
--- true and Calibration.Allows says so, and tells Score.NoteOutcome. Never yields.
function Score.Add(incident: Types.Incident): boolean
	local player, check = incident.Player, incident.Check
	local info = Checks.All[check]
	if not info or not Settings.AntiCheat.Enabled or player.Parent ~= Players or Score.IsExempt(player) then
		return false
	end
	local verdict = Calibration.Judge(check, incident.Band)
	if verdict == "off" then
		return false
	end
	Calibration.CountIncident(check)
	if verdict == "counted" then
		-- This may be the one that shows that it isn't about single players.
		Calibration.NoteHit(player, check)
		verdict = Calibration.Judge(check, incident.Band)
	elseif not Calibration.IsArmed(check) then
		Calibration.Observe(player, check, incident.Band)
	end

	local record = getRecord(player)
	fade(record)
	local points = 0
	if verdict == "counted" then
		local strength = incident.Strength
		-- Something that isn't a number must not become the score.
		strength = if strength == strength
			then math.clamp(strength, MIN_STRENGTH, MAX_STRENGTH)
			else MIN_STRENGTH
		local weight = incident.Points or info.Weight
		weight = if weight == weight then weight else 0
		if info.Family == "Developer" then
			weight = math.clamp(weight, 0, MAX_POINTS)
		end
		local stamps = record.Stamps[check] or {}
		record.Stamps[check] = stamps
		table.insert(stamps, os.clock())
		if #stamps > MAX_STAMPS then
			table.remove(stamps, 1)
		end
		points = addPoints(record, check, weight * strength * countRepeat(record, check))
	end
	table.insert(record.Recent, incident)
	if #record.Recent > MAX_RECENT then
		table.remove(record.Recent, 1)
	end
	addEntry(record, incident, verdict, points)
	record.Revision += 1
	Score.Seen:Fire(incident, verdict == "counted")
	if verdict == "counted" then
		Score.Noted:Fire(incident, points)
	end
	return verdict == "counted"
end

--- Tells what was done about a player's last incident that counted: "back" when they were put back, "held" when they
--- are held. Only Movement needs this: what Guard and Tools do is known.
function Score.NoteOutcome(player: Player, outcome: Outcome)
	local record = records[player.UserId]
	if not record then
		return
	end
	for index = #record.Entries, 1, -1 do
		local entry = record.Entries[index]
		if entry.Verdict == "counted" then
			entry.Outcome = outcome
			break
		end
	end
	if outcome == "back" then
		record.Back += 1
		Score.Undone:Fire(player, outcome, record.Back)
	elseif outcome == "held" then
		record.Held += 1
		Score.Undone:Fire(player, outcome, record.Held)
	end
	record.Revision += 1
end

--- What a player has now. Also works for someone who left less than 30 minutes ago.
function Score.Get(player: Player): Summary
	local record = records[player.UserId]
	if not record then
		return { Total = 0, Families = {} :: { [Family]: number }, Recent = {} }
	end
	local total, families = Score.Sum(record)
	return { Total = total, Families = families, Recent = table.clone(record.Recent) }
end

--- Everything about somebody who is here or left less than 30 minutes ago, by user ID. Don't change it.
function Score.Find(userId: number): Record?
	return records[userId]
end

--- Everyone with a record, by user ID.
function Score.GetRecords(): { [number]: Record }
	return records
end

--- How many incidents that count a player had within so many seconds, of one check or of all. Of each check it
--- only knows the last 40.
function Score.CountRecent(record: Record, seconds: number, check: CheckId?): number
	local count = 0
	local since = os.clock() - seconds
	for id, stamps in record.Stamps do
		if check and id ~= check then
			continue
		end
		for _, at in stamps do
			if at >= since then
				count += 1
			end
		end
	end
	return count
end

local function clear(record: Record, by: string)
	record.Tallies, record.Repeats, record.Stamps = {}, {}, {}
	record.Recent, record.History = {}, {}
	record.Back, record.Held = 0, 0
	for _, entry in record.Entries do
		entry.Left, entry.IsCleared = 0, true
	end
	record.Cleared = { By = by, At = os.time() }
	record.Revision += 1
end

--- Takes a player's points away. What was found stays, as cleared, so that others can still see what it was about.
function Score.Clear(player: Player, by: string)
	local record = records[player.UserId]
	if record then
		clear(record, by)
	end
end

--- The same for everyone, also those who left.
function Score.ClearAll(by: string)
	for _, record in records do
		clear(record, by)
	end
end

--- A player's points without those of one check, for who may teach.
Calibration.UseScores(function(player, without)
	if Score.IsExempt(player) then
		return math.huge
	end
	local record = records[player.UserId]
	if not record then
		return 0
	end
	local total = 0
	for check, points in Score.GetTallies(record) do
		if check ~= without then
			total += points
		end
	end
	return total
end)

--- Starts forgetting those who left, and writing down how scores change.
function Score.Start()
	Players.PlayerRemoving:Connect(function(player)
		local record = records[player.UserId]
		if record then
			record.LeftAt = os.clock()
			record.Revision += 1
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		local record = records[player.UserId]
		if record then
			record.LeftAt = nil
			record.Name, record.DisplayName = player.Name, player.DisplayName
			record.Revision += 1
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Score.HISTORY_STEP)
			for userId, record in records do
				if record.LeftAt and os.clock() - record.LeftAt > KEEP_SECONDS then
					records[userId] = nil
					continue
				end
				table.insert(record.History, (Score.Sum(record)))
				if #record.History > HISTORY_LENGTH then
					table.remove(record.History, 1)
				end
			end
		end
	end)
end

return Score
