--!strict
--[[
	The air around a volcano: it gets dim and grey under the ash, flakes of ash and embers come down, and the ground shakes.
	The light and the haze of the game are left alone. Under a roof nothing falls.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Quake = require(Client.Effects.Disaster.Quake)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
local WHITE, GLOOM, WARM = Look.WHITE, Look.GLOOM, Look.WARM
--- Studs in which ash falls, in radii of the foot, and in which the ground is felt to shake.
local ASHEN, FELT = 5, 9
--- Studs per second that a shake travels.
local WAVE = 700

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	isIndoors: () -> boolean
): (t: number, camera: Camera) -> ()
	local kind = stage.Kind
	local wane, sink = Timeline.times(kind)
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil
	local shaking = 0
	Quake(scope, "KeystoneVolcano", 13, function()
		return shaking
	end)

	local air: Part = Kit.part(scope, "Part", {
		Name = "Air",
		Transparency = 1,
		Size = Vector3.new(76, 1, 76),
		Position = stage.Origin,
		Parent = stage.Base,
	})
	local function flakes(properties: { [string]: any }): ParticleEmitter
		local emitter: ParticleEmitter = Kit.emitter(scope, properties)
		emitter.Texture = Kit.GLOW
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.SpreadAngle = Vector2.new(50, 50)
		emitter.Drag = 0.2
		emitter.Enabled = false
		emitter.Parent = air
		return emitter
	end
	local ash = flakes({
		Name = "Ash",
		Lifetime = NumberRange.new(5, 8),
		Speed = NumberRange.new(2, 5),
		Acceleration = stage.Wind * 1.4 + Vector3.new(0, -0.5, 0),
		Color = Look.FLAKES,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2, 0.1),
			NumberSequenceKeypoint.new(1, 0.2, 0.1),
		}),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.95, 0.85, 0.9, 1, 0 }),
	})
	local embers = flakes({
		Name = "Embers",
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3,
		Lifetime = NumberRange.new(4, 6),
		Speed = NumberRange.new(1, 4),
		Acceleration = stage.Wind * 1.4 + Vector3.new(0, -0.4, 0),
		Color = Kit.EMBERS,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2, 0.08),
			NumberSequenceKeypoint.new(1, 0.08),
		}),
		Transparency = Kit.fade({ 0, 0, 0.1, 1, 0.8, 0.8, 1, 0 }),
	})

	local frame, isInside = 0, false
	local rates: { [ParticleEmitter]: number } = {}
	local function setRate(emitter: ParticleEmitter, rate: number)
		rate = math.round(rate)
		if rates[emitter] ~= rate then
			rates[emitter] = rate
			emitter.Rate = rate
			emitter.Enabled = rate > 0
		end
	end
	return function(t, camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneVolcano", Parent = camera })
		end
		frame += 1
		if frame % 20 == 1 then
			isInside = isIndoors()
		end
		-- Fullbright promises to show everything.
		grade.Enabled = not EffectRunner.Has("Fullbright")
		local eye = camera.CFrame.Position
		local away = ((eye - stage.Origin) * Kit.LEVEL).Magnitude
		local come = smooth(Timeline.ERUPT, Timeline.ERUPT + 9, t)
			* (1 - smooth(wane + 3, sink + 4, t))
			* stage.Left
		local close = 1 - smooth(1.5 * kind.Radius, ASHEN * kind.Radius, away)
		local gloom = kind.Gloom * come * (0.45 + 0.55 * close)
		local day = 1 - stage.Night
		local warm = (0.3 + 0.7 * stage.Night) * close * math.min(stage.Power, 1)
		grade.TintColor = WHITE:Lerp(GLOOM, gloom * (0.4 + 0.6 * day)):Lerp(WARM, 0.5 * warm)
		grade.Brightness = -0.11 * gloom * day
		grade.Contrast = 0.09 * gloom * day
		grade.Saturation = -0.2 * gloom * day

		local falls = if isInside then 0 else come * close * stage.Tier.Flakes * stage.Strain
		setRate(ash, falls * kind.Gloom)
		setRate(embers, if stage.Reduced then 0 else 0.35 * falls * math.min(stage.Power, 1))
		air.Position = eye
			+ Vector3.new(0, 15, 0)
			+ camera.CFrame.LookVector * Kit.LEVEL * 24
			- stage.Wind * 10

		local near = math.clamp(1 - away / (FELT * kind.Radius), 0, 1) ^ 1.6
		local much = 0.62 * Timeline.tremor(kind, t)
		for _, burst in stage.Bursts do
			local since = t - burst.At - away / WAVE
			if since > 0 and since < 3 then
				much += (if burst.At == Timeline.ERUPT then 1 else 0.3) * burst.Power * math.exp(
					-since / 0.55
				)
			end
		end
		shaking = much * near * (0.75 + 0.25 * stage.Strength / 2) * stage.Left
	end
end
