--!strict
--!native
--[[
	How bots move that don't move like people: the undead of ;zombies and the soldiers of ;army. A look that has a Gait uses these
	instead of the animations of its avatar, on every level of detail and on both kinds of bodies. Sketches as in Walk, worked out once
	for all of them, so a thousand cost no more than others.

		Gaits.Pick(gait, "walk", id)   -- the name of what one does for that. Not everybody does it alike
		Gaits.Sketch(name)             -- what that is, or nil for what is the same as with people
		Gaits.Pace(gait)               -- how fast it goes when that looks right

	The undead limp: one leg steps, the other is dragged after it, their arms are stretched out and hang from the wrists, their head
	leans to a side. Gestures mean something else for these than for people, since there are no more of them on the way to devices:

		           undead                                soldier
		wave       sniffs the air                        swings a sword, over and over
		point      grabs, over and over                  the same from the side
		cheer      rises out of the ground, once         holds up the sword and cheers
		laugh      shudders                              staggers
		sit                                              sits there beaten
]]

local Walk = require(script.Parent.Walk)

type Stance = Walk.Stance
type Turned = Walk.Turned

--- Studs per second at which walking and running look right, and from which on one runs and walks again. Climbs is the least share of
--- its speed at which one that holds on to something goes on moving.
export type Pace = { Walk: number, Run: number, Runs: number, Walks: number, Climbs: number }

local PI2 = 2 * math.pi

local PACES: { [string]: Pace } = {
	undead = { Walk = 5, Run = 11, Runs = 8, Walks = 7, Climbs = 0.7 },
	soldier = { Walk = 6.4, Run = 12.8, Runs = 9, Walks = 8, Climbs = 0 },
}

--- The same with the left side on the right.
local function mirrored(stance: Stance): Stance
	local other: Stance = {}
	for joint, turned in stance do
		local name = if string.find(joint, "^Left")
			then (string.gsub(joint, "^Left", "Right"))
			else (string.gsub(joint, "^Right", "Left"))
		other[name] = {
			Pitch = turned.Pitch,
			Yaw = if turned.Yaw then -turned.Yaw else nil,
			Roll = if turned.Roll then -turned.Roll else nil,
			Lift = turned.Lift,
		}
	end
	return other
end

------------------------------------------------------------------------------------- the undead

--- What tells one from another: how high the arms are, how far the head leans to the lame side, how far the trunk leans forward, and
--- whether the left leg is lame or the right one.
type Kind = { Left: number, Right: number, Head: number, Lean: number, IsMirrored: boolean }
local KINDS: { Kind } = {
	{ Left = 1.5, Right = 1.3, Head = 0.34, Lean = 0.16, IsMirrored = false },
	{ Left = 1.25, Right = 1.6, Head = 0.22, Lean = 0.24, IsMirrored = true },
	{ Left = 1.65, Right = 1.5, Head = 0.42, Lean = 0.1, IsMirrored = true },
	{ Left = 1.05, Right = 1.45, Head = 0.28, Lean = 0.3, IsMirrored = false },
}

--- The arms and the head, which are the same in all that it does. Sway goes from -1 to 1, and Reach is how much of the arms is up.
local function reaches(kind: Kind, sway: number, late: number, reach: number): Stance
	return {
		Neck = { Pitch = kind.Lean * 0.6 + late * 0.06, Yaw = late * 0.1, Roll = -kind.Head + sway * 0.08 },
		LeftShoulder = {
			Pitch = kind.Left * reach + sway * 0.12,
			Yaw = -0.1 + late * 0.06,
			Roll = -0.05,
		},
		RightShoulder = {
			Pitch = kind.Right * reach - late * 0.14,
			Yaw = 0.12 + sway * 0.05,
			Roll = 0.05,
		},
		LeftElbow = { Pitch = 0.12 + late * 0.08 },
		RightElbow = { Pitch = 0.28 - sway * 0.1 },
		LeftWrist = { Pitch = -0.75 },
		RightWrist = { Pitch = -0.55 },
	}
end

