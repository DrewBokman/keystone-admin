--!strict
--[[
	How a nuke moves over time, for the server and every client. Everything is a function of
	t, seconds since detonation, and R, the largest radius of the fireball in studs, so that
	someone who joins late sees the same moment as everyone else.
]]

local Timeline = {}

--- R for each size.
Timeline.SIZES = { small = 22, medium = 36, large = 60 } :: { [string]: number }
--- Seconds: the siren starts, the bomb appears, everything is gone.
Timeline.START, Timeline.BOMB, Timeline.END = -10, -6, 36
--- Studs per second of the shock front far away, and so of the sound.
Timeline.SOUND = 180
--- Height of the detonation, and of the middle of the cap at the end, in R.
local BURST, CAP = 0.6, 5.2

--- In R: how far away people are defeated, if they are, and up to where they are pushed.
Timeline.DEFEAT, Timeline.PUSH = 3, 6

local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- Fast at first (t^0.4), then settles.
function Timeline.fireballRadius(t: number, R: number): number
	return if t <= 0 then 0 else 1.12 * R * (t / (t + 0.9)) ^ 0.4
end

--- How far the cloud has risen, 0 to 1: starts slowly, then slows down as it loses buoyancy.
function Timeline.rise(t: number): number
	return if t <= 0 then 0 else 1 - math.exp(-(t * t / (t + 1.5)) / 7.5)
end

--- Height of the middle of the fireball, later of the ring in the cap.
function Timeline.capHeight(t: number, R: number): number
	return R * (BURST + (CAP - BURST) * Timeline.rise(t))
end

--- Half the width of the fireball, later of the cap: it swallows air as it climbs.
function Timeline.capWidth(t: number, R: number): number
	return Timeline.fireballRadius(t, R)
		+ R * (0.25 * (CAP - BURST) * Timeline.rise(t) + 0.35 * smooth(12, 28, t))
end

--- The ring in the cap: distance of the tube from the axis, radius of the tube, and its flatness.
function Timeline.torus(t: number, R: number): (number, number, number)
	local width = Timeline.capWidth(t, R)
	local ring = smooth(0.8, 4, t)
	local tube = width * (1 - 0.56 * ring)
	return width - tube, tube, 1 - 0.28 * smooth(6, 26, t)
end

--- Radians per second that the tube turns: up inside, over the top, down outside.
function Timeline.roll(t: number, R: number): number
	local dt = 0.05
	local climb = (Timeline.capHeight(t + dt, R) - Timeline.capHeight(t, R)) / dt
	local _, tube = Timeline.torus(t, R)
	return if t <= 0 then 0 else 1.5 * climb / tube + 0.05
end

--- Seconds between the entries of `turned`.
local TURN_STEP = 0.1
local turned: { number } = { 0 }
for index = 1, Timeline.END / TURN_STEP + 10 do
	turned[index + 1] = turned[index] + Timeline.roll((index - 0.5) * TURN_STEP, 1) * TURN_STEP
end

--- Radians that the tube has turned since detonation. The same for every size.
function Timeline.rolled(t: number): number
	local place = math.clamp(t / TURN_STEP, 0, #turned - 2)
	local index = math.floor(place)
	return turned[index + 1] + (turned[index + 2] - turned[index + 1]) * (place - index)
end

--- How often the air in the stem has gone from the ground to the cap, as a number of trips.
function Timeline.streamed(t: number): number
	return if t <= 0 then 0 else 1.2 * math.log(Timeline.capHeight(t, 1) / BURST) + 0.02 * t
end

--- Radius of the stem at a height.
function Timeline.stemRadius(t: number, R: number, height: number): number
	local waist = Timeline.capWidth(t, R) * (0.3 - 0.07 * smooth(4, 20, t))
	return waist * (1 + 1.1 * math.exp(-height / (0.55 * R)))
end

--- The dust that rolls outwards over the ground: how far, and how high.
function Timeline.surge(t: number, R: number): (number, number)
	local time = math.max(t - 0.15, 0)
	return R * (0.9 + 3.6 * (1 - math.exp(-time / 5))), 0.6 * R * (1 - math.exp(-time / 2.2))
end

--- Radius of the shock front. It leaves the fireball fast and settles at the speed of sound.
function Timeline.shockRadius(t: number, R: number): number
	return if t <= 0 then 0 else Timeline.SOUND * t + 1.2 * R * (1 - math.exp(-t / 0.25))
end

--- When the front, the shake and the sound reach something at a distance.
function Timeline.arrival(distance: number, R: number): number
	local low, high = 0, distance / Timeline.SOUND
	for _ = 1, 24 do
		local middle = (low + high) / 2
		if Timeline.shockRadius(middle, R) < distance then
			low = middle
		else
			high = middle
		end
	end
	return high
end

--- The condensation dome: radius, opacity, and how far it has opened from the top (0 dome, 1 ring).
function Timeline.dome(t: number, R: number): (number, number, number)
	local radius = R * (1.5 + 4 * (1 - math.exp(-math.max(t - 0.3, 0) / 0.7)))
	return radius, 0.5 * smooth(0.3, 0.6, t) * (1 - smooth(0.8, 2.3, t)), smooth(0.7, 2, t)
end

--- 0 to 1. One rise, one fall.
function Timeline.flash(t: number, reduced: boolean): number
	local rise, fall = if reduced then 0.5 else 0.08, if reduced then 1.4 else 0.5
	return if t <= 0 then 0 elseif t < rise then smooth(0, rise, t) else math.exp(-(t - rise) / fall)
end

--- Brightness of what glows. Only ever falls.
function Timeline.glow(t: number): number
	return if t <= 0 then 0 else 8 * math.exp(-t / 2.6) * (1 - smooth(9, 14, t))
end

--- How far the sky is darkened and hazy, 0 to 1.
function Timeline.gloom(t: number): number
	return smooth(1.5, 7, t) * (1 - smooth(24, 35, t))
end

--- Studs the camera moves at most, for a camera at a distance.
function Timeline.shake(t: number, distance: number, R: number): number
	local since = t - Timeline.arrival(distance, R)
	if since <= 0 or since > 4 then
		return 0
	end
	local strength = 0.6 * math.min(1, 3 * R / distance) * (1 - smooth(15 * R, 25 * R, distance))
	return strength * smooth(0, 0.06, since) * math.exp(-since / 0.7)
end

return Timeline
