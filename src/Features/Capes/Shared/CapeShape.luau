--!strict
--[[
	The form of the cape: where its bones are and the mesh around them, in studs for a body of normal size.
	The server builds the mesh from this, scripts/cape-mesh.luau writes the same into assets/Cape.glb, and devices
	make the bones by it, so all three always agree.

	The mesh hangs from y = HEIGHT / 2 to -HEIGHT / 2 with the back of the wearer towards -Z. Its box is centred
	on the origin, because Roblox places a MeshPart by the middle of its mesh.
]]

--- The columns of bones, from left to right, and the rows below the fixed top edge.
local COLUMNS, ROWS = 3, 4
local MIDDLE = 2
local HEIGHT = 3.2
--- Half the width at the shoulders and at the hem.
local TOP, HEM = 0.95, 1.12
--- Squares of the mesh from side to side and from top to bottom, on each of its two faces.
local ACROSS, DOWN = 10, 8
local THICKNESS = 0.05
--- Folds: how deep they are at the hem and how many there are. ACROSS has four squares for each.
local FOLD, FOLDS = 0.075, 2.5

export type Bone = {
	Name: string,
	Position: vector,
	--- Index of the bone it hangs on.
	Parent: number?,
}
export type Vertex = {
	Position: vector,
	Normal: vector,
	UV: { number },
	--- Up to four bones by index, and how much each moves the point. Weights add up to 1.
	Bones: { number },
	Weights: { number },
}
export type Mesh = { Vertices: { Vertex }, Triangles: { { number } } }

local Shape = {
	Columns = COLUMNS,
	Rows = ROWS,
	Middle = MIDDLE,
	Height = HEIGHT,
	Width = HEM * 2,
	Thickness = THICKNESS + 2 * FOLD,
}

--- Half the width at a distance from the top, from 0 at the shoulders to 1 at the hem.
local function halfWidth(down: number): number
	return TOP + (HEM - TOP) * down
end

--- Where a bone is while the cape hangs straight. Row 0 is the top edge.
function Shape.Rest(row: number, column: number): vector
	local down = row / ROWS
	return vector.create((column - MIDDLE) * halfWidth(down), HEIGHT / 2 - HEIGHT * down, 0)
end

--- Name of a bone. MeshParts in one character share bones of the same name, so these have to be special.
function Shape.BoneName(row: number, column: number): string
	return if row == 0 then "KeystoneCape_Top" else `KeystoneCape_{row}_{column}`
end

--- Index of a bone in the list of Shape.Bones. The middle one of a row comes before those that hang on it.
local function boneIndex(row: number, column: number): number
	local place = if column == MIDDLE then 1 elseif column < MIDDLE then column + 1 else column
	return if row == 0 then 1 else 1 + (row - 1) * COLUMNS + place
end
Shape.BoneIndex = boneIndex

--- Every bone. The top edge has one that never moves. The bones at the sides hang on the one in the middle
--- of their row, so that moving four bones moves the whole cape.
function Shape.Bones(): { Bone }
	local bones: { Bone } = { { Name = Shape.BoneName(0, MIDDLE), Position = Shape.Rest(0, MIDDLE) } }
	for row = 1, ROWS do
		for column = 1, COLUMNS do
			bones[boneIndex(row, column)] = {
				Name = Shape.BoneName(row, column),
				Position = Shape.Rest(row, column),
				Parent = if column == MIDDLE then 1 else boneIndex(row, MIDDLE),
			}
		end
	end
	return bones
end

