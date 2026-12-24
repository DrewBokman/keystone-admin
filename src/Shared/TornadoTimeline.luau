--!strict
--[[
	How a tornado moves and changes over time, for the server and every device. Everything is a function of t, in
	seconds since the sky begins to darken, of its kind and of a seed. So whoever joins in the middle sees that
	moment, and people are held where the funnel is seen.

	Heights are given as v, from 0 on the ground to 1 in the cloud. Lengths are in studs.

	The five kinds are as different as real ones can be: a rope, a cone, a wide pipe, several funnels around each
	other, and a wedge. In nature the shape doesn't tell the strength. Here it does, so that people see it coming.
]]

local Timeline = {}

export type Kind = {
	--- What people type, and a few words about it.
	Name: string,
	Words: string,
	--- Radius of the funnel on the ground and in the cloud, and how it widens: 1 is a cone, more a trumpet.
	Foot: number,
	Top: number,
	Widen: number,
	--- From the ground to the cloud.
	Height: number,
	--- How wide it is when it comes down, as a part of what it becomes, and seconds after touching down until it is that.
	Young: number,
	Grow: number,
	--- Seconds at full strength.
	Strong: number,
	--- Radians per second at which it turns, and studs per second at which it travels.
	Spin: number,
	Speed: number,
	--- How far the top is ahead of the foot, and how far it bends, as parts of the height.
	Tilt: number,
	Bend: number,
	--- Smaller funnels that circle in it.
	Inner: number,
	--- Radius and height of the dust around the foot.
	Dust: number,
	DustHeight: number,
	--- Radius of the cloud that hangs down over it.
	Wall: number,
	--- How dark it gets, 0 to 1.
	Gloom: number,
}

--- By strength, 1 to 5.
Timeline.KINDS = {
	{
		Name = "e1",
		Words = "weak, a thin rope",
		Foot = 2.4,
		Top = 8,
		Widen = 2.2,
		Height = 150,
		Young = 0.4,
		Grow = 4,
		Strong = 16,
		Spin = 4.5,
		Speed = 9,
		Tilt = 0.26,
		Bend = 0.11,
		Inner = 0,
		Dust = 12,
		DustHeight = 9,
		Wall = 60,
		Gloom = 0.45,
	},
	{
		Name = "e2",
		Words = "strong, a cone",
		Foot = 5,
		Top = 34,
		Widen = 1.25,
		Height = 150,
		Young = 0.4,
		Grow = 4,
		Strong = 22,
		Spin = 3,
		Speed = 10,
		Tilt = 0.16,
		Bend = 0.05,
		Inner = 0,
		Dust = 26,
		DustHeight = 18,
		Wall = 90,
		Gloom = 0.6,
	},
	{
		Name = "e3",
		Words = "severe, a wide pipe",
		Foot = 23,
		Top = 30,
		Widen = 1.6,
		Height = 160,
		Young = 0.4,
		Grow = 4,
		Strong = 30,
		Spin = 2.2,
		Speed = 11,
		Tilt = 0.1,
		Bend = 0.05,
		Inner = 0,
		Dust = 50,
		DustHeight = 32,
		Wall = 110,
		Gloom = 0.75,
	},
	{
		Name = "e4",
		Words = "devastating, several funnels",
		Foot = 34,
		Top = 52,
		Widen = 1.3,
		Height = 160,
		Young = 0.4,
		Grow = 4,
		Strong = 38,
		Spin = 1.5,
		Speed = 12,
		Tilt = 0.07,
		Bend = 0.03,
		Inner = 4,
		Dust = 80,
		DustHeight = 42,
		Wall = 150,
		Gloom = 0.88,
	},
	{
		Name = "e5",
		Words = "incredible, a huge wedge",
		Foot = 90,
		Top = 118,
		Widen = 1.6,
		Height = 116,
		Young = 0.2,
		Grow = 10,
		Strong = 46,
		Spin = 0.85,
		Speed = 10,
		Tilt = 0.03,
		Bend = 0.02,
		Inner = 0,
		Dust = 150,
		DustHeight = 48,
		Wall = 210,
		Gloom = 1,
	},
} :: { Kind }

--- When the funnel begins to come down and when it is all the way down, and the seconds that it takes to get thin
--- and lift, and the sky to clear.
Timeline.DROP = 4
Timeline.TOUCH = 9
Timeline.ROPE = 9
Timeline.CLEAR = 5

--- Rises from 0 to 1 between two places, gently at both ends.
local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- When it begins to get thin, when it has left the ground, and when nothing is left.
function Timeline.times(kind: Kind): (number, number, number)
	local thin = Timeline.TOUCH + kind.Strong
	return thin, thin + Timeline.ROPE, thin + Timeline.ROPE + Timeline.CLEAR
