--!strict
--- What all parts of the nuke know about the one that is playing.

local Tiers = require(script.Parent.Tiers)

export type Stage = {
	--- Largest radius of the fireball in studs. Everything else follows from it.
	Radius: number,
	Seed: number,
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- An unseen anchored part on the ground at the middle, without rotation.
	Base: BasePart,
	Origin: Vector3,
	--- Level and of length 1: where the cloud leans and drifts.
	Downwind: Vector3,
	--- Towards the sun or the moon, and from 0 to 1 how much it is night. These follow the time of day.
	Light: Vector3,
	Night: number,
	--- Less than 1 once the device turned out to be too slow for its tier.
	Strain: number,
}

return {}
