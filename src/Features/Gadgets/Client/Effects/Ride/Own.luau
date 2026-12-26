--!strict
--- What this player's own gadgets do right now, which their device knows exactly. What draws them for everybody asks here first, and
--- has to guess it from how others move.

local Hoverboard = require("@Features/Gadgets/Shared/Hoverboard")

local Own = {
	--- 0 to 1: how much the jets burn. Nil while they aren't worn.
	Burn = nil :: number?,
	--- How long the rope is, how tight, and which way it is being reeled. Nil while nobody hangs on one.
	Rope = nil :: { Length: number, Tight: number, Reel: number }?,
	--- How far the board leans to the side and up, whether it is in the air, and whether it has just jumped, landed or spun. Nil
	--- while they don't ride.
	Ride = nil :: { Lean: number, IsUp: boolean, Did: Hoverboard.Trick? }?,
	--- Ends a flight out of a portal or off a rope, while there is one, for what flies on from there.
	EndFling = nil :: (() -> ())?,
	--- When they last went through a portal, and how fast they came out.
	PassedAt = 0,
	PassedWith = 0,
}

return Own
