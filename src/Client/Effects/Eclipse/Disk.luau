--!strict
--[[
	The sun and what the moon covers of it, with sharp edges and without an image: a row of beams across, each as long as the
	disk is wide there. Before it is dark, only that part of the moon is seen that is in front of the sun. The rest of it is as
	bright as the sky, as in nature.
]]

local Client = script.Parent.Parent.Parent
local Canvas = require(script.Parent.Canvas)
local Kit = require(Client.Effects.Disaster.Kit)

--- Where the row is along its way, from -1 to 1, and from where to where it reaches to the side there.
type Cut = (share: number) -> (number, number, number)

--- The part of its length by which each piece goes on at both ends.
local OVERLAP = 0.15

--- Returns what draws the shape, turned so that its sides are along a direction.
local function newRow(
	canvas: Canvas.Canvas,
	name: string,
	layer: number,
	count: number,
	look: { [string]: any }
)
	local ends: { { Attachment } }, beams: { Beam } = {}, {}
	for index = 1, count do
		ends[index] = { canvas.Point(layer), canvas.Point(layer) }
		beams[index] = canvas.Beam(name, ends[index][1], ends[index][2], {
			Color = look.Color,
			Brightness = look.Brightness or 1,
		})
	end
	return function(isThere: boolean, side: Vector2, cut: Cut, tint: Color3?)
		--- Where the row is at the ends of each of its pieces, and how wide.
		local places: { Vector2 }, widths: { number } = {}, {}
		if isThere then
			for index = 0, count do
				-- Closer together at the ends, where it is round.
				local along, from, to = cut(math.sin(math.pi * (index / count - 0.5)))
				local middle = (from + to) / 2
				places[index + 1] =
					Vector2.new(side.X * middle - side.Y * along, side.Y * middle + side.X * along)
				widths[index + 1] = canvas.Size(layer, math.max(to - from, 0))
			end
		end
		for index, beam in beams do
			beam.Enabled = isThere
			if isThere then
				local from, to = places[index], places[index + 1]
				-- A bit into its neighbors, or one could see through between them.
				local over = (to - from) * OVERLAP
				canvas.Put(ends[index][1], layer, from.X - over.X, from.Y - over.Y)
				canvas.Put(ends[index][2], layer, to.X + over.X, to.Y + over.Y)
				beam.Width0, beam.Width1 = widths[index], widths[index + 1]
				if tint then
					beam.Color = Kit.color(tint)
				end
			end
		end
	end
end

--- Where the row of a whole disk is.
local function round(middle: number, radius: number): Cut
	return function(share)
		local half = radius * math.sqrt(math.max(1 - share * share, 0))
		return radius * share, middle - half, middle + half
	end
end

--- The part of the moon in front of a sun that is this large.
local function bite(offset: number, moon: number, sun: number): Cut
	--- As if it always came from the same side.
	local d, side = math.max(math.abs(offset), 1e-3), if offset < 0 then -1 else 1
	-- Where their edges cross, seen from the middle of the sun.
	local crossing = (d * d + sun * sun - moon * moon) / (2 * d)
	local tall = if d >= moon + sun
		then 0
		elseif d + sun <= moon or crossing < 0 then sun
		elseif d + moon <= sun or crossing > d then moon
		else math.sqrt(math.max(sun * sun - crossing * crossing, 0))
	return function(share)
		local along = tall * share
		local ofSun = math.sqrt(math.max(sun * sun - along * along, 0))
		local ofMoon = math.sqrt(math.max(moon * moon - along * along, 0))
		local from, to = math.max(-ofSun, d - ofMoon), math.min(ofSun, d + ofMoon)
		to = math.max(from, to)
		return along, if side > 0 then from else -to, if side > 0 then to else -from
	end
end

return { newRow = newRow, round = round, bite = bite }
