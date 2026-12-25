--!strict
--[[
	The air during a shower: it gets dim and brownish from all the dust, the giant bathes everything in its light, embers
	drift past, and the ground shakes from what lands close by. The light and the haze of the game are left alone.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth
--- How strongly the ground trembles while the giant is about to land.
local TREMBLES = 0.28
local WHITE, GLOOM, GLARE = Look.WHITE, Look.GLOOM, Look.GLARED

return function(scope: Scope.Scope, stage: Stage.Stage): (t: number, camera: Camera) -> ()
	local kind = stage.Kind
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil

	--- The ground trembles while the giant comes down.
	local tremble = Shake.Rumble(scope, "Roll")

	local embers: ParticleEmitter? = nil
	local air: Part? = nil
	if kind.Gloom > 0.3 and not stage.Reduced then
		local holder: Part = Kit.part(scope, "Part", {
			Name = "Air",
			Transparency = 1,
			Size = Vector3.new(80, 1, 80),
			Position = stage.Origin,
			Parent = stage.Base,
		})
		air = holder
		embers = Kit.emitter(scope, {
			Name = "Embers",
			Texture = Kit.GLOW,
			EmissionDirection = Enum.NormalId.Bottom,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 3,
			Lifetime = NumberRange.new(4, 7),
			Speed = NumberRange.new(1, 4),
			SpreadAngle = Vector2.new(60, 60),
			Acceleration = stage.Wind * 0.25 + Vector3.new(0, -0.6, 0),
			Drag = 0.3,
			Size = Kit.numbers({ 0, 0.22, 1, 0.1 }, 1, 0.5),
			Color = Kit.EMBERS,
			Transparency = Kit.fade({ 0, 0, 0.1, 1, 0.8, 0.8, 1, 0 }),
			Enabled = false,
			Parent = holder,
		})
	end

	local rate = -1
	return function(t, camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneMeteors", Parent = camera })
		end
		-- Fullbright promises to show everything.
		grade.Enabled = not EffectRunner.Has("Fullbright")
		local over = Timeline.over(stage.Strength)
		local day = 1 - stage.Night
		local come = smooth(0, 6, t) * (1 - smooth(over - 8, over, t)) * stage.Left
		local dusty = kind.Gloom
			* smooth(6, 0.6 * kind.Seconds, t)
			* (1 - smooth(over - 12, over, t))
			* stage.Left
		local dusk = if kind.Rocks == 0 then 1 else 0.5 * (1 - dusty)
		local glare = stage.Glare * stage.Left
		grade.TintColor =
			WHITE:Lerp(Look.DUSK, 0.8 * dusk * come * day):Lerp(GLOOM, dusty):Lerp(GLARE, 0.8 * glare)
		grade.Brightness = -day * come * (0.14 * dusk + 0.09 * dusty) + 0.05 * glare
		grade.Contrast = 0.08 * come * dusk * day + 0.08 * dusty + 0.1 * glare
		grade.Saturation = -0.12 * dusty
		tremble(TREMBLES * glare)

		if embers and air then
			air.Position = camera.CFrame.Position
				+ Vector3.new(0, 14, 0)
				+ camera.CFrame.LookVector * Kit.LEVEL * 26
			-- Red light that is added to a blue sky would be pink.
			embers.LightEmission = 0.1 + 0.9 * stage.Night
			local wanted = math.round(stage.Tier.Smoke * 0.7 * dusty)
			if wanted ~= rate then
				rate = wanted
				embers.Rate = wanted
				embers.Enabled = wanted > 0
			end
		end
	end
end
