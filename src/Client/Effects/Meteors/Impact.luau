--!strict
--[[
	What happens where a rock hits the ground. First a flash and a ball of fire that is gone within a second, a curtain of
	dirt that is thrown up and out in jets, and a ring of air that runs over the ground. Then sparks and stones rain
	down, dust runs outwards along the ground, and a brown column stands there, leans in the wind and slowly thins out.

	Each set of emitters is used again for a later impact, once its dust is gone.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

export type Impact = {
	--- At a place whose ground has a colour. Radius is that of the crater, near from 0 to 1 how many particles are worth it,
	--- and without a flash it only gets bright. The dust of the giant is not from here.
	Strike: (
		frame: CFrame,
		radius: number,
		soil: Color3,
		near: number,
		isFlash: boolean,
		isGiant: boolean
	) -> (),
}

--- How far to the side the places are from which dust runs out, in radii, and how steeply it does.
local SIDE, SLOPE = 0.55, 0.16
--- Puffs of dust for which the sizes below are meant.
local MANY = 16
--- Seconds that a lamp shines.
local LAMP = 0.9

return function(scope: Scope.Scope, stage: Stage.Stage, hasLamp: boolean): (Impact, (dt: number) -> ())
	local tier = stage.Tier
	--- The fewer puffs of dust there are the larger they are and the closer they stay, or each would be a ball of its own.
	local sparse = (MANY / tier.Dust) ^ 0.35
	local place: Attachment = New(scope, "Attachment", { Name = "Impact", Parent = stage.Base })
	local raised: Attachment = New(scope, "Attachment", { Name = "Impact", Parent = stage.Base })
	local above: Attachment = New(scope, "Attachment", { Name = "Impact", Parent = stage.Base })

	local flash = Kit.emitter(scope, {
		Name = "Flash",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3.4,
		Lifetime = NumberRange.new(0.34),
		Speed = NumberRange.new(0),
		Color = Look.FLASH,
		Transparency = Kit.fade({ 0, 0.8, 0.25, 0.7, 1, 0 }),
		Parent = above,
	})
	-- The light in the air around it. It is dim, since what is almost nothing at the edges of the texture would show as rings.
	local bloom = Kit.emitter(scope, {
		Name = "Bloom",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Lifetime = NumberRange.new(0.55),
		Speed = NumberRange.new(0),
		Color = Look.BLOOM,
		Transparency = Kit.fade({ 0, 0.5, 0.2, 0.45, 1, 0 }),
		Parent = above,
	})
	-- Molten rock that is thrown out in rays, so that the flash is no ball.
	local spray = Kit.emitter(scope, {
		Name = "Spray",
		Texture = Kit.GLOW,
		LightEmission = 0.9,
		LightInfluence = 0,
		Brightness = 2.6,
		Lifetime = NumberRange.new(0.25, 0.6),
		SpreadAngle = Vector2.new(82, 82),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0),
		Drag = 3,
		Squash = Kit.numbers({ 0, -2.2, 1, -1.4 }),
		Color = Look.SPARKS,
		Transparency = Kit.fade({ 0, 0.9, 0.4, 0.6, 1, 0 }),
		Parent = place,
	})
	local shine = Kit.emitter(scope, {
		Name = "Shine",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 1.5,
		Lifetime = NumberRange.new(1.7),
		Speed = NumberRange.new(0.001),
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Color = Look.GLOW,
		Transparency = Kit.fade({ 0, 0, 0.06, 0.6, 1, 0 }),
		Parent = raised,
	})
	local fire = Kit.emitter(scope, {
		Name = "Fire",
		Texture = Kit.FIRE,
		LightEmission = 0.75,
		LightInfluence = 0,
		Brightness = 2.6,
		SpreadAngle = Vector2.new(75, 75),
		RotSpeed = NumberRange.new(-90, 90),
		Drag = 4,
		Color = Look.FIRE,
		Transparency = Kit.fade({ 0, 0.95, 0.4, 0.85, 1, 0 }),
		Parent = place,
	})
	local dirt = Kit.emitter(scope, {
		Name = "Dirt",
		Texture = Kit.SMOKE,
		Lifetime = NumberRange.new(0.9, 2),
		SpreadAngle = Vector2.new(48, 48),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(-6, 6),
		Drag = 0.7,
		Squash = Kit.numbers({ 0, -2.4, 0.4, -1.7, 1, -0.3 }, 1, 0.35),
		Transparency = Kit.fade({ 0, 0.9, 0.35, 0.6, 1, 0 }),
		Parent = place,
	})
	local dust = Kit.emitter(scope, {
		Name = "Dust",
		Texture = Kit.SMOKE,
		Lifetime = NumberRange.new(4.5, 8.5),
		SpreadAngle = Vector2.new(30, 30),
		RotSpeed = NumberRange.new(-16, 16),
		Drag = 1.15,
		Transparency = Kit.fade({ 0, 0, 0.04, 1, 0.45, 0.8, 1, 0 }),
		Parent = place,
	})
	-- Lumps that hold it together while it goes up.
	local clods = Kit.emitter(scope, {
		Name = "Clods",
		Texture = Kit.PUFF,
		Lifetime = NumberRange.new(1, 2.4),
		SpreadAngle = Vector2.new(24, 24),
		RotSpeed = NumberRange.new(-24, 24),
		Drag = 1.3,
		Transparency = Kit.fade({ 0, 0, 0.05, 0.95, 0.3, 0.7, 1, 0 }),
		Parent = place,
	})
	local sparks = Kit.emitter(scope, {
		Name = "Sparks",
		Texture = Kit.SPARK,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 4,
		ZOffset = 2,
		Lifetime = NumberRange.new(0.6, 1.9),
		SpreadAngle = Vector2.new(78, 78),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0),
		Drag = 0.8,
		Acceleration = Vector3.new(0, -55, 0),
		Squash = Kit.numbers({ 0, -1.6, 1, -0.3 }),
		Color = Look.SPARKS,
		Transparency = Kit.fade({ 0, 1, 0.75, 0.9, 1, 0 }),
		Parent = place,
	})
	local ring = Kit.emitter(scope, {
		Name = "Ring",
		Texture = Kit.RING,
		LightInfluence = 0.7,
		LightEmission = 0.2,
		Lifetime = NumberRange.new(0.5),
		Speed = NumberRange.new(0.001),
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Color = Look.RING,
		Transparency = Kit.fade({ 0, 0.7, 0.3, 0.4, 1, 0 }),
		Parent = raised,
	})
	local surges: { { Attachment: Attachment, Emitter: ParticleEmitter } } = {}
	for index = 1, tier.Surge do
		local side: Attachment = New(scope, "Attachment", { Name = "Surge", Parent = stage.Base })
		surges[index] = {
			Attachment = side,
			Emitter = Kit.emitter(scope, {
				Name = "Surge",
				Texture = Kit.SMOKE,
				Lifetime = NumberRange.new(2, 4),
				SpreadAngle = Vector2.new(20, 8),
				EmissionDirection = Enum.NormalId.Front,
				RotSpeed = NumberRange.new(-24, 24),
				Drag = 1.9,
				Transparency = Kit.fade({ 0, 0, 0.06, 0.9, 0.4, 0.6, 1, 0 }),
				Parent = side,
			}),
		}
	end
	local lamp: PointLight? = if hasLamp
		then New(scope, "PointLight", {
			Name = "Lamp",
			Color = Look.IMPACT_LAMP,
			Range = 60,
			Brightness = 0,
			Shadows = false,
			Enabled = false,
			Parent = above,
		})
		else nil

	local impact = {}
	local shining, peak, last = LAMP, 0, -1

	function impact.Strike(
		frame: CFrame,
		radius: number,
		soil: Color3,
		near: number,
		isFlash: boolean,
		isGiant: boolean
	)
		local base = stage.Base.Position
		place.CFrame = CFrame.new(-base) * frame
		raised.CFrame = place.CFrame * CFrame.new(0, 0.6 + 0.05 * radius, 0)
		above.CFrame = place.CFrame * CFrame.new(0, 1 + 0.45 * radius, 0)
		local much = near * if isGiant then stage.Strain else stage.Room
		local function count(most: number): number
			return math.max(1, math.round(most * much))
		end

		-- In front of the smoke that hangs where it came down.
		flash.ZOffset, bloom.ZOffset, spray.ZOffset = 1.6 * radius, 1.7 * radius, 1.2 * radius
		fire.ZOffset, dirt.ZOffset = if isGiant then 1.3 * radius else 0.8 * radius, 0.4 * radius
		shine.Size = Kit.numbers({ 0, 6, 0.15, 11, 1, 7 }, radius)
		-- Everything that lights up at once belongs to the flash. Without one there are only fire and dust, and the lamp swells.
		if isFlash then
			shine:Emit(1)
			flash.Size = Kit.numbers({ 0, 3, 0.3, 4.6, 1, 3 }, radius)
			flash:Emit(1)
			bloom.Size = Kit.numbers({ 0, 5, 0.3, if isGiant then 9 else 12, 1, 8 }, radius)
			bloom:Emit(1)
			spray.Speed = NumberRange.new(5 * radius, 15 * radius)
			spray.Size = Kit.numbers({ 0, 0.5, 0.3, 1.1, 1, 0.5 }, radius, 0.4)
			spray:Emit(count(tier.Sparks // 2))
		end
		-- That of the giant rolls up for a while.
		fire.Lifetime = if isGiant then NumberRange.new(1.1, 2.6) else NumberRange.new(0.45, 1.05)
		fire.Acceleration = Vector3.new(0, if isGiant then 0.9 * radius else 0, 0)
		fire.Speed = NumberRange.new(2 * radius, if isGiant then 6.5 * radius else 8 * radius)
		fire.Size = Kit.numbers({ 0, 0.8, 0.3, 2.1, 1, 2.6 }, radius, 0.25)
		fire:Emit(count(if isGiant then 2 * tier.Fire else tier.Fire))

		-- Slower for larger ones, compared to their size, which is what makes them look large.
		local fast = 30 + 5.6 * radius
		dirt.Speed = NumberRange.new(0.3 * fast, 1.2 * fast)
		dirt.Acceleration = Vector3.new(0, -46, 0)
		dirt.Size = Kit.numbers({ 0, 0.6, 0.3, 1.3, 1, 2.8 }, radius, 0.55)
		local earth = soil:Lerp(Look.EARTH, 0.6)
		dirt.Color = Kit.colors({
			0,
			Look.LIT_DIRT,
			0.1,
			Kit.scale(earth, 0.7),
			0.5,
			Kit.scale(earth, 1.1),
			1,
			Kit.scale(earth, 1.5),
		})
		dirt:Emit(count(tier.Dirt))

		-- Dust in the sun has light of its own colour, or it would be pink in front of the sky.
		dust.LightInfluence = 0.5 + 0.35 * stage.Night
		dust.Speed = NumberRange.new(1.2 * radius, 6.4 * radius / sparse)
		dust.Acceleration = stage.Wind * 0.5 + Vector3.new(0, 0.4, 0)
		dust.Size = Kit.numbers({ 0, 0.9, 0.1, 2.3, 1, 5.2 }, radius * sparse, 0.3)
		local pale = earth:Lerp(Look.DUST, 0.7)
		dust.Color = Kit.colors({
			0,
			Look.LIT_DUST,
			0.04,
			Kit.scale(pale, 0.62),
			0.35,
			pale,
			1,
			Kit.scale(pale:Lerp(Look.HAZE, 0.85), 1.2),
		})
		if not isGiant then
			dust:Emit(count(tier.Dust))
			clods.Speed = NumberRange.new(1.5 * radius, 6 * radius)
			clods.Acceleration = dust.Acceleration
			clods.Size = Kit.numbers({ 0, 0.6, 0.2, 1.4, 1, 1.9 }, radius, 0.3)
			clods.Color =
				Kit.colors({ 0, Look.LIT_CLODS, 0.08, Kit.scale(pale, 0.55), 1, Kit.scale(pale, 0.85) })
			clods:Emit(count(tier.Dust // 2))
		end

		sparks.Speed = NumberRange.new(12 + 2 * radius, 40 + 7 * radius)
		sparks.Size = Kit.numbers({ 0, 0.55, 1, 0.12 }, 0.7 + 0.08 * radius, 0.4)
		sparks:Emit(count(tier.Sparks))

		-- That of the giant would be a sheet of gray with an edge behind everything, wider than its cloud.
		ring.Size =
			Kit.numbers(if isGiant then { 0, 1, 0.3, 3.2, 1, 5 } else { 0, 1.5, 0.3, 8, 1, 14 }, radius)
		ring.Transparency = Kit.fade({ 0, 0.7, 0.3, 0.4, 1, 0 }, if isGiant then 0.5 else 1)
		if not stage.Reduced then
			ring:Emit(1)
		end
		for index, surge in surges do
			-- The cloud of the giant has dust that runs out of its own.
			if isGiant and index % 3 ~= 0 then
				continue
			end
			local angle = index / #surges * 2 * math.pi + radius
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			surge.Attachment.CFrame = place.CFrame
				* CFrame.lookAt(
					out * SIDE * radius,
					out * 2 * SIDE * radius + Vector3.new(0, SLOPE * radius, 0)
				)
			local emitter = surge.Emitter
			emitter.Speed = NumberRange.new(2.4 * radius, 6.5 * radius)
			emitter.Acceleration = stage.Wind * 0.3 + Vector3.new(0, 0.6, 0)
			emitter.Size = Kit.numbers({ 0, 0.7, 0.25, 1.7, 1, 3.2 }, radius, 0.3)
			emitter.Color =
				Kit.colors({ 0, Kit.scale(pale, 0.85), 1, Kit.scale(pale:Lerp(Look.HAZE, 0.5), 1.05) })
			emitter:Emit(if index % 2 == 0 then count(2) else 1)
		end
		shining, peak, last = 0, if isFlash then 9 else 4, -1
	end

	return impact,
		function(dt)
			if not lamp or shining >= LAMP then
				return
			end
			shining += dt
			local part = math.clamp(1 - shining / LAMP, 0, 1)
			-- Without a flash it swells instead of jumping up.
			local swell = if peak > 5 then 1 else math.min(shining / 0.35, 1)
			local step = math.round(peak * part * part * swell * 4) / 4
			if step ~= last then
				last = step
				lamp.Brightness = step
				lamp.Enabled = step > 0
			end
		end
end