--- Limps with the left leg behind. Step is how far the good leg swings, and Drag how far the lame one does.
local function limps(kind: Kind, share: number, step: number, drag: number, knee: number, hop: number): Stance
	-- The good leg is quick, and the trunk falls onto it while the other one comes after.
	local turn = share * PI2
	local swing, comes = math.sin(turn + 0.35 * math.sin(turn)), math.cos(turn)
	local late = math.sin(turn - 0.9)
	local lean = kind.Lean
	local stance = reaches(kind, swing, late, 1)
	stance.Root = {
		Pitch = -lean - late * 0.05,
		Yaw = swing * 0.1,
		Roll = -0.07 - late * 0.09,
		Lift = -0.12 - 0.16 * math.max(late, 0) - 2 * (1 - math.cos(step * swing)) * 0.7 + hop * math.abs(
			comes
		),
	}
	stance.Waist = { Pitch = -0.05, Yaw = -swing * 0.16, Roll = late * 0.12 }
	stance.RightHip = { Pitch = step * swing + lean + 0.06, Roll = 0.06 + late * 0.08 }
	stance.RightKnee = { Pitch = -0.18 - knee * math.max(comes, 0) }
	stance.RightAnkle = { Pitch = 0.1 }
	stance.LeftHip = { Pitch = -drag * swing + lean - 0.14, Yaw = 0.3, Roll = -0.1 + late * 0.08 }
	stance.LeftKnee = { Pitch = -0.1 - knee * 0.2 * math.max(-comes, 0) }
	stance.LeftAnkle = { Pitch = -0.35, Yaw = 0.2 }
	return stance
end

--- Stands there and sways, one shoulder lower than the other.
local function sways(kind: Kind, share: number, reach: number): Stance
	local turn = share * PI2
	local sway, late = math.sin(turn), math.sin(turn * 2 + 1)
	local stance = reaches(kind, sway, late * 0.5, reach)
	stance.Root = { Pitch = -kind.Lean * 0.7, Roll = -0.05 + sway * 0.05, Lift = -0.08 }
	stance.Waist = { Pitch = -0.06 + late * 0.02, Yaw = sway * 0.09, Roll = -sway * 0.07 }
	stance.LeftHip = { Pitch = kind.Lean * 0.7 - 0.12, Yaw = 0.3, Roll = -0.06 - sway * 0.05 }
	stance.RightHip = { Pitch = kind.Lean * 0.7 + 0.14, Roll = 0.05 - sway * 0.05 }
	stance.LeftKnee = { Pitch = -0.08 }
	stance.RightKnee = { Pitch = -0.24 }
	stance.RightAnkle = { Pitch = 0.1 }
	return stance
end

--- From 0 to 1 between two moments, slowly at both ends.
local function between(share: number, from: number, to: number): number
	local part = math.clamp((share - from) / (to - from), 0, 1)
	return part * part * (3 - 2 * part)
end

--- Comes out of the ground: the arms first, which feel around, then the head and the trunk, and at last the legs.
local function rises(kind: Kind, share: number): Stance
	local arms, trunk, legs = between(share, 0, 0.25), between(share, 0.2, 0.7), between(share, 0.6, 1)
	local feels = math.sin(share * PI2 * 3) * (1 - trunk)
	local stance = sways(kind, 0, 1)
	stance.Root = {
		Pitch = -kind.Lean * 0.7 - 0.35 * trunk * (1 - legs),
		Roll = math.sin(share * PI2 * 2) * 0.12 * (1 - legs),
		-- Only hands at first. The last bit is a heave with one leg.
		Lift = -7.4 + 2 * arms + 3.6 * trunk + 1.72 * legs,
	}
	stance.LeftShoulder = { Pitch = 2.95 - (2.95 - kind.Left) * trunk + feels * 0.25, Roll = -0.12 }
	stance.RightShoulder = { Pitch = 2.95 - (2.95 - kind.Right) * trunk - feels * 0.25, Roll = 0.12 }
	stance.LeftElbow = { Pitch = 0.3 + feels * 0.3 }
	stance.RightElbow = { Pitch = 0.3 - feels * 0.3 }
	stance.RightHip = { Pitch = 0.2 + 0.9 * between(share, 0.5, 0.75) * (1 - legs), Roll = 0.05 }
	stance.RightKnee = { Pitch = -0.24 - 1.1 * between(share, 0.5, 0.75) * (1 - legs) }
	return stance
