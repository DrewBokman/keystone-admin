--!strict
--[[
	When what happens in an eclipse, for the server and every device. Everything is a function of t, in seconds since it
	began, and of how long the sun stays covered. Lengths are in radii of the sun.

	First the sun goes to where people can see it, if it isn't there. Then the moon moves over it, the last of the
	light shines through a valley of the moon as the diamond, and it is dark, with the corona around the black moon. Afterwards the
	same comes the other way round.
]]

local Timeline = {}

--- Seconds in which the sun gets to its place and back, in which the moon moves over it, and in which it leaves.
Timeline.INTRO, Timeline.COVERS, Timeline.LEAVES, Timeline.OUTRO = 5, 22, 18, 5
--- Seconds in which everything is back when somebody stops it.
Timeline.STOP = 4
--- For how long the sun can stay covered.
Timeline.SHORTEST, Timeline.LONGEST, Timeline.USUAL = 5, 120, 30
--- Radius of the moon.
Timeline.MOON = 1.05

--- How high the sun may be, as the Y of its direction: low enough to be seen without looking up much, and high enough to be over
--- houses.
local LOWEST, HIGHEST = 0.34, 0.8
--- Hours before and after noon at which it is about in the middle of that on every latitude.
local BESIDE_NOON = 3.25
--- How far the moon is off in the last moment in which something of the sun is seen.
local TOUCHES = Timeline.MOON - 1

local function smooth(from: number, to: number, x: number): number
	local share = math.clamp((x - from) / (to - from), 0, 1)
	return share * share * (3 - 2 * share)
end
Timeline.smooth = smooth

--- When the moon first touches the sun, when it covers it, when it doesn't any more, when it has left, and when everything is
--- as it was.
function Timeline.times(seconds: number): (number, number, number, number, number)
	local first = Timeline.INTRO
	local second = first + Timeline.COVERS
	local third = second + seconds
	local fourth = third + Timeline.LEAVES
	return first, second, third, fourth, fourth + Timeline.OUTRO
end

--- How far the sun is on its way to where people see it, from 0 to 1.
function Timeline.moved(seconds: number, t: number): number
	local _, _, _, fourth, over = Timeline.times(seconds)
	return smooth(0, Timeline.INTRO, t) * (1 - smooth(fourth, over, t))
end

--- How far the middle of the moon is from that of the sun. It is on the other side below 0.
function Timeline.offset(seconds: number, t: number): number
	local first, second, third, fourth = Timeline.times(seconds)
	local away = 1.02 + Timeline.MOON
	if t < second then
		return away + (TOUCHES - away) * math.clamp((t - first) / (second - first), 0, 1)
	elseif t <= third then
		return TOUCHES - 2 * TOUCHES * (t - second) / (third - second)
	end
	return -TOUCHES - (away - TOUCHES) * math.clamp((t - third) / (fourth - third), 0, 1)
end

--- The part of the sun that is covered when the moon is that far off.
function Timeline.covered(offset: number): number
	local d, r = math.abs(offset), Timeline.MOON
	if d >= 1 + r then
		return 0
	elseif d <= r - 1 then
		return 1
	end
	local a = math.acos((d * d + 1 - r * r) / (2 * d))
	local b = math.acos((d * d + r * r - 1) / (2 * d * r))
	return (a - math.sin(2 * a) / 2 + r * r * (b - math.sin(2 * b) / 2)) / math.pi
end

--- How dark the sky is, from 0 to 1. For long nobody notices anything, and the last of it falls like a curtain.
function Timeline.dark(seconds: number, t: number): number
	local _, second, third = Timeline.times(seconds)
	local covered = Timeline.covered(Timeline.offset(seconds, t))
	return 0.62 * smooth(0.45, 1, covered) ^ 1.5
		+ 0.38 * smooth(second - 1.2, second + 1.6, t) * (1 - smooth(third - 0.2, third + 2.2, t))
end

--- How much of the corona is seen, from 0 to 1.
function Timeline.corona(seconds: number, t: number): number
	local _, second, third = Timeline.times(seconds)
	return smooth(second - 1.4, second + 2.4, t) * (1 - smooth(third - 0.1, third + 1.6, t))
end

--- How bright the diamond is, from 0 to 1. It comes and goes too slowly to be a flash.
function Timeline.diamond(seconds: number, t: number): number
	local _, second, third = Timeline.times(seconds)
	return math.max(
		smooth(second - 2.6, second - 0.7, t) * (1 - smooth(second - 0.4, second + 0.5, t)),
		smooth(third - 0.25, third + 0.75, t) * (1 - smooth(third + 1.1, third + 3.4, t))
	)
end

--- The time of day at which it can be seen, given the one that it is and how high the sun is then, as the Y of
--- Lighting:GetSunDirection(): the same if that will do, or else one that does. So at night the sun comes up for it.
function Timeline.clock(now: number, height: number): number
	if height >= LOWEST and height <= HIGHEST then
		return now
	end
	return 12 + if now < 12 then -BESIDE_NOON else BESIDE_NOON
end

return Timeline
