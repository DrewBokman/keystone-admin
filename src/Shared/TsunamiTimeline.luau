--!strict
--[[
	What a tsunami does when, for the server and every device, from the few numbers that the server chose. t is in seconds since
	it began, and places are in its own frame, see Shared/Surge.

	It isn't a flood that comes quickly. The water at the shore draws back first. Then one long wave comes in from the edge of the
	map as a wall that gets higher the closer it is, breaks before it gets to the middle, and goes on as white water that gets
	lower and slower with every stud and at last stops. Behind the wave the water is much lower than its top, and it never stands
	higher than the ground that it reached. After a moment all of it runs back out, faster than it stopped, the farthest first,
	and takes along who is in it.
]]

local FloodTimeline = require(script.Parent.FloodTimeline)
local FrontRun = require(script.Parent.FrontRun)
local Surge = require(script.Parent.Surge)

export type Tsunami = {
	--- A place on the ground in the middle, and the way that the wave takes, as an angle around Y.
	Position: Vector3,
	Heading: number,
	--- 1, which only gets to the knees, to 5, which goes over roofs.
	Strength: number,
	--- Studs before the middle at which it begins.
	Reach: number,
	Seed: number,
}

--- What a strength means: studs that the wall is high when it breaks and that the water is deep in the middle, how far beyond that
--- it gets, and studs per second at which it comes.
export type Kind = { Wall: number, Deep: number, Past: number, Speed: number }

local KINDS: { Kind } = {
	{ Wall = 13, Deep = 2.2, Past = 130, Speed = 48 },
	{ Wall = 24, Deep = 5.5, Past = 200, Speed = 53 },
	{ Wall = 40, Deep = 10, Past = 280, Speed = 58 },
	{ Wall = 60, Deep = 18, Past = 370, Speed = 63 },
	{ Wall = 84, Deep = 31, Past = 460, Speed = 68 },
}

local Timeline = {
	STRONGEST = #KINDS,
	--- Seconds until the wave sets off, in which the water draws back.
	WARN = 7,
	--- Studs before the middle at which it breaks.
	BREAKS = -115,
	--- Seconds in which it stands, in which it runs back, and in which the mud dries.
	STANDS = 3.5,
	DRAIN = 15,
	DRIES = 9,
}
local smooth = FloodTimeline.smooth

--- Parts of the way after breaking on which the wall comes down to white water, and how much higher than what follows that is.
local FALLS, BORE = 0.26, 1.35
--- How the water gets lower along that way, as a power.
local WEDGE = 0.6
--- Studs behind the front in which the hump behind the wall runs out, for each stud that it is high, and at least.
local TAIL, TAIL_LEAST = 1.3, 24
--- Part of its height that it has at the edge of the map.
local YOUNG = 0.42
--- Studs that its ends are behind its middle, so far to the side, and at most.
local BOW, BOW_AT, BOW_MOST = 70, 700, 150
--- Studs that it is uneven, as a wall and as white water.
local EVEN, RAGGED = 5, 34
--- How much of the speed of the front the water behind it has, right there and further back, and studs in which that changes.
local PUSH, CARRY, FADES = 0.95, 0.4, 90
--- The fastest that people are taken along, in and out, in studs per second.
local MOST, OUT = 40, 21
--- Seconds in which it begins to run back, quick enough to take those along who are in what is shallow and soon dry.
local PULLS = 2.2
--- Part of the time in which it runs back after which the farthest is dry.
local FIRST = 0.55

