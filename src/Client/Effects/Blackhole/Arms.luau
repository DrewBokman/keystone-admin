--!strict
--[[
	Dust and gas that the black hole draws out of the ground: a few long arms that wind up from it and into the edge of the disk, and
	clouds that go around below and rise. Down there they have the color of the ground and the light of the day. The higher
	they get the faster and hotter they are, until they glow like the disk.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Course = require(script.Parent.Course)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
--- Studs from below the middle where an arm begins, and how far around it gets until it is in the disk, in radians.
local AWAY, WINDS = NumberRange.new(40, 74), NumberRange.new(2.2, 3.2)
--- Radians per second that all of them turn, and texture that runs up in each piece in a second.
local TURN, RUNS = 0.34, 0.75
--- Studs across at the ground and at the disk, and how solid the dust and the wisps in it are.
local WIDE, SLIM, SOLID, WISPS = 22, 5.5, 0.5, 0.72
--- Clumps along one of them, and a texture so short that it is the same everywhere.
local CLUMPS, STILL = 3.5, 0.001
--- What is left of its width and of how solid it is where it would fold over itself.
local THIN, FAINT = 0.3, 0.06
--- Where along the way the glow begins, how much later by day, and where it is full.
local WARM, LATER, HOT = 0.32, 0.22, 0.95
--- How much of the color of the dust is gone at night.
local DARKER = 0.82
--- Studs from the camera in which nothing of an arm is seen, and from which on all of it is.
local NEAR = NumberRange.new(14, 40)
--- How far beside the middle of the black something in front of it begins to be seen, and is all there, in radii of it.
local BLACK = NumberRange.new(1, 2)
--- Clouds that go around below: how many, studs from the middle, and puffs per second of each.
local CLOUDS, CLOUDS_AWAY, PUFFS = 5, NumberRange.new(16, 62), 9
--- Studs above and below the ground in the middle where the ground is looked for.
local HIGHER, LOWER = 30, 70
--- Frames between looks at the ground below an end.
local LOOKS = 9

type Arm = {
	Angle: number,
	Away: number,
	Winds: number,
	Joints: { Attachment },
	--- Its pieces: dust that is there all along it, and wisps in that, where a device shows them.
	Beams: { Beam },
	Wisps: { Beam },
	--- Where the ground is below its beginning.
	Ground: number,
	--- How much of it there is. They swell and thin out one after another.
	Beat: number,
}
type Cloud = {
	Part: BasePart,
	Emitter: ParticleEmitter,
	Angle: number,
	Away: number,
	Speed: number,
	Ground: number,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local tier, scale = stage.Tier, stage.Scale
	local random = Random.new(stage.Seed + 41)
	local soil = Kit.ground(stage.Origin, Vector3.yAxis)
	local dust = soil:Lerp(Look.DUST, 0.45)
	local pieces = tier.ArmPieces

	local function groundAt(place: Vector3): number
		local from = Vector3.new(place.X, stage.Origin.Y + HIGHER, place.Z)
		local hit = Workspace:Raycast(from, Vector3.new(0, -HIGHER - LOWER, 0))
		return if hit then hit.Position.Y else stage.Origin.Y
	end

	-- In daylight the glow of what is not that hot yet can't be seen.
	local warm = WARM + LATER * (1 - stage.Night)
	-- The pieces of an arm can't have different light, as that would show where they meet. So none depends on it, and the dust
	-- is as dark as the night is.
	local shaded = Kit.scale(dust, 1 - DARKER * stage.Night)
	--- What it looks like there: dust below, glowing gas above.
	local function colorAt(share: number): Color3
		local hot = smooth(warm, HOT, share)
		return shaded:Lerp(Look.gas(0.4 + 0.3 * hot, 1), smooth(warm - 0.05, warm + 0.35, share))
	end
	local arms: { Arm } = {}
	for index = 1, tier.Arms do
		local arm: Arm = {
			Angle = TAU * (index + random:NextNumber(-0.25, 0.25)) / tier.Arms,
			Away = random:NextNumber(AWAY.Min, AWAY.Max) * scale,
			Winds = random:NextNumber(WINDS.Min, WINDS.Max),
			Joints = {},
			Beams = {},
			Wisps = {},
			Ground = stage.Origin.Y,
			Beat = random:NextNumber(0, TAU),
		}
		arms[index] = arm
		for joint = 1, pieces + 1 do
			arm.Joints[joint] = New(scope, "Attachment", { Parent = stage.Base })
		end
		local start = random:NextNumber()
		for piece = 1, pieces do
			local from, to = (piece - 1) / pieces, piece / pieces
			local function ribbon(name: string, texture: string, properties: { [string]: any }): Beam
				return New(scope, "Beam", {
					Name = name,
					Texture = texture,
					TextureMode = Enum.TextureMode.Stretch,
					FaceCamera = true,
					-- More of it by day would only tint the sky.
					LightEmission = 0.1 + 0.45 * stage.Night,
					LightInfluence = 0,
					Segments = 6,
					Enabled = false,
					Color = Kit.colors({ 0, colorAt(from), 0.5, colorAt((from + to) / 2), 1, colorAt(to) }),
					Attachment0 = arm.Joints[piece],
					Attachment1 = arm.Joints[piece + 1],
					Parent = stage.Base,
				}, nil, properties)
			end
			-- The texture of the smoke has gaps, and alone it would be a row of puffs.
			arm.Beams[piece] = ribbon("Arm", Kit.GLOW, { TextureLength = STILL, TextureSpeed = 0 })
			arm.Beams[piece]:SetTextureOffset(0.5)
			if tier.Wisps then
				local wisp =
					ribbon("Wisp", Kit.SMOKE, { TextureLength = 0.5, TextureSpeed = RUNS, ZOffset = 0.5 })
				wisp:SetTextureOffset(start - 0.5 * piece)
				arm.Wisps[piece] = wisp
			end
		end
	end

	local clouds: { Cloud } = {}
	for index = 1, math.ceil(CLOUDS * tier.Dust) do
		local part: Part = Kit.part(scope, "Part", {
			Name = "Cloud",
			Transparency = 1,
			Size = Vector3.new(14, 1, 14) * scale,
			Position = stage.Origin,
			Parent = stage.Base,
		})
		clouds[index] = {
			Part = part,
			Emitter = Kit.emitter(scope, {
				Name = "Dust",
				Texture = Kit.SMOKE,
				Color = Kit.color(dust),
				Size = Kit.numbers({ 0, 5, 0.4, 11, 1, 15 }, scale, 0.25),
				Transparency = Kit.CLEAR,
				Lifetime = NumberRange.new(1.8, 3),
				Speed = NumberRange.new(3 * scale, 9 * scale),
				EmissionDirection = Enum.NormalId.Top,
				SpreadAngle = Vector2.new(25, 25),
				RotSpeed = NumberRange.new(-35, 35),
				Drag = 0.4,
				Acceleration = Vector3.new(0, 9 * scale, 0),
				Parent = part,
			}),
			Angle = random:NextNumber(0, TAU),
			Away = random:NextNumber(CLOUDS_AWAY.Min, CLOUDS_AWAY.Max) * scale,
			Speed = random:NextNumber(0.7, 1.2),
			Ground = stage.Origin.Y,
		}
	end

	local frame, dimmed = 0, -1
	return function(camera)
		frame += 1
		local pull = stage.Pull
		local isThere = pull > 0.02 and stage.Radius > 0.5
		for number, arm in arms do
			if not isThere then
				for piece, beam in arm.Beams do
					beam.Enabled = false
					if tier.Wisps then
						arm.Wisps[piece].Enabled = false
					end
				end
				continue
			end
			local angle = arm.Angle - TURN * stage.Turned
			if (frame + number) % LOOKS == 0 or arm.Beams[1].Enabled == false then
				arm.Ground =
					groundAt(stage.Middle + Vector3.new(math.cos(angle), 0, math.sin(angle)) * arm.Away)
			end
			local from = Vector3.new(0, arm.Ground + 1, 0)
			--- Up from the ground, and into the edge of the disk where it is seen.
			local function placeAt(share: number): Vector3
				local last = angle - arm.Winds * share ^ 1.5
				local edge = Course.edge(stage)
				local out = arm.Away + (edge - arm.Away) * share ^ 0.75
				local up = from.Y + (stage.Middle.Y - from.Y) * share ^ 1.6
				local free = Vector3.new(
					stage.Middle.X + out * math.cos(last),
					up,
					stage.Middle.Z + out * math.sin(last)
				)
				return free:Lerp(Course.onDisk(stage, 0.9 * Timeline.OUTER, last), smooth(0.66, 1, share))
			end
			local swell = 0.75 + 0.25 * math.sin(0.7 * stage.T + arm.Beat)
			local lengths: { number }, seen: { number }, ways: { Vector3 } = {}, {}, {}
			--- How wide it can be there without folding over itself.
			local wide: { number } = {}
			for index, joint in arm.Joints do
				local share = (index - 1) / pieces
				local here = placeAt(share)
				local along = (placeAt(share + 0.01) - placeAt(math.max(share - 0.01, 0)))
					/ (if share == 0 then 0.01 else 0.02)
				lengths[index] = along.Magnitude / pieces / 3
				along = along.Unit
				-- A ribbon that points at the camera folds over itself, and a thin one does that less.
				local eye = here - camera.CFrame.Position
				wide[index] = smooth(0.1, 0.6, along:Cross(eye.Unit).Magnitude)
				-- In front of the black it would look like a stain on that.
				local toMiddle = stage.Middle - camera.CFrame.Position
				local beside = eye.Unit:Cross(toMiddle).Magnitude / stage.Radius
				local isAhead = eye.Magnitude < toMiddle.Magnitude and eye:Dot(toMiddle) > 0
				seen[index] = smooth(NEAR.Min * scale, NEAR.Max * scale, eye.Magnitude)
					* if isAhead then smooth(BLACK.Min, BLACK.Max, beside) else 1
				ways[index] = along:Cross(eye).Unit
				-- What holds them is not turned.
				joint.CFrame = CFrame.fromMatrix(here - stage.Origin, along, along:Cross(Vector3.zAxis).Unit)
			end
			-- So does one that bends too much from one joint to the next, as the camera sees it.
			for piece = 1, pieces do
				local flat = 1 - smooth(0.5, 1.5, ways[piece]:Angle(ways[piece + 1]))
				wide[piece], wide[piece + 1] = math.min(wide[piece], flat), math.min(wide[piece + 1], flat)
			end
			for index, share in wide do
				seen[index] *= FAINT + (1 - FAINT) * share
				wide[index] = (THIN + (1 - THIN) * share)
					* (WIDE + (SLIM - WIDE) * ((index - 1) / pieces) ^ 0.7)
					* scale
			end
			for piece, beam in arm.Beams do
				--- How much is there, in clumps that run up it.
				local function solidAt(share: number): number
					local clump = 0.75 + 0.6 * math.noise(CLUMPS * share - 0.9 * stage.T, arm.Beat, 0.5)
					return pull * swell * clump * smooth(0, 0.22, share) * (1 - smooth(0.7, 0.95, share))
				end
				local start, step = (piece - 1) / pieces, 1 / pieces
				local first, second = seen[piece], seen[piece + 1]
				local solid = {
					0,
					solidAt(start) * first,
					0.5,
					solidAt(start + step / 2) * (first + second) / 2,
					1,
					solidAt(start + step) * second,
				}
				local function shape(one: Beam, opacity: number, wider: number)
					one.Enabled = true
					one.CurveSize0, one.CurveSize1 = lengths[piece], lengths[piece + 1]
					one.Width0, one.Width1 = wider * wide[piece], wider * wide[piece + 1]
					one.Transparency = Kit.fade(solid, opacity)
				end
				shape(beam, SOLID, 1.3)
				if tier.Wisps then
					shape(arm.Wisps[piece], WISPS, 1)
				end
			end
		end

		local much = pull * stage.Strain
		if math.abs(much - dimmed) > 0.03 or (much == 0 and dimmed ~= 0) then
			dimmed = much
			for _, cloud in clouds do
				cloud.Emitter.Enabled = much > 0.03
				cloud.Emitter.Rate = PUFFS * much
				cloud.Emitter.Transparency = Kit.fade({ 0, 0, 0.2, 0.42, 0.6, 0.24, 1, 0 }, 0.4 + 0.6 * pull)
			end
		end
		if much > 0.03 then
			for number, cloud in clouds do
				local angle = cloud.Angle - TURN * 1.9 * cloud.Speed * stage.Turned
				local place = stage.Middle + Vector3.new(math.cos(angle), 0, math.sin(angle)) * cloud.Away
				if (frame + number) % LOOKS == 0 then
					cloud.Ground = groundAt(place)
				end
				cloud.Part.CFrame = CFrame.new(place.X, cloud.Ground + 1, place.Z)
			end
		end
	end
end
