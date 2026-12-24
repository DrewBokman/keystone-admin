--!strict
--[[
	The surface of the funnel: arcs around the side that faces the camera, whose streaked texture runs around with the
	wind. The texture is tied to the direction in the world, so it doesn't slide when the camera walks around it, and
	each piece of an arc has the light of the direction it faces.

	For a camera within the funnel, the same arcs are the far wall, around where the camera looks.
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local smooth = Timeline.smooth
local point = NumberSequenceKeypoint.new
local TAU = 2 * math.pi
local LEVEL = Vector3.new(1, 0, 1)
--- Half of an arc, in radians.
local HALF = math.rad(88)
--- Arcs are placed closer together where the funnel is slim, as if it was nowhere slimmer than this many studs.
local SLIMMEST = 5
--- Colours along an arc, less one.
local KEYS = 6
--- Radius of the wall around a camera within the funnel, at least, how far its middle goes along with the camera, and
--- how light it is. High parts of it would be seen from their edge.
local ROOM = 14
local ALONG = 0.75
local WITHIN_TONE = 1.3
local WITHIN_STEEP = NumberRange.new(1.8, 4)
--- There, the last layer closes the gaps of the first one, and is the only one on weak devices. It is even along the
--- whole arc, which a texture this short is.
local EVEN, EVEN_AT, EVEN_FAT = 0.001, 0.5, 2
--- How far of that they are seen. At their very ends they turn their edge to the camera.
local VISIBLE = 0.8
--- How much lower the even layer is there, in distances between two arcs.
local LOWERED = 0.7
--- How much sooner arcs end for a camera that looks up or down to them.
local UNDER = 0.3
--- Changes of direction, in radians, and of opacity that are too small to be worth new sequences.
local TURN_STEP, FADE_STEP = 0.035, 0.02

type Layer = {
	Texture: string,
	--- How often the texture repeats around the whole funnel.
	Repeats: number,
	--- Height of an arc, for the distance to the next one, and the share of it that is clear.
	Fat: number,
	Clear: number,
	--- How fast it turns, how far it climbs from one end to the other in radii, and how far out it is.
	Speed: number,
	Climb: number,
	Out: number,
	--- How far it is moved up, for the distance between two.
	Shift: number,
	--- How far below the cloud it begins to go over into it, as a part of the height.
	Soft: number,
}
local LAYERS: { Layer } = {
	{
		Texture = Look.SOFT,
		Repeats = 3,
		Fat = 2,
		Clear = 0,
		Speed = 1,
		Climb = 0.5,
		Out = 1,
		Shift = 0,
		Soft = 0.4,
	},
	{
		Texture = Look.SOFT,
		Repeats = 4,
		Fat = 2.6,
		Clear = 0,
		Speed = 1.12,
		Climb = 0.7,
		Out = 1.06,
		Shift = 0.5,
		Soft = 0.2,
	},
}

type Arc = {
	Layer: Layer,
	Index: number,
	From: Attachment,
	To: Attachment,
	Beam: Beam,
	V: number,
	--- Studs of the funnel that it stands for.
	High: number,
	Phase: number,
	Tone: number,
	Fast: number,
	--- Whether it is a part of the even wall around a camera within.
	IsEven: boolean,
	--- What its sequences were made for.
	ColorKey: number,
	FadeKey: number,
}

--- Lengths change slowly all the time. In steps, most of them are the same as in the last frame, which costs nothing.
local function round(studs: number): number
	return math.round(studs * 4) / 4
end

--- Heights that divide the funnel so that arcs are closer together where it is slim. Takes and returns 0 to 1.
local function divide(kind: Timeline.Kind): (x: number) -> number
	local STEPS = 200
	local before: { number } = {}
	local total = 0
	for step = 0, STEPS do
		before[step + 1] = total
		total += 1 / math.max(kind.Foot + (kind.Top - kind.Foot) * (step / STEPS) ^ kind.Widen, SLIMMEST)
	end
	return function(x)
		for step, sum in before do
			if sum >= x * total then
				return (step - 1) / STEPS
			end
		end
		return 1
	end
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local heightOf = divide(kind)
	local random = Random.new(stage.Seed)
	local arcs: { Arc } = {}
	for index = 1, tier.Layers do
		local layer = LAYERS[index]
		for level = 1, tier.Levels do
			local place = level - 0.5 + layer.Shift
			local from: Attachment = New(scope, "Attachment", { Parent = stage.Base })
			local to: Attachment = New(scope, "Attachment", { Parent = stage.Base })
			local above = heightOf(math.min((place + 1) / tier.Levels, 1))
			local below = heightOf(math.max((place - 1) / tier.Levels, 0))
			table.insert(arcs, {
				Layer = layer,
				Index = index,
				From = from,
				To = to,
				Beam = New(scope, "Beam", {
					Name = "Arc",
					Texture = layer.Texture,
					TextureMode = Enum.TextureMode.Stretch,
					TextureLength = layer.Repeats * 2 * HALF / TAU,
					TextureSpeed = 0,
					FaceCamera = true,
					LightInfluence = 1,
					Segments = 12,
					Enabled = false,
					Attachment0 = from,
					Attachment1 = to,
					Parent = stage.Base,
				}),
				V = heightOf(place / tier.Levels),
				High = (above - below) / 2 * kind.Height,
				Phase = random:NextNumber(),
				Tone = random:NextNumber(0.76, 1.22),
				Fast = random:NextNumber(0.9, 1.1),
				IsEven = false,
				ColorKey = math.huge,
				FadeKey = math.huge,
			})
		end
	end

	local frame = 0
	return function(camera)
		frame += 1
		local eye: Vector3, ahead: Vector3 = camera.CFrame.Position, camera.CFrame.LookVector
		local isWithin = stage.Inside > 0.5
		local layers = if stage.Strained then 1 else tier.Layers
		-- They change places when they can't be seen, so nothing jumps.
		local shown = stage.Shown * math.min(6 * math.abs(1 - 2 * stage.Inside), 1)
		for number, arc in arcs do
			local layer, v, beam = arc.Layer, arc.V, arc.Beam
			local radius = Stage.radius(stage, v) * layer.Out
			local isDrawn = radius > 0.3
				and stage.InView
				and arc.Index <= layers
				and not (isWithin and arc.Index < layers and number % tier.Within ~= 0)
			if not isDrawn then
				beam.Enabled = false
				continue
			elseif beam.Enabled and (number + frame) % tier.Turns ~= 0 then
				continue
			end

			-- The highest go over into the cloud.
			local middle = Stage.axis(stage, v)
			local offset = (eye - middle) * LEVEL
			-- Only the part that faces the camera is there. Further around, and close under a wide one, arcs turn
			-- their edge to it and would be seen as thin lines. The body does without them.
			local across = radius + UNDER * math.abs(middle.Y - eye.Y)
			local edge = math.acos(math.min(across / math.max(offset.Magnitude, 0.1), 1))
			local opacity = shown * math.clamp((1 - v) / layer.Soft, 0, 1)
			if isWithin then
				middle += offset * ALONG
				radius = math.max(radius, ROOM)
				if arc.Index == layers then
					-- It is closed down to the ground.
					middle -= Vector3.yAxis * arc.High * LOWERED
				end
				local steep = (middle.Y - eye.Y) / radius
				opacity *= 1 - smooth(WITHIN_STEEP.Min, WITHIN_STEEP.Max, steep)
			else
				opacity *= (1 - layer.Clear) * smooth(0.35, 0.8, edge) * Timeline.solid(kind, v)
			end
			beam.Enabled = opacity > 0.01
			if not beam.Enabled then
				continue
			end

			local toward = if isWithin then math.atan2(ahead.Z, ahead.X) else math.atan2(offset.Z, offset.X)
			local first = toward - HALF
			local climb = layer.Climb * radius
			local function place(angle: number): CFrame
				local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
				local up = Vector3.new(0, -(angle - toward) / HALF * climb * 0.5, 0)
				local along = Vector3.new(-out.Z, 0, out.X) * radius - Vector3.new(0, climb * 0.5 / HALF, 0)
				along = along.Unit
				return CFrame.fromMatrix(
					middle + out * radius + up - stage.Origin,
					along,
					out:Cross(along).Unit
				)
			end
			arc.From.CFrame, arc.To.CFrame = place(first), place(toward + HALF)
			-- What makes a curve of this kind follow a circle.
			local curve = round(4 / 3 * math.tan(HALF / 2) * radius)
			beam.CurveSize0, beam.CurveSize1 = curve, curve
			local isEven = isWithin and arc.Index == layers
			local fat = layer.Fat * (if isEven then EVEN_FAT elseif isWithin then 1.5 else 1)
			local width = round(math.min(arc.High * fat, 1.9 * radius))
			beam.Width0, beam.Width1 = width, width
			beam.ZOffset = if isWithin then 0 else round(radius * 0.3)
			-- It turns against the clock seen from above, so towards smaller angles, and faster near the ground.
			local spin = kind.Spin * layer.Speed * arc.Fast * (1.25 - 0.5 * v)
			if arc.IsEven ~= isEven then
				arc.IsEven = isEven
				beam.Texture = if isEven then Look.SPOT else layer.Texture
			end
			beam.TextureLength = if isEven then EVEN else layer.Repeats * 2 * HALF / TAU
			beam:SetTextureOffset(
				if isEven then EVEN_AT else -(first + spin * stage.Turned) / TAU * layer.Repeats + arc.Phase
			)

			local colorKey = math.round(toward / TURN_STEP)
				+ stage.SkyKey * 1000
				+ (if isWithin then 0.5 else 0)
			if colorKey ~= arc.ColorKey then
				arc.ColorKey = colorKey
				local colors: { Color3 } = {}
				for key = 0, KEYS do
					local angle = first + 2 * HALF * key / KEYS
					local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
					-- The far wall is seen from its inner side.
					colors[key + 1] = if isWithin
						then Look.funnel(stage, -out, v, arc.Tone * WITHIN_TONE)
						else Look.funnel(stage, out, v, arc.Tone)
				end
				beam.Color = Look.along(colors)
			end

			edge = if isWithin then 1 else math.clamp(VISIBLE * edge / HALF, 0.1, 0.98)
			edge = math.round(edge / FADE_STEP)
			local step = math.round(opacity / FADE_STEP)
			local fadeKey = edge * 1000 + step + (if isWithin then 0.5 else 0)
			if fadeKey ~= arc.FadeKey then
				arc.FadeKey = fadeKey
				local clear = 1 - step * FADE_STEP
				local starts = 0.5 - 0.5 * edge * FADE_STEP
				local full = starts + (0.5 - starts) * (if isWithin then 0.3 else 0.7)
				beam.Transparency = NumberSequence.new({
					point(0, 1),
					point(starts, 1),
					point(full, clear),
					point(1 - full, clear),
					point(1 - starts, 1),
					point(1, 1),
				})
			end
		end
	end
end
