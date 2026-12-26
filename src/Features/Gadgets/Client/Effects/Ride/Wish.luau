--!strict
--- Where the player wants to go, level, in the world, and at most 1 long. Nothing while a camera that flies has the controls.

local Workspace = game:GetService("Workspace")

local MoveInput = require("@Client/MoveInput")

return function(humanoid: Humanoid): Vector3
	local camera = Workspace.CurrentCamera
	if not camera or MoveInput.IsTaken() then
		return Vector3.zero
	end
	local move = MoveInput.GetMove(humanoid)
	local right = camera.CFrame.RightVector * Vector3.new(1, 0, 1)
	if right.Magnitude < 0.05 then
		return Vector3.zero
	end
	right = right.Unit
	-- Z is backwards in what MoveInput says.
	local wish = right * move.X + right:Cross(Vector3.yAxis) * move.Z
	return if wish.Magnitude > 1 then wish.Unit else wish
end
