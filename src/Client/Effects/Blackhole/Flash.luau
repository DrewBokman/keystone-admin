--!strict
--[[
	Its end. The smaller a black hole gets the hotter it is and the faster it shrinks, so it falls in, light and dust rush after it,
	there is a moment of nothing, and then all that is left comes out at once: one flash, a ring that runs outwards, dust over
	the ground, sparks, and a shell of glowing gas that cools and thins out.

	The flash asks Flashes whether there may be one. If not, or with less motion, it only glows up softly.
]]

local Client = script.Parent.Parent.Parent
local Flashes = require(Client.Effects.Lightning.Flashes)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

--- Studs across the flash and the ring at their largest, and how bright a soft one is.
local LARGE, RING, SOFT = 150, 330, 0.22
--- Sparks and puffs of dust on a device that shows all of it.
local SPARKS, PUFFS, RUSH = 150, 48, 90
--- Threads of gas that are left, and softer clouds between them.
local SHREDS, VEIL = 84, 14
--- Seconds after which nobody who joins gets to see it.
local LATE = 0.5
--- How bright the ground gets, and for how many seconds.
local LAMP, LAMP_SECONDS = 9, 1.1
--- How much of that is left as an afterglow, and for how many seconds.
local GLOWS, GLOWS_SECONDS = 0.16, 0.8 * Timeline.AFTER

