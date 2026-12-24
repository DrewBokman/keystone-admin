--!strict
--[[
	How much of the tornado a device draws. What hurts phones is how much of the screen is painted over and over, so
	each tier has a budget of how many whole screens the particles may cover, which Budget.luau keeps to. The funnel
	is made of beams and not in it.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Whole screens of particles.
	Fill: number,
	--- Arcs around the funnel: at how many heights, in how many layers, and one in how many is moved per frame.
	Levels: number,
	Layers: number,
	Turns: number,
	--- Within the funnel, where they cover the most: one in how many of the first layer is there, if there are two.
	Within: number,
	--- Beams along its axis, with a soft edge around them or without, and how many wind around a slim one.
	Body: number,
	Halo: boolean,
	Strands: number,
	--- The small funnels of a strength that has some: how many, and the same of them.
	Inner: number,
	InnerBody: number,
	--- Shares of the particles in the cloud and in the dust, and of what flies in it.
	Cloud: number,
	Dust: number,
	Debris: number,
	--- Clouds of dust per second that pass a camera in the middle of it.
	Room: number,
	--- Sheets of dark cloud over everything.
	Sheets: number,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Fill = 2.5,
		Levels = 9,
		Layers = 1,
		Turns = 2,
		Within = 1,
		Body = 6,
		Halo = false,
		Strands = 2,
		Inner = 3,
		InnerBody = 4,
		Cloud = 0.45,
		Dust = 0.45,
		Debris = 0.25,
		Room = 2,
		Sheets = 1,
	},
	medium = {
		Name = "medium",
		Fill = 4.5,
		Levels = 12,
		Layers = 2,
		Turns = 1,
		Within = 2,
		Body = 7,
		Halo = true,
		Strands = 2,
		Inner = 4,
		InnerBody = 5,
		Cloud = 0.7,
		Dust = 0.7,
		Debris = 0.5,
		Room = 3,
		Sheets = 1,
	},
	high = {
		Name = "high",
		Fill = 8,
		Levels = 15,
		Layers = 2,
		Turns = 1,
		Within = 1,
		Body = 8,
		Halo = true,
		Strands = 3,
		Inner = 4,
		InnerBody = 5,
		Cloud = 1,
		Dust = 1,
		Debris = 1,
		Room = 5,
		Sheets = 2,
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
