--!strict
--!native
--[[
	What can be told from the samples of a replay, without drawing anything: where somebody was at a moment, where
	nothing arrived from their device for a while, and where they were suddenly somewhere else.

		local track = ReplayTrack.New(replay.Main, replay.Marks)
		local moment = ReplayTrack.At(track, 12.4)

	A bad connection and cheating look alike when only places are compared. Here a pause in what arrived is kept as
	one: a ghost stands still during it, and then is where the next sample says.
]]

local Format = require(script.Parent.ReplayFormat)

--- A place where a line can't be drawn through. "gap" is one after nothing arrived, which a bad connection explains,
--- "jump" one that it doesn't, and "back" and "moved" are those that Keystone made itself.
export type LeapKind = "gap" | "jump" | "back" | "moved"

export type Leap = {
	Kind: LeapKind,
	--- Seconds, and the samples before and after it.
	From: number,
	To: number,
	First: number,
	Last: number,
	Start: Vector3,
	End: Vector3,
	Studs: number,
	Text: string,
	--- Whether they stood still before it. Then nobody can tell since when nothing arrived.
	WasStill: boolean,
}

export type Track = {
	Samples: { Format.Sample },
	--- Studs along the ground up to each sample, which walking goes by.
	Walked: { number },
	Leaps: { Leap },
	--- By the number of a sample: the leap that goes on after it, if there is one.
	During: { [number]: Leap },
	Seats: { [string]: Format.Seat },
}

--- What somebody did at one moment.
export type Moment = {
	IsAlive: boolean,
	Frame: CFrame,
	--- An index into the states of ReplayFormat.
	State: number,
	--- Studs per second along the ground, by the places that arrived and not by what the device says.
	Speed: number,
	--- Studs per second upwards.
	Rise: number,
	Walked: number,
	Ping: number,
	Seat: Format.Seat?,
	Leap: Leap?,
	--- The number of the sample before.
	Index: number,
}

--- What a line of the path is: "gap" and so on, or "way" for an ordinary piece.
export type Piece = { From: Vector3, To: Vector3, At: number, Kind: LeapKind | "way" }

--- Marks and leaps that come about together, for one point on a timeline.
export type Event = {
	At: number,
	Kind: Format.MarkKind | LeapKind,
	--- Different texts, the most important one first.
	Texts: { string },
	Position: Vector3?,
}

--- Seconds without anything new that are a pause, and studs that somebody has to be further on after it.
local PAUSE_SECONDS = 0.3
local LEAP_STUDS = 3.5
--- Without a pause it is a leap when it is this many times as far as their speed explains.
local LEAP_FACTOR = 1.6
--- Slower than this somebody stood still.
local STILL = 2
--- Whoever stands still sends nothing new, which looks like a connection that hangs. So what somebody can walk in this
--- many seconds, and a bit more, may have been one that hung when they went on.
local HANG_SECONDS = 3
local HANG_FACTOR = 1.2
--- Seconds over which a speed is measured.
local SPEED_SECONDS = 0.35
--- Seconds around a leap in which a mark explains it.
local EXPLAINED_SECONDS = 0.35
--- Seconds within which events are one, and texts that one has at most.
local SAME_SECONDS = 0.4
local MAX_TEXTS = 3

--- The most important kind of an event stands for all of it.
local WEIGHT: { [string]: number } = { check = 6, back = 5, jump = 4, gap = 3, moved = 2, unsure = 1 }

local ReplayTrack = {}

local function placeOf(sample: Format.Sample): Vector3
	return Vector3.new(sample.X, sample.Y, sample.Z)
end

local function has(sample: Format.Sample, flag: number): boolean
	return bit32.band(sample.Flags, flag) ~= 0
end

--- "0.9 s"
local function seconds(value: number): string
	return `{math.round(value * 10) / 10} s`
end

local function describe(kind: LeapKind, pause: number, studs: number, wasStill: boolean): string
	local far = `{math.round(studs)} studs`
	if kind == "gap" and wasStill then
		return `Nothing new for {seconds(pause)}, then {far} on. They stood still or lagged`
	elseif kind == "gap" then
		return `Nothing arrived for {seconds(pause)}, then {far} on ({math.round(studs / pause)} studs/s)`
	elseif kind == "jump" then
		return if wasStill and pause >= PAUSE_SECONDS
			then `Stood still for {seconds(pause)}, then {far} away at once`
			else `{far} at once`
	end
	return if kind == "back" then "Put back" else "Moved by a command"
