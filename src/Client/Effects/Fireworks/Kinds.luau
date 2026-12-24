--!strict
--[[
	What every kind of shell does: how its stars are laid out, how the air holds them back, how they burn and what
	flies along with them.

	The stars of all kinds move alike. Air slows them down (Air is how fast), so a shell opens quickly and then
	nearly stands still, while its stars fall at Fall / Air studs per second in the end.
]]

local Look = require(script.Parent.Look)
local Show = require(script.Parent.Parent.Parent.Parent.Shared.FireworksShow)

--- Particles that burst together with the stars. Speeds are parts of that of the stars, so 1 flies with them.
export type Layer = {
	--- Drawn as: more stars, stars whose whole tail is one particle, loose sparks, or stars that pop with a crackle.
	--- Streaks only stand in for stars that a device doesn't draw.
	Kind: "stars" | "streaks" | "sparks" | "pops",
	Count: number,
	Slowest: number,
	Fastest: number,
	--- Which colour of the palette. Pops have their own.
	Color: "Star" | "Heart" | "Later",
	--- Shortest and longest life in seconds, and size in studs.
	Shortest: number,
	Longest: number,
	Size: number,
}

--- What some stars lose on their way: sparks that stay behind where they are and slowly fall.
export type Shedding = {
	--- How many of the stars, and for each of them, sparks per second.
	Stars: number,
	Rate: number,
	Seconds: number,
	Size: number,
	Color: "Star" | "Heart" | "Later",
}

export type Stage = { At: number, Color: "Star" | "Later" | "Heart", Tail: Look.Tail }

export type Kind = {
	--- Stars with a tail, and the fewest that it needs. None if particles can stand in for all of them.
	Stars: number,
	Fewest: number,
	--- How they are laid out: a ball, a ring, a few arms of ARM stars each, or a fan from the ground.
	Pattern: "ball" | "ring" | "arms" | "fan",
	Air: number,
	Fall: number,
	--- Seconds that a star burns, and by which part of it they differ.
	Burn: number,
	Spread: number,
	--- Seconds for which its tail glows, and how wide it is compared to others.
	Tail: number,
	Width: number,
	--- What it looks like from which part of its burning on.
	Stages: { Stage },
	Layers: { Layer },
	Sheds: Shedding?,
	--- When every star breaks into four, in seconds.
	Splits: number?,
	--- Whether it leaves a thick glowing trunk behind on its way up.
	Trunk: boolean?,
	--- Size of the short flash of the burst itself, as a part of the shell's.
	Flash: number,
	--- How bright it lights up everything, 0 to 1.
	Light: number,
	Smoke: number,
}

