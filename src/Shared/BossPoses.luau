--!strict
--[[
	What the giant of ;boss does with its body in everything it does, as poses at moments, see BossBody. Times are seconds at the usual
	pace. What counts for people is in BossTimeline: the moments of these have to be those of the marks there.
]]

local BossBody = require(script.Parent.BossBody)

type Pose = BossBody.Pose
--- A moment, the pose then, and whether it gets there with a blow instead of softly.
type Key = { At: number, Pose: Pose, IsBlow: boolean }
type Clip = { Key }

local Poses = {}

--- How it stands: heavy, with its feet apart, looking down at people.
local STAND = {
	Low = 0.06,
	Bend = 7,
	Nod = 16,
	LeftOut = 17,
	RightOut = 17,
	LeftUp = 6,
	RightUp = 6,
	LeftIn = 18,
	RightIn = 18,
	LeftElbow = 24,
	RightElbow = 24,
	LeftSpread = 0.12,
	RightSpread = 0.12,
}

local function pose(given: { [string]: number }): Pose
	local full: { [string]: number } = table.clone(STAND)
	for field, value in given do
		full[field] = value
	end
	return BossBody.Pose(full)
end

local function clip(list: { any }): Clip
	local keys: Clip = {}
	for _, entry in list do
		table.insert(keys, { At = entry[1], Pose = pose(entry[2]), IsBlow = entry[3] == "blow" })
	end
	return keys
end

--- Both arms raised beside the head, with fists that come together.
local HIGH = {
	LeftUp = 172,
	RightUp = 172,
	LeftOut = 12,
	RightOut = 12,
	LeftIn = 30,
	RightIn = 30,
	LeftElbow = 34,
	RightElbow = 34,
}
--- The chest out, arms wide, and its face right at the people below.
local ROAR = {
	Low = 0.14,
	Lean = 10,
	Bend = -14,
	Nod = 14,
	LeftOut = 62,
	RightOut = 62,
	LeftUp = -18,
	RightUp = -18,
	LeftIn = -30,
	RightIn = -30,
	LeftElbow = 62,
	RightElbow = 62,
	LeftSpread = 0.26,
	RightSpread = 0.26,
}
--- On one fist, with its face at the people in front of it.
local LOOKING = {
	Low = 0.6,
	Ahead = 0.05,
	Lean = 46,
	Bend = 28,
	Nod = -44,
	Twist = -14,
	LeftOut = 60,
	LeftUp = -26,
	LeftElbow = 22,
	RightUp = 80,
	RightOut = 8,
	RightElbow = 16,
	LeftFront = 0.42,
	RightFront = -0.42,
	RightToes = 36,
	LeftSpread = 0.2,
	RightSpread = 0.2,
}
local COILED = {
	Low = 0.3,
	Lean = 22,
	Bend = 26,
	Nod = 30,
	LeftOut = 26,
	RightOut = 26,
	LeftUp = 30,
	RightUp = 30,
	LeftIn = 50,
	RightIn = 50,
	LeftElbow = 95,
	RightElbow = 95,
	LeftSpread = 0.22,
	RightSpread = 0.22,
}

local function with(base: { [string]: number }, more: { [string]: number }): { [string]: number }
	local new = table.clone(base)
	for field, value in more do
		new[field] = value
	end
	return new
end

