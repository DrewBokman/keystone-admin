--!strict
--- Jerks the character to the side once, as when the ground moves away under it. It sways, keeps standing and can walk on.

local Players = game:GetService("Players")

--- Radians per second that the body tips for each stud per second of the push. It rights itself.
local TIPS = 0.16

return function(params: { [string]: any }): () -> ()
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local push = params.Push
	if
		humanoid
		and humanoid.Health > 0
		and humanoid.FloorMaterial ~= Enum.Material.Air
		and root
		and root:IsA("BasePart")
		and typeof(push) == "Vector3"
	then
		root.AssemblyLinearVelocity += push
		-- The feet go with the ground, so the rest leans the other way.
		root.AssemblyAngularVelocity += (push :: Vector3):Cross(Vector3.yAxis) * TIPS
	end
	return function() end
end
