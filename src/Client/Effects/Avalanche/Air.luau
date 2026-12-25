--!strict
--[[
	What the camera sees and feels of it: the ground trembles before anything is there, the air that the snow pushes ahead whips
	powder past, everything turns white while the cloud runs over, and clears up again within some seconds. The white comes
	and goes once and slowly enough that it is no flash.

	The light and the haze of the game are left alone.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local FrontRun = require(Client.Parent.Shared.FrontRun)
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(Client.Effects.Flood.Stage)
local Timeline = require(Client.Parent.Shared.AvalancheTimeline)

local smooth = FloodTimeline.smooth
local WHITE = require(script.Parent.Look).WHITE
--- Studs in which the ground shakes, and how strongly right in front of it.
local FELT, ROLL = 420, 0.55
--- Seconds in which the cloud is as thick as it gets where somebody is, and after which it is gone there.
local THICK, CLEARS = 2.5, 8
--- How white it gets, and with less motion.
local WHITENS, CALM = 0.86, 0.6
--- How quickly that follows, per second, at most.
local FOLLOWS = 3.2
--- Flakes per second around the camera.
local FLAKES: { [string]: number } = { low = 26, medium = 55, high = 90 }

return function(scope: Scope.Scope, stage: Stage.Stage, run: FrontRun.Run): (camera: Camera, dt: number) -> ()
	local surge, Look, frame, name = stage.Surge, stage.Look, stage.Frame, stage.Tier.Name
	local ground = surge.Ground :: (number, number) -> number
	local high = Timeline.CLOUD * surge.Crest
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil
	local roll = Shake.Rumble(scope, "Roll")
	local tremble = Shake.Rumble(scope, "Tremble")
	local white = 0
	local hasHit = stage.Since > 0
	local hasBlown = surge.Since(stage.Eye.X, stage.Eye.Z, stage.T + surge.Gust) > 0

	local room: BasePart = Kit.part(scope, "Part", {
		Name = "Flurry",
		Transparency = 1,
		Size = Vector3.new(4, 26, 46),
		Parent = stage.Base,
	})
	-- Powder that the air whips past.
	local flakes = Kit.emitter(scope, {
		Name = "Flakes",
		Texture = Kit.GLOW,
		Color = Look.FLURRY,
		EmissionDirection = Enum.NormalId.Right,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Speed = NumberRange.new(55, 95),
		SpreadAngle = Vector2.new(9, 9),
		Lifetime = NumberRange.new(0.5, 0.9),
		Size = NumberSequence.new({ Kit.point(0, 0.22, 0.14), Kit.point(1, 0.22, 0.14) }),
		Squash = Kit.numbers({ 0, -1.2, 1, -1.2 }),
		Transparency = Kit.fade({ 0, 0, 0.2, 0.85, 0.8, 0.7, 1, 0 }),
		Parent = room,
	})
	local gusts = Kit.emitter(scope, {
		Name = "Gusts",
		Texture = Kit.SMOKE,
		Color = Look.FLURRY,
		EmissionDirection = Enum.NormalId.Right,
		Speed = NumberRange.new(30, 60),
		SpreadAngle = Vector2.new(14, 14),
		Lifetime = NumberRange.new(0.7, 1.3),
		RotSpeed = NumberRange.new(-60, 60),
		Size = Kit.numbers({ 0, 7, 1, 17 }, 1, 0.3),
		Transparency = Kit.fade({ 0, 0, 0.3, 0.3, 0.6, 0.22, 1, 0 }),
		Parent = room,
	})

	return function(camera, dt)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneAvalanche", Parent = camera })
		end
		local t, eye = stage.T, stage.Eye
		local at = surge.At(eye.X, eye.Z).Crest :: number
		local beside = at / surge.Crest
		local over = eye.Y - ground(eye.X, eye.Z)
		-- How far into the cloud the camera is: not from beside it or from above.
		local reaches = smooth(0.02, 0.25, beside) * (1 - smooth(0.55 * high, 1.15 * high, over)) * stage.Left
		local since = surge.Since(eye.X, eye.Z, t)
		local ahead = surge.Since(eye.X, eye.Z, t + surge.Gust)
		-- When the snow stops, the powder comes down.
		local clears =
			math.min(1 - smooth(THICK, CLEARS, since), 1 - 0.85 * smooth(run.Stops, run.Stops + 4, t))
		local wanted = reaches
			* (if since > 0 then clears else 0.7 * smooth(0, surge.Gust, ahead))
			* (if stage.Reduced then CALM else 1)
		white += (wanted - white) * (1 - math.exp(-FOLLOWS * math.min(dt, 0.1)))
		if t > surge.Gone or white < 0.004 and wanted == 0 then
			white = 0
		end
		local much = WHITENS * white
		grade.Enabled = much > 0 and not EffectRunner.Has("Fullbright")
		local day = 1 - stage.Night
		grade.TintColor = WHITE:Lerp(Look.WHITE_OUT:Lerp(Look.NIGHT_OUT, stage.Night), much)
		grade.Contrast = -0.78 * much
		grade.Brightness = 0.3 * much * day
		grade.Saturation = -0.6 * much

		room.CFrame =
			CFrame.fromMatrix(camera.CFrame.Position - frame.XVector * 30, frame.XVector, Vector3.yAxis)
		local blows = reaches * smooth(-0.2, 0.3, ahead) * (1 - smooth(2, 4.5, since)) * stage.Strain
		flakes.Enabled, gusts.Enabled = blows > 0.02, blows > 0.02
		flakes.Rate = FLAKES[name] * blows
		gusts.Rate = 0.16 * FLAKES[name] * blows

		-- It is felt long before it is here.
		local away = math.abs(surge.Front(eye.Z, t) - eye.X)
		local speed = smooth(4, 26, run.Speed(t))
		local heavy = 0.6 + 0.5 * math.min(surge.Crest / 20, 1)
		local near = Shake.Falloff(away, 40, FELT) * (0.35 + 0.65 * smooth(0, 0.2, beside))
		roll(ROLL * speed * heavy * near * stage.Left * (1 - 0.8 * smooth(0, 6, since)))
		-- The slab breaks.
		tremble(
			0.3
				* smooth(Timeline.CRACKS, surge.Warn, t)
				* (1 - smooth(surge.Warn, surge.Warn + 2, t))
				* stage.Left
		)
		if not hasBlown and ahead > 0 then
			hasBlown = true
			if ahead < 1 and reaches > 0.1 then
				Shake.Hit(
					"Crash",
					{ Way = frame.XVector, Strength = 0.3 * reaches, IsHere = true, Owner = scope }
				)
			end
		end
		if not hasHit and since > 0 then
			hasHit = true
			if since < 1 and stage.Left == 1 then
				Shake.Hit("Wave", {
					Place = camera.CFrame.Position
						- frame.XVector * 4
						- Vector3.new(0, math.max(over - high, 0), 0),
					Strength = 0.8 * heavy * math.min(1.3 * beside, 1),
					Owner = scope,
					IsHere = true,
				})
			end
		end
	end
end
