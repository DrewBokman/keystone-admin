--!strict
--[[
	What a flood does when, for the server and every device. Everything follows from t, the seconds since it began, and a
	few numbers that the server chose, so whoever joins late sees the same moment as everyone else.

	The order is that of a dam that broke, or of a tsunami on land. First there is only a rumble far away. Then a wall of
	brown water, foam and wreckage comes across the map, no faster than a car, and doesn't stop. Behind it the water goes on
	rising in surges and runs hard, for much longer than the wave took. When it is as high as it gets it is almost calm, and
	things drift in it. In the end it runs back to where it came from, slowly, then fast, and leaves mud.

	Places are told in the frame of the flood: x is how far along the way of the wave, z to its right, and y over the ground.
]]

local Surge = require(script.Parent.Surge)

export type Flood = {
	--- A place on the ground in the middle, and the way that the wave takes, as an angle around Y.
	Position: Vector3,
	Heading: number,
	--- Studs over the ground that the water gets to, and seconds for which it stays there.
	Height: number,
	Seconds: number,
	--- Studs before the middle at which the wave begins. It is felt to be over as far behind it.
	Reach: number,
	Seed: number,
	--- Studs that its wave is high, if that doesn't follow from the height.
	Crest: number?,
}

local Timeline = {}

--- Seconds until the wave sets off, and studs per second at which it comes, at least and at most.
Timeline.WARN = 6
local SPEED = NumberRange.new(56, 120)
--- Seconds in which it crosses everything, unless it would be faster or slower than that.
local CROSSES = 17
--- Part of the height that comes with the wave, and the highest that a wave can be.
local FIRST, HIGHEST = 0.7, 26
--- Seconds after the wave in which the water rises to its height, and how many surges that takes.
local RISE, SURGES = 12, 3
--- Seconds in which it runs off, and in which the mud that is left dries.
local DRAIN, DRIES = 15, 9
Timeline.DRAIN, Timeline.DRIES = DRAIN, DRIES
--- Seconds in which it is gone when somebody stops it.
Timeline.STOP = 1.5
--- Studs per second of the current: right behind the wave, when the water is high, and back when it runs off.
local RUSH, DRIFT, BACK = 30, 3.5, 11
Timeline.BACK = BACK
--- How much faster than that people are pulled back while the last of it runs off.
local PULL = 7
--- Seconds in which the rush dies down.
local CALMS = 5.5
--- What pulls the waves down, in studs per second squared. Less than gravity, so they are slow and look large.
local GRAVITY = 30

export type Swell = Surge.Swell

local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- The frame of a flood: its X axis is the way of the wave.
function Timeline.frame(flood: Flood): CFrame
	return CFrame.new(flood.Position) * CFrame.Angles(0, -flood.Heading, 0)
end

--- Studs per second at which the wave comes.
function Timeline.speed(flood: Flood): number
	return math.clamp(2 * flood.Reach / CROSSES, SPEED.Min, SPEED.Max)
end

--- Studs that the wave is high. The front of something else says that itself.
function Timeline.crest(flood: { Height: number, Crest: number? }): number
	return flood.Crest or math.min(FIRST * flood.Height, HIGHEST)
end

--- 0 to 1: how much of the wave has come out of the ground at its beginning.
function Timeline.grown(t: number): number
	return smooth(Timeline.WARN - 0.3, Timeline.WARN + 1.6, t)
end

--- Studs from the foot of the wave to its top.
function Timeline.long(flood: Flood): number
	return 1.25 * Timeline.crest(flood) + 5
end

--- Seconds at which the water is as high as it gets everywhere, at which it begins to run off, at which it is gone, and at
--- which nothing is left of it.
function Timeline.times(flood: Flood): (number, number, number, number)
	local high = Timeline.WARN + 2 * flood.Reach / Timeline.speed(flood) + RISE
	local ebb = high + flood.Seconds
	return high, ebb, ebb + DRAIN, ebb + DRAIN + DRIES
end

--- How far ahead of the rest the wave is at a place to the side of the middle. No wave is a straight line.
function Timeline.wobble(flood: Flood, z: number, t: number): number
	return 26 * math.noise(z / 95, flood.Seed * 0.37 + 0.5) + 6 * math.noise(z / 38, 0.22 * t, flood.Seed)
end

--- Where the wave is, along its way.
function Timeline.front(flood: Flood, z: number, t: number): number
	return -flood.Reach + Timeline.speed(flood) * (t - Timeline.WARN) + Timeline.wobble(flood, z, t)
end

--- Seconds since the wave came through a place, below 0 before it does. Behind where it began the water comes up from the
--- ground when it sets off.
function Timeline.since(flood: Flood, x: number, z: number, t: number): number
	return math.min((Timeline.front(flood, z, t) - x) / Timeline.speed(flood), t - Timeline.WARN)
end

