--!strict
--[[
	The mountain of a volcano: a cone of loose rock with ribs and gullies, and a crater with an uneven rim. The server
	needs it to know where people stand on it, devices to draw it, so both make it from the same seed.

		local shape = Shape.new(kind, seed, { Sectors = 20, Rings = 5 })
		shape.At(angle, out)          -- the surface: a point and the way it faces, from the middle of the foot
		shape.Faces                   -- corners of its triangles

	All of it is for the grown mountain with its foot at height 0. It grows by coming out of the ground as a whole, which
	looks the same as a cone that is heaped up, because each height of it is a smaller cone.
]]

export type Size = {
	--- Studs from the ground to the rim, and from the middle to the foot and to the rim.
	Height: number,
	Radius: number,
	Crater: number,
}
export type Face = { A: Vector3, B: Vector3, C: Vector3 }
export type Shape = {
	At: (angle: number, out: number) -> (Vector3, Vector3),
	Faces: { Face },
	--- How often each circle is divided, and at which distances they are.
	Angles: { number },
	Outs: { number },
	--- Highest point.
	Top: number,
}
export type Detail = { Sectors: number, Rings: number }

local TAU = 2 * math.pi
--- How much steeper it gets towards the top.
local CURVE = 1.22
--- How high the lava in the crater stands, as a part of the height, and how wide it is as a part of the rim.
local LAKE, LAKE_WIDE = 0.8, 0.72
--- Ribs on the slope, and how uneven the rim is, as parts of the height. How uneven the foot is, as a part of the radius.
local RIBS, RIM, FOOT = 0.1, 0.11, 0.13
--- The foot goes on to so many radii, below the ground, so that uneven ground doesn't show a gap.
local BELOW, DEPTH = 1.1, 0.16

local Shape = { LAKE = LAKE, LAKE_WIDE = LAKE_WIDE }

--- Unevenness around the mountain, about -1 to 1. It closes after a full circle.
local function uneven(seed: number, angle: number, wide: number, out: number): number
	local x, z = math.cos(angle) * wide, math.sin(angle) * wide
	return math.noise(seed + x, z, out) + 0.5 * math.noise(seed + 50 + 2.3 * x, 2.3 * z, 2 * out)
end

--- Height of the surface at a place, before it is made of flat faces.
function Shape.height(size: Size, seed: number, angle: number, out: number): number
	local rim = size.Height * (1 + RIM * uneven(seed + 11, angle, 1.7, 0))
	local crater = size.Crater
	if out < crater then
		local inside = math.clamp((out / crater - LAKE_WIDE) / (1 - LAKE_WIDE), 0, 1)
		return LAKE * size.Height - 1 + (rim - LAKE * size.Height + 1) * inside
	end
	local foot = size.Radius * (1 + FOOT * uneven(seed + 23, angle, 1.3, 0))
	local down = (out - crater) / (foot - crater)
	if down >= 1 then
		return -DEPTH * size.Height * math.min((down - 1) / (BELOW - 1), 1.5)
	end
	return rim * (1 - down) ^ CURVE
		+ size.Height
			* RIBS
			* 2
			* uneven(seed, angle, 3.1, 1.2 * out / size.Radius)
			* math.sin(math.pi * math.sqrt(down))
			* 0.6
end

function Shape.new(size: Size, seed: number, detail: Detail): Shape
	local random = Random.new(seed)
	local angles: { number } = {}
	for index = 1, detail.Sectors do
		angles[index] = (index - 1 + random:NextNumber(-0.22, 0.22)) / detail.Sectors * TAU
	end
	-- The lava, the rim, and circles that get further apart on the way down.
	local outs: { number } = { LAKE_WIDE * size.Crater, size.Crater }
	for index = 1, detail.Rings do
		local down = (index / detail.Rings) ^ 1.25
		table.insert(outs, size.Crater + (BELOW * size.Radius * 1.04 - size.Crater) * down)
	end
	local heights: { { number } } = {}
	local top = 0
	for ring, out in outs do
		heights[ring] = {}
		for sector, angle in angles do
			local height = Shape.height(size, seed, angle, out)
			heights[ring][sector] = height
			top = math.max(top, height)
		end
	end
	local function corner(ring: number, sector: number): Vector3
		local index = (sector - 1) % #angles + 1
		local angle, out = angles[index], outs[ring]
		return Vector3.new(math.cos(angle) * out, heights[ring][index], math.sin(angle) * out)
	end
	--- Which way a piece between two circles is folded.
	local function isFolded(ring: number, sector: number): boolean
		return (ring + sector) % 2 == 0
	end

	local faces: { Face } = {}
	for ring = 1, #outs - 1 do
		for sector = 1, #angles do
			local a, b = corner(ring, sector), corner(ring, sector + 1)
			local c, d = corner(ring + 1, sector), corner(ring + 1, sector + 1)
			if isFolded(ring, sector) then
				table.insert(faces, { A = a, B = b, C = c })
				table.insert(faces, { A = b, B = d, C = c })
			else
				table.insert(faces, { A = a, B = b, C = d })
				table.insert(faces, { A = a, B = d, C = c })
			end
		end
	end

	--- The point of a face above a place, if the place is in it.
	local function over(a: Vector3, b: Vector3, c: Vector3, x: number, z: number): number?
		local d = (b.Z - c.Z) * (a.X - c.X) + (c.X - b.X) * (a.Z - c.Z)
		if d == 0 then
			return nil
		end
		local u = ((b.Z - c.Z) * (x - c.X) + (c.X - b.X) * (z - c.Z)) / d
		local v = ((c.Z - a.Z) * (x - c.X) + (a.X - c.X) * (z - c.Z)) / d
		local w = 1 - u - v
		local most = -1e-4
		return if u >= most and v >= most and w >= most then u * a.Y + v * b.Y + w * c.Y else nil
	end

	local function at(angle: number, out: number): (Vector3, Vector3)
		local x, z = math.cos(angle) * out, math.sin(angle) * out
		if out <= outs[1] * math.cos(math.pi / #angles) then
			return Vector3.new(x, LAKE * size.Height, z), Vector3.yAxis
		end
		angle = (angle - angles[1]) % TAU + angles[1]
		local sector = #angles
		for index = 2, #angles do
			if angle < angles[index] then
				sector = index - 1
				break
			end
		end
		-- The sides of the circles are straight, so a place can be in the ring before the one of its distance.
		for ring = 1, #outs - 1 do
			if out > outs[ring + 1] + 1e-3 then
				continue
			end
			local a, b = corner(ring, sector), corner(ring, sector + 1)
			local c, d = corner(ring + 1, sector), corner(ring + 1, sector + 1)
			local first: { Vector3 }, second: { Vector3 }
			if isFolded(ring, sector) then
				first, second = { a, b, c }, { b, d, c }
			else
				first, second = { a, b, d }, { a, d, c }
			end
			for _, face: { Vector3 } in { first, second } do
				local height = over(face[1], face[2], face[3], x, z)
				if height then
					local normal: Vector3 = (face[2] - face[1]):Cross(face[3] - face[1])
					normal *= if normal.Y < 0 then -1 else 1
					return Vector3.new(x, height, z), normal.Unit
				end
			end
		end
		return Vector3.new(x, Shape.height(size, seed, angle, out), z), Vector3.yAxis
	end

	return { At = at, Faces = faces, Angles = angles, Outs = outs, Top = top }
end

return Shape
