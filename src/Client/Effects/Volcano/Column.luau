--!strict
--[[
	Everything of the volcano that is smoke: dust around the foot while it grows and sinks, steam out of the cracks before it
	erupts, the dark jets of the first blast, and the column of ash, which boils up out of the crater, gets wider, leans with
	the wind and spreads at the top. When the eruption is over it is thin and white. All of it thins out when somebody stops
	the volcano.

	A puff of the column is born in the crater, climbs, and is born again. How strong it is comes from the moment of
	its birth, so a burst can be seen on its way up.
]]

local Lighting = game:GetService("Lighting")

local Client = script.Parent.Parent.Parent
local Flashes = require(Client.Effects.Lightning.Flashes)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Puffs = require(Client.Effects.Nuke.Puffs)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi

--- Seconds after the beginning from which there can be steam.
local FROM = 2.5
--- Seconds that a puff of the column lives, for a column of 200 studs.
local LIFE = 11
--- Ash in the light and in the shade, steam, and what the lava lights from below at night.
local PALE, DARK, STEAM, EMBER = Look.PALE, Look.DARK, Look.STEAM, Look.EMBER
--- Puffs of dust for which their sizes are meant.
local MANY = 40
--- Part of the fire in the first blast when nothing may flash.
local DULL = 0.2
--- Puffs of one jet of the first blast.
local RAY = 4
--- In the first blast, studs per second squared are for things as large as this.
local FALL = 0.62

