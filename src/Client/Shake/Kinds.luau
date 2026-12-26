--!strict
--[[
	Everything that shakes the camera: how each of them feels, and how strong and how far away. This is the place to add
	another one, for an earthquake or a wave for example: a line in Hits for a single blow, a line in Feels for something that
	goes on.
]]

--- How a blow moves the view: it is pushed away from where that came from, swings back and settles.
export type Feel = {
	--- Degrees and studs of the push at a strength of 1.
	Turn: number,
	Shift: number,
	--- Swings per second, and how quickly they die away. Few and slow ones feel heavy, a single quick one sharp.
	Swings: number,
	Calms: number,
	--- Degrees of the trembling on top, and how fast that is.
	Rattle: number,
	Beats: number,
	--- Seconds until the view is exactly where it was.
	Length: number,
}

--- How something that goes on moves the view.
export type Rumble = {
	--- Degrees and beats per second of the slow heaves, and of the trembling on top.
	Heave: number,
	Slow: number,
	Rattle: number,
	Beats: number,
	--- How uneven it is, from 0 to 1, and how many times per second that changes.
	Gusts: number,
	Changes: number,
	--- Studs of the heaves.
	Shift: number,
}

export type Hit = {
	Feel: string,
	--- How strong it is up close, where 1 is all of the feel.
	Strength: number,
	--- Studs from the camera up to which it is that strong, and from which on nobody feels it.
	Full: number,
	Reach: number,
	--- Studs per second at which it comes. It has to arrive with what is heard, not with what is seen.
	Speed: number,
}

--- How fast the sounds of tools and commands travel, the thunder and the shock through the ground. The first and second are
--- those of Client/Sounds and of the shows, so that both arrive together.
local SOUND, THUNDER, GROUND = 1200, 340, 700

local Kinds = {}

Kinds.Feels = {
	--- Thunder: deep, short and dull.
	Thud = {
		Turn = 1.15,
		Shift = 0.12,
		Swings = 2.4,
		Calms = 5.5,
		Rattle = 0.1,
		Beats = 7,
		Length = 0.9,
	},
	--- A rocket or an explosion: sharp, and over at once.
	Kick = {
		Turn = 2.1,
		Shift = 0.16,
		Swings = 4.6,
		Calms = 9,
		Rattle = 0.28,
		Beats = 10,
		Length = 0.6,
	},
	--- Something heavy hits the ground.
	Slam = {
		Turn = 1.7,
		Shift = 0.3,
		Swings = 3,
		Calms = 4.5,
		Rattle = 0.4,
		Beats = 8,
		Length = 1.3,
	},
	--- The shock wave of something huge, after which everything still trembles for a while.
	Blast = {
		Turn = 2.6,
		Shift = 0.36,
		Swings = 1.8,
		Calms = 2.2,
		Rattle = 0.5,
		Beats = 7,
		Length = 3.2,
	},
	--- The jerk of something that somebody holds.
	Recoil = {
		Turn = 0.8,
		Shift = 0.05,
		Swings = 3.4,
		Calms = 12,
		Rattle = 0,
		Beats = 1,
		Length = 0.4,
	},
	--- Something small breaks: hardly more than a tick.
	Crack = {
		Turn = 0.4,
		Shift = 0.03,
		Swings = 6,
		Calms = 14,
		Rattle = 0.12,
		Beats = 11,
		Length = 0.3,
	},
} :: { [string]: Feel }

