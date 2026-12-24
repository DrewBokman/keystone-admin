--!strict
--[[
	One turning tube of soft ribbons along a bent line: a body that hides what is behind it, a halo for its edge, and
	strands that wind around it, which show that something slim is turning.

	Making colours and opacities anew is what costs, so all of them are rounded at each joint, and a ribbon is only
	touched when one of its two ends has changed.
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
local LEVEL = Vector3.new(1, 0, 1)
--- The halo: how wide and how solid, and how many studs wider than a firm body at most, on both sides together.
local HALO_WIDTH = 5.4
local HALO_OPACITY = 0.75
local HALO_MOST = 130
--- Where strands are, and how wide, in radii.
local STRAND_OUT, STRAND_WIDTH = 0.62, 1.7
--- Studs that they are drawn nearer than they are, so that no part of the body covers them.
local STRAND_AHEAD = 4
--- A texture this short stands still across the whole ribbon.
local STILL = 0.001
--- Joints are closer together near the ground, where it is slim and where it ends. 1 would be even.
local CROWDED = 1.25
--- Where it bends, a ribbon that is wider than so many radii of the bend would fold over itself.
local BEND_WIDTH, HALO_BEND_WIDTH = 2.2, 1.5
--- Changes that can't be seen: of a width as a part of the usual one, of an opacity, and of a curve in studs.
local WIDTH_STEP, FADE_STEP, CURVE_STEP = 0.01, 0.02, 0.1

--- What the body is made of: a texture, the place in it, and its width in radii.
export type Body = { Texture: string, Offset: number, Width: number }

--- For a wide one: even over most of its width, with a clear edge. In this place of the texture both edges are smooth
--- and nearly grey, and so they are in the same place from its other end.
local FIRM: Body = { Texture = Look.PUFF, Offset = 0.42, Width = 2.4 }
--- For others: round, so that it gets thinner towards its edge and needs to be wider.
local SOFT: Body = { Texture = Look.SPOT, Offset = 0.5, Width = 3.8 }

export type Options = {
	Segments: number,
	Strands: number,
	Halo: boolean,
	Body: Body,
	--- Turns that a strand makes from one end to the other, and radians per second.
	Twist: number,
	Spin: number,
	--- Heights of its ends, and its shape in between.
	From: number,
	To: number,
	Tone: number,
	Axis: (v: number) -> Vector3,
	Radius: (v: number) -> number,
	--- How solid it is, 0 to 1.
	Solid: (v: number) -> number,
}

type Joint = { Attachment: Attachment, V: number }
--- A beam, and the state of its ends that it was painted for.
type Ribbon = { Beam: Beam, Curve: number, Widths: { number }, Colors: { Color3 }, Fades: { number } }
type Chain = { Joints: { Joint }, Ribbons: { Ribbon }, Angle: number }

local point = NumberSequenceKeypoint.new

local function round(value: number, step: number): number
	return math.round(value / step) * step
end

--- Whether two lists are the same.
local function same(one: { any }, other: { any }): boolean
	if #one ~= #other then
		return false
	end
	for index, value in one do
		if other[index] ~= value then
			return false
		end
	end
	return true
end

--- Shows a ribbon like that. The values are rounded already. Colours and opacities go from one end to the other.
local function paint(ribbon: Ribbon, widths: { number }, colors: { Color3 }, fades: { number })
	local beam = ribbon.Beam
	if not same(widths, ribbon.Widths) then
		ribbon.Widths = widths
		beam.Width0, beam.Width1 = widths[1], widths[2]
	end
	if not same(colors, ribbon.Colors) then
		ribbon.Colors = colors
		beam.Color = Look.along(colors)
	end
	if not same(fades, ribbon.Fades) then
		ribbon.Fades = fades
		local keys: { NumberSequenceKeypoint } = {}
		for index, fade in fades do
			keys[index] = point((index - 1) / (#fades - 1), 1 - fade)
		end
		beam.Transparency = NumberSequence.new(keys)
	end
end

local function show(ribbon: Ribbon, isOn: boolean)
	if ribbon.Beam.Enabled ~= isOn then
		ribbon.Beam.Enabled = isOn
	end
end

local function build(scope: Scope.Scope, stage: Stage.Stage, options: Options): (camera: Camera) -> ()
	local count = options.Segments
	local function newJoints(): { Joint }
		local joints: { Joint } = {}
		for index = 1, count + 1 do
			joints[index] = {
				Attachment = New(scope, "Attachment", { Parent = stage.Base }),
				V = options.From + (options.To - options.From) * ((index - 1) / count) ^ CROWDED,
			}
		end
		return joints
	end
	local function newRibbons(name: string, joints: { Joint }, offset: number, properties: New.Properties)
		local ribbons: { Ribbon } = {}
		for index = 1, count do
			local beam: Beam = New(scope, "Beam", {
				Name = name,
				TextureMode = Enum.TextureMode.Stretch,
				TextureLength = STILL,
				TextureSpeed = 0,
				FaceCamera = true,
				LightInfluence = 1,
				Segments = 6,
				Enabled = false,
				Attachment0 = joints[index].Attachment,
				Attachment1 = joints[index + 1].Attachment,
				Parent = stage.Base,
			}, nil, properties)
			beam:SetTextureOffset(offset)
			ribbons[index] = { Beam = beam, Curve = 0, Widths = {}, Colors = {}, Fades = {} }
		end
		return ribbons
	end
	local shape = options.Body
	local joints = newJoints()
	local body = newRibbons("Body", joints, shape.Offset, { Texture = shape.Texture })
	local halo = if options.Halo then newRibbons("Halo", joints, 0.5, { Texture = Look.SPOT }) else {}
	local strands: { Chain } = {}
	for index = 1, options.Strands do
		local own = newJoints()
		strands[index] = {
			Joints = own,
			Ribbons = newRibbons("Strand", own, 0, {
				Texture = Look.SOFT,
				TextureLength = 0.5,
				ZOffset = STRAND_AHEAD,
			}),
			Angle = index / options.Strands * TAU,
		}
	end

	--- Puts joints on a line and bends the ribbons between them along it. Returns the radius of the bend at each joint.
	local function place(own: { Joint }, line: (v: number) -> Vector3, all: { { Ribbon } }): { number }
		local last: Vector3? = nil
		local before = Vector3.zero
		local bends: { number } = {}
		for index, joint in own do
			local here = line(joint.V)
			local along = (line(joint.V + 0.01) - line(joint.V - 0.01)).Unit
			joint.Attachment.CFrame =
				CFrame.fromMatrix(here - stage.Origin, along, along:Cross(Vector3.zAxis).Unit)
			bends[index] = math.huge
			if last then
				local length = (here - last).Magnitude
				local bend = length / math.max((along - before).Magnitude, 0.001)
				bends[index - 1] = math.min(bends[index - 1], bend)
				bends[index] = bend
				local curve = round(length / 3, CURVE_STEP)
				for _, ribbons in all do
					local ribbon = ribbons[index - 1]
					if ribbon.Curve ~= curve then
						ribbon.Curve = curve
						ribbon.Beam.CurveSize0, ribbon.Beam.CurveSize1 = curve, curve
					end
				end
			end
			last, before = here, along
		end
		return bends
	end
	local function hide()
		for index = 1, count do
			show(body[index], false)
			if halo[index] then
				show(halo[index], false)
			end
			for _, strand in strands do
				show(strand.Ribbons[index], false)
			end
		end
	end

	--- A width that is only changed when that can be seen.
	local usual = math.max(stage.Kind.Foot, 4)
	local function width(studs: number): number
		return round(studs, WIDTH_STEP * usual)
	end

	local frame = 0
	return function(camera)
		frame += 1
		-- From within, it is the wall around the camera that is seen.
		local opacity = stage.Shown * math.clamp(6 * (1 - 2 * stage.Inside), 0, 1)
		if opacity < 0.02 or not stage.InView then
			hide()
			return
		end
		local facing = (camera.CFrame.Position - options.Axis(options.From)) * LEVEL
		local away = facing.Magnitude
		facing = if away > 0.1 then facing / away else Vector3.xAxis
		local radii: { number } = {}
		local colors: { Color3 } = {}
		local solid: { number } = {}
		for index, joint in joints do
			local v = joint.V
			radii[index] = options.Radius(v)
			colors[index] = Look.rounded(Look.funnel(stage, facing, v, 0.86 * options.Tone))
			-- It ends in the cloud, not with an edge.
			solid[index] = opacity * math.clamp((options.To - v) / 0.24, 0, 1) * options.Solid(v)
		end
		local bends = place(joints, options.Axis, if halo[1] then { body, halo } else { body })

		-- Close under a wide one, its bends would be seen as lines across the sky.
		local soft = HALO_OPACITY * smooth(1.3, 2.4, away / math.max(options.Radius(0.3), 1))
		local function haloFade(index: number): number
			return round(soft * solid[index] * math.clamp((0.95 - joints[index].V) / 0.25, 0, 1), FADE_STEP)
		end
		local function bodyWidth(index: number): number
			return width(math.min(radii[index] * shape.Width, BEND_WIDTH * bends[index]))
		end
		local function haloWidth(index: number): number
			local radius = radii[index]
			local most = math.min(FIRM.Width * radius + HALO_MOST, HALO_BEND_WIDTH * bends[index])
			return width(math.min(math.min(radius, stage.Kind.Top) * HALO_WIDTH + 1, most))
		end
		for index = 1, count do
			local isThere = radii[index] + radii[index + 1] > 0.05 and solid[index] + solid[index + 1] > 0.02
			local isNew = isThere and not body[index].Beam.Enabled
			show(body[index], isThere)
			local edge = halo[index]
			if edge then
				show(edge, isThere and not stage.Strained and soft > 0.02)
			end
			-- Weak devices do a part of them in each frame.
			if not isThere or (not isNew and (index + frame) % stage.Tier.Turns ~= 0) then
				continue
			end
			local tones = { colors[index], colors[index + 1] }
			paint(
				body[index],
				{ bodyWidth(index), bodyWidth(index + 1) },
				tones,
				{ round(solid[index], FADE_STEP), round(solid[index + 1], FADE_STEP) }
			)
			if edge and edge.Beam.Enabled then
				paint(
					edge,
					{ haloWidth(index), haloWidth(index + 1) },
					tones,
					{ haloFade(index), haloFade(index + 1) }
				)
			end
		end

		for number, strand in strands do
			local function outAt(v: number): Vector3
				-- Against the clock, seen from above.
				local angle = strand.Angle + v * options.Twist * TAU - options.Spin * stage.Turned
				return Vector3.new(math.cos(angle), 0, math.sin(angle))
			end
			place(strand.Joints, function(v)
				return options.Axis(v) + outAt(v) * options.Radius(v) * STRAND_OUT
			end, { strand.Ribbons })
			for index, ribbon in strand.Ribbons do
				local isThere = body[index].Beam.Enabled
				local isNew = isThere and not ribbon.Beam.Enabled
				show(ribbon, isThere)
				if not isThere then
					continue
				end
				ribbon.Beam:SetTextureOffset(stage.Turned * 0.3 + index * 0.5 + number)
				if not isNew and (index + number + frame) % stage.Tier.Turns ~= 0 then
					continue
				end
				-- Only its near side is seen, and each part of it has the light of where it is.
				local low, high = strand.Joints[index].V, strand.Joints[index + 1].V
				local shades: { Color3 }, fades: { number } = {}, {}
				for step = 0, 4 do
					local v = low + (high - low) * step / 4
					local out = outAt(v)
					local near = math.clamp(0.25 + 1.2 * out:Dot(facing), 0, 1)
					local left = solid[index] + (solid[index + 1] - solid[index]) * step / 4
					shades[step + 1] = Look.rounded(Look.funnel(stage, out, v, 1.12 * options.Tone))
					fades[step + 1] = round(near * left, FADE_STEP)
				end
				paint(ribbon, {
					width(radii[index] * STRAND_WIDTH + 0.4),
					width(radii[index + 1] * STRAND_WIDTH + 0.4),
				}, shades, fades)
			end
		end
	end
end

return { Build = build, FIRM = FIRM, SOFT = SOFT }
