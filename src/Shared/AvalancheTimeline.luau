--!strict
--[[
	What an avalanche does when, for the server and every device, from the few numbers that the server chose. t is in seconds
	since it began, and places are in its own frame, see Shared/Surge.

	A crack opens at the top, and the slab below it breaks. It gathers speed down the slope as snow that runs like water, with a
	cloud of powder over it and a blast of air ahead of it. Where the slope ends it gets slower, and it stops within moments: what
	was as loose as water is as hard as a wall then, and lies there in heaps until it melts. Where a map has no slope it comes
	over flat ground from further away, and everything else is the same.

	It has two sides, other than water: whoever gets out of its way is safe. The server has looked how high the ground is along its
	way, a few places on lines next to each other, so everybody sees it on the same ground.
]]

local FloodTimeline = require(script.Parent.FloodTimeline)
local FrontRun = require(script.Parent.FrontRun)
local Surge = require(script.Parent.Surge)

--- Heights of the ground over that of the start of the frame: Lanes of them side by side, and then the same every STEP studs.
export type Ground = { number }
export type Avalanche = {
	--- A place on the ground in the middle of those it is for, and the way that it takes, as an angle around Y.
	Position: Vector3,
	Heading: number,
	--- 1, which only takes the feet away, to 5.
	Strength: number,
	--- Where it breaks loose, where it begins to get slower, and where it stops, along its way.
	From: number,
	Slows: number,
	To: number,
	--- Whether it comes down a slope, where it breaks loose as a slab.
	IsSlope: boolean,
	Ground: Ground,
	Seed: number,
}

--- What a strength means: studs that its front is high, that the snow is deep while it runs and when it lies there, that it is
--- wide to each side, that it gets beyond the middle, and studs per second at which it comes.
export type Kind = { Front: number, Flow: number, Lies: number, Wide: number, Past: number, Speed: number }

local KINDS: { Kind } = {
	{ Front = 4, Flow = 2, Lies = 1.3, Wide = 65, Past = 60, Speed = 34 },
	{ Front = 7, Flow = 4, Lies = 2.4, Wide = 85, Past = 80, Speed = 40 },
	{ Front = 11, Flow = 6, Lies = 3.4, Wide = 110, Past = 105, Speed = 46 },
	{ Front = 16, Flow = 8.5, Lies = 3.9, Wide = 140, Past = 135, Speed = 52 },
	{ Front = 23, Flow = 11, Lies = 4.2, Wide = 175, Past = 170, Speed = 58 },
}

local Timeline = {
	STRONGEST = #KINDS,
	--- Seconds until it sets off. The crack is there after CRACKS.
	WARN = 4,
	CRACKS = 1.2,
	--- Seconds in which it gathers speed on a slope.
	GATHERS = 4.5,
	--- Seconds in which it lies there, in which it melts, and in which the last wet places dry.
	STANDS = 17,
	DRAIN = 12,
	DRIES = 4,
	--- Seconds by which the air is ahead of it.
	GUST = 0.9,
	--- Studs between the places along its way at which the server has looked for the ground, and how many there are side by side.
	STEP = 12,
	LANES = 5,
	--- How much higher than the snow at its front the cloud over it gets.
	CLOUD = 5.2,
}
local smooth = FloodTimeline.smooth
local STEP, LANES = Timeline.STEP, Timeline.LANES
--- Part of its width to each side in which it is as high as it is.
local BROAD = 0.55
--- Studs that its sides are behind its middle, and that its front is uneven.
local BOW, RAGGED = 55, 16
--- Studs after its beginning in which it is as high as it gets.
local GROWS = 90
--- What is left of its height where it stops.
local TIRED = 0.4
--- Part of the snow that stays on the way, up to where it begins to get slower.
local STAYS = 0.3
--- Seconds in which running snow becomes what lies there.
local SETTLES = 1.4

