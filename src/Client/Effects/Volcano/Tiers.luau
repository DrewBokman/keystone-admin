--!strict
--- How much of a volcano a device draws. Its shape, its streams and every bomb are the same on all of them.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Triangles of the mountain, each of two parts, and rocks on it.
	Sectors: number,
	Rings: number,
	Rocks: number,
	--- Loose stones around the foot.
	Rubble: number,
	Shadows: boolean,
	--- Pieces of a stream, rocks beside each, crust that floats on it, and soft light on every so many pieces.
	Cells: number,
	Banks: number,
	Crust: number,
	Gleam: number,
	--- Puffs of the column, of the first blast, and of the dust around the foot.
	Column: number,
	Jets: number,
	Dust: number,
	--- Particles per second of a fountain, and ones near the camera.
	Fountain: number,
	Flakes: number,
	--- Particles of a bomb that lands, and whether bombs smoke.
	Splash: number,
	IsSmoky: boolean,
	Lamps: number,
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
		Sectors = 14,
		Rings = 4,
		Rocks = 8,
		Rubble = 26,
		Shadows = false,
		Cells = 9,
		Banks = 0,
		Crust = 6,
		Gleam = 3,
		Column = 34,
		Jets = 5,
		Dust = 14,
		Fountain = 45,
		Flakes = 10,
		Splash = 6,
		IsSmoky = false,
		Lamps = 2,
		Alive = 2,
		Fill = 2.5,
		Share = 6,
		Turns = 2,
		Bloom = false,
	},
	medium = {
		Name = "medium",
		Sectors = 19,
		Rings = 5,
		Rocks = 64,
		Rubble = 90,
		Shadows = true,
		Cells = 13,
		Banks = 1,
		Crust = 10,
		Gleam = 2,
		Column = 62,
		Jets = 9,
		Dust = 26,
		Fountain = 95,
		Flakes = 26,
		Splash = 11,
		IsSmoky = true,
		Lamps = 4,
		Alive = 2,
		Fill = 4.5,
		Share = 6,
		Turns = 2,
		Bloom = true,
	},
	high = {
		Name = "high",
		Sectors = 25,
		Rings = 6,
		Rocks = 130,
		Rubble = 190,
		Shadows = true,
		Cells = 17,
		Banks = 2,
		Crust = 18,
		Gleam = 1,
		Column = 96,
		Jets = 13,
		Dust = 40,
		Fountain = 170,
		Flakes = 46,
		Splash = 18,
		IsSmoky = true,
		Lamps = 7,
		Alive = 3,
		Fill = 7,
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
