--!strict
--- How much of a boss fight a device draws. Marks on the ground, the spots to hit and the giant are the same on all of them, since
--- everybody has to get away from the same things.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local MeteorTiers = require(Client.Effects.Meteors.Tiers)

export type Tier = {
	Name: string,
	--- Puffs of dust of one step and of one blow, and lumps of earth that fly.
	Step: number,
	Dust: number,
	Clods: number,
	--- Sparks where something is hit, and puffs per second that rise from its body.
	Sparks: number,
	Aura: number,
	--- Pieces of a ring that runs over the ground, and of the edge of a round mark.
	Ring: number,
	Edge: number,
	--- Cracks in the ground where it comes down.
	Tears: number,
	--- Cracks on each limb, and pieces of confetti.
	Cracks: number,
	Confetti: number,
	--- Whether its body throws a shadow, and whether its eyes light what is in front of it.
	Shadow: boolean,
	Lamps: boolean,
	--- For what is taken from the meteor shower: craters, and what lands there.
	Meteors: MeteorTiers.Tier,
}

local Tiers: { [string]: Tier } = {
	low = {
		Name = "low",
		Step = 4,
		Dust = 9,
		Clods = 6,
		Sparks = 5,
		Aura = 2,
		Ring = 26,
		Edge = 20,
		Tears = 5,
		Cracks = 1,
		Confetti = 70,
		Shadow = false,
		Lamps = false,
		Meteors = MeteorTiers.All.low,
	},
	medium = {
		Name = "medium",
		Step = 7,
		Dust = 16,
		Clods = 12,
		Sparks = 9,
		Aura = 4,
		Ring = 36,
		Edge = 28,
		Tears = 7,
		Cracks = 2,
		Confetti = 130,
		Shadow = true,
		Lamps = true,
		Meteors = MeteorTiers.All.medium,
	},
	high = {
		Name = "high",
		Step = 11,
		Dust = 26,
		Clods = 20,
		Sparks = 14,
		Aura = 7,
		Ring = 48,
		Edge = 36,
		Tears = 9,
		Cracks = 3,
		Confetti = 220,
		Shadow = true,
		Lamps = true,
		Meteors = MeteorTiers.All.high,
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
