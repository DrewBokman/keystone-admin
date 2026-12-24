--!strict
--[[
	Solid lumps inside the cloud, hidden under its puffs. The engine doesn't sort emitters reliably against each
	other, so these make sure that the far side never shines through, and that the stem goes into the cap.
	They grow once the fire has turned to smoke, and shrink again before the puffs over them thin out. The puffs
	give way to a camera inside the cloud, so these do as well.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Cloud = require(script.Parent.Cloud)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
--- Seconds at which they start to grow and are gone again.
local GROWS, GONE = 3.4, 29
--- Sizes are only set when they are off by more than this part.
local SIZE_ERROR = 0.04
--- One in this many lumps gets a new colour per frame.
local SHARE = 6

type Lump = {
	Part: BasePart,
	--- Where it is on the stage, its diameter, the way it faces, and how dark it is from 0 to 1.
	Pose: (t: number) -> (Vector3, number, Vector3, number),
	Size: number,
	Transparency: number,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (t: number, camera: Camera) -> ()
	local tier, R = stage.Tier, stage.Radius
	local random = Random.new(stage.Seed + 3)
	local lumps: { Lump } = {}
	local parts: { BasePart } = {}
	local frames: { CFrame } = {}

	local function add(pose: (t: number) -> (Vector3, number, Vector3, number))
		local part: Part = New(scope, "Part", {
			Name = "Lump",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Sand,
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Size = Vector3.one * 0.1,
			Position = stage.Origin,
			Transparency = 1,
			Parent = stage.Base,
		})
		table.insert(lumps, { Part = part, Pose = pose, Size = 0.1, Transparency = 1 })
		table.insert(parts, part)
		table.insert(frames, part.CFrame)
	end

	-- With few puffs around them they would stick out as small discs.
	local slim = if tier.Tube < 5 then 0.84 else 1
	--- From 0 to 1 and back.
	local function grown(t: number): number
		return slim * smooth(GROWS, 8, t) * (1 - smooth(22, GONE, t))
	end

	for index = 1, tier.Lumps do
		local angle = index / tier.Lumps * TAU
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local seed, wide = random:NextNumber(0, 900), random:NextNumber(0.92, 1.08)
		add(function(t)
			local ring, tube, flat = Timeline.torus(t, R)
			local position = Cloud.axis(stage, Timeline.capHeight(t, R) - 0.06 * tube, t)
				+ out * ring * 0.96
				+ Cloud.wobble(seed, t, 0.12 * tube)
			return position, 0.98 * tube * flat * wide * grown(t), out, 0.45
		end)
	end
	-- The middle, under the crown.
	add(function(t)
		local ring, tube, flat = Timeline.torus(t, R)
		return Cloud.axis(stage, Timeline.capHeight(t, R) + 0.14 * tube * flat, t),
			(0.65 * ring + 0.35 * tube) * grown(t),
			Vector3.yAxis,
			0.3
	end)
	for index = 1, tier.StemLumps do
		local start, seed =
			(index + random:NextNumber(-0.25, 0.25)) / tier.StemLumps, random:NextNumber(0, 900)
		local aside = random:NextUnitVector() * Vector3.new(0.1, 0, 0.1)
		add(function(t)
			local place = (start + Timeline.streamed(t)) % 1
			local top = Cloud.stemTop(t, R)
			local radius = Cloud.stemRadius(t, R, top * place, top)
			local ends = smooth(0, 0.1, place) * (1 - smooth(0.93, 1, place))
			return Cloud.axis(stage, top * place, t) + aside * radius + Cloud.wobble(seed, t, 0.1 * radius),
				0.86 * radius * ends * grown(t),
				Vector3.zero,
				0.35 + 0.5 * place
		end)
	end

	local shown = false
	local frame = 0
	return function(t, camera)
		local wanted = t > GROWS and t < GONE
		if wanted ~= shown then
			shown = wanted
			for _, lump in lumps do
				lump.Transparency = 1
				lump.Part.Transparency = 1
			end
			frame = 0
		end
		if not shown then
			return
		end
		frame += 1
		local eye = camera.CFrame.Position - stage.Origin
		local inside = math.round(Cloud.inside(stage, camera.CFrame.Position) * 20) / 20
		for index, lump in lumps do
			local position, size, normal, dark = lump.Pose(t)
			frames[index] = CFrame.new(stage.Origin + position)
			size = math.max(size, 0.1)
			if math.abs(size - lump.Size) > SIZE_ERROR * lump.Size then
				lump.Size = size
				lump.Part.Size = Vector3.one * size
			end
			local open = math.max(inside, Look.aside((position - eye).Magnitude, size))
			if open ~= lump.Transparency then
				lump.Transparency = open
				lump.Part.Transparency = open
			end
			if frame == 1 or (frame + index) % SHARE == 0 then
				lump.Part.Color = if normal == Vector3.zero
					then Look.dust(t):Lerp(Look.shade(t), dark)
					else Cloud.smoke(stage, t, normal, 0.85, dark)
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
