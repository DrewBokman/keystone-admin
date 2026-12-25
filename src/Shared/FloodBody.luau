--!strict
--[[
	What moving water, or snow that runs like it, does to a body, for the devices, which move their own player, and for the
	server, which decides who gets hurt. Both ask here, so that what somebody feels and what it costs them fit together. Nothing
	here knows of instances.

	The rules are those of real floods, in studs, where a person is five high:

	  What takes the feet away is the depth times the speed, not the depth alone. Knee-deep water that runs is stronger than
	  chest-deep water that stands. Whoever walks with it feels less of it, whoever walks across it more.
	  The front of the wave hits like a car. It is strongest near its foot, and half way up there is only spray.
	  Whoever drifts along isn't hit by what drifts next to them. Whoever holds on is, as fast as the water runs.
	  A breath lasts for a while and comes back slowly, and even more slowly for whoever is hurt.
]]

local FloodTimeline = require(script.Parent.FloodTimeline)
local Surge = require(script.Parent.Surge)

local Body = {
	--- Depth times speed, in square studs per second, from which on water moves whoever stands in it, and from which on
	--- they fall. For people that is about 0.6 and 1.2 square meters per second.
	UNSTEADY = 5.5,
	TOPPLES = 11,
	--- Studs of water below which it only wets the shoes, however fast it is.
	SHOES = 0.35,
	--- It has to reach this far up the legs to knock somebody over.
	KNOCKS = 1,
	--- Studs per second at which the wave takes somebody along at first.
	SWEPT = 42,
	--- What is left of the walking speed for somebody who swims.
	STROKE = 0.85,
	--- Seconds that somebody can stay under water before it hurts.
	AIR = 15,
	--- Part of someone's health that each second without air takes.
	CHOKES = 0.1,
	--- Studs of water over the middle of a body in which the head is under it.
	HEAD = 2.2,
	--- How far up the wave something is before it doesn't take anybody off their feet there, as what Body.reach says.
	SPRAY = 0.35,
}

local smooth = FloodTimeline.smooth
local LEVEL = Vector3.new(1, 0, 1)
--- Parts of the height of the wave between which it gets weaker, and over which there isn't even spray.
local FULL, WEAK, OVER = 0.1, 0.6, 1.15
--- What is left of the height of a jump for whoever is hit in the middle of it.
local LEAPS = 0.35
--- Seconds that somebody is tumbled by a small wave and by a large one, and the height that is large.
local SHORTEST, LONGEST, LARGE = 1.5, 3, 20
--- Part of someone's health that a wave of a usual height takes at its foot, and how much more that is for a higher one.
local HITS, USUAL, STEEPER = 0.34, 12.6, 1.4
--- How much of the height of the water comes as the wave. A higher flood hits harder, also when its wave can't get higher.
local FRONT = 0.7
--- Studs per second at which being thrown against something begins to hurt, how much faster takes all of the health, and the
--- most that one hit takes.
local HARD, DEADLY, MOST = 14, 70, 0.35
--- What drifts in the water is softer than a wall.
local WRECKAGE = 0.8
--- Studs per second of the water that do nothing to somebody who stands, and how much stronger it is for whoever walks across it.
local DRIFT = 2
--- Studs per second up to which it hardly pulls at anybody, since it only drifts when it is high and calm, and from which on it
--- does so with all of its speed.
local CALM, SWIFT = 2.5, 6
--- How much stronger it is at most for whoever walks against it.
local AGAINST = 1.5
local ACROSS = 0.25
--- How much quicker than it is used up a breath comes back, for whoever is unhurt, and what is left of that without health.
local BREATHES, WEAKLY = 4, 0.4

--- What is left of the walking speed in water that is so many studs deep.
function Body.slows(depth: number): number
	local deep = math.max(depth, 0)
	return 1 / (1 + 0.1 * deep + 0.11 * deep * deep)
end

--- How strongly water that is so deep pulls at somebody's legs, in the units of UNSTEADY and TOPPLES. Both speeds are over the
--- ground, in studs per second.
function Body.load(depth: number, stream: Vector3, walks: Vector3): number
	if depth < Body.SHOES then
		return 0
	end
	local speed = (stream * LEVEL).Magnitude
	if speed <= DRIFT then
		return 0
	end
	local way = stream * LEVEL / speed
	-- Whoever walks in standing water is only slow, and a drift that anybody can lean against does nothing. So walking against
	-- it only makes more of what the water has beyond that, or walking alone would take somebody's feet away in calm water.
	local pull = (speed - DRIFT) * smooth(CALM, SWIFT, speed)
	local runs = math.clamp(pull - walks:Dot(way), 0, AGAINST * pull)
	local across = if walks.Magnitude > 0.5 then math.abs(walks.Unit:Cross(way).Y) else 0
	return depth * runs * (1 + ACROSS * across)
end

--- Part of the speed of the water with which somebody who still stands is pushed along.
function Body.push(load: number): number
	return 0.55 * smooth(0.5 * Body.UNSTEADY, Body.TOPPLES, load)
end

--- Where somebody's feet count as being when the wave comes, for whoever may be in the middle of a jump: a jump gets nobody over
--- a wave. The ground is what is right below them, or nil. All of it is over the ground of the flood.
function Body.feet(feet: number, ground: number?): number
	return if ground and feet > ground then ground + LEAPS * (feet - ground) else feet
end

--- How much of the wave hits somebody whose feet are so many studs over the ground, from 1 at its foot to 0. The second result
--- is whether the spray gets there at least.
function Body.reach(flood: Surge.Front, feet: number): (number, boolean)
	local up = math.max(feet, 0) / FloodTimeline.crest(flood)
	return 1 - smooth(FULL, WEAK, up), up < OVER
end

--- Seconds for which the wave tumbles somebody whom it hits that much.
function Body.tumbles(flood: Surge.Front, hit: number): number
	local size = math.min(FloodTimeline.crest(flood) / LARGE, 1)
	return SHORTEST + (LONGEST - SHORTEST) * math.clamp(size * hit, 0, 1)
end

--- Part of someone's health that the wave takes when it hits them that much.
function Body.blow(flood: Surge.Front, hit: number): number
	return HITS * (FRONT * flood.Height / USUAL) ^ STEEPER * hit
end

--- Part of someone's health that it takes to be thrown against a wall at so many studs per second.
function Body.slam(speed: number): number
	return math.clamp((speed - HARD) / DEADLY, 0, MOST)
end

--- The same for wreckage that comes at them with the water.
function Body.struck(speed: number): number
	return WRECKAGE * Body.slam(speed)
end

--- Seconds of air that somebody has left after a moment. Health is the part of it that they have.
function Body.breathe(air: number, isUnder: boolean, dt: number, health: number): number
	if isUnder then
		return math.max(air - dt, 0)
	end
	-- With god mode it is infinity of infinity, which is no number.
	local part = if health == health then math.clamp(health, 0, 1) else 1
	local pace = BREATHES * (WEAKLY + (1 - WEAKLY) * part)
	return math.min(air + pace * dt, Body.AIR)
end

--- What makes one person luckier than another in the same flood, around 1.
function Body.luck(flood: Surge.Front, id: number): number
	return 1
		+ 0.3
			* math.clamp(math.noise(0.37 * (id % 1000) + 0.21, 0.61 * (flood.Seed % 1000) + 0.4), -0.5, 0.5)
end

return Body
