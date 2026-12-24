--!strict
--[[
	Turns mesh content into the part that capes are copies of, or says why it can't be one. The server does that
	to find out whether a mesh is any good, and each device again, because only its own part shows whether the
	mesh with its bones has got there.
]]

local AssetService = game:GetService("AssetService")

local Shape = require(script.Parent.CapeShape)

--- How often something is tried that Roblox may refuse for a moment, and seconds between two tries.
local TRIES, PAUSE = 3, 1.5
--- How much the proportions of a mesh may differ from those of the cape. Any size will do.
local TOLERANCE = 1.05
--- Longest wait for Roblox to say that a loaded mesh has bones, in seconds. It normally says so at once.
local LONGEST_WAIT = 3

local CapePart = {}

--- Calls something up to three times until it raises no error. Returns like pcall. Yields.
function CapePart.Try<T>(work: () -> T): (boolean, any)
	for _ = 2, TRIES do
		local ok, result = pcall(work)
		if ok then
			return true, result
		end
		task.wait(PAUSE)
	end
	return pcall(work)
end

--- Loads a mesh. Returns nil and why when it can't be a cape. Yields.
function CapePart.Load(content: Content): (MeshPart?, string?)
	local ok, result = CapePart.Try(function()
		return AssetService:CreateMeshPartAsync(content, {
			CollisionFidelity = Enum.CollisionFidelity.Box,
			-- Meshes with bones have no levels of detail.
			RenderFidelity = Enum.RenderFidelity.Precise,
		})
	end)
	if not ok then
		return nil, tostring(result)
	end
	local part: MeshPart = result
	local waited = 0
	while not part.HasSkinnedMesh do
		if waited >= LONGEST_WAIT then
			return nil, "it has no bones"
		end
		waited += task.wait()
	end
	local size = Vector3.new(Shape.Width, Shape.Height, Shape.Thickness)
	local ratio = part.MeshSize / size
	if math.max(ratio.X, ratio.Y, ratio.Z) > TOLERANCE * math.min(ratio.X, ratio.Y, ratio.Z) then
		return nil, "it is another shape"
	end
	part.Name = "CapeMesh"
	part.Size = size
	part.Material = Enum.Material.Fabric
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	part.Anchored = false
	return part, nil
end

return CapePart
