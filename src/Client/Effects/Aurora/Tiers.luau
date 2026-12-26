--!strict
--- How much of an aurora a device draws. Its shape is the same on all of them, only with fewer and wider rays.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Curtains: number,
	--- Rays of each.
	Rays: number,
	--- Rays over our heads, for styles that have some.
	Crown: number,
	--- Frames in which every ray moves once.
	Turns: number,
	Stars: number,
}

local Tiers: { [string]: Tier } = {
	low = { Curtains = 2, Rays = 32, Crown = 10, Turns = 3, Stars = 60 },
	medium = { Curtains = 3, Rays = 46, Crown = 16, Turns = 3, Stars = 110 },
	high = { Curtains = 4, Rays = 60, Crown = 28, Turns = 3, Stars = 180 },
}

--- What this device should start with.
local function pick(): Tier
	if Device.LowQuality:get() or Device.Compact:get() then
		return Tiers.low
	end
	return if Device.Input:get() == "mouse" then Tiers.high else Tiers.medium
end

return { All = Tiers, pick = pick }
