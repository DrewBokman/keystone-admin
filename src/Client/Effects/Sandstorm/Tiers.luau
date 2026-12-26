--!strict
--- How much of a sandstorm a device draws. What matters for a phone are the large soft things that cover the screen: the
--- shells of dust and the veils that blow past.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	--- How large and far apart the balls are that the wall is made of, as a part of what they are at best, and how many swell
	--- out of it. They hide what is behind them, so they cost a phone little.
	Coarse: number,
	Lobes: number,
	--- Pieces next to each other that give off smoke in front of it, how much, and how large each is. This is what costs.
	Pieces: number,
	Smoke: number,
	Puff: number,
	--- Clouds per second that rush at us right before it is here.
	Rush: number,
	--- Shells of dust around the camera. Each covers the screen once.
	Shells: number,
	--- Gusts that come by like clouds, veils, streaks, grains, and snakes of sand along the ground, per second.
	Gusts: number,
	Veils: number,
	Streaks: number,
	Grains: number,
	Snakes: number,
	Weeds: number,
	--- People who are seen leaning into the wind at the same time.
	Leaning: number,
}

local Tiers: { [string]: Tier } = {
	low = {
		Coarse = 1.25,
		Lobes = 26,
		Pieces = 5,
		Smoke = 2.7,
		Puff = 1.2,
		Rush = 6,
		Shells = 2,
		Gusts = 4,
		Veils = 2,
		Streaks = 8,
		Grains = 60,
		Snakes = 16,
		Weeds = 1,
		Leaning = 3,
	},
	medium = {
		Coarse = 1.15,
		Lobes = 48,
		Pieces = 6,
		Smoke = 3.2,
		Puff = 1.1,
		Rush = 11,
		Shells = 3,
		Gusts = 6,
		Veils = 2,
		Streaks = 16,
		Grains = 110,
		Snakes = 32,
		Weeds = 2,
		Leaning = 5,
	},
	high = {
		Coarse = 1,
		Lobes = 80,
		Pieces = 8,
		Smoke = 5,
		Puff = 1,
		Rush = 17,
		Shells = 3,
		Gusts = 9,
		Veils = 4,
		Streaks = 28,
		Grains = 200,
		Snakes = 60,
		Weeds = 4,
		Leaning = 9,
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
