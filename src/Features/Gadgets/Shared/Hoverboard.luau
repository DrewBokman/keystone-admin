--!strict
--[[
	How a hoverboard rides. Only numbers go in and out, so the device that rides one, the server that says what is possible, and
	tests all go by the same.

	It floats a little over whatever is below it, a map as well as water, and follows that softly. It turns in curves instead of on
	the spot, and leans into them. It jumps about as high as people do.
]]

export type Ride = {
	--- The angle around Y that it points at, and how far it leans to the side and up, in radians.
	Heading: number,
	Lean: number,
	Pitch: number,
	--- How far it still has to turn around itself, in radians.
	Spin: number,
	--- How fast it can be now. More than usual after something else made it faster, for a moment.
	Most: number,
	--- Seconds since it jumped, and since something was below it.
	Jumped: number,
	Airborne: number,
}

--- What somebody did on it, for whoever draws and plays that: "jump", "land" or "spin".
export type Trick = string
--- What is below it: studs from its underside to that, and which way that faces.
export type Ground = { Height: number, Normal: Vector3 }

local Hoverboard = {
	--- What the anti-cheat and everyone else know riding one by.
	EFFECT = "Ride",
	--- Studs per second at most.
	SPEED = 52,
	--- Studs that somebody's feet are over the ground while they ride, and how thick the board is.
	FEET = 1.1,
	THICK = 0.3,
	--- Studs per second of a jump.
	JUMP = 50,
	--- Studs below it in which it feels something.
	FEELS = 2.6,
	--- How far whoever stands on it is turned to the side of the way that it points, in radians.
	STANCE = math.rad(78),
	--- Seconds of one turn around itself.
	SPINS = 0.55,
}

local LEVEL = Vector3.new(1, 0, 1)
--- Studs per second squared: how fast it gets faster, slower when somebody steers back, and back to its own speed.
local PUSH, BRAKES, EASES = 46, 70, 80
--- What it loses of its speed per second when nobody steers.
local DRAG = 0.7
--- Radians per second that it turns by when it is slow and when it is fast, and speeds between which that changes.
local TIGHT, WIDE = 5, 2.3
--- How quickly it gets to its height, per second, and how fast up and down at most.
local FOLLOWS, FASTEST = 9, 34
--- Radians that it leans at most, and how quickly.
local LEANS, SWAYS = 0.6, 7
--- Seconds after a jump in which nothing pulls it back.
local LEAPS = 0.18
--- Gravity below which it floats rather than falls.
local LEAST_GRAVITY = 60

local function turnTo(from: number, to: number): number
	return (to - from + math.pi) % (2 * math.pi) - math.pi
end

function Hoverboard.headingOf(way: Vector3): number
	return math.atan2(-way.X, -way.Z)
end

function Hoverboard.wayOf(heading: number): Vector3
	return Vector3.new(-math.sin(heading), 0, -math.cos(heading))
end

function Hoverboard.new(heading: number): Ride
	return {
		Heading = heading,
		Lean = 0,
		Pitch = 0,
		Spin = 0,
		Most = Hoverboard.SPEED,
		Jumped = math.huge,
		Airborne = 0,
	}
end

--- Lets it keep a speed that something else gave it, such as a portal, which it then loses softly.
function Hoverboard.Throw(ride: Ride, speed: number)
	ride.Most = math.max(ride.Most, speed)
end

--- Whether it floats over something, so that it can jump.
function Hoverboard.IsOver(ride: Ride): boolean
	return ride.Airborne < 0.12 and ride.Jumped > LEAPS
end

--- Jumps, or turns around itself when it is in the air already. Returns the new velocity, and which of the two it was.
function Hoverboard.Jump(ride: Ride, velocity: Vector3): (Vector3, Trick?)
	if Hoverboard.IsOver(ride) then
		ride.Jumped = 0
		return velocity * LEVEL + Vector3.new(0, math.max(velocity.Y, 0) * 0.3 + Hoverboard.JUMP, 0), "jump"
	elseif ride.Spin == 0 and ride.Airborne < 6 then
		ride.Spin = 2 * math.pi
		return velocity, "spin"
	end
	return velocity, nil
