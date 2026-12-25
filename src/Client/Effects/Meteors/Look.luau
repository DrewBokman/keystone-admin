--!strict
--[[
	Colors of a meteor shower. Nothing else in this folder names a color. Those of what glows by its heat are in Disaster/Kit.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local Look = {}

local rgb = Color3.fromRGB

--- The texture of the flames is orange itself, so this only shades it.
Look.FLAME = Kit.colors({
	0,
	rgb(255, 255, 244),
	0.4,
	rgb(255, 240, 200),
	0.75,
	rgb(255, 214, 160),
	1,
	rgb(220, 160, 130),
})
Look.CORE = Kit.colors({
	0,
	rgb(255, 252, 240),
	0.15,
	rgb(255, 234, 166),
	0.45,
	rgb(255, 176, 70),
	1,
	rgb(220, 80, 20),
})
--- By day thin fire would be pink in front of a blue sky, so its tail is pale yellow.
Look.CORE_BY_DAY = Kit.colors({
	0,
	rgb(255, 254, 246),
	0.25,
	rgb(255, 246, 206),
	0.6,
	rgb(255, 236, 170),
	1,
	rgb(255, 238, 206),
})
--- Smoke is lit from the front of the train first. Then it is white dust, as behind the great fireballs.
Look.SMOKE = Kit.colors({
	0,
	rgb(255, 196, 120),
	0.03,
	rgb(240, 222, 192),
	0.08,
	rgb(214, 226, 236),
	1,
	rgb(198, 214, 230),
})
Look.BAND = Kit.colors({
	0,
	rgb(255, 214, 140),
	0.06,
	rgb(250, 232, 204),
	0.2,
	rgb(216, 227, 236),
	1,
	rgb(204, 217, 230),
})
--- The rock itself, its halo by day and by night, the white spot in it, and the light on what is close. Over a blue sky an orange
--- halo would be pink.
Look.ROCK, Look.HALO_BY_DAY, Look.HALO = rgb(52, 40, 36), rgb(255, 226, 190), rgb(255, 160, 70)
Look.SPOT = Kit.color(rgb(255, 226, 170))
Look.LAMP = rgb(255, 150, 70)

--- The giant: blocks that are molten or dark, and the light on the ground under it.
Look.MOLTEN = rgb(255, 120, 50)
Look.STONE = rgb(70, 56, 50)
Look.GLARE = Kit.color(rgb(255, 140, 60))
--- Dust of its cloud in the light and in the shade.
Look.PALE, Look.DARK = rgb(196, 176, 150), rgb(66, 54, 46)

--- The texture of the fire is orange itself, so this only shades it.
Look.FIRE = Kit.colors({
	0,
	rgb(255, 255, 246),
	0.25,
	rgb(255, 240, 206),
	0.55,
	rgb(255, 200, 150),
	0.8,
	rgb(130, 84, 66),
	1,
	rgb(60, 50, 46),
})
Look.SPARKS = Kit.colors({ 0, rgb(255, 240, 200), 0.35, rgb(255, 160, 56), 1, rgb(190, 40, 10) })
--- The flash of an impact, the light in the air around it, the glow on the ground, the ring of dust, and the light on what is close.
Look.FLASH = Kit.color(rgb(255, 214, 150))
Look.BLOOM = Kit.color(rgb(255, 176, 104))
Look.GLOW = Kit.colors({ 0, rgb(255, 190, 110), 1, rgb(220, 60, 14) })
Look.RING = Kit.color(rgb(236, 224, 206))
Look.IMPACT_LAMP = rgb(255, 166, 88)
--- What thin dust tends to in front of the sky, or brown would look pink there.
Look.HAZE = rgb(196, 204, 200)
--- What dirt and dust tend to, whatever the ground is like, and what the fire makes of dirt, dust and clods at first.
Look.EARTH, Look.DUST = rgb(124, 98, 72), rgb(206, 194, 162)
Look.LIT_DIRT, Look.LIT_DUST, Look.LIT_CLODS = rgb(214, 120, 54), rgb(226, 140, 76), rgb(200, 110, 56)
--- Where a rock will land.
Look.WARNING = Kit.color(rgb(255, 146, 60))

--- The middle of a crater, and the smoke that is left over it.
Look.SCORCH = rgb(12, 9, 8)
Look.WISP = Kit.colors({ 0, rgb(74, 66, 62), 1, rgb(140, 136, 132) })

--- Metal that burns: magnesium and nickel make the head green, sodium the tail yellow.
Look.STREAK = Kit.colors({ 0, rgb(255, 150, 70), 0.55, rgb(255, 228, 176), 1, rgb(208, 255, 232) })
Look.STREAK_HEAD = Kit.color(rgb(216, 255, 236))
--- A rock that breaks up in the air, and the smoke that stays there.
Look.BURST = Kit.colors({ 0, rgb(236, 255, 240), 0.4, rgb(255, 220, 160), 1, rgb(255, 120, 50) })
Look.BURST_SMOKE = Kit.colors({
	0,
	rgb(255, 170, 90),
	0.08,
	rgb(140, 104, 86),
	0.3,
	rgb(120, 114, 110),
	1,
	rgb(150, 148, 146),
})

--- What the picture is tinted with: not at all, under the dust, and in the light of the giant.
Look.WHITE, Look.GLOOM, Look.GLARED = Color3.new(1, 1, 1), rgb(236, 206, 176), rgb(255, 214, 168)
--- By day shooting stars need some dusk behind them.
Look.DUSK = rgb(214, 218, 244)

return Look