end

--- How far it has become a rope at the end, 0 to 1.
function Timeline.roped(kind: Kind, t: number): number
	local thin, lift = Timeline.times(kind)
	return smooth(thin, lift - 1, t)
end

--- How strong the wind on the ground is, 0 to 1. It starts before the funnel can be seen all the way down.
function Timeline.power(kind: Kind, t: number): number
	local thin, lift = Timeline.times(kind)
	return smooth(Timeline.TOUCH - 2, Timeline.TOUCH + 3, t) * (1 - smooth(thin + 2, lift, t))
end

--- How dark the sky is and how much of the cloud is there, 0 to 1.
function Timeline.cover(kind: Kind, t: number): number
	local _, lift, over = Timeline.times(kind)
	return smooth(0, 6, t) * (1 - smooth(lift - 1, over, t))
end

--- Height of the lower end of the funnel. Below 0 it is all there, and at 1 there is none.
function Timeline.tip(kind: Kind, t: number): number
	local thin, lift = Timeline.times(kind)
	local down = smooth(Timeline.DROP, Timeline.TOUCH + 0.6, t)
	local up = smooth(thin + 0.6 * (lift - thin), lift + 1.5, t)
	return 1 - 1.45 * down + 1.45 * up
end

--- How wide it is by now, as a part of what it becomes. What it does to people reaches as far.
function Timeline.grown(kind: Kind, t: number): number
	return kind.Young + (1 - kind.Young) * smooth(Timeline.DROP, Timeline.TOUCH + kind.Grow, t)
end

--- Its radius at a height.
function Timeline.radius(kind: Kind, seed: number, v: number, t: number): number
	v = math.clamp(v, 0, 1.1)
	local radius = kind.Foot + (kind.Top - kind.Foot) * v ^ kind.Widen
	-- It opens into the cloud.
	radius += 0.55 * kind.Top * smooth(0.8, 1.02, v) ^ 2
	local thin = 0.22 * radius + 1.2
	radius += (thin - radius) * Timeline.roped(kind, t) * (0.92 - 0.35 * v)
	-- Young ones are slim. Later it breathes slowly.
	radius *= Timeline.grown(kind, t)
	radius *= 1 + 0.16 * math.noise(seed, t * 0.21, v * 1.7)
	-- The lower end is pointed.
	return radius * math.sqrt(math.clamp((v - Timeline.tip(kind, t)) / 0.35, 0, 1))
end

--- How solid the main funnel is at a height, 0 to 1. One with smaller ones in it gets thin above the ground, so
--- that they are seen.
function Timeline.solid(kind: Kind, v: number): number
	return if kind.Inner > 0 then smooth(0.12, 0.46, v) else 1
end

--- How many points its way needs, and the seconds between them. The first is for DROP, the last for when it lifts.
function Timeline.steps(kind: Kind): (number, number)
	local _, lift = Timeline.times(kind)
	local count = math.ceil((lift - Timeline.DROP) / 6) + 1
	return count, (lift - Timeline.DROP) / (count - 1)
end

--- Its foot at a moment: a smooth curve through the points of its way, of which there are at least two.
function Timeline.foot(points: { Vector3 }, kind: Kind, t: number): Vector3
	local _, lift = Timeline.times(kind)
	local count = #points
	local place = math.clamp((t - Timeline.DROP) / (lift - Timeline.DROP), 0, 1) * (count - 1)
	local index = math.min(math.floor(place), count - 2)
	local u = place - index
	local a, b = points[index + 1], points[index + 2]
	local before, after = points[index] or a * 2 - b, points[index + 3] or b * 2 - a
	local speed = b - before
	local bend = 2 * before - 5 * a + 4 * b - after
	local rest = 3 * a - before - 3 * b + after
	return a + 0.5 * u * (speed + bend * u + rest * u * u)
end

--- The middle of the funnel at a height, from its foot. The way is level and of length 1.
function Timeline.axis(kind: Kind, seed: number, way: Vector3, v: number, t: number): Vector3
	v = math.clamp(v, -0.05, 1.1)
	local roped = Timeline.roped(kind, t)
	local lean = (kind.Tilt + (0.42 - 0.25 * kind.Tilt) * roped) * kind.Height
	-- Bends wander up and down along it, and never reach the ends.
	local bend = (kind.Bend + 0.1 * roped) * kind.Height * math.sin(math.pi * math.clamp(v, 0, 1)) ^ 0.8
	local place = v * (1.1 + 1.2 * roped) - t * 0.16
	return way * lean * v * v * (3 - 2 * v)
		+ Vector3.new(
			bend * 2.2 * math.noise(seed, place, 3.3),
			v * kind.Height,
			bend * 2.2 * math.noise(seed, place, 8.7)
		)
end

return Timeline
