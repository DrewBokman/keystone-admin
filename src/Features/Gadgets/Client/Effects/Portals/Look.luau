--!strict
--- Colours of portals, by which of the two they are. Nothing else of them names a colour.

local Lightning = require("@Client/Effects/Lightning/Look")

export type Colors = { Name: string, Main: Color3, Pale: Color3, Deep: Color3 }

local rgb = Color3.fromRGB
local point = NumberSequenceKeypoint.new

local Look = {
	COLORS = {
		{ Name = "Blue", Main = rgb(46, 168, 255), Pale = rgb(196, 236, 255), Deep = rgb(12, 40, 110) },
		{ Name = "Orange", Main = rgb(255, 140, 38), Pale = rgb(255, 228, 184), Deep = rgb(110, 38, 8) },
	} :: { Colors },
	--- What is seen through one where there is only sky, at its middle and at the ground, by day and by night.
	DAY = rgb(150, 196, 236),
	NIGHT = rgb(20, 26, 48),
	LOW_DAY = rgb(214, 228, 238),
	LOW_NIGHT = rgb(34, 40, 62),
	--- Behind the picture, and what is seen where there is nothing.
	DARK = rgb(10, 12, 20),
	--- Below a gradient, which it doesn't change.
	WHITE = rgb(255, 255, 255),
}

--- A color all along something, and from one to another.
function Look.Along(from: Color3, to: Color3?): ColorSequence
	return ColorSequence.new(from, to or from)
end

--- Colors one after the other, each at a share of the way, from 0 to 1.
function Look.Stops(stops: { { At: number, Color: Color3 } }): ColorSequence
	local keypoints: { ColorSequenceKeypoint } = {}
	for index, stop in stops do
		keypoints[index] = ColorSequenceKeypoint.new(stop.At, stop.Color)
	end
	return ColorSequence.new(keypoints)
end

--- A color in so much light, from 0 on.
function Look.Lit(color: Color3, light: number): Color3
	return Color3.new(color.R * light, color.G * light, color.B * light)
end

--- What some colors are together, seen from far away.
function Look.Mean(colors: { Color3 }): Color3
	local red, green, blue = 0, 0, 0
	for _, color in colors do
		red, green, blue = red + color.R, green + color.G, blue + color.B
	end
	return Color3.new(red / #colors, green / #colors, blue / #colors)
end

--- Specks that come off the rim, and what bursts out when something goes through.
function Look.Specks(colors: Colors): { [string]: any }
	return {
		Texture = Lightning.SPOT,
		Color = ColorSequence.new(colors.Pale, colors.Main),
		Transparency = NumberSequence.new({ point(0, 1), point(0.2, 0.1), point(1, 1) }),
		Size = NumberSequence.new(0.34, 0.06),
		Lifetime = NumberRange.new(0.6, 1.3),
		Speed = NumberRange.new(0.6, 2.2),
		SpreadAngle = Vector2.new(24, 24),
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 2,
	}
end

return Look
