--!strict
--- What all parts of a flood, or of something else that rolls over the map, know about the one that is there. Places are in its
--- frame, see Shared/Surge.

local Client = script.Parent.Parent.Parent
local Surge = require(Client.Parent.Shared.Surge)
local Tiers = require(script.Parent.Tiers)

--- A piece of the front of the wave, which belongs to a place on the map for now.
export type Column = {
	--- Its middle to the side and how wide it is.
	Z: number,
	Wide: number,
	--- How far the water behind it has to go on so that it ends inside of it.
	Inside: number,
	IsThere: boolean,
}

export type Stage = {
	Surge: Surge.Surge,
	--- Its colors, as in Look.
	Look: { [string]: any },
	Tier: Tiers.Tier,
	--- Whether it can hurt anybody.
	Deadly: boolean,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen and anchored, on the ground in the middle. Everything else is in it.
	Base: BasePart,
	--- Pieces of water that lie on one another. When it is stopped they sink, and only fade at the end, since one would see
	--- all their edges through them.
	Pieces: { BasePart },
	--- From its frame to the world.
	Frame: CFrame,
	--- Seconds since it began.
	T: number,
	--- Where the camera is, seconds since the wave came through there, and how many studs under water it is.
	Eye: Vector3,
	Since: number,
	Under: number,
	--- Studs over the ground of calm water at the camera, how fast it runs there, and how far it has run by now.
	Level: number,
	Current: number,
	Drift: number,
	--- Studs that the wave is high where the camera is.
	Crest: number,
	--- Studs over the ground at which the water right behind the wave is drawn.
	Over: number,
	--- 0 to 1: how much it is night. It follows the time of day.
	Night: number,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- 0 to 1: falls to nothing when somebody stops it.
	Left: number,
	--- Studs over the ground of calm water at a place where the wave came through so many seconds ago.
	LevelOf: (x: number, z: number, since: number) -> number,
	--- Studs per second at which the water runs at a place.
	CurrentAt: (x: number, z: number) -> number,
	--- The same for how fast it takes people along.
	StreamAt: (x: number, z: number) -> number,
	--- Studs over the ground of the water with its waves at a place, how it slopes there, and seconds since the wave came
	--- through. Only the first so many swells count. It is DRY where the wave hasn't been.
	Surface: (x: number, z: number, swells: number) -> (number, number, number, number),
	--- What is drawn, which is that without the small differences to the side: where the wave is at the camera, and studs over
	--- the ground of the water with its waves and without them at a place along the way.
	Front: number,
	Height: (x: number) -> (number, number),
	--- The place to the side, near the camera, around which strips lie.
	Middle: number,
	--- The front near the camera.
	Columns: { Column },
	--- Studs over the ground of the pieces that are there at a place, exactly, how they slope along the way, and seconds since
	--- the wave came through. It is DRY where the wave hasn't been.
	Drawn: (x: number, z: number) -> (number, number, number),
}

return { DRY = -1e5 }