local Kinds: { [Show.Kind]: Kind } = {
	-- A round ball of coloured stars without tails, which change their colour
	peony = {
		Stars = 84,
		Fewest = 0,
		Pattern = "ball",
		Air = 2.3,
		Fall = 8,
		Burn = 2.1,
		Spread = 0.07,
		Tail = 0.3,
		Width = 1.7,
		Stages = {
			{ At = 0, Color = "Star", Tail = "star" },
			{ At = 0.45, Color = "Later", Tail = "star" },
		},
		Layers = {
			{
				Kind = "stars",
				Count = 100,
				Slowest = 0.94,
				Fastest = 1.05,
				Color = "Star",
				Shortest = 1.7,
				Longest = 2.3,
				Size = 5.4,
			},
			{
				Kind = "stars",
				Count = 34,
				Slowest = 0.4,
				Fastest = 0.48,
				Color = "Heart",
				Shortest = 1.5,
				Longest = 1.9,
				Size = 3.6,
			},
		},
		Flash = 0.4,
		Light = 1,
		Smoke = 1,
	},
	-- The same with long tails that show the way they came
	chrysanthemum = {
		Stars = 120,
		Fewest = 0,
		Pattern = "ball",
		Air = 1.75,
		Fall = 9,
		Burn = 2.4,
		Spread = 0.1,
		Tail = 0.95,
		Width = 1.05,
		Stages = {
			{ At = 0, Color = "Star", Tail = "star" },
			{ At = 0.5, Color = "Later", Tail = "star" },
		},
		Layers = {
			{
				Kind = "streaks",
				Count = 110,
				Slowest = 0.9,
				Fastest = 1.04,
				Color = "Star",
				Shortest = 1.5,
				Longest = 2.4,
				Size = 6,
			},
		},
		Flash = 0.4,
		Light = 1,
		Smoke = 1.1,
	},
	-- Charcoal that burns long and hangs down to the ground
	willow = {
		Stars = 100,
		Fewest = 0,
		Pattern = "ball",
		Air = 1.05,
		Fall = 13,
		Burn = 5,
		Spread = 0.16,
		Tail = 2.9,
		Width = 1.5,
		Stages = { { At = 0, Color = "Star", Tail = "charcoal" } },
		Layers = {
			{
				Kind = "streaks",
				Count = 80,
				Slowest = 0.8,
				Fastest = 1.02,
				Color = "Star",
				Shortest = 2.6,
				Longest = 4.8,
				Size = 6.5,
			},
		},
		Flash = 0.3,
		Light = 0.7,
		Smoke = 0.8,
	},
	-- A dense golden crown that glitters at its ends
	brocade = {
		Stars = 120,
		Fewest = 0,
		Pattern = "ball",
		Air = 1.4,
		Fall = 9,
		Burn = 3.7,
		Spread = 0.14,
		Tail = 1.6,
		Width = 1.7,
		Stages = { { At = 0, Color = "Star", Tail = "charcoal" } },
		Layers = {
			{
				Kind = "streaks",
				Count = 100,
				Slowest = 0.88,
				Fastest = 1.02,
				Color = "Star",
				Shortest = 2.2,
				Longest = 3.8,
				Size = 6.5,
			},
			{
				Kind = "pops",
				Count = 130,
				Slowest = 0.8,
				Fastest = 1.02,
				Color = "Star",
				Shortest = 2,
				Longest = 4.6,
				Size = 3.4,
			},
		},
		Flash = 0.4,
		Light = 0.9,
		Smoke = 1,
	},
	-- A few thick arms that bend down like leaves, on a trunk
	palm = {
		Stars = 55,
		Fewest = 15,
		Pattern = "arms",
		Air = 1.3,
		Fall = 14,
		Burn = 3,
		Spread = 0.12,
		Tail = 1.7,
		Width = 1.8,
		Stages = { { At = 0, Color = "Star", Tail = "charcoal" } },
		Layers = {},
		Sheds = { Stars = 10, Rate = 12, Seconds = 1.3, Size = 1.8, Color = "Heart" },
		Trunk = true,
		Flash = 0.35,
		Light = 0.8,
		Smoke = 0.9,
	},
	-- One circle, tilted, with a small ball in the middle
	ring = {
		Stars = 48,
		Fewest = 18,
		Pattern = "ring",
		Air = 2.2,
		Fall = 7,
		Burn = 2.2,
		Spread = 0.08,
		Tail = 0.4,
		Width = 1.7,
		Stages = { { At = 0, Color = "Star", Tail = "star" } },
		Layers = {
			{
				Kind = "stars",
				Count = 50,
				Slowest = 0.3,
				Fastest = 0.42,
				Color = "Heart",
				Shortest = 1.5,
				Longest = 2.1,
				Size = 3.6,
			},
		},
		Flash = 0.35,
		Light = 0.7,
		Smoke = 0.7,
	},
	-- Comets that each break into a cross
	crossette = {
		Stars = 18,
		Fewest = 6,
		Pattern = "ball",
		Air = 1.5,
		Fall = 9,
		Burn = 2.3,
		Spread = 0.08,
		Tail = 0.75,
		Width = 1.9,
		Stages = { { At = 0, Color = "Star", Tail = "star" } },
		Layers = {},
		Sheds = { Stars = 8, Rate = 12, Seconds = 0.9, Size = 1.6, Color = "Heart" },
		Splits = 0.95,
		Flash = 0.3,
		Light = 0.7,
		Smoke = 0.8,
	},
	-- Golden stars that end in hundreds of small pops
	crackle = {
		Stars = 60,
		Fewest = 0,
		Pattern = "ball",
		Air = 2,
		Fall = 9,
		Burn = 1.4,
		Spread = 0.15,
		Tail = 0.7,
		Width = 1.3,
		Stages = { { At = 0, Color = "Star", Tail = "charcoal" } },
		Layers = {
			{
				Kind = "streaks",
				Count = 60,
				Slowest = 0.9,
				Fastest = 1.04,
				Color = "Star",
				Shortest = 0.9,
				Longest = 1.5,
				Size = 5,
			},
			{
				Kind = "pops",
				Count = 320,
				Slowest = 0.66,
				Fastest = 1.1,
				Color = "Star",
				Shortest = 1.9,
				Longest = 3.1,
				Size = 4.2,
			},
		},
		Flash = 0.35,
		Light = 0.7,
		Smoke = 0.9,
	},
	-- Thin tails out of which sparks keep hanging behind, going out one after the other
	glitter = {
		Stars = 56,
		Fewest = 0,
		Pattern = "ball",
		Air = 1.7,
		Fall = 8,
		Burn = 2.6,
		Spread = 0.12,
		Tail = 1.1,
		Width = 1.1,
		Stages = { { At = 0, Color = "Star", Tail = "glitter" } },
		Layers = {
			{
				Kind = "streaks",
				Count = 60,
				Slowest = 0.9,
				Fastest = 1.04,
				Color = "Star",
				Shortest = 1.6,
				Longest = 2.6,
				Size = 4.5,
			},
		},
		Sheds = { Stars = 24, Rate = 13, Seconds = 1.7, Size = 2.4, Color = "Heart" },
		Flash = 0.35,
		Light = 0.7,
		Smoke = 0.8,
	},
	-- One large star from the ground
	comet = {
		Stars = 0,
		Fewest = 0,
		Pattern = "arms",
		Air = 1.1,
		Fall = 0,
		Burn = 1.9,
		Spread = 0,
		Tail = 1.2,
		Width = 2,
		Stages = {},
		Layers = {},
		Flash = 0,
		Light = 0.25,
		Smoke = 0.3,
	},
	-- Stars that are thrown up out of the ground
	mine = {
		Stars = 52,
		Fewest = 0,
		Pattern = "fan",
		Air = 1.3,
		Fall = 14,
		Burn = 2.1,
		Spread = 0.25,
		Tail = 0.7,
		Width = 1.5,
		Stages = { { At = 0, Color = "Star", Tail = "star" } },
		Layers = {
			{
				Kind = "streaks",
				Count = 50,
				Slowest = 0.6,
				Fastest = 1.02,
				Color = "Star",
				Shortest = 1.2,
				Longest = 2.1,
				Size = 5,
			},
			{
				Kind = "sparks",
				Count = 60,
				Slowest = 0.15,
				Fastest = 0.9,
				Color = "Heart",
				Shortest = 0.6,
				Longest = 1.6,
				Size = 1.6,
			},
		},
		Flash = 0.12,
		Light = 0.5,
		Smoke = 0.5,
	},
	-- A white flash, a boom and a few sparks
	salute = {
		Stars = 0,
		Fewest = 0,
		Pattern = "ball",
		Air = 3.4,
		Fall = 8,
		Burn = 0.8,
		Spread = 0,
		Tail = 0.2,
		Width = 1,
		Stages = {},
		Layers = {
			{
				Kind = "streaks",
				Count = 60,
				Slowest = 0.3,
				Fastest = 0.9,
				Color = "Star",
				Shortest = 0.4,
				Longest = 0.9,
				Size = 3,
			},
		},
		Flash = 0.55,
		Light = 0.25,
		Smoke = 0.9,
	},
}

return Kinds
