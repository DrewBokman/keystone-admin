--!strict
--- What all parts of a black hole know about the one that is there.

local Tiers = require(script.Parent.Tiers)

export type Stage = {
	Seed: number,
	--- Seconds that it stays.
	Seconds: number,
	Scale: number,
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen, anchored and without rotation, on the ground below it. Everything is in it.
	Base: BasePart,
	Origin: Vector3,
	Middle: Vector3,
	--- Unseen, in the middle, and always facing the camera. What is bent around the black is in this one.
	Lens: BasePart,
	--- Server time at which it appeared, and seconds since.
	At: number,
	T: number,
	--- Radius of the black in studs right now, how brightly the disk glows, how hard it pulls, and how far all has turned.
	Radius: number,
	Glow: number,
	Pull: number,
	Turned: number,
	--- How far the disk is tilted towards the camera, in radians, and how far the camera is away, in radii of the black.
	Tilt: number,
	Distance: number,
	--- 0 to 1: how much it is night. It follows the time of day.
	Night: number,
	--- Whether the camera is under a roof.
	IsInside: boolean,
	--- 0 to 1: how much of the picture the flash fills, and how dark it is for whoever is inside.
	Burst: number,
	Dark: number,
	--- 0 to 1: how much of the afterglow is there.
	After: number,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- 0 to 1: falls to nothing when somebody stops it.
	Left: number,
}

return {}