return function(stage: Stage.Stage): (t: number, camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local random = Random.new(stage.Seed + 27)
	local wane, sink, over = Timeline.times(kind)
	local rim = kind.Height * 0.94
	local C = kind.Crater
	local wind = stage.Wind
	local sun = Lighting:GetSunDirection()
	local lit = if sun.Magnitude > 0 then (sun * Kit.LEVEL + Vector3.new(0, 0.001, 0)).Unit else Vector3.xAxis

	local puffStage: any = {
		Radius = C,
		Tier = tier,
		Reduced = stage.Reduced,
		Base = stage.Base,
		Origin = stage.Origin,
		Night = stage.Night,
		Strain = 1,
	}
	local puffs: any = Puffs.new(puffStage)
	--- Adds a puff whose pose is told in seconds since the beginning.
	local function add(options: Puffs.Options, pose: Puffs.Pose)
		puffs:Add(options, function(t: number, full: boolean): (Vector3, ...any)
			return pose(t + FROM, full)
		end)
	end
	local function swirl(seed: number, t: number, far: number): Vector3
		return Vector3.new(
			math.noise(seed, 0.24 * t),
			0.5 * math.noise(seed + 30, 0.24 * t),
			math.noise(seed + 60, 0.24 * t)
		) * far
	end

	--- How much of the last steam still comes out of the crater. It gets less and less until nothing is left.
	local function lastSteam(t: number): number
		return 1 - smooth(wane + 0.6 * Timeline.WANE, sink - 3, t)
	end
	--- How much steam there is in the crater when it doesn't erupt.
	local function steamAt(t: number): number
		return 0.5
				* smooth(Timeline.GROWN - 5, Timeline.GROWN, t)
				* (1 - smooth(Timeline.ERUPT - 0.5, Timeline.ERUPT, t))
			+ 0.6 * smooth(wane, wane + 0.6 * Timeline.WANE, t) * lastSteam(t)
	end

	-- The column.
	local life = LIFE * (kind.Column / 200) ^ 0.35
	for index = 1, tier.Column do
		local phase = (index + random:NextNumber(-0.4, 0.4)) / tier.Column * life
		local angle, seed = index * 2.4 + random:NextNumber(-0.5, 0.5), random:NextNumber(0, 900)
		local wide, tight = random:NextNumber(0.8, 1.25), math.sqrt(random:NextNumber(0.12, 1))
		local shade = random:NextNumber(0, 0.5)
		-- The last steam comes in wisps: some puffs never have any, others the longest.
		local rank = random:NextNumber()
		add(
			{ Alive = tier.Alive, Spare = if index % 3 == 0 then random:NextNumber() else nil },
			function(t, full)
				local age = (t - phase) % life
				local born = t - age
				local part = age / life
				local power = stage.PowerAt(born)
				local steam = if power < 0.3 then steamAt(born) else 0
				local isWisp = power < 0.3 and born > wane
				local wisp = 0
				if isWisp then
					local gusty = 0.85 + 0.6 * math.noise(stage.Seed + 0.5, 0.9 * born)
					wisp =
						smooth(rank - 0.25, rank + 0.15, 1.25 * lastSteam(born) * math.clamp(gusty, 0.45, 1))
					steam *= wisp
				end
				local much = math.max(power, 0.6 * steam)
				-- Fast out of the crater, and ever slower after that.
				local climbed = (1 - math.exp(-1.7 * part)) / (1 - math.exp(-1.7))
				local height = kind.Column
					* climbed
					* (0.45 + 0.55 * math.min(much, 1))
					* (if isWisp then 0.6 + 0.5 * wide else 1)
				local share = height / kind.Column
				-- It takes in air and gets wider all the way, and spreads where it doesn't rise any more.
				local radius = C * (0.3 + 1.6 * share + 2.4 * smooth(0.55, 1, share) * part)
				local turned = angle + 0.09 * age
				local out = Vector3.new(math.cos(turned), 0, math.sin(turned))
				local position = out * radius * tight
					+ Vector3.new(0, rim + height - 0.12 * C, 0)
					-- The wind pulls the last steam apart into streaks.
					+ wind * (0.42 * kind.Column * part ^ 1.7) * (if isWisp then 0.4 + 2.2 * rank else 1)
					+ swirl(seed, t, 0.35 * C * (0.4 + share) * if isWisp then 1 + 5 * part * rank else 1)
				if not full then
					return position
				end
				-- When nothing comes after it, the last ash doesn't fade as one ball either.
				local early = 0.5 * rank * smooth(wane + 3, wane + Timeline.WANE + 3, t)
				local side = math.clamp(0.5 + 0.62 * out:Dot(lit), 0, 1)
				local tone = DARK:Lerp(
					PALE,
					math.clamp(
						(0.06 + 0.86 * side * side) * (1 - shade) * (0.4 + 0.8 * share) + 0.14 * part,
						0,
						1
					)
				)
				-- The steam from before is soon full of ash.
				local ashen = if born < Timeline.ERUPT
					then smooth(Timeline.ERUPT + 0.5, Timeline.ERUPT + 4, t)
					else 0
				tone = tone:Lerp(
					STEAM,
					if power < 0.3 then 0.85 * (1 - 0.85 * ashen) else 0.25 * (1 - math.min(power, 1))
				)
				-- Lava lights its foot from below.
				local glow = (0.05 + 0.95 * stage.Night) * (1 - smooth(0, 0.42, share)) * math.min(power, 1)
				return position,
					out,
					C
						* wide
						* (1.5 + 2.7 * share + 0.6 * part)
						* (0.62 + 0.38 * math.min(much, 1))
						* if isWisp then 0.5 + 0.4 * lastSteam(born) else 1,
					stage.Left
						* smooth(0, 1.1, age)
						-- Wisps are gone sooner, each at another height.
						* (if isWisp
							then 1 - smooth(0.15 + 0.35 * rank, 0.45 + 0.5 * rank, part)
							else 1 - smooth(0.7 - early, 1 - early, part))
						* smooth(0.02, 0.35, much)
						* (if isWisp then 0.62 * wisp elseif power < 0.3 then 0.55 else 1),
					0.09 * power * (0.15 + 0.85 * stage.Night) * (1 - smooth(0, 0.6, age)),
					tone:Lerp(EMBER, 0.4 * glow)
			end
		)
	end

	--- How much fire there is in the first blast. It lights up at once, so it counts as a flash.
	local fire = 0
	-- The first blast: jets of dark ash and rock that fly out at a slant in all directions.
	for jet = 1, tier.Jets do
		local angle = (jet + random:NextNumber(-0.4, 0.4)) / tier.Jets * TAU
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local fast, steep = random:NextNumber(0.7, 1.5), random:NextNumber(1.9, 3.1)
		local wide, late = random:NextNumber(0.5, 0.8), random:NextNumber(0, 0.35)
		for piece = 1, RAY do
			local reach = 1 - 0.19 * (piece - 1)
			add({
				Alive = tier.Alive,
				-- Far out it is thin. Crisp puffs there would be flying balls.
				Soft = piece < RAY,
				Spare = if piece == 1 then 0.6 else nil,
				Properties = { ZOffset = 0.4 * C, Speed = NumberRange.new(0.12 * C, 0.5 * C) },
			}, function(t, full)
				local since = math.max(t - Timeline.ERUPT - late, 0)
				local position = Vector3.new(0, rim, 0)
					+ (out * fast * reach * since + Vector3.new(
						0,
						steep * reach * since - 0.5 * FALL * since * since,
						0
					)) * C
					+ wind * 0.05 * C * since * since
				if not full then
					return position
				end
				local grown = smooth(0, 1.6, since)
				return position,
					out,
					C * wide * (0.9 + 0.3 * piece) * (0.6 + 1.9 * grown),
					stage.Left * 0.96 * smooth(0, 0.12, since) * (1 - smooth(2.6, 5.6, since)),
					-- Fire that is thrown out with it goes out in the ash, and last in its middle.
					fire
						* (0.3 + 0.13 * piece)
						* (1 - smooth(0, 0.5 + 0.22 * piece, since)),
					DARK:Lerp(PALE, 0.12 + 0.3 * smooth(1, 5, since) * (0.5 + 0.5 * out:Dot(lit)))
			end)
		end
	end

	--- Studs from the middle to where the slope comes out of the ground now.
	local function getEdge(): number
		local down = math.clamp(-stage.Sunk / kind.Height, 0, 1)
		return C + (kind.Radius - C) * (1 - down ^ 0.8)
	end
	-- Dust where rock moves through the ground. Before that, steam out of the cracks.
	-- The fewer puffs there are, the larger they are, or each would be a ball of its own.
	local sparse = math.sqrt(math.max(MANY / tier.Dust, 1))
	local dust = stage.Soil:Lerp(PALE, 0.35):Lerp(Look.CINDER, 0.6)
	for index = 1, tier.Dust do
		local angle = (index + random:NextNumber(-0.4, 0.4)) / tier.Dust * TAU
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local wide, seed, phase =
			random:NextNumber(0.6, 1.1), random:NextNumber(0, 900), random:NextNumber(0, 3.4)
		local near = random:NextNumber(-0.35, 0.25)
		add({
			Alive = 3,
			Soft = true,
			Spare = random:NextNumber(0, 0.8),
			Properties = { Speed = NumberRange.new(0.08 * C, 0.3 * C) },
		}, function(t, full)
			local age = (t + phase) % 3.4
			local edge = getEdge()
			local isBefore = t < Timeline.GROW + 0.5
			local position = out
					* (if isBefore
						then C * (0.4 + 0.6 * (seed % 1) + 0.1 * age)
						else edge + (near + 0.3 * age) * C)
				+ Vector3.new(
					0,
					C
						* (
							(if isBefore then 0.5 else 0.26) * age
							+ (if isBefore then 0.1 else 0.3 - 0.5 * math.min(near, 0))
						),
					0
				)
				+ wind * 0.12 * C * age
				+ swirl(seed, t, 0.25 * C)
			if not full then
				return position
			end
			local growing = smooth(Timeline.GROW, Timeline.GROW + 1, t)
				* (1 - smooth(Timeline.GROWN - 1, Timeline.GROWN + 2, t))
			local sinking = smooth(sink, sink + 2, t) * (1 - smooth(over - 3.5, over - 0.6, t))
			local steam = 0.5
				* smooth(FROM, FROM + 3, t)
				* (1 - smooth(Timeline.GROW, Timeline.GROW + 1.5, t))
			local much =
				math.max(growing, sinking, steam, 0.9 * (1 - stage.Left) * math.min(stage.Risen / 0.2, 1))
			return position,
				Vector3.zero,
				C * wide * sparse * (1.3 + 0.55 * age) * if isBefore then 0.5 else 1,
				(if isBefore then 0.7 else 1) * much * smooth(0, 0.9, age) * (1 - smooth(1.8, 3.4, age)),
				0,
				if isBefore then STEAM else dust
		end)
	end

	local isAsked = false
	return function(t, camera)
		if not isAsked and t > Timeline.ERUPT - 0.2 then
			isAsked = true
			fire = if t < Timeline.ERUPT + 1
					and not Flashes.IsCalm(1)
					and Flashes.Claim(stage.At + Timeline.ERUPT)
				then 1
				else DULL
		end
		puffStage.Night, puffStage.Strain = stage.Night, stage.Strain
		if t - FROM > -4 then
			puffs:Update(t - FROM, camera)
		end
	end
end
