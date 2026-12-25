--!strict
--[[
	Shakes the camera, for what happens in the ground. It comes after the camera scripts and is taken out again before they
	run, or it would add up. The nuke and the tornado do the same between the two, so that each finds the camera as it left
	it.
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)

--- Studs and degrees at a strength of 1.
local STUDS, DEGREES = 0.55, 1.1
--- The strongest that is ever shown, however many things shake together.
local MOST = 1.4
--- Too weak to be felt.
local LEAST = 0.01

--- Asks every frame how strong it is, and returns nothing. Order keeps two that run at the same time apart: another one for
--- each show, above 11.
return function(scope: Scope.Scope, name: string, order: number, strength: (camera: Camera) -> number)
	-- In VR the view has to stay with the head.
	if UserInputService.VREnabled then
		return
	end
	local shaken: CFrame? = nil
	local steady = CFrame.identity
	local undoing, shaking = `{name}Unshake`, `{name}Shake`
	local function undo()
		local camera = Workspace.CurrentCamera
		if shaken and camera and camera.CFrame == shaken then
			camera.CFrame = steady
		end
		shaken = nil
	end
	RunService:BindToRenderStep(undoing, Enum.RenderPriority.Camera.Value - order, undo)
	RunService:BindToRenderStep(shaking, Enum.RenderPriority.Camera.Value + order, function()
		local camera = Workspace.CurrentCamera
		if not camera or Motion.Reduced:get() or EffectRunner.Has("Freecam") then
			return
		end
		local much = math.min(strength(camera), MOST)
		if much < LEAST then
			return
		end
		local now = os.clock()
		--- Slow heaves with a fast rattle on top.
		local function rattle(seed: number): number
			return 0.8 * math.noise(seed, now * 4.3) + 0.8 * math.noise(seed + 40, now * 11)
		end
		local turn = math.rad(DEGREES) * much
		steady = camera.CFrame
		camera.CFrame = steady
			* CFrame.new(Vector3.new(rattle(1), 1.3 * rattle(2), 0) * STUDS * much)
			* CFrame.Angles(turn * rattle(3), 0.5 * turn * rattle(5), turn * rattle(4))
		shaken = camera.CFrame
	end)
	scope:Add(function()
		RunService:UnbindFromRenderStep(undoing)
		RunService:UnbindFromRenderStep(shaking)
		undo()
	end)
end