--- The bones around a point and how much each counts, as neighbours in a grid.
local function weigh(across: number, down: number): ({ number }, { number })
	local row, column = down * ROWS, 1 + across * (COLUMNS - 1)
	local upper, left = math.min(math.floor(row), ROWS - 1), math.min(math.floor(column), COLUMNS - 1)
	local below, right = row - upper, column - left
	local shares: { [number]: number } = {}
	for _, corner in
		{
			{ upper, left, (1 - below) * (1 - right) },
			{ upper, left + 1, (1 - below) * right },
			{ upper + 1, left, below * (1 - right) },
			{ upper + 1, left + 1, below * right },
		}
	do
		if corner[3] > 1e-6 then
			local bone = boneIndex(corner[1], corner[2])
			shares[bone] = (shares[bone] or 0) + corner[3]
		end
	end
	local bones: { number } = {}
	for bone in shares do
		table.insert(bones, bone)
	end
	table.sort(bones)
	local weights: { number } = {}
	for _, bone in bones do
		table.insert(weights, shares[bone])
	end
	return bones, weights
end

--- The middle of the cloth at a point, without its thickness. Folds grow towards the hem.
local function sheet(across: number, down: number): vector
	local depth = FOLD * (0.15 + 0.85 * down) * math.cos((across - 0.5) * FOLDS * 2 * math.pi)
	return vector.create((across - 0.5) * 2 * halfWidth(down), HEIGHT / 2 - HEIGHT * down, depth)
end

--- The whole mesh: two faces and the edge between them.
function Shape.Mesh(): Mesh
	local vertices: { Vertex } = {}
	local triangles: { { number } } = {}

	local function add(across: number, down: number, side: number, normal: vector): number
		local slope = 1e-3
		local along = sheet(across + slope, down) - sheet(across - slope, down)
		local up = sheet(across, down - slope) - sheet(across, down + slope)
		local out = vector.normalize(vector.cross(along, up))
		local bones, weights = weigh(across, down)
		table.insert(vertices, {
			Position = sheet(across, down) + vector.create(0, 0, side * THICKNESS / 2),
			Normal = if vector.magnitude(normal) > 0 then normal else out * side,
			UV = { across, down },
			Bones = bones,
			Weights = weights,
		})
		return #vertices
	end
	--- Two triangles, listed counterclockwise as seen from outside.
	local function square(a: number, b: number, c: number, d: number)
		table.insert(triangles, { a, b, c })
		table.insert(triangles, { a, c, d })
	end

	for _, side in { 1, -1 } do
		local first = #vertices + 1
		for row = 0, DOWN do
			for column = 0, ACROSS do
				add(column / ACROSS, row / DOWN, side, vector.zero)
			end
		end
		for row = 0, DOWN - 1 do
			for column = 0, ACROSS - 1 do
				local topLeft = first + row * (ACROSS + 1) + column
				local bottomLeft = topLeft + ACROSS + 1
				if side == 1 then
					square(topLeft, bottomLeft, bottomLeft + 1, topLeft + 1)
				else
					square(topLeft, topLeft + 1, bottomLeft + 1, bottomLeft)
				end
			end
		end
	end

	-- The edge, all the way around, with corners of its own so that it stays sharp.
	local function rim(points: { { number } }, normal: vector)
		for index = 1, #points - 1 do
			local from, to = points[index], points[index + 1]
			local a, b = add(from[1], from[2], 1, normal), add(to[1], to[2], 1, normal)
			local c, d = add(to[1], to[2], -1, normal), add(from[1], from[2], -1, normal)
			square(a, d, c, b)
		end
	end
	local top: { { number } }, hem: { { number } }, left: { { number } }, right: { { number } } =
		{}, {}, {}, {}
	for column = 0, ACROSS do
		table.insert(top, { 1 - column / ACROSS, 0 })
		table.insert(hem, { column / ACROSS, 1 })
	end
	for row = 0, DOWN do
		table.insert(left, { 0, row / DOWN })
		table.insert(right, { 1, 1 - row / DOWN })
	end
	rim(top, vector.create(0, 1, 0))
	rim(hem, vector.create(0, -1, 0))
	rim(left, vector.create(-1, 0, 0))
	rim(right, vector.create(1, 0, 0))
	return { Vertices = vertices, Triangles = triangles }
end

return Shape
