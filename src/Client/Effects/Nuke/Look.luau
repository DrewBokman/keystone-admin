--!strict
--[[
	Colours, textures and particle sequences of the nuke. Nothing else in this folder names a colour.

	Fire and smoke are one thing here: every puff has a heat from 1 (white) to 0 (cold), which decides its
	colour and how much it glows by itself.
]]

local Look = {}

local rgb = Color3.fromRGB

--- Textures that are part of every Roblox player.
Look.PUFF = "rbxasset://textures/explosion.png"
Look.SOFT = "rbxasset://textures/particles/smoke_main.dds"
Look.GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"

Look.WHITE = Color3.new(1, 1, 1)
--- The shock front, condensed air, dust that jumps up, ash and the mark on the ground.
Look.FRONT = rgb(236, 230, 220)
Look.MIST = rgb(236, 240, 246)
Look.JUMP = rgb(196, 178, 150)
Look.ASH = rgb(150, 146, 142)
Look.SCORCH = rgb(16, 13, 11)
--- The picture while the fire lights it, and under the cloud.
Look.WARM = rgb(255, 230, 206)
Look.GLOOM = rgb(236, 222, 208)
Look.INSIDE = rgb(206, 168, 132)
--- What the game's haze and clouds turn towards.
Look.HAZE = rgb(178, 154, 134)
Look.DECAY = rgb(92, 74, 66)
Look.SMOG = rgb(96, 84, 78)

Look.STENCIL = Enum.Font.Oswald
Look.PAINT = {
	Olive = rgb(84, 88, 66),
	DarkOlive = rgb(72, 76, 58),
	Hatch = rgb(80, 84, 64),
	Fin = rgb(70, 74, 58),
	Seam = rgb(48, 50, 40),
	Bolt = rgb(112, 110, 99),
	Bare = rgb(146, 143, 134),
	Worn = rgb(120, 118, 104),
	Soot = rgb(44, 43, 38),
	Rust = rgb(104, 72, 50),
	Yellow = rgb(190, 154, 58),
	Pale = rgb(206, 202, 184),
	Red = rgb(134, 52, 40),
}

type Keys = { { at: number, value: any } }

local function key(at: number, value: any)
	return { at = at, value = value }
end

--- Colour between the two keys around a place.
local function mix(keys: Keys, at: number): Color3
	local previous = keys[1]
	for _, current in keys do
		if at <= current.at then
			local span = current.at - previous.at
			return if span <= 0
				then current.value
				else previous.value:Lerp(current.value, (at - previous.at) / span)
		end
		previous = current
	end
	return previous.value
end

--- By heat.
local FIRE: Keys = {
	key(0, rgb(44, 18, 12)),
	key(0.12, rgb(126, 40, 10)),
	key(0.27, rgb(232, 92, 12)),
	key(0.45, rgb(255, 136, 26)),
	key(0.65, rgb(255, 200, 98)),
	key(0.82, rgb(255, 236, 184)),
	key(1, rgb(255, 250, 240)),
}
--- By time. In the light, in the shade, and of the dirt in the stem and on the ground.
local LIT: Keys = {
	key(1.5, rgb(112, 76, 60)),
	key(3, rgb(104, 80, 68)),
	key(5, rgb(122, 98, 85)),
	key(8, rgb(166, 146, 133)),
	key(14, rgb(222, 212, 203)),
	key(24, rgb(240, 236, 232)),
}
local SHADE: Keys = {
	key(1.5, rgb(40, 28, 25)),
	key(3, rgb(42, 32, 29)),
	key(5, rgb(54, 44, 40)),
	key(8, rgb(72, 62, 58)),
	key(14, rgb(98, 91, 88)),
	key(24, rgb(124, 120, 119)),
}
local DUST: Keys = {
	key(0.6, rgb(190, 170, 140)),
	key(1.5, rgb(168, 146, 118)),
	key(3, rgb(148, 126, 102)),
	key(5, rgb(134, 116, 97)),
	key(8, rgb(130, 114, 98)),
	key(14, rgb(132, 119, 106)),
	key(24, rgb(140, 131, 122)),
}
--- Heat of the hottest gas by time.
local HEAT: Keys = {
	key(0.15, Color3.new(1, 0, 0)),
	key(0.5, Color3.new(0.84, 0, 0)),
	key(1.5, Color3.new(0.62, 0, 0)),
	key(3, Color3.new(0.45, 0, 0)),
	key(5, Color3.new(0.3, 0, 0)),
	key(8, Color3.new(0.2, 0, 0)),
	key(15, Color3.new(0, 0, 0)),
}

function Look.fire(heat: number): Color3
	return mix(FIRE, heat)
end
function Look.lit(t: number): Color3
	return mix(LIT, t)
end
function Look.shade(t: number): Color3
	return mix(SHADE, t)
end
function Look.dust(t: number): Color3
	return mix(DUST, t)
end
function Look.heat(t: number): number
	return mix(HEAT, t).R
end

--- Makes a colour brighter or darker.
function Look.scale(color: Color3, by: number): Color3
	return Color3.new(math.min(color.R * by, 1), math.min(color.G * by, 1), math.min(color.B * by, 1))
end

--- A colour that stays, or changes to another one.
function Look.blend(from: Color3, to: Color3?): ColorSequence
	return ColorSequence.new(from, to or from)
end

local point = NumberSequenceKeypoint.new

--- Setting a property of an emitter is what costs, so values are rounded and their sequences kept.
local sizes: { [number]: NumberSequence } = {}
local SIZE_STEP = math.log(1.03)

--- A puff that swells from two thirds of its size to a bit more than its size.
function Look.size(studs: number): (NumberSequence, number)
	local step = math.round(math.log(math.max(studs, 0.05)) / SIZE_STEP)
	local found = sizes[step]
	if not found then
		local size = math.exp(step * SIZE_STEP)
		found = NumberSequence.new({
			point(0, size * 0.62, size * 0.1),
			point(0.4, size * 0.92, size * 0.14),
			point(1, size * 1.12, size * 0.16),
		})
		sizes[step] = found
	end
	return found, step
end

local fades: { [number]: NumberSequence } = {}
local FADE_STEPS = 24

--- A puff that comes and goes gently, at most this opaque.
function Look.fade(opacity: number): (NumberSequence, number)
	local step = math.round(math.clamp(opacity, 0, 1) * FADE_STEPS)
	local found = fades[step]
	if not found then
		local clear = 1 - step / FADE_STEPS
		found = NumberSequence.new({
			point(0, 1),
			point(0.14, clear),
			point(0.78, clear),
			point(1, 1),
		})
		fades[step] = found
	end
	return found, step
end

--- Transparency of a ball that gives way to a camera close to it, from its distance and diameter.
function Look.aside(distance: number, size: number): number
	local clear = math.clamp((1.6 * size - distance) / (0.7 * size), 0, 1)
	-- In steps, since every change costs something.
	return math.round(clear * 20) / 20
end

return Look
