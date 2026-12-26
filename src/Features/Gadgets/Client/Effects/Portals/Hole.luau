--!strict
--[[
	One portal: an oval of light whose rim lives, with a picture of the other side in it, or a swirl while it leads nowhere.

	The picture is like that through frosted glass: thin rows across the oval, whose colours run from one to the next of what this
	device sees on the other side, see Through. A ViewportFrame would show it sharp, but needs a second copy of everything around the other side, has no terrain,
	sky, shadows or particles, and would have to be drawn again in every frame, for each of them.

	Everything lies on parts at the wall that never move. The picture is on a SurfaceGui, the rest is made of beams that face the
	camera, since how a beam lies that doesn't is nowhere written down. How many of all there are depends on the device.
]]

local Holes = require("@Features/Gadgets/Shared/Portals")
local Lightning = require("@Client/Effects/Lightning/Look")
local Look = require("./Look")
local Make = require("@Client/Effects/Wield/Make")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")

export type Hole = {
	Frame: CFrame,
	--- One more frame, with how far it is open, 0 to 1, whether it leads somewhere, and the seconds since the last one.
	Step: (open: number, leads: boolean, dt: number) -> (),
	--- Something has gone through.
	Ripple: () -> (),
	--- The places of the picture that are looked through: where each is on the oval, from the middle, in studs.
	Spots: { Vector2 },
	--- Gives each its colour.
	Paint: (colors: { Color3 }) -> (),
}
--- What a device draws of each: pieces of the rim, arms of the swirl, places across and up that are looked through, rows of the
--- picture, and specks per second.
export type Tier = { Rim: number, Arms: number, Across: number, Up: number, Rows: number, Specks: number }

local TIERS: { [string]: Tier } = {
	low = { Rim = 10, Arms = 3, Across = 4, Up = 6, Rows = 18, Specks = 5 },
	medium = { Rim = 14, Arms = 4, Across = 6, Up = 9, Rows = 28, Specks = 12 },
	high = { Rim = 18, Arms = 5, Across = 8, Up = 12, Rows = 40, Specks = 20 },
}

local HALF_WIDE, HALF_TALL = Holes.WIDE / 2, Holes.TALL / 2
--- Studs in front of the wall: the dark behind it, the picture, the swirl and the rim.
local BACK, PICTURE, SWIRL, RIM = 0.03, 0.07, 0.11, 0.16
--- How much of the oval the picture fills, pixels per stud, seconds between two of its changes, and how much of the light of the rim
--- lies on it.
local FILLS, SHARPNESS, CHANGES, TINTS = 0.98, 20, 0.05, 0.1
--- The ends of a row, which fade out.
local SOFT = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.07, 0),
	NumberSequenceKeypoint.new(0.93, 0),
	NumberSequenceKeypoint.new(1, 1),
})
--- Seconds after a look at the other side in which the colours still change.
local SETTLES = 0.6
--- Studs that the rim is wide, and how much it swells.
local WIDE, SWELLS = 0.72, 0.3

local function ellipse(angle: number, share: number): Vector2
	return Vector2.new(math.cos(angle) * HALF_WIDE * share, math.sin(angle) * HALF_TALL * share)
end

