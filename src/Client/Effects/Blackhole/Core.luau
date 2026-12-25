--!strict
--[[
	The black in the middle, and what the light around it does: the ring of light that went around it more than once before
	it got here, a second and thin picture of the disk below, the glow of all that, the dark around it, and stars from behind
	it that are smeared into arcs. The arcs slide around it when somebody walks, as they would.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

local TAU = 2 * math.pi
--- Radius of the ring of light, in those of the black, and its pieces.
local RING, PIECES = 1.05, 8
--- How large the dark and the glow around it are, in radii of the black, and how solid.
local DARK, DARK_DAY, DARK_NIGHT = 30, 0.94, 0.6
local HALO, HALO_OPACITY = 11, 0.3
--- How many times the dark lies on itself, which makes it wide and yet deep in the middle.
local DARKS = 2
--- Seconds until the dark and the glow are made anew. No particle can last longer than 20.
local LASTS = 19
--- Where arcs of stars are, how long they are at most, in radians, and how fast they slide when somebody walks around it.
local STARS, ARC, SLIDES = NumberRange.new(1.75, 6.5), 1.1, 0.6

type Hoop = {
	Beams: { Beam },
	Wide: number,
	Opacity: number,
	Radius: number,
	From: number,
	Ends: { Attachment },
}
type Star = {
	From: Attachment,
	To: Attachment,
	Beam: Beam,
	Radius: number,
	Angle: number,
	Arc: number,
	Wide: number,
}

--- A place on a circle that faces the camera, whose X axis goes along it.
local function onCircle(radius: number, angle: number, ahead: number): CFrame
	local out = Vector3.new(math.cos(angle), math.sin(angle), 0)
	local along = Vector3.new(-out.Y, out.X, 0)
	return CFrame.fromMatrix(out * radius + Vector3.new(0, 0, ahead), along, out)
end
--- What makes a curve follow a part of a circle.
local function curveOf(radius: number, angle: number): number
	return 4 / 3 * math.tan(angle / 4) * radius
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local tier, holder = stage.Tier, stage.Lens
	local random = Random.new(stage.Seed + 23)
	local ball: Part = Kit.part(scope, "Part", {
		Name = "Black",
		Shape = Enum.PartType.Ball,
		-- The only material that shows no light on it.
		Material = Enum.Material.Neon,
		Color = Look.BLACK,
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(stage.Middle),
		Parent = stage.Base,
	})

	--- A circle of ribbons, or a part of one, that is brighter on the left.
	local hoops: { Hoop } = {}
	local function hoop(
		name: string,
		radius: number,
		wide: number,
		opacity: number,
		color: Color3,
		from: number,
		to: number
	)
		local own: Hoop =
			{ Beams = {}, Wide = wide, Opacity = opacity, Radius = radius, From = from, Ends = {} }
		table.insert(hoops, own)
		local step = (to - from) / PIECES
		local isWhole = to - from > TAU - 0.01
		for index = 1, PIECES + 1 do
			own.Ends[index] = New(scope, "Attachment", { Parent = holder })
		end
		for index = 1, PIECES do
			local keys: { any }, fade: { number } = {}, {}
			for key = 0, 2 do
				local share = (index - 1 + key / 2) / PIECES
				local angle = from + (to - from) * share
				table.insert(keys, key / 2)
				table.insert(keys, Kit.scale(color, 0.78 - 0.34 * math.cos(angle)))
				table.insert(fade, key / 2)
				table.insert(fade, if isWhole then 1 else math.sin(math.pi * share) ^ 0.6)
			end
			local beam: Beam = New(scope, "Beam", {
				Name = name,
				Texture = Kit.GLOW,
				TextureMode = Enum.TextureMode.Stretch,
				TextureLength = 0.001,
				TextureSpeed = 0,
				FaceCamera = true,
				LightEmission = 1,
				LightInfluence = 0,
				Segments = 8,
				Enabled = false,
				Color = Kit.colors(keys),
				Transparency = Kit.fade(fade, opacity),
				Attachment0 = own.Ends[index],
				Attachment1 = own.Ends[index + 1],
				Parent = holder,
			})
			beam:SetTextureOffset(0.5)
			own.Beams[index] = beam
		end
		return step
	end
	hoop("Ring", RING, 0.13, 1, Look.RING, 0, TAU)
	hoop("RingGlow", RING + 0.03, 0.62, 0.5, Look.gas(0.6, 1), 0, TAU)
	-- The disk as it is seen from below.
	hoop("Second", RING + 0.1, 0.24, 0.85, Look.gas(0.72, 1), 1.04 * math.pi, 1.96 * math.pi)

	local center: Attachment = New(scope, "Attachment", { Parent = stage.Base })
	center.WorldPosition = stage.Middle
	local dark: ParticleEmitter = Kit.light(scope, {
		Name = "Dark",
		Color = Kit.color(Look.DARK),
		LightEmission = 0,
		Parent = center,
	})
	local halo: ParticleEmitter =
		Kit.light(scope, { Name = "Halo", Color = Look.HALO, ZOffset = 1, Parent = center })

	local sky: Part = Kit.part(scope, "Part", {
		Name = "Stars",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(stage.Middle),
		Parent = stage.Base,
	})
	local stars: { Star } = {}
	for index = 1, tier.Stars do
		-- Most of them close to it, where more of the sky is pressed together.
		local share = ((index - random:NextNumber()) / tier.Stars) ^ 1.3
		local radius = STARS.Min + (STARS.Max - STARS.Min) * share
		local from: Attachment = New(scope, "Attachment", { Parent = sky })
		local to: Attachment = New(scope, "Attachment", { Parent = sky })
		local beam: Beam = New(scope, "Beam", {
			Name = "Star",
			Texture = Kit.GLOW,
			TextureMode = Enum.TextureMode.Stretch,
			TextureLength = 0.001,
			TextureSpeed = 0,
			FaceCamera = true,
			LightEmission = 1,
			LightInfluence = 0,
			Segments = 8,
			Enabled = false,
			Color = Kit.color(Look.STARS[random:NextInteger(1, #Look.STARS)]),
			Attachment0 = from,
			Attachment1 = to,
			Parent = sky,
		})
		beam:SetTextureOffset(0.5)
		beam.Transparency = Kit.fade(
			{ 0, 0, 0.35, 0.8, 0.5, 1, 0.65, 0.8, 1, 0 },
			random:NextNumber(0.25, 0.9) * (1 - 0.45 * share)
		)
		stars[index] = {
			From = from,
			To = to,
			Beam = beam,
			Radius = radius,
			Angle = random:NextNumber(0, TAU),
			-- The closer the longer.
			Arc = ARC * (STARS.Min / radius) ^ 2.1 * random:NextNumber(0.35, 1),
			Wide = random:NextNumber(0.035, 0.09) * (0.8 + 0.12 * radius),
		}
	end

	local size, shown, lit = -1, false, 0
	local function resize()
		size = stage.Radius
		ball.Size = Vector3.one * 2 * size
		for _, own in hoops do
			local whole = if own.From == 0 then TAU else 0.92 * math.pi
			local step = whole / PIECES
			for index, ending in own.Ends do
				-- In front of the edge of the black as the camera sees it.
				ending.CFrame = onCircle(own.Radius * size, own.From + step * (index - 1), 0.35 * size)
			end
			for _, beam in own.Beams do
				local curve = curveOf(own.Radius * size, step)
				beam.CurveSize0, beam.CurveSize1 = curve, curve
				beam.Width0, beam.Width1 = own.Wide * size, own.Wide * size
				beam.ZOffset = 0.2 * size
			end
		end
		for _, star in stars do
			local radius = star.Radius * size
			star.From.CFrame = onCircle(radius, star.Angle - star.Arc / 2, 0)
			star.To.CFrame = onCircle(radius, star.Angle + star.Arc / 2, 0)
			local curve = curveOf(radius, star.Arc)
			star.Beam.CurveSize0, star.Beam.CurveSize1 = curve, curve
			star.Beam.Width0, star.Beam.Width1 = star.Wide * size, star.Wide * size
		end
	end

	return function(camera)
		local isThere = stage.Radius > 0.02
		if isThere ~= shown then
			shown = isThere
			ball.Transparency = if isThere then 0 else 1
			for _, own in hoops do
				for _, beam in own.Beams do
					beam.Enabled = isThere
				end
			end
			for _, star in stars do
				star.Beam.Enabled = isThere
			end
			lit = -LASTS - 1
		end
		if not isThere then
			dark.Transparency, halo.Transparency = Kit.CLEAR, Kit.CLEAR
			return
		end
		if stage.T - lit > LASTS then
			lit = stage.T
			dark:Clear()
			halo:Clear()
			dark:Emit(DARKS)
			halo:Emit(1)
		end
		if math.abs(stage.Radius - size) > 0.004 * stage.Radius then
			resize()
		end
		local facing = stage.Lens.CFrame
		local eye = camera.CFrame.Position - stage.Middle
		sky.CFrame = facing * CFrame.Angles(0, 0, SLIDES * math.atan2(eye.Z, eye.X) + 0.01 * stage.Turned)

		dark.Size = NumberSequence.new(DARK * size)
		dark.ZOffset = -4 * size
		dark.Transparency =
			NumberSequence.new(1 - (DARK_DAY + (DARK_NIGHT - DARK_DAY) * stage.Night) * stage.Left)
		halo.Size = NumberSequence.new(HALO * size)
		halo.Transparency = NumberSequence.new(1 - math.min(HALO_OPACITY * stage.Glow, 0.8) * stage.Left)
	end
end