local CLIPS: { [string]: Clip } = {
	--- Falls with its arms and legs apart, lands on one fist, and stands up slowly.
	drop = clip({
		{
			0,
			{
				Lean = 16,
				Nod = 34,
				LeftOut = 105,
				RightOut = 105,
				LeftUp = 10,
				RightUp = 10,
				LeftElbow = 40,
				RightElbow = 40,
				LeftLift = 0.35,
				LeftFront = 0.2,
				RightLift = 0.1,
				RightFront = -0.25,
				LeftToes = 30,
				RightToes = 40,
			},
		},
		{
			2.85,
			{
				Lean = 8,
				Nod = 30,
				LeftOut = 95,
				RightOut = 60,
				RightUp = 60,
				LeftElbow = 40,
				RightElbow = 70,
				LeftLift = 0.12,
				LeftFront = 0.25,
				RightFront = -0.15,
				LeftToes = 30,
				RightToes = 30,
			},
		},
		{
			3.05,
			{
				Low = 0.62,
				Ahead = 0.05,
				Lean = 48,
				Bend = 30,
				Nod = 6,
				Twist = -14,
				LeftOut = 74,
				LeftUp = -34,
				LeftElbow = 18,
				RightUp = 82,
				RightOut = 8,
				RightElbow = 14,
				LeftFront = 0.42,
				RightFront = -0.42,
				RightToes = 36,
				LeftSpread = 0.2,
				RightSpread = 0.2,
			},
			"blow",
		},
		{
			3.6,
			LOOKING,
			"blow",
		},
		{ 4.2, LOOKING },
		-- Its eyes light up and look at everybody before it gets up.
		{ 4.9, with(COILED, { Low = 0.24, Nod = -30, LeftFront = 0.12, RightFront = -0.1 }) },
		{ 5.3, with(COILED, { Low = 0.26, Nod = -8, LeftFront = 0.08, RightFront = -0.06 }) },
		{ 5.65, ROAR, "blow" },
		{ 7.3, ROAR },
		{ 8.2, {} },
	}),
	--- Pushes itself out of the ground.
	climb = clip({
		{ 0, with(HIGH, { Nod = -20, LeftElbow = 10, RightElbow = 10 }) },
		{ 1.5, with(HIGH, { Nod = -20, LeftElbow = 20, RightElbow = 20 }) },
		{
			2.6,
			{
				Lean = 20,
				Bend = 18,
				Nod = -8,
				LeftOut = 78,
				RightOut = 78,
				LeftElbow = 10,
				RightElbow = 10,
				LeftUp = 30,
				RightUp = 30,
			},
		},
		{ 3.6, with(COILED, { Nod = -24 }) },
		{ 4.9, with(COILED, { Low = 0.24, Nod = -30 }) },
		{ 5.3, with(COILED, { Low = 0.26, Nod = -8 }) },
		{ 5.65, ROAR, "blow" },
		{ 7.3, ROAR },
		{ 8.2, {} },
	}),
	idle = clip({ { 0, {} } }),
	leap = clip({
		{ 0, {} },
		{
			0.75,
			with(COILED, {
				Low = 0.42,
				LeftOut = 40,
				RightOut = 40,
				LeftUp = -50,
				RightUp = -50,
				LeftElbow = 30,
				RightElbow = 30,
			}),
		},
		{
			1,
			{
				Low = -0.02,
				Lean = 14,
				Bend = -6,
				LeftUp = 150,
				RightUp = 150,
				LeftOut = 30,
				RightOut = 30,
				LeftToes = 40,
				RightToes = 40,
				LeftFront = -0.2,
				RightFront = -0.2,
			},
			"blow",
		},
		{
			1.55,
			with(HIGH, {
				Lean = 10,
				Bend = -10,
				Nod = 34,
				LeftLift = 0.4,
				RightLift = 0.3,
				LeftFront = 0.25,
				RightFront = 0.05,
			}),
		},
		{
			1.95,
			with(HIGH, {
				Lean = 14,
				Bend = 6,
				Nod = 34,
				LeftLift = 0.05,
				RightLift = 0.05,
				LeftFront = 0.2,
				RightFront = 0.12,
			}),
		},
		{
			2.1,
			{
				Low = 0.52,
				Lean = 44,
				Bend = 28,
				Nod = 0,
				LeftUp = 78,
				RightUp = 78,
				LeftOut = 22,
				RightOut = 22,
				LeftElbow = 12,
				RightElbow = 12,
				LeftSpread = 0.3,
				RightSpread = 0.3,
			},
			"blow",
		},
		{
			2.6,
			{
				Low = 0.46,
				Lean = 40,
				Bend = 24,
				Nod = 4,
				LeftUp = 70,
				RightUp = 70,
				LeftSpread = 0.3,
				RightSpread = 0.3,
			},
		},
		{ 3.3, {} },
	}),
	--- One knee up to the chest, and down.
	stomp = clip({
		{ 0, {} },
		{
			0.95,
			{
				Low = 0.03,
				Lean = -10,
				Tip = -7,
				Bend = 12,
				Side = -6,
				Nod = 26,
				LeftOut = 58,
				RightOut = 66,
				LeftElbow = 34,
				RightElbow = 34,
				RightLift = 0.82,
				RightFront = 0.42,
				RightToes = -10,
				LeftSpread = 0.04,
			},
		},
		{
			1.12,
			{
				Low = 0.02,
				Lean = -12,
				Tip = -8,
				Bend = 10,
				Side = -6,
				Nod = 28,
				LeftOut = 64,
				RightOut = 74,
				LeftElbow = 30,
				RightElbow = 30,
				RightLift = 0.9,
				RightFront = 0.46,
				RightToes = -14,
				LeftSpread = 0.04,
			},
		},
		{
			1.3,
			{
				Low = 0.26,
				Ahead = 0.16,
				Lean = 16,
				Bend = 18,
				Nod = 22,
				LeftOut = 40,
				RightOut = 40,
				LeftUp = -30,
				RightUp = -30,
				LeftElbow = 16,
				RightElbow = 16,
				RightFront = 0.46,
				LeftFront = -0.12,
				RightSpread = 0.18,
			},
			"blow",
		},
		{
			1.75,
			{
				Low = 0.22,
				Ahead = 0.14,
				Lean = 14,
				Bend = 16,
				Nod = 20,
				RightFront = 0.46,
				LeftFront = -0.12,
			},
		},
		{ 2.4, {} },
	}),
	--- Bows down and mows with one arm. This is the right one, from its right to its left. See Poses.At for the other.
	sweep = clip({
		{ 0, {} },
		{
			1,
			{
				Low = 0.4,
				Lean = 34,
				Turn = -22,
				Bend = 26,
				Twist = -52,
				Nod = -18,
				Look = 52,
				RightUp = 46,
				RightOut = 86,
				RightIn = 0,
				RightElbow = 6,
				LeftUp = 40,
				LeftOut = 10,
				LeftElbow = 70,
				LeftSpread = 0.34,
				RightSpread = 0.34,
				LeftFront = 0.16,
				RightFront = -0.16,
			},
		},
		{
			1.15,
			{
				Low = 0.42,
				Lean = 36,
				Turn = -24,
				Bend = 28,
				Twist = -58,
				Nod = -18,
				Look = 56,
				RightUp = 44,
				RightOut = 88,
				RightElbow = 4,
				LeftUp = 40,
				LeftOut = 10,
				LeftElbow = 70,
				LeftSpread = 0.34,
				RightSpread = 0.34,
				LeftFront = 0.16,
				RightFront = -0.16,
			},
		},
		{
			1.42,
			{
				Low = 0.46,
				Lean = 44,
				Turn = 0,
				Bend = 30,
				Twist = 0,
				Nod = -16,
				RightUp = 74,
				RightOut = 34,
				RightElbow = 4,
				LeftUp = -10,
				LeftOut = 50,
				LeftElbow = 40,
				LeftSpread = 0.34,
				RightSpread = 0.34,
				LeftFront = 0.1,
				RightFront = -0.1,
			},
		},
		{
			1.65,
			{
				Low = 0.4,
				Lean = 36,
				Turn = 26,
				Bend = 26,
				Twist = 56,
				Nod = -10,
				Look = -40,
				RightUp = 84,
				RightOut = -6,
				RightElbow = 8,
				LeftUp = -40,
				LeftOut = 56,
				LeftElbow = 40,
				LeftSpread = 0.34,
				RightSpread = 0.34,
				RightFront = 0.08,
			},
		},
		{
			1.95,
			{
				Low = 0.34,
				Lean = 30,
				Turn = 26,
				Bend = 20,
				Twist = 58,
				Nod = -6,
				Look = -40,
				RightUp = 80,
				RightOut = -10,
				RightElbow = 20,
				LeftUp = -36,
				LeftOut = 48,
				LeftSpread = 0.34,
				RightSpread = 0.34,
			},
		},
		{ 2.7, {} },
	}),
	slam = clip({
		{ 0, {} },
		{
			0.95,
			with(
				HIGH,
				{ Low = 0.02, Lean = -12, Bend = -22, Nod = 28, LeftFront = 0.18, RightFront = -0.14 }
			),
		},
		{
			1.15,
			with(HIGH, { Low = 0, Lean = -14, Bend = -26, Nod = 30, LeftFront = 0.18, RightFront = -0.14 }),
		},
		{
			1.35,
			{
				Low = 0.5,
				Ahead = 0.1,
				Lean = 52,
				Bend = 34,
				Nod = -16,
				LeftUp = 74,
				RightUp = 74,
				LeftOut = 4,
				RightOut = 4,
				LeftIn = 30,
				RightIn = 30,
				LeftElbow = 8,
				RightElbow = 8,
				LeftFront = 0.28,
				RightFront = -0.2,
				RightToes = 16,
				LeftSpread = 0.26,
				RightSpread = 0.26,
			},
			"blow",
		},
		{
			2,
			{
				Low = 0.47,
				Ahead = 0.1,
				Lean = 48,
				Bend = 32,
				Nod = -18,
				LeftUp = 72,
				RightUp = 72,
				LeftOut = 6,
				RightOut = 6,
				LeftElbow = 12,
				RightElbow = 12,
				LeftFront = 0.28,
				RightFront = -0.2,
				RightToes = 16,
				LeftSpread = 0.26,
				RightSpread = 0.26,
			},
		},
		{ 2.8, {} },
	}),
	--- Tears a rock out of the ground, holds it over its head and throws.
	throw = clip({
		{ 0, {} },
		{
			0.6,
			{
				Low = 0.5,
				Lean = 50,
				Bend = 32,
				Nod = 14,
				LeftUp = 68,
				RightUp = 68,
				LeftOut = 24,
				RightOut = 24,
				LeftIn = 34,
				RightIn = 34,
				LeftElbow = 18,
				RightElbow = 18,
				LeftSpread = 0.3,
				RightSpread = 0.3,
			},
		},
		{
			0.85,
			{
				Low = 0.5,
				Lean = 48,
				Bend = 30,
				Nod = 10,
				LeftUp = 70,
				RightUp = 70,
				LeftOut = 20,
				RightOut = 20,
				LeftIn = 34,
				RightIn = 34,
				LeftElbow = 26,
				RightElbow = 26,
				LeftSpread = 0.3,
				RightSpread = 0.3,
			},
		},
		{
			1.45,
			with(HIGH, { Low = 0.08, Lean = -10, Bend = -20, Nod = 20, LeftFront = 0.2, RightFront = -0.2 }),
		},
		{
			1.7,
			with(HIGH, { Low = 0.08, Lean = -14, Bend = -26, Nod = 24, LeftFront = 0.2, RightFront = -0.2 }),
		},
		{
			1.88,
			{
				Low = 0.16,
				Ahead = 0.14,
				Lean = 26,
				Bend = 30,
				Nod = -10,
				LeftUp = 96,
				RightUp = 96,
				LeftOut = 8,
				RightOut = 8,
				LeftElbow = 6,
				RightElbow = 6,
				LeftFront = 0.3,
				RightFront = -0.2,
				RightToes = 20,
			},
			"blow",
		},
		{
			2.3,
			{
				Low = 0.14,
				Ahead = 0.12,
				Lean = 22,
				Bend = 26,
				Nod = -6,
				LeftUp = 60,
				RightUp = 60,
				LeftFront = 0.3,
			},
		},
		{ 3, {} },
	}),
	--- Scrapes the ground with a foot, head down. Then it runs, see Poses.Walk.
	charge = clip({
		{ 0, {} },
		{
			0.5,
			with(
				COILED,
				{ Low = 0.24, Nod = 2, RightFront = -0.42, RightLift = 0.12, RightToes = 30, LeftFront = 0.2 }
			),
		},
		{ 0.75, with(COILED, { Low = 0.28, Nod = 0, RightFront = 0.12, RightLift = 0.05, LeftFront = 0.2 }) },
		{
			1.05,
			with(COILED, {
				Low = 0.28,
				Nod = -2,
				RightFront = -0.42,
				RightLift = 0.02,
				RightToes = 26,
				LeftFront = 0.2,
			}),
		},
		{
			1.4,
			with(
				COILED,
				{ Low = 0.36, Lean = 34, Nod = -8, RightFront = -0.42, RightToes = 30, LeftFront = 0.24 }
			),
		},
	}),
	--- What it skids to a stop with.
	halt = clip({
		{
			0,
			{
				Low = 0.3,
				Lean = -20,
				Bend = 12,
				Nod = 14,
				LeftOut = 60,
				RightOut = 60,
				LeftUp = 40,
				RightUp = 40,
				LeftFront = 0.5,
				RightFront = 0.2,
				LeftToes = -20,
				LeftSpread = 0.24,
				RightSpread = 0.24,
			},
		},
		{
			0.5,
			{
				Low = 0.24,
				Lean = -8,
				Bend = 14,
				LeftFront = 0.4,
				RightFront = 0.1,
				LeftOut = 44,
				RightOut = 44,
			},
		},
		{ 1.1, {} },
	}),
	--- Leans back while its eyes load, and then looks along the beam.
	beam = clip({
		{ 0, {} },
		{
			1.05,
			with(ROAR, { Bend = -18, Nod = -26, LeftOut = 34, RightOut = 34, LeftUp = -24, RightUp = -24 }),
		},
		{
			1.4,
			with(ROAR, { Bend = -20, Nod = -28, LeftOut = 38, RightOut = 38, LeftUp = -28, RightUp = -28 }),
		},
		{
			1.6,
			{
				Low = 0.16,
				Lean = 8,
				Bend = 16,
				Nod = 0,
				LeftOut = 34,
				RightOut = 34,
				LeftUp = -34,
				RightUp = -34,
				LeftElbow = 42,
				RightElbow = 42,
				LeftSpread = 0.24,
				RightSpread = 0.24,
				LeftFront = 0.14,
				RightFront = -0.14,
			},
			"blow",
		},
	}),
	roar = clip({
		{ 0, {} },
		{ 0.55, COILED },
		{ 0.9, ROAR, "blow" },
		{ 2.5, ROAR },
		{ 3.2, {} },
	}),
	--- Reaches down as if it pulled something out of the ground, and pulls.
	call = clip({
		{ 0, {} },
		{
			0.7,
			{
				Low = 0.3,
				Lean = 30,
				Bend = 22,
				Nod = 0,
				LeftUp = 44,
				RightUp = 44,
				LeftOut = 42,
				RightOut = 42,
				LeftIn = 90,
				RightIn = 90,
				LeftElbow = 20,
				RightElbow = 20,
				LeftSpread = 0.26,
				RightSpread = 0.26,
			},
		},
		{
			1.7,
			{
				Low = 0.02,
				Lean = -8,
				Bend = -14,
				Nod = -18,
				LeftUp = 128,
				RightUp = 128,
				LeftOut = 46,
				RightOut = 46,
				LeftIn = 90,
				RightIn = 90,
				LeftElbow = 44,
				RightElbow = 44,
				LeftSpread = 0.26,
				RightSpread = 0.26,
			},
		},
		{ 2.3, with(ROAR, { LeftUp = 120, RightUp = 120, LeftOut = 50, RightOut = 50 }) },
		{ 3.1, {} },
	}),
	--- Down on one knee with a hand on the ground.
	stagger = clip({
		{ 0, {} },
		{
			0.35,
			{
				Low = 0.1,
				Lean = -16,
				Bend = -24,
				Twist = 24,
				Nod = -20,
				LeftOut = 80,
				RightOut = 66,
				LeftUp = 20,
				RightUp = 60,
				RightFront = -0.3,
			},
			"blow",
		},
		{
			1,
			{
				Low = 0.6,
				Lean = 34,
				Bend = 30,
				Nod = 34,
				LeftUp = 58,
				LeftOut = 10,
				LeftElbow = 20,
				RightUp = 72,
				RightOut = 12,
				RightElbow = 10,
				LeftFront = 0.4,
				RightFront = -0.42,
				RightToes = 48,
			},
		},
		{
			4.6,
			{
				Low = 0.62,
				Lean = 36,
				Bend = 32,
				Nod = 38,
				LeftUp = 56,
				LeftOut = 10,
				LeftElbow = 24,
				RightUp = 72,
				RightOut = 12,
				RightElbow = 14,
				LeftFront = 0.4,
				RightFront = -0.42,
				RightToes = 48,
			},
		},
		{ 5.5, {} },
	}),
	--- Reels, sinks to its knees, looks up at the sky, and falls on its face. See BossTimeline.Frame.
	fall = clip({
		{ 0, {} },
		{
			0.5,
			{
				Low = 0.12,
				Lean = -18,
				Bend = -26,
				Twist = -20,
				Nod = -24,
				LeftOut = 84,
				RightOut = 70,
				LeftUp = 50,
				RightUp = 20,
				LeftFront = -0.34,
			},
			"blow",
		},
		{
			1.5,
			{
				Low = 0.3,
				Lean = 24,
				Bend = 28,
				Twist = 12,
				Nod = 30,
				LeftUp = 50,
				RightUp = 60,
				LeftIn = 60,
				RightIn = 60,
				LeftElbow = 90,
				RightElbow = 90,
				RightFront = 0.2,
				LeftFront = -0.2,
			},
		},
		{
			2.5,
			{
				Low = 0.5,
				Ahead = 0.1,
				Lean = -4,
				Bend = -20,
				Nod = -40,
				LeftOut = 40,
				RightOut = 40,
				LeftUp = -10,
				RightUp = -10,
				LeftElbow = 16,
				RightElbow = 16,
				LeftFront = -0.36,
				RightFront = -0.36,
				LeftToes = 50,
				RightToes = 50,
			},
		},
		{
			3.4,
			{
				Low = 0.5,
				Ahead = 0.1,
				Lean = -6,
				Bend = -24,
				Nod = -46,
				LeftOut = 70,
				RightOut = 70,
				LeftUp = -10,
				RightUp = -10,
				LeftElbow = 10,
				RightElbow = 10,
				LeftFront = -0.36,
				RightFront = -0.36,
				LeftToes = 50,
				RightToes = 50,
			},
		},
		{
			4.4,
			{
				Low = 0.08,
				Lean = 4,
				Bend = 6,
				Nod = -10,
				LeftOut = 80,
				RightOut = 80,
				LeftUp = 60,
				RightUp = 60,
				LeftElbow = 40,
				RightElbow = 40,
				LeftToes = 50,
				RightToes = 50,
			},
			"blow",
		},
	}),
	--- Shows who has won, and is gone with a jump.
	leave = clip({
		{ 0, {} },
		{ 0.5, with(ROAR, { Nod = -30, LeftIn = 60, RightIn = 60 }) },
		{ 1.7, with(ROAR, { Nod = -24, LeftIn = 60, RightIn = 60 }) },
		{
			2.4,
			with(COILED, {
				Low = 0.46,
				LeftUp = -50,
				RightUp = -50,
				LeftOut = 40,
				RightOut = 40,
				LeftElbow = 30,
				RightElbow = 30,
			}),
		},
		{
			2.65,
			with(HIGH, {
				Low = -0.02,
				Bend = -8,
				Nod = -30,
				LeftElbow = 6,
				RightElbow = 6,
				LeftToes = 44,
				RightToes = 44,
			}),
			"blow",
		},
	}),
}

