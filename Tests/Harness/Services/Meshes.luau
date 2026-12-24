--!nocheck
-- Meshes made by scripts, and the bones in them. They are only data: nothing here is drawn.
--
-- EditableMesh is refused, as in an experience that hasn't turned it on, unless options.editableApis is true.
-- With options.losesSkinning "everywhere" or "devices", meshes have no bones, or those that clients load.
-- options.meshes lists uploaded ones: { [assetId] = { skinned = true, size = Vector3 } }. Other IDs are refused.
-- Without it only the mesh of capes in Config.luau exists.
-- options.meshSeconds is how long a client takes to load one, and world.missingContent[uri] keeps it from that,
-- where "opaque" stands for content without an address.
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector3, CFrame, Content = Datatypes.Vector3, Datatypes.CFrame, Datatypes.Content
local throw = Context.throw

local UPLOADED = { [98160019514091] = { skinned = true, size = Vector3.new(2.24, 3.2, 0.2) } }

--- The mesh behind content that has no other name, weak because content is a plain value.
local baked = setmetatable({}, { __mode = "k" })

local function newMesh()
	return { next = 1, vertices = {}, normals = {}, uvs = {}, faces = {}, bones = {}, skins = {}, version = 0 }
end
local function meshOf(record)
	if not record.mesh then
		throw("The EditableMesh has been destroyed")
	end
	return record.mesh
end
local function add(record, kind, value)
	local mesh = meshOf(record)
	local id = mesh.next
	mesh.next += 1
	mesh.version += 1
	mesh[kind][id] = value
	return id
end
local function adder(kind)
	return function(record, _, value)
		return add(record, kind, value)
	end
end
local function keys(map)
	local list = {}
	for id in map do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end
local function lister(kind)
	return function(record)
		return keys(meshOf(record)[kind])
	end
end
local function faceSetter(field, kind)
	return function(record, _, id, ids)
		local mesh = meshOf(record)
		if not mesh.faces[id] then
			throw(`{id} is not a valid face id`)
		end
		for corner = 1, 3 do
			if mesh[kind][ids[corner]] == nil then
				throw(`{ids[corner]} is not a valid id`)
			end
		end
		mesh.faces[id][field] = table.clone(ids)
	end
end
local function skinOf(mesh, id)
	if not mesh.vertices[id] then
		throw(`{id} is not a valid vertex id`)
	end
	mesh.skins[id] = mesh.skins[id] or { bones = {}, weights = {} }
	return mesh.skins[id]
end

Instances.define("methods", "EditableMesh", {
	AddVertex = adder("vertices"),
	AddNormal = adder("normals"),
	AddUV = adder("uvs"),
	AddTriangle = function(record, _, a, b, c)
		local vertices = meshOf(record).vertices
		if not (vertices[a] and vertices[b] and vertices[c]) then
			throw("AddTriangle: invalid vertex id")
		end
		return add(record, "faces", { vertices = { a, b, c } })
	end,
	SetFaceNormals = faceSetter("normals", "normals"),
	SetFaceUVs = faceSetter("uvs", "uvs"),
	AddBone = function(record, _, properties)
		local mesh = meshOf(record)
		for _, bone in mesh.bones do
			if bone.name == properties.Name then
				throw(`A bone named {properties.Name} already exists`)
			end
		end
		if properties.ParentId ~= nil and not mesh.bones[properties.ParentId] then
			throw(`{properties.ParentId} is not a valid bone id`)
		end
		return add(record, "bones", {
			name = properties.Name,
			parent = properties.ParentId,
			cframe = properties.CFrame or CFrame.identity,
		})
	end,
	SetVertexBones = function(record, _, id, bones)
		local mesh = meshOf(record)
		if #bones > 4 then
			throw("A vertex can have at most 4 bones")
		end
		for _, bone in bones do
			if not mesh.bones[bone] then
				throw(`{bone} is not a valid bone id`)
			end
		end
		skinOf(mesh, id).bones = table.clone(bones)
	end,
	SetVertexBoneWeights = function(record, _, id, weights)
		local skin = skinOf(meshOf(record), id)
		if #weights ~= #skin.bones then
			throw("There must be as many weights as bones")
		end
		skin.weights = table.clone(weights)
	end,
	GetVertices = lister("vertices"),
	GetFaces = lister("faces"),
	GetBones = lister("bones"),
	GetPosition = function(record, _, id)
		return meshOf(record).vertices[id]
	end,
	GetBoneName = function(record, _, id)
		return meshOf(record).bones[id].name
	end,
	GetBoneCFrame = function(record, _, id)
		return meshOf(record).bones[id].cframe
	end,
	Destroy = function(record)
		if record.mesh then
			record.world.editableMeshes -= 1
		end
		record.mesh = nil
	end,
})

