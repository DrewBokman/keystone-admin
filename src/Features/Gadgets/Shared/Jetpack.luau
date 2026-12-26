--!strict
--[[
	How a jetpack flies. Only numbers go in and out, so the device that flies one, the server that says what is possible, and
	tests all go by the same.

	Holding jump in the air burns fuel. It lifts, at most at CLIMB, and lets its wearer fly to the side much faster than they
	walk. What is left without it is a fall that they can still steer a little. Shortly above the ground it always brakes by
	itself, so nobody lands hard, however empty the tank is. The tank only fills up while they stand on something, slower than
	the anti-cheat forgets that they were in the air.
]]

--- One flight. Fuel is in seconds, and math.huge for a tank that never runs empty.
export type Flight = {
	Fuel: number,
	--- Seconds that they have been standing.
	Rested: number,
	--- 0 to 1: how much the jets burn.
	Burn: number,
}

local Jetpack = {
	--- What the anti-cheat and everyone else know it by.
	EFFECT = "Jetpack",
	--- Studs per second to the side and up, at most.
	SPEED = 46,
	CLIMB = 34,
	--- Seconds of fuel, and at most as a setting.
	FUEL = 4,
	MOST_FUEL = 60,
	--- Studs per second at which it lands somebody.
	LANDS = 20,
}

local LEVEL = Vector3.new(1, 0, 1)
--- How much stronger than gravity it lifts, and how much stronger while somebody falls faster than FALLS.
local LIFT, CATCH, FALLS = 0.36, 0.9, 12
--- Gravity that it is made for at least, for experiences with little of it.
local LEAST_GRAVITY = 60
--- How quickly the jets start and stop, per second.
local STARTS, STOPS = 9, 6
--- Studs per second squared to the side with the jets and without, and what is lost of the speed per second without either.
local THRUST, GLIDE, DRAG = 85, 34, 0.35
--- Studs per second squared at which it brakes above the ground, and at most when that comes too soon.
local BRAKE, HARDEST = 150, 700
--- Seconds until it begins to fill up, and in which it does, as a share of what it holds.
local RESTS, FILLS = 0.4, 0.75
--- Fuel in a tank of so many seconds with which it starts again after it ran empty.
local SPARE = 0.12

function Jetpack.new(most: number): Flight
	return { Fuel = if most > 0 then most else math.huge, Rested = 0, Burn = 0 }
end

--- Speed towards another, by at most so much.
local function towards(from: Vector3, to: Vector3, most: number): Vector3
	local way = to - from
	return if way.Magnitude <= most then to else from + way.Unit * most
end

--- Studs before the ground at which somebody who falls that fast has to begin to brake.
function Jetpack.BrakeAt(fall: number): number
	return math.max(fall * fall - Jetpack.LANDS * Jetpack.LANDS, 0) / (2 * BRAKE)
end

--- Moves on by some seconds in the air, and returns the new velocity. Wish is where they want to go, level and at most 1
--- long. Height is how many studs their feet are over the ground, or nil when that is far away.
function Jetpack.Step(
	flight: Flight,
	velocity: Vector3,
	wish: Vector3,
	isUp: boolean,
	gravity: number,
	height: number?,
	dt: number
): Vector3
	flight.Rested = 0
	local burns = isUp and flight.Fuel > 0
	if burns then
		flight.Fuel = math.max(flight.Fuel - dt, 0)
	end
	flight.Burn = math.clamp(flight.Burn + (if burns then STARTS else -STOPS) * dt, 0, 1)

	local up = velocity.Y - gravity * dt
	if burns then
		local pull = math.max(gravity, LEAST_GRAVITY)
		local extra = CATCH * math.clamp((-velocity.Y - FALLS) / 30, 0, 1)
		up += (gravity + pull * (LIFT + extra)) * flight.Burn * dt
		-- Whoever is already faster, such as after a push, only slows down.
		up = math.min(up, math.max(Jetpack.CLIMB, velocity.Y - gravity * dt))
	end
	local fall = -up
	if height and fall > Jetpack.LANDS and height <= Jetpack.BrakeAt(fall) + fall * dt then
		local needs = (fall * fall - Jetpack.LANDS * Jetpack.LANDS) / (2 * math.max(height, 0.5))
		up = -math.max(fall - math.min(needs, HARDEST) * dt - gravity * dt, Jetpack.LANDS)
		flight.Burn = math.max(flight.Burn, 0.6)
	end

	local flat = velocity * LEVEL
	if wish.Magnitude > 0.05 then
		local goal = wish * Jetpack.SPEED
		flat = towards(flat, goal, (if burns then THRUST else GLIDE) * dt)
	else
		flat *= math.exp(-DRAG * (if burns then 5 else 1) * dt)
	end
	return flat + Vector3.new(0, up, 0)
end

--- Fills it up while they stand on something, for some seconds.
function Jetpack.Rest(flight: Flight, most: number, dt: number)
	flight.Burn = math.max(flight.Burn - STOPS * dt, 0)
	if most <= 0 then
		return
	end
	flight.Rested += dt
	if flight.Rested > RESTS then
		flight.Fuel = math.min(flight.Fuel + dt / FILLS, most)
	end
end

--- Whether there is enough to start the jets.
function Jetpack.CanStart(flight: Flight): boolean
	return flight.Fuel > SPARE
end

--- How high it can bring somebody with a tank of so many seconds, in studs over where they stood.
function Jetpack.Reach(most: number): number
	return Jetpack.CLIMB * most + 8
end

--- What the anti-cheat lets somebody do who wears one, besides what everyone can: exactly this fast to the side and up, this
--- high, and in the air for as long as the fuel lasts when it is used as sparingly as possible.
function Jetpack.Limits(most: number, gravity: number): { [string]: any }
	if most <= 0 or gravity < LEAST_GRAVITY then
		return { Speed = Jetpack.SPEED + 2, Climb = Jetpack.CLIMB + 1, FreeAir = true }
	end
	return {
		Speed = Jetpack.SPEED + 2,
		Climb = Jetpack.CLIMB + 1,
		Rise = Jetpack.Reach(most),
		-- While it falls a little it lifts more than it has to, and braking above the ground is free.
		Hover = most * (1 + LIFT) * 1.15 + 1.2,
	}
end

--- How bright the jets of somebody else burn, 0 to 1, from how they move: falling freely they are off, and at a height or on the
--- way up they are on.
function Jetpack.Guess(up: number, before: number, gravity: number, dt: number): number
	local lift = (up - before) / math.max(dt, 1e-3) + gravity
	return math.clamp(lift / math.max(gravity, 1), 0, 1)
end

return Jetpack
