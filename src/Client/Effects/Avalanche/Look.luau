--!strict
--[[
	Colors of an avalanche. The first ones have the names by which the wave of a flood knows them, see Effects/Flood/Look, since
	the dense snow at the front is drawn like one.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local rgb = Color3.fromRGB
local Look: { [string]: any } = {}

--- Snow that runs, in and under the shadow of its cloud.
Look.WATER, Look.CEILING, Look.WAVE = rgb(214, 224, 236), rgb(236, 242, 250), rgb(206, 217, 230)
Look.FALLS = Kit.colors({ 0, rgb(250, 252, 255), 0.5, rgb(214, 224, 238), 1, rgb(240, 245, 252) })
Look.ROLL = Kit.colors({ 0, rgb(255, 255, 255), 0.5, rgb(228, 235, 245), 1, rgb(182, 196, 216) })
Look.BOIL = Kit.colors({ 0, rgb(222, 231, 243), 0.4, rgb(255, 255, 255), 1, rgb(210, 221, 236) })
Look.WAKE = Kit.colors({ 0, rgb(246, 249, 253), 0.5, rgb(222, 230, 242), 1, rgb(188, 202, 222) })
Look.LUMPS = Kit.colors({ 0, rgb(255, 255, 255), 1, rgb(214, 224, 238) })
Look.DROPS, Look.SPRAY = Look.LUMPS, Look.WAKE

--- The cloud of powder: its lit billows, which come out of the shadow, what stays in the shadow near the ground, and
--- what hangs in the air behind it.
Look.BILLOW = Kit.colors({
	0,
	rgb(168, 184, 210),
	0.22,
	rgb(250, 252, 255),
	0.6,
	rgb(236, 242, 251),
	1,
	rgb(196, 208, 228),
})
Look.SHADE = Kit.colors({ 0, rgb(126, 144, 176), 0.5, rgb(164, 180, 207), 1, rgb(196, 208, 228) })
Look.HAZE = Kit.colors({ 0, rgb(232, 239, 249), 1, rgb(214, 224, 239) })
--- The bulges that give it its shape.
Look.BULGE, Look.UNDER = rgb(244, 248, 255), rgb(176, 192, 218)
--- Snow that lies there, in the light and in the shadow, blocks of it, and the crack that it breaks off at.
Look.SNOW, Look.HOLLOW, Look.BLOCK = rgb(240, 245, 252), rgb(200, 212, 230), rgb(226, 235, 246)
Look.CRACK = rgb(66, 82, 108)
--- No color at all, and what it looks like inside of the cloud, by day and by night.
Look.WHITE, Look.WHITE_OUT, Look.NIGHT_OUT = rgb(255, 255, 255), rgb(228, 235, 246), rgb(60, 68, 84)
Look.FLURRY = Kit.color(rgb(248, 251, 255))

return Look
