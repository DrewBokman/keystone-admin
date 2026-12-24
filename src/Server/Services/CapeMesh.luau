--!strict
--[[
	Gets the one mesh that every cape is a copy of: the uploaded one from Config.luau, or one made here from
	Shared/CapeShape. Devices copy it and give it bones, see Client/Capes/Cloth.

	Making it takes an EditableMesh, which only this server ever holds. It is turned into fixed content, which
	reaches devices like any other mesh, and destroyed. The content lasts as long as the part does.
]]

local AssetService = game:GetService("AssetService")
local MarketplaceService = game:GetService("MarketplaceService")

local Server = script.Parent.Parent
local CapePart = require(Server.Parent.Shared.CapePart)
local Settings = require(Server.Settings)
local Shape = require(Server.Parent.Shared.CapeShape)

--- Seconds after a failure before the next cape may try again.
local RETRY = 60

local CapeMesh = {}

local folder: Instance? = nil
--- Whether there is a mesh or it is being fetched, and when to try again otherwise.
local isBusy = false
local nextTry = 0
local isTold = false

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
			Virtual = false,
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

--- Fixed content with the shape, or nil and why. Raises when Roblox refuses. Yields.
local function bake(): (Content?, string?)
	local editable = AssetService:CreateEditableMesh()
	if not editable then
		return nil, "there is no memory left for it"
	end
	local ok, outcome, content = pcall(function()
		fill(editable)
		return AssetService:CreateDataModelContentAsync(Content.fromObject(editable))
	end)
	editable:Destroy()
	if not ok then
		error(outcome, 0)
	elseif outcome ~= Enum.CreateContentResult.Success then
		return nil, `Roblox answered {outcome.Name}`
	end
	return content, nil
end

--- The mesh made here, or nil, why, and what to do about it. Yields.
local function make(): (MeshPart?, string?, string?)
	local problem: string? = nil
	local ok, content = CapePart.Try(function()
		local made, why = bake()
		problem = why
		return made
	end)
	if not ok then
		return nil,
			tostring(content),
			'Turn on "Allow Mesh / Image APIs" in Experience Settings, Security. The owner of the experience has to '
				.. "be ID-verified for that"
	elseif not content then
		return nil, problem, nil
	end
	local part, why = CapePart.Load(content)
	return part, why, nil
end

--- What is wrong with the ID in Config.luau, for whoever put it there. Yields.
local function explain(id: number, problem: string): string
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Asset)
	end)
	if not ok then
		return `{id} can't be used: {problem}`
	elseif info.AssetTypeId == Enum.AssetType.Model.Value then
		return `{id} is the ID of a model, not of the mesh in it`
	elseif info.AssetTypeId ~= Enum.AssetType.Mesh.Value then
		return `{id} is not the ID of a mesh`
	end
	return `the mesh {id} can't be used. It has to be assets/Cape.glb, and shared with this experience: {problem}`
end

--- Gets the mesh one way or the other. Says it once when that isn't the way that Config.luau asks for. Yields.
local function get(id: number): MeshPart?
	local told: { string } = {}
	if id > 0 then
		local part, problem = CapePart.Load(Content.fromAssetId(id))
		if part then
			return part
		end
		table.insert(told, explain(id, problem :: string))
	end
	local part, problem, advice = make()
	if part and id == 0 then
		return part
	elseif part then
		table.insert(told, "The server made the mesh itself, so capes look right all the same")
	else
		table.insert(
			told,
			`The server couldn't make the mesh itself: {problem}. Until one of them works, capes are three strips `
				.. "that move like cloth"
		)
		if advice then
			table.insert(told, advice)
		end
	end
	if id > 0 then
		table.insert(
			told,
			"The right ID is the number in the MeshId of the MeshPart inside the imported model, not that of the model"
		)
	end
	if not isTold then
		isTold = true
		warn(`[Keystone] Config.CapeMesh: {table.concat(told, ". ")}. See docs/CAPES.md.`)
	end
	return part
end

--- Sets where devices find the mesh.
function CapeMesh.Start(replicated: Instance)
	folder = replicated
end

--- Gets the mesh when the first cape is put on. Until it is there devices show capes without it. If that fails,
--- a later cape tries again.
function CapeMesh.Prepare()
	if isBusy or os.clock() < nextTry then
		return
	end
	isBusy = true
	task.spawn(function()
		local mesh = get(Settings.CapeMesh)
		if mesh then
			mesh.Parent = folder
		else
			isBusy = false
			nextTry = os.clock() + RETRY
		end
	end)
end

return CapeMesh
