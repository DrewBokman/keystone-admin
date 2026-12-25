--!strict
--- What all parts of a meteor shower know about the one that is playing.

local Client = script.Parent.Parent.Parent
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

export type Stage = {
	Strength: number,
	Kind: Timeline.Kind,
	Seed: number,
	Rocks: { Timeline.Rock },
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen, anchored and without rotation, at the middle. Everything else is in it.
	Base: BasePart,
	Origin: Vector3,
	--- Server time at which it began.
	At: number,
	--- Studs per second.
	Wind: Vector3,
	--- 0 to 1: how much it is night. It follows the time of day.
	Night: number,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- The same for everything besides the giant, which is less while its cloud stands there.
	Room: number,
	--- Goes from 1 to 0 when somebody has stopped it.
	Left: number,
	--- 0 to 1: how much a giant lights everything on its way and right after it.
	Glare: number,
}

return {}