end

--- Lifts its nose and turns it to both sides.
local function sniffs(kind: Kind, share: number): Stance
	local up = math.clamp(math.min(share, 1 - share) * 6, 0, 1)
	local stance = sways(kind, share, 1 - 0.55 * up)
	local quick = math.max(math.sin(share * PI2 * 7), 0) * 0.07
	stance.Neck = {
		Pitch = (0.32 + quick) * up,
		Yaw = math.sin(share * PI2) * 0.75 * up,
		Roll = -kind.Head * (1 - 0.6 * up),
	}
	stance.Waist = { Pitch = 0.04 * up, Yaw = math.sin(share * PI2) * 0.2 * up }
	return stance
end

--- Throws itself forward and grabs with both hands, one after the other.
local function grabs(kind: Kind, share: number): Stance
	local turn = share * PI2
	local first, second = math.sin(turn), math.sin(turn - 1.6)
	local stance = sways(kind, 0, 1)
	stance.Root = { Pitch = -0.24 - first * 0.12, Roll = second * 0.06, Lift = -0.14 }
	stance.Waist = { Pitch = -0.1, Yaw = first * 0.24 }
	stance.Neck = { Pitch = 0.3 + second * 0.1, Yaw = -first * 0.16, Roll = -kind.Head }
	stance.LeftShoulder = { Pitch = 1.7 + first * 0.5, Yaw = -0.16 }
	stance.RightShoulder = { Pitch = 1.7 + second * 0.5, Yaw = 0.16 }
	stance.LeftElbow = { Pitch = 0.3 - first * 0.28 }
	stance.RightElbow = { Pitch = 0.3 - second * 0.28 }
	stance.LeftHip = { Pitch = -0.1, Yaw = 0.3 }
	stance.RightHip = { Pitch = 0.55 }
	stance.RightKnee = { Pitch = -0.5 }
	return stance
end

--- A jerk runs through it, with the head back.
local function shudders(kind: Kind, share: number): Stance
	local up = math.clamp(math.min(share, 1 - share) * 5, 0, 1)
	local jerk = math.sin(share * PI2 * 6) * up
	local stance = sways(kind, share, 1)
	stance.Neck = { Pitch = 0.4 * up, Yaw = jerk * 0.2, Roll = -kind.Head + jerk * 0.22 }
	stance.Waist = { Pitch = 0.1 * up, Yaw = jerk * 0.14, Roll = jerk * 0.08 }
	return stance
end

--- Climbs over others with hands and feet that find no hold for long.
local function scrambles(kind: Kind, share: number): Stance
	local turn = share * PI2
	local first, second = math.sin(turn), math.sin(turn + 2.4)
	return {
		Root = { Pitch = -0.2, Roll = first * 0.14 },
		Waist = { Yaw = second * 0.2 },
		Neck = { Pitch = 0.4, Yaw = first * 0.2, Roll = -kind.Head },
		LeftShoulder = { Pitch = 2.3 + first * 0.6, Roll = -0.1 },
		RightShoulder = { Pitch = 2.3 + second * 0.6, Roll = 0.1 },
		LeftElbow = { Pitch = 0.5 - first * 0.4 },
		RightElbow = { Pitch = 0.5 - second * 0.4 },
		LeftHip = { Pitch = 0.6 + second * 0.5 },
		RightHip = { Pitch = 0.6 + first * 0.5 },
		LeftKnee = { Pitch = -1 - second * 0.5 },
		RightKnee = { Pitch = -1 - first * 0.5 },
	}
end

------------------------------------------------------------------------------------- soldiers

--- The arm that holds a sword. Older bodies have no elbow, so most of it is in the shoulder.
local function stands(share: number, more: Stance?): Stance
	local breath = math.sin(share * PI2)
	local stance: Stance = {
		Waist = { Pitch = breath * 0.012 },
		Neck = { Pitch = 0.05 },
		LeftShoulder = { Pitch = 0.04 + breath * 0.02, Roll = -0.1 },
		RightShoulder = { Pitch = 0.95 + breath * 0.02, Roll = 0.02 },
		LeftElbow = { Pitch = 0.14 },
		RightElbow = { Pitch = 0.5 },
		LeftHip = { Roll = -0.06 },
		RightHip = { Roll = 0.06 },
	}
	for name, turned in more or {} do
		stance[name] = turned
	end
	return stance
