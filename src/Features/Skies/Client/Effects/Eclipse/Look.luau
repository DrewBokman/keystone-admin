--!strict
--- Colors of the eclipse. Nothing else in this folder names one.

local rgb = Color3.fromRGB

local Look = {}

Look.WHITE, Look.NONE = Color3.new(1, 1, 1), Color3.new()

--- The sun, what it blinds with, and the diamond.
Look.SUN = rgb(255, 252, 240)
Look.GLARE = rgb(255, 238, 206)
Look.DIAMOND = rgb(255, 250, 240)
--- The moon where it is seen before the sky is dark, and then.
Look.MOON = rgb(58, 66, 92)
Look.BLACK = rgb(2, 3, 7)
--- The corona, and the thin glowing edge of the sun with its flames.
Look.CORONA = rgb(214, 226, 255)
Look.CORONA_FAR = rgb(150, 178, 240)
Look.FIRE = rgb(255, 74, 92)

--- The dark sky, by degrees over the horizon: nearly black over us, and a sunset all around, since the sun still shines where
--- the shadow of the moon ends.
Look.SKY = {
	{ 90, rgb(5, 8, 22) },
	{ 48, rgb(8, 13, 34) },
	{ 26, rgb(17, 23, 52) },
	{ 15, rgb(46, 42, 78) },
	{ 9, rgb(112, 66, 82) },
	{ 5, rgb(196, 104, 70) },
	{ 1.5, rgb(238, 158, 86) },
	{ -1, rgb(214, 134, 84) },
	{ -4, rgb(70, 52, 66) },
}

--- Haze and fog in the shadow of the moon.
Look.AIR, Look.DECAY = rgb(20, 22, 42), rgb(66, 44, 50)
--- What is left of the light: a dusk without a color of its own.
Look.FILL = rgb(17, 20, 34)
--- The picture while the light falls, which is silvery, and when it is dark.
Look.SILVER, Look.NIGHT = rgb(222, 231, 250), rgb(196, 210, 246)

return Look
