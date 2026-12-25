--!strict
--[[
	Colors of a volcano. Nothing else in this folder names a color. Those of what glows by its heat are in Disaster/Kit.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local Look = {}

local rgb = Color3.fromRGB

--- Rock of the slope and its foot, rust and ash near the top, and what is inside of the crater.
Look.ROCK, Look.BROWN, Look.RUST = rgb(58, 52, 51), rgb(88, 74, 65), rgb(118, 62, 44)
Look.ASH, Look.THROAT = rgb(124, 116, 110), rgb(54, 30, 26)
--- Cracks in the ground before it grows, once they are cold.
Look.CRACK = rgb(20, 16, 15)

--- Cooled lava on a stream, on its banks, and while there is some heat left under it.
Look.CRUST, Look.BANK, Look.CRACKED = rgb(24, 20, 20), rgb(44, 38, 38), rgb(150, 92, 74)
Look.HOT_CRUST = rgb(140, 44, 18)
--- The light of streams and of the lake on what is around them, and of their lamps.
Look.CAST = Kit.color(rgb(255, 110, 40))
Look.STREAM_LAMP, Look.LAKE_LAMP = rgb(255, 120, 50), rgb(255, 118, 44)
--- That of the lake by day. A red one would turn steam and a blue sky pink.
Look.LAKE_BY_DAY = rgb(255, 196, 120)
--- Smoke where a stream runs over the ground.
Look.FRONT_SMOKE = Kit.colors({ 0, rgb(170, 110, 84), 0.2, rgb(120, 112, 108), 1, rgb(172, 168, 166) })

--- The texture of the flames is orange itself, so this only shades it.
Look.FLAME = Kit.colors({ 0, rgb(255, 255, 240), 0.5, rgb(255, 226, 180), 1, rgb(200, 120, 90) })
Look.THROWN = Kit.colors({
	0,
	rgb(255, 240, 190),
	0.2,
	rgb(255, 196, 92),
	0.5,
	rgb(255, 124, 34),
	0.8,
	rgb(214, 56, 14),
	1,
	rgb(90, 20, 10),
})
--- The same in the sun, where red would turn pink in front of the sky.
Look.THROWN_BY_DAY = Kit.colors({
	0,
	rgb(255, 244, 204),
	0.25,
	rgb(255, 216, 124),
	0.55,
	rgb(255, 172, 62),
	0.85,
	rgb(196, 104, 40),
	1,
	rgb(84, 48, 36),
})
--- A bomb while it glows and once it is cold, the light around it, and its smoke.
Look.BOMB = rgb(255, 120, 60)
Look.COLD_BOMB = rgb(26, 21, 20)
Look.BOMB_LIGHT = Kit.color(rgb(255, 156, 66))
Look.BOMB_SMOKE = Kit.colors({ 0, rgb(190, 110, 70), 0.12, rgb(112, 100, 94), 1, rgb(150, 146, 142) })
--- What the dust that a bomb throws up tends to, at first and later.
Look.SPLASH, Look.SPLASHED = rgb(90, 80, 76), rgb(170, 164, 160)

--- Ash of the column in the light and in the shade, which has no red in it, or it would be pink in front of a blue sky.
--- Steam, and what the lava lights from below.
Look.PALE, Look.DARK, Look.STEAM, Look.EMBER =
	rgb(196, 196, 190), rgb(56, 55, 53), rgb(200, 208, 214), rgb(255, 104, 44)
--- What dust over the ground tends to, whatever the ground is like.
Look.CINDER = rgb(90, 88, 78)
--- Lightning in the ash.
Look.BOLT = rgb(206, 200, 255)

--- What the picture is tinted with: not at all, under the ash, and near the lava. And flakes of ash.
Look.WHITE, Look.GLOOM, Look.WARM = Color3.new(1, 1, 1), rgb(214, 212, 202), rgb(255, 228, 196)
Look.FLAKES = Kit.color(rgb(176, 170, 166))

return Look
