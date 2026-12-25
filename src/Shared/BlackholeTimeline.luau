--!strict
--[[
	What a black hole does when, for the server and every device. Everything follows from t, the seconds since it appeared, and
	how long it stays, so whoever joins late sees the same moment as everyone else.

	First there is only a speck, and the light around it bends. Then it feeds: it grows in gulps, what it tears apart begins
	to glow and becomes a disk, and it pulls ever harder. Real ones only shrink by giving off light, which takes longer than
	there has been a world, and the smaller they are the faster and hotter it gets, up to a flash at the very end. That end is
	what is seen here: it falls in, there is a moment of nothing, and then the flash.

	Lengths are in studs for a Scale of 1. Where there is little room it is smaller, and all of them with it.
]]

local Timeline = {
	--- The black in the middle, how high over the ground that is, and the edges of the disk in radii of the black.
	RADIUS = 11,
	HEIGHT = 46,
	INNER = 1.32,
	OUTER = 3.7,
	--- When it begins to grow, to pull, and when it is as large as it gets for now.
	WAKES = 1.3,
	PULLS = 2.6,
	GROWN = 5.4,
	--- Seconds that falling in takes, of nothing after it, and until the last dust is gone after the flash.
	COLLAPSE = 1.7,
	HUSH = 0.45,
	AFTER = 6,
	--- Seconds in which somebody who got to it is drawn out into a thread, and after which they are somewhere else.
	EATEN = 1.3,
	GONE = 1.9,
	--- Seconds in which it fades when somebody stops it.
	STOP = 1.4,
	--- Seconds that it can stay, and does unless somebody says otherwise.
	SECONDS = NumberRange.new(10, 60),
	USUAL = 20,
}

--- How large it is while it is only a speck, and how much larger it gets while it feeds.
local SPECK, FEEDS = 0.045, 0.14

--- From 0 to 1 between two values, without corners.
function Timeline.smooth(from: number, to: number, value: number): number
	local share = math.clamp((value - from) / (to - from), 0, 1)
	return share * share * (3 - 2 * share)
end
local smooth = Timeline.smooth

--- When one that stays for so many seconds falls in, when it flashes, and when nothing is left of it.
function Timeline.times(seconds: number): (number, number, number)
	local falls = Timeline.PULLS + seconds
	local flash = falls + Timeline.COLLAPSE + Timeline.HUSH
	return falls, flash, flash + Timeline.AFTER
end

--- How large the black is, where 1 is as large as when it is grown.
function Timeline.size(t: number, seconds: number): number
	local falls, flash = Timeline.times(seconds)
	if t <= 0 or t >= flash then
		return 0
	end
	local grown = smooth(Timeline.WAKES, Timeline.GROWN, t)
	-- In gulps, and a little too far at first.
	local gulps = 0.07 * math.sin(3 * 2 * math.pi * grown) * (1 - grown)
	local over = 0.1 * math.sin(math.pi * smooth(Timeline.GROWN - 1.2, Timeline.GROWN + 1, t))
	local size = SPECK * smooth(0, 0.5, t) + (1 - SPECK) * grown + gulps + over
	size += FEEDS * math.clamp((t - Timeline.GROWN) / math.max(falls - Timeline.GROWN, 1), 0, 1)
	-- Slowly at first and then all at once.
	local fallen = math.clamp((t - falls) / Timeline.COLLAPSE, 0, 1)
	size *= 1 - (1 - SPECK) * fallen ^ 2.6
	return size * (1 - smooth(flash - 0.12, flash, t))
end

--- How brightly the disk glows. Around 1 while it feeds, and more while it falls in.
function Timeline.glow(t: number, seconds: number): number
	local falls = Timeline.times(seconds)
	local fallen = math.clamp((t - falls) / Timeline.COLLAPSE, 0, 1)
	return smooth(Timeline.WAKES + 0.5, Timeline.GROWN + 0.8, t)
		* (1 + 0.9 * smooth(0, 0.8, fallen))
		* (1 - smooth(0.9, 1, fallen))
end

--- How hard it pulls, from 0 to 1.
function Timeline.pull(t: number, seconds: number): number
	local falls = Timeline.times(seconds)
	return smooth(Timeline.PULLS, Timeline.GROWN + 1.2, t)
		* (1 - smooth(falls + 0.6 * Timeline.COLLAPSE, falls + Timeline.COLLAPSE, t))
end

--- How far everything has turned around it, in seconds at its usual speed. It gets faster while it falls in.
function Timeline.turned(t: number, seconds: number): number
	local falls = Timeline.times(seconds)
	return t + 2.2 * math.clamp(t - falls, 0, Timeline.COLLAPSE) ^ 2
end

--- Where the middle of one is that opened over a place on the ground.
function Timeline.middle(position: Vector3, scale: number): Vector3
	return position + Vector3.new(0, Timeline.HEIGHT * scale, 0)
end

return Timeline
