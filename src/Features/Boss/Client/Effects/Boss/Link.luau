--!strict
--[[
	What the blaster in the hand of this player, see Client/Effects/BossBlaster, needs from the fight that is drawn: where shots go,
	what helps with aiming, and a way to show them. There is a fight without a blaster, and for a moment also the other way round.
]]

export type Link = {
	--- Whether this player can shoot right now.
	CanShoot: () -> boolean,
	--- Bends a ray to what somebody most likely means: the weak spot or its chest, when the ray passes within some degrees of them.
	Help: (ray: Ray, degrees: number) -> Ray,
	--- Where a ray would end, as far as this device knows.
	Guess: (ray: Ray) -> Vector3,
	--- Draws a shot from somebody's blaster to a place. Kind says what it hits there, or nothing.
	Fire: (player: Player, to: Vector3, kind: string?) -> (),
	--- Shows what a shot of this player has done.
	Score: (at: Vector3, damage: number, kind: string) -> (),
}

local Link = { Current = nil :: Link? }

return Link
