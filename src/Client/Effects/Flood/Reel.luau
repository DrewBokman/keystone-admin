--!strict
--[[
	What being tumbled looks like from the inside: the view rolls over with the water, so that nobody can tell for a moment
	where up is, and sways until it is level again. Client/Shake adds the buffeting.

	The view is only tilted. Nobody loses where they were looking, and it is still for whoever asked for less motion, turned the
	shaking off or wears a headset.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)

--- Two of these can overlap for a moment, when one flood follows the other.
local RENDER_STEP, REST = "KeystoneReel", "Rest"
--- Degrees that the view tilts to the sides and up or down, and how often per second it does.
local TILT, NOD, BEATS = 34, 7, 0.42
--- How quickly it begins and calms down, per second.
local GRIPS, CALMS = 5, 2.2
local LEAST = 0.004

local count = 0

--- Returns what has to be told every frame how hard the player is being tumbled, from 0 to 1.
return function(scope: Scope.Scope): (strength: number) -> ()
	count += 1
	local name = `{RENDER_STEP}{count}`
	local rumble = Shake.Rumble(scope, "Buffet")
	local wanted, level, phase = 0, 0, 0
	local isBound = false
	--- The camera that is tilted right now, where it was and where that put it.
	local tilted: { Camera: Camera, Steady: CFrame, Tilted: CFrame }? = nil

	--- Takes the tilt out again, unless something else has moved the camera meanwhile. Roblox's camera scripts go on from where
	--- the camera looks, so without this each nod would be added to the one before.
	local function rest()
		local was = tilted
		tilted = nil
		if was and was.Camera.CFrame == was.Tilted then
			was.Camera.CFrame = was.Steady
		end
	end
	local function stop()
		if isBound then
			isBound = false
			RunService:UnbindFromRenderStep(name)
			RunService:UnbindFromRenderStep(name .. REST)
			rest()
		end
	end
	scope:Add(stop)

	--- After Roblox's camera scripts, which set the camera anew every frame.
	local function reel(dt: number)
		level += (wanted - level) * (1 - math.exp(
			-(if wanted > level then GRIPS else CALMS) * math.min(dt, 0.1)
		))
		if level < LEAST and wanted == 0 then
			level, phase = 0, 0
			stop()
			return
		end
		phase += dt
		local camera = Workspace.CurrentCamera
		local scale = Shake.GetScale()
		if not camera or scale <= 0 or camera.CameraType ~= Enum.CameraType.Custom then
			return
		end
		local turn = 2 * math.pi * BEATS * phase
		local side = math.sin(turn) + 0.35 * math.sin(2.3 * turn + 1) * math.min(phase, 1)
		local nod = math.sin(1.6 * turn)
		rest()
		local steady = camera.CFrame
		camera.CFrame = steady
			* CFrame.Angles(
				math.rad(NOD) * nod * level * scale,
				0,
				math.rad(TILT) * side / 1.35 * level * scale
			)
		-- The camera may keep it with fewer digits.
		tilted = { Camera = camera, Steady = steady, Tilted = camera.CFrame }
	end

	return function(strength)
		wanted = math.clamp(strength, 0, 1)
		rumble(0.8 * wanted)
		if wanted > 0 and not isBound then
			isBound = true
			-- After Client/Shake has put back what it did on top of this.
			RunService:BindToRenderStep(name .. REST, Enum.RenderPriority.First.Value + 1, rest)
			RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, reel)
		end
	end
end