function Timeline.kind(strength: number): Kind
	return KINDS[math.clamp(math.round(strength), 1, #KINDS)]
end

--- How many places there are along the way.
function Timeline.rows(from: number, to: number): number
	return math.ceil((to - from) / STEP) + 1
end

--- Studs to the side of the middle at which a lane is.
function Timeline.lane(strength: number, index: number): number
	return ((index - 1) / (LANES - 1) * 2 - 1) * Timeline.kind(strength).Wide
end

function Timeline.run(avalanche: Avalanche): FrontRun.Run
	return FrontRun.new({
		Warn = Timeline.WARN,
		Gathers = if avalanche.IsSlope then Timeline.GATHERS else 0,
		From = avalanche.From,
		Slows = avalanche.Slows,
		To = avalanche.To,
		Speed = Timeline.kind(avalanche.Strength).Speed,
	})
end

function Timeline.surge(avalanche: Avalanche): Surge.Surge
	local kind, run = Timeline.kind(avalanche.Strength), Timeline.run(avalanche)
	local seed = avalanche.Seed % 1000
	local from, slows, to, wide = avalanche.From, avalanche.Slows, avalanche.To, kind.Wide
	local heights = avalanche.Ground
	local rows = #heights // LANES
	local stops = run.Stops
	local ebb = stops + Timeline.STANDS
	local gone = ebb + Timeline.DRAIN

	local function ground(x: number, z: number): number
		if rows < 2 then
			return 0
		end
		local along = math.clamp((x - from) / STEP, 0, rows - 1)
		local across = math.clamp((z / wide + 1) / 2 * (LANES - 1), 0, LANES - 1)
		local row, lane = math.min(along // 1, rows - 2), math.min(across // 1, LANES - 2)
		local u, v = along - row, across - lane
		local a = row * LANES + lane + 1
		local before = heights[a] + (heights[a + 1] - heights[a]) * v
		local after = heights[a + LANES] + (heights[a + LANES + 1] - heights[a + LANES]) * v
		return before + (after - before) * u
	end
	--- 1 in its middle, 0 at its sides.
	local function side(z: number): number
		return 1 - smooth(BROAD * wide, wide, math.abs(z) + 9 * math.noise(z / 30, seed + 0.7))
	end
	local function aside(z: number): number
		return BOW * (z / wide) ^ 2
			- RAGGED * (math.noise(z / 46, seed * 0.37 + 0.5) + 0.4 * math.noise(z / 17, seed))
	end
	local function crest(own: number, z: number): number
		local late = math.clamp((own - slows) / (to - slows), 0, 1)
		return kind.Front
			* side(z)
			* (0.35 + 0.65 * smooth(from, from + GROWS, own))
			* (1 - (1 - TIRED) * late)
	end
	--- What lies there in the end.
	local function lies(x: number, z: number, own: number): number
		local much = STAYS + (1 - STAYS) * smooth(slows - 90, slows + 10, own)
		local last = 1 - smooth(to - 14, to, own)
		local heaps = 0.86
			+ 0.55 * math.noise(x / 19, z / 19, seed + 0.4)
			+ 0.25 * math.noise(x / 8, z / 8, seed)
		return kind.Lies
			* much
			* last
			* side(z)
			* math.clamp(heaps, 0.5, 1.12)
			* smooth(from - 4, from + 14, own)
	end
	local function since(x: number, z: number, t: number): number
		local own = x + aside(z)
		if own < from or math.abs(z) > wide then
			return -math.huge
		end
		return t - run.When(own)
	end

	return {
		Name = "Avalanche",
		Doing = "in an avalanche",
		Frame = CFrame.new(avalanche.Position) * CFrame.Angles(0, -avalanche.Heading, 0),
		Seed = avalanche.Seed,
		IsSnow = true,
		Gust = Timeline.GUST,
		Warn = Timeline.WARN,
		Ebb = ebb,
		Gone = gone,
		Over = gone + Timeline.DRIES,
		Begins = from,
		Ends = to,
		Long = 1.25 * kind.Front,
		Wide = wide,
		Crest = kind.Front,
		Grown = function(t)
			return smooth(Timeline.WARN - 0.2, Timeline.WARN + 1.2, t)
		end,
		Front = function(z, t)
			return run.At(t) - aside(z)
		end,
		Speed = run.Speed,
		Since = since,
		At = function(x, z)
			local tall = crest(x + aside(z), z)
			return { Height = tall / 0.7, Crest = tall, Seed = avalanche.Seed }
		end,
		Ground = ground,
		Level = function(x, z, ago, t)
			if ago < 0 then
				return -math.huge
			end
			local own = x + aside(z)
			local rest = lies(x, z, own)
			-- It thins out behind the front, and settles when all of it stops.
			local runs = kind.Flow * side(z) * (0.45 + 0.55 * math.exp(-ago / 5)) * smooth(-0.3, 0.6, ago)
			local settled = smooth(stops - SETTLES, stops + 0.3, t)
			local deep = math.max(runs, rest) + (rest - math.max(runs, rest)) * settled
			if t > ebb then
				-- What is thin is gone first.
				local left = math.clamp((t - ebb) / Timeline.DRAIN, 0, 1)
				deep = math.min(deep, kind.Lies * 1.15 * (1 - left)) - 1.5 * smooth(0.9, 1, left)
			end
			return ground(x, z) + deep
		end,
		Mark = function(x, z)
			return ground(x, z) + kind.Flow * side(z)
		end,
		Current = function(_, _, ago, t)
			return if ago < 0 then 0 else run.Speed(t) * (0.55 + 0.33 * math.exp(-ago / 3))
		end,
		Stream = function(_, _, ago, t)
			return if ago < 0 then 0 else math.min(run.Speed(t) * (0.55 + 0.33 * math.exp(-ago / 3)), 44)
		end,
		Rough = function(_, _, _, t)
			return 0.25 * math.clamp(run.Speed(t) / 20, 0, 1)
		end,
		Swells = FloodTimeline.swells(avalanche),
	}
end

return Timeline
