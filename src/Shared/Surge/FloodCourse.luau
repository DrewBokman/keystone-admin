--!strict
--[[
	How water runs around what stands in it. It takes people along a wall and around its end instead of pressing them against it,
	it is calm behind a house, and it stands where it can't get out.

		local way = Course.new()
		local velocity, normal, distance = Course.around(way, cast, place, flow, now, 1.3)

	Cast is a ray that only hits what people can't get through. The devices and the server use their own. Everything is over the
	ground: up and down is up to whoever asks.
]]

--- What a ray hits first, of so many studs in a direction.
export type Cast = (from: Vector3, way: Vector3) -> RaycastResult?

--- What is remembered of somebody's way, so that they don't turn around in front of a wall.
export type Way = {
	--- The side that they pass something on: 1 to the right of where the water runs, -1 to the left, 0 when there is nothing.
	Side: number,
	SideUntil: number,
	--- When they last had to turn around, and until when they are where water can't get out.
	TurnedAt: number,
	StillUntil: number,
	--- Since when they haven't got anywhere although nothing is seen, and until when that is a wall.
	StuckAt: number?,
	StuckUntil: number,
}

local Course = {}

local LEVEL = Vector3.new(1, 0, 1)
--- Something that rises less than this is a slope and not a wall.
local STEEP = 0.5
--- Seconds ahead in which water begins to turn.
local AHEAD = 0.4
--- Seconds for which a side is kept, in which a second turn means that there is no way out, and for which it stands then.
local KEEPS, AGAIN, STILL = 1.2, 2.5, 1.5
--- What is left of the speed in such a place.
local POCKET = 0.08
--- From this share of the speed on that already goes along a wall it goes on that way.
local LEANS = 0.3
--- Studs along a wall at which it is looked for its end.
local ENDS = { 4, 9, 16, 28 }
--- Studs behind something in which it is calmer, what is left of the speed right behind it, and how far apart two rays are,
--- so that it isn't only a lamp post.
local SHADOW, CALM, APART = 16, 0.3, 1
--- Studs over the middle of somebody up to which a ceiling keeps air for them.
local POCKET_HEIGHT = 3.2
--- Less than this many studs per second is no flow, and nobody is stuck in it.
local SLOW = 6
--- Seconds without getting anywhere after which there is something that rays don't see.
local STUCK = 0.5

function Course.new(): Way
	return {
		Side = 0,
		SideUntil = 0,
		TurnedAt = -math.huge,
		StillUntil = -math.huge,
		StuckUntil = -math.huge,
	}
end

local function isWall(hit: RaycastResult?): boolean
	return hit ~= nil and hit.Normal.Y < STEEP
end

--- To the right of a way, seen from above.
local function rightOf(way: Vector3): Vector3
	return Vector3.new(-way.Z, 0, way.X)
end