end

--- Marches or storms ahead with the sword up.
local function storms(
	share: number,
	leg: number,
	knee: number,
	lean: number,
	hop: number,
	sword: number
): Stance
	local turn = share * PI2
	local swing, comes = math.sin(turn), math.cos(turn)
	return {
		Root = {
			Pitch = -lean,
			Yaw = swing * 0.08,
			Lift = -2 * (1 - math.cos(leg * swing)) + hop * math.abs(comes),
		},
		Waist = { Yaw = -swing * 0.14 },
		Neck = { Pitch = lean * 0.9, Yaw = swing * 0.08 },
		LeftHip = { Pitch = leg * swing + lean },
		RightHip = { Pitch = -leg * swing + lean },
		LeftKnee = { Pitch = -0.12 - knee * math.max(comes, 0) },
		RightKnee = { Pitch = -0.12 - knee * math.max(-comes, 0) },
		LeftShoulder = { Pitch = -leg * 0.9 * swing + lean, Roll = -0.1 },
		RightShoulder = { Pitch = sword + math.sin(turn * 2) * 0.12, Roll = 0.12 },
		LeftElbow = { Pitch = knee * 0.7 },
		RightElbow = { Pitch = 0.35 },
	}
end

--- Strikes down, from over the head or from the side, and takes the sword back.
local function strikes(share: number, isFromSide: boolean): Stance
	-- Back slowly, down fast.
	local back = between(share, 0.35, 0.95)
	local up = if share < 0.35 then 1 - between(share, 0.02, 0.26) else back
	local forward = 1 - up
	local side = if isFromSide then 1 else 0.3
	return {
		Root = {
			Pitch = -0.06 - 0.2 * forward,
			Yaw = (forward - 0.5) * 0.3 * side,
			Lift = -0.12 - 0.1 * forward,
		},
		Waist = { Pitch = -0.08 * forward, Yaw = (forward - 0.5) * 0.7 * side },
		Neck = { Pitch = 0.12, Yaw = (0.5 - forward) * 0.6 * side },
		LeftShoulder = { Pitch = 0.5 - 0.5 * forward, Roll = -0.3 },
		RightShoulder = {
			Pitch = if isFromSide then 1.75 - 0.5 * forward else 2.75 - 2 * forward,
			Yaw = if isFromSide then -0.9 + 1.7 * forward else 0,
			Roll = 0.08,
		},
		LeftElbow = { Pitch = 0.7 },
		RightElbow = { Pitch = 0.75 * up },
		LeftHip = { Pitch = 0.5 * forward + 0.15 },
		RightHip = { Pitch = -0.3 },
		LeftKnee = { Pitch = -0.5 * forward - 0.15 },
		RightKnee = { Pitch = -0.2 },
	}
end

local function cheers(share: number): Stance
	local beat = math.sin(share * PI2 * 2)
	return stands(share, {
		Root = { Lift = math.abs(beat) * 0.55 - 0.05 },
		LeftShoulder = { Pitch = 2.5 - beat * 0.3, Roll = -0.3 },
		RightShoulder = { Pitch = 2.85 + beat * 0.2, Roll = 0.12 },
		LeftElbow = { Pitch = 0.3 },
		RightElbow = { Pitch = 0.1 },
		LeftKnee = { Pitch = -0.3 * (1 - math.abs(beat)) },
		RightKnee = { Pitch = -0.3 * (1 - math.abs(beat)) },
	})
end

--- Sits on the ground with its head down. The root of one that sits is as high as if there were a seat, see Lift.
local function sitsBeaten(share: number): Stance
	local breath = math.sin(share * PI2)
	return {
		Root = { Pitch = -0.1, Lift = -2 },
		Waist = { Pitch = -0.3 + breath * 0.03 },
		Neck = { Pitch = -0.55 + breath * 0.04, Yaw = breath * 0.1 },
		LeftShoulder = { Pitch = 0.7, Roll = -0.05 },
		RightShoulder = { Pitch = 0.45, Roll = 0.35 },
		LeftElbow = { Pitch = 0.4 },
		RightElbow = { Pitch = 0.1 },
		LeftHip = { Pitch = 1.6, Roll = -0.15 },
		RightHip = { Pitch = 1.5, Roll = 0.15 },
		LeftKnee = { Pitch = -0.35 },
		RightKnee = { Pitch = -0.15 },
	}
