--!strict
--- Finds ground for what commands put into the world, and tells whether someone who is thrown will have some below.

local Workspace = game:GetService("Workspace")

local Readings = require(script.Parent.Readings)

--- Studs above a place from which ground is looked for, so that roofs and hills count but not a sky that is built
--- over the map, and how far down.
local LOOK_ABOVE = 60
local LOOK_DOWN = 600
--- Parts that can't be seen are no ground. This many are passed through.
local UNSEEN = 0.95
local MAX_UNSEEN = 12
--- How many studs below someone's way there has to be ground, and how many places on it are looked at, unless a
--- caller says otherwise.
local SAFE_DROP = 20
local LOOKS = 4

local Ground = {}

--- The first thing on a way that can be seen and that people can't walk through, or nil.
function Ground.Cast(from: Vector3, way: Vector3): RaycastResult?
	local to = from + way
	local params = Readings.SolidParams()
	for _ = 1, MAX_UNSEEN do
		local left = to - from
		if left.Magnitude < 0.1 or left:Dot(way) <= 0 then
			return nil
		end
		local hit = Workspace:Raycast(from, left, params)
		if not hit then
			return nil
		end
		if hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Transparency < UNSEEN then
			return hit
		end
		from = hit.Position + way.Unit * 0.1
	end
	return nil
end

--- The ground that can be seen at a place, or nil.
function Ground.Find(spot: Vector3): Vector3?
	local hit = Ground.Cast(spot + Vector3.new(0, LOOK_ABOVE, 0), Vector3.new(0, -LOOK_DOWN, 0))
	return if hit then hit.Position else nil
end

--- Whether someone who flies that far from a place has ground below them all the way. Walls stop them.
function Ground.IsSafe(from: Vector3, flight: Vector3, drop: number?, looks: number?): boolean
	local params = Readings.SolidParams()
	local wall = if flight.Magnitude > 1 then Workspace:Raycast(from, flight, params) else nil
	if wall then
		flight = flight.Unit * math.max(wall.Distance - 1, 0)
	end
	local count = looks or LOOKS
	for index = 0, count do
		local below = from + flight * (index / count)
		if not Workspace:Raycast(below, Vector3.new(0, -(drop or SAFE_DROP), 0), params) then
			return false
		end
	end
	return true
end

return Ground
