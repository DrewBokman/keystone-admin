--!strict
--[[
	What the camera sees, hears of the room around it, and feels: the light gets flat and grey while the wave comes, and
	under water everything is brown and blurred, with specks in it, light from above and bubbles when somebody falls in. The
	ground rolls ahead of the wave, and there is a blow when it gets here.

	The light and the haze of the game are left alone.
]]

local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
local WHITE = Look.WHITE
--- Studs from the wave in which the ground shakes, and how strongly right in front of it.
local FELT, ROLL = 420, 0.5
--- Seconds after which being in or out of the water has faded over.
local BLEND = 0.22
--- Studs under water in which it gets as dark as it gets.
local DEEP = 34
--- Studs around the camera in which there are specks and murk.
local ROOM = 44
--- Studs ahead of the camera at which murk is thickest, so that what is close is seen better than what is far away.
local FAR = 36
--- Seconds from when the wave gets to the camera, in which it runs over it.
local OVER = { From = -0.3, To = 0.75 }

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local tier, flood = stage.Tier, stage.Flood
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local blur: DepthOfFieldEffect
	local seenBy: Camera? = nil
	local roll = Shake.Rumble(scope, "Roll")
	local wet = 0
	local hasHit = stage.Since > 0
	local crest = Timeline.crest(flood)

	local room: BasePart = Kit.part(scope, "Part", {
		Name = "Murk",
		Transparency = 1,
		Size = Vector3.new(ROOM, 0.5 * ROOM, ROOM),
		Parent = stage.Base,
	})
	local haze: BasePart = Kit.part(scope, "Part", {
		Name = "Haze",
		Transparency = 1,
		Size = Vector3.new(1.2 * FAR, 0.6 * FAR, 1.2 * FAR),
		Parent = stage.Base,
	})
	local murk = Kit.emitter(scope, {
		Name = "Murk",
		Texture = Kit.SMOKE,
		Color = Look.MURK,
		Lifetime = NumberRange.new(2.5, 4),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		RotSpeed = NumberRange.new(-12, 12),
		Size = Kit.numbers({ 0, 19, 1, 30 }, 1, 0.3),
		Transparency = Kit.fade({ 0, 0, 0.25, 0.55, 0.75, 0.55, 1, 0 }),
		Parent = haze,
	})
	local specks = Kit.emitter(scope, {
		Name = "Specks",
		Texture = Kit.GLOW,
		Color = Look.SPECKS,
		Lifetime = NumberRange.new(2.5, 5),
		Speed = NumberRange.new(0.2, 1.4),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({ Kit.point(0, 0.14, 0.09), Kit.point(1, 0.14, 0.09) }),
		Transparency = Kit.fade({ 0, 0, 0.2, 0.8, 0.8, 0.8, 1, 0 }),
		Parent = room,
	})
	local bubbles = Kit.emitter(scope, {
		Name = "Bubbles",
		Texture = Kit.RING,
		Color = Look.SPECKS,
		LightEmission = 0.4,
		Lifetime = NumberRange.new(0.8, 1.8),
		Speed = NumberRange.new(2, 7),
		SpreadAngle = Vector2.new(70, 70),
		Acceleration = Vector3.new(0, 9, 0),
		Drag = 1.5,
		Size = NumberSequence.new({ Kit.point(0, 0.35, 0.25), Kit.point(1, 0.7, 0.45) }),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.8, 0.7, 0.5, 1, 0 }),
		Parent = room,
	})
	-- White water all around while the wave runs over the camera.
	local breaks = Kit.emitter(scope, {
		Name = "Breaks",
		Texture = Kit.SMOKE,
		Color = Look.WAKE,
		LockedToPart = true,
		Lifetime = NumberRange.new(0.35, 0.7),
		EmissionDirection = Enum.NormalId.Right,
		Speed = NumberRange.new(14, 34),
		SpreadAngle = Vector2.new(40, 40),
		RotSpeed = NumberRange.new(-160, 160),
		Size = Kit.numbers({ 0, 6, 1, 13 }, 1, 0.4),
		Transparency = Kit.fade({ 0, 0, 0.15, 0.95, 0.6, 0.7, 1, 0 }),
		Parent = room,
	})
	--- Light that falls through the waves, as bands along the way of the sun.
	local shafts: { { From: Attachment, To: Attachment, Beam: Beam, Seed: number } } = {}
	for index = 1, tier.Shafts do
		local from: Attachment = New(scope, "Attachment", { Parent = stage.Base })
		local to: Attachment = New(scope, "Attachment", { Parent = stage.Base })
		shafts[index] = {
			From = from,
			To = to,
			Seed = index * 17.3,
			Beam = New(scope, "Beam", {
				Name = "Light",
				Attachment0 = from,
				Attachment1 = to,
				Texture = Kit.GLOW,
				TextureMode = Enum.TextureMode.Stretch,
				TextureLength = 1,
				TextureSpeed = 0,
				FaceCamera = true,
				LightEmission = 1,
				LightInfluence = 0,
				Color = Look.SHAFT,
				Transparency = Kit.CLEAR,
				Segments = 1,
				Enabled = false,
				Parent = stage.Base,
			}),
		}
	end

	--- How the game's sounds sound, unless we changed that.
	local reverb: Enum.ReverbType? = nil
	local function setReverb(isUnder: boolean)
		if isUnder and not reverb then
			reverb = SoundService.AmbientReverb
			SoundService.AmbientReverb = Enum.ReverbType.UnderWater
		elseif not isUnder and reverb then
			-- The game may have chosen another one meanwhile.
			if SoundService.AmbientReverb == Enum.ReverbType.UnderWater then
				SoundService.AmbientReverb = reverb
			end
			reverb = nil
		end
	end
	scope:Add(function()
		setReverb(false)
	end)

	local wasUnder = false
	return function(camera, dt)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneFlood", Parent = camera })
			blur = New(
				lens,
				"DepthOfFieldEffect",
				{ Name = "KeystoneFloodBlur", Enabled = false, Parent = camera }
			)
		end
		local t = stage.T
		local isUnder = stage.Under > 0
		wet = math.clamp(wet + (if isUnder then 1 else -1) * dt / BLEND, 0, 1)
		setReverb(isUnder)
		local day = 1 - stage.Night
		local isFull = EffectRunner.Has("Fullbright")
		grade.Enabled = not isFull
		blur.Enabled = wet > 0 and not isFull and tier.Name ~= "low"

		local _, ebb = Timeline.times(flood)
		local gloom = smooth(1, Timeline.WARN + 4, t)
			* (1 - smooth(ebb, ebb + Timeline.DRAIN, t))
			* stage.Left
		local depth = math.clamp(stage.Under / DEEP, 0, 1)
		local dark = 0.12 + 0.88 * depth
		grade.TintColor = WHITE:Lerp(Look.GLOOM, 0.75 * gloom * day)
			:Lerp(Look.SHALLOW:Lerp(Look.DEEP, math.max(dark, stage.Night)), wet)
		grade.Brightness = -0.035 * gloom * day * (1 - wet) + 0.03 * wet * day
		-- Less contrast also lifts what is dark, and at night there is no light in the water that could do that.
		grade.Contrast = 0.05 * gloom * day * (1 - wet) - (0.1 + 0.32 * day) * wet
		grade.Saturation = -0.16 * gloom * day * (1 - wet) - 0.45 * wet
		-- The wave leans forward, so it is there a little before the water is.
		local isOver = stage.Since > OVER.From and stage.Since < OVER.To
		-- What it throws up reaches whoever looks at it from right above as well.
		local reaches = 1 - smooth(crest, 1.6 * crest + 6, stage.Eye.Y)
		-- There is nothing but white water and earth for a moment, so nobody sees what the wave is made of.
		local churn = reaches
			* stage.Left
			* smooth(-0.18, 0.02, stage.Since)
			* (1 - smooth(0.4, 1.1, stage.Since))
		if churn > 0 then
			grade.TintColor = grade.TintColor:Lerp(Look.CHURN:Lerp(Look.NIGHT_CHURN, stage.Night), churn)
			grade.Contrast += (-0.8 - grade.Contrast) * churn
			grade.Brightness *= 1 - churn
		end
		blur.FocusDistance = 0
		blur.InFocusRadius = 9 - 3 * depth
		blur.NearIntensity = 0
		blur.FarIntensity = 0.85 * wet

		local eye = camera.CFrame
		room.CFrame = CFrame.lookAlong(eye.Position + eye.LookVector * 0.55 * ROOM, stage.Frame.XVector)
		haze.CFrame = CFrame.lookAlong(eye.Position + eye.LookVector * FAR, stage.Frame.XVector)
		local isIn = isUnder and stage.Left > 0
		murk.Enabled, specks.Enabled = isIn, isIn
		murk.Rate = tier.Murk * stage.Strain
		specks.Rate = 5 * tier.Murk * stage.Strain
		local flow = stage.Frame.XVector * stage.Current * 0.35
		murk.Acceleration, specks.Acceleration = flow, flow * 0.6
		breaks.Enabled = isOver and reaches > 0 and stage.Left == 1
		breaks.Rate = 14 * tier.Murk * stage.Strain * reaches
		if isUnder and not wasUnder then
			murk:Emit(2 * tier.Murk)
			bubbles:Emit(4 * tier.Murk)
		elseif not isUnder and wasUnder then
			murk:Clear()
			specks:Clear()
			bubbles:Clear()
		end
		wasUnder = isUnder

		local sun = Lighting:GetSunDirection()
		local shines = if isUnder then wet * day * smooth(0.1, 0.5, sun.Y) * (1 - 0.7 * depth) else 0
		for index, shaft in shafts do
			shaft.Beam.Enabled = shines > 0.02
			if shines <= 0.02 then
				continue
			end
			-- They wander around the camera and come and go, each in its own time.
			local angle = index * 2.4 + 0.5 * math.noise(shaft.Seed, 0.1 * t)
			local out = 7 + 5 * (index % 3)
			local top = eye.Position + Vector3.new(math.cos(angle) * out, stage.Under, math.sin(angle) * out)
			shaft.From.WorldPosition = top
			shaft.To.WorldPosition = top - sun * (stage.Under + 16)
			local wide = 2.2 + 1.8 * math.noise(shaft.Seed + 40, 0.5 * t)
			shaft.Beam.Width0, shaft.Beam.Width1 = wide, 2.4 * wide
			local light = shines * math.clamp(0.5 + 1.1 * math.noise(shaft.Seed + 90, 0.45 * t), 0, 1)
			shaft.Beam.Transparency = Kit.fade({ 0, 0.34, 0.5, 0.2, 1, 0 }, light)
		end

		-- The wave is felt before it is here, and in the back of the crowd as well.
		local away = math.abs(Timeline.front(flood, stage.Eye.Z, t) - stage.Eye.X)
		local comes = smooth(0.5, Timeline.WARN + 2, t) * (1 - 0.85 * smooth(0, 9, stage.Since))
		local heavy = 0.7 + 0.5 * math.min(crest / 20, 1)
		roll(
			ROLL * comes * heavy * Shake.Falloff(away, 40, FELT) * stage.Left * (1 - smooth(ebb - 2, ebb, t))
		)
		if stage.Since > 0 and not hasHit then
			hasHit = true
			if stage.Since < 1 then
				-- Those who look from high up feel less of it.
				local over = math.max(stage.Eye.Y - crest, 0)
				Shake.Hit("Wave", {
					Place = eye.Position - stage.Frame.XVector * 4 - Vector3.new(0, over, 0),
					Strength = heavy * stage.Left,
					Owner = scope,
					IsHere = true,
				})
			end
		end
	end
end
