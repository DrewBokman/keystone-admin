--!strict
--[[
	Lava that is thrown out of the crater: a fountain that comes and goes with the eruption, never at the same height for long,
	and bombs, single lumps that trail fire and a band of smoke and come down where the server says. Most fall back onto the
	mountain. They lie there, glow for a while, and turn black.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Shape = require(Client.Parent.Shared.VolcanoShape)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

--- A bomb as the server sends it. Place is where it lands in the world.
export type Landing = { At: number, Seconds: number, Place: Vector3, Size: number, Seed: number }

type Lump = {
	Part: BasePart,
	Head: Attachment,
	Trail: Trail,
	Spot: ParticleEmitter,
	Smoke: ParticleEmitter?,
	--- Unseen, behind it, and as long as the way of some frames. The smoke comes out of it at random places, so that it
	--- never is a row of balls.
	Wake: BasePart?,
	Last: Vector3?,
	Splash: ParticleEmitter,
	Dust: ParticleEmitter,
	Bomb: Landing?,
	HasLanded: boolean,
	Step: number,
}

local smooth = Timeline.smooth
--- Seconds that a bomb lies there glowing, and until it is gone.
local COOLS, GONE = 5, 8
--- Puffs of smoke per second behind a bomb, and how long the box is that they come out of, in studs.
local SMOKES, WAKE = 26, 18
--- How high the strongest fountain gets, as a part of the column.
local HIGH = 0.6

return function(scope: Scope.Scope, stage: Stage.Stage, bombs: { Landing }): (t: number, camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local C, G = kind.Crater, Timeline.GRAVITY
	local mouth = Vector3.new(0, Shape.LAKE * kind.Height + 1, 0)
	-- Out of several places, which don't rise together.
	local jets: { { Drops: ParticleEmitter, Body: ParticleEmitter, Seed: number, Share: number, IsDay: boolean? } } =
		{}
	local count = if tier.Name == "low" then 1 else 2
	for index = 1, count do
		local isMain = index == 1
		local place: Attachment = New(scope, "Attachment", {
			Name = "Fountain",
			Position = mouth
				+ (if isMain then Vector3.new(-0.12, 0, 0.08) else Vector3.new(0.34, 0, -0.26)) * C,
			Parent = stage.Mount,
		})
		-- They lean a little, each its own way.
		place.CFrame *= CFrame.Angles(if isMain then 0.05 else -0.16, 0, if isMain then 0.06 else -0.13)
		local share = if isMain then 1 else 0.6
		local wide = C * (if isMain then 0.14 else 0.11)
		table.insert(jets, {
			Seed = stage.Seed % 700 + 40 * index,
			Share = share,
			-- Drops that are drawn out by their speed.
			Drops = Kit.emitter(scope, {
				Name = "Drops",
				Texture = Kit.GLOW,
				Enabled = false,
				Orientation = Enum.ParticleOrientation.VelocityParallel,
				Rotation = NumberRange.new(0),
				Squash = Kit.numbers({ 0, -1.7, 0.45, -0.7, 1, -1.5 }),
				SpreadAngle = Vector2.new(13, 13),
				Acceleration = Vector3.new(0, -G, 0) + stage.Wind * 2,
				LightInfluence = 0,
				Brightness = 2.6,
				ZOffset = 0.5 * C,
				Size = Kit.numbers({ 0, 1.5, 0.3, 1.25, 1, 0.55 }, wide, 0.55),
				Color = Look.THROWN,
				Transparency = Kit.fade({ 0, 0.9, 0.7, 1, 1, 0 }),
				Parent = place,
			}),
			-- The dense part of it, near the crater.
			Body = Kit.emitter(scope, {
				Name = "Body",
				Texture = Kit.FIRE,
				Enabled = false,
				SpreadAngle = Vector2.new(7, 7),
				RotSpeed = NumberRange.new(-120, 120),
				Acceleration = Vector3.new(0, -G, 0),
				LightInfluence = 0,
				Brightness = 2.2,
				ZOffset = 0.45 * C,
				Size = Kit.numbers({ 0, 5.5, 0.4, 4.6, 1, 2 }, wide, 0.3),
				Color = Look.FLAME,
				Transparency = Kit.fade({ 0, 0, 0.1, 0.95, 0.6, 0.8, 1, 0 }),
				Parent = place,
			}),
		})
	end

	local lumps: { Lump } = {}
	local function newLump(): Lump
		local part: BasePart = Kit.part(scope, if #lumps % 2 == 0 then "WedgePart" else "Part", {
			Name = "Bomb",
			Material = Enum.Material.CrackedLava,
			Color = Look.BOMB,
			Transparency = 1,
			Parent = stage.Base,
		})
		local head: Attachment = New(scope, "Attachment", { Parent = part })
		local upper: Attachment = New(scope, "Attachment", { Name = "Upper", Parent = part })
		local lower: Attachment = New(scope, "Attachment", { Name = "Lower", Parent = part })
		local wake: BasePart? = if tier.IsSmoky
			then Kit.part(scope, "Part", { Name = "Wake", Transparency = 1, Parent = stage.Base })
			else nil
		local lump: Lump = {
			Part = part,
			Wake = wake,
			Head = head,
			Trail = New(scope, "Trail", {
				Attachment0 = upper,
				Attachment1 = lower,
				FaceCamera = true,
				Enabled = false,
				MinLength = 0.4,
				Texture = Kit.GLOW,
				TextureMode = Enum.TextureMode.Stretch,
				LightInfluence = 0,
				Brightness = 1.8,
				Lifetime = 0.55,
				Color = Look.THROWN,
				WidthScale = Kit.numbers({ 0, 1.7, 1, 0.2 }),
				Transparency = Kit.fade({ 0, 0.95, 0.4, 0.6, 1, 0 }),
				Parent = part,
			}),
			Spot = Kit.light(scope, {
				Color = Look.BOMB_LIGHT,
				Brightness = 2,
				Lifetime = NumberRange.new(60),
				Parent = head,
			}),
			Smoke = if tier.IsSmoky
				then Kit.emitter(scope, {
					Name = "Smoke",
					Texture = Kit.SMOKE,
					Enabled = false,
					Rate = SMOKES,
					Lifetime = NumberRange.new(1.4, 2.6),
					SpreadAngle = Vector2.new(180, 180),
					Speed = NumberRange.new(0.3, 1.6),
					RotSpeed = NumberRange.new(-20, 20),
					Acceleration = stage.Wind * 2,
					Color = Look.BOMB_SMOKE,
					Transparency = Kit.fade({ 0, 0, 0.12, 0.45, 0.5, 0.26, 1, 0 }),
					Parent = wake,
				})
				else nil,
			Splash = Kit.emitter(scope, {
				Name = "Splash",
				Texture = Kit.GLOW,
				Orientation = Enum.ParticleOrientation.VelocityParallel,
				Rotation = NumberRange.new(0),
				Squash = NumberSequence.new(-1.2),
				SpreadAngle = Vector2.new(70, 70),
				Acceleration = Vector3.new(0, -60, 0),
				Lifetime = NumberRange.new(0.5, 1.1),
				Speed = NumberRange.new(14, 34),
				LightInfluence = 0,
				Brightness = 2.4,
				Color = Look.THROWN,
				Transparency = Kit.fade({ 0, 1, 0.7, 0.9, 1, 0 }),
				Parent = head,
			}),
			Dust = Kit.emitter(scope, {
				Name = "Dust",
				Texture = Kit.SMOKE,
				SpreadAngle = Vector2.new(60, 60),
				Lifetime = NumberRange.new(1.4, 2.6),
				Speed = NumberRange.new(4, 12),
				Drag = 2,
				Acceleration = stage.Wind * 2,
				Color = Kit.colors({
					0,
					stage.Soil:Lerp(Look.SPLASH, 0.6),
					1,
					stage.Soil:Lerp(Look.SPLASHED, 0.6),
				}),
				Transparency = Kit.fade({ 0, 0, 0.08, 0.7, 1, 0 }),
				Parent = head,
			}),
			HasLanded = false,
			Step = -1,
		}
		table.insert(lumps, lump)
		return lump
	end
	local function start(lump: Lump, bomb: Landing)
		local size = bomb.Size
		local random = Random.new(bomb.Seed)
		lump.Bomb, lump.HasLanded, lump.Step, lump.Last = bomb, false, -1, nil
		local part, trail = lump.Part, lump.Trail
		part.Size = size
			* Vector3.new(random:NextNumber(0.7, 1), random:NextNumber(0.6, 0.9), random:NextNumber(0.8, 1.2))
		part.Material, part.Color, part.Transparency = Enum.Material.CrackedLava, Look.BOMB, 0
		(trail.Attachment0 :: Attachment).Position = Vector3.new(0, 0.5 * size, 0);
		(trail.Attachment1 :: Attachment).Position = Vector3.new(0, -0.5 * size, 0)
		local added = 0.08 + 0.82 * stage.Night
		trail.LightEmission, lump.Splash.LightEmission = added, added
		trail.Color = if stage.Night < 0.5 then Look.THROWN_BY_DAY else Look.THROWN
		lump.Splash.Color = trail.Color
		trail:Clear()
		trail.Enabled = true
		lump.Spot.Size = NumberSequence.new(3.6 * size)
		lump.Spot.ZOffset = size
		lump.Spot:Clear()
		lump.Splash.Size = Kit.numbers({ 0, 0.34, 1, 0.12 }, size, 0.4)
		lump.Dust.Size = Kit.numbers({ 0, 1.2, 0.3, 3, 1, 5 }, size, 0.3)
		if lump.Smoke then
			lump.Smoke.Size = Kit.numbers({ 0, 3, 0.15, 4, 1, 7 }, math.max(size, 1.3), 0.3)
		end
	end
	local function drop(lump: Lump)
		lump.Bomb = nil
		lump.Part.Transparency = 1
		lump.Trail.Enabled = false
		lump.Spot:Clear()
		if lump.Smoke then
			lump.Smoke.Enabled = false
		end
	end

	--- Shows the glow of a bomb, from 1 in the air to 0.
	local function paint(lump: Lump, heat: number)
		local step = math.round(heat * 12)
		if step == lump.Step then
			return
		end
		if lump.Step < 0 then
			lump.Spot:Emit(1)
		end
		lump.Step = step
		lump.Spot.Transparency = NumberSequence.new(1 - 0.95 * heat)
		lump.Spot.Color = Kit.glow(0.35 + 0.4 * heat)
		if heat < 0.25 then
			lump.Part.Material, lump.Part.Color = Enum.Material.Basalt, Look.COLD_BOMB
		end
	end

	local throat = stage.Origin + Vector3.new(0, 0.94 * kind.Height, 0)
	local nextBomb = 1
	return function(t)
		for _, jet in jets do
			-- Each breathes on its own, on top of the eruption as a whole.
			local power = stage.Power
				* jet.Share
				* (0.72 + 0.7 * math.noise(jet.Seed, 0.9 * t) + 0.25 * math.noise(jet.Seed, 3 * t))
			local isOn = power > 0.04
			if jet.Drops.Enabled ~= isOn then
				jet.Drops.Enabled, jet.Body.Enabled = isOn, isOn
			end
			if isOn then
				power = math.min(power, 1.2)
				local high = HIGH * kind.Column * (0.12 + 0.88 * power) * 0.8 + 0.2 * kind.Height
				local fast = math.sqrt(2 * G * high)
				jet.Drops.Speed = NumberRange.new(0.6 * fast, fast)
				jet.Drops.Lifetime = NumberRange.new(1.35 * fast / G, 2.15 * fast / G)
				jet.Drops.Rate = tier.Fountain * jet.Share * (0.25 + 0.75 * power) * stage.Strain
				jet.Drops.LightEmission = 0.04 + 0.88 * stage.Night
				if jet.IsDay ~= (stage.Night < 0.5) then
					jet.IsDay = stage.Night < 0.5
					jet.Drops.Color = if jet.IsDay then Look.THROWN_BY_DAY else Look.THROWN
				end
				jet.Body.Speed = NumberRange.new(0.3 * fast, 0.72 * fast)
				jet.Body.Lifetime = NumberRange.new(0.35 * fast / G, 0.8 * fast / G)
				jet.Body.Rate = 0.32 * tier.Fountain * jet.Share * (0.35 + 0.65 * power) * stage.Strain
				jet.Body.LightEmission = 0.25 + 0.55 * stage.Night
			end
		end

		while bombs[nextBomb] and bombs[nextBomb].At - 6 < t do
			local bomb = bombs[nextBomb]
			if t < bomb.At - bomb.Seconds then
				break
			end
			nextBomb += 1
			if t < bomb.At + COOLS and stage.Left == 1 then
				local free: Lump? = nil
				for _, lump in lumps do
					if not lump.Bomb then
						free = lump
						break
					end
				end
				start(free or newLump(), bomb)
			end
		end
		for _, lump in lumps do
			local bomb = lump.Bomb
			if not bomb then
				continue
			end
			local left = bomb.At - t
			local spin = bomb.Seed % 7
			if left > 0 then
				-- One that is in the air when it is stopped never lands, and burns up.
				if stage.Left < 0.4 then
					drop(lump)
					continue
				end
				local position = Timeline.flight(throat, bomb.Place, bomb.Seconds, left)
				lump.Part.CFrame = CFrame.new(position) * CFrame.Angles(5 * left + spin, 3 * left, spin)
				local wake, smoke, last = lump.Wake, lump.Smoke, lump.Last
				lump.Last = position
				if wake and smoke and last and (position - last).Magnitude > 0.01 then
					local way = (position - last).Unit
					wake.Size = Vector3.new(0.6 * bomb.Size, 0.6 * bomb.Size, WAKE)
					wake.CFrame = CFrame.lookAlong(position - way * 0.5 * WAKE, way)
					smoke.Enabled = true
				end
				paint(lump, (0.75 + 0.25 * left / bomb.Seconds) * stage.Left)
				continue
			end
			local since = -left
			-- It lies on the mountain, and goes down with it.
			local isOnMountain = (bomb.Place.Y - stage.Origin.Y) > 0.5
			lump.Part.CFrame = CFrame.new(
				bomb.Place
					+ Vector3.new(
						0,
						0.15 * bomb.Size
							- bomb.Size * smooth(COOLS, GONE, since)
							+ (if isOnMountain then stage.Sunk else 0),
						0
					)
			) * CFrame.Angles(spin, 0, spin)
			if not lump.HasLanded then
				lump.HasLanded = true
				lump.Trail.Enabled = false
				if lump.Smoke then
					lump.Smoke.Enabled = false
				end
				if since < 0.4 and stage.Left == 1 then
					lump.Splash:Emit(math.ceil(tier.Splash * stage.Strain))
					lump.Dust:Emit(math.ceil(0.4 * tier.Splash * stage.Strain))
					Shake.Hit("LavaBomb", { Place = bomb.Place, Since = since, Owner = scope })
				end
			end
			paint(lump, 0.8 * (1 - smooth(0, COOLS, since)))
			if since > GONE then
				drop(lump)
			end
		end
	end
end
