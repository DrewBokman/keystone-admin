--!strict
--[[
	The disk of glowing gas. It is made of ribbons, one ring after another, and each joint of them is put where the lens shows
	that place of the disk, so its far side stands over the black like an arch.

	All of it is in the part that faces the camera. In there nothing moves when somebody walks around it, so the shape is only
	worked out again when it has another size, tilt or distance, and the gas runs around by moving the texture, which costs
	nothing. The side that comes towards the camera is always the left one. It is brighter and whiter, as with real ones.

	Knots are bright places that run around with the gas, faster the closer they are, and really have to be moved.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Lens = require(script.Parent.Lens)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

local TAU = 2 * math.pi
local INNER, OUTER = Timeline.INNER, Timeline.OUTER
--- Rings are closer together near the black.
local CROWDED = 1.35
--- Changes of the tilt in radians, of the distance as a part of it, and of the size as a part of it that nobody sees.
local TILTED, FARTHER, LARGER = 0.006, 0.04, 0.006
--- Turns per second of the innermost gas. Farther out it is slower, by the law of Kepler.
local SPIN = 0.36
--- How much brighter what comes closer is, and how much whiter.
local BRIGHTER, WHITER = 0.62, 0.2
--- How wide a ribbon can be where it bends, in radii of that bend. At both ends of the disk that is hardly anything, so the
--- rings fade out there, and rows that lie across them take over: lines in the disk that stay equally far behind the
--- middle, the outermost so many radii of the black. How far out they
--- begin compared to that, and how much wider than the way to the next one they are.
local BENDS, ROWS_DEEP, ROWS_OUT, ROW_WIDE = 1, 2.5, 0.45, 0.85
--- The least distance from the camera that is reckoned with, as a part of that to the middle.
local CLOSEST = 0.1
--- For slopes and bends: an angle in radians. And what the camera sees of a direction.
local STEP, FLAT = 0.03, Vector3.new(1, 1, 0)
--- A texture this short stands still across a whole piece.
local STILL = 0.001
--- Light that is only added is lost in a bright sky, so by day the gas also covers some of what is behind it.
local DAYLIGHT = 0.65
--- How much of its ring a knot is long, in radians.
local KNOT = 0.75

export type Layer = {
	Texture: string,
	--- Width compared to the distance between two rings, how often the texture is there around a whole ring, which is a whole
	--- number, or 0 for the same place of it everywhere, and how much of it is seen.
	Wide: number,
	Repeats: number,
	Opacity: number,
	Bright: number,
	--- Places in front of others.
	Ahead: number,
}
local GLOW: Layer = { Texture = Kit.GLOW, Wide = 3.6, Repeats = 0, Opacity = 0.62, Bright = 1, Ahead = 0 }
local STREAKS: Layer =
	{ Texture = Kit.SMOKE, Wide = 2.5, Repeats = 5, Opacity = 0.8, Bright = 1.1, Ahead = 0.05 }

--- One place where two pieces of a ring meet, in radii of the black.
type Joint = {
	Attachment: Attachment,
	Place: Vector3,
	--- Which way the ring goes on, for a whole turn at the speed there.
	Along: Vector3,
	--- To the next ring, and the most that a ribbon can have there without folding over itself.
	Wide: number,
	Most: number,
}
type Ring = {
	Radius: number,
	--- Its edges.
	Within: number,
	Beyond: number,
	Joints: { Joint },
	--- Of all layers, by piece. Those next to an end of the disk don't exist.
	Beams: { { Beam } },
	--- How much of each of them is seen along it.
	Solid: { { { number } } },
}
--- A ribbon along one end of the disk. Side is 1 for the right one, and From and To are how far aside it begins and ends.
type Row = {
	Side: number,
	Deep: number,
	Layer: Layer,
	Beam: Beam,
	Solid: { number },
	From: number,
	To: number,
}
type Knot = {
	Radius: number,
	Angle: number,
	Opacity: number,
	Attachments: { Attachment },
	Beams: { Beam },
}

--- How hot and how bright the gas is at a place of the disk.
local function shade(radius: number, angle: number): (number, number)
	local out = math.clamp((radius - INNER) / (OUTER - INNER), 0, 1)
	-- The left side comes closer.
	local toward = -math.cos(angle)
	local heat = 1.02 - 0.72 * out ^ 0.72 + WHITER * toward * (1 - 0.5 * out)
	local light = (1.15 - 0.85 * out ^ 1.1) * (1 + BRIGHTER * toward)
	return math.max(heat, 0.2), light
end
--- What is too bright to be shown gets whiter, and what is too dark gets thinner, or it would look like soot by day.
local function look(radius: number, angle: number, bright: number): (Color3, number)
	local heat, light = shade(radius, angle)
	light *= bright
	return Look.gas(heat + 0.12 * math.max(light - 1, 0), math.max(light, 0.75)), math.min(light, 1)
end
--- How much of a ring of so many pieces is left where it turns around at an end of the disk. The outermost pieces are gone.
local function straight(angle: number, pieces: number): number
	return Timeline.smooth(math.sin(TAU / pieces), 0.95, math.abs(math.sin(angle)))
end

--- Turns per second there.
local function speedAt(radius: number): number
	return SPIN * (INNER / radius) ^ 1.5
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local tier, holder = stage.Tier, stage.Lens
	local random = Random.new(stage.Seed + 11)
	local layers = { GLOW, STREAKS }

	local all: { Beam } = {}
	local function ribbon(
		name: string,
		layer: Layer,
		from: Attachment,
		to: Attachment,
		segments: number
	): Beam
		local beam: Beam = New(scope, "Beam", {
			Name = name,
			Texture = layer.Texture,
			TextureMode = Enum.TextureMode.Stretch,
			TextureLength = math.max(layer.Repeats / tier.Pieces, STILL),
			TextureSpeed = 0,
			FaceCamera = true,
			LightEmission = 1,
			LightInfluence = 0,
			Segments = segments,
			Enabled = false,
			Attachment0 = from,
			Attachment1 = to,
			Parent = holder,
		})
		table.insert(all, beam)
		return beam
	end

	local count, pieces = tier.Rings, tier.Pieces
	local function edge(index: number): number
		return INNER + (OUTER - INNER) * (index / count) ^ CROWDED
	end
	local rings: { Ring } = {}
	for index = 1, count do
		local within, beyond = edge(index - 1), edge(index)
		local ring: Ring = {
			Radius = (within + beyond) / 2,
			Within = within,
			Beyond = beyond,
			Joints = {},
			Beams = {},
			Solid = {},
		}
		rings[index] = ring
		for piece = 1, pieces do
			ring.Joints[piece] = {
				Attachment = New(scope, "Attachment", { Parent = holder }),
				Place = Vector3.zero,
				Along = Vector3.xAxis,
				Wide = 0,
				Most = 0,
			}
		end
		-- No two rings are equally bright, or it would look painted.
		local tone = random:NextNumber(0.72, 1.25)
		for number, layer in layers do
			local beams: { Beam } = {}
			ring.Beams[number], ring.Solid[number] = beams, {}
			local start = random:NextNumber()
			for piece = 1, pieces do
				local after = piece % (pieces / 2)
				if after <= 1 then
					continue -- Next to an end.
				end
				local beam = ribbon(
					"Gas",
					layer,
					ring.Joints[piece].Attachment,
					ring.Joints[piece % pieces + 1].Attachment,
					if tier.Name == "low" then 6 else 8
				)
				beams[piece] = beam
				local from, step = TAU * (piece - 1) / pieces, TAU / pieces
				local keys: { any }, solid: { number } = {}, {}
				for key = 0, 4 do
					local angle = from + step * key / 4
					local color, much =
						look(ring.Radius, angle, layer.Bright * if number == #layers then tone else 1)
					table.insert(keys, key / 4)
					table.insert(keys, color)
					table.insert(solid, key / 4)
					table.insert(solid, much * straight(angle, pieces))
				end
				beam.Color = Kit.colors(keys)
				ring.Solid[number][piece] = solid
				if layer.Repeats > 0 then
					beam:SetTextureOffset(start - layer.Repeats * (piece - 1) / pieces)
					-- Against the clock seen from above, so that the left side comes closer.
					beam.TextureSpeed = speedAt(ring.Radius) * layer.Repeats
				else
					beam:SetTextureOffset(0.5)
				end
			end
		end
	end

	local rows: { Row } = {}
	for index = 1, 2 * tier.Rows do
		local number = (index + 1) // 2
		local deep = ROWS_DEEP * (if tier.Rows == 1 then 0 else 2 * (number - 1) / (tier.Rows - 1) - 1)
		for _, layer in layers do
			local row: Row = {
				Side = if index % 2 == 1 then 1 else -1,
				Deep = deep,
				Layer = layer,
				Beam = ribbon(
					"Row",
					layer,
					New(scope, "Attachment", { Parent = holder }),
					New(scope, "Attachment", { Parent = holder }),
					6
				),
				Solid = { 0, 0 },
				From = math.max(math.sqrt(math.max(INNER ^ 2 - deep ^ 2, 0)), ROWS_OUT * math.abs(deep)),
				To = math.sqrt(OUTER ^ 2 - deep ^ 2),
			}
			local keys: { any } = {}
			for key = 0, 6 do
				local share = key / 6
				local across = row.Side * (row.From + (row.To - row.From) * share)
				local angle = math.atan2(deep, across)
				local color, much =
					look(math.max(math.sqrt(across ^ 2 + deep ^ 2), INNER), angle, layer.Bright)
				table.insert(keys, share)
				table.insert(keys, color)
				table.insert(row.Solid, math.max(share, 0.04))
				table.insert(
					row.Solid,
					much * (1 - straight(angle, pieces)) * (1 - Timeline.smooth(0.7, 1, share))
				)
			end
			row.Beam.Color = Kit.colors(keys)
			if layer.Repeats > 0 then
				row.Beam:SetTextureOffset(random:NextNumber())
				row.Beam.TextureLength = 0.5
				-- Here the gas comes straight towards the camera or goes away from it, so it hardly seems to move.
				row.Beam.TextureSpeed = 0.06
			else
				row.Beam:SetTextureOffset(0.5)
			end
			table.insert(rows, row)
		end
	end

	local knots: { Knot } = {}
	for index = 1, tier.Knots do
		local knot: Knot = {
			Radius = INNER + (OUTER - INNER) * random:NextNumber(0.05, 0.62),
			Angle = random:NextNumber(0, TAU),
			Opacity = random:NextNumber(0.5, 0.95),
			Attachments = {},
			Beams = {},
		}
		knots[index] = knot
		for joint = 1, 3 do
			knot.Attachments[joint] = New(scope, "Attachment", { Parent = holder })
		end
		for piece = 1, 2 do
			local beam = ribbon("Knot", GLOW, knot.Attachments[piece], knot.Attachments[piece + 1], 8)
			beam:SetTextureOffset(0.5)
			beam.ZOffset = 0.1
			knot.Beams[piece] = beam
		end
	end

	local tilt, distance, size = -1, -1, -1
	local frame, glow, emitted = 0, -1, 1

	--- Works out the shape for how it is seen now.
	local function bend()
		tilt, distance = stage.Tilt, stage.Distance
		local step = TAU / pieces
		for _, ring in rings do
			for piece, joint in ring.Joints do
				local angle = step * (piece - 1)
				local function seen(radius: number, at: number): Vector3
					return Lens.bend(Lens.onDisk(radius, at, tilt), distance)
				end
				joint.Place = seen(ring.Radius, angle)
				local before, after = seen(ring.Radius, angle - STEP), seen(ring.Radius, angle + STEP)
				joint.Along = (after - before) / (2 * STEP)
				-- The radius of the bend, as the camera sees it: what is closer looks larger.
				local function flat(place: Vector3): Vector3
					return place * FLAT * distance / math.max(distance - place.Z, CLOSEST * distance)
				end
				local here, last, next = flat(joint.Place), flat(before), flat(after)
				local along, bent = (next - last) / (2 * STEP), (next + last - 2 * here) / STEP ^ 2
				joint.Most = BENDS
					* along.Magnitude ^ 3
					/ math.max(along:Cross(bent).Magnitude, 0.001)
					* math.max(1 - joint.Place.Z / distance, CLOSEST)
				local across = seen(ring.Beyond, angle) - seen(ring.Within, angle)
				joint.Wide = Vector3.new(across.X, across.Y, 0).Magnitude
			end
		end
		size = -1
	end

	local function resize()
		size = stage.Radius
		local apart = if tier.Rows == 1 then 1.6 else 2 * ROWS_DEEP / (tier.Rows - 1)
		for _, row in rows do
			local beam = row.Beam
			local function seen(across: number, deep: number): Vector3
				local place = Vector3.new(row.Side * across, deep * math.sin(tilt), -deep * math.cos(tilt))
				return Lens.bend(place, distance) * size
			end
			local ends = { row.From, row.To }
			for index, joint in { beam.Attachment0 :: Attachment, beam.Attachment1 :: Attachment } do
				local across = ends[index]
				local place = seen(across, row.Deep)
				local along = (seen(across + STEP, row.Deep) - place) / STEP
				joint.CFrame = CFrame.fromMatrix(place, along.Unit, along.Unit:Cross(Vector3.zAxis).Unit)
				local curve = along.Magnitude * (row.To - row.From) / 3
				local over = (seen(across, row.Deep + apart / 2) - seen(across, row.Deep - apart / 2)) * FLAT
				if index == 1 then
					beam.CurveSize0, beam.Width0 = curve, over.Magnitude * row.Layer.Wide * ROW_WIDE
				else
					beam.CurveSize1, beam.Width1 = curve, over.Magnitude * row.Layer.Wide * ROW_WIDE
				end
			end
			beam.ZOffset = row.Layer.Ahead * size
		end
		local step = TAU / pieces
		for _, ring in rings do
			for _, joint in ring.Joints do
				local along = joint.Along.Unit
				joint.Attachment.CFrame =
					CFrame.fromMatrix(joint.Place * size, along, along:Cross(Vector3.zAxis).Unit)
			end
			for number, beams in ring.Beams do
				local times = layers[number].Wide * size
				for piece, beam in beams do
					local from, to = ring.Joints[piece], ring.Joints[piece % pieces + 1]
					beam.CurveSize0 = from.Along.Magnitude * step / 3 * size
					beam.CurveSize1 = to.Along.Magnitude * step / 3 * size
					beam.Width0 = math.min(from.Wide * times, from.Most * size)
					beam.Width1 = math.min(to.Wide * times, to.Most * size)
					beam.ZOffset = layers[number].Ahead * size
				end
			end
		end
	end

	return function(_)
		frame += 1
		local emits = math.round(20 * (DAYLIGHT + (1 - DAYLIGHT) * stage.Night)) / 20
		if emits ~= emitted then
			emitted = emits
			for _, beam in all do
				beam.LightEmission = emits
			end
		end
		local isThere = stage.Glow > 0.01 and stage.Radius > 0.05
		local step = math.round(stage.Glow * 25) / 25
		if step ~= glow then
			glow = step
			for _, row in rows do
				row.Beam.Enabled = isThere
				row.Beam.Transparency = Kit.fade(row.Solid, row.Layer.Opacity * glow)
				row.Beam.Brightness = math.max(glow, 1)
			end
			for number, layer in layers do
				for _, ring in rings do
					for piece, beam in ring.Beams[number] do
						beam.Enabled = isThere
						beam.Transparency = Kit.fade(ring.Solid[number][piece], layer.Opacity * glow)
						beam.Brightness = math.max(glow, 1)
					end
				end
			end
		end
		if not isThere then
			for _, knot in knots do
				knot.Beams[1].Enabled, knot.Beams[2].Enabled = false, false
			end
			return
		end
		if frame % tier.Turns == 0 or size < 0 then
			if
				math.abs(stage.Tilt - tilt) > TILTED
				or math.abs(stage.Distance - distance) > FARTHER * distance
			then
				bend()
			end
			if math.abs(stage.Radius - size) > LARGER * stage.Radius then
				resize()
			end
		end
		for _, knot in knots do
			local middle = knot.Angle + TAU * speedAt(knot.Radius) * stage.Turned
			local places: { Vector3 } = {}
			for joint = 1, 3 do
				local angle = middle + (joint - 2) * KNOT / 2
				local place = Lens.bend(Lens.onDisk(knot.Radius, angle, tilt), distance)
				local after = Lens.bend(Lens.onDisk(knot.Radius, angle + 0.02, tilt), distance)
				local along = (after - place).Unit
				places[joint] = (after - place) / 0.02
				knot.Attachments[joint].CFrame =
					CFrame.fromMatrix(place * size, along, along:Cross(Vector3.zAxis).Unit)
			end
			local color, much = look(knot.Radius, middle, 1.25)
			local bright = knot.Opacity * glow * much * (0.35 + 0.65 * straight(middle, pieces))
			for piece, beam in knot.Beams do
				beam.Enabled = true
				beam.CurveSize0 = places[piece].Magnitude * KNOT / 6 * size
				beam.CurveSize1 = places[piece + 1].Magnitude * KNOT / 6 * size
				beam.Width0 = (if piece == 1 then 0.1 else 0.34) * size
				beam.Width1 = (if piece == 1 then 0.34 else 0.1) * size
				local ends = if piece == 1 then { 0, 0, 1, bright } else { 0, bright, 1, 0 }
				beam.Transparency = Kit.fade(ends)
				beam.Color = Kit.color(color)
			end
		end
	end
end
