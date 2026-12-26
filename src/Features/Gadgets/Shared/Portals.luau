--!strict
--[[
	The oval holes of a portal gun, and how something goes through a pair of them. Only numbers go in and out, so the device that goes
	through, the server that says what is possible, and tests all go by the same.

	A portal is a CFrame in the middle of the hole that looks away from its surface, with its up axis along the long side of the oval.
	What goes in comes out of the other as if both were one opening: with its speed, its direction, and its place in the oval.
]]

--- What somebody is who goes through: where they are, how fast, which way they look, and studs from their middle to their feet.
export type Walker = { Place: Vector3, Velocity: Vector3, Look: Vector3, Standing: number }

local Portals = {
	--- What somebody is known by who was thrown out of one.
	EFFECT = "Portal",
	--- Studs of the oval.
	WIDE = 5.4,
	TALL = 8.4,
	--- Studs per second at most that something comes out with.
	FASTEST = 160,
	--- Studs per second with which it leaves a floor at least, so that it doesn't fall right back in.
	LEAVES = 40,
	--- Studs from the middle of a usual body to its feet.
	STANDING = 3,
}

local TURN = CFrame.Angles(0, math.pi, 0)
local LEVEL = Vector3.new(1, 0, 1)
--- Studs from the middle of a body to its front, and to the top of its head.
local FRONT, HEAD = 1, 2.4
--- Studs before a surface at which somebody goes in who walks towards it, and who stands on it or jumps up to it.
local BEFORE, UPON = 1, 0.45
--- Studs around the oval that still count.
local AROUND = 0.35
--- Studs per second towards a wall that mean that somebody wants to go in.
local TOWARDS = 1.5
--- Studs per second to the side at least of what comes out of a floor.
local ASIDE = 17
--- The room that a usual body takes, and studs that its middle is over that of the body.
local ROOM, OVER = Vector3.new(2, 4.4, 2), 0.3
--- Something steeper than that is a floor or a ceiling.
local FLAT = 0.6

--- Studs from the middle of a body to a surface that it touches.
local function reachOf(out: Vector3, standing: number): number
	local upright = if out.Y > 0 then standing else HEAD
	return math.abs(out.Y) * upright + math.sqrt(math.max(1 - out.Y * out.Y, 0)) * FRONT
end

--- What takes a place, or a way, from one side to the other.
function Portals.Through(from: CFrame, to: CFrame): CFrame
	return to * TURN * from:Inverse()
end

--- Whether a place in the axes of a portal is within the oval, or so many studs around it.
function Portals.IsWithin(x: number, y: number, around: number): boolean
	return (x / (Portals.WIDE / 2 + around)) ^ 2 + (y / (Portals.TALL / 2 + around)) ^ 2 <= 1
end

--- Where a straight way of so many studs goes into a portal from its front, or nil.
function Portals.Crosses(portal: CFrame, from: Vector3, way: Vector3, length: number): number?
	local out = portal.LookVector
	local along = way:Dot(out)
	if along > -1e-3 then
		return nil
	end
	local at = (portal.Position - from):Dot(out) / along
	if at < 0 or at > length then
		return nil
	end
	local spot = portal:PointToObjectSpace(from + way * at)
	return if Portals.IsWithin(spot.X, spot.Y, 0) then at else nil
end

--- Whether somebody goes in within the next seconds.
function Portals.Enters(portal: CFrame, walker: Walker, seconds: number): boolean
	local spot = portal:PointToObjectSpace(walker.Place)
	local out = portal.LookVector
	local depth, into = -spot.Z, -walker.Velocity:Dot(out)
	if depth < -1.5 or not Portals.IsWithin(spot.X, spot.Y, AROUND) then
		return false
	end
	local reach = reachOf(out, walker.Standing) + math.max(into, 0) * seconds
	if out.Y > FLAT then
		-- Whoever is over a hole falls in.
		return into > -TOWARDS and depth <= reach + UPON
	end
	return into > TOWARDS and depth <= reach + (if out.Y < -FLAT then UPON else BEFORE)
end

--- Whether somebody is so close to a portal that they might go in again without having left it.
function Portals.IsAt(portal: CFrame, place: Vector3, standing: number): boolean
	local spot = portal:PointToObjectSpace(place)
	return math.abs(spot.Z) < reachOf(portal.LookVector, standing) + 2
		and Portals.IsWithin(spot.X, spot.Y, 1.2)
end

