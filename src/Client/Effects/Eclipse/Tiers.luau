--!strict
--- How much of an eclipse a device draws. It is the same on all of them, only with fewer rays and stars.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	--- Pieces that the edge of the sun and that of the moon are made of.
	Edge: number,
	--- Rays of the corona, and frames between two times that they move.
	Rays: number,
	Turns: number,
	Flames: number,
	Stars: number,
}

local Tiers: { [string]: Tier } = {
	low = { Edge = 14, Rays = 14, Turns = 4, Flames = 3, Stars = 70 },
	medium = { Edge = 18, Rays = 18, Turns = 3, Flames = 5, Stars = 120 },
	high = { Edge = 26, Rays = 24, Turns = 2, Flames = 6, Stars = 190 },
}

--- What this device should start with.
local function pick(): Tier
	if Device.LowQuality:get() or Device.Compact:get() then
		return Tiers.low
	end
	return if Device.Input:get() == "mouse" then Tiers.high else Tiers.medium
end

return { All = Tiers, pick = pick }
