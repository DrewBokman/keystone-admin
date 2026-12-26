--!strict
--- Colors of the aurora, by its style, and how it moves. Nothing else in this folder names a color.

local rgb = Color3.fromRGB

export type Style = {
	--- From the lower edge up. Several lists are for one curtain each, in turn.
	Colors: { { Color3 } },
	--- The light on the ground.
	Ground: Color3,
	--- How quickly it moves, how high its rays are and how bright it is, for each 1 is usual.
	Speed: number,
	Height: number,
	Light: number,
	--- How much it folds.
	Folds: number,
	--- Part of the curtains that this device can draw.
	Share: number,
	--- Whether rays meet over our heads as well.
	Crown: boolean,
}

local Look = {}

--- Oxygen glows green, and red where the air is thinner, higher up. The violet edges are nitrogen.
local GREEN =
	{ rgb(196, 255, 190), rgb(62, 255, 128), rgb(24, 214, 142), rgb(74, 104, 214), rgb(142, 60, 210) }
local VIOLET =
	{ rgb(255, 176, 236), rgb(214, 84, 255), rgb(142, 70, 246), rgb(88, 72, 226), rgb(52, 72, 188) }
local RED = { rgb(180, 255, 150), rgb(255, 132, 104), rgb(255, 56, 74), rgb(216, 30, 74), rgb(136, 20, 86) }
local BLUE = { rgb(196, 250, 255), rgb(66, 214, 255), rgb(42, 142, 255), rgb(52, 84, 236), rgb(84, 48, 196) }
local GOLD =
	{ rgb(255, 246, 180), rgb(255, 198, 74), rgb(255, 122, 66), rgb(226, 62, 104), rgb(136, 44, 158) }

Look.Styles = {
	green = {
		Colors = { GREEN },
		Ground = rgb(26, 88, 56),
		Speed = 1,
		Height = 1,
		Light = 1,
		Folds = 1,
		Share = 1,
		Crown = false,
	},
	violet = {
		Colors = { VIOLET },
		Ground = rgb(62, 32, 92),
		Speed = 1,
		Height = 1.1,
		Light = 1.1,
		Folds = 1,
		Share = 1,
		Crown = false,
	},
	red = {
		Colors = { RED },
		Ground = rgb(88, 26, 34),
		Speed = 0.8,
		Height = 1.35,
		Light = 1.05,
		Folds = 0.8,
		Share = 1,
		Crown = false,
	},
	blue = {
		Colors = { BLUE },
		Ground = rgb(24, 58, 98),
		Speed = 0.9,
		Height = 1.05,
		Light = 1.1,
		Folds = 1,
		Share = 1,
		Crown = false,
	},
	rainbow = {
		Colors = { GREEN, VIOLET, GOLD, BLUE, RED },
		Ground = rgb(48, 54, 74),
		Speed = 1.1,
		Height = 1.1,
		Light = 1.05,
		Folds = 1.1,
		Share = 1,
		Crown = false,
	},
	storm = {
		Colors = { GREEN, RED, VIOLET },
		Ground = rgb(44, 94, 62),
		Speed = 1.7,
		Height = 1.3,
		Light = 1.35,
		Folds = 1.35,
		Share = 1,
		Crown = true,
	},
	calm = {
		Colors = { GREEN },
		Ground = rgb(18, 60, 40),
		Speed = 0.45,
		Height = 0.7,
		Light = 0.75,
		Folds = 0.4,
		Share = 0.5,
		Crown = false,
	},
} :: { [string]: Style }

--- The night, by degrees over the horizon, and how much of it covers the game's own sky at most, see Dome.
Look.NIGHT = {
	{ 90, rgb(4, 7, 20) },
	{ 45, rgb(6, 11, 28) },
	{ 18, rgb(10, 20, 42) },
	{ 6, rgb(18, 34, 56) },
	{ -1, rgb(20, 36, 56) },
	{ -4, rgb(8, 14, 24) },
}
--- Haze at night, and the light of the stars on the ground.
Look.AIR, Look.DECAY = rgb(14, 24, 40), rgb(12, 20, 36)
Look.NONE, Look.FILL = rgb(0, 0, 0), rgb(8, 11, 20)

return Look
