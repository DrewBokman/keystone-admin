--!strict
--[[
	The looks of a photo: colors, glow and sun rays, and what each does to a small painted view, so that one can be chosen
	by its looks.

		local filters = Filters.new(scope)
		filters.Set("noir", 0.8)        -- an ID and how much of it, from 0 to 1

	They are effects of their own on the camera, so those of the experience stay as they are. Several of a kind add up.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Scope = require(Client.Core.Scope)

local rgb = Color3.fromRGB

export type Look = {
	Id: string,
	Label: string,
	--- As in ColorCorrectionEffect.
	Brightness: number,
	Contrast: number,
	Saturation: number,
	Tint: Color3,
	--- How strong the glow is, how far it goes, and from which brightness on there is any.
	Glow: number,
	Spread: number,
	From: number,
	--- Sun rays, as in SunRaysEffect.
	Rays: number,
}

export type Filters = {
	Set: (id: string, strength: number) -> (),
	--- Puts them on the camera that is used now. Call it each frame.
	Follow: () -> (),
}

local WHITE = Color3.new(1, 1, 1)

local function look(id: string, label: string, colors: { any }, glow: { number }, rays: number): Look
	return {
		Id = id,
		Label = label,
		Brightness = colors[1],
		Contrast = colors[2],
		Saturation = colors[3],
		Tint = colors[4],
		Glow = glow[1],
		Spread = glow[2],
		From = glow[3],
		Rays = rays,
	}
end

local Filters = {}

--- The first one changes nothing.
Filters.List = {
	look("none", "Natural", { 0, 0, 0, WHITE }, { 0, 24, 2 }, 0),
	look("vivid", "Vivid", { 0.06, 0.14, 0.36, rgb(255, 252, 246) }, { 0.12, 20, 1.6 }, 0.04),
	look("golden", "Golden hour", { 0.1, 0.1, -0.08, rgb(255, 218, 190) }, { 0.35, 32, 1.3 }, 0.16),
	look("warm", "Film", { 0.07, -0.06, -0.14, rgb(255, 240, 220) }, { 0.18, 28, 1.5 }, 0.03),
	look("cool", "Cool", { 0.05, 0.1, -0.14, rgb(214, 232, 255) }, { 0.1, 24, 1.7 }, 0),
	look("teal", "Cinema", { 0.05, 0.22, -0.12, rgb(224, 246, 246) }, { 0.15, 26, 1.5 }, 0.05),
	look("dream", "Dream", { 0.07, -0.14, 0.05, rgb(255, 232, 244) }, { 0.95, 48, 0.9 }, 0.08),
	look("faded", "Faded", { 0.09, -0.24, -0.34, rgb(244, 240, 232) }, { 0.1, 24, 1.6 }, 0),
	look("noir", "Noir", { 0.08, 0.3, -1, WHITE }, { 0.12, 24, 1.5 }, 0.03),
	look("sepia", "Sepia", { 0.11, 0.06, -0.82, rgb(255, 224, 184) }, { 0.12, 24, 1.6 }, 0),
	look("night", "Moonlight", { 0.05, 0, -0.45, rgb(168, 194, 255) }, { 0.4, 36, 1.1 }, 0),
} :: { Look }

function Filters.Find(id: string): Look
	for _, entry in Filters.List do
		if entry.Id == id then
			return entry
		end
	end
	return Filters.List[1]
end

--- What a color becomes with some of a look, about as Roblox works it out.
function Filters.Paint(color: Color3, entry: Look, strength: number): Color3
	local tint = WHITE:Lerp(entry.Tint, strength)
	local r, g, b = color.R * tint.R, color.G * tint.G, color.B * tint.B
	local gray = r * 0.3 + g * 0.59 + b * 0.11
	local saturation = 1 + entry.Saturation * strength
	local contrast = 1 + entry.Contrast * strength
	local function finish(value: number): number
		local colored = gray + (value - gray) * saturation
		return math.clamp(
			(colored - 0.5) * contrast + 0.5 + entry.Brightness * strength + entry.Glow * strength * 0.06,
			0,
			1
		)
	end
	return Color3.new(finish(r), finish(g), finish(b))
end

--- Colors of the small view that shows what a look does: the sky from top to bottom, hills, ground, and somebody in it.
Filters.Scene = {
	Sky = rgb(92, 160, 226),
	Haze = rgb(236, 214, 190),
	Hill = rgb(74, 124, 88),
	Ground = rgb(118, 164, 84),
	Skin = rgb(238, 190, 146),
	Shirt = rgb(214, 74, 62),
	Sun = rgb(255, 238, 190),
}

--- The sky of that view with some of a look, from top to bottom.
function Filters.Sky(entry: Look, strength: number): ColorSequence
	local sky = Filters.Paint(Filters.Scene.Sky, entry, strength)
	local haze = Filters.Paint(Filters.Scene.Haze, entry, strength)
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, sky),
		ColorSequenceKeypoint.new(0.62, haze),
		ColorSequenceKeypoint.new(1, haze),
	})
end

function Filters.new(scope: Scope.Scope): Filters
	local colors = scope:Add(Instance.new("ColorCorrectionEffect")) :: ColorCorrectionEffect
	local glow = scope:Add(Instance.new("BloomEffect")) :: BloomEffect
	local rays = scope:Add(Instance.new("SunRaysEffect")) :: SunRaysEffect
	colors.Name = Disguise.Get("KeystonePhotoColors")
	glow.Name = Disguise.Get("KeystonePhotoGlow")
	rays.Name = Disguise.Get("KeystonePhotoRays")
	local all: { PostEffect } = { colors, glow, rays }
	for _, effect in all do
		effect.Enabled = false
	end
	local function follow()
		local camera = Workspace.CurrentCamera
		for _, effect in all do
			if effect.Parent ~= camera then
				effect.Parent = camera
			end
		end
	end
	follow()
	return {
		Set = function(id, strength)
			local entry = Filters.Find(id)
			colors.Brightness = entry.Brightness * strength
			colors.Contrast = entry.Contrast * strength
			colors.Saturation = entry.Saturation * strength
			colors.TintColor = WHITE:Lerp(entry.Tint, strength)
			glow.Intensity, glow.Size, glow.Threshold = entry.Glow * strength, entry.Spread, entry.From
			rays.Intensity, rays.Spread = entry.Rays * strength, 0.8
			local isOn = id ~= "none" and strength > 0
			colors.Enabled = isOn
			glow.Enabled = isOn and entry.Glow > 0
			rays.Enabled = isOn and entry.Rays > 0
		end,
		Follow = follow,
	}
end

return Filters