--- Which clip, which part of it trembles, how often and by how many degrees: roars and what hurts.
local SHAKES: { [string]: { From: number, To: number, Beats: number, Degrees: number } } = {
	drop = { From = 5.65, To = 7.4, Beats = 9, Degrees = 2.6 },
	climb = { From = 5.65, To = 7.4, Beats = 9, Degrees = 2.6 },
	roar = { From = 0.9, To = 2.6, Beats = 9, Degrees = 2.6 },
	call = { From = 0.9, To = 2.3, Beats = 7, Degrees = 1.6 },
	beam = { From = 0.6, To = 1.5, Beats = 12, Degrees = 1.4 },
	stagger = { From = 0.35, To = 4.4, Beats = 1.1, Degrees = 1.6 },
	fall = { From = 1.4, To = 3.4, Beats = 8, Degrees = 2 },
	leave = { From = 0.5, To = 1.8, Beats = 5, Degrees = 5 },
}
--- Breaths per second.
local BREATHS = 0.32

local function smooth(share: number): number
	return share * share * (3 - 2 * share)
end

--- What both sides of a body swap when it does the same with its other arm.
local MIRRORED: { { string } } = {}
for _, field in BossBody.FIELDS do
	if string.sub(field, 1, 4) == "Left" then
		table.insert(MIRRORED, { field, "Right" .. string.sub(field, 5) })
	end
