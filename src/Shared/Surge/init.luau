--!strict
--[[
	Something that rolls over the map as one front and takes along whoever is in its way: a flood, a tsunami or an avalanche.

	Only says what each of them has to be able to tell. FloodTimeline, TsunamiTimeline and AvalancheTimeline make one from what
	the server sent, so the same one is on the server and on every device. What it does to people asks nothing else, so all of
	them share that: Services/Surge/WaterPeople and WaterCopies on the server, and Effects/Surge/Swim on devices.

	Places are told in its own frame: x is how far along its way, z to the right of that, and y over the ground that it was
	started on. Times are seconds since the beginning.
]]

--- How hard the front is at one place, for Shared/Surge/FloodBody.
export type Front = {
	--- Studs of the whole water, which decides what it costs, and studs that the front itself is high.
	Height: number,
	Crest: number?,
	Seed: number,
}

export type Swell = { X: number, Z: number, Beat: number, Tall: number, Shift: number }

export type Surge = {
	--- What the anti-cheat and bots know it by, and what it calls being in it.
	Name: string,
	Doing: string,
	Frame: CFrame,
	Seed: number,
	--- Whether it is snow: people don't swim in it or run out of air, and it stays and buries them.
	IsSnow: boolean,
	--- Seconds before the front at which the air that it pushes gets to somebody, 0 without any.
	Gust: number,
	--- When it sets off, when it begins to go, when it is gone, and when nothing at all is left.
	Warn: number,
	Ebb: number,
	Gone: number,
	Over: number,
	--- Studs along its way at which it began and at which it ends, as numbers of x.
	Begins: number,
	Ends: number,
	--- Studs from its foot to where the water behind it is as it stays.
	Long: number,
	--- Studs to each side of its middle that it is wide, nil for what reaches from one side of the map to the other.
	Wide: number?,
	--- Studs that it is high at most.
	Crest: number,
	--- 0 to 1: how much of it has risen out of the ground where it began.
	Grown: (t: number) -> number,
	--- Where its front is, along its way, and studs per second at which that comes.
	Front: (z: number, t: number) -> number,
	Speed: (t: number) -> number,
	--- Seconds since the front came through a place, below 0 before that and where it never gets to.
	Since: (x: number, z: number, t: number) -> number,
	--- How hard the front is there.
	At: (x: number, z: number) -> Front,
	--- How high the ground is there. Nil for water, which finds its own level whatever is below it.
	Ground: ((x: number, z: number) -> number)?,
	--- Studs over the ground of its start at which it stands there without waves, and the most that ever is.
	Level: (x: number, z: number, since: number, t: number) -> number,
	Mark: (x: number, z: number) -> number,
	--- Studs per second at which it runs there, and at which it takes people along. Below 0 it runs back.
	Current: (x: number, z: number, since: number, t: number) -> number,
	Stream: (x: number, z: number, since: number, t: number) -> number,
	--- How rough it is there, 1 when it is calm.
	Rough: (x: number, z: number, since: number, t: number) -> number,
	--- The waves on it, for FloodTimeline.wave.
	Swells: { Swell },
}

local Surge = {}

--- Studs that the ground it runs over has to be higher than the middle of somebody to be a roof over them.
local ROOF = 4

--- Studs from the middle of somebody up to the ground that snow runs over there, if that is far enough over them to be the roof
--- of something that they are in, and else 0. With something solid in between, see FloodCourse.isCovered, it can't get to them.
--- Water gets in everywhere.
function Surge.over(surge: Surge, place: Vector3): number
	local ground = surge.Ground
	local high = if ground then ground(place.X, place.Z) - place.Y else 0
	return if high > ROOF then high else 0
end

return Surge
