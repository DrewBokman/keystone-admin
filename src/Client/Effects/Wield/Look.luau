--!strict
--[[
	Colours and particles of what the tools do: the tether of the gravity gun, the ray and the ice of the freeze ray, and
	rockets. Nothing else of them names a colour. The tools themselves are made on the server and have theirs there.
]]

local Client = script.Parent.Parent.Parent
local Lightning = require(Client.Effects.Lightning.Look)

local Look = {}

local rgb = Color3.fromRGB
local point, color = NumberSequenceKeypoint.new, ColorSequenceKeypoint.new
local PUFF = "rbxasset://textures/explosion.png"

--- The same colour from one end to the other.
function Look.Even(one: Color3): ColorSequence
	return ColorSequence.new(one)
end

--- A colour that is a little paler, by a share from 0 to 1.
function Look.Paler(one: Color3, share: number): Color3
	return one:Lerp(Color3.new(1, 1, 1), share)
end

------------------------------------------------------------------------------------- the gravity gun

Look.WARM, Look.WARM_PALE = rgb(255, 150, 52), rgb(255, 226, 186)
--- What a thrown thing leaves behind it.
Look.WARM_FADES = ColorSequence.new(Look.WARM_PALE, Look.WARM)

------------------------------------------------------------------------------------- the freeze ray

Look.COLD, Look.COLD_PALE = rgb(96, 206, 255), rgb(232, 250, 255)
--- What is in the tank when it is empty.
Look.COLD_EMPTY = rgb(52, 78, 96)
Look.ICE, Look.ICE_DEEP, Look.SNOW, Look.CRACK =
	rgb(172, 220, 246), rgb(120, 190, 234), rgb(238, 248, 255), rgb(246, 252, 255)
--- The light in front of a block of ice, its pieces, and the mist at its foot.
Look.ICE_LIGHT, Look.ICE_PIECES = rgb(150, 214, 255), rgb(190, 230, 250)
Look.ICE_MIST = ColorSequence.new(rgb(226, 242, 255))
--- Flakes and cold air, where a ray hits and where ice breaks.
Look.FLAKE = {
	Texture = Lightning.SPARK,
	Color = ColorSequence.new(Look.COLD_PALE, Look.COLD),
	Size = NumberSequence.new(0.5, 0.1),
	Lifetime = NumberRange.new(0.4, 1),
	Speed = NumberRange.new(5, 17),
	SpreadAngle = Vector2.new(75, 75),
	Acceleration = Vector3.new(0, -22, 0),
	Drag = 2,
	LightEmission = 1,
	LightInfluence = 0,
	Rate = 0,
} :: { [string]: any }
Look.COLD_AIR = {
	Texture = Lightning.SMOKE,
	Color = ColorSequence.new(rgb(222, 240, 255)),
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	}),
	Size = NumberSequence.new(1.6, 5),
	Lifetime = NumberRange.new(0.7, 1.4),
	Speed = NumberRange.new(2, 7),
	SpreadAngle = Vector2.new(70, 70),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-40, 40),
	Drag = 2,
	LightInfluence = 0.9,
	Rate = 0,
} :: { [string]: any }

------------------------------------------------------------------------------------- rockets

Look.BRASS, Look.RED, Look.DARK = rgb(206, 168, 92), rgb(206, 58, 44), rgb(58, 62, 54)
--- The light of the fire behind it, that fire, and the smoke that stays in the air.
Look.FIRE_LIGHT = rgb(255, 176, 74)
Look.FIRE_BEHIND = ColorSequence.new(rgb(255, 240, 200), rgb(255, 110, 30))
Look.TRAIL = ColorSequence.new(rgb(226, 218, 210), rgb(170, 171, 176))
--- The light of one that goes off, and pieces when there is nothing that they could come from.
Look.BLAST_LIGHT, Look.METAL = rgb(255, 184, 104), rgb(120, 116, 104)
--- What comes out of it.
Look.FIRE = {
	Texture = PUFF,
	Color = ColorSequence.new({
		color(0, rgb(255, 244, 208)),
		color(0.18, rgb(255, 176, 62)),
		color(0.45, rgb(222, 84, 22)),
		color(0.75, rgb(92, 48, 34)),
		color(1, rgb(58, 52, 50)),
	}),
	Transparency = NumberSequence.new({ point(0, 0.05), point(0.45, 0.2), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 4), point(0.25, 9), point(1, 12) }),
	Lifetime = NumberRange.new(0.45, 0.85),
	Speed = NumberRange.new(8, 30),
	SpreadAngle = Vector2.new(85, 85),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-60, 60),
	Drag = 5,
	LightEmission = 0.65,
	LightInfluence = 0,
	Rate = 0,
} :: { [string]: any }
Look.SMOKE = {
	Texture = Lightning.SMOKE,
	Color = ColorSequence.new(rgb(58, 54, 52), rgb(128, 126, 126)),
	Transparency = NumberSequence.new({ point(0, 1), point(0.12, 0.15), point(0.5, 0.45), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 6), point(0.4, 12), point(1, 18) }),
	Lifetime = NumberRange.new(1.9, 3.6),
	Speed = NumberRange.new(6, 18),
	SpreadAngle = Vector2.new(60, 60),
	Acceleration = Vector3.new(0, 5, 0),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-18, 18),
	Drag = 2.2,
	LightInfluence = 0.9,
	Rate = 0,
} :: { [string]: any }
Look.SPARKS = {
	Texture = Lightning.SPARK,
	Color = ColorSequence.new(rgb(255, 236, 190), rgb(255, 122, 36)),
	Size = NumberSequence.new({ point(0, 0.7), point(1, 0.1) }),
	Lifetime = NumberRange.new(0.4, 1.1),
	Speed = NumberRange.new(26, 70),
	SpreadAngle = Vector2.new(80, 80),
	Acceleration = Vector3.new(0, -80, 0),
	Drag = 1.4,
	LightEmission = 1,
	LightInfluence = 0,
	Brightness = 2,
	Rate = 0,
} :: { [string]: any }
Look.DUST = {
	Texture = Lightning.SMOKE,
	Color = ColorSequence.new(rgb(190, 180, 164)),
	Transparency = NumberSequence.new({ point(0, 0.3), point(0.4, 0.55), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 3), point(1, 8) }),
	Lifetime = NumberRange.new(0.8, 1.4),
	Speed = NumberRange.new(34, 50),
	-- Flat over the ground, in all directions.
	SpreadAngle = Vector2.new(0, 180),
	Rotation = NumberRange.new(0, 360),
	Drag = 4,
	LightInfluence = 0.95,
	Rate = 0,
} :: { [string]: any }
--- One bright spot that is gone at once.
Look.FLASH = {
	Texture = Lightning.SPOT,
	Color = ColorSequence.new(rgb(255, 238, 200)),
	Transparency = NumberSequence.new({ point(0, 0.1), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 12), point(1, 20) }),
	Lifetime = NumberRange.new(0.16),
	Speed = NumberRange.new(0),
	LightEmission = 1,
	LightInfluence = 0,
	Brightness = 2,
	Rate = 0,
	ZOffset = 3,
} :: { [string]: any }

return Look
