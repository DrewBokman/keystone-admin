--!strict
--[[
	Colors of a flood. Nothing else in this folder names a color.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local Look = {}

local rgb = Color3.fromRGB

Look.WHITE = rgb(255, 255, 255)
--- Water full of earth, the same from below with the light behind it, and the mass of the wave, which is half foam.
Look.WATER, Look.CEILING, Look.WAVE = rgb(106, 92, 60), rgb(176, 158, 112), rgb(132, 115, 85)
--- Foam that falls down in front of it.
Look.FALLS = Kit.colors({
	0,
	rgb(240, 232, 214),
	0.35,
	rgb(206, 190, 160),
	0.7,
	rgb(168, 150, 118),
	1,
	rgb(226, 218, 200),
})
--- Foam on it, dirty and fresh.
Look.SCUM, Look.FOAM = rgb(232, 222, 202), rgb(236, 232, 222)
--- The sky on small waves.
Look.RIPPLE = rgb(186, 196, 204)
--- Dirt that wells up in it, dark and light.
Look.DARK, Look.PALE = rgb(58, 48, 32), rgb(158, 140, 102)
--- The sun on the waves.
Look.GLINT = Kit.color(rgb(255, 244, 214))
--- What falls down the front of the wave, what boils at its foot, what it leaves behind, lumps in it, water in the air, and spray.
Look.ROLL = Kit.colors({ 0, rgb(252, 248, 238), 0.5, rgb(222, 210, 186), 1, rgb(160, 142, 112) })
Look.BOIL = Kit.colors({ 0, rgb(214, 206, 192), 0.4, rgb(255, 253, 248), 1, rgb(206, 196, 180) })
Look.WAKE = Kit.colors({ 0, rgb(236, 226, 206), 0.5, rgb(204, 190, 164), 1, rgb(166, 150, 120) })
Look.LUMPS = Kit.colors({ 0, rgb(248, 244, 234), 1, rgb(196, 184, 160) })
Look.DROPS = Kit.colors({ 0, rgb(238, 240, 244), 1, rgb(196, 194, 192) })
Look.SPRAY = Kit.colors({ 0, rgb(236, 236, 234), 1, rgb(206, 206, 202) })
Look.SPLASH = Kit.colors({ 0, rgb(250, 248, 242), 0.5, rgb(226, 220, 208), 1, rgb(176, 164, 146) })
--- Wreckage.
Look.WOOD, Look.PALEWOOD, Look.WETWOOD, Look.METAL =
	rgb(120, 92, 62), rgb(158, 130, 94), rgb(82, 62, 44), rgb(120, 116, 112)
--- Mud, and what is only wet.
Look.MUD, Look.WET = rgb(98, 78, 52), rgb(66, 52, 36)
--- The light when the wave comes, and under water, near the surface and deep.
Look.GLOOM, Look.SHALLOW, Look.DEEP = rgb(206, 212, 218), rgb(206, 196, 142), rgb(98, 90, 58)
--- White water with earth in it, when the wave runs over the camera, by day and by night.
Look.CHURN, Look.NIGHT_CHURN = rgb(150, 134, 104), rgb(40, 37, 32)
--- Clouds of dirt, specks and light in it.
Look.MURK = Kit.color(rgb(150, 132, 90))
Look.SPECKS = Kit.color(rgb(226, 214, 176))
Look.SHAFT = Kit.color(rgb(226, 206, 140))

return Look
