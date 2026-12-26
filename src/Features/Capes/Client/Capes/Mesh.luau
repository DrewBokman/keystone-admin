--!strict
--- The mesh that smooth capes on this device are copies of, once this device has it.

local Keystone = script.Parent.Parent.Parent.Parent.Parent
local CapePart = require("@Features/Capes/Shared/CapePart")
local Warn = require("@Client/Core/Warn")

--- Seconds after a failure before this device tries again.
local RETRY = 60

local Mesh = {}

local part: MeshPart? = nil
local isLoading = false
local nextTry = 0
local isTold = false

--- Returns the mesh, or nil until it is here. Asking is what loads it, so ask again. Costs next to nothing.
function Mesh.Get(): MeshPart?
	if part or isLoading or os.clock() < nextTry then
		return part
	end
	-- What the server found is only a sign that there is one: that it arrived doesn't mean that its content did.
	local found = Keystone:FindFirstChild("CapeMesh")
	if not found or not found:IsA("MeshPart") then
		return nil
	end
	isLoading = true
	task.spawn(function()
		local loaded, problem = CapePart.Load(found.MeshContent)
		part, isLoading, nextTry = loaded, false, os.clock() + RETRY
		if not loaded and not isTold then
			isTold = true
			Warn(`This device can't show the mesh of capes, so they are three strips here: {problem}`)
		end
	end)
	return part
end

return Mesh