function Timeline.kind(strength: number): Kind
	return KINDS[math.clamp(math.round(strength), 1, #KINDS)]
end

--- Its way, along the middle.
function Timeline.run(tsunami: Tsunami): FrontRun.Run
	local kind = Timeline.kind(tsunami.Strength)
	return FrontRun.new({
		Warn = Timeline.WARN,
		Gathers = 0,
		From = -tsunami.Reach,
		Slows = Timeline.BREAKS,
		To = kind.Past,
		Speed = kind.Speed,
	})
end

function Timeline.surge(tsunami: Tsunami): Surge.Surge
	local kind, run = Timeline.kind(tsunami.Strength), Timeline.run(tsunami)
	local seed = tsunami.Seed % 1000
	local from, breaks = -tsunami.Reach, Timeline.BREAKS
	local way = kind.Past - breaks
	local ebb = run.Stops + Timeline.STANDS
	local gone = ebb + Timeline.DRAIN
	--- Studs of water at the place where it breaks, so that there are as many as there should be in the middle.
	local whole = kind.Deep / (1 + breaks / way) ^ WEDGE

	--- Studs that a place is ahead of the middle of the front.
	local function aside(x: number, z: number): number
		local bow = math.min(BOW * (z / BOW_AT) ^ 2, BOW_MOST)
		local rough = EVEN + (RAGGED - EVEN) * smooth(0, 0.5 * way, x - breaks)
		return bow - rough * (math.noise(z / 85, seed * 0.37 + 0.5) + 0.35 * math.noise(z / 27, seed + 0.3))
	end
	--- The most water that stays at a place.
	local function deep(x: number): number
		return if x <= breaks then whole else whole * math.max(1 - (x - breaks) / way, 0) ^ WEDGE
	end
	--- Studs that the front is high when it is there.
	local function crest(x: number): number
		if x < breaks then
			return kind.Wall * (YOUNG + (1 - YOUNG) * smooth(from, breaks - 90, x))
		end
		return kind.Wall + (BORE * deep(x) + 1 - kind.Wall) * smooth(0, FALLS * way, x - breaks)
	end
	local function front(z: number, t: number): number
		local middle = run.At(t)
		return middle - aside(middle - aside(middle, z), z)
	end
	local function level(x: number, z: number, since: number, t: number): number
		if since < 0 then
			return -math.huge
		end
		local own = x + aside(x, z)
		local stays = deep(own)
		if stays <= 0 then
			return -math.huge
		end
		local at = run.At(t)
		local behind = math.max(at - own, 0)
		local high = 0.86 * crest(at)
		-- The wall first, and behind it only what follows.
		local rises = stays * (0.6 + 0.4 * smooth(0, 70, behind))
		local tall = rises + math.max(high - rises, 0) * math.exp(-behind / math.max(TAIL * high, TAIL_LEAST))
		if t > ebb then
			-- What got the farthest is dry first.
			local last = if own <= breaks then 1 else 1 - (1 - FIRST) * ((own - breaks) / way)
			local left = math.clamp((t - ebb) / (Timeline.DRAIN * last), 0, 1)
			tall = (tall + 1.5) * (1 - smooth(0, 1, left ^ 0.9)) - 1.5
		end
		return tall
	end
	local function current(x: number, z: number, since: number, t: number): number
		if since < 0 then
			return 0
		end
		if t > ebb then
			-- It gets faster the lower it is, and stops with the last of it.
			return -OUT * smooth(ebb, ebb + PULLS, t) * (1 - smooth(gone - 2, gone, t))
		end
		local behind = math.max(run.At(t) - x - aside(x, z), 0)
		return run.Speed(t) * (CARRY + (PUSH - CARRY) * math.exp(-behind / FADES))
	end

	return {
		Name = "Tsunami",
		Doing = "in a tsunami",
		Frame = CFrame.new(tsunami.Position) * CFrame.Angles(0, -tsunami.Heading, 0),
		Seed = tsunami.Seed,
		IsSnow = false,
		Gust = 0,
		Warn = Timeline.WARN,
		Ebb = ebb,
		Gone = gone,
		Over = gone + Timeline.DRIES,
		Begins = from,
		Ends = kind.Past,
		Long = 0.9 * kind.Wall,
		Wide = nil,
		Crest = kind.Wall,
		Grown = function(t)
			return smooth(Timeline.WARN - 0.3, Timeline.WARN + 2.5, t)
		end,
		Front = front,
		Speed = run.Speed,
		Since = function(x, z, t)
			return t - run.When(x + aside(x, z))
		end,
		At = function(x, z)
			local tall = crest(x + aside(x, z))
			-- What it costs follows from all of the water, of which the front is a part.
			return { Height = math.min(tall, 26) / 0.7, Crest = tall, Seed = tsunami.Seed }
		end,
		Ground = nil,
		Level = level,
		Mark = function(x, z)
			return math.max(deep(x + aside(x, z)), 0)
		end,
		Current = current,
		Stream = function(x, z, since, t)
			return math.clamp(current(x, z, since, t), -MOST, MOST)
		end,
		Rough = function(x, z, since, t)
			local tall = math.clamp(deep(x + aside(x, z)) / 9, 0.12, 1)
			return tall * (1 + 1.6 * math.exp(-math.max(since, 0) / 6)) * (1 - 0.7 * smooth(ebb, gone, t))
		end,
		Swells = FloodTimeline.swells(tsunami),
	}
end

return Timeline
