--!strict
--[[
	Colors of a tsunami, under the names that the parts of a flood know them by, see Effects/Flood/Look. This water is that of the
	sea: dark and heavy, green where light comes through it, and white where it breaks.
]]

local Client = script.Parent.Parent.Parent
local Flood = require(Client.Effects.Flood.Look)
local Kit = require(Client.Effects.Disaster.Kit)

local Look: { [string]: any } = table.clone(Flood) :: any

local rgb = Color3.fromRGB

--- Water, from below, and the mass of what is left of the wave when it has broken.
Look.WATER, Look.CEILING, Look.WAVE = rgb(48, 78, 84), rgb(120, 168, 166), rgb(150, 172, 174)
Look.FALLS = Kit.colors({
	0,
	rgb(248, 252, 252),
	0.4,
	rgb(214, 226, 228),
	0.75,
	rgb(158, 180, 184),
	1,
	rgb(234, 242, 242),
})
Look.SCUM, Look.FOAM = rgb(224, 234, 234), rgb(242, 247, 247)
Look.DARK, Look.PALE = rgb(28, 46, 50), rgb(116, 146, 148)
Look.ROLL = Kit.colors({ 0, rgb(255, 255, 255), 0.5, rgb(230, 238, 240), 1, rgb(164, 184, 188) })
Look.BOIL = Kit.colors({ 0, rgb(226, 234, 236), 0.4, rgb(255, 255, 255), 1, rgb(214, 224, 226) })
Look.WAKE = Kit.colors({ 0, rgb(244, 248, 248), 0.5, rgb(206, 220, 222), 1, rgb(140, 164, 168) })
Look.LUMPS = Kit.colors({ 0, rgb(255, 255, 255), 1, rgb(208, 220, 222) })
Look.SPLASH = Kit.colors({ 0, rgb(255, 255, 255), 0.5, rgb(230, 238, 240), 1, rgb(170, 188, 192) })
Look.GLOOM, Look.SHALLOW, Look.DEEP = rgb(198, 210, 220), rgb(132, 192, 190), rgb(38, 74, 84)
Look.CHURN, Look.NIGHT_CHURN = rgb(160, 180, 182), rgb(32, 40, 44)
Look.MURK = Kit.color(rgb(88, 134, 138))
Look.SPECKS = Kit.color(rgb(206, 230, 228))
Look.SHAFT = Kit.color(rgb(170, 224, 216))

--- The wall of the wave, from its foot to its lip: in front of the light, and with the sun behind it. Where it curls over it is
--- foam. Its back, and foam on it.
Look.WALL = {
	rgb(14, 32, 39),
	rgb(19, 45, 53),
	rgb(27, 61, 67),
	rgb(38, 80, 83),
	rgb(66, 114, 113),
	rgb(236, 243, 244),
}
Look.LIT = {
	rgb(16, 42, 48),
	rgb(23, 62, 66),
	rgb(35, 90, 90),
	rgb(56, 126, 118),
	rgb(104, 176, 159),
	rgb(240, 247, 245),
}
Look.BACK = rgb(40, 72, 80)
Look.CAP = rgb(240, 246, 247)
Look.STREAK = Kit.colors({ 0, rgb(150, 184, 186), 0.6, rgb(206, 224, 224), 1, rgb(255, 255, 255) })
Look.MIST = Kit.colors({ 0, rgb(255, 255, 255), 1, rgb(206, 218, 224) })
--- What the sea leaves bare when it draws back: wet sand, what is still under a film of water, and its edge.
Look.BED, Look.SHEEN, Look.EDGE = rgb(88, 77, 61), rgb(72, 76, 72), rgb(232, 238, 236)

return Look
