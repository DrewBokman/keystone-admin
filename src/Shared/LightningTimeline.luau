--!strict
--[[
	When and where lightning flashes in a storm, and how bright it is at each moment. Everything follows from a seed
	and from the seconds since the storm began, so every device draws the same without being told of each flash, and
	whoever joins later sees the same from then on.

	As in nature most of it stays in the clouds or is far away, it comes singly and in small groups, and one flash
	has up to three strokes in the same channel.

	Eyes come before nature. Real strokes follow each other within 0.05 seconds, which is a strobe. Here they are at
	least GAP apart, only one flash runs at a time, and none begins until the one before is over. So there are never more
	than three rises of light in any second, which is what WCAG 2.3.1 allows whatever their size. Whoever changes a
	number here has to keep that, and Tests/Lightning.spec.luau measures it.
]]

local Timeline = {}

--- "cloud" lights up clouds from within, "crawler" runs along below them, and the others strike the ground.
export type Kind = "cloud" | "crawler" | "far" | "near"
--- Seconds after the beginning of the flash, and how bright it is, up to 1.
export type Stroke = { At: number, Level: number }
export type Flash = {
	--- Seconds since the storm began, and how long it can be seen.
	At: number,
	Length: number,
	Kind: Kind,
	--- Level, from the middle of the storm: where it strikes, or where it is in the clouds.
	Offset: Vector3,
	--- For everything else about it.
	Seed: number,
	Strokes: { Stroke },
}
--- The middle of the storm, from so many seconds after its beginning on.
export type Middle = { From: number, Place: Vector3 }

--- Time is planned in pieces of so many seconds, each on its own, so nobody has to go through all that was before.
Timeline.PIECE = 60
--- Studs from the ground to the clouds: near the middle, and how much more for each stud beyond NEAR. Real clouds are
--- so high that what is miles away still stands tall above the horizon.
local CLOUDS, RISING, NEAR = 180, 0.26, 330
--- Seconds that a leader takes on its way down, or a crawler along the clouds, before the first stroke.
Timeline.LEADER = 0.24
Timeline.CRAWL = 0.7
--- Seconds between strokes, at least and at most.
Timeline.GAP = 0.37
local GAP_MOST = 0.52
--- Seconds in which light rises, for a channel and for everything that covers much of the screen, and by which it has
--- fallen to a third.
Timeline.RISE, Timeline.AREA_RISE = 0.07, 0.11
local FALL, AREA_FALL = 0.17, 0.24
--- Seconds after the last stroke in which the rest of the glow goes out.
Timeline.GLOW = 0.95
--- Studs from which nobody sees or hears it any more. For people farther from it than that it is where it would be if the
--- map repeated after so many studs, so that it storms for those who are far away from the others too.
Timeline.REACH = 2400
Timeline.REPEAT = 3600

--- Seconds of quiet at the beginning of a storm, while the clouds gather, and of each piece.
local FIRST, QUIET = 3.5, 0.6
--- Between groups: this at least, more on average, and at most.
local PAUSE, PAUSE_MORE, PAUSE_MOST = 2.5, 5.5, 20
--- Between the flashes of a group.
local WITHIN = NumberRange.new(0.15, 1.3)
--- One close by comes this soon in every storm, and later in so many pieces of a hundred.
local NEAR_FIRST = 11
local NEAR_CHANCE = 0.55
--- Of all others.
local CLOUD_CHANCE, CRAWLER_CHANCE = 0.58, 0.15
--- Studs from the middle.
local DISTANCES: { [Kind]: NumberRange } = {
	cloud = NumberRange.new(150, 1500),
	crawler = NumberRange.new(60, 560),
	far = NumberRange.new(420, 1600),
	near = NumberRange.new(110, 330),
}

--- Rises from 0 to 1 between two places, gently at both ends.
local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

local function newFlash(random: Random, kind: Kind, at: number): Flash
	local range = DISTANCES[kind]
	local angle = random:NextNumber(0, 2 * math.pi)
	local distance = random:NextNumber(range.Min, range.Max)
	local first = if kind == "crawler" then Timeline.CRAWL elseif kind == "cloud" then 0 else Timeline.LEADER
	local strokes: { Stroke } = { { At = first, Level = 1 } }
	-- A crawler has one.
	local count = if kind == "crawler" then 1 else random:NextInteger(1, 3)
	-- One that strikes close by always flickers.
	count = if kind == "near" then math.max(count, 2) else count
	for index = 2, count do
		strokes[index] = {
			At = strokes[index - 1].At + random:NextNumber(Timeline.GAP, GAP_MOST),
			Level = random:NextNumber(0.5, 0.7) * if index == 3 then 0.7 else 1,
		}
	end
	return {
		At = at,
		Length = strokes[count].At + Timeline.GLOW,
		Kind = kind,
		Offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance,
		Seed = random:NextInteger(1, 2 ^ 30),
		Strokes = strokes,
	}
