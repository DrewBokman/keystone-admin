--!strict
--- Colours and shapes of what gadgets leave in the air: the fire and the smoke of a jetpack, and the light of a hoverboard. Nothing
--- else of them names a colour. What they are made of is built on the server and has its own.

local Lightning = require("@Client/Effects/Lightning/Look")

local Look = {}

local rgb = Color3.fromRGB
local point = NumberSequenceKeypoint.new

--- The fire in the middle, around it, and its light.
Look.CORE, Look.FLAME, Look.FIRE_LIGHT = rgb(214, 244, 255), rgb(255, 148, 46), rgb(255, 170, 84)
Look.FIRE = ColorSequence.new(rgb(255, 232, 178), rgb(255, 104, 26))
Look.SMOKE = ColorSequence.new(rgb(236, 230, 224), rgb(186, 187, 192))
Look.DUST = ColorSequence.new(rgb(206, 198, 184))
--- The board, on its way and in the air.
Look.GLOW, Look.PINK, Look.PALE = rgb(92, 232, 255), rgb(255, 92, 158), rgb(214, 250, 255)
Look.SPRAY = ColorSequence.new(rgb(236, 250, 255))

--- Speed lines, and the edges that a board draws behind it, by which of the two it is.
Look.AIR = ColorSequence.new(rgb(255, 255, 255))
Look.EDGES =
	{ ColorSequence.new(Look.GLOW, rgb(38, 120, 255)), ColorSequence.new(Look.PINK, rgb(170, 60, 255)) }
--- A hook with its claws, and the two strands of its rope.
Look.STEEL, Look.CLAW = rgb(178, 184, 194), rgb(236, 178, 62)
Look.STRANDS = { ColorSequence.new(rgb(214, 188, 146)), ColorSequence.new(rgb(120, 94, 62)) }

--- Puffs that roughen a trail of smoke without being seen one by one: each is much larger than the way between two of them.
Look.PUFFS = {
	Texture = Lightning.SMOKE,
	Color = Look.SMOKE,
	Transparency = NumberSequence.new({ point(0, 0.86), point(0.15, 0.76), point(0.5, 0.86), point(1, 1) }),
	Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.4, 0.3),
		NumberSequenceKeypoint.new(0.3, 3.4, 0.9),
		NumberSequenceKeypoint.new(1, 6, 1.6),
	}),
	Lifetime = NumberRange.new(1, 1.9),
	Speed = NumberRange.new(8, 16),
	SpreadAngle = Vector2.new(14, 14),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-25, 25),
	Drag = 2.5,
	LightInfluence = 0.9,
	ZOffset = -0.5,
} :: { [string]: any }

--- What is blown away on the ground below, or off the water.
Look.BLOWN = {
	Texture = Lightning.SMOKE,
	Transparency = NumberSequence.new({ point(0, 0.8), point(0.3, 0.72), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 1.2), point(1, 5) }),
	Lifetime = NumberRange.new(0.4, 0.8),
	Speed = NumberRange.new(9, 18),
	SpreadAngle = Vector2.new(86, 86),
	Rotation = NumberRange.new(0, 360),
	Drag = 3,
	LightInfluence = 0.9,
} :: { [string]: any }

--- What carries a board.
Look.HUMS = {
	Texture = Lightning.SPOT,
	Color = ColorSequence.new(Look.PALE, Look.GLOW),
	Transparency = NumberSequence.new({ point(0, 0.55), point(1, 1) }),
	Size = NumberSequence.new(1.1, 0.3),
	Lifetime = NumberRange.new(0.18, 0.3),
	Speed = NumberRange.new(3, 6),
	SpreadAngle = Vector2.new(8, 8),
	LightEmission = 1,
	LightInfluence = 0,
	LockedToPart = true,
} :: { [string]: any }

return Look
