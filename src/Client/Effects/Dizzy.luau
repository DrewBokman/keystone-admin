--!strict
--[[
	Lets the camera sway gently from side to side. Params: Seconds, over which it fades in and out.

	It only tilts, so the player still looks and aims where they want. Players who asked for less
	motion, in Roblox or in Keystone, don't see any of it, and neither do those with a headset.
]]

local RunService = game:GetService("RunService")
local VRService = game:GetService("VRService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Motion = require(Client.Theme.Motion)

local RENDER_STEP = "KeystoneDizzy"
--- Largest tilt in degrees, and seconds for one sway to both sides.
local TILT = 5
local PERIOD = 3.5
--- Seconds to fade in and out.
local FADE = 1.5

return function(params: { [string]: any }): () -> ()
	local seconds: number = params.Seconds
	local elapsed = 0

	-- After Roblox's camera scripts, which set the camera anew every frame and so undo the tilt.
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function(delta: number)
		elapsed += delta
		local camera = Workspace.CurrentCamera
		local isOff = Motion.Reduced:get() or VRService.VREnabled
		if isOff or camera.CameraType ~= Enum.CameraType.Custom then
			return
		end
		local strength = math.clamp(math.min(elapsed, seconds - elapsed) / FADE, 0, 1)
		local angle = math.rad(TILT) * strength * math.sin(elapsed / PERIOD * 2 * math.pi)
		camera.CFrame *= CFrame.Angles(0, 0, angle)
	end)

	return function()
		RunService:UnbindFromRenderStep(RENDER_STEP)
	end
end
