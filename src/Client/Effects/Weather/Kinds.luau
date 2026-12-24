--!strict
--[[
	What rain, snow and a storm are made of. Everything is a texture that is part of Roblox.

	Drops and flakes appear in the air all around the camera instead of only at the top, so there are as
	many of them after turning around, and none is wasted on the way down.
]]

--- Properties of an emitter, besides Rate.
export type Look = { [string]: any }

export type Kind = {
	--- Around the camera. Rate is per second and cell, see init.luau.
	Near: { { Rate: number, Look: Look } },
	--- Larger and fainter, some way off, which makes it look deep. Rate is for all of it.
	Far: { Rate: number, Look: Look },
	--- On the ground, per cell.
	Ground: { { Rate: number, Look: Look } },
	--- How far wind tilts the way down, in degrees.
	Wind: number,
	--- What is added to the picture while it lasts.
	Brightness: number,
	Saturation: number,
	Tint: Color3,
	--- The clouds: their colour, and how much of the sky shows through where they are thickest.
	Cloud: Color3,
	CloudTransparency: number,
	--- Lightning far away: how much brighter it gets, slowly, and the seconds between.
	Glow: number?,
	GlowPause: NumberRange?,
}

local rgb = Color3.fromRGB

local DOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local STAR = "rbxasset://textures/particles/sparkles_main.dds"
local RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds"

--- Neither pops up nor vanishes at once.
local function fading(transparency: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, transparency),
		NumberSequenceKeypoint.new(0.8, transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
end

--- A streak. A grey between light and dark shows in front of both. With VelocityParallel it takes a negative
--- Squash to stretch something along its way, and a positive one lays it across.
local function drops(
	size: number,
	stretch: number,
	speed: number,
	seconds: number,
	transparency: number
): Look
	return {
		Texture = DOT,
		Color = ColorSequence.new(rgb(178, 192, 212)),
		Transparency = fading(transparency),
		Size = NumberSequence.new(size),
		Squash = NumberSequence.new(-stretch),
		Speed = NumberRange.new(speed * 0.9, speed * 1.1),
		Lifetime = NumberRange.new(seconds),
		SpreadAngle = Vector2.new(1.5, 1.5),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		LightInfluence = 0.75,
	}
end

--- Sizes differ from one flake to the next by most of the given size.
local function flakes(texture: string, size: number, color: Color3, seconds: number): Look
	return {
		Texture = texture,
		Color = ColorSequence.new(color),
		Transparency = fading(0),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, size, size * 0.4),
			NumberSequenceKeypoint.new(1, size, size * 0.4),
		}),
		Speed = NumberRange.new(4, 7),
		Lifetime = NumberRange.new(seconds * 0.8, seconds),
		SpreadAngle = Vector2.new(35, 35),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-50, 50),
		LightInfluence = 0.7,
	}
end

--- Rings that spread where drops land.
local function rings(size: number): Look
	return {
		Texture = RING,
		Color = ColorSequence.new(rgb(215, 225, 240)),
		Transparency = NumberSequence.new(0.1, 1),
		Size = NumberSequence.new(size * 0.2, size),
		Speed = NumberRange.new(0.01),
		Lifetime = NumberRange.new(0.3, 0.45),
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		LightInfluence = 0.8,
	}
end

--- Droplets that jump up where drops land.
local function splashes(speed: number): Look
	return {
		Texture = DOT,
		Color = ColorSequence.new(rgb(205, 216, 232)),
		Transparency = NumberSequence.new(0.2, 0.7),
		Size = NumberSequence.new(0.3),
		Squash = NumberSequence.new(0.8, 0),
		Speed = NumberRange.new(speed * 0.6, speed),
		Acceleration = Vector3.new(0, -45, 0),
		Lifetime = NumberRange.new(0.2, 0.3),
		SpreadAngle = Vector2.new(35, 35),
		LightInfluence = 0.8,
	}
end

local Rain: Kind = {
	Near = { { Rate = 230, Look = drops(0.95, 2.2, 65, 0.2, 0.2) } },
	Far = { Rate = 400, Look = drops(3, 1.9, 60, 0.45, 0.5) },
	Ground = {
		{ Rate = 30, Look = rings(1.1) },
		{ Rate = 34, Look = splashes(7) },
	},
	Wind = 5,
	Brightness = -0.04,
	Saturation = -0.22,
	Tint = rgb(232, 238, 246),
	Cloud = rgb(118, 125, 136),
	CloudTransparency = 0.25,
}

local Snow: Kind = {
	Near = {
		{ Rate = 20, Look = flakes(DOT, 0.75, rgb(250, 252, 255), 2.4) },
		{ Rate = 6, Look = flakes(STAR, 0.8, rgb(235, 242, 252), 2.4) },
	},
	Far = { Rate = 70, Look = flakes(DOT, 1.5, rgb(226, 234, 246), 3) },
	Ground = {
		{
			Rate = 5,
			-- Flakes that lie for a moment before they melt.
			Look = {
				Texture = DOT,
				Color = ColorSequence.new(rgb(245, 249, 255)),
				Transparency = fading(0.15),
				Size = NumberSequence.new(0.9, 0.4),
				Speed = NumberRange.new(0.01),
				Lifetime = NumberRange.new(2, 3),
				Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
				LightInfluence = 0.9,
			},
		},
	},
	Wind = 12,
	Brightness = 0,
	Saturation = -0.18,
	Tint = rgb(238, 243, 252),
	Cloud = rgb(196, 203, 214),
	CloudTransparency = 0.2,
}

local Storm: Kind = {
	Near = { { Rate = 320, Look = drops(1.1, 2.3, 85, 0.18, 0.15) } },
	Far = { Rate = 400, Look = drops(3.6, 2, 80, 0.45, 0.4) },
	Ground = {
		{ Rate = 45, Look = rings(1.4) },
		{ Rate = 50, Look = splashes(9) },
	},
	Wind = 22,
	Brightness = -0.09,
	Saturation = -0.38,
	Tint = rgb(222, 230, 242),
	Cloud = rgb(54, 59, 68),
	CloudTransparency = 0.08,
	Glow = 0.07,
	GlowPause = NumberRange.new(9, 20),
}

return { Rain = Rain, Snow = Snow, Storm = Storm } :: { [string]: Kind }
