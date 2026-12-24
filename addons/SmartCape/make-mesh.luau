--!nocheck
--[[
	Writes Cape.glb, the mesh for Settings.Mesh, from the numbers in src/Shape.luau.

		lune run addons/SmartCape/make-mesh.luau          writes the file
		lune run addons/SmartCape/make-mesh.luau check    fails when it isn't what the numbers say

	It is glTF 2.0 with one mesh and one skin. A unit is a stud, and nothing is rotated or scaled.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Shape = require("./src/Shape")

local PATH = debug.info(1, "s"):gsub("[^/]+$", "") .. "Cape.glb"

local FLOAT, BYTE, SHORT = 5126, 5121, 5123

local views, accessors, parts = {}, {}, {}
local size = 0

--- Adds a list of numbers to the file and returns its index for the description.
local function add(kind, width, component, values, target, bounds)
	local bytes = if component == FLOAT then 4 elseif component == SHORT then 2 else 1
	local data = buffer.create(math.ceil(#values * bytes / 4) * 4)
	for index, value in values do
		local at = (index - 1) * bytes
		if component == FLOAT then
			buffer.writef32(data, at, value)
		elseif component == SHORT then
			buffer.writeu16(data, at, value)
		else
			buffer.writeu8(data, at, value)
		end
	end
	table.insert(views, { buffer = 0, byteOffset = size, byteLength = #values * bytes, target = target })
	size += buffer.len(data)
	table.insert(parts, data)
	local accessor = {
		bufferView = #views - 1,
		componentType = component,
		count = #values / width,
		type = kind,
	}
	if bounds then
		local low, high = table.create(width, math.huge), table.create(width, -math.huge)
		for index = 0, #values - 1 do
			-- As the file has it, which is less exact.
			local value = buffer.readf32(data, index * 4)
			low[index % width + 1] = math.min(low[index % width + 1], value)
			high[index % width + 1] = math.max(high[index % width + 1], value)
		end
		accessor.min, accessor.max = low, high
	end
	table.insert(accessors, accessor)
	return #accessors - 1
end

local function make(): string
	local mesh, bones = Shape.Mesh(), Shape.Bones()
	local positions, normals, uvs, joints, weights, indices, binds = {}, {}, {}, {}, {}, {}, {}
	for _, vertex in mesh.Vertices do
		for _, axis in { "x", "y", "z" } do
			table.insert(positions, vertex.Position[axis])
			table.insert(normals, vertex.Normal[axis])
		end
		table.insert(uvs, vertex.UV[1])
		table.insert(uvs, vertex.UV[2])
		for place = 1, 4 do
			table.insert(joints, (vertex.Bones[place] or 1) - 1)
			table.insert(weights, vertex.Weights[place] or 0)
		end
	end
	for _, triangle in mesh.Triangles do
		for _, corner in triangle do
			table.insert(indices, corner - 1)
		end
	end

	-- The first node is the mesh. Bones follow in their order, each placed relative to its parent.
	local nodes = { { name = "Cape", mesh = 0, skin = 0 } }
	local list = {}
	for index, bone in bones do
		local parent = bone.Parent and bones[bone.Parent]
		local offset = if parent then bone.Position - parent.Position else bone.Position
		nodes[index + 1] = { name = bone.Name, translation = { offset.x, offset.y, offset.z } }
		table.insert(list, index)
		if bone.Parent then
			local above = nodes[bone.Parent + 1]
			above.children = above.children or {}
			table.insert(above.children, index)
		end
		local at = bone.Position
		for _, value in { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -at.x, -at.y, -at.z, 1 } do
			table.insert(binds, value)
		end
	end

	local attributes = {
		POSITION = add("VEC3", 3, FLOAT, positions, 34962, true),
		NORMAL = add("VEC3", 3, FLOAT, normals, 34962),
		TEXCOORD_0 = add("VEC2", 2, FLOAT, uvs, 34962),
		JOINTS_0 = add("VEC4", 4, BYTE, joints, 34962),
		WEIGHTS_0 = add("VEC4", 4, FLOAT, weights, 34962),
	}
	local triangles = add("SCALAR", 1, SHORT, indices, 34963)
	local description = serde.encode("json", {
		asset = { version = "2.0", generator = "Keystone SmartCape" },
		scene = 0,
		scenes = { { nodes = { 0, 1 } } },
		nodes = nodes,
		meshes = {
			{
				name = "Cape",
				primitives = { { attributes = attributes, indices = triangles, material = 0 } },
			},
		},
		materials = {
			{ name = "Cape", pbrMetallicRoughness = { metallicFactor = 0, roughnessFactor = 0.9 } },
		},
		skins = {
			{
				inverseBindMatrices = add("MAT4", 16, FLOAT, binds),
				joints = list,
				skeleton = 1,
			},
		},
		bufferViews = views,
		accessors = accessors,
		buffers = { { byteLength = size } },
	})
	description ..= string.rep(" ", -#description % 4)

	local binary = buffer.create(size)
	local at = 0
	for _, part in parts do
		buffer.copy(binary, at, part)
		at += buffer.len(part)
	end
	return string.pack("<c4I4I4", "glTF", 2, 12 + 8 + #description + 8 + size)
		.. string.pack("<I4c4", #description, "JSON")
		.. description
		.. string.pack("<I4c4", size, "BIN\0")
		.. buffer.tostring(binary)
end

local file = make()
if process.args[1] == "check" then
	if not fs.isFile(PATH) or fs.readFile(PATH) ~= file then
		print("addons/SmartCape/Cape.glb is out of date. Run: lune run addons/SmartCape/make-mesh.luau")
		process.exit(1)
	end
else
	fs.writeFile(PATH, file)
	print(`{PATH}: {#file} bytes, {#Shape.Mesh().Triangles} triangles, {#Shape.Bones()} bones`)
end
