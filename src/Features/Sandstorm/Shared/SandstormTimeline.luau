--!strict
--[[
	Where a sandstorm is and how thick, for the server and every device. Everything is a function of t, in seconds since it
	was called, and of what the server chose:

		Heading     where to the wind blows, level and one stud long
		Place       a place that it gets to after Timeline.ARRIVES seconds
		Seconds     for how long it is as thick as it gets
		Strength    1 to 3

	A wall of dust comes from the horizon. Behind it the air is thick, with gusts, everywhere, until it clears.
]]

local Timeline = {}

export type Kind = {
	--- What people type, and a few words about it.
	Name: string,
	Words: string,
	--- Studs that one can see in it.
	Sight: number,
	--- Studs per second that somebody who walks against it is slowed down by.
	Push: number,
	--- How high the wall is, in studs.
	Height: number,
	--- How dark it gets in it, from 0 to 1.
	Gloom: number,
	--- Seconds from one lightning in it to the next, or nil without any.
	Lightning: NumberRange?,
}
export type Storm = { Heading: Vector3, Place: Vector3, Seconds: number, Strength: number, Seed: number }

--- By strength.
Timeline.KINDS = {
	{
		Name = "light",
		Words = "thin dust, sight for 150 studs",
		Sight = 150,
		Push = 4,
		Height = 300,
		Gloom = 0.15,
	},
	{
		Name = "strong",
		Words = "a wall as high as a mountain, sight for 85 studs",
		Sight = 85,
		Push = 6.5,
		Height = 430,
		Gloom = 0.4,
		Lightning = NumberRange.new(9, 16),
	},
	{
		Name = "extreme",
		Words = "dark, with lightning, sight for 50 studs",
		Sight = 50,
		Push = 9,
		Height = 560,
		Gloom = 0.68,
		Lightning = NumberRange.new(4, 8),
	},
} :: { Kind }

--- How fast the wall comes, in studs per second, from how far away, and after how many seconds it is there.
Timeline.SPEED, Timeline.FROM = 88, 1500
Timeline.ARRIVES = Timeline.FROM / Timeline.SPEED
--- Seconds until it is as thick as it gets, and in which it clears.
Timeline.THICKENS, Timeline.CLEARS = 3.5, 16
--- Seconds in which it clears when somebody stops it.
Timeline.STOP = 6
Timeline.SHORTEST, Timeline.LONGEST, Timeline.USUAL = 15, 300, 60

--- Studs from the place along the wind up to which it comes earlier and later. On larger maps it would be late.
local MOST_ASIDE = 700
--- Seconds that a gust lasts, about, and the part of it that is left between two.
local GUST, LULL = 5.5, 0.45

local function smooth(from: number, to: number, x: number): number
	local share = math.clamp((x - from) / (to - from), 0, 1)
	return share * share * (3 - 2 * share)
end
Timeline.smooth = smooth

--- When it begins to clear, and when nothing of it is left.
function Timeline.times(seconds: number): (number, number)
	local clears = Timeline.ARRIVES + seconds
	return clears, clears + Timeline.CLEARS
end

--- Studs that the wall is still away from somewhere. Below 0 it is past.
function Timeline.distance(storm: Storm, place: Vector3, t: number): number
	local along = (place - storm.Place):Dot(storm.Heading)
	return math.clamp(along, -MOST_ASIDE, MOST_ASIDE) + Timeline.FROM - Timeline.SPEED * t
end

--- How thick the dust is at a place, from 0 to 1, without gusts.
function Timeline.density(storm: Storm, place: Vector3, t: number): number
	local since = -Timeline.distance(storm, place, t) / Timeline.SPEED
	local clears = Timeline.times(storm.Seconds)
	return smooth(-0.6, Timeline.THICKENS, since) * (1 - smooth(clears, clears + Timeline.CLEARS, t))
end

--- How hard it blows just now, from 0.45 to 1. The same everywhere, so people feel it together.
function Timeline.gust(seed: number, t: number): number
	local wave = math.noise(seed % 977 + 0.5, t / GUST) + 0.5 * math.noise(seed % 977 + 40.5, 2.3 * t / GUST)
	return LULL + (1 - LULL) * math.clamp(0.5 + 1.1 * wave, 0, 1)
end

return Timeline
