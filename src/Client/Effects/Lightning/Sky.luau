--!strict
--- Where this player looks from, and whether there is a roof above them.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

--- Studs above the camera in which a roof counts.
local ROOF = 200

local Sky = {}

--- The place of the camera, or another one while there is none.
function Sky.getEye(otherwise: Vector3): Vector3
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else otherwise
	-- Other scripts can put it nowhere for a moment.
	return if eye.Magnitude < math.huge then eye else otherwise
end

function Sky.isIndoors(): boolean
	local camera = Workspace.CurrentCamera
	local rays = RaycastParams.new()
	rays.RespectCanCollide = true
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = { (Players.LocalPlayer :: Player).Character :: any }
	return camera ~= nil and Workspace:Raycast(camera.CFrame.Position, Vector3.yAxis * ROOF, rays) ~= nil
end

return Sky