end

--- Moves on by some seconds, and returns the new velocity. Wish is where they want to go, level and at most 1 long. Ground is what
--- is within FEELS below it.
function Hoverboard.Step(
	ride: Ride,
	velocity: Vector3,
	wish: Vector3,
	ground: Ground?,
	gravity: number,
	dt: number
): Vector3
	ride.Jumped += dt
	ride.Airborne = if ground then 0 else ride.Airborne + dt
	ride.Most = math.max(ride.Most - EASES * dt, Hoverboard.SPEED)
	ride.Spin = math.max(ride.Spin - 2 * math.pi / Hoverboard.SPINS * dt, 0)

	-- To the side.
	local flat = velocity * LEVEL
	local speed = flat.Magnitude
	local way = if speed > 1 then flat.Unit else Hoverboard.wayOf(ride.Heading)
	local much = math.min(wish.Magnitude, 1)
	local turned = 0
	if much > 0.05 then
		local goal = wish.Unit
		local angle = turnTo(Hoverboard.headingOf(way), Hoverboard.headingOf(goal))
		if way:Dot(goal) < -0.6 and speed > 8 then
			-- Back means braking first.
			speed = math.max(speed - BRAKES * dt, 0)
		else
			local quick = TIGHT + (WIDE - TIGHT) * math.clamp(speed / Hoverboard.SPEED, 0, 1)
			turned = math.clamp(angle, -quick * dt, quick * dt)
			way = Hoverboard.wayOf(Hoverboard.headingOf(way) + turned)
			local most = Hoverboard.SPEED * much
			speed = if speed < most
				then math.min(speed + PUSH * dt, most)
				else math.max(speed - PUSH * dt, most)
		end
	else
		speed *= math.exp(-DRAG * dt)
		speed = if speed < 0.5 then 0 else speed
	end
	speed = math.min(speed, ride.Most)
	flat = way * speed
	ride.Heading += turnTo(ride.Heading, Hoverboard.headingOf(way)) * math.min(12 * dt, 1)

	-- It leans as far as the curve pulls.
	local pull = turned / math.max(dt, 1e-3) * speed / math.max(gravity, LEAST_GRAVITY) * 1.4
	local sways = math.min(SWAYS * dt, 1)
	ride.Lean += (math.clamp(pull, -LEANS, LEANS) - ride.Lean) * sways

	-- Up and down.
	local up = velocity.Y - gravity * dt
	if ground then
		local normal = ground.Normal
		local climbs = if normal.Y > 0.4 then -(normal.X * flat.X + normal.Z * flat.Z) / normal.Y else 0
		ride.Pitch += (math.clamp(math.atan2(climbs, math.max(speed, 6)), -0.7, 0.7) - ride.Pitch) * sways
		if ride.Jumped > LEAPS then
			local rest = Hoverboard.FEET - Hoverboard.THICK
			local goal = math.clamp((rest - ground.Height) * FOLLOWS, -FASTEST, FASTEST) + climbs
			-- Softly, but never into the ground.
			up = velocity.Y + (goal - velocity.Y) * math.min((if ground.Height < 0.3 then 40 else 16) * dt, 1)
		end
	else
		ride.Pitch += (math.clamp(up / 120, -0.35, 0.3) - ride.Pitch) * sways * 0.5
	end
	return flat + Vector3.new(0, up, 0)
end

--- What the anti-cheat lets somebody do who rides one, besides what everyone can. Over water nothing solid holds them up.
function Hoverboard.Limits(isOverWater: boolean, gravity: number): { [string]: any }
	local limits: { [string]: any } = { Speed = Hoverboard.SPEED + 3, Climb = Hoverboard.JUMP + 5 }
	if isOverWater or gravity < LEAST_GRAVITY then
		limits.FreeAir = true
	else
		limits.Rise = Hoverboard.JUMP ^ 2 / (2 * gravity) + Hoverboard.FEELS + 2
		limits.Hover = 1.5
	end
	return limits
end

return Hoverboard
