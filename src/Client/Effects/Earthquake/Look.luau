--!strict
--[[
	Colors of an earthquake. Nothing else in this folder names a color. Everything that breaks has the color of the ground or
	the wall that it is on, so there are only those of what is under it, of dust, and of the lights in the sky.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local Look = {}

local rgb = Color3.fromRGB

--- Earth in the side of a crack, higher up and further down, and its bottom, which is black because no light gets there.
Look.EARTH, Look.DEEP, Look.BOTTOM = rgb(94, 75, 58), rgb(42, 33, 26), rgb(7, 6, 5)
--- What dust tends to, whatever it is made of, and how pale it is once it hangs in the air.
Look.DUST, Look.HAZE = rgb(198, 184, 160), rgb(222, 213, 196)
--- Plaster and mortar that trickle out of walls and ceilings.
Look.PLASTER = rgb(222, 215, 202)
--- What the picture is tinted with: not at all, and while the air is full of dust.
Look.WHITE, Look.DUSTY = Color3.new(1, 1, 1), rgb(246, 232, 206)

--- Lights over the horizon, as on films of real ones: blue-green, and white in the middle.
Look.GLOWS = { Kit.color(rgb(120, 205, 255)), Kit.color(rgb(140, 240, 225)), Kit.color(rgb(165, 195, 255)) }
Look.CORE = Kit.color(rgb(226, 248, 255))

--- Ground whose color nobody can tell.
Look.UNKNOWN = Color3.new(0.45, 0.4, 0.33)

--- The nearest of a few hundred colors, so that things that are nearly the same count as one.
function Look.round(color: Color3): Color3
	return Color3.new(
		math.round(12 * color.R) / 12,
		math.round(12 * color.G) / 12,
		math.round(12 * color.B) / 12
	)
end

return Look
