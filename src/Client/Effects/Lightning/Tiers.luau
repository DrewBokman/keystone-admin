--!strict
--[[
	How much of the lightning a device draws. It is all made of beams: one for each piece of a channel, a softer one
	around it, and patches of lit cloud. The shape of a bolt is the same on every device, some only leave out every
	second bend and the smaller branches.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- All beams together, whatever is drawn.
	Beams: number,
	--- One bend in how many is drawn, of a main channel and of its branches.
	Step: number,
	BranchStep: number,
	Branches: number,
	--- Bends in each piece of the glow around a channel, and of the wide one. None without it.
	Glow: number,
	Halo: number,
	--- Patches of lit cloud.
	Lumps: number,
	--- Particles where it strikes: sparks, and puffs of steam.
	Sparks: number,
	Steam: number,
	--- Which lamps throw shadows, so that they don't shine through walls and roofs: the one where it strikes, and the one
	--- that stands for the light from the sky.
	HitShadows: boolean,
	SkyShadows: boolean,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Beams = 60,
		Step = 1.5,
		BranchStep = 2.4,
		Branches = 4,
		Glow = 3,
		Halo = 0,
		Lumps = 4,
		Sparks = 8,
		Steam = 2,
		HitShadows = false,
		SkyShadows = false,
	},
	medium = {
		Name = "medium",
		Beams = 97,
		Step = 1,
		BranchStep = 1.4,
		Branches = 6,
		Glow = 2,
		Halo = 8,
		Lumps = 7,
		Sparks = 14,
		Steam = 3,
		HitShadows = true,
		SkyShadows = false,
	},
	high = {
		Name = "high",
		Beams = 135,
		Step = 1,
		BranchStep = 1,
		Branches = 9,
		Glow = 2,
		Halo = 6,
		Lumps = 11,
		Sparks = 22,
		Steam = 5,
		HitShadows = true,
		SkyShadows = true,
	},
}

--- What this device should start with.
local function pick(): Tier
	if Device.LowQuality:get() or Device.Compact:get() then
		return Tiers.low
	end
	return if Device.Input:get() == "mouse" then Tiers.high else Tiers.medium
end

return { All = Tiers, pick = pick }
