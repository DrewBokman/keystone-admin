--!strict
--[[
	Colours, textures and strengths of the lightning. Nothing else in this folder names a colour.

	The channel is so hot that it looks white, whatever its colour. That only shows in the air around it, which is blue to
	violet. From afar dust and rain take the blue away, so it gets paler and warmer.

	Everything adds light and has none of its own, so at a brightness of 0 it isn't there.
]]

local Look = {}

local rgb = Color3.fromRGB
local point = NumberSequenceKeypoint.new

--- Textures that are part of every Roblox player: a round soft spot, lumpy smoke, and a small star.
Look.SPOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"
Look.SMOKE = "rbxasset://textures/particles/smoke_main.dds"
Look.SPARK = "rbxasset://textures/particles/sparkles_main.dds"
Look.BLOT = "rbxasset://textures/particles/explosion01_core_main.dds"

--- One kind of beam: its colour from near and from afar, how bright it is at the most, and its texture. Of Spot a
--- ribbon only shows the middle, which makes its edges soft, unless it is a patch.
export type Ribbon = {
	Near: Color3,
	Far: Color3,
	Brightness: number,
	Transparency: NumberSequence,
	Texture: string,
	IsPatch: boolean,
	--- Whether it lies as its joints do, instead of turning to the camera.
	IsFlat: boolean?,
	Segments: number,
}

Look.CORE = {
	Near = rgb(243, 246, 255),
	Far = rgb(255, 238, 226),
	Brightness = 2.6,
	Transparency = NumberSequence.new(0),
	Texture = "",
	IsPatch = false,
	Segments = 4,
} :: Ribbon
Look.GLOW = {
	Near = rgb(140, 152, 255),
	Far = rgb(196, 170, 226),
	Brightness = 1.05,
	Transparency = NumberSequence.new(0.3),
	Texture = Look.SPOT,
	IsPatch = false,
	Segments = 6,
} :: Ribbon
Look.HALO = {
	Near = rgb(104, 104, 232),
	Far = rgb(150, 130, 200),
	Brightness = 0.55,
	Transparency = NumberSequence.new(0.45),
	Texture = Look.SPOT,
	IsPatch = false,
	Segments = 8,
} :: Ribbon
--- Clouds that are lit from within: lumps, and the light between them.
Look.LUMP = {
	Near = rgb(172, 180, 236),
	Far = rgb(206, 188, 214),
	Brightness = 1.55,
	Transparency = NumberSequence.new(0.15),
	Texture = Look.SMOKE,
	IsPatch = true,
	Segments = 2,
} :: Ribbon
Look.HAZE = {
	Near = rgb(120, 126, 208),
	Far = rgb(160, 140, 190),
	Brightness = 0.7,
	Transparency = NumberSequence.new(0.3),
	Texture = Look.SPOT,
	IsPatch = true,
	Segments = 2,
} :: Ribbon
--- On wet ground around the place where it strikes.
Look.GLINT = {
	Near = rgb(186, 194, 255),
	Far = rgb(186, 194, 255),
	Brightness = 0.9,
	Transparency = NumberSequence.new(0.2),
	Texture = Look.SPOT,
	IsPatch = true,
	IsFlat = true,
	Segments = 1,
} :: Ribbon

--- Studs from which on everything looks as from afar.
Look.FAR = 1100

--- What lights up the ground, and people.
Look.LIGHT = rgb(196, 206, 255)

--- What flies off where it strikes, and what rises from the wet.
local sparks: { [string]: any } = {
	Texture = Look.SPARK,
	Color = ColorSequence.new(rgb(255, 240, 214), rgb(255, 150, 60)),
	Transparency = NumberSequence.new({ point(0, 0), point(0.7, 0.2), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 0.55), point(1, 0.15) }),
	Lifetime = NumberRange.new(0.35, 0.9),
	Speed = NumberRange.new(16, 44),
	SpreadAngle = Vector2.new(62, 62),
	Acceleration = Vector3.new(0, -70, 0),
	Drag = 1.2,
	LightEmission = 1,
	LightInfluence = 0,
	Brightness = 2,
}
local steam: { [string]: any } = {
	Texture = Look.SMOKE,
	Color = ColorSequence.new(rgb(206, 210, 220)),
	Transparency = NumberSequence.new({ point(0, 1), point(0.12, 0.62), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 2.5), point(1, 11) }),
	Lifetime = NumberRange.new(1.4, 2.4),
	Speed = NumberRange.new(3, 8),
	SpreadAngle = Vector2.new(38, 38),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-20, 20),
	Acceleration = Vector3.new(2, 2, 0),
	Drag = 1.4,
	LightInfluence = 1,
}

Look.SPARKS, Look.STEAM = sparks, steam

--- A cloud that gathers where a bolt begins that somebody called, since there may be none in the sky, and the space
--- that it fills.
Look.CLOUD_SIZE = Vector3.new(72, 8, 72)
Look.CLOUD = {
	Texture = Look.SMOKE,
	Color = ColorSequence.new(rgb(58, 60, 74)),
	Transparency = NumberSequence.new({ point(0, 1), point(0.22, 0.4), point(0.6, 0.5), point(1, 1) }),
	Size = NumberSequence.new({ point(0, 14), point(0.3, 26), point(1, 34) }),
	Lifetime = NumberRange.new(2, 2.8),
	Speed = NumberRange.new(1, 5),
	SpreadAngle = Vector2.new(80, 80),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-12, 12),
	LightInfluence = 0.6,
} :: { [string]: any }

--- The ground where such a bolt struck, and how much of that can be seen at first.
Look.SCORCH, Look.SCORCH_CLEAR = rgb(18, 15, 14), 0.15

--- The orb of a staff that has just called one.
Look.SPENT = rgb(46, 50, 84)

--- A colour as it looks from so many studs away.
function Look.at(ribbon: Ribbon, away: number): ColorSequence
	return ColorSequence.new(ribbon.Near:Lerp(ribbon.Far, math.clamp((away - 300) / (Look.FAR - 300), 0, 1)))
end

return Look
