--!strict
--- How much of an earthquake a device draws. The large cracks have the same course on all of them, and everything shakes at
--- the same moments.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- How many places of a crack's course make one piece where it is far from the middle, how many slabs stand up at each side of it, and how many rocks
	--- lie around it.
	Skip: number,
	Slabs: number,
	Rocks: number,
	--- Part of the side cracks and the small ones that are drawn.
	Side: number,
	Shadows: boolean,
	--- Studs around the camera in which slabs jump with every jolt.
	Jumps: number,
	--- Places around the camera from which dust rises, in how many studs, and puffs from each.
	Spots: number,
	Reach: number,
	Puffs: number,
	--- Emitters for dust from the ground, and for what falls from walls and ceilings.
	Clouds: number,
	Curtains: number,
	--- Pieces that break off walls, and stones that hop on the ground.
	Chips: number,
	Pebbles: number,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Skip = 2,
		Slabs = 1,
		Rocks = 0.25,
		Side = 0.2,
		Jumps = 0,
		Shadows = false,
		Spots = 42,
		Reach = 65,
		Puffs = 1,
		Clouds = 20,
		Curtains = 5,
		Chips = 14,
		Pebbles = 18,
	},
	medium = {
		Name = "medium",
		Skip = 1,
		Slabs = 1,
		Rocks = 0.7,
		Side = 0.8,
		Jumps = 80,
		Shadows = true,
		Spots = 64,
		Reach = 85,
		Puffs = 1,
		Clouds = 24,
		Curtains = 10,
		Chips = 32,
		Pebbles = 44,
	},
	high = {
		Name = "high",
		Skip = 1,
		Slabs = 2,
		Rocks = 1.2,
		Side = 1,
		Jumps = 140,
		Shadows = true,
		Spots = 100,
		Reach = 110,
		Puffs = 1.5,
		Clouds = 40,
		Curtains = 16,
		Chips = 60,
		Pebbles = 84,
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
