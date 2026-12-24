--!strict
--[[
	Colours, textures and sequences of the fireworks. Nothing else in this folder names a colour.

	A burning star is so bright that its middle looks white, and only its rim and its tail show the colour. So every
	look has a pale head and a deep tail. At night light is added to the sky. By day that can't be seen, so
	everything is solid then, wider and deeper.
]]

local Look = {}

local rgb = Color3.fromRGB
local point = NumberSequenceKeypoint.new

--- Textures that are part of every Roblox player.
Look.GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"
Look.SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
Look.SMOKE = "rbxasset://textures/particles/smoke_main.dds"

--- How bright everything is with reduced motion, compared to usual.
Look.CALM = 0.45

--- Burning charcoal, from the head to the end of the tail.
local EMBER = rgb(150, 52, 14)
local WHITE = Color3.new(1, 1, 1)

export type Palette = {
	--- Colour of the stars, what they change into, and the middle of the shell.
	Star: Color3,
	Later: Color3,
	Heart: Color3,
	--- What it lights up the smoke, the ground and people with.
	Light: Color3,
}

Look.PALETTES = {
	red = {
		Star = rgb(255, 38, 30),
		Later = rgb(255, 176, 60),
		Heart = rgb(255, 224, 150),
		Light = rgb(255, 96, 80),
	},
	blue = {
		Star = rgb(52, 92, 255),
		Later = rgb(60, 200, 255),
		Heart = rgb(255, 170, 70),
		Light = rgb(110, 145, 255),
	},
	green = {
		Star = rgb(40, 255, 92),
		Later = rgb(255, 214, 64),
		Heart = rgb(210, 90, 255),
		Light = rgb(110, 255, 140),
	},
	violet = {
		Star = rgb(172, 54, 255),
		Later = rgb(255, 92, 160),
		Heart = rgb(90, 235, 190),
		Light = rgb(190, 120, 255),
	},
	lemon = {
		Star = rgb(255, 224, 60),
		Later = rgb(90, 230, 90),
		Heart = rgb(255, 70, 60),
		Light = rgb(255, 226, 130),
	},
	pink = {
		Star = rgb(255, 62, 150),
		Later = rgb(178, 84, 255),
		Heart = rgb(120, 220, 255),
		Light = rgb(255, 120, 180),
	},
	ice = {
		Star = rgb(96, 214, 255),
		Later = rgb(84, 116, 255),
		Heart = rgb(60, 90, 255),
		Light = rgb(150, 215, 255),
	},
	silver = {
		Star = rgb(224, 232, 255),
		Later = rgb(255, 236, 205),
		Heart = rgb(255, 238, 214),
		Light = rgb(220, 226, 245),
	},
	gold = {
		Star = rgb(255, 170, 62),
		Later = rgb(255, 128, 36),
		Heart = rgb(255, 214, 130),
		Light = rgb(255, 178, 96),
	},
	amber = {
		Star = rgb(255, 132, 36),
		Later = rgb(255, 92, 20),
		Heart = rgb(255, 190, 90),
		Light = rgb(255, 150, 70),
	},
} :: { [string]: Palette }

--- How a tail looks: that of a star, of glowing charcoal, of glittering sparks that can be told apart, of a shell on
--- its way up, of a comet, or of the trunk of a palm.
export type Tail = "star" | "charcoal" | "glitter" | "rising" | "comet" | "trunk"

export type Style = {
	Texture: string,
	--- After how many of its widths the texture comes again.
	Length: number,
	Color: ColorSequence,
	Transparency: NumberSequence,
	Brightness: number,
	LightEmission: number,
	--- How its width changes, see Look.width.
	Profile: Profile,
}
type Profile = "star" | "sparks" | "comet" | "smoke"

