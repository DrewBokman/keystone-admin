--!strict
--- What all parts of a boss fight know about the one that is on. Only init changes it.

local Client = script.Parent.Parent.Parent
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.BossTimeline)

--- One row about somebody in the fight, see Fighters.Row on the server.
export type Row = { UserId: number, State: string, Health: number, Tries: number, Helped: number }

--- A weak spot: which one, what is left of it from 1 to 0, and the server time from which on it shows.
export type Weak = { Index: number, Left: number, At: number }

export type Stage = {
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Unseen, anchored, without rotation, where the fight began. Everything else is in it.
	Base: BasePart,
	Origin: Vector3,
	--- For rays that look for the ground, which pass through people.
	Rays: RaycastParams,
	Size: number,
	Seed: number,
	--- Server time now, and seconds since the last frame.
	Now: number,
	Delta: number,
	--- What it does, and the last few things that it did, which may still hit.
	Act: Timeline.Act,
	Acts: { Timeline.Act },
	Phase: number,
	Weak: Weak,
	--- Where its beam goes, gently from one place that the server says to the next.
	Spot: Vector3?,
	--- Set by Giant: the ground between its feet, where its parts are from there, whether it is drawn yet, and some places of it.
	Stand: CFrame,
	Places: { [string]: CFrame },
	IsThere: boolean,
	Eyes: Vector3,
	WeakPlace: Vector3,
	Hands: { Vector3 },
	--- 0 to 1: how much it is night.
	Night: number,
	--- What is left of the particles on a device that is too slow, or next to another large show.
	Strain: number,
	--- Studs per second.
	Wind: Vector3,
	--- Whether it is over, and whether they won.
	IsOver: boolean,
}

return {}
