--!strict
--[[
	What there is to see before the wave: the sea draws back from the shore and leaves wet ground bare, and far out a dark line
	stands up on the horizon. Where the map has no sea there is only the line.

	The map's own water can't be moved, so the ground that is laid bare is laid over it, from the shore out, with foam along the edge
	that runs away. It is gone as soon as the wave is over it.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(Client.Effects.Flood.Stage)

local smooth = FloodTimeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Studs that the sea draws back, that it is wide, and that the bare ground lies over it.
local FAR, WIDE, OVER = 260, 2048, 0.3
--- Studs of it that are still under a film of water, and that reach under the shore.
local FILM, UNDER = 46, 14
--- Seconds at which it begins and at which it is as far out as it gets, after the beginning and after the wave sets off.
local BEGINS, ENDS = 0.4, 5
--- Pieces of foam along its edge, and studs that the edge is uneven.
local PIECES, UNEVEN = 24, 22
--- The line on the horizon: studs that it is thick.
local LINE = 3

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	params: { [string]: any }
): (camera: Camera, dt: number) -> ()
	local surge, Look, frame = stage.Surge, stage.Look, stage.Frame
	local shore: number?, tide: number = params.Shore, params.Tide or 0
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local function add(name: string, color: Color3, material: Enum.Material, reflects: number): number
		local part: BasePart = Kit.part(scope, "Part", {
			Name = name,
			Color = color,
			Material = material,
			Reflectance = reflects,
			CFrame = AWAY,
			Size = Vector3.one,
			Parent = stage.Base,
		})
		table.insert(stage.Pieces, part)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return #parts
	end
	local line = add("Line", Look.WALL[1], Enum.Material.SmoothPlastic, 0)
	local bed, film: { number }, foam: { Beam } = 0, {}, {}
	local ends: { Attachment } = {}
	if shore then
		bed = add("Bed", Look.BED, Enum.Material.Sand, 0)
		for index = 1, PIECES do
			film[index] = add("Film", Look.SHEEN, Enum.Material.SmoothPlastic, 0.18)
		end
		for index = 0, PIECES do
			ends[index + 1] = New(scope, "Attachment", { Parent = stage.Base })
		end
		for index = 1, PIECES do
			foam[index] = New(scope, "Beam", {
				Name = "Edge",
				Attachment0 = ends[index],
				Attachment1 = ends[index + 1],
				Segments = 2,
				Texture = Kit.SMOKE,
				TextureMode = Enum.TextureMode.Wrap,
				TextureLength = 30,
				TextureSpeed = 0.1,
				Width0 = 9,
				Width1 = 9,
				Color = Kit.color(Look.EDGE),
				LightInfluence = 1,
				Transparency = Kit.fade({ 0, 0.9, 1, 0.9 }),
				Enabled = false,
				Parent = stage.Base,
			})
		end
	end

	--- Puts a part from one place along the way to another. Its top is at a height.
	local function lay(
		index: number,
		x0: number,
		x1: number,
		top: number,
		thick: number,
		z: number,
		wide: number
	)
		if x1 - x0 < 0.5 then
			frames[index] = AWAY
			return
		end
		local size = Vector3.new(math.ceil(x1 - x0), thick, wide)
		if parts[index].Size ~= size then
			parts[index].Size = size
		end
		frames[index] = frame * CFrame.new(x1 - size.X / 2, top - thick / 2, z)
	end

	local isBare = false
	local wide = WIDE / PIECES
	return function(_, _)
		local t = stage.T
		-- The wave stands up where the line was.
		local up = smooth(1.5, surge.Warn + 0.5, t) * (1 - smooth(surge.Warn, surge.Warn + 1, t))
		if up > 0 then
			local tall = 0.3 * surge.Crest * smooth(1.5, surge.Warn, t)
			lay(line, surge.Begins - LINE, surge.Begins, tall, tall + 4, stage.Middle, WIDE)
		else
			frames[line] = AWAY
		end
		local from = shore
		if from then
			local middle = stage.Middle
			local out = FAR * smooth(BEGINS, surge.Warn + ENDS, t) * stage.Left
			-- What the wave has reached is under it.
			local reached = surge.Front(middle, t)
			local isOn = out > 1 and reached < from + UNDER and t < surge.Ebb
			if isOn ~= isBare then
				isBare = isOn
				for _, beam in foam do
					beam.Enabled = isOn
				end
			end
			if isOn then
				local top = tide + OVER
				local knots = table.create(PIECES + 1, 0)
				for index = 0, PIECES do
					local z = middle - WIDE / 2 + index * wide
					local x = from
						- out
						+ UNEVEN
							* smooth(0, 60, out)
							* math.noise(z / 70, 0.15 * t, surge.Seed % 100 + 0.5)
					knots[index + 1] = x
					ends[index + 1].CFrame = CFrame.fromMatrix(
						Vector3.new(x, top + 0.25, z),
						Vector3.zAxis,
						Vector3.xAxis,
						Vector3.yAxis
					)
				end
				lay(bed, from - math.max(out - FILM, 0), from + UNDER, top, 0.4, middle, WIDE)
				for index = 1, PIECES do
					local z = middle - WIDE / 2 + (index - 0.5) * wide
					local x = (knots[index] + knots[index + 1]) / 2
					lay(film[index], x, from - math.max(out - FILM, 0) + 1, top - 0.05, 0.3, z, wide + 0.05)
				end
			else
				frames[bed] = AWAY
				for _, index in film do
					frames[index] = AWAY
				end
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
