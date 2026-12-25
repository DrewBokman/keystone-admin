--!strict
--- How much of a black hole a device draws. Its shape and the moments are the same on all of them.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Rings that the disk is made of, and pieces of each, an even number.
	Rings: number,
	Pieces: number,
	--- Ribbons that fill each end of it.
	Rows: number,
	--- Bright places that run around in it.
	Knots: number,
	--- Frames between two times that its shape is worked out anew.
	Turns: number,
	--- Arcs of stars.
	Stars: number,
	--- Streams of dust and gas from the ground, and pieces of each.
	Arms: number,
	ArmPieces: number,
	--- Whether wisps can be seen in them.
	Wisps: boolean,
	--- Things that fly in, and dust that rises.
	Debris: number,
	Dust: number,
	--- People who can be seen stretched at the same time.
	Stretched: number,
	Lamps: number,
	Shadows: boolean,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Rings = 5,
		Pieces = 10,
		Rows = 3,
		Knots = 3,
		Turns = 4,
		Stars = 10,
		Arms = 2,
		ArmPieces = 8,
		Wisps = false,
		Debris = 24,
		Dust = 0.35,
		Stretched = 1,
		Lamps = 1,
		Shadows = false,
	},
	medium = {
		Name = "medium",
		Rings = 7,
		Pieces = 12,
		Rows = 4,
		Knots = 5,
		Turns = 2,
		Stars = 18,
		Arms = 3,
		ArmPieces = 8,
		Wisps = true,
		Debris = 55,
		Dust = 0.65,
		Stretched = 3,
		Lamps = 1,
		Shadows = false,
	},
	high = {
		Name = "high",
		Rings = 9,
		Pieces = 16,
		Rows = 6,
		Knots = 8,
		Turns = 1,
		Stars = 30,
		Arms = 4,
		ArmPieces = 8,
		Wisps = true,
		Debris = 110,
		Dust = 1,
		Stretched = 6,
		Lamps = 2,
		Shadows = true,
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