return function(scope: Scope.Scope, live: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local scale, tier = stage.Scale, stage.Tier
	local falls, flash = Timeline.times(stage.Seconds)
	local middle: Attachment = New(scope, "Attachment", { Parent = stage.Base })
	middle.WorldPosition = stage.Middle
	local lamp: PointLight = New(scope, "PointLight", {
		Color = Look.RING,
		Range = 60,
		Brightness = 0,
		Parent = middle,
	})

	local shell: Part = Kit.part(scope, "Part", {
		Name = "Rush",
		Transparency = 1,
		Size = Vector3.one * 90 * scale,
		Position = stage.Middle,
		Parent = stage.Base,
	})
	--- What rushes in while it falls: threads that point at the middle.
	local rush = Kit.emitter(scope, {
		Name = "Rush",
		Texture = Kit.SPARK,
		LightEmission = 1,
		LightInfluence = 0,
		Color = Kit.color(Look.gas(0.75, 1)),
		Size = Kit.numbers({ 0, 0.6, 1, 0.15 }, scale, 0.3),
		Transparency = Kit.fade({ 0, 0, 0.3, 0.7, 1, 1 }),
		Lifetime = NumberRange.new(0.5, 0.65),
		Speed = NumberRange.new(70 * scale, 90 * scale),
		Shape = Enum.ParticleEmitterShape.Sphere,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = NumberSequence.new(-2.2),
		Rotation = NumberRange.new(0),
		Parent = shell,
	})
	local burst: ParticleEmitter = Kit.light(scope, {
		Name = "Burst",
		Color = Kit.colors({ 0, Look.WHITE, 0.3, Look.RING, 1, Look.gas(0.3, 1) }),
		ZOffset = 12,
		Parent = middle,
	})
	--- The glare of something too bright to look at, flat and wide.
	local glare: ParticleEmitter = Kit.light(scope, {
		Name = "Glare",
		Color = Kit.color(Look.RING),
		Lifetime = NumberRange.new(0.32),
		Size = Kit.numbers({ 0, 0.12, 0.25, 0.4, 1, 0.3 }, LARGE * scale),
		Squash = NumberSequence.new(-2),
		Transparency = Kit.fade({ 0, 0.8, 0.3, 0.6, 1, 0 }),
		ZOffset = 13,
		Parent = middle,
	})
	local ring: ParticleEmitter = Kit.light(scope, {
		Name = "Shock",
		Texture = Kit.RING,
		Color = Kit.colors({ 0, Look.WHITE, 0.4, Look.RING, 1, Look.gas(0.6, 1) }),
		Parent = middle,
	})
	--- What it throws out: threads of light that slow down, shrink to sparks and sink.
	local sparks = Kit.emitter(scope, {
		Name = "Sparks",
		Texture = Kit.SPARK,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 2,
		Color = Kit.colors({
			0,
			Look.RING,
			0.12,
			Look.gas(0.68, 1),
			0.5,
			Look.gas(0.45, 1),
			1,
			Look.gas(0.2, 1),
		}),
		Size = Kit.numbers({ 0, 2.4, 0.2, 1.5, 1, 0.25 }, scale, 0.15),
		Transparency = Kit.fade({ 0, 1, 0.5, 0.8, 1, 0 }),
		Lifetime = NumberRange.new(1.8, 0.9 * Timeline.AFTER),
		Speed = NumberRange.new(30 * scale, 170 * scale),
		SpreadAngle = Vector2.new(180, 180),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = Kit.numbers({ 0, -2.6, 0.25, -1.2, 0.6, 0, 1, 0 }),
		Rotation = NumberRange.new(0),
		Drag = 1.9,
		Acceleration = Vector3.new(0, -7, 0),
		Parent = middle,
	})
	--- The gas that is left of the disk: a shell of threads that runs outwards, cools, and hangs there for a while.
	local shreds = Kit.emitter(scope, {
		Name = "Shreds",
		Texture = Kit.SMOKE,
		LightInfluence = 0,
		Size = Kit.numbers({ 0, 7, 0.2, 19, 1, 34 }, scale, 0.35),
		Lifetime = NumberRange.new(2.8, 0.85 * Timeline.AFTER),
		Speed = NumberRange.new(38 * scale, 128 * scale),
		SpreadAngle = Vector2.new(180, 180),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = Kit.numbers({ 0, -1.1, 0.25, -0.5, 1, -0.15 }, 1, 0.25),
		Rotation = NumberRange.new(0),
		Drag = 2.4,
		Parent = middle,
	})
	--- Finer gas between them, which hides that they are single ones.
	local veil = Kit.emitter(scope, {
		Name = "Veil",
		Texture = Kit.GLOW,
		LightInfluence = 0,
		Size = Kit.numbers({ 0, 20, 0.3, 62, 1, 96 }, scale, 0.15),
		Lifetime = NumberRange.new(3.2, 0.8 * Timeline.AFTER),
		Speed = NumberRange.new(4 * scale, 34 * scale),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 2,
		Parent = middle,
	})
	local floor: Part = Kit.part(scope, "Part", {
		Name = "Gust",
		Transparency = 1,
		Size = Vector3.new(30, 2, 30) * scale,
		Position = stage.Origin + Vector3.new(0, 1.5, 0),
		Parent = stage.Base,
	})
	local gust = Kit.emitter(scope, {
		Name = "Gust",
		Texture = Kit.SMOKE,
		Color = Kit.color(Kit.ground(stage.Origin, Vector3.yAxis):Lerp(Look.DUST, 0.5)),
		Size = Kit.numbers({ 0, 5, 0.4, 14, 1, 22 }, scale, 0.25),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.5, 0.5, 0.26, 1, 0 }),
		Lifetime = NumberRange.new(1.8, 3.6),
		Speed = NumberRange.new(45 * scale, 95 * scale),
		Shape = Enum.ParticleEmitterShape.Cylinder,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		ShapePartial = 1,
		RotSpeed = NumberRange.new(-25, 25),
		Drag = 1.8,
		Acceleration = Vector3.new(0, 2, 0),
		Parent = floor,
	})

	local hasFlashed, isSoft, rushed = false, false, 0
	return function(_)
		local t = stage.T
		local share = tier.Dust * stage.Strain * if stage.Reduced then 0.5 else 1
		stage.Burst = 0
		rush.Enabled = t > falls and t < flash - Timeline.HUSH - 0.35 and stage.Left == 1
		if rush.Enabled then
			local much = math.floor(6 * (t - falls) / Timeline.COLLAPSE + 1) / 6
			if much ~= rushed then
				rushed = much
				rush.Rate = RUSH * share * much
			end
		end
		if not hasFlashed and t >= flash and stage.Left == 1 then
			hasFlashed = true
			if t - flash > LATE then
				return
			end
			isSoft = Flashes.IsCalm() or not Flashes.Claim(stage.At + flash)
			local bright = if isSoft then SOFT else 1
			burst.Lifetime = NumberRange.new(if isSoft then 1.8 else 0.85)
			burst.Size = Kit.numbers({ 0, 0.1, 0.12, 0.75, 1, 1 }, LARGE * scale)
			burst.Transparency = if isSoft
				then Kit.fade({ 0, 0, 0.4, 1, 1, 0 }, bright)
				else Kit.fade({ 0, 1, 0.12, 0.95, 0.35, 0.4, 1, 0 })
			burst:Emit(1)
			if not isSoft then
				glare:Emit(1)
			end
			ring.Lifetime = NumberRange.new(1.5)
			ring.Size = Kit.numbers({ 0, 0.02, 0.25, 0.5, 0.6, 0.84, 1, 1 }, RING * scale)
			-- Against a dark sky as much of it would look like a solid disk.
			local seen = math.max(bright, 0.4) * (1 - 0.65 * stage.Night)
			ring.Transparency = Kit.fade({ 0, 0.8, 0.25, 0.3, 0.6, 0.1, 1, 0 }, seen)
			ring:Emit(1)
			sparks:Emit(math.ceil(SPARKS * share))
			-- By night it glows on its own, by day it is lit dust, or it would only tint the sky.
			local night = stage.Night
			local cooled = Look.gas(0.16, 1):Lerp(Look.SMOKE, 1 - night)
			local gas = Kit.colors({
				0,
				Look.RING,
				0.1,
				Look.gas(0.72, 1),
				0.3,
				Look.gas(0.5, 1):Lerp(Look.SMOKE, 0.75 * (1 - night)),
				0.65,
				cooled,
				1,
				cooled,
			})
			for _, one in { shreds, veil } do
				one.Color = gas
				one.LightEmission = 0.12 + 0.75 * night
			end
			local much = 1 - 0.3 * night
			shreds.Transparency = Kit.fade({ 0, 0, 0.04, 0.5, 0.25, 0.32, 0.6, 0.16, 1, 0 }, much)
			veil.Transparency = Kit.fade({ 0, 0, 0.06, 0.34, 0.4, 0.2, 1, 0 }, much)
			shreds:Emit(math.ceil(SHREDS * share))
			veil:Emit(math.ceil(VEIL * share))
			gust:Emit(math.ceil(PUFFS * share))
			Shake.Hit("Collapse", { Place = stage.Middle, Since = t - flash, Owner = live })
		end
		if hasFlashed then
			local since = (t - flash) / LAMP_SECONDS
			local left = math.clamp(1 - since, 0, 1) ^ 2 * stage.Left
			stage.After = math.clamp(1 - (t - flash) / GLOWS_SECONDS, 0, 1)
				* math.min(3 * since, 1)
				* stage.Left
			lamp.Brightness = LAMP
				* (left * (if isSoft then SOFT * math.min(4 * since, 1) else 1) + GLOWS * stage.After)
			stage.Burst = if isSoft then 0 else math.clamp(1 - 1.9 * since, 0, 1) ^ 2
		end
	end
end
