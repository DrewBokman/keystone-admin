--!strict
--- Makes the character fall over once: forwards, or where Push goes, a Vector3 in studs per second. It gets up when the effect
--- ends.

local Players = game:GetService("Players")

local EffectRunner = require(script.Parent.Parent.EffectRunner)

--- Push while falling, forwards in studs per second and head first in radians per second.
local PUSH = 12
local TUMBLE = 7

return function(params: { [string]: any }): () -> ()
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return function() end
	end

	-- Flight lets go while someone falls, but only from the next frame on.
	if not EffectRunner.Has("Stun") then
		humanoid.PlatformStand = false
	end
	humanoid:ChangeState(Enum.HumanoidStateType.FallingDown)
	-- Head first, whichever way that is.
	local push, axis = root.CFrame.LookVector * PUSH, -root.CFrame.RightVector
	local given: Vector3 = params.Push or Vector3.zero
	local across = -given:Cross(Vector3.yAxis)
	if across.Magnitude > 0.1 then
		push, axis = given, across.Unit
	end
	root.AssemblyLinearVelocity += push
	root.AssemblyAngularVelocity = axis * TUMBLE

	return function()
		if humanoid:GetState() == Enum.HumanoidStateType.FallingDown then
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end
end
