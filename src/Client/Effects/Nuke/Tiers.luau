--!strict
--[[
	How much of the nuke a device draws. Fill is what hurts phones, not the number of particles, so
	each tier also has a budget of how many whole screens the puffs may cover.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Puffs around the cap, and around the tube of the ring in it.
	Around: number,
	Tube: number,
	--- Every so manieth puff of the cap has thin smoke over it. 0 for none.
	Mist: number,
	--- Smaller puffs on the surface of the cap.
	Billows: number,
	Embers: number,
	Crown: number,
	StemLevels: number,
	StemAround: number,
	--- Beams that run up through the stem.
	Streaks: number,
	Surge: number,
	--- Particles alive in each puff.
	Alive: number,
	Core: number,
	Dome: number,
	Sparks: number,
	Jump: number,
	Scorch: number,
	Lights: number,
	Ash: number,
	--- Large soft particles around a camera that is in the stem.
	Dust: number,
	--- One in this many puffs gets its colours, size and opacity renewed per frame.
	Share: number,
	--- One in this many puffs is moved per frame, once the cloud is slow.
	Turns: number,
	--- Solid lumps inside the cap and the stem.
	Lumps: number,
	StemLumps: number,
	--- People near this player who get dusty.
	Dusty: number,
	--- Whole screens of particles.
	Fill: number,
	Bloom: boolean,
	Air: boolean,
	BombDetail: number,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Around = 9,
		Tube = 4,
		Mist = 0,
		Billows = 14,
		Embers = 4,
		Crown = 3,
		StemLevels = 6,
		StemAround = 3,
		Streaks = 2,
		Surge = 10,
		Alive = 2,
		Core = 4,
		Dome = 10,
		Sparks = 0,
		Jump = 3,
		Scorch = 5,
		Lights = 1,
		Ash = 6,
		Dust = 4,
		Share = 8,
		Turns = 3,
		Lumps = 8,
		StemLumps = 4,
		Dusty = 6,
		Fill = 2.5,
		Bloom = false,
		Air = false,
		BombDetail = 1,
	},
	medium = {
		Name = "medium",
		Around = 11,
		Tube = 5,
		Mist = 3,
		Billows = 48,
		Embers = 7,
		Crown = 5,
		StemLevels = 5,
		StemAround = 4,
		Streaks = 3,
		Surge = 18,
		Alive = 3,
		Core = 6,
		Dome = 26,
		Sparks = 25,
		Jump = 5,
		Scorch = 9,
		Lights = 2,
		Ash = 9,
		Dust = 6,
		Share = 8,
		Turns = 2,
		Lumps = 10,
		StemLumps = 5,
		Dusty = 10,
		Fill = 4.5,
		Bloom = true,
		Air = true,
		BombDetail = 2,
	},
	high = {
		Name = "high",
		Around = 14,
		Tube = 6,
		Mist = 2,
		Billows = 110,
		Embers = 10,
		Crown = 7,
		StemLevels = 8,
		StemAround = 4,
		Streaks = 4,
		Surge = 26,
		Alive = 3,
		Core = 9,
		Dome = 48,
		Sparks = 50,
		Jump = 8,
		Scorch = 13,
		Lights = 3,
		Ash = 14,
		Dust = 8,
		Share = 8,
		Turns = 1,
		Lumps = 12,
		StemLumps = 6,
		Dusty = 16,
		Fill = 8,
		Bloom = true,
		Air = true,
		BombDetail = 3,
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
