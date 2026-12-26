--!strict
--[[
	The wall of dust that comes. Smoke alone is thin, and enough of it to hide a bright sky would be too much for a phone. So
	the mass is made of large balls that overlap, dull and lit by the sun of the game: light above, in their own shade below.
	They swell out of the front, rise and sink back into it, so it boils. Smoke in the same colors covers them, frays the top,
	and spills over the ground ahead of the foot, where all of it vanishes.

	It comes at the same speed all the way, through the houses and over the camera. The last stretch of that is Front, behind
	which the balls fall back, so that they never get closer than the last shell of Air. That is thick when the front gets here, and
	shows from there on what it is like inside.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.SandstormTimeline)

--- Studs from its middle to where it ends at both sides, and how far those ends are ahead, since it reaches around us.
local WIDE, AHEAD = 2000, 520
--- At this many studs from the middle everything is twice as large and as far apart. In the middle it gets close to us.
local COARSER = 2800
--- The height for which the numbers in Tiers are meant.
local USUAL = 430
--- Seconds in which it comes up over the horizon.
local RISES = 5
--- Devices that draw less smoke than this have none ahead of the foot, only Air.
local HAZY = 3
--- Studs to its front from which on there is less smoke, for how much of the screen each cloud covers.
local FULL = 620
--- Clouds that run ahead of the front and fly past the camera: how many studs away they come into being, how fast they are, as a
--- part of the speed of the wall, for how many seconds, and between which distances of the front.
local RUSH, RUNS, STAYS = 120, NumberRange.new(0.9, 1.25), NumberRange.new(1.7, 2.3)
local RUSHES = NumberRange.new(-70, 300)
--- Studs to the front between which the balls fall back behind Front, and how much farther than to the last shell of Air.
local FALLS, SPARE = NumberRange.new(160, 640), 90
--- What makes up the mass, in parts of its height: how high the middle of a row is, how large its balls are and how much they
--- differ, how far behind the foot it is, and how far they are apart, in their own size. The first ones are the inside, which
--- closes every gap, and dark. All of them end below the top, which is smoke alone, or it would have round outlines.
local ROWS = {
	{ At = 0.1, Size = 0.36, Varies = 0.1, Behind = 0.5, Apart = 1, Tone = 0 },
	{ At = 0.5, Size = 0.34, Varies = 0.15, Behind = 0.66, Apart = 1, Tone = 0.3 },
	{ At = 0.04, Size = 0.2, Varies = 0.35, Behind = 0.18, Apart = 1.15, Tone = 0.08 },
	{ At = 0.3, Size = 0.19, Varies = 0.4, Behind = 0.3, Apart = 1.2, Tone = 0.36 },
	{ At = 0.56, Size = 0.18, Varies = 0.45, Behind = 0.42, Apart = 1.2, Tone = 0.62 },
	{ At = 0.66, Size = 0.15, Varies = 0.5, Behind = 0.6, Apart = 1.1, Tone = 0.8 },
}
--- Balls that swell out of it: how large they are, how far they come out, in their own size, how far they rise, and seconds.
local LOBE, OUT, RISE, LASTS = NumberRange.new(0.06, 0.15), 0.28, 0.22, NumberRange.new(6, 11)

--- How far ahead of its middle the wall is at a place to the side.
local function curve(x: number): number
	return AHEAD * (x / WIDE) ^ 2
end

export type Wall = {
	--- Distance to its front, whether the sun is behind it, from 0 to 1, and how much of it is there. It sinks to the ground
	--- when there is less. With less motion few clouds come at us.
	Update: (
		eye: Vector3,
		distance: number,
		t: number,
		back: number,
		amount: number,
		strain: number,
		isReduced: boolean
	) -> (),
	--- A place in it for a light, and its size. X is from -1 to 1, and Y from 0 to 1.
	Glow: (x: number, y: number, light: number) -> (),
	--- It never comes back.
	Destroy: () -> (),
}

type Ball = {
	X: number,
	Y: number,
	Z: number,
	Radius: number,
	Phase: number,
	--- For one that swells out and sinks back, how long that takes.
	Seconds: number?,
}
type Piece = {
	X: number,
	Wide: number,
	Rows: { { Part: Part, Clouds: ParticleEmitter, Kind: any } },
}

return function(
	scope: Scope.Scope,
	parent: Instance,
	tier: Tiers.Tier,
	heading: Vector3,
	height: number,
	ground: number,
	edge: number,
	seed: number
): Wall
	local own = scope:Child()
	local base: Part = Kit.part(own, "Part", {
		Name = "Wall",
		Transparency = 1,
		Size = Vector3.one,
		Parent = parent,
	})
	local random = Random.new(seed)
	local noise = seed % 991 + 0.3
	--- A lower one isn't made of more balls because they are smaller.
	local coarse = tier.Coarse * math.max(USUAL / height, 1) ^ 0.8
	--- Clouds are as large as it is high, so it takes fewer.
	local fewer = (USUAL / height) ^ 1.7
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local balls: { Ball } = {}

	--- How high it is at a place to the side, as a part of its height. Lower towards its ends.
	local function crest(x: number, t: number): number
		local share = x / WIDE
		return (1 - 0.45 * share * share)
			* (
				0.86
				+ 0.34 * math.noise(noise, x / 520, 0.035 * t)
				+ 0.16 * math.noise(noise + 7, x / 190, 0.06 * t)
			)
	end
	local function newBall(x: number, y: number, z: number, radius: number, tone: number, seconds: number?)
		local color = Look.mass(tone + random:NextNumber(-0.03, 0.03))
		table.insert(balls, {
			X = x,
			Y = y,
			Z = z,
			Radius = radius,
			Phase = random:NextNumber(0, 100),
			Seconds = seconds,
		})
		table.insert(
			parts,
			Kit.part(own, "Part", {
				Name = "Mass",
				Shape = Enum.PartType.Ball,
				-- The dullest one that has no pattern.
				Material = Enum.Material.Snow,
				Color = color,
				Size = Vector3.one * math.min(2 * radius, 2000),
				Parent = base,
			})
		)
		table.insert(frames, CFrame.identity)
	end
	--- Goes from one end to the other, in steps that get larger away from the middle.
	local function along(step: number, visit: (x: number, larger: number) -> ())
		local most = COARSER * math.log(1 + WIDE / COARSER)
		local count = math.ceil(2 * most / step)
		for index = 0, count do
			local at = (index / count * 2 - 1) * most
			local larger = math.exp(math.abs(at) / COARSER)
			visit(math.sign(at) * COARSER * (larger - 1), larger)
		end
	end
	for index, row in ROWS do
		local isInside = index <= 2
		local size = row.Size * height * if isInside then 1 else coarse
		along(size * row.Apart, function(x, larger)
			local radius = size * larger * (1 + random:NextNumber(-row.Varies, row.Varies))
			newBall(
				x + random:NextNumber(-0.25, 0.25) * size,
				row.At + if isInside then 0 else random:NextNumber(-0.07, 0.07),
				row.Behind * height + 0.4 * (radius - size),
				radius,
				row.Tone
			)
		end)
	end
	for _ = 1, tier.Lobes do
		local at = random:NextNumber(-1, 1)
		-- Most of them where we look.
		local x = math.sign(at) * WIDE * 0.7 * math.abs(at) ^ 1.6
		local y = random:NextNumber(0, 0.46)
		newBall(
			x,
			y,
			0,
			height
				* coarse
				* (LOBE.Min + (LOBE.Max - LOBE.Min) * random:NextNumber() ^ 1.5)
				* (1 + 0.5 * math.abs(x) / COARSER),
			0.16 + 0.85 * y,
			random:NextNumber(LASTS.Min, LASTS.Max)
		)
	end

	--- How far behind the foot its face is at some height.
	local function face(y: number): number
		return height * (0.02 + 0.55 * y ^ 1.3)
	end
	local function frameOf(ball: Ball, t: number, much: number): CFrame
		local x, y, z = ball.X, ball.Y, ball.Z
		local top = crest(x, t) * much
		local seconds = ball.Seconds
		if seconds then
			local u = (t / seconds + ball.Phase) % 1
			-- Out of the wall and back into it. Nobody sees it start anew inside.
			z = face(y + RISE * u) + ball.Radius * (1.2 - (OUT + 1.2) * math.sin(math.pi * u))
			y += RISE * u
		else
			y += 0.035 * math.noise(noise + 20, ball.Phase, 0.22 * t)
			z += 0.05 * height * math.noise(noise + 30, ball.Phase, 0.18 * t)
		end
		-- One that is as high as the top of the wall doesn't stand out of it by all of its size.
		return CFrame.new(x, y * top * height - (1 - much) * ball.Radius * 1.4, z - curve(x))
	end

	--- What boils in front of the balls: how large, how many, where, and how it looks. GLOW is dense and has no edge at all, so
	--- it melts them together. SMOKE has the pattern of real dust.
	local KINDS: { any } = {
		{
			-- The air ahead of the foot, thin and low, in which the ground vanishes.
			Name = "Haze",
			Texture = Kit.GLOW,
			At = 0.01,
			Tall = 0.02,
			Ahead = 0.5,
			Deep = 0.6,
			Size = 0.36,
			-- Wide and low.
			Squash = -0.8,
			Rate = 0.4,
			Tone = 0.66,
			Lasts = 4,
			Up = 2,
			-- Close to us Air has it.
			Until = 500,
			Fade = { 0, 0, 0.3, 0.42, 0.7, 0.36, 1, 0 },
		},
		{
			-- The skirt that spills forward over the ground and hides the foot.
			Name = "Skirt",
			Texture = Kit.GLOW,
			At = 0.03,
			Tall = 0.05,
			Ahead = 0.07,
			Deep = 0.14,
			Size = 0.4,
			Squash = -0.35,
			Rate = 0.6,
			Tone = 0.42,
			Lasts = 3.5,
			Up = 9,
			Fade = { 0, 0, 0.2, 0.85, 0.65, 0.8, 1, 0 },
		},
		{
			-- What melts the balls together.
			Name = "Mist",
			Texture = Kit.GLOW,
			At = 0.38,
			Tall = 0.56,
			Ahead = 0,
			Deep = 0.08,
			Size = 0.36,
			Squash = 0,
			Rate = 1,
			Tone = 0.6,
			Lasts = 4.5,
			Up = 14,
			Fade = { 0, 0, 0.3, 0.7, 0.65, 0.6, 1, 0 },
		},
		{
			Name = "Billow",
			Texture = Kit.SMOKE,
			At = 0.36,
			Tall = 0.52,
			Ahead = 0,
			Deep = 0.1,
			Size = 0.34,
			Squash = 0,
			Rate = 1.5,
			Tone = 0.68,
			Lasts = 4.5,
			Up = 18,
			Fade = { 0, 0, 0.25, 1, 0.65, 0.95, 1, 0 },
		},
		{
			-- What hides the round tops of the highest balls: dense, and without an edge.
			Name = "Crest",
			Texture = Kit.GLOW,
			At = 0.7,
			Tall = 0.12,
			Ahead = -0.3,
			Deep = 0.1,
			Size = 0.34,
			Squash = -0.2,
			Rate = 1.4,
			Tone = 0.86,
			Lasts = 4.5,
			Up = 6,
			Fade = { 0, 0, 0.22, 0.95, 0.65, 0.9, 1, 0 },
		},
		{
			-- The frayed top.
			Name = "Fringe",
			Texture = Kit.SMOKE,
			At = 0.77,
			Tall = 0.14,
			Ahead = -0.34,
			Deep = 0.1,
			Size = 0.25,
			Squash = 0,
			Rate = 2.6,
			Tone = 0.95,
			Lasts = 4.5,
			Up = 7,
			Fade = { 0, 0, 0.22, 1, 0.6, 0.9, 1, 0 },
		},
	}
	local pieces: { Piece } = {}
	do
		local count = tier.Pieces
		local most = COARSER * math.log(1 + 0.8 * WIDE / COARSER)
		local function border(index: number): number
			local at = (index / count * 2 - 1) * most
			return math.sign(at) * COARSER * (math.exp(math.abs(at) / COARSER) - 1)
		end
		for index = 1, count do
			local from, to = border(index - 1), border(index)
			local piece: Piece = { X = (from + to) / 2, Wide = to - from, Rows = {} }
			for _, kind in KINDS do
				if kind.Name == "Haze" and tier.Smoke < HAZY then
					continue
				end
				local part: Part = Kit.part(own, "Part", {
					Name = kind.Name,
					Transparency = 1,
					Size = Vector3.new(piece.Wide, kind.Tall * height, kind.Deep * height),
					Parent = parent,
				})
				local size = kind.Size * height * tier.Puff * (1 + 0.35 * math.abs(piece.X) / COARSER)
				table.insert(piece.Rows, {
					Part = part,
					Kind = kind,
					Clouds = Kit.emitter(own, {
						Name = kind.Name,
						Texture = kind.Texture,
						LockedToPart = true,
						-- In front of the balls that it is meant to cover.
						ZOffset = 0.2 * height,
						Lifetime = NumberRange.new(0.75 * kind.Lasts, 1.25 * kind.Lasts),
						EmissionDirection = Enum.NormalId.Top,
						Speed = NumberRange.new(0.3 * kind.Up, 1.3 * kind.Up),
						SpreadAngle = Vector2.new(40, 40),
						Rotation = if kind.Squash == 0 then NumberRange.new(0, 360) else NumberRange.new(0),
						RotSpeed = if kind.Squash == 0 then NumberRange.new(-16, 16) else NumberRange.new(0),
						Squash = NumberSequence.new(kind.Squash :: number),
						Size = Kit.numbers({ 0, 0.6, 1, 1.15 }, size, 0.42),
						Transparency = Kit.fade(kind.Fade),
						Enabled = true,
						Parent = part,
					}),
				})
			end
			pieces[index] = piece
		end
	end

	-- The last of the way the clouds of the wall would cover the screen many times over. So then there are fewer of them, and
	-- others that fly past.
	local rush: Part = Kit.part(own, "Part", {
		Name = "Rush",
		Transparency = 1,
		Size = Vector3.new(230, 90, 30),
		Parent = parent,
	})
	local rushes: { { Clouds: ParticleEmitter, Rate: number } } = {}
	for index, tone in { 0, 0.3, 0.9 } do
		rushes[index] = {
			-- More of the dark ones, which look closer.
			Rate = ({ 0.4, 0.33, 0.27 })[index],
			Clouds = Kit.emitter(own, {
				Name = "Rush",
				Texture = Kit.SMOKE,
				Color = Kit.color(Look.mass(tone)),
				Lifetime = STAYS,
				EmissionDirection = Enum.NormalId.Front,
				Speed = NumberRange.new(RUNS.Min * Timeline.SPEED, RUNS.Max * Timeline.SPEED),
				SpreadAngle = Vector2.new(9, 5),
				RotSpeed = NumberRange.new(-40, 40),
				Size = Kit.numbers({ 0, 0.7, 1, 1.4 }, 60 * tier.Puff, 0.45),
				Transparency = Kit.fade({ 0, 0, 0.25, 0.9, 0.6, 0.8, 1, 0 }),
				Enabled = true,
				Parent = rush,
			}),
		}
	end

	local from: Attachment = New(own, "Attachment", { Parent = base })
	local to: Attachment = New(own, "Attachment", { Parent = base })
	local glow: Beam = New(own, "Beam", {
		Name = "Lightning",
		Attachment0 = from,
		Attachment1 = to,
		Segments = 1,
		FaceCamera = true,
		LightInfluence = 0,
		LightEmission = 0.9,
		Texture = Kit.GLOW,
		TextureMode = Enum.TextureMode.Stretch,
		TextureLength = 1,
		TextureSpeed = 0,
		Color = Kit.color(Look.LIGHTNING),
		Enabled = false,
		Parent = base,
	})

	local painted, isEmitted = -1, false
	return {
		Update = function(eye, distance, t, back, amount, strain, isReduced)
			if amount <= 0 then
				return
			end
			local much = amount * math.clamp(0.25 + 0.75 * t / RISES, 0, 1)
			much = much * much * (3 - 2 * much)
			local front = eye - heading * distance
			local place = CFrame.lookAlong(Vector3.new(front.X, ground, front.Z), heading)
			base.CFrame = place
			local fallen = (edge + SPARE) * math.clamp((FALLS.Max - distance) / (FALLS.Max - FALLS.Min), 0, 1)
			for index, ball in balls do
				frames[index] = place * CFrame.new(0, 0, fallen) * frameOf(ball, t, much)
			end
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

			rush.CFrame = CFrame.lookAlong(eye - heading * RUSH + Vector3.yAxis * 28, heading)
			local many = if distance > RUSHES.Min
				then 1.5 * tier.Rush * strain * math.clamp((RUSHES.Max - distance) / 150, 0, 1) * amount
				else 0
			for _, one in rushes do
				one.Clouds.Rate = many * one.Rate * if isReduced then 0.4 else 1
			end

			local shade = math.round(back * 12) / 12
			local isNew = shade ~= painted
			painted = shade
			for _, piece in pieces do
				local top = crest(piece.X, t) * much
				for _, row in piece.Rows do
					local kind = row.Kind
					row.Part.CFrame = place
						* CFrame.new(piece.X, kind.At * height * top, -kind.Ahead * height - curve(piece.X))
					-- What is close covers much more of the screen, and it gets closer while it lasts.
					local near = distance
						- curve(piece.X)
						- 0.35 * kind.Lasts * Timeline.SPEED
						- (kind.Until or 0)
					local rate = tier.Smoke
						* fewer
						* strain
						* kind.Rate
						* (piece.Wide / 500) ^ 0.5
						* math.clamp(near / FULL, 0, 1) ^ 2
					row.Clouds.Rate = rate * if amount < 1 then 0 else 1
					if isNew then
						-- The sun gets through where it is thin.
						local tone = kind.Tone
						local isTop = kind.Name == "Fringe"
						local color = (if isTop then Look.FRINGE else Look.mass(tone)):Lerp(
							Look.RIM,
							0.45 * shade * math.max(tone - 0.5, 0) * 2
						)
						local dark = if isTop then 1 else 0.62
						row.Clouds.Color =
							Kit.colors({ 0, Kit.scale(color, dark), 0.5, color, 1, Kit.scale(color, 1.12) })
						row.Clouds.LightEmission = 0.12 * shade * tone
					end
					if not isEmitted then
						row.Clouds:Emit(math.ceil(rate * kind.Lasts))
					end
				end
			end
			isEmitted = true
		end,
		Glow = function(x, y, light)
			glow.Enabled = light > 0.02
			if glow.Enabled then
				local wide = 0.75 * height
				local middle = Vector3.new(x * WIDE * 0.5, y * height, -0.25 * height)
				from.Position, to.Position = middle - Vector3.xAxis * wide, middle + Vector3.xAxis * wide
				glow.Width0, glow.Width1 = 2 * wide, 2 * wide
				glow.Brightness = light
			end
		end,
		Destroy = function()
			own:Destroy()
		end,
	}
end
