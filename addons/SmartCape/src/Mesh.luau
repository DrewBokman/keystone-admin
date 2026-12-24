--!strict
--[[
	Gets the one mesh that every cape is a copy of: the owner's uploaded one, or one made here from Shape.

	Making it takes an EditableMesh, which only this server ever holds. It is turned into fixed content, which
	reaches devices like any other mesh, and destroyed.
]]

local AssetService = game:GetService("AssetService")

local Shape = require(script.Parent.Shape)

local Mesh = {}

local function toVector3(value: vector): Vector3
	return Vector3.new(value.x, value.y, value.z)
end

--- Writes the shape into an EditableMesh.
local function fill(editable: EditableMesh)
	local mesh = Shape.Mesh()
	local bones: { number } = {}
	for index, bone in Shape.Bones() do
		bones[index] = editable:AddBone({
			Name = bone.Name,
			ParentId = if bone.Parent then bones[bone.Parent] else nil,
			CFrame = CFrame.new(toVector3(bone.Position)),
		})
	end
	local corners: { { Vertex: number, Normal: number, UV: number } } = {}
	for index, vertex in mesh.Vertices do
		local id = editable:AddVertex(toVector3(vertex.Position))
		local own: { number } = {}
		for place, bone in vertex.Bones do
			own[place] = bones[bone]
		end
		editable:SetVertexBones(id, own)
		editable:SetVertexBoneWeights(id, vertex.Weights)
		corners[index] = {
			Vertex = id,
			Normal = editable:AddNormal(toVector3(vertex.Normal)),
			UV = editable:AddUV(Vector2.new(vertex.UV[1], vertex.UV[2])),
		}
	end
	for _, triangle in mesh.Triangles do
		local a, b, c = corners[triangle[1]], corners[triangle[2]], corners[triangle[3]]
		local face = editable:AddTriangle(a.Vertex, b.Vertex, c.Vertex)
		editable:SetFaceNormals(face, { a.Normal, b.Normal, c.Normal })
		editable:SetFaceUVs(face, { a.UV, b.UV, c.UV })
	end
end

--- Fixed content with the shape, or an error.
local function bake(): Content
	local editable = AssetService:CreateEditableMesh()
	assert(editable, "there is no memory left for it")
	local ok, result = pcall(function()
		fill(editable)
		local outcome, content = AssetService:CreateDataModelContentAsync(Content.fromObject(editable))
		assert(outcome == Enum.CreateContentResult.Success, `Roblox answered {outcome.Name}`)
		return content
	end)
	editable:Destroy()
	if not ok then
		error(result, 0)
	end
	return result
end

--- A MeshPart of the content with a Bone for every joint in it.
local function build(content: Content): MeshPart
	local part = AssetService:CreateMeshPartAsync(content, {
		CollisionFidelity = Enum.CollisionFidelity.Box,
		RenderFidelity = Enum.RenderFidelity.Automatic,
	})
	assert(part.HasSkinnedMesh, "it has no bones")
	part.Name = "CapeMesh"
	part.Size = Vector3.new(Shape.Width, Shape.Height, Shape.Thickness)
	part.Material = Enum.Material.Fabric
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	part.Anchored = false
	local bones = Shape.Bones()
	local made: { Bone } = {}
	for index, bone in bones do
		local instance = Instance.new("Bone")
		instance.Name = bone.Name
		local parent = bone.Parent and bones[bone.Parent]
		instance.Position = toVector3(if parent then bone.Position - parent.Position else bone.Position)
		instance.Parent = if bone.Parent then made[bone.Parent] else part
		made[index] = instance
	end
	return part
end

--- The mesh, or nil and why there is none. Yields and never raises.
function Mesh.Get(id: number): (MeshPart?, string?)
	local problem: string? = nil
	if id > 0 then
		local ok, result = pcall(function()
			return build(Content.fromAssetId(id))
		end)
		if ok then
			return result, nil
		end
		problem = `The mesh {id} can't be used: {result}`
	end
	local ok, result = pcall(function()
		return build(bake())
	end)
	if ok then
		return result, problem
	end
	return nil, problem or `The mesh could not be made: {result}`
end

return Mesh
