--!strict
--[[
	Draws rain or snow around the camera, for this device only. Server/Commands/Weather.luau
	describes the params.

	Nothing falls under a roof. A layer over the picture makes it a little darker and greyer, so no
	property that lighting commands or the experience use is touched. The glow of a storm takes
	seconds to come and go, and is left out for players who asked for less motion.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

--- The part of the sky that it falls from, in studs, and how far above the camera that is.
local CLOUD_SIZE = Vector3.new(70, 1, 70)
local CLOUD_HEIGHT = 25
--- Studs above the camera in which a roof keeps it dry, and seconds between looks for one.
local ROOF_HEIGHT = 200
local ROOF_INTERVAL = 0.25
--- Roblox makes no more particles per second than this, and fewer on phones.
local MAX_RATE = 400
--- Part of them that is left on the lowest graphics quality.
local LOW_QUALITY = 0.4
--- Seconds in which the picture changes, and in which lightning comes and goes.
local FADE_SECONDS = 2
local GLOW_IN = 0.8
local GLOW_OUT = 1.8

local function fade(instance: Instance, seconds: number, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, TweenInfo.new(seconds, Enum.EasingStyle.Sine), goal)
	tween:Play()
	return tween
end

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	--- Fades out after everything else has ended.
	local remains = Scope.new()

	local layer: ColorCorrectionEffect = New(remains, "ColorCorrectionEffect", {
		Name = "KeystoneWeather",
		Parent = Lighting,
	})
	fade(layer, FADE_SECONDS, { Brightness = params.Brightness, Saturation = params.Saturation })

	local cloud: Part = New(remains, "Part", {
		Name = "KeystoneWeather",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Transparency = 1,
		Size = CLOUD_SIZE,
		Parent = Workspace,
	})
	local share = if Device.LowQuality:get() then LOW_QUALITY else 1
	local emitter: ParticleEmitter = New(remains, "ParticleEmitter", {
		Color = params.Color,
		Transparency = NumberSequence.new(params.Transparency :: number),
		LightInfluence = 0.8,
		Rate = math.min(params.Rate * share, MAX_RATE),
		Speed = NumberRange.new(params.Speed * 0.9, params.Speed * 1.1),
		Lifetime = NumberRange.new(params.Lifetime),
		Size = NumberSequence.new(params.Size :: number),
		Squash = NumberSequence.new(params.Stretch :: number),
		SpreadAngle = Vector2.new(params.Spread, params.Spread),
		Orientation = if params.Stretch > 0
			then Enum.ParticleOrientation.VelocityParallel
			else Enum.ParticleOrientation.FacingCamera,
		EmissionDirection = Enum.NormalId.Bottom,
		Enabled = false,
		Parent = cloud,
	})

	local tilt = CFrame.Angles(0, 0, math.rad(params.Wind))
	local function follow()
		cloud.CFrame = CFrame.new(Workspace.CurrentCamera.CFrame.Position)
			* tilt
			* CFrame.new(0, CLOUD_HEIGHT, 0)
	end
	follow()
	scope:Connect(RunService.PreRender, follow)

	local rayParams = RaycastParams.new()
	rayParams.RespectCanCollide = true
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	scope:Add(task.spawn(function()
		while true do
			rayParams.FilterDescendantsInstances = { Players.LocalPlayer.Character :: any }
			local camera = Workspace.CurrentCamera.CFrame.Position
			local roof = Workspace:Raycast(camera, Vector3.new(0, ROOF_HEIGHT, 0), rayParams)
			emitter.Enabled = roof == nil
			-- Fullbright promises to show everything.
			layer.Enabled = Players.LocalPlayer:GetAttribute("Keystone_Fullbright") ~= true
			task.wait(ROOF_INTERVAL)
		end
	end))

	if params.Glow then
		local pause: NumberRange = params.GlowPause
		local random = Random.new()
		scope:Add(task.spawn(function()
			while true do
				task.wait(random:NextNumber(pause.Min, pause.Max))
				if not Motion.Reduced:get() then
					fade(layer, GLOW_IN, { Brightness = params.Brightness + params.Glow })
					task.wait(GLOW_IN)
					fade(layer, GLOW_OUT, { Brightness = params.Brightness })
				end
			end
		end))
	end

	return function()
		scope:Destroy()
		-- What is in the air still comes down.
		emitter.Enabled = false
		fade(layer, FADE_SECONDS, { Brightness = 0, Saturation = 0 })
		remains:Delay(math.max(FADE_SECONDS, params.Lifetime), function()
			remains:Destroy()
		end)
	end
end
