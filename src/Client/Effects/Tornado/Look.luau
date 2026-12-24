--!strict
--[[
	Colours, textures and sequences of the tornado. Nothing else in this folder names a colour.

	A funnel is pale where the sun is on it and nearly black against the light, takes the colour of the soil at its
	foot, and that of the cloud at its top.
]]

local Workspace = game:GetService("Workspace")

local Stage = require(script.Parent.Stage)

local Look = {}

local rgb = Color3.fromRGB

--- Textures that are part of every Roblox player: a crisp puff, soft smoke, and a round soft spot.
Look.PUFF = "rbxasset://textures/explosion.png"
Look.SOFT = "rbxasset://textures/particles/smoke_main.dds"
Look.SPOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"

--- Studs above the foot from which ground is looked for, how much of its colour the dust has, and how much of a change
--- is taken over with every look.
local SOIL_ABOVE = 6
local OF_GROUND = 0.5
local SOIL_SHARE = 0.3
--- Steps from black to white.
local SHADES = 120

local LIT = rgb(168, 172, 178)
local SHADE = rgb(66, 70, 78)
local CLOUD = rgb(62, 67, 74)
--- Without haze, clouds would be black against the sky.
local UNHAZED = 1.6
local SHEET = ColorSequence.new(rgb(70, 76, 82))
local UNHAZED_SHEET = ColorSequence.new(rgb(132, 140, 148))
--- Low clouds at night, in the light of what is below them.
local NIGHT_SHEET = ColorSequence.new(rgb(170, 178, 198))

--- Earth, for dust.
Look.DIRT = Color3.fromRGB(120, 102, 82)

--- The picture under a dark sky, a little green as before such storms, and in the middle of the dust.
Look.WHITE = Color3.new(1, 1, 1)
Look.GLOOM = rgb(214, 226, 218)
Look.INSIDE = rgb(196, 178, 158)

--- What flies around. Most of it is small: leaves, tiles, splinters and bits of paper. A few are boards, sheets of
--- metal and branches.
Look.BITS = {
	{ Size = Vector3.new(0.7, 0.08, 0.5), Color = rgb(94, 106, 62), Material = Enum.Material.Grass },
	{ Size = Vector3.new(0.9, 0.2, 0.7), Color = rgb(132, 84, 70), Material = Enum.Material.Slate },
	{ Size = Vector3.new(1.1, 0.12, 0.18), Color = rgb(134, 112, 84), Material = Enum.Material.Wood },
	{
		Size = Vector3.new(0.5, 0.06, 0.7),
		Color = rgb(196, 194, 186),
		Material = Enum.Material.SmoothPlastic,
	},
}
Look.BOARDS = {
	{ Size = Vector3.new(3.4, 0.2, 0.6), Color = rgb(134, 112, 84), Material = Enum.Material.Wood },
	{ Size = Vector3.new(2.2, 0.12, 1.7), Color = rgb(142, 146, 150), Material = Enum.Material.Metal },
	{ Size = Vector3.new(2.6, 0.25, 0.25), Color = rgb(94, 78, 60), Material = Enum.Material.Wood },
}

--- Makes a colour brighter or darker.
function Look.scale(color: Color3, by: number): Color3
	return Color3.new(math.min(color.R * by, 1), math.min(color.G * by, 1), math.min(color.B * by, 1))
end

--- The nearest of those colours that can be told apart, for what is only painted again when its colour has changed.
function Look.rounded(color: Color3): Color3
	return Color3.new(
		math.round(color.R * SHADES) / SHADES,
		math.round(color.G * SHADES) / SHADES,
		math.round(color.B * SHADES) / SHADES
	)
end

local function brightness(color: Color3): number
	return 0.3 * color.R + 0.6 * color.G + 0.1 * color.B
end

--- The colour of the ground below the foot, or nil without any.
local function groundColor(stage: Stage.Stage): Color3?
	local from = stage.Foot + Vector3.new(0, SOIL_ABOVE, 0)
	local hit = Workspace:Raycast(from, Vector3.new(0, -3 * SOIL_ABOVE, 0))
	if not hit then
		return nil
	elseif hit.Instance:IsA("Terrain") then
		return if hit.Material == Enum.Material.Water
			then nil
			else (hit.Instance :: Terrain):GetMaterialColor(hit.Material)
	end
	local model = hit.Instance:FindFirstAncestorOfClass("Model")
	-- People are no ground.
	return if model and model:FindFirstChildOfClass("Humanoid") then nil else (hit.Instance :: BasePart).Color