end
local TURNED = { "Turn", "Tip", "Twist", "Side", "Look", "Cock" }

local function mirror(now: Pose)
	local fields = now :: any
	for _, pair in MIRRORED do
		fields[pair[1]], fields[pair[2]] = fields[pair[2]], fields[pair[1]]
	end
	for _, field in TURNED do
		fields[field] = -fields[field]
	end
end

--- How it holds itself so many seconds after it began something, into a pose. T is at the usual pace, and clock any time that goes on.
function Poses.At(name: string, t: number, clock: number, isMirrored: boolean, into: Pose)
	local keys = CLIPS[name] or CLIPS.idle
	local index = 1
	while keys[index + 1] and keys[index + 1].At <= t do
		index += 1
	end
	local from, to = keys[index], keys[index + 1]
	if to then
		local share = math.clamp((t - from.At) / (to.At - from.At), 0, 1)
		BossBody.Mix(from.Pose, to.Pose, if to.IsBlow then share * share else smooth(share), into)
	else
		BossBody.Mix(from.Pose, from.Pose, 0, into)
	end
	local shake = SHAKES[name]
	if shake and t > shake.From and t < shake.To then
		local much = math.min((t - shake.From) / 0.15, (shake.To - t) / 0.3, 1) * shake.Degrees
		local wave = 2 * math.pi * shake.Beats * t
		into.Nod += math.sin(wave) * much
		into.Bend += math.sin(wave + 1) * much * 0.4
		into.LeftOut += math.sin(wave + 2) * much
		into.RightOut += math.sin(wave + 2.6) * much
	end
	local breath = math.sin(2 * math.pi * BREATHS * clock)
	into.Bend += breath * 1.6
	into.LeftOut += breath * 1.8
	into.RightOut += breath * 1.8
	into.Nod -= breath * 1.2
	if isMirrored then
		mirror(into)
	end
