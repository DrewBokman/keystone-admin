--!strict
--- A rope between two places that hangs down in the middle: a few beams that follow an arc, each curved so that no corner shows.

local Look = require("./Look")
local Make = require("@Client/Effects/Wield/Make")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")

export type Rope = {
	--- Hangs it between two places, so many studs down in its middle, and moved to the side by some for a tremble.
	Set: (from: Vector3, to: Vector3, sag: number, aside: number) -> (),
}

--- Beams that one is made of, studs that it is wide, and studs of it after which its twist is the same again.
local PIECES, WIDE = 2, 0.13

return function(scope: Scope.Scope, base: BasePart): Rope
	local ends: { Attachment } = {}
	for index = 0, PIECES do
		ends[index + 1] = New(scope, "Attachment", { Parent = base })
	end
	local beams: { { Edge: Beam, Core: Beam } } = {}
	for index = 1, PIECES do
		local function make(width: number, color: ColorSequence, order: number): Beam
			return New(scope, "Beam", {
				Attachment0 = ends[index],
				Attachment1 = ends[index + 1],
				Width0 = width,
				Width1 = width,
				Color = color,
				Transparency = NumberSequence.new(0),
				LightInfluence = 1,
				LightEmission = 0,
				Segments = 12,
				FaceCamera = true,
				ZOffset = order * 0.01,
				Parent = base,
			})
		end
		-- A dark edge, so that it is round and can be seen against the sky as well as a wall.
		beams[index] =
			{ Edge = make(WIDE * 1.5, Look.STRANDS[2], 0), Core = make(WIDE * 0.8, Look.STRANDS[1], 1) }
	end
	return {
		Set = function(from, to, sag, aside)
			local way = to - from
			local side = way:Cross(Vector3.yAxis)
			side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
			--- A parabola through both ends, and which way it goes there.
			local function at(share: number): (Vector3, Vector3)
				local bow = 4 * share * (1 - share)
				local slope = 4 * (1 - 2 * share)
				local off = side * aside - Vector3.yAxis * sag
				return from + way * share + off * bow, way + off * slope
			end
			local length = way.Magnitude / PIECES
			for index, point in ends do
				local place, along = at((index - 1) / PIECES)
				point.CFrame = base.CFrame:ToObjectSpace(Make.Along(place, along))
				-- A third of the way along the slope makes the curve of a beam the same parabola.
				local bend = along.Magnitude / PIECES / 3
				if index <= PIECES then
					beams[index].Edge.CurveSize0, beams[index].Core.CurveSize0 = bend, bend
				end
				if index > 1 then
					beams[index - 1].Edge.CurveSize1, beams[index - 1].Core.CurveSize1 = bend, bend
				end
			end
			for _, beam in beams do
				beam.Edge.Enabled, beam.Core.Enabled = length > 0.1, length > 0.1
			end
		end,
	}
end
