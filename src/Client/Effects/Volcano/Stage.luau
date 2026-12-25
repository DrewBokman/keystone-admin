--!strict
--- What all parts of a volcano know about the one that is there.

local Client = script.Parent.Parent.Parent
local Shape = require(Client.Parent.Shared.VolcanoShape)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

export type Stage = {
	Strength: number,
	Kind: Timeline.Kind,
	Seed: number,
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen, anchored and without rotation, on the ground in the middle. Everything else is in it.
	Base: BasePart,
	--- The same, but it rises and sinks with the mountain. What stands on the mountain is attached to it.
	Mount: BasePart,
	Origin: Vector3,
	--- Server time at which it began.
	At: number,
	--- The mountain as it is drawn.
	Shape: Shape.Shape,
	Streams: { Timeline.Stream },
	Bursts: { Timeline.Burst },
	--- How strongly it erupts at any time.
	PowerAt: (t: number) -> number,
	--- Level and one long: where the ash leans.
	Wind: Vector3,
	--- Colour of the ground around it.
	Soil: Color3,
	--- 0 to 1: how much it is night. It follows the time of day.
	Night: number,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- Studs that the mountain is lower than when it is grown, and how far it is out of the ground, 0 to 1.
	Sunk: number,
	Risen: number,
	--- How strongly it erupts now, 0 to about 1.2.
	Power: number,
	--- 0 to 1: falls to nothing when somebody stops it.
	Left: number,
}

return {}