--- Where somebody stands who comes out of the middle of one.
function Portals.Spot(portal: CFrame, standing: number): Vector3
	local out = portal.LookVector
	local place = portal.Position + out * (reachOf(out, standing) + 0.4)
	if math.abs(out.Y) <= FLAT then
		-- On the lower edge rather than in the middle.
		place += portal.UpVector * math.min(0, standing + 0.1 - Portals.TALL / 2)
	end
	return place
end

--- The room that somebody takes who stands somewhere: a frame and a size. Whoever is much larger than usual has none at a wall.
function Portals.Room(place: Vector3, standing: number): (CFrame, Vector3)
	local scale = standing / Portals.STANDING
	return CFrame.new(place + Vector3.new(0, OVER * scale, 0)), ROOM * scale
end

--- Studs from the middle of an oval to its edge along a way in its plane.
local function edgeOf(portal: CFrame, way: Vector3): number
	local x, y = way:Dot(portal.RightVector), way:Dot(portal.UpVector)
	local long = math.sqrt(x * x + y * y)
	if long < 1e-3 then
		return 0
	end
	return 1 / math.sqrt((x / long / (Portals.WIDE / 2)) ^ 2 + (y / long / (Portals.TALL / 2)) ^ 2)
end

--- Whether two that look the same way have less than so many studs between their edges.
function Portals.Overlap(first: CFrame, second: CFrame, apart: number): boolean
	local way = second.Position - first.Position
	return first.LookVector:Dot(second.LookVector) > 0.5
		and way.Magnitude < edgeOf(first, way) + edgeOf(second, way) + apart
end

--- A velocity out of a floor, to the side of the hole as well, or whatever has it would come down in that again. Any other stays as
--- it is.
function Portals.Aside(to: CFrame, velocity: Vector3): Vector3
	local out = to.LookVector
	if out.Y <= FLAT then
		return velocity
	end
	local up = out * velocity:Dot(out)
	local aside = velocity - up
	if aside.Magnitude >= ASIDE then
		return velocity
	end
	-- Over the near edge, when they have no way of their own.
	return up + (if aside.Magnitude > 2 then aside.Unit else to.RightVector) * ASIDE
end

--- Somebody who went in, on the other side.
function Portals.Exit(from: CFrame, to: CFrame, walker: Walker): Walker
	local through = Portals.Through(from, to)
	local out = to.LookVector
	local spot = from:PointToObjectSpace(walker.Place)
	local isFlat = math.abs(out.Y) > FLAT

	local velocity = through:VectorToWorldSpace(walker.Velocity)
	local along = velocity:Dot(out)
	local least = if out.Y > FLAT then Portals.LEAVES elseif isFlat then 6 else 9
	velocity = Portals.Aside(to, velocity + out * (math.max(along, least) - along))
	if velocity.Magnitude > Portals.FASTEST then
		velocity = velocity.Unit * Portals.FASTEST
	end

	-- What was left is right, seen from the front.
	local x, y = -spot.X, spot.Y
	if isFlat then
		x, y = x * 0.35, y * 0.35
	else
		x = math.clamp(x, -1.2, 1.2)
		local lowest = walker.Standing + 0.1 - Portals.TALL / 2
		y = math.clamp(y, lowest, math.max(Portals.TALL / 2 - HEAD, lowest))
	end
	local place = to.Position
		+ out * (reachOf(out, walker.Standing) + 0.35)
		+ to.RightVector * x
		+ to.UpVector * y

	local look = through:VectorToWorldSpace(walker.Look) * LEVEL
	if look.Magnitude < 0.35 then
		local flat = velocity * LEVEL
		look = if flat.Magnitude > 1 then flat elseif isFlat then to.UpVector * LEVEL else out * LEVEL
	end
	return {
		Place = place,
		Velocity = velocity,
		Look = if look.Magnitude > 1e-3 then look.Unit else walker.Look,
		Standing = walker.Standing,
	}
end

--- The angle around Y from one way to another.
function Portals.Turn(from: Vector3, to: Vector3): number
	local first, second = math.atan2(-from.X, -from.Z), math.atan2(-to.X, -to.Z)
	return (second - first + math.pi) % (2 * math.pi) - math.pi
end

--- What the anti-cheat lets somebody do who comes out as fast as they went in, until they stand again.
function Portals.Limits(speed: number, isUp: boolean, gravity: number): { [string]: any }
	local fast = math.min(speed, Portals.FASTEST)
	local climb = if isUp then math.max(fast, Portals.LEAVES) + ASIDE / 2 else fast
	return {
		Speed = fast + 4,
		Climb = climb + 4,
		Rise = climb * climb / (2 * math.max(gravity, 20)) + 6,
	}
end

return Portals
