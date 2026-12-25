--!strict
--!native
--[[
	How the limbs of a figure move. Full ones play the animations of their avatar instead. Knows nothing about instances.

	Legs and arms swing with the way that it goes, so its feet don't slide. All else is a pose that it eases into.
]]

local Client = script.Parent.Parent.Parent
local Wire = require(Client.Parent.Shared.HordeWire)

--- Where the limbs of one are, in radians: forward and up is more than 0, and Out is to the side. Tilt is how far the body
--- leans to the front, Sway to the side, and Lift how many studs it is up.
export type Limbs = {
	LeftArm: number,
	RightArm: number,
	LeftOut: number,
	RightOut: number,
	LeftLeg: number,
	RightLeg: number,
	Tilt: number,
	Sway: number,
	Lift: number,
	--- Where in a step it is, how far that swings, and how much of the pose below is there.
	Phase: number,
	Swing: number,
}

local Walk = {}

local POSE = Wire.Pose
local PI2 = 2 * math.pi
--- Studs of two steps, the speed at which limbs swing all the way, and how far that is.
local STRIDE, FULL_SPEED, SWING = 5.6, 14, 0.8
--- How fast one pose turns into another one, as the share of what is left in a second.
local BLEND = 11
--- Seconds that a gesture takes.
local GESTURE = 2.4
--- Studs that it goes up and down while it walks.
local BOUNCE = 0.12
--- Radians in a second of its dances.
local BEAT = 7

function Walk.new(id: number): Limbs
	return {
		LeftArm = 0,
		RightArm = 0,
		LeftOut = 0,
		RightOut = 0,
		LeftLeg = 0,
		RightLeg = 0,
		Tilt = 0,
		Sway = 0,
		Lift = 0,
		-- Not all of them in step.
		Phase = id * 2.4 % PI2,
		Swing = 0,
	}
end

--- Moves them on. Speed is in studs per second, scale that of the body, and poseFor the seconds since the pose began.
--- With isAtOnce it is in its pose right away.
function Walk.Step(
	limbs: Limbs,
	pose: number,
	poseFor: number,
	speed: number,
	scale: number,
	now: number,
	delta: number,
	isAtOnce: boolean
)
	local pace = speed / scale
	local leftArm, rightArm, leftOut, rightOut, leftLeg, rightLeg, tilt, sway, lift =
		0, 0, 0.05, 0.05, 0, 0, 0, 0, 0
	local swing = 0
	limbs.Phase = (limbs.Phase + pace * delta / STRIDE * PI2) % PI2
	if pose == POSE.Sits then
		leftLeg, rightLeg, leftArm, rightArm = math.pi / 2, math.pi / 2, 0.5, 0.5
	elseif pose == POSE.Jumps then
		leftArm, rightArm, leftLeg, rightLeg = 2.6, 2.6, 0.5, -0.25
	elseif pose == POSE.Falls then
		leftArm, rightArm, leftOut, rightOut, leftLeg, rightLeg = 2.3, 2.3, 0.4, 0.4, 0.3, -0.2
	elseif pose == POSE.Climbs then
		local reach = math.sin(limbs.Phase) * 0.5
		leftArm, rightArm, leftLeg, rightLeg = 2.6 + reach, 2.6 - reach, 0.5 - reach, 0.5 + reach
	elseif pose == POSE.Thrown then
		-- It flails.
		local wild = now * 11 + limbs.Phase
		leftArm, rightArm = 1.6 + math.sin(wild) * 0.9, 1.6 + math.sin(wild * 1.13 + 2) * 0.9
		leftOut, rightOut = 0.7, 0.7
		leftLeg, rightLeg = math.sin(wild * 0.9 + 1) * 0.6, math.sin(wild * 0.9 + 4) * 0.6
	elseif pose == POSE.Lies then
		leftArm, rightArm, leftOut, rightOut, leftLeg, rightLeg = 0.2, -0.1, 0.8, 0.6, 0.12, -0.08
	elseif speed > 0.5 then
		swing = SWING * math.min(pace / FULL_SPEED, 1)
		tilt = 0.09 * math.min(pace / FULL_SPEED, 1)
	elseif pose >= POSE.dance and pose <= POSE.dance3 then
		local beat = now * BEAT + limbs.Phase
		leftArm, rightArm = 2.1 + math.sin(beat) * 0.6, 2.1 - math.sin(beat) * 0.6
		leftOut, rightOut = 0.35, 0.35
		leftLeg, rightLeg = math.max(math.sin(beat), 0) * 0.45, math.max(-math.sin(beat), 0) * 0.45
		sway, lift = math.sin(beat) * 0.12, math.abs(math.sin(beat)) * 0.16
	elseif poseFor < GESTURE then
		if pose == POSE.wave then
			rightArm, rightOut = 2.8, 0.3 + math.sin(now * 10) * 0.35
		elseif pose == POSE.point then
			rightArm = math.pi / 2
		elseif pose == POSE.cheer then
			leftArm, rightArm = 2.8 + math.sin(now * 12) * 0.25, 2.8 - math.sin(now * 12) * 0.25
			leftOut, rightOut, lift = 0.25, 0.25, math.abs(math.sin(now * 6)) * 0.25
		elseif pose == POSE.laugh then
			leftArm, rightArm, tilt = 0.7, 0.7, 0.14 + math.sin(now * 14) * 0.06
		end
	end

	local share = if isAtOnce then 1 else 1 - math.exp(-BLEND * delta)
	limbs.Swing += (swing - limbs.Swing) * share
	limbs.LeftArm += (leftArm - limbs.LeftArm) * share
	limbs.RightArm += (rightArm - limbs.RightArm) * share
	limbs.LeftOut += (leftOut - limbs.LeftOut) * share
	limbs.RightOut += (rightOut - limbs.RightOut) * share
	limbs.LeftLeg += (leftLeg - limbs.LeftLeg) * share
	limbs.RightLeg += (rightLeg - limbs.RightLeg) * share
	limbs.Tilt += (tilt - limbs.Tilt) * share
	limbs.Sway += (sway - limbs.Sway) * share
	limbs.Lift += (lift - limbs.Lift) * share
end

--- How far the legs are swung now, which is added to the pose. Arms swing the other way.
function Walk.SwingOf(limbs: Limbs): (number, number)
	return math.sin(limbs.Phase) * limbs.Swing, limbs.Swing * BOUNCE * math.abs(math.cos(limbs.Phase))
end

return Walk
