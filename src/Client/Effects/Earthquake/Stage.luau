--!strict
--- What all parts of an earthquake know about the one that is there.

local Client = script.Parent.Parent.Parent
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

export type Stage = {
	Strength: number,
	Kind: Timeline.Kind,
	Seed: number,
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen, anchored and without rotation, on the ground in the middle. Everything else is in it.
	Base: BasePart,
	Origin: Vector3,
	--- The angle at which the large crack runs through the middle.
	Heading: number,
	--- Server time at which it began.
	At: number,
	Shocks: { Timeline.Shock },
	Jolts: { Timeline.Jolt },
	--- When the ground is still for good, and when the cracks begin to close.
	Still: number,
	Closes: number,
	--- Level: where the dust drifts.
	Wind: Vector3,
	--- 0 to 1: how much it is night. It follows the time of day.
	Night: number,
	--- Whether the camera is under a roof.
	IsInside: boolean,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- 0 to 1: how strongly the ground trembles and rolls where the camera is.
	Tremble: number,
	Roll: number,
	--- 0 to 1: falls to nothing when somebody stops it.
	Left: number,
}

return {}