end

--- Reads all samples of one person. Marks are those of the replay, for the one whom it is about.
function ReplayTrack.New(person: Format.Person, marks: { Format.Mark }?): Track
	local samples: { Format.Sample } = {}
	-- Whatever doesn't fit isn't read, should the two ever disagree.
	local count = math.min(person.Count, buffer.len(person.Samples) // Format.SIZE)
	for index = 0, count - 1 do
		table.insert(samples, Format.Read(person.Samples, index))
	end
	local walked: { number } = {}
	local leaps: { Leap } = {}
	local during: { [number]: Leap } = {}
	--- The last sample that something had arrived for.
	local last = 0
	for index, sample in samples do
		local before = samples[index - 1]
		walked[index] = if before then walked[index - 1] else 0
		if not has(sample, Format.ALIVE) then
			last = 0
			continue
		elseif last == 0 or has(sample, Format.FIRST) then
			last = index
			continue
		elseif not has(sample, Format.IS_NEW) then
			continue
		end
		local from = samples[last]
		local start, there = placeOf(from), placeOf(sample)
		local studs = (there - start).Magnitude
		local pause = (sample.Time - from.Time) / 1000
		local pace = math.max(from.Velocity.Magnitude, sample.Velocity.Magnitude)
		local isPause = pause >= PAUSE_SECONDS
		-- Somebody who stands sends no new places either, but their last velocity says that they stopped.
		local wasStill = samples[index - 1].Velocity.Magnitude < STILL
		-- After standing still only what is too far for the first step counts.
		local reach = if isPause and not wasStill
			then LEAP_STUDS
			else pace * math.min(pause, PAUSE_SECONDS / 2) * LEAP_FACTOR + LEAP_STUDS
		if studs > reach then
			-- They walk when it arrives again, while somebody who was put somewhere stands there.
			local arriving = sample.Velocity.Magnitude
			local walkable = arriving * math.min(pause, HANG_SECONDS) * HANG_FACTOR + LEAP_STUDS
			local isGap = isPause and (not wasStill or studs <= walkable)
			local kind: LeapKind = if isGap then "gap" else "jump"
			for _, mark in marks or {} do
				if
					(mark.Kind == "back" or mark.Kind == "moved")
					and mark.At >= from.Time / 1000 - EXPLAINED_SECONDS / 2
					and mark.At <= sample.Time / 1000 + EXPLAINED_SECONDS
				then
					kind = mark.Kind :: LeapKind
				end
			end
			local leap: Leap = {
				Kind = kind,
				From = from.Time / 1000,
				To = sample.Time / 1000,
				First = last,
				Last = index,
				Start = start,
				End = there,
				Studs = studs,
				Text = describe(kind, pause, studs, wasStill),
				WasStill = wasStill,
			}
			table.insert(leaps, leap)
			for at = last, index - 1 do
				during[at] = leap
			end
		else
			local flat = Vector3.new(there.X - start.X, 0, there.Z - start.Z).Magnitude
			for at = last + 1, index do
				walked[at] = walked[last] + flat * (at - last) / (index - last)
			end
		end
		last = index
	end
	return { Samples = samples, Walked = walked, Leaps = leaps, During = during, Seats = person.Seats }
end

--- The number of the last sample at or before a moment, or 0.
function ReplayTrack.Find(track: Track, at: number): number
	local time = at * 1000
	local low, high = 0, #track.Samples
	while low < high do
		local middle = (low + high + 1) // 2
		if track.Samples[middle].Time <= time then
			low = middle
		else
			high = middle - 1
		end
	end
	return low
end

local function frameOf(sample: Format.Sample): CFrame
	return CFrame.new(sample.X, sample.Y, sample.Z)
		* CFrame.fromOrientation(sample.Pitch, sample.Yaw, sample.Roll)
end

--- How fast somebody went up to a sample, by where they were a moment before. Leaps don't count.
local function measure(track: Track, index: number): (number, number)
	local samples = track.Samples
	local last = samples[index]
	local first = index
	while
		first > 1
		and last.Time - samples[first].Time < SPEED_SECONDS * 1000
		and has(samples[first - 1], Format.ALIVE)
		and not has(samples[first], Format.FIRST)
		and not track.During[first - 1]
	do
		first -= 1
	end
	local passed = (last.Time - samples[first].Time) / 1000
	if passed <= 0 then
		local velocity = last.Velocity
		return Vector3.new(velocity.X, 0, velocity.Z).Magnitude, velocity.Y
	end
	local moved = placeOf(last) - placeOf(samples[first])
	return Vector3.new(moved.X, 0, moved.Z).Magnitude / passed, moved.Y / passed
end

--- What somebody did at a moment, in seconds since the start. Nil when there is no sample at all.
function ReplayTrack.At(track: Track, at: number): Moment?
	local samples = track.Samples
	if #samples == 0 then
		return nil
	end
	local index = math.max(1, ReplayTrack.Find(track, at))
	local before, after = samples[index], samples[index + 1]
	local leap = track.During[index]
	local frame, walked = frameOf(before), track.Walked[index]
	if
		after
		and not leap
		and has(before, Format.ALIVE)
		and has(after, Format.ALIVE)
		and not has(after, Format.FIRST)
	then
		local share = math.clamp((at * 1000 - before.Time) / math.max(1, after.Time - before.Time), 0, 1)
		frame = frame:Lerp(frameOf(after), share)
		walked += (track.Walked[index + 1] - walked) * share
	end
	local speed, rise = measure(track, index)
	return {
		-- Before the first sample, nobody knows.
		IsAlive = has(before, Format.ALIVE) and at * 1000 >= before.Time - 1000,
		Frame = frame,
		State = before.State,
		Speed = speed,
		Rise = rise,
		Walked = walked,
		Ping = before.Ping,
		Seat = if before.Seat > 0 then track.Seats[tostring(before.Seat)] else nil,
		Leap = leap,
		Index = index,
	}
end

--- The path in pieces, in order, each with when it ends.
function ReplayTrack.GetPieces(track: Track): { Piece }
	local pieces: { Piece } = {}
	local samples = track.Samples
	for index = 2, #samples do
		local before, sample = samples[index - 1], samples[index]
		local leap = track.During[index - 1]
		if leap then
			if leap.Last == index then
				table.insert(pieces, { From = leap.Start, To = leap.End, At = leap.To, Kind = leap.Kind })
			end
		elseif
			has(before, Format.ALIVE)
			and has(sample, Format.ALIVE)
			and has(sample, Format.IS_NEW)
			and not has(sample, Format.FIRST)
		then
			table.insert(pieces, {
				From = placeOf(before),
				To = placeOf(sample),
				At = sample.Time / 1000,
				Kind = "way" :: any,
			})
		end
	end
	return pieces
end

--- Everything worth stopping at, in order: marks, and leaps that nothing explains.
function ReplayTrack.GetEvents(track: Track, marks: { Format.Mark }): { Event }
	local all: { { At: number, Kind: string, Text: string, Position: Vector3? } } = {}
	for _, mark in marks do
		table.insert(all, { At = mark.At, Kind = mark.Kind, Text = mark.Text, Position = mark.Position })
	end
	for _, leap in track.Leaps do
		if leap.Kind == "gap" or leap.Kind == "jump" then
			table.insert(all, { At = leap.To, Kind = leap.Kind, Text = leap.Text, Position = leap.End })
		end
	end
	table.sort(all, function(a: any, b: any)
		return if a.At ~= b.At then a.At < b.At else WEIGHT[a.Kind] > WEIGHT[b.Kind]
	end)
	local events: { Event } = {}
	local from = -math.huge
	for _, one in all do
		local event = events[#events]
		if not event or one.At - from > SAME_SECONDS then
			from = one.At
			event = { At = one.At, Kind = one.Kind :: any, Texts = {}, Position = one.Position }
			table.insert(events, event)
		end
		local isFirst = #event.Texts == 0 or WEIGHT[one.Kind] > WEIGHT[event.Kind]
		if WEIGHT[one.Kind] > WEIGHT[event.Kind] then
			event.Kind = one.Kind :: any
		end
		if not table.find(event.Texts, one.Text) then
			if isFirst then
				table.insert(event.Texts, 1, one.Text)
			else
				table.insert(event.Texts, one.Text)
			end
			event.Texts[MAX_TEXTS + 1] = nil :: any
		end
	end
	return events
end

return ReplayTrack
