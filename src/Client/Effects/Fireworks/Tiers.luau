--!strict
--[[
	How much of the fireworks a device draws. Stars with a tail cost script time and the device's memory for their
	trails, particles cost little each. Plan shares both among the shells that are in the sky at the same time.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)

export type Tier = {
	Name: string,
	--- Stars with a trail, and particles, that are alive at once.
	Stars: number,
	Particles: number,
	--- Which part of the stars and particles of its kind a shell gets here when there is room for all.
	Full: number,
	--- Clouds of smoke that hang in the sky at once, particles in each, and seconds until they are gone.
	Clouds: number,
	Smoke: number,
	SmokeSeconds: number,
	--- Lights on the ground and on people.
	Lights: number,
	--- Glows in the sky at once. Each covers a good part of the screen.
	Halos: number,
	--- Whether bright things shine over their edges.
	Bloom: boolean,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Stars = 150,
		Particles = 640,
		Full = 0.42,
		Clouds = 2,
		Smoke = 2,
		SmokeSeconds = 5,
		Lights = 1,
		Halos = 0,
		Bloom = false,
	},
	medium = {
		Name = "medium",
		Stars = 340,
		Particles = 1100,
		Full = 0.75,
		Clouds = 7,
		Smoke = 3,
		SmokeSeconds = 5.5,
		Lights = 1,
		Halos = 2,
		Bloom = true,
	},
	high = {
		Name = "high",
		Stars = 700,
		Particles = 1800,
		Full = 1,
		Clouds = 14,
		Smoke = 5,
		SmokeSeconds = 8.5,
		Lights = 2,
		Halos = 5,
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