--- Studs to where a wall ends, if one goes along it.
local function toEnd(cast: Cast, wall: Vector3, normal: Vector3, along: Vector3): number
	local from = wall + normal
	for _, studs in ENDS do
		if cast(from, along * studs) then
			-- A corner, and the water doesn't get out there.
			return math.huge
		elseif not cast(from + along * studs, -2.5 * normal) then
			return studs
		end
	end
	return ENDS[#ENDS] * 2
end

--[[
	Where water takes somebody that would otherwise run at a speed there. Now is any clock in seconds, and room how many studs
	their middle stays away from walls. Returns the speed, and the wall in front of them if there is one: which way it looks and
	how many studs away it is.
]]
function Course.around(
	way: Way,
	cast: Cast,
	place: Vector3,
	flow: Vector3,
	now: number,
	room: number
): (Vector3, Vector3?, number)
	local flat = flow * LEVEL
	local speed = flat.Magnitude
	if speed < 0.5 then
		return flow, nil, math.huge
	end
	local ahead = flat / speed
	local right = rightOf(ahead)
	local far = room + speed * AHEAD
	local normal: Vector3?, wall, distance = nil, Vector3.zero, math.huge
	for _, aside in { 0, -0.8 * room, 0.8 * room } do
		local hit = cast(place + right * aside, ahead * far)
		if hit and isWall(hit) and hit.Distance < distance then
			local out = hit.Normal * LEVEL
			normal = if out.Magnitude > 0.05 then out.Unit else -ahead
			wall, distance = hit.Position, hit.Distance
		end
	end
	if not normal and now < way.StuckUntil then
		normal, distance = -ahead, 0
		wall = place + ahead * room
	end
	if not normal then
		if now > way.SideUntil then
			way.Side = 0
		end
		return flow, nil, math.huge
	end
	local along = rightOf(normal)
	if along:Dot(right) < 0 then
		along = -along
	end
	-- Now along is the way to the right.
	if way.Side == 0 then
		local leans = ahead:Dot(along)
		if math.abs(leans) > LEANS then
			way.Side = math.sign(leans)
		else
			local toRight, toLeft = toEnd(cast, wall, normal, along), toEnd(cast, wall, normal, -along)
			way.Side = if toRight == toLeft
				then (if math.noise(place.X, place.Z) < 0 then -1 else 1)
				elseif toRight < toLeft then 1
				else -1
		end
	end
	if isWall(cast(place, along * way.Side * (room + 1.5))) then
		way.Side = -way.Side
		if now - way.TurnedAt < AGAIN then
			way.StillUntil = now + STILL
		end
		way.TurnedAt = now
	end
	way.SideUntil = now + KEEPS
	if now < way.StillUntil then
		return flat * POCKET + Vector3.new(0, flow.Y, 0), normal, distance
	end
	local near = 1 - math.clamp((distance - room) / (far - room), 0, 1)
	local turned = ahead * (1 - near) + along * way.Side * (0.3 + 0.7 * near)
	-- Water piles up in front of a wall, so it even keeps them a little away from it.
	turned += normal * 0.25 * math.clamp(room + 0.5 - distance, 0, 1)
	return turned.Unit * speed + Vector3.new(0, flow.Y, 0), normal, distance
end

--- Has to be told how fast somebody really gets along when water takes them somewhere. For what stops them although no ray hits
--- it: that counts as a wall for a moment then, and they are taken around it.
function Course.feel(way: Way, flow: Vector3, real: Vector3, now: number)
	local speed = (flow * LEVEL).Magnitude
	if speed < SLOW or (real * LEVEL).Magnitude > 0.25 * speed or now < way.StillUntil then
		way.StuckAt = nil
	elseif not way.StuckAt then
		way.StuckAt = now
	elseif now - way.StuckAt > STUCK then
		way.StuckAt = nil
		way.Side = if way.Side == 0 then 1 else -way.Side
		way.SideUntil = now + KEEPS
		way.StuckUntil = now + 0.8
	end
end

--- What is left of the speed of the water behind something solid, from 0 to 1. The flow is the one that would be there without.
function Course.lee(cast: Cast, place: Vector3, flow: Vector3): number
	local flat = flow * LEVEL
	if flat.Magnitude < 0.5 then
		return 1
	end
	local back = -flat.Unit * SHADOW
	local aside = rightOf(flat.Unit) * APART
	local first, second = cast(place + aside, back), cast(place - aside, back)
	if not first or not second or not isWall(first) or not isWall(second) then
		return 1
	end
	return CALM + (1 - CALM) * math.max(first.Distance, second.Distance) / SHADOW
end

--- Whether there is anything below somebody and where they get to within a second. The water also stands beyond the end of a map,
--- and nobody should be taken there.
function Course.hasGround(cast: Cast, place: Vector3, flow: Vector3, deep: number): boolean
	local ahead = flow * LEVEL
	-- What is behind a wall doesn't matter.
	if cast(place, ahead) then
		return true
	end
	return cast(place + ahead, Vector3.new(0, -deep, 0)) ~= nil
end

--- Whether something solid is between somebody and what is so many studs over them.
function Course.isCovered(cast: Cast, place: Vector3, high: number): boolean
	return high > 0 and cast(place, Vector3.new(0, high, 0)) ~= nil
end

--- Whether somebody under water is right below a ceiling. Some air is always left there, so nobody drowns in a room without a way
--- up, only because they were indoors.
function Course.isPocket(cast: Cast, place: Vector3): boolean
	local hit = cast(place, Vector3.new(0, POCKET_HEIGHT, 0))
	return hit ~= nil and hit.Normal.Y < -STEEP
end

return Course
