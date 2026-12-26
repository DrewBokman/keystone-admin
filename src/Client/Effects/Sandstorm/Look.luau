--!strict
--- Colors of the sandstorm. Nothing else in this folder names one.

local rgb = Color3.fromRGB

local Look = {}

Look.WHITE = Color3.new(1, 1, 1)
Look.NONE = Color3.new()

--- The dust of the wall, as the light of the game falls on it: from the foot, which is in the shade of the rest, to the top. And
--- what the sun adds at the top when it is behind it.
local MASS = { rgb(98, 80, 62), rgb(136, 111, 85), rgb(170, 140, 107), rgb(204, 172, 134) }
Look.RIM = rgb(255, 226, 176)
--- What frays at the top. The blue of the sky shines through it, and with that a darker one would be purple.
Look.FRINGE = rgb(242, 222, 184)

--- The color of the mass, from 0 at the foot to 1 at the top.
function Look.mass(tone: number): Color3
	local at = math.clamp(tone, 0, 0.999) * (#MASS - 1)
	local index = math.floor(at)
	return MASS[index + 1]:Lerp(MASS[index + 2], at - index)
end

--- The air in it, by strength, from thin to thick: towards the horizon and towards the sun over us.
Look.DUST = { rgb(198, 170, 134), rgb(162, 131, 98), rgb(122, 95, 70) }
Look.SKY = { rgb(222, 194, 154), rgb(190, 156, 118), rgb(150, 119, 88) }
--- Sand in the air near the camera, dark and lit.
Look.SAND, Look.GRAIN = rgb(206, 174, 132), rgb(240, 212, 170)
--- What is left of the light on the ground, the haze when it clears, and the whole picture.
Look.FILL, Look.GOLD, Look.TINT = rgb(66, 48, 32), rgb(250, 222, 150), rgb(255, 232, 200)
Look.LIGHTNING = rgb(255, 226, 196)
--- A dry bush.
Look.TWIG = rgb(112, 97, 74)

return Look
