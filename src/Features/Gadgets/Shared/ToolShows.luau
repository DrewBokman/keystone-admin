--!strict
--[[
	What the server tells every device about the gravity gun, the freeze ray and the rocket launcher, and how long each part
	of it takes. The server decides all that matters by these times, and devices draw it by them, so everybody sees the same.

	All times are the server's, from Workspace:GetServerTimeNow().
]]

local ToolShows = {}

---------------------------------------------------------------------- the gravity gun, for Client/Effects/Tether

--- Something that somebody carries. Thing is nil on devices to which that part of the map hasn't come.
--- Mark is there for bodies that were only made for this, and can get to a device later: the number in their attribute Bot.
export type Hold = {
	Id: number,
	Holder: Player,
	Thing: BasePart?,
	Who: Player?,
	Mark: number?,
	At: number,
}
--- One more, or the ID of one that is over and whether it was thrown.
export type TetherNews = { Hold: Hold? } | { Over: number, IsThrown: boolean }

---------------------------------------------------------------------------- the freeze ray, for Client/Effects/Frost

export type Ray = {
	Id: number,
	Holder: Player,
	--- Where it ends, and which way what it hits faces there. Without that it ends in the air.
	Place: Vector3,
	Normal: Vector3?,
	--- Whom it hits, or the copy of somebody, and whether it does nothing to them.
	Who: Player?,
	Copy: Model?,
	--- Whether it hits a copy at all, since some of those have no body. Then Place is where that is.
	IsBody: boolean?,
	IsShielded: boolean,
	At: number,
	--- When the ray has charged again.
	Ready: number,
}
--- Somebody in a block of ice, or the copy of somebody. Neither is there on devices to which that part of the map hasn't
--- come. Mark is that of a Hold.
export type Ice = {
	Id: number,
	Who: Player?,
	Copy: Model?,
	Mark: number?,
	At: number,
	Until: number,
	Seed: number,
}
export type FrostNews = { Ray: Ray? } | { Ice: Ice? } | { Over: number, At: number }

--- Seconds that a ray takes to where it ends, and how long it can be seen.
ToolShows.RAY_HITS, ToolShows.RAY_LASTS = 0.12, 0.55
--- Seconds that ice takes to grow.
ToolShows.ICE_GROWS = 0.35
--- Seconds before it breaks in which it cracks.
ToolShows.ICE_CRACKS = 1.4

----------------------------------------------------------------- the rocket launcher, for Client/Effects/Rockets

export type Rocket = {
	Id: number,
	Holder: Player,
	From: Vector3,
	--- One stud long.
	Way: Vector3,
	At: number,
	Ready: number,
	Seed: number,
	--- Where it goes on after each portal that it flew through.
	Legs: { Leg },
	--- Where and when it goes off, once that is known, which is a moment before it does.
	Burst: Burst?,
}
--- From so many studs of its way on it flies from there, that way.
export type Leg = { Since: number, From: Vector3, Way: Vector3 }
export type Burst = { Place: Vector3, Normal: Vector3?, At: number }
export type RocketNews = { Rocket: Rocket? } | { Id: number, Burst: Burst?, Leg: Leg? }

--- Studs per second.
ToolShows.ROCKET_SPEED = 110
--- Studs around the place in which people are pushed and hurt. What is drawn is about as large.
ToolShows.BLAST_RADIUS = 14
--- Seconds after which nobody has anything left of a rocket that went off.
ToolShows.BLAST_OVER = 4

------------------------------------------------------------------------------- the grapple hook, for Client/Effects/Ropes

--- What a hook does where it ends: it holds whoever shot it, pulls something over, or comes back.
export type HookKind = "holds" | "pulls" | "misses"
export type Hook = {
	Id: number,
	Holder: Player,
	From: Vector3,
	Place: Vector3,
	Normal: Vector3?,
	At: number,
	Lands: number,
	Kind: HookKind,
	--- What it pulls over. Nil on devices to which that part of the map hasn't come, and for bots.
	Thing: BasePart?,
}
--- One more, or the ID of one that somebody let go of.
export type RopeNews = { Hook: Hook? } | { Over: number }

--- Seconds in which a hook comes back to the tool.
ToolShows.HOOK_BACK = 0.5

------------------------------------------------------------------------------- the portal gun, for Client/Effects/Portals

--- One of the two of somebody, see Shared/Portals. It is open from At on, and was shot at Shot from From.
export type Portal = {
	Id: number,
	Holder: Player,
	Which: number,
	Frame: CFrame,
	From: Vector3,
	Shot: number,
	At: number,
}
--- One more, which takes the place of that with the same Holder and Which, the ID of one that is gone, that something went through
--- from one into another, or whether everyone may go through.
export type PortalNews =
	{ Portal: Portal }
	| { Closed: number }
	| { Passed: { From: number, To: number, Who: Player? } }
	| { ForEveryone: boolean }

--- Studs per second at which one flies to its wall.
ToolShows.PORTAL_SPEED = 380

return ToolShows