end

----------------------------------------------------------------------------------------- all of it

local acts: { [string]: Walk.Act } = {}
--- By gait and by what it is for, the names of the ways to do it.
local names: { [string]: { [string]: { string } } } = { undead = {}, soldier = {} }

local function add(
	gait: string,
	name: string,
	seconds: number,
	isLooped: boolean,
	at: (share: number) -> Stance
)
	local own = names[gait][name] or {}
	names[gait][name] = own
	local full = `{gait} {name} {#own + 1}`
	table.insert(own, full)
	acts[full] = { Seconds = seconds, IsLooped = isLooped, At = at }
end

for index, kind in KINDS do
	local function undead(
		name: string,
		seconds: number,
		isLooped: boolean,
		at: (kind: Kind, share: number) -> Stance
	)
		-- Not all are equally fast, or a crowd looks like one machine.
		add("undead", name, seconds * (0.9 + index * 0.05), isLooped, function(share)
			local stance = at(kind, share)
			return if kind.IsMirrored then mirrored(stance) else stance
		end)
	end
	undead("idle", 3.6, true, function(one, share)
		return sways(one, share, 0.78)
	end)
	undead("walk", 1.15, true, function(one, share)
		return limps(one, share, 0.5, 0.24, 0.6, 0)
	end)
	undead("run", 0.66, true, function(one, share)
		return limps(one, share, 0.8, 0.5, 1.1, 0.16)
	end)
	undead("climb", 0.8, true, scrambles)
	undead("wave", 2.6, false, sniffs)
	undead("point", 0.7, true, grabs)
	undead("cheer", 2.3, false, rises)
	undead("laugh", 1.2, false, shudders)
end

add("soldier", "idle", 3.4, true, function(share)
	return stands(share)
end)
add("soldier", "walk", 1, true, function(share)
	return storms(share, 0.45, 0.7, 0.03, 0, 1)
end)
add("soldier", "run", 0.62, true, function(share)
	return storms(share, 0.85, 1.2, 0.2, 0.2, 2.3)
end)
add("soldier", "run", 0.66, true, function(share)
	return storms(share, 0.8, 1.2, 0.26, 0.15, 1.5)
end)
add("soldier", "wave", 0.8, true, function(share)
	return strikes(share, false)
end)
add("soldier", "wave", 0.9, true, function(share)
	return strikes(share, true)
end)
add("soldier", "point", 0.75, true, function(share)
	return strikes(share, true)
end)
add("soldier", "point", 0.85, true, function(share)
	return strikes(share, false)
end)
add("soldier", "cheer", 1.1, true, cheers)
add("soldier", "laugh", 0.6, false, function(share)
	local up = math.sin(share * math.pi)
	return stands(share, {
		Root = { Pitch = 0.25 * up, Lift = -0.1 * up },
		Neck = { Pitch = 0.3 * up },
		LeftShoulder = { Pitch = 0.9 * up, Roll = -0.5 * up },
		RightHip = { Pitch = -0.4 * up },
	})
end)
add("soldier", "sit", 3, true, sitsBeaten)

local Gaits = {
	--- Seconds that it takes one to come out of the ground, for every kind.
	RISES = 2.3 * (0.9 + #KINDS * 0.05),
}

local made: { [string]: Walk.Sketch } = {}

--- The name of what a bot with some id does for something. What isn't there is the same as with people.
function Gaits.Pick(gait: string, name: string, id: number): string
	local own = names[gait]
	local ways = own and own[name]
	return if ways then ways[id % #ways + 1] else name
end

--- What that is, or nil when nobody here does it.
function Gaits.Sketch(name: string): Walk.Sketch?
	local act = acts[name]
	if not act then
		return nil
	end
	local sketch = made[name] or Walk.Draw(act)
	made[name] = sketch
	return sketch
end

function Gaits.Pace(gait: string): Pace?
	return PACES[gait]
end

return Gaits