Kinds.Rumbles = {
	--- The ground rolls slowly: a volcano, an earthquake, something that comes closer.
	Roll = {
		Heave = 1.7,
		Slow = 1.1,
		Rattle = 0.45,
		Beats = 7,
		Gusts = 0.35,
		Changes = 0.4,
		Shift = 0.34,
	},
	--- The first waves of an earthquake: fine and fast, as when a heavy truck goes by.
	Tremble = {
		Heave = 0.12,
		Slow = 2.6,
		Rattle = 0.62,
		Beats = 9.5,
		Gusts = 0.6,
		Changes = 1.6,
		Shift = 0.05,
	},
	--- The later ones: the ground sways far and slowly, as on a boat.
	Sway = {
		Heave = 1.9,
		Slow = 0.62,
		Rattle = 0.38,
		Beats = 5.5,
		Gusts = 0.5,
		Changes = 0.8,
		Shift = 0.4,
	},
	--- A black hole pulls at everything: very slow and deep, with hardly any trembling on top.
	Tide = {
		Heave = 1.1,
		Slow = 0.42,
		Rattle = 0.3,
		Beats = 6.5,
		Gusts = 0.45,
		Changes = 0.5,
		Shift = 0.3,
	},
	--- Wind buffets whoever stands in it, never evenly.
	Buffet = {
		Heave = 1.3,
		Slow = 2.3,
		Rattle = 0.3,
		Beats = 6,
		Gusts = 0.8,
		Changes = 0.9,
		Shift = 0.3,
	},
} :: { [string]: Rumble }

--- Shows whose size can be chosen give their own Full and Reach, see init.
Kinds.Hits = {
	Nuke = { Feel = "Blast", Strength = 1, Full = 300, Reach = 2500, Speed = GROUND },
	Meteor = { Feel = "Slam", Strength = 1, Full = 20, Reach = 250, Speed = GROUND },
	Giant = { Feel = "Blast", Strength = 1, Full = 60, Reach = 900, Speed = GROUND },
	--- Whole mountains break out with the first, and stones land around the others.
	Eruption = { Feel = "Blast", Strength = 0.6, Full = 60, Reach = 900, Speed = GROUND },
	--- A jolt of an earthquake, which works out by itself how much of it gets to somebody.
	Quake = { Feel = "Slam", Strength = 1, Full = 100, Reach = 1600, Speed = GROUND },
	--- The flash of a black hole that falls in.
	Collapse = { Feel = "Blast", Strength = 0.75, Full = 60, Reach = 700, Speed = SOUND },
	LavaBomb = { Feel = "Slam", Strength = 0.35, Full = 8, Reach = 90, Speed = GROUND },
	--- The front of a flood runs into whoever stands there.
	Wave = { Feel = "Blast", Strength = 0.7, Full = 14, Reach = 110, Speed = GROUND },
	Thunder = { Feel = "Thud", Strength = 1, Full = 25, Reach = 500, Speed = THUNDER },
	Explosion = { Feel = "Kick", Strength = 0.9, Full = 8, Reach = 90, Speed = SOUND },
	Rocket = { Feel = "Kick", Strength = 1, Full = 10, Reach = 130, Speed = SOUND },
	RocketShot = { Feel = "Recoil", Strength = 0.8, Full = 8, Reach = 9, Speed = SOUND },
	Throw = { Feel = "Recoil", Strength = 0.45, Full = 8, Reach = 9, Speed = SOUND },
	FreezeShot = { Feel = "Recoil", Strength = 0.25, Full = 8, Reach = 9, Speed = SOUND },
	IceBreaks = { Feel = "Crack", Strength = 1, Full = 6, Reach = 35, Speed = SOUND },
	Firework = { Feel = "Thud", Strength = 0.3, Full = 60, Reach = 240, Speed = SOUND },
	--- Somebody who was thrown hits the ground. Only they feel it.
	Landing = { Feel = "Slam", Strength = 0.9, Full = 14, Reach = 34, Speed = SOUND },
	--- Something big that was thrown hits something.
	Crash = { Feel = "Slam", Strength = 0.7, Full = 10, Reach = 60, Speed = SOUND },
	--- The giant of a boss fight: a step, a blow, a landing, and its voice.
	BossStep = { Feel = "Thud", Strength = 0.5, Full = 25, Reach = 170, Speed = GROUND },
	BossSlam = { Feel = "Slam", Strength = 0.85, Full = 22, Reach = 190, Speed = GROUND },
	BossLands = { Feel = "Blast", Strength = 0.7, Full = 40, Reach = 420, Speed = GROUND },
	BossRoar = { Feel = "Thud", Strength = 0.7, Full = 60, Reach = 420, Speed = SOUND },
} :: { [string]: Hit }

return Kinds