end

--[[
	Walking or running, into a pose. Steps is how many it has made, stride how far one goes, as a part of the length of a leg, and run is
	how much of a run it is, from 0 to 1. The foot on the ground goes back exactly as fast as the body goes on.
]]
function Poses.Walk(steps: number, stride: number, run: number, into: Pose)
	BossBody.Mix(CLIPS.idle[1].Pose, CLIPS.idle[1].Pose, 0, into)
	local fields = into :: any
	for side, name in { "Left", "Right" } do
		-- Two steps are one round: the first half of it on the ground.
		local phase = ((steps + side) % 2) / 2
		local front, lift, toes
		if phase < 0.5 then
			front, lift = stride * (0.5 - phase * 2), 0
			toes = math.max(phase * 2 - 0.6, 0) * 50
		else
			local share = phase * 2 - 1
			front = stride * (smooth(share) - 0.5)
			lift = math.sin(math.pi * share) * (0.16 + 0.24 * run)
			toes = 34 * (1 - share) - 14 * share
		end
		fields[name .. "Front"], fields[name .. "Lift"], fields[name .. "Toes"] = front, lift, toes
		fields[name .. "Spread"] = 0.08
		-- An arm swings against the leg of its side.
		local swing = math.cos(2 * math.pi * phase)
		fields[name .. "Up"] = 8 - swing * (30 + 26 * run)
		fields[name .. "Elbow"] = 30 + 46 * run - swing * 12
		fields[name .. "Out"] = 15
	end
	local sway = math.cos(math.pi * steps)
	into.Low = 0.09 + 0.07 * run + 0.035 * math.cos(2 * math.pi * steps)
	into.Lean = 5 + 19 * run
	into.Turn, into.Twist = -7 * sway, 13 * sway
	into.Tip, into.Side = 3 * math.sin(math.pi * steps), -3 * math.sin(math.pi * steps)
	into.Bend = 9 + 8 * run
	into.Nod = 12 - 14 * run + 2 * math.cos(2 * math.pi * steps)
end

return Poses
