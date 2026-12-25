--!strict
--[[
	Where zombies come out of the ground: around the living, out of their sight as far as there is such a place, and never close to
	any of them.

		local spot, toward = Rise.Find(people, middle, 200)
]]

local Server = script.Parent.Parent.Parent.Parent
local Places = require(Server.Services.Bots.Places)
local Rays = require(Server.Services.Bots.Rays)

--- Somebody who shouldn't see them come: the middle of their body and the way that they look.
export type Person = { Place: Vector3, Looks: Vector3 }

local FLAT = Vector3.new(1, 0, 1)
--- Studs from everybody at least, and from the one around whom it is.
local LEAST, NEAR, FAR = 24, 28, 85
--- Places that are looked at for one zombie.
local TRIES = 4
--- How far to the side somebody sees something, as the cosine of that, and studs beyond which that is no surprise any more.
local SIDE, SURPRISES = 0.35, 60
--- Studs above the middle of somebody from which on a place is a roof to them.
local ABOVE = 4
--- How good such a place is, and how often one is taken when there was no other. Around a deep valley there may be nothing else.
local ROOF, ROOFS = -0.5, 0.1
--- Studs below somebody in which there is ground.
local DEEP = 600
--- Studs up and down from somebody, to the middle of a body, and studs around somebody who can't be reached.
local LEVEL, MIDDLE, CLOSE, CLOSER = 5, Vector3.new(0, 2, 0), 12, 34

local random = Random.new()

local Rise = {}

--- How badly somebody sees a place: 0 in front of them, 1 far away, 2 behind their back and 3 behind a wall.
local function hiddenFrom(person: Person, spot: Vector3): number
	local way = (spot - person.Place) * FLAT
	if Rays.Cast(person.Place + MIDDLE * 0.7, spot + MIDDLE * 1.5 - person.Place) then
		return 3
	elseif person.Looks:Dot(way) < SIDE * way.Magnitude then
		return 2
	end
	return if way.Magnitude > SURPRISES then 1 else 0
end

--- A place on the ground, and somebody to look at from there. Nil when there is none right now. With a radius it is no farther than
--- that from the middle.
function Rise.Find(people: { Person }, middle: Vector3, radius: number): (Vector3?, Vector3?)
	local around = people[random:NextInteger(1, math.max(#people, 1))]
	if not around then
		return nil, nil
	end
	local function accept(spot: Vector3): boolean
		if radius > 0 and ((spot - middle) * FLAT).Magnitude > radius - 5 then
			return false
		end
		for _, person in people do
			if (person.Place - spot).Magnitude < LEAST then
				return false
			end
		end
		return true
	end
	local best: Vector3?, bestHidden: number = nil, -1
	for try = 1, TRIES do
		local spot: Vector3? = nil
		if try <= TRIES / 2 or best then
			spot = Places.Around(around.Place, NEAR, FAR, 1, accept)
		else
			-- On the ground far below, for somebody who stands high up.
			local angle, away = random:NextNumber(0, 2 * math.pi), random:NextNumber(NEAR, FAR)
			local aside = Vector3.new(math.cos(angle) * away, 0, math.sin(angle) * away)
			local ground = Places.Below(around.Place + aside, DEEP)
			spot = if ground then Places.Around(ground.Position + MIDDLE, 0, 12, 1, accept) else nil
		end
		if spot then
			local hidden = 3
			for _, person in people do
				if ((person.Place - spot) * FLAT).Magnitude < FAR and hidden > 0 then
					hidden = math.min(hidden, hiddenFrom(person, spot))
				end
			end
			if spot.Y - around.Place.Y > ABOVE then
				-- On a roof they would only stand around.
				hidden = ROOF
			end
			if hidden > bestHidden then
				best, bestHidden = spot, hidden
			end
			if hidden >= 2 then
				break
			end
		end
	end
	if bestHidden == ROOF and random:NextNumber() > ROOFS then
		return nil, nil
	end
	return best, around.Place
end

--- A place on the same floor as somebody whom no zombie gets to, from which one can walk to them. Nil when there is none.
function Rise.FindNextTo(feet: Vector3): Vector3?
	for _ = 1, TRIES do
		local spot = Places.Around(feet + MIDDLE, CLOSE, CLOSER, 1, function(found)
			return math.abs(found.Y - feet.Y) < LEVEL and Places.IsFree(found, feet, 1) == true
		end)
		if spot then
			return spot
		end
	end
	return nil
end

return Rise
