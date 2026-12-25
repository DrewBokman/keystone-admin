--!strict
--- How much of a flood a device draws. The water, the wave and when they are where are the same on all of them.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Strips of water near the camera: studs from one to the next, how many, and how many wider ones on both sides of those.
	Cell: number,
	Near: number,
	Far: number,
	--- Patches of foam, studs across in which they are, small ones near the camera, and lights of the sun per second.
	Foam: number,
	Spread: number,
	Flecks: number,
	Glints: number,
	--- Columns of the wave, falls of foam in front of each, and particles per second of each.
	Lumps: number,
	Falls: number,
	Spray: number,
	--- Parts of the map with foam around them, pieces of wreckage, and patches of mud.
	Walls: number,
	Debris: number,
	Stains: number,
	--- Clouds per second under water, and bands of light.
	Murk: number,
	Shafts: number,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Cell = 9,
		Near = 14,
		Far = 8,
		Foam = 121,
		Spread = 180,
		Flecks = 25,
		Glints = 10,
		Lumps = 11,
		Falls = 3,
		Spray = 9,
		Walls = 5,
		Debris = 6,
		Stains = 24,
		Murk = 4,
		Shafts = 0,
	},
	medium = {
		Name = "medium",
		Cell = 6,
		Near = 26,
		Far = 9,
		Foam = 289,
		Spread = 240,
		Flecks = 100,
		Glints = 30,
		Lumps = 17,
		Falls = 3,
		Spray = 11,
		Walls = 10,
		Debris = 14,
		Stains = 45,
		Murk = 7,
		Shafts = 3,
	},
	high = {
		Name = "high",
		Cell = 4.5,
		Near = 40,
		Far = 10,
		Foam = 441,
		Spread = 290,
		Flecks = 121,
		Glints = 60,
		Lumps = 25,
		Falls = 4,
		Spray = 16,
		Walls = 18,
		Debris = 26,
		Stains = 70,
		Murk = 10,
		Shafts = 6,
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
