--!strict
--- What all parts of the fireworks know about the show that is playing.

local Tiers = require(script.Parent.Tiers)

export type Stage = {
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion: fewer and darker bursts, and nothing that flashes or lights up.
	Reduced: boolean,
	--- An unseen anchored part that holds everything.
	Base: BasePart,
	--- Where the show stands and which way it faces.
	Frame: CFrame,
	--- Studs per second that smoke drifts.
	Wind: Vector3,
	--- Whether the sky is bright. Follows the time of day.
	IsDay: boolean,
	--- Width in studs that a star needs at a place to be seen, on this screen.
	Thickness: (position: Vector3) -> number,
}

return {}