return function(scope: Scope.Scope, parent: Instance, frame: CFrame, which: number, tierName: string): Hole
	local colors = Look.COLORS[which]
	local tier = TIERS[tierName] or TIERS.medium
	local base = Make.Base(scope, "KeystonePortal", parent)
	base.CFrame = frame
	--- Its axes: right as seen from the front is -X of the frame, which looks out along -Z.
	local function put(at: Vector2, out: number, along: Vector2): CFrame
		local way = if along.Magnitude > 1e-4 then along.Unit else Vector2.xAxis
		return CFrame.fromMatrix(
			Vector3.new(at.X, at.Y, -out),
			Vector3.new(way.X, way.Y, 0),
			Vector3.new(-way.Y, way.X, 0)
		)
	end
	local function attach(): Attachment
		return New(scope, "Attachment", { Parent = base })
	end
	local function beam(from: Attachment, to: Attachment, more: { [string]: any }): Beam
		return New(scope, "Beam", {
			Attachment0 = from,
			Attachment1 = to,
			LightInfluence = 0,
			TextureMode = Enum.TextureMode.Stretch,
			TextureSpeed = 0,
			TextureLength = 1,
			Parent = base,
		}, nil, more)
	end

	-- The dark behind everything, which closes the wall.
	local dark: Part = Make.Part(scope, {
		Name = "Hole",
		Color = Look.DARK,
		Material = Enum.Material.SmoothPlastic,
		Size = Vector3.new(0.1, 0.1, 0.06),
		CFrame = frame * CFrame.new(0, 0, -BACK),
		Parent = parent,
	})
	New(scope, "SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = dark })

	-- The picture, on the front of something as large as the oval.
	local pane = Make.Base(scope, "KeystonePortalPicture", parent)
	pane.Size = Vector3.new(Holes.WIDE, Holes.TALL, 0.02)
	pane.CFrame = frame * CFrame.new(0, 0, -PICTURE)
	local gui: SurfaceGui = New(scope, "SurfaceGui", {
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = SHARPNESS,
		LightInfluence = 0,
		Brightness = 1,
		ClipsDescendants = true,
		Active = false,
		Parent = pane,
	})
	local spots: { Vector2 } = {}
	--- The colour at each, and that which it changes to. By rows from below, each from where X is negative.
	local now: { Color3 }, goal: { Color3 } = {}, {}
	for y = 1, tier.Up do
		for x = 1, tier.Across do
			table.insert(
				spots,
				Vector2.new(
					((x - 1) / (tier.Across - 1) * 2 - 1) * HALF_WIDE * FILLS,
					((y - 1) / (tier.Up - 1) * 2 - 1) * HALF_TALL * FILLS
				)
			)
			table.insert(now, colors.Deep)
			table.insert(goal, colors.Deep)
		end
	end
	--- The colour of a place, by shares of the way across and up.
	local function colorAt(across: number, up: number): Color3
		local x, y = across * (tier.Across - 1), up * (tier.Up - 1)
		local left, low = math.min(math.floor(x), tier.Across - 2), math.min(math.floor(y), tier.Up - 2)
		local first = low * tier.Across + left + 1
		local below = now[first]:Lerp(now[first + 1], x - left)
		local above = now[first + tier.Across]:Lerp(now[first + tier.Across + 1], x - left)
		return below:Lerp(above, y - low):Lerp(colors.Main, TINTS)
	end
	--- Rows, each nearly as wide as the oval is at its outer side, so that no corner lies over the rim.
	local rows: { { Frame: Frame, Gradient: UIGradient, Up: number, Half: number } } = {}
	for index = 1, tier.Rows do
		local up = (index - 0.5) / tier.Rows
		local off = math.abs(up * 2 - 1) + 0.6 / tier.Rows
		local row: Frame = New(scope, "Frame", {
			BorderSizePixel = 0,
			BackgroundColor3 = Look.WHITE,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Parent = gui,
		})
		rows[index] = {
			Frame = row,
			Gradient = New(scope, "UIGradient", { Transparency = SOFT, Parent = row }) :: UIGradient,
			Up = up,
			Half = math.sqrt(1 - off * off) / 2 * FILLS,
		}
	end
	--- How much of the picture isn't seen, 0 to 1.
	local clear = 1
	local function paint()
		for _, row in rows do
			local stops = {}
			for index = 0, tier.Across - 1 do
				-- Seen from the front, X is larger on the left.
				local at = index / (tier.Across - 1)
				local across = 0.5 + (0.5 - at) * 2 * row.Half
				stops[index + 1] = { At = at, Color = colorAt(across, row.Up) }
			end
			row.Gradient.Color = Look.Stops(stops)
		end
		-- What is behind the rows has the colour of the picture as well, so that their steps don't show against the rim.
		dark.Color = Look.DARK:Lerp(Look.Mean(now), 1 - clear)
	end

	-- The arms of the swirl, each a soft band that bends towards the middle.
	local arms: { { Beam: Beam, From: Attachment, To: Attachment } } = {}
	for index = 1, tier.Arms do
		local from, to = attach(), attach()
		table.insert(arms, {
			From = from,
			To = to,
			Beam = beam(from, to, {
				Texture = Lightning.SPOT,
				TextureLength = 0.001,
				FaceCamera = true,
				Segments = 10,
				Color = Look.Along(colors.Main, colors.Pale),
				LightEmission = 1,
				Brightness = 1.4,
				Width0 = 1.3,
				Width1 = 0.15,
			}),
		})
		arms[index].Beam:SetTextureOffset(0.5)
	end

	-- The rim: a wide glow and a thin bright line, whose pieces swell one after the other.
	local rim: { { Point: Attachment, Glow: Beam, Line: Beam } } = {}
	local points: { Attachment } = {}
	for index = 1, tier.Rim do
		points[index] = attach()
	end
	for index = 1, tier.Rim do
		local next = points[index % tier.Rim + 1]
		local function make(color: Color3, brightness: number): Beam
			local made = beam(points[index], next, {
				Texture = Lightning.SPOT,
				TextureLength = 0.001,
				FaceCamera = true,
				Segments = 4,
				Color = Look.Along(color),
				LightEmission = 1,
				Brightness = brightness,
			})
			made:SetTextureOffset(0.5)
			return made
		end
		rim[index] = {
			Point = points[index],
			Glow = make(colors.Main, 2),
			Line = make(colors.Pale, 2.6),
		}
	end
	local front: Attachment = New(scope, "Attachment", { CFrame = CFrame.new(0, 0, -1.2), Parent = base })
	local light: PointLight =
		New(scope, "PointLight", { Color = colors.Main, Range = 13, Brightness = 0, Parent = front })
	-- Specks come off all around it, out of a thin box as large as the oval.
	local cloud = Make.Base(scope, "KeystonePortalSpecks", parent)
	cloud.Size = Vector3.new(Holes.WIDE, Holes.TALL, 0.2)
	cloud.CFrame = frame * CFrame.new(0, 0, -0.2)
	local specks: ParticleEmitter = New(scope, "ParticleEmitter", {
		EmissionDirection = Enum.NormalId.Front,
		Shape = Enum.ParticleEmitterShape.Cylinder,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		Rate = tier.Specks,
		Enabled = false,
		Parent = cloud,
	}, nil, Look.Specks(colors))

	local phase = math.random() * 10
	local ripple, wasOpen, wasClear = 0, -1, -1
	--- Whether the rows of the picture aren't where they belong, and seconds since its colours changed.
	local isWavy, sinceChange = false, 0
	--- Seconds in which its colours go on changing.
	local settles = SETTLES
	return {
		Frame = frame,
		Spots = spots,
		Paint = function(new)
			goal = new
			settles = SETTLES
		end,
		Ripple = function()
			ripple = 1
			specks:Emit(if tierName == "low" then 6 else 16)
		end,
		Step = function(open, leads, dt)
			phase += dt * (if Motion.Reduced:get() then 0.35 else 1)
			ripple *= math.exp(-3.2 * dt)
			-- The swirl gives way to the picture once it leads somewhere.
			clear += ((if leads then 0 else 1) - clear) * math.min(4 * dt, 1)
			local isOpen = open > 0.01
			specks.Enabled = open > 0.9
			light.Brightness = open * (1.1 + ripple * 0.8 + 0.12 * math.sin(phase * 2.3))

			if math.abs(open - wasOpen) > 1e-3 then
				dark.Size = Vector3.new(Holes.WIDE * open * 0.98, Holes.TALL * open * 0.98, 0.06)
				dark.Transparency = if isOpen then 0 else 1
			end
			gui.Enabled = isOpen and clear < 0.98
			sinceChange += dt
			settles -= dt
			if gui.Enabled and settles > 0 and sinceChange > CHANGES then
				local share = math.min(7 * sinceChange, 1)
				sinceChange = 0
				for index, color in goal do
					now[index] = now[index]:Lerp(color, share)
				end
				paint()
			end
			if math.abs(open - wasOpen) > 1e-3 or ripple > 0.02 or isWavy then
				isWavy = ripple > 0.02
				for _, row in rows do
					-- It wobbles like water when something went through.
					local wave = ripple * 0.05 * math.sin(phase * 14 - row.Up * 18)
					row.Frame.Position = UDim2.fromScale(0.5 + wave, 0.5 + (0.5 - row.Up) * open * FILLS)
					row.Frame.Size = UDim2.new(row.Half * 2 * open, 0, open * FILLS / tier.Rows, 1)
				end
			end
			if math.abs(clear - wasClear) > 0.01 or math.abs(open - wasOpen) > 1e-3 then
				wasClear = clear
				for _, row in rows do
					row.Frame.BackgroundTransparency = math.clamp(clear, 0, 1)
				end
				local shines = 1 - (0.09 + 0.66 * clear) * open
				for _, arm in arms do
					arm.Beam.Transparency = NumberSequence.new(shines, 1 - (1 - shines) * 0.7)
				end
			end
			for index, arm in arms do
				local angle = -phase * 0.9 + index / #arms * 2 * math.pi
				-- From the rim into the middle, along the way around at first.
				local from, to = ellipse(angle, 0.9 * open), ellipse(angle - 2.2, 0.12 * open)
				local around = ellipse(angle - math.pi / 2, 1)
				local inner = ellipse(angle - 2.2 - math.pi / 2, 1)
				arm.From.CFrame = put(from, SWIRL, around)
				arm.To.CFrame = put(to, SWIRL, inner)
				arm.Beam.CurveSize0, arm.Beam.CurveSize1 = 2.4 * open, 0.6 * open
				arm.Beam.Enabled = isOpen
			end
			for index, piece in rim do
				local angle = index / #rim * 2 * math.pi
				local moves = 1
					+ 0.025 * math.sin(phase * 3 + angle * 3)
					+ 0.02 * math.sin(phase * 4.7 - angle * 2)
				local at = ellipse(angle, open * (moves + ripple * 0.06 * math.sin(phase * 20 + angle * 4)))
				-- The way around the oval there.
				local slope = Vector2.new(-math.sin(angle) * HALF_WIDE, math.cos(angle) * HALF_TALL)
				piece.Point.CFrame = put(at, RIM, slope)
				local bend = slope.Magnitude * open * 2 * math.pi / #rim / 3
				local after = index % #rim + 1
				local next = after / #rim * 2 * math.pi
				local nextSlope = Vector2.new(-math.sin(next) * HALF_WIDE, math.cos(next) * HALF_TALL)
				local nextBend = nextSlope.Magnitude * open * 2 * math.pi / #rim / 3
				local swell = 1 + SWELLS * math.sin(phase * 2.6 + angle * 2) + ripple * 0.8
				local nextSwell = 1 + SWELLS * math.sin(phase * 2.6 + next * 2) + ripple * 0.8
				for layer, line in { piece.Glow, piece.Line } do
					local wide = if layer == 1 then WIDE * 2.4 else WIDE * 0.62
					line.Enabled = isOpen
					line.CurveSize0, line.CurveSize1 = bend, nextBend
					line.Width0, line.Width1 = wide * swell * open, wide * nextSwell * open
				end
			end
			wasOpen = open
		end,
	}
end
