--!strict
--[[
	The giant of the strongest shower: a mountain of a rock that everyone sees coming for eleven seconds. It has no smooth
	shape, glows in its cracks and in front, and loses pieces all the way. Its light creeps over the ground before it.

	Where it lands, a wall of ground is thrown up all around and falls outwards, fire rolls up in the middle, dust runs over
	the land, and a cloud of dirt stands over the crater for half a minute, taller than anything on the map.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Flyer = require(script.Parent.Flyer)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Puffs = require(Client.Effects.Nuke.Puffs)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi

--- Seconds before it lands from which its cloud is got ready, and after which nothing is left of it.
local READY, GONE = 5, 27
--- Pieces that come off on the way, at the same time.
local PIECES = 4
--- Large soft puffs around the column.
local VEILS = 10
--- How much of their opacity the puffs of the column lose while it stands.
local THIN = 0.62
--- Puffs of one ray of ground.
local RAY = 3
--- Dirt in the light and in the shade.
local PALE, DARK = Look.PALE, Look.DARK

--- Adds the puffs of its cloud. All lengths are in radii of the crater.
local function cloud(puffs: any, stage: any, R: number, soil: Color3)
	local random = Random.new(stage.Seed + 71)
	local much = stage.Tier.Puffs
	local wind: Vector3 = stage.Downwind
	local pale, dark = PALE:Lerp(soil, 0.4), DARK:Lerp(soil, 0.2)
	local function swirl(seed: number, t: number, far: number): Vector3
		return Vector3.new(
			math.noise(seed, 0.3 * t),
			0.6 * math.noise(seed + 30, 0.3 * t),
			math.noise(seed + 60, 0.3 * t)
		) * far
	end

	-- Fire that rolls up out of the middle and turns into smoke.
	for index = 1, math.round(15 * much) do
		local angle, up = random:NextNumber(0, TAU), random:NextNumber(0.25, 1.4)
		local out = Vector3.new(math.cos(angle) * math.cos(up), math.sin(up), math.sin(angle) * math.cos(up))
		local far, wide, seed =
			random:NextNumber(0.8, 1.9), random:NextNumber(1, 1.5), random:NextNumber(0, 900)
		-- In front of the train that hangs where it came down.
		-- Some are mottled like real flames, and lie over the others.
		local isMottled = index % 2 == 0
		local properties = {
			ZOffset = if isMottled then 1.2 * R else 0.9 * R,
			Texture = if isMottled then Kit.FIRE else Kit.PUFF,
			Speed = NumberRange.new(0.1 * R, 0.35 * R),
		}
		puffs:Add(
			{ Alive = stage.Tier.Alive, Spare = 0.5 + 0.5 * index / 15, Properties = properties },
			function(t: number, full: boolean): (Vector3, ...any)
				local position = out * R * far * (1 - math.exp(-4.5 * t))
					+ Vector3.new(0, 0.42 * R * t * smooth(0, 1.5, t), 0)
					+ swirl(seed, t, 0.35 * R)
				if not full then
					return position
				end
				local heat = (if isMottled then 1 else 0.95)
					* (1 - smooth(0, if isMottled then 3.6 else 2.8, t)) ^ 1.3
				return position,
					out,
					R * wide * (0.3 + 0.6 * smooth(0, 0.22, t) + 0.5 * smooth(0.2, 1.4, t)),
					1 - (if isMottled then smooth(1.2, 2.8, t) else smooth(3, 6, t)),
					heat,
					dark:Lerp(pale, 0.2)
			end
		)
	end

	-- The column.
	local levels = math.round(40 * much)
	for index = 1, levels do
		local place = (index - 0.5) / levels
		local angle, seed = index * 2.4 + random:NextNumber(-0.4, 0.4), random:NextNumber(0, 900)
		local wide, late = random:NextNumber(0.85, 1.2), 0.5 * place + random:NextNumber(0, 0.5)
		local shade, tight = random:NextNumber(0, 0.6), random:NextNumber(0.55, 1)
		-- Its particles drift apart, so that it has no round lumps.
		local properties = { Speed = NumberRange.new(0.2 * R, 0.55 * R) }
		puffs:Add({
			Alive = stage.Tier.Alive,
			Spare = if index % 3 == 0 then random:NextNumber() else nil,
			Soft = index % 4 == 1,
			Properties = properties,
		}, function(t: number, full: boolean): (Vector3, ...any)
			local since = math.max(t - late, 0)
			local climbed = 1 - math.exp(-since / 3.1)
			local height = R * (0.3 + 5.2 * place) * climbed + 0.05 * R * since * place
			-- It spreads at the top, and stands on a thin foot once the fire has gone.
			local radius = R * (0.75 + 1.05 * place * place) * (0.5 + 0.5 * climbed) * (1 + 0.012 * since)
			local turned = angle + 0.05 * since
			local out = Vector3.new(math.cos(turned), 0, math.sin(turned))
			local position = out * radius * tight
				+ Vector3.new(0, height, 0)
				+ wind * (0.035 * since * R * place)
				+ swirl(seed, t, 0.22 * R)
			if not full then
				return position
			end
			local grown = smooth(0, 1.2, since)
			-- Once it stands, every puff gets larger and thinner, those at the top first, so that they run into each other and
			-- into the soft smoke around them, instead of standing there as single balls.
			local thin = smooth(4.5 - 1.5 * place, 10.5 - 2.5 * place, t)
			local lit = 0.35 + 0.65 * smooth(3, 13, t)
			local side = 0.5 + 0.5 * out:Dot((stage.Light * Kit.LEVEL))
			local tone = dark:Lerp(
				pale,
				math.clamp(lit * (0.35 + 0.65 * side) * (1 - 0.4 * shade) + 0.15 * place, 0, 1)
			)
			return position,
				out,
				R * wide * (0.5 + 0.52 * grown + 0.03 * since) * (0.8 + 0.6 * place) * (1 + 0.25 * thin),
				grown * (1 - smooth(13 + 7 * place, GONE - 5 + 5 * place, t)) * (0.97 - THIN * thin),
				0.5 * (1 - smooth(0.3, 4.2, since)) * (1 - 0.5 * place),
				tone
		end)
	end

	-- Soft smoke that all of them lie in, so that no single one stands against the sky, however few a device draws.
	for index = 1, VEILS do
		local place = (index - 0.7) / VEILS
		local angle, seed = index * 2.4, random:NextNumber(0, 900)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		puffs:Add({
			Alive = 3,
			Soft = true,
			Properties = { Speed = NumberRange.new(0.2 * R, 0.6 * R) },
		}, function(t: number, full: boolean): (Vector3, ...any)
			local since = math.max(t - 0.4 - 0.5 * place, 0)
			local climbed = 1 - math.exp(-since / 3.1)
			local position = out * R * (0.4 + 0.6 * place)
				+ Vector3.new(0, R * (0.4 + 5.2 * place) * climbed + 0.05 * R * since * place, 0)
				+ wind * (0.035 * since * R * place)
				+ swirl(seed, t, 0.22 * R)
			if not full then
				return position
			end
			return position,
				Vector3.zero,
				R * (1.1 + 1.5 * smooth(0, 2, since) + 0.9 * place + 0.04 * since),
				smooth(0.3, 2, since) * (1 - smooth(13 + 8 * place, GONE - 3 + 3 * place, t)),
				0.4 * (1 - smooth(0.3, 3.4, since)) * (1 - 0.6 * place),
				dark:Lerp(pale, 0.35 + 0.4 * smooth(3, 13, t))
		end)
	end

	-- The curtain: ground that is thrown up at a slant all around in rays, and comes down. The end of each ray is thin.
	local jets = math.round(20 * much)
	for index = 1, jets do
		local angle = (index + random:NextNumber(-0.4, 0.4)) / jets * TAU
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local fast, steep = random:NextNumber(0.85, 1.6), random:NextNumber(1.3, 2.5)
		local wide = random:NextNumber(0.6, 0.95)
		-- In radii per second squared, so slowly that it looks as large as it is.
		local gravity = 1.05
		for piece = 1, RAY do
			local share = 1 - 0.24 * (piece - 1)
			local lands = 2 * steep * share / gravity
			local options = {
				Alive = stage.Tier.Alive,
				-- Dirt that is far out is thin. Crisp puffs there would be flying balls.
				Soft = piece < RAY,
				Spare = if piece == 1 then 0.6 else nil,
				Properties = { ZOffset = 0.5 * R, Speed = NumberRange.new(0.1 * R, 0.4 * R) },
			}
			puffs:Add(options, function(t: number, full: boolean): (Vector3, ...any)
				local height = math.max(share * steep * t - 0.5 * gravity * t * t, 0) + 0.12
				local position = (out * (0.7 + share * fast * t) + Vector3.new(0, height, 0)) * R
				if not full then
					return position
				end
				return position,
					out,
					R * wide * (0.5 + 0.17 * piece) * (0.6 + 0.9 * smooth(0, 0.8 * lands, t)),
					0.95 * (1 - smooth(0.7 * lands, 1.05 * lands, t)),
					0.42 * (1 - smooth(0, 0.7, t)),
					dark:Lerp(pale, 0.3 + 0.5 * smooth(0.5, lands, t))
			end)
		end
	end

	-- Dust that runs over the land and stays for a while.
	local waves = math.round(30 * much)
	for index = 1, waves do
		local angle = (index + random:NextNumber(-0.4, 0.4)) / waves * TAU
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local far, wide = random:NextNumber(2.4, 5.4), random:NextNumber(0.5, 0.9)
		local seed = random:NextNumber(0, 900)
		local drift = { Speed = NumberRange.new(0.1 * R, 0.35 * R) }
		puffs:Add({
			Alive = stage.Tier.Alive,
			Spare = random:NextNumber(0, 0.8),
			Soft = true,
			Properties = drift,
		}, function(t: number, full: boolean): (Vector3, ...any)
			local run = 1 - math.exp(-t / 2.3)
			local position = out * R * (0.8 + far * run)
				+ Vector3.new(0, R * (0.2 + 0.3 * wide * run), 0)
				+ wind * 0.03 * R * t
				+ swirl(seed, t, 0.18 * R)
			if not full then
				return position
			end
			return position,
				Vector3.zero,
				R * wide * (0.45 + 1.3 * run),
				smooth(0, 0.3, t) * (1 - smooth(6, 17, t)),
				0,
				pale:Lerp(dark, 0.25 * (1 - run))
		end)
	end
end

type Lump = { Part: BasePart, At: CFrame }

--- Studs over the ground and seconds. Returns what has to run every frame.
return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	rock: Timeline.Rock,
	soil: Color3
): (t: number, camera: Camera) -> ()
	local size, R = rock.Size, Timeline.crater(rock.Size, true)
	local random = Random.new(rock.Seed)
	local own = scope:Child()

	-- The body: broken blocks around a core, none of which is round.
	local lumps: { Lump } = {}
	for index = 1, stage.Tier.Lumps do
		local isCore = index <= 2
		local side = if isCore then Vector3.zero else random:NextUnitVector()
		local isHot = index % 3 == 0 or side:Dot(rock.Direction) > 0.55
		local across = size * if isCore then 0.72 else random:NextNumber(0.3, 0.52)
		table.insert(lumps, {
			Part = Kit.part(own, if index % 2 == 0 then "WedgePart" else "Part", {
				Name = "Lump",
				Material = if isHot then Enum.Material.CrackedLava else Enum.Material.Basalt,
				Color = if isHot then Look.MOLTEN else Look.STONE,
				-- Until it is on its way.
				Transparency = 1,
				Size = Vector3.new(
					across,
					across * random:NextNumber(0.7, 1),
					across * random:NextNumber(0.7, 1.2)
				),
				Parent = stage.Base,
			}),
			At = CFrame.new(side * size * 0.33)
				* CFrame.Angles(random:NextNumber(0, 6), random:NextNumber(0, 6), random:NextNumber(0, 6)),
		})
	end
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	for index, lump in lumps do
		parts[index], frames[index] = lump.Part, lump.At
	end
	local flyer = Flyer(own, stage, true)
	flyer.Start(size)
	local pieces: { { Flyer: Flyer.Flyer, At: number, From: Vector3, Way: Vector3, IsOn: boolean } } = {}
	for index = 1, if stage.Tier.Name == "low" then PIECES // 2 else PIECES do
		pieces[index] = {
			Flyer = Flyer(own, stage, false),
			At = -math.huge,
			From = Vector3.zero,
			Way = Vector3.zero,
			IsOn = false,
		}
	end
	local nextPiece, turnOf = -Timeline.GIANT_FLIGHT + 2.5, 0

	-- Light that lies on the ground where it will land.
	local spot: Part = Kit.part(own, "Part", {
		Name = "Glare",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = Kit.upright(rock.Place + rock.Normal * 0.5, rock.Normal),
		Parent = stage.Base,
	})
	local glare = Kit.light(own, {
		Name = "Glare",
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Color = Look.GLARE,
		Brightness = 1.4,
		Parent = spot,
	})
	local isGlaring = false

	local puffStage: any = {
		Radius = R,
		Seed = rock.Seed,
		Tier = stage.Tier,
		Reduced = stage.Reduced,
		Base = spot,
		Origin = spot.Position,
		Downwind = stage.Wind.Unit * Kit.LEVEL,
		Light = Vector3.yAxis,
		Night = stage.Night,
		Strain = stage.Strain,
	}
	-- The puffs are placed level, whatever the ground is like.
	spot.CFrame = CFrame.new(spot.Position)
	local puffs: any = nil
	local isShown, hasLanded = false, false
	local lamps: { PointLight } = {}

	return function(t, camera)
		local left = rock.At - t
		if left < -GONE then
			if hasLanded then
				hasLanded = false
				own:Destroy()
			end
			return
		end
		if left > Timeline.GIANT_FLIGHT and left > READY then
			return
		end
		if left > 0 then
			local position = rock.Place + Timeline.path(rock, left) + rock.Normal * 0.2 * size
			local turn = CFrame.Angles(0.31 * left, 0.2 * left, 0.13 * left)
			local bright = smooth(Timeline.GIANT_FLIGHT, Timeline.GIANT_FLIGHT - 2.5, left)
			flyer.Move(position, CFrame.identity, bright, left < 0.6)
			local frame = CFrame.new(position) * turn
			for index, lump in lumps do
				frames[index] = frame * lump.At
			end
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
			if not isShown then
				isShown = true
				for _, part in parts do
					part.Transparency = 0
				end
			end

			for _, piece in pieces do
				local since = -left - piece.At
				if since < 1.6 then
					piece.Flyer.Move(
						piece.From + piece.Way * since - Vector3.new(0, 12 * since * since, 0),
						CFrame.Angles(7 * since, 5 * since, 0),
						1 - since / 1.6,
						false
					)
				elseif piece.IsOn then
					piece.IsOn = false
					piece.Flyer.Land()
				end
			end
			if -left > nextPiece and left > 1.4 then
				turnOf = turnOf % #pieces + 1
				local piece = pieces[turnOf]
				if not piece.IsOn then
					piece.At, piece.From, piece.IsOn =
						-left, position + random:NextUnitVector() * 0.5 * size, true
					piece.Way = rock.Direction * random:NextNumber(70, 125) + random:NextUnitVector() * 58
					piece.Flyer.Start(random:NextNumber(1.6, 3.4))
				end
				nextPiece = -left + random:NextNumber(0.45, 1.1)
			end

			local close = smooth(Timeline.GIANT_WARNING, 0, left)
			if left < Timeline.GIANT_WARNING then
				if not isGlaring then
					isGlaring = true
					glare:Emit(1)
				end
				glare.Size = NumberSequence.new(R * (2.4 + 9 * close * close))
				glare.Transparency = NumberSequence.new(1 - (0.12 + 0.6 * close * close))
			end
			stage.Glare = close * close
		elseif not hasLanded then
			hasLanded = true
			flyer.Land()
			for _, piece in pieces do
				piece.Flyer.Land()
			end
			for _, part in parts do
				part.Transparency = 1
			end
			for index = 1, math.min(3, stage.Tier.Lamps // 2) do
				local angle = index / 3 * TAU
				lamps[index] = Instance.new("PointLight")
				lamps[index].Color, lamps[index].Range = Look.LAMP, 60
				local holder: Part = Kit.part(own, "Part", {
					Name = "Light",
					Transparency = 1,
					Size = Vector3.one,
					Position = rock.Place + Vector3.new(math.cos(angle) * R, 18, math.sin(angle) * R),
					Parent = stage.Base,
				})
				lamps[index].Parent = holder
			end
		end
		if left < READY and not puffs then
			puffs = Puffs.new(puffStage)
			cloud(puffs, puffStage, R, soil)
		end
		if left <= 0 then
			local since = -left
			local heat = (1 - smooth(0, 4.5, since)) ^ 1.4
			stage.Glare = heat
			glare.Size = NumberSequence.new(R * (13 - 4 * smooth(0, 4, since)))
			glare.Transparency = NumberSequence.new(1 - 0.75 * heat)
			glare.Color = Kit.glow(0.35 + 0.4 * heat)
			for _, lamp in lamps do
				lamp.Brightness = 7 * heat
				lamp.Enabled = heat > 0.02
			end
		end
		if puffs then
			puffStage.Night, puffStage.Strain = stage.Night, stage.Strain
			puffs:Update(-left, camera)
		end
	end
end