end

--- All flashes of one piece of time, in order. The first piece is 0.
function Timeline.plan(seed: number, piece: number): { Flash }
	local random = Random.new(seed * 7919 + piece)
	local flashes: { Flash } = {}
	local begin = piece * Timeline.PIECE
	local at = begin + (if piece == 0 then FIRST else QUIET) + random:NextNumber(0, 5)
	local isNearDue = piece == 0 or random:NextNumber() < NEAR_CHANCE
	local nearFrom = begin + if piece == 0 then NEAR_FIRST else random:NextNumber(0, 0.7 * Timeline.PIECE)
	while true do
		local group = random:NextNumber()
		for _ = 1, if group < 0.6 then 1 elseif group < 0.87 then 2 else 3 do
			local chance = random:NextNumber()
			local kind: Kind = if chance < CLOUD_CHANCE
				then "cloud"
				elseif chance < CLOUD_CHANCE + CRAWLER_CHANCE then "crawler"
				else "far"
			if isNearDue and at >= nearFrom then
				kind, isNearDue = "near", false
			end
			local flash = newFlash(random, kind, at)
			if at + flash.Length > begin + Timeline.PIECE then
				return flashes
			end
			table.insert(flashes, flash)
			at += flash.Length + random:NextNumber(WITHIN.Min, WITHIN.Max)
		end
		at += math.min(PAUSE - PAUSE_MORE * math.log(1 - random:NextNumber()), PAUSE_MOST)
	end
end

--- All flashes that can be seen at some time between two moments, in order.
function Timeline.between(seed: number, from: number, to: number): { Flash }
	local found: { Flash } = {}
	for piece = math.max(from // Timeline.PIECE, 0), to // Timeline.PIECE do
		for _, flash in Timeline.plan(seed, piece) do
			if flash.At + flash.Length > from and flash.At < to then
				table.insert(found, flash)
			end
		end
	end
	return found
end

--- The first one that isn't over at a moment.
function Timeline.next(seed: number, time: number): Flash
	local from = math.max(time, 0)
	-- No piece is without any.
	return Timeline.between(seed, from, (from // Timeline.PIECE + 2) * Timeline.PIECE - 1)[1]
end

--- Whether those who asked for less motion get to see it, slowly. No two of them are close together.
function Timeline.isCalm(seed: number, flash: Flash): boolean
	local window = 12
	local begin = flash.At // window * window
	return flash.At - begin < window / 2 and Timeline.next(seed, begin).At == flash.At
end

--- The middle that counts for a flash.
function Timeline.middle(middles: { Middle }, flash: Flash): Vector3
	local place = middles[1].Place
	for _, middle in middles do
		if middle.From <= flash.At then
			place = middle.Place
		end
	end
	return place
end

--- Where a flash is, as high as the middle, for someone who looks from a place. That is the same for everybody within
--- REACH of it.
function Timeline.place(middle: Vector3, flash: Flash, eye: Vector3): Vector3
	local place = middle + flash.Offset
	if ((eye - place) * Vector3.new(1, 0, 1)).Magnitude < Timeline.REACH then
		return place
	end
	local function copies(distance: number): number
		return math.round(distance / Timeline.REPEAT) * Timeline.REPEAT
	end
	return place + Vector3.new(copies(eye.X - place.X), 0, copies(eye.Z - place.Z))
end

--- Studs from the ground to the clouds of a flash.
function Timeline.height(flash: Flash): number
	return CLOUDS + RISING * math.max(flash.Offset.Magnitude - NEAR, 0)
end

local function light(strokes: { Stroke }, t: number, rise: number, fall: number, count: number?): number
	local most = 0
	for index = 1, count or #strokes do
		local stroke = strokes[index]
		local since = t - stroke.At
		if since > 0 then
			local now = if since < rise then smooth(0, rise, since) else math.exp(-(since - rise) / fall)
			most = math.max(most, stroke.Level * now)
		end
	end
	return most
end

--- How bright the channel is, 0 to 1, so many seconds after the flash began. Branches only have part in the first
--- stroke, so they ask for one.
function Timeline.channel(flash: Flash, t: number, count: number?): number
	return light(flash.Strokes, t, Timeline.RISE, FALL, count)
end

--- The same for clouds, ground and everything else that is lit by it. Slower, since that is much of the screen.
function Timeline.area(flash: Flash, t: number): number
	local last = flash.Strokes[#flash.Strokes].At
	return light(flash.Strokes, t, Timeline.AREA_RISE, AREA_FALL)
		* (1 - smooth(last + 0.6 * Timeline.GLOW, last + Timeline.GLOW, t))
end

--- Instead of both with less motion: one slow glow of CALM seconds.
Timeline.CALM = 3
function Timeline.calm(t: number): number
	return smooth(0, 0.8, t) * (1 - smooth(1, Timeline.CALM, t))
end

return Timeline