--- How bright and how pale a head is, and how clear the tail is at its head, in its middle and shortly before its
--- end. Most are rows of glowing sparks that hang where they were left. Those are small in a wide tail, so they have
--- to be brighter.
type Shape = {
	Brightness: number,
	Pale: number,
	Clear: { number },
	--- Whether it cools down from white over gold to red.
	Glows: boolean,
	--- What its sparks look like, or nothing for a smooth ribbon.
	Sparks: string?,
	Length: number,
}
local TAILS: { [Tail]: Shape } = {
	star = { Brightness = 3.4, Pale = 0.55, Clear = { 0, 0.4, 0.8 }, Glows = false, Length = 1 },
	charcoal = {
		Brightness = 12,
		Pale = 0.45,
		Clear = { 0, 0.1, 0.55 },
		Glows = true,
		Sparks = Look.SMOKE,
		Length = 0.42,
	},
	glitter = {
		Brightness = 11,
		Pale = 0.6,
		Clear = { 0, 0, 0.4 },
		Glows = true,
		Sparks = Look.SPARKLE,
		Length = 2.4,
	},
	rising = {
		Brightness = 5,
		Pale = 0.4,
		Clear = { 0.1, 0.5, 0.85 },
		Glows = true,
		Sparks = Look.SMOKE,
		Length = 0.5,
	},
	-- These are so wide that a row of sparks would look like a string of pearls. Loose ones fly along instead.
	comet = { Brightness = 3, Pale = 0.6, Clear = { 0, 0.45, 0.8 }, Glows = true, Length = 1 },
	trunk = { Brightness = 2.4, Pale = 0.3, Clear = { 0, 0.4, 0.7 }, Glows = true, Length = 1 },
}

--- Deeper and darker, to stand out in front of a bright sky. Silver has no colour to deepen, so it gets white.
local function byDay(color: Color3): Color3
	local hue, saturation, value = color:ToHSV()
	if saturation < 0.25 then
		return WHITE
	end
	-- Yellow turns brown when it gets darker.
	local isWarm = hue > 0.03 and hue < 0.18
	return Color3.fromHSV(
		if isWarm then hue + 0.025 else hue,
		math.min(1, saturation * 1.5),
		value * if isWarm then 0.96 else 0.76
	)
end

local tails: { [string]: Style } = {}

--- The look of a trail, darker for those who asked for less motion. Kept, since it is needed again for every shell
--- of that colour. By day every star draws a ribbon of coloured smoke behind it, as shells do that are made for the
--- day.
function Look.tail(color: Color3, kind: Tail, isDay: boolean, isCalm: boolean): Style
	local key = `{color:ToHex()}{kind}{isDay}{isCalm}`
	local found = tails[key]
	if found then
		return found
	end
	local shape = TAILS[kind]
	if isDay then
		local own = byDay(color)
		found = {
			Texture = "",
			Length = 1,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, own:Lerp(WHITE, 0.2)),
				ColorSequenceKeypoint.new(0.12, own),
				ColorSequenceKeypoint.new(1, own:Lerp(WHITE, 0.1)),
			}),
			Transparency = NumberSequence.new({
				point(0, 0),
				point(0.12, 0),
				point(0.55, 0.25),
				point(1, 1),
			}),
			Brightness = 1,
			LightEmission = 0,
			Profile = "smoke",
		}
	else
		local glows, clear = shape.Glows, shape.Clear
		found = {
			Texture = shape.Sparks or "",
			Length = shape.Length,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, color:Lerp(WHITE, shape.Pale)),
				ColorSequenceKeypoint.new(0.1, color:Lerp(WHITE, shape.Pale * 0.35)),
				ColorSequenceKeypoint.new(0.5, color),
				ColorSequenceKeypoint.new(1, if glows then color:Lerp(EMBER, 0.75) else color),
			}),
			Transparency = NumberSequence.new({
				point(0, clear[1]),
				point(0.35, clear[2]),
				point(0.75, clear[3]),
				point(1, 1),
			}),
			Brightness = shape.Brightness * if isCalm then Look.CALM else 1,
			LightEmission = 1,
			Profile = if shape.Sparks then "sparks" elseif glows then "comet" else "star",
		}
	end
	tails[key] = found
	return found
end

