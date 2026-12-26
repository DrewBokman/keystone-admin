--!strict
--- Which way a body looks and leans while a gadget moves it, without ever jumping from one to another.

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

export type Turn = {
	--- The next rotation, on the way to a facing and a lean. Way is level and as long as that is far, in radians.
	Step: (facing: Vector3, lean: Vector3, dt: number) -> CFrame,
}

--- How quickly it turns and leans, per second.
local TURNS, LEANS = 10, 7
local UP = Vector3.yAxis

local Turn = {}

--- Where the player looks with the mouse locked or in first person, or nil when their body is free to turn.
function Turn.Locked(): Vector3?
	if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
		return nil
	end
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector * Vector3.new(1, 0, 1) else Vector3.zero
	return if look.Magnitude > 0.05 then look.Unit else nil
end

function Turn.new(start: CFrame): Turn
	local look = start.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	local tilt = Vector3.zero
	return {
		Step = function(facing, lean, dt)
			if facing.Magnitude > 0.05 then
				local goal = math.atan2(-facing.X, -facing.Z)
				local left = (goal - yaw + math.pi) % (2 * math.pi) - math.pi
				yaw += left * math.min(TURNS * dt, 1)
			end
			tilt = tilt:Lerp(lean, math.min(LEANS * dt, 1))
			local rotation = CFrame.Angles(0, yaw, 0)
			if tilt.Magnitude > 1e-3 then
				-- Around the axis that takes the head over to that side.
				rotation = CFrame.fromAxisAngle(UP:Cross(tilt).Unit, tilt.Magnitude) * rotation
			end
			return rotation
		end,
	}
end

return Turn