local function requireEditable(world)
	if world.options.editableApis ~= true then
		throw("EditableMesh and EditableImage are not enabled for this experience")
	end
end

local function sizeOf(mesh)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, position in mesh.vertices do
		low, high = low:Min(position), high:Max(position)
	end
	return high - low
end

Instances.define("methods", "AssetService", {
	CreateEditableMesh = function(_, world)
		requireEditable(world)
		local side = Context.side
		local record =
			Instances.create(world, "EditableMesh", if side and side.kind == "client" then side else nil)
		record.mesh = newMesh()
		world.editableMeshes += 1
		return record.proxy
	end,
	CreateDataModelContentAsync = function(_, world, content)
		requireEditable(world)
		local source = content.Object and Instances.record(content.Object)
		world:async("AssetService.CreateDataModelContentAsync")
		if world.options.storageFull then
			return Enum.CreateContentResult.StorageLimitExceeded, Content.none
		end
		local copy = Content.fromOpaque()
		baked[copy] = table.clone(meshOf(source))
		return Enum.CreateContentResult.Success, copy
	end,
	CreateMeshPartAsync = function(_, world, content)
		world:async("AssetService.CreateMeshPartAsync")
		local side = Context.side
		local isClient = side ~= nil and side.kind == "client"
		if isClient then
			world.scheduler:wait(world.options.meshSeconds or 0)
			if world.missingContent[content.Uri or "opaque"] then
				throw("CreateMeshPartAsync failed: the content can't be loaded")
			end
		end
		local mesh = baked[content]
		if not mesh and content.Object then
			mesh = meshOf(Instances.record(content.Object))
		elseif not mesh then
			local id = tonumber((tostring(content.Uri):match("%d+$")))
			local known = (world.options.meshes or UPLOADED)[id]
			if not known then
				throw("CreateMeshPartAsync failed: the asset is not a mesh or can't be accessed")
			end
			mesh = newMesh()
			mesh.bones = if known.skinned then { { name = "Joint", cframe = CFrame.identity } } else {}
			mesh.vertices = { (known.size or Vector3.one) / 2, (known.size or Vector3.one) / -2 }
		end
		local record = Instances.create(world, "MeshPart", if isClient then side else nil)
		record.props.MeshContent = content
		record.isLoadedByClient = isClient
		record.mesh = mesh
		record.props.Size = sizeOf(mesh)
		return record.proxy
	end,
})
Instances.define("getters", "MeshPart", {
	HasSkinnedMesh = function(record)
		local lost = record.world.options.losesSkinning
		-- What the server found out replicates, so it says nothing about the client.
		local isLost = lost == "everywhere" or lost == "devices" and record.isLoadedByClient
		return not isLost and record.mesh ~= nil and next(record.mesh.bones) ~= nil
	end,
	MeshSize = function(record)
		return if record.mesh then sizeOf(record.mesh) else Instances.read(record, "Size")
	end,
})

World.extend({
	setup = function(world)
		-- How many exist right now, for tests that look for forgotten ones.
		world.editableMeshes = 0
	end,
})

return nil