--- Widths along a trail, as parts of that of its head: round in front and thin at the end, as wide as sparks spread,
--- or wider and wider like smoke.
local PROFILES: { [Profile]: { { number } } } = {
	star = { { 0, 0.4 }, { 0.05, 1 }, { 0.3, 0.7 }, { 1, 0.25 } },
	sparks = { { 0, 0.8 }, { 0.08, 1 }, { 0.5, 0.95 }, { 1, 0.6 } },
	comet = { { 0, 0.55 }, { 0.03, 1 }, { 0.3, 0.8 }, { 1, 0.3 } },
	smoke = { { 0, 0.7 }, { 0.06, 1 }, { 0.5, 1.7 }, { 1, 2.6 } },
}
--- How finely widths differ, since each is a sequence that is kept.
local FINE = 60
local widths: { [string]: NumberSequence } = {}

--- Widths along a trail whose head is that part of the widest one.
function Look.width(head: number, profile: Profile): NumberSequence
	local step = math.clamp(math.round(head * FINE), 1, FINE)
	local key = `{step}{profile}`
	local found = widths[key]
	if not found then
		local points = {}
		for _, pair in PROFILES[profile] do
			table.insert(points, point(pair[1], math.min(pair[2] * step / FINE, 1)))
		end
		found = NumberSequence.new(points)
		widths[key] = found
	end
	return found
end

--- A sequence from pairs of a time and a value.
function Look.keys(...: { number }): NumberSequence
	local points = {}
	for _, pair in { ... } do
		table.insert(points, point(pair[1], pair[2], pair[3] or 0))
	end
	return NumberSequence.new(points)
end

--- The same, but with only a part of what can be seen of it left, from 0 to 1.
function Look.fade(transparency: NumberSequence, part: number): NumberSequence
	local points = {}
	for _, one in transparency.Keypoints do
		table.insert(points, point(one.Time, 1 - (1 - one.Value) * part, one.Envelope * part))
	end
	return NumberSequence.new(points)
end

--- Colour of particles over their life: pale, their own, and at last glowing.
function Look.burning(color: Color3, isDay: boolean, embers: boolean?): ColorSequence
	local own = if isDay then byDay(color) else color
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, own:Lerp(WHITE, if isDay then 0.2 else 0.7)),
		ColorSequenceKeypoint.new(0.14, own:Lerp(WHITE, if isDay then 0 else 0.18)),
		ColorSequenceKeypoint.new(0.65, own),
		ColorSequenceKeypoint.new(1, if embers then own:Lerp(EMBER, 0.7) else own),
	})
end

--- Changes from one colour to the other in the middle of a life.
function Look.changing(from: Color3, to: Color3, isDay: boolean): ColorSequence
	local first, second = if isDay then byDay(from) else from, if isDay then byDay(to) else to
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, first:Lerp(WHITE, if isDay then 0.2 else 0.7)),
		ColorSequenceKeypoint.new(0.14, first:Lerp(WHITE, if isDay then 0 else 0.15)),
		ColorSequenceKeypoint.new(0.48, first),
		ColorSequenceKeypoint.new(0.6, second),
		ColorSequenceKeypoint.new(1, second),
	})
end

function Look.plain(color: Color3): ColorSequence
	return ColorSequence.new(color)
end

--- Smoke that no light falls on, at night and by day.
Look.DARK = rgb(15, 16, 20)
Look.PALE = rgb(158, 160, 164)
--- Smoke right over a mortar at night, with some of its fire on it.
Look.WARM = rgb(46, 36, 30)
--- Sparks of crackling stars, and of a shell on its way up.
Look.POP = rgb(255, 206, 128)
Look.SPARK = rgb(255, 178, 92)
--- The moment in which a shell bursts, and in which one leaves its mortar.
Look.FLASH = rgb(255, 240, 214)

--- Light is added up as vectors of red, green and blue.
function Look.toVector(color: Color3): Vector3
	return Vector3.new(color.R, color.G, color.B)
end

--- Smoke at night with some light on it.
function Look.litSmoke(light: Vector3): Color3
	local dark = Look.DARK
	return Color3.new(dark.R + light.X, dark.G + light.Y, dark.B + light.Z)
end

--- What lights up the ground and people is paler than the stars look.
function Look.lamp(light: Vector3): Color3
	return Color3.new(light.X, light.Y, light.Z):Lerp(WHITE, 0.6)
end

return Look