--- Studs over the ground of calm water at a place that the wave came through so many seconds ago. It is below the ground in
--- the end.
function Timeline.level(flood: Flood, since: number, t: number): number
	local crest = Timeline.crest(flood)
	local up = math.clamp((since - 0.8) / RISE, 0, 1)
	-- Surges: faster, slower and faster again.
	local risen = up - 0.7 * math.sin(up * SURGES * 2 * math.pi) / (SURGES * 2 * math.pi)
	local level = crest + (flood.Height - crest) * risen
	local _, ebb = Timeline.times(flood)
	if t > ebb then
		local gone = math.clamp((t - ebb) / DRAIN, 0, 1)
		-- It hesitates, falls, and the last of it takes its time.
		level = (level + 1.5) * (1 - smooth(0, 1, gone ^ 0.85)) - 1.5
	end
	return level
end

--- Studs per second at which the water runs at such a place, along the way of the wave. Below 0 it runs back.
function Timeline.current(flood: Flood, since: number, t: number): number
	if since < 0 then
		return 0
	end
	local _, ebb, gone = Timeline.times(flood)
	local forward = DRIFT + (RUSH - DRIFT) * math.exp(-since / CALMS)
	return forward * (1 - smooth(ebb, ebb + 2, t))
		- BACK * smooth(ebb + 1, ebb + 5, t) * (1 - smooth(gone - 3, gone, t))
end

--- Studs per second at which the water takes people along, the same way as the current. It is the current, but the last of the
--- water pulls harder: it is shallow then, and all of it has to go.
function Timeline.stream(flood: Flood, since: number, t: number): number
	local _, ebb, gone = Timeline.times(flood)
	local pull = if since < 0 then 0 else smooth(ebb + 5, gone - 5, t) * (1 - smooth(gone - 3, gone - 1, t))
	return Timeline.current(flood, since, t) - PULL * pull
end

--- How rough the water is, 1 when it is calm.
function Timeline.rough(flood: Flood, since: number, t: number): number
	local _, ebb, gone = Timeline.times(flood)
	return (1 + 1.7 * math.exp(-math.max(since, 0) / 6)) * (1 - 0.75 * smooth(ebb + 0.4 * DRAIN, gone, t))
end

--- The waves of a flood, from long and high to short and low. Each goes its own way.
function Timeline.swells(flood: { Seed: number }): { Swell }
	local random = Random.new(flood.Seed + 11)
	local swells: { Swell } = {}
	for index, kind in
		{
			{ Long = 104, Tall = 0.62, Aside = 0.15 },
			{ Long = 61, Tall = 0.36, Aside = -0.12 },
			{ Long = 37, Tall = 0.16, Aside = 0.14 },
			{ Long = 21, Tall = 0.09, Aside = -0.9 },
		}
	do
		local angle = kind.Aside + random:NextNumber(-0.03, 0.03)
		local length = kind.Long * random:NextNumber(0.92, 1.08)
		local k = 2 * math.pi / length
		swells[index] = {
			X = k * math.cos(angle),
			Z = k * math.sin(angle),
			Beat = math.sqrt(GRAVITY * k),
			Tall = kind.Tall,
			Shift = random:NextNumber(0, 2 * math.pi),
		}
	end
	return swells
end

--- Studs that waves lift the water at a place, and how much it slopes there, for water that is as rough as 1. Only the first
--- so many swells count, since short ones can't be seen from afar.
function Timeline.wave(
	swells: { Swell },
	x: number,
	z: number,
	t: number,
	count: number
): (number, number, number)
	local y, dx, dz = 0, 0, 0
	for index = 1, count do
		local swell = swells[index]
		local phase = swell.X * x + swell.Z * z - swell.Beat * t + swell.Shift
		local up, along = swell.Tall * math.sin(phase), swell.Tall * math.cos(phase)
		y += up
		dx += along * swell.X
		dz += along * swell.Z
	end
	return y, dx, dz
end

--- The same flood as what everything that rolls over the map can tell, see Shared/Surge.
function Timeline.surge(flood: Flood): Surge.Surge
	local speed = Timeline.speed(flood)
	local _, ebb, gone, over = Timeline.times(flood)
	return {
		Name = "Flood",
		Doing = "in a flood",
		Frame = Timeline.frame(flood),
		Seed = flood.Seed,
		IsSnow = false,
		Gust = 0,
		Warn = Timeline.WARN,
		Ebb = ebb,
		Gone = gone,
		Over = over,
		Begins = -flood.Reach,
		Ends = flood.Reach,
		Long = Timeline.long(flood),
		Wide = nil,
		Crest = Timeline.crest(flood),
		Grown = Timeline.grown,
		Front = function(z, t)
			return Timeline.front(flood, z, t)
		end,
		Speed = function()
			return speed
		end,
		Since = function(x, z, t)
			return Timeline.since(flood, x, z, t)
		end,
		At = function()
			return flood :: any
		end,
		Ground = nil,
		Level = function(_, _, since, t)
			return Timeline.level(flood, since, t)
		end,
		Mark = function()
			return flood.Height
		end,
		Current = function(_, _, since, t)
			return Timeline.current(flood, since, t)
		end,
		Stream = function(_, _, since, t)
			return Timeline.stream(flood, since, t)
		end,
		Rough = function(_, _, since, t)
			return Timeline.rough(flood, since, t)
		end,
		Swells = Timeline.swells(flood),
	}
end

return Timeline
