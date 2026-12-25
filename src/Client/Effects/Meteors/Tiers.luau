--!strict
--- How much of a meteor shower a device draws. Every rock that lands can be seen on all of them, since people have to run from it.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Particles per second behind a rock: flames of a giant, each of two kinds of smoke, and sparks.
	Flames: number,
	Smoke: number,
	Embers: number,
	--- Particles of an impact: fire, thrown dirt, the dust that stays, sparks, and places around it that dust runs from.
	Fire: number,
	Dirt: number,
	Dust: number,
	Sparks: number,
	Surge: number,
	--- Pieces of ground that are thrown, all together, and by one impact.
	Chunks: number,
	Thrown: number,
	--- Craters at the same time, and stones around one.
	Craters: number,
	Rim: number,
	--- Lamps for rocks and impacts.
	Lamps: number,
	--- For the giant: lumps of its body, and puffs around the cloud that it throws up.
	Lumps: number,
	Puffs: number,
	--- What Nuke/Puffs needs to know.
	Alive: number,
	Fill: number,
	Share: number,
	Turns: number,
	Bloom: boolean,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Flames = 42,
		Smoke = 11,
		Embers = 0,
		Fire = 4,
		Dirt = 14,
		Dust = 6,
		Sparks = 8,
		Surge = 5,
		Chunks = 16,
		Thrown = 4,
		Craters = 10,
		Rim = 6,
		Lamps = 2,
		Lumps = 9,
		Puffs = 0.55,
		Alive = 2,
		Fill = 2.8,
		Share = 6,
		Turns = 2,
		Bloom = false,
	},
	medium = {
		Name = "medium",
		Flames = 65,
		Smoke = 20,
		Embers = 12,
		Fire = 7,
		Dirt = 30,
		Dust = 10,
		Sparks = 16,
		Surge = 7,
		Chunks = 40,
		Thrown = 7,
		Craters = 18,
		Rim = 9,
		Lamps = 4,
		Lumps = 14,
		Puffs = 0.75,
		Alive = 2,
		Fill = 3.4,
		Share = 6,
		Turns = 2,
		Bloom = true,
	},
	high = {
		Name = "high",
		Flames = 90,
		Smoke = 32,
		Embers = 24,
		Fire = 10,
		Dirt = 48,
		Dust = 16,
		Sparks = 28,
		Surge = 9,
		Chunks = 72,
		Thrown = 11,
		Craters = 30,
		Rim = 13,
		Lamps = 6,
		Lumps = 20,
		Puffs = 1,
		Alive = 2,
		Fill = 6,
		Share = 6,
		Turns = 1,
		Bloom = true,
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