end

--- Reads what the foot is on, for the colour of the dust.
function Look.readGround(stage: Stage.Stage)
	local ground = groundColor(stage)
	if ground then
		local soil = Look.DIRT:Lerp(ground, OF_GROUND)
		-- What flies is lighter than what lies there.
		local lift = math.max(brightness(Look.DIRT) / math.max(brightness(soil), 0.01), 1)
		soil = Look.scale(soil, lift)
		-- All at once in the beginning, when there is no dust yet, or for someone who comes in the middle.
		local now = if stage.SkyKey == 0 then soil else stage.Soil:Lerp(soil, SOIL_SHARE)
		local change = math.abs(now.R - stage.Soil.R)
			+ math.abs(now.G - stage.Soil.G)
			+ math.abs(now.B - stage.Soil.B)
		if change > 0.012 then
			stage.Soil = now
			stage.SkyKey += 1
		end
	end
end

--- Two tones of a colour, so that not all puffs are alike.
function Look.tones(color: Color3, tone: number, apart: number): ColorSequence
	return ColorSequence.new(Look.scale(color, tone * (1 + apart)), Look.scale(color, tone * (1 - apart)))
end

--- Colour of the clouds.
function Look.cloud(stage: Stage.Stage): Color3
	return if stage.IsHazy then CLOUD else Look.scale(CLOUD, UNHAZED)
end

--- Colour of the sheets of cloud over everything.
function Look.sheet(stage: Stage.Stage): ColorSequence
	if stage.Night > 0.5 then
		return NIGHT_SHEET
	end
	return if stage.IsHazy then SHEET else UNHAZED_SHEET
end

--- Colour of a place on the funnel, from the direction it faces and its height.
function Look.funnel(stage: Stage.Stage, facing: Vector3, v: number, tone: number): Color3
	local kind = stage.Kind
	local light = (stage.Light * Vector3.new(1, 0.35, 1)).Unit
	local bright = 0.5 + 0.5 * facing:Dot(light)
	bright = bright * bright * (3 - 2 * bright) * (1 - 0.6 * stage.Night)
	local color = SHADE:Lerp(LIT, bright)
	-- Up to over the dust, but never so high that a wide one is all brown.
	local dirty = math.min(1.6 * kind.DustHeight / kind.Height, 0.45)
	local dirt = 0.75 * math.clamp(1 - v / dirty, 0, 1)
	color = color:Lerp(Look.scale(stage.Soil, 0.55 + 0.75 * bright), dirt)
	-- At night it is seen as a dark shape against the clouds.
	tone *= 1 - 0.5 * stage.Night
	return Look.scale(color:Lerp(Look.cloud(stage), 0.75 * math.clamp((v - 0.6) / 0.4, 0, 1)), tone)
end

--- Colours along a ribbon, evenly spaced from one end to the other.
function Look.along(colors: { Color3 }): ColorSequence
	local keys: { ColorSequenceKeypoint } = {}
	for index, color in colors do
		keys[index] = ColorSequenceKeypoint.new((index - 1) / (#colors - 1), color)
	end
	return ColorSequence.new(keys)
end

local point = NumberSequenceKeypoint.new

--- A puff that grows from one size to another, a bit different for each.
function Look.size(from: number, to: number, spread: number): NumberSequence
	return NumberSequence.new({ point(0, from, spread), point(1, to, spread) })
end

--- Setting a property of an emitter is what costs, so values are rounded and their sequences kept.
local STEPS = 40
local fades: { [number]: NumberSequence } = {}

--- A puff that comes and goes gently, at most this opaque.
function Look.fade(opacity: number): (NumberSequence, number)
	local step = math.round(math.clamp(opacity, 0, 1) * STEPS)
	local found = fades[step]
	if not found then
		local clear = 1 - step / STEPS
		found = NumberSequence.new({ point(0, 1), point(0.24, clear), point(0.72, clear), point(1, 1) })
		fades[step] = found
	end
	return found, step
end

return Look
