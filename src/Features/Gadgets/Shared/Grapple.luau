--!strict
--[[
	How somebody hangs on the rope of a grapple hook. Only numbers go in and out, so the device that swings, the server that says
	what is possible, and tests all go by the same.

	A rope only pulls. While it is slack they fall and walk as always. When it tightens it takes away what goes outwards, a
	little softly, and keeps what goes around, which is what makes them swing. Reeling in makes it shorter and drags them along.
	Whoever lets go keeps all of their speed, and a jump adds to that.
]]

--- A rope that holds on to a place.
export type Rope = {
	Place: Vector3,
	Length: number,
	--- 0 to 1: how tight it is.
	Tight: number,
}

local Grapple = {
	--- What the anti-cheat and everyone else know hanging on it by.
	EFFECT = "Swing",
	--- Studs that the rope is long at most, and at least when it is reeled in.
	REACH = 150,
	SHORTEST = 4,
	--- Studs per second of the hook on its way.
	HOOK = 260,
	--- Studs per second that somebody is fast at most, that it is reeled in with, and let out.
	SPEED = 95,
	REEL = 54,
	PAY = 40,
	--- Studs per second upwards with which somebody leaves it at most.
	LEAVES = 78,
}

local LEVEL = Vector3.new(1, 0, 1)
--- Studs per second that a jump adds.
local JUMP = 42
--- Studs per second squared: how hard the rope stops what goes outwards, how hard it pulls when it is reeled in, and how hard
--- somebody can push to swing higher, and steer after they let go.
local STOPS, PULLS, PUSHES, STEERS = 1300, 420, 40, 30
--- How quickly it gets back to its length when it was stretched, per second, and what is lost of the speed per second.
local SPRINGS, DRAG = 10, 0.1
--- Studs from the hook, more than the shortest rope, in which they come to rest, and how quickly that happens.
local RESTS, CALMS = 2, 6
--- Studs over the hook at which nobody can hang.
local OVER = 6
--- Gravity below which somebody floats rather than falls.
local LEAST_GRAVITY = 60

function Grapple.new(place: Vector3, from: Vector3): Rope
	return { Place = place, Length = math.max((place - from).Magnitude, Grapple.SHORTEST), Tight = 0 }
end

local function limit(velocity: Vector3): Vector3
	return if velocity.Magnitude > Grapple.SPEED then velocity.Unit * Grapple.SPEED else velocity
end

--- Makes the rope longer while somebody walks away with it. Returns false when there is no more of it.
function Grapple.Follow(rope: Rope, from: Vector3): boolean
	local distance = (rope.Place - from).Magnitude
	rope.Length = math.max(rope.Length, distance)
	rope.Tight = 0
	return distance <= Grapple.REACH + 2
end

--- Moves on by some seconds in the air, and returns the new velocity. Wish is where they want to swing to, level and at most 1
--- long. Reel is 1 to reel in, -1 to let out, and 0 for neither.
function Grapple.Step(
	rope: Rope,
	place: Vector3,
	velocity: Vector3,
	wish: Vector3,
	reel: number,
	gravity: number,
	dt: number
): Vector3
	local way = rope.Place - place
	local distance = math.max(way.Magnitude, 0.01)
	local unit = way / distance
	if reel > 0 then
		rope.Length = math.max(math.min(rope.Length, distance + 1) - Grapple.REEL * dt, Grapple.SHORTEST)
	elseif reel < 0 then
		rope.Length = math.min(rope.Length + Grapple.PAY * dt, Grapple.REACH)
	end

	local new = velocity - Vector3.new(0, gravity * dt, 0)
	-- Only along the way that it swings, or pushing would lift them.
	new += (wish - unit * wish:Dot(unit)) * PUSHES * dt
	new *= math.exp(-DRAG * dt)

	local over = distance - rope.Length
	local isTight = over > -0.05
	rope.Tight = math.clamp(rope.Tight + (if isTight then 8 else -5) * dt, 0, 1)
	if isTight then
		local inwards = new:Dot(unit)
		if inwards < 0 then
			inwards = math.min(inwards + STOPS * dt, 0)
		end
		local goal = math.min(math.max(over, 0) * SPRINGS, Grapple.REEL + 6)
		if inwards < goal then
			inwards = math.min(inwards + PULLS * dt, goal)
		end
		new += unit * (inwards - new:Dot(unit))
	end
	if distance < Grapple.SHORTEST + RESTS and rope.Length <= Grapple.SHORTEST + RESTS then
		new *= math.exp(-CALMS * dt)
	end
	return limit(new)
end

--- The velocity with which somebody lets go.
function Grapple.Leave(velocity: Vector3, isJump: boolean): Vector3
	local up = math.max(velocity.Y, 0) + (if isJump then JUMP else 0)
	return velocity * LEVEL + Vector3.new(0, math.min(if isJump then up else velocity.Y, Grapple.LEAVES), 0)
end

--- Moves on by some seconds after that, until they land.
function Grapple.Fall(velocity: Vector3, wish: Vector3, gravity: number, dt: number): Vector3
	local flat = velocity * LEVEL
	local speed = flat.Magnitude
	flat += wish * STEERS * dt
	-- Steering turns them and slows them down, and never makes them faster than they were or could run.
	local most = math.max(speed, 24)
	if flat.Magnitude > most then
		flat = flat.Unit * most
	end
	return flat + Vector3.new(0, velocity.Y - gravity * dt, 0)
end

--- What the anti-cheat lets somebody do who hangs on it, besides what everyone can.
function Grapple.Limits(): { [string]: any }
	return { Speed = Grapple.SPEED + 3, Climb = Grapple.SPEED + 3, FreeAir = true }
end

--- And until they stand again after they let go: fly on as they were thrown.
function Grapple.LeavingLimits(gravity: number): { [string]: any }
	local limits: { [string]: any } = { Speed = Grapple.SPEED + 3, Climb = Grapple.LEAVES + 5 }
	if gravity < LEAST_GRAVITY then
		limits.FreeAir = true
	else
		limits.Rise = Grapple.LEAVES ^ 2 / (2 * gravity) + 5
	end
	return limits
end

--- Whether a rope can hold somebody at a place, so many studs of whom may be a mistake of the connection. Over the hook nothing
--- holds them, however they got there.
function Grapple.Holds(anchor: Vector3, place: Vector3, slack: number): (boolean, boolean)
	return (place - anchor).Magnitude <= Grapple.REACH + 6 + slack, place.Y <= anchor.Y + OVER
end

--- Studs that a rope sags in its middle that is so much longer than the way between its ends.
function Grapple.Sag(distance: number, length: number): number
	local spare = math.max(length - distance, 0)
	-- That of a flat arc of that length.
	return math.min(math.sqrt(3 / 8 * spare * (2 * distance + spare)), 0.45 * distance + 2)
end

return Grapple
