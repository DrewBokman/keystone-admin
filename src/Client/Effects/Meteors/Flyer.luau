--!strict
--[[
	A rock on its way down: dark stone in a white-hot light, flames that are torn off behind it, and a train of smoke that
	hangs in the air and drifts for a while after it has landed. The light of one that comes close falls on the ground.

	The train must never look like a row of balls. What a point leaves behind at this speed lies at even distances, so flames
	and smoke come out of a long, unseen box behind the rock instead, at random places in it. Each puff is far larger than the
	way to the next one, soft and faint, and all of them lie on a band that has no gaps.

	Each is used again once the smoke of the last rock is gone, so there are only as many as fly at the same time.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

export type Flyer = {
	--- Gets it ready for a rock of a size.
	Start: (size: number) -> (),
	--- Moves it. Part is how much of its light it has, 0 to 1. The lamp is only for one close to the ground.
	Move: (position: Vector3, turn: CFrame, part: number, isLow: boolean) -> (),
	--- Leaves its smoke behind. After so many seconds it can be used again.
	Land: () -> number,
}

--- Seconds that smoke stays.
local TRAIN = 4.6
local GIANT_TRAIN = 9
--- Studs that a lamp reaches at the most in Roblox.
local LAMP = 60

--- How much light is added to what is behind it, by day and by night. On a blue sky that would turn fire pink.
local ADDED, ADDED_AT_NIGHT = 0.1, 0.9
--- Studs of the box behind a rock out of which flames and smoke come: this, and more for each stud of its size.
local WAKE, WAKE_SIZE = 26, 5
--- Puffs per second for which the sizes below are meant.
local MANY = 32
--- Opacity of the soft puffs and of those with folds.
local SOFT, FOLDED = 0.17, 0.36
--- How far ahead of a rock its bands begin, in sizes. Their texture fades in, so there would be a gap behind the rock.
local LEAD = 4.5

return function(scope: Scope.Scope, stage: Stage.Stage, isGiant: boolean): Flyer
	local tier = stage.Tier
	-- The fewer puffs a device draws, the larger they are. What they cover is what costs, so they also go sooner.
	local few = (MANY / tier.Smoke) ^ 0.3
	local train = if isGiant then GIANT_TRAIN else TRAIN / few
	local holder: Part = Kit.part(scope, "Part", {
		Name = "Meteor",
		Material = Enum.Material.Basalt,
		Color = Look.ROCK,
		Transparency = 1,
		Parent = stage.Base,
	})
	local wake: Part = Kit.part(scope, "Part", {
		Name = "Wake",
		Transparency = 1,
		Parent = stage.Base,
	})
	local head: Attachment = New(scope, "Attachment", { Name = "Head", Parent = holder })
	local upper: Attachment = New(scope, "Attachment", { Name = "Upper", Parent = holder })
	local lower: Attachment = New(scope, "Attachment", { Name = "Lower", Parent = holder })

	local function trail(properties: { [string]: any }): Trail
		return New(scope, "Trail", {
			Attachment0 = upper,
			Attachment1 = lower,
			FaceCamera = true,
			Enabled = false,
			MinLength = 0.5,
			Parent = holder,
		}, nil, properties)
	end
	-- In front of the smoke, and it glows through it.
	local core = trail({
		Name = "Core",
		Texture = Kit.GLOW,
		TextureMode = Enum.TextureMode.Stretch,
		LightInfluence = 0,
		Brightness = 2.4,
		Lifetime = if isGiant then 0.4 else 0.6,
		-- The flames of a giant are as wide as itself. A thin tail would lie in front of them like a pole.
		WidthScale = if isGiant
			then Kit.numbers({ 0, 1.5, 1, 1 })
			else Kit.numbers({ 0, 1.6, 0.15, 1.5, 0.5, 0.9, 1, 0.2 }),
		Transparency = if isGiant
			then Kit.fade({ 0, 1, 0.3, 0.5, 1, 0 })
			else Kit.fade({ 0, 1, 0.3, 0.75, 1, 0 }),
	})
	-- What holds the smoke together, since single puffs would lie apart at this speed.
	--- Opacity of the band at night: only what is around lights it then, and it has to hold more of the train together.
	local function bandFade(night: number): NumberSequence
		return Kit.fade(
			if isGiant
				then { 0, 0, 0.04, 0.2, 0.4, 0.16, 1, 0 }
				else { 0, 0, 0.03, 0.55, 0.12, 0.4, 0.45, 0.24, 1, 0 },
			1 + 0.5 * night
		)
	end
	local band = trail({
		Name = "Train",
		Texture = Kit.GLOW,
		TextureMode = Enum.TextureMode.Stretch,
		LightEmission = 0,
		Lifetime = 0.75 * train,
		Color = Look.BAND,
		WidthScale = Kit.numbers(if isGiant then { 0, 1.2, 0.1, 2.6, 1, 4.6 } else { 0, 1.2, 0.1, 4, 1, 11 }),
		-- It only fills what is between the puffs. Any stronger it would look like a pole.
		Transparency = bandFade(0),
	})
	local halo = Kit.light(scope, { Name = "Halo", Brightness = 1.2, Parent = head })
	local spot = Kit.light(scope, { Name = "Spot", Brightness = 5, Parent = head })
	local flames = Kit.emitter(scope, {
		Name = "Flames",
		Texture = Kit.FIRE,
		Enabled = false,
		LightInfluence = 0,
		Brightness = 2.2,
		-- All of one age go out together, or the last ones would be single balls of fire.
		Lifetime = NumberRange.new(0.7, 0.85),
		SpreadAngle = Vector2.new(180, 180),
		RotSpeed = NumberRange.new(-160, 160),
		Color = Look.FLAME,
		Transparency = Kit.fade({ 0, 0, 0.08, 0.9, 0.35, 0.65, 0.7, 0.2, 1, 0 }),
		Parent = wake,
	})
	local function smokeFade(opacity: number): NumberSequence
		return Kit.fade({ 0, 0, if isGiant then 0.05 else 0.14, 1, 0.4, 0.75, 1, 0 }, opacity)
	end
	--- Soft puffs that make it billow, or ones with folds in them.
	local function smoke(texture: string, opacity: number): ParticleEmitter
		local emitter = Kit.emitter(scope, {
			Name = "Smoke",
			Texture = texture,
			Enabled = false,
			Lifetime = NumberRange.new(0.6 * train, train),
			SpreadAngle = Vector2.new(180, 180),
			RotSpeed = NumberRange.new(-14, 14),
			Drag = 0.35,
			ZOffset = -1,
			Color = Look.SMOKE,
			Transparency = smokeFade(opacity),
			Parent = wake,
		})
		return emitter
	end
	local smokes = { smoke(Kit.GLOW, SOFT), smoke(Kit.SMOKE, FOLDED) }
	local embers = Kit.emitter(scope, {
		Name = "Embers",
		Texture = Kit.SPARK,
		Enabled = false,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3,
		Lifetime = NumberRange.new(0.5, 1.4),
		SpreadAngle = Vector2.new(180, 180),
		VelocityInheritance = 0.35,
		Drag = 1.6,
		Acceleration = Vector3.new(0, -30, 0),
		Color = Look.CORE,
		Transparency = Kit.fade({ 0, 1, 0.7, 0.8, 1, 0 }),
		Parent = head,
	})
	local lamp: PointLight = New(scope, "PointLight", {
		Name = "Lamp",
		Color = Look.LAMP,
		Range = LAMP,
		Brightness = 0,
		Shadows = false,
		Enabled = false,
		Parent = head,
	})

	local size = 1
	local lit = -1
	local last: Vector3? = nil
	local isTrailing = false
	local flyer = {}

	function flyer.Start(newSize: number)
		size, lit, last, isTrailing = newSize, -1, nil, false
		core:Clear()
		band:Clear()
		local isDay = stage.Night < 0.5
		core.Color = if isDay then Look.CORE_BY_DAY else Look.CORE
		-- Smoke in the sun is brighter than the sky. At night only what is around lights it.
		local own = 0.8 - 0.6 * stage.Night
		band.LightInfluence, band.Brightness = 1 - own, 1
		band.Transparency = bandFade(stage.Night)
		holder.Size = Vector3.new(0.6, 0.5, 0.75) * size
		-- Between the rock and the eye, so that only its outline shows in the glare.
		spot.ZOffset, halo.ZOffset = 1.2 * size, size
		local added = ADDED + (ADDED_AT_NIGHT - ADDED) * stage.Night
		core.LightEmission, flames.LightEmission = added, added
		halo.Size = NumberSequence.new((if isGiant then 7 else 13) * size)
		spot.Size = NumberSequence.new((if isGiant then 2.7 else 4) * size)
		halo.Color = Kit.color(Look.HALO_BY_DAY:Lerp(Look.HALO, stage.Night))
		spot.Color = Look.SPOT
		flames.Speed = NumberRange.new(0.2 * size, 0.7 * size)
		flames.Size = Kit.numbers({ 0, 1.3, 0.35, 2.1, 1, 2.3 }, size, 0.2)
		-- Large enough for those of a small rock to run into each other as well.
		local across = if isGiant then { 0, 1.7, 0.12, 3, 1, 3.7 } else { 0, 6, 0.12, 8.5, 1, 11 }
		local least = if isGiant then size else math.max(size, 2.6) * few
		for index, emitter in smokes do
			emitter.LightInfluence, emitter.Brightness = 1 - own, 1
			-- At night single puffs would show as beads on it.
			emitter.Transparency = smokeFade(
				(if index == 1 then SOFT else FOLDED) * (1 - (if isGiant then 0 else 0.35) * stage.Night)
			)
			emitter.Speed = NumberRange.new(0.1 * least, (if isGiant then 0.24 else 0.9) * least)
			emitter.Acceleration = stage.Wind * 0.35
			emitter.Size = Kit.numbers(across, least * if index == 1 then 1.25 else 0.85, 0.28)
		end
		embers.Speed = NumberRange.new(4 * size, 11 * size)
		embers.Size = Kit.numbers({ 0, 0.34, 1, 0.08 }, math.sqrt(size) * 1.4, 0.4)
		local much = if isGiant then stage.Strain else stage.Room
		-- Those of a small rock would be single dots in its train. The light behind it does it all there.
		flames.Rate = if isGiant then tier.Flames * much else 0
		for _, emitter in smokes do
			emitter.Rate = tier.Smoke * much * if isGiant then 0.5 else 1
		end
		embers.Rate = tier.Embers * much
	end

	function flyer.Move(position: Vector3, turn: CFrame, part: number, isLow: boolean)
		holder.CFrame = CFrame.new(position) * turn
		local way = if last then position - last else Vector3.zero
		last = position
		if way.Magnitude > 0.01 then
			local long = WAKE + WAKE_SIZE * size
			if wake.Size.Z ~= long then
				wake.Size = Vector3.new(0.5 * size, 0.5 * size, long)
			end
			wake.CFrame = CFrame.lookAlong(position - way.Unit * 0.5 * long, way)
		end
		local front = if isGiant or way.Magnitude < 0.01 then position else position + way.Unit * LEAD * size
		-- Upright, which is hardly ever seen from its end. The bands turn to the eye themselves.
		upper.WorldPosition = front + Vector3.new(0, 0.5 * size, 0)
		lower.WorldPosition = front - Vector3.new(0, 0.5 * size, 0)
		if not isTrailing and way.Magnitude > 0.01 then
			-- As soon as it is known which way it flies.
			isTrailing, flames.Enabled = true, flames.Rate > 0
			for _, emitter in smokes do
				emitter.Enabled = true
			end
		end
		if lamp.Enabled ~= isLow then
			lamp.Enabled = isLow
		end
		local step = math.round(part * 12)
		if lit == step then
			return
		end
		if lit < 0 then
			-- Not before it is where it belongs.
			holder.Transparency = if isGiant then 1 else 0
			core.Enabled, band.Enabled = true, true
			embers.Enabled = tier.Embers > 0
			halo:Emit(1)
			spot:Emit(1)
		end
		lit = step
		halo.Transparency =
			NumberSequence.new(1 - (0.2 + (if isGiant then 0.12 else 0.32) * stage.Night) * step / 12)
		spot.Transparency = NumberSequence.new(1 - step / 12)
		lamp.Brightness = 3 * step / 12
	end

	function flyer.Land(): number
		core.Enabled, band.Enabled = false, false
		flames.Enabled, embers.Enabled, lamp.Enabled = false, false, false
		for _, emitter in smokes do
			emitter.Enabled = false
		end
		holder.Transparency = 1
		halo:Clear()
		spot:Clear()
		return train
	end

	return flyer
end
