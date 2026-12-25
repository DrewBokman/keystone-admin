--!strict
--- Colors of the black hole. Nothing else in this folder names a color.

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local Look = {}

local rgb = Color3.fromRGB

--- Not even light gets out.
Look.BLACK = Color3.new(0, 0, 0)
Look.WHITE = Color3.new(1, 1, 1)
--- The dark around it, which has a trace of blue.
Look.DARK = rgb(3, 3, 8)

--- Added to the color of the ground for dust that is far from it.
Look.DUST = rgb(152, 134, 116)
--- Gas that has cooled, as the sun lights it.
Look.SMOKE = rgb(222, 206, 172)
--- What the picture is tinted with in the afterglow.
Look.EMBERS = rgb(255, 224, 196)
--- What the picture is tinted with where it takes the light away.
Look.GLOOM = rgb(178, 176, 196)

--- Gas by its heat, from the outer edge to the inner one.
local GAS = {
	{ At = 0, Color = rgb(58, 14, 6) },
	{ At = 0.22, Color = rgb(148, 44, 12) },
	{ At = 0.45, Color = rgb(238, 108, 28) },
	{ At = 0.68, Color = rgb(255, 172, 84) },
	{ At = 0.86, Color = rgb(255, 222, 168) },
	{ At = 1, Color = rgb(255, 246, 232) },
	--- Coming towards the camera it gets bluer than it is.
	{ At = 1.25, Color = rgb(226, 236, 255) },
}
--- What has this heat, times how bright it is.
function Look.gas(heat: number, bright: number): Color3
	local before = GAS[1]
	for _, after in GAS do
		if heat <= after.At then
			local span = after.At - before.At
			local color = if span == 0
				then after.Color
				else before.Color:Lerp(after.Color, (heat - before.At) / span)
			return Kit.scale(color, bright)
		end
		before = after
	end
	return Kit.scale(before.Color, bright)
end

--- The ring of light that goes around it before it gets here, and what glows around everything.
Look.RING = rgb(255, 238, 208)
Look.HALO = Kit.color(rgb(255, 150, 66))
--- Stars whose light is bent into arcs.
Look.STARS = { rgb(214, 228, 255), rgb(255, 240, 220), rgb(180, 206, 255), rgb(255, 214, 180) }
--- Its light on the ground.
Look.LAMP = rgb(255, 164, 92)

return Look
