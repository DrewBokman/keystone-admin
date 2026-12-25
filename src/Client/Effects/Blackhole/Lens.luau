--!strict
--[[
	How a black hole bends the light of what is around it, for a camera that is so far away. Everything is in radii of the
	black, in a frame that faces the camera: X to the right, Y up, and Z towards the camera.

	It is the equation of a lens whose whole weight is in one point: light from behind it gets here on two ways, one around
	each side. Seen from the front nothing is bent, and that is why the well-known pictures look as they do. The near half
	of the disk goes straight across the black, and the far half, which the black should hide, is lifted over it like an arch,
	with a second, thin picture of it below.
]]

local Lens = {}

--- Weight for one radius of the black, from how large the black of a real one looks.
local WEIGHT = 0.77
--- Nothing from behind gets closer to the middle than that.
local CLOSEST = 1.03
--- The camera counts as at least so far away. Closer than that there is no telling what it would see.
local NEAREST = 3.2

--- Where something is seen that is at a place. The depth stays as it is, so that what is in front stays there.
function Lens.bend(place: Vector3, distance: number): Vector3
	local far = math.max(distance, NEAREST)
	local behind = -place.Z
	if behind <= 0 then
		return place
	end
	-- As seen on the plane through the middle, and back out from there.
	local share = far / (far + behind)
	local aside = Vector3.new(place.X, place.Y, 0) * share
	local out = aside.Magnitude
	local way = if out > 1e-4 then aside / out else Vector3.yAxis
	local seen = (out + math.sqrt(out * out + 4 * WEIGHT * behind * share)) / 2
	return way * math.max(seen, CLOSEST) / share + Vector3.new(0, 0, place.Z)
end

--- A place in a disk that is tilted so far towards the camera, in radians. At an angle of 0 it is to the right, and at a
--- quarter of a turn it is farthest behind.
function Lens.onDisk(radius: number, angle: number, tilt: number): Vector3
	local ahead = radius * math.sin(angle)
	return Vector3.new(radius * math.cos(angle), ahead * math.sin(tilt), -ahead * math.cos(tilt))
end

return Lens
