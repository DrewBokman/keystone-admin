--!strict
--[[
	Lightning in the ash. In truth it comes from ash that rubs against itself. Bolts jump inside of the column and
	light it from within, and now and then one strikes the mountain. It is drawn by what draws all lightning here, and asks
	before every flash whether this device has seen too many lately. With reduced motion there is none.
]]

local Client = script.Parent.Parent.Parent
local Fall = require(Client.Effects.Lightning.Fall)
local Flashes = require(Client.Effects.Lightning.Flashes)
local Glow = require(Client.Effects.Lightning.Glow)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local LightningTimeline = require(Client.Parent.Shared.LightningTimeline)
local LightningTiers = require(Client.Effects.Lightning.Tiers)
local New = require(Client.Core.New)
local Pool = require(Client.Effects.Lightning.Pool)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Thunder = require(Client.Effects.Lightning.Thunder)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

--- Seconds of the leader, of all of a flash, and before it in which its beams are made.
local LEADER, LASTS, AHEAD = 0.2, 1.3, 0.1
local VIOLET = Look.BOLT

type Current = {
	At: number,
	Light: (t: number, dim: number) -> (),
	Lit: ParticleEmitter,
	Lamp: PointLight,
	Strokes: { LightningTimeline.Stroke },
}

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	isIndoors: () -> boolean
): (t: number, camera: Camera) -> ()
	local kind = stage.Kind
	local flashes = Timeline.flashes(kind, stage.Seed)
	local tier = table.clone(LightningTiers.All[stage.Tier.Name])
	-- Only what is within the column, so there are few.
	tier.Halo, tier.Lumps = 0, 0
	tier.Beams = math.ceil(0.6 * tier.Beams)
	-- Its beams have a part of their own, since they are cleared all together.
	local base: Part = Kit.part(scope, "Part", {
		Name = "Storm",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = stage.Base.CFrame + Vector3.new(0, kind.Height, 0),
		Parent = stage.Base,
	})
	local pool = Pool(scope, base)
	local heart: Attachment = New(scope, "Attachment", { Parent = base })
	local lit = Kit.light(scope, {
		Name = "Lit",
		Color = Kit.color(VIOLET),
		Brightness = 1.6,
		Lifetime = NumberRange.new(200),
		-- In front of the puffs that it lights.
		ZOffset = 2 * kind.Crater,
		Parent = heart,
	})
	local lamp: PointLight = New(
		scope,
		"PointLight",
		{ Color = VIOLET, Range = 60, Brightness = 0, Shadows = false, Parent = heart }
	)
	scope:Add(Thunder.preload())

	local index = 1
	local current: Current? = nil
	return function(t, camera)
		while flashes[index] and flashes[index] < t - 0.1 do
			index += 1
		end
		if not current and flashes[index] and flashes[index] < t + AHEAD then
			local at = flashes[index]
			index += 1
			if
				stage.Power > 0.15
				and stage.Left == 1
				and not Flashes.IsCalm(1)
				and Flashes.Claim(stage.At + at + LEADER)
			then
				local seed = stage.Seed + 97 * index
				local random = Random.new(seed)
				local eye = camera.CFrame.Position
				local wind = stage.Wind
				-- From somewhere in the upper column down into its foot, on the side that is seen from here or from there.
				local function inside(share: number, out: number): Vector3
					local angle = random:NextNumber(0, 2 * math.pi)
					return stage.Origin
						+ Vector3.new(
							math.cos(angle) * out * kind.Crater,
							kind.Height + share * kind.Column,
							math.sin(angle) * out * kind.Crater
						)
						+ wind * 0.2 * kind.Column * share
				end
				local from = inside(random:NextNumber(0.42, 0.8), random:NextNumber(1, 2))
				local isStrike = random:NextNumber() < 0.35
				local to = inside(
					if isStrike then -0.1 else random:NextNumber(0.03, 0.25),
					if isStrike then 1.6 else random:NextNumber(0.9, 1.7)
				)
				local flash: LightningTimeline.Flash = {
					At = 0,
					Length = LASTS,
					Kind = "near",
					Offset = Vector3.zero,
					Seed = seed,
					Strokes = { { At = LEADER, Level = 1 } },
				}
				if
					random:NextNumber() < 0.4
					and Flashes.Claim(stage.At + at + LEADER + LightningTimeline.GAP)
				then
					table.insert(flash.Strokes, { At = LEADER + LightningTimeline.GAP, Level = 0.7 })
				end
				pool:Clear()
				Fall.draw(pool, {
					Seed = seed,
					Source = from,
					High = from.Y,
					Foot = to,
					HasGround = isStrike,
					Tier = tier,
					Leader = LEADER,
					Eye = eye,
					Away = (to - eye).Magnitude,
					Rain = 0,
				})
				local middle = from:Lerp(to, 0.45)
				heart.WorldPosition = middle
				lit.Size = NumberSequence.new(1.9 * (from - to).Magnitude)
				lit:Clear()
				lit:Emit(1)
				current = {
					At = at,
					Light = Glow.new(pool, flash, false, false),
					Lit = lit,
					Lamp = lamp,
					Strokes = flash.Strokes,
				}
				Thunder.play(scope, (middle - eye).Magnitude, at + LEADER - t, middle, isIndoors)
			end
		end
		local now = current
		if now then
			local since = t - now.At
			now.Light(since, 1)
			local bright = 0
			for _, stroke in now.Strokes do
				local after = since - stroke.At
				if after > 0 then
					bright = math.max(
						bright,
						stroke.Level
							* Timeline.smooth(0, LightningTimeline.AREA_RISE, after)
							* math.exp(-after / 0.2)
					)
				end
			end
			now.Lit.Transparency = NumberSequence.new(1 - 0.4 * bright)
			now.Lamp.Brightness = 9 * bright
			if since > LASTS then
				pool:Clear()
				now.Lit:Clear()
				now.Lamp.Brightness = 0
				current = nil
			end
		end
	end
end
