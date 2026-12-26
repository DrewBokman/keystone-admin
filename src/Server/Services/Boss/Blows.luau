--!strict
--[[
	Whom the giant of ;boss hits. The marks of an act say where and when, see Shared/BossTimeline: they are what people see on the
	ground, and nothing else hurts anybody.

	Somebody with a slow connection sees the marks at the right time, but the server learns late where they went. So everybody is judged
	that much later, up to a limit, and in doubt they have got away.
]]

local Server = script.Parent.Parent.Parent
local Copies = require(Server.Services.Copies)
local Fighters = require(script.Parent.Fighters)
local Timeline = require(Server.Parent.Shared.BossTimeline)

--- An act that goes on, with whom each of its marks has hit already.
export type Judged = {
	Act: Timeline.Act,
	Marks: { Mark },
	--- When the last mark is over.
	Ends: number,
}
type Mark = Timeline.Mark & {
	Hit: { [any]: boolean },
	--- Until which moment each one was looked at.
	Seen: { [any]: number },
}

--- By what hits: health of the fight that it costs, and studs per second away and up.
type Blow = { Damage: number, Out: number, Up: number }
local BLOWS: { [string]: Blow } = {
	land = { Damage = 25, Out = 52, Up = 40 },
	leap = { Damage = 34, Out = 52, Up = 38 },
	stomp = { Damage = 34, Out = 44, Up = 36 },
	ring = { Damage = 18, Out = 26, Up = 26 },
	sweep = { Damage = 28, Out = 60, Up = 30 },
	slam = { Damage = 38, Out = 40, Up = 44 },
	rock = { Damage = 24, Out = 34, Up = 30 },
	charge = { Damage = 40, Out = 56, Up = 42 },
}
--- What one tick of the beam and one touch of a small bot cost.
local BEAM, TOUCH = 9, 9
--- By difficulty, how much of the damage that is.
local SHARES = { 0.6, 0.8, 1, 1.2, 1.45 }

--- Seconds of somebody's connection that are made up for at most, on top of what it takes to be sent at all.
local MOST_PING, ALWAYS = 0.25, 0.06
--- Studs over the ground of a mark up to which it hits. A ring only goes along the ground.
local HIGH, RING_HIGH, LOW = 13, 3.4, 12
--- Seconds after somebody was in the air in which a ring still passes below them.
local JUMPED = 0.18
--- Studs less that a mark is for the server than it looks, in favor of whoever is at its edge.
local EDGE = 0.8

local Blows = {}

function Blows.Judge(act: Timeline.Act, size: number): Judged?
	local marks: { Mark } = {}
	local ends = 0
	for _, mark in Timeline.Marks(act, size) do
		local own = mark :: any
		own.Hit, own.Seen = {}, {}
		if own.Shape == "disc" or own.Shape == "sector" then
			own.Radius -= EDGE
		end
		ends = math.max(ends, own.Until)
		table.insert(marks, own)
	end
	return if #marks > 0 then { Act = act, Marks = marks, Ends = act.At + ends + MOST_PING + ALWAYS } else nil
end

--- How much later than the server somebody is.
local function lagOf(player: Player): number
	return ALWAYS + math.min(Fighters.PingOf(player) * 2, MOST_PING)
end

--- Whether a mark reaches somebody that high.
local function isLevel(mark: Mark, fighter: Fighters.Fighter, now: number): boolean
	local above = fighter.Feet.Y - mark.Place.Y
	if mark.Shape == "wave" then
		return above < RING_HIGH and above > -LOW and now - fighter.AirAt > JUMPED
	end
	return above < HIGH and above > -LOW
end

--- Which way a mark throws whoever is at a place.
local function wayOf(mark: Mark, place: Vector3): Vector3
	if mark.Shape == "lane" then
		-- To the side of it, or they would be run over again.
		local look = Timeline.Look(mark.Yaw)
		local right = Vector3.new(-look.Z, 0, look.X)
		local side = if (place - mark.Place):Dot(right) >= 0 then 1 else -1
		return (look * 0.5 + right * side).Unit
	end
	local away = (place - mark.Place) * Vector3.new(1, 0, 1)
	return if away.Magnitude > 0.5 then away.Unit else Timeline.Look(mark.Yaw)
end

--- Hits whoever its marks have reached by now. Difficulty is from 1 to 5.
function Blows.Step(
	judged: Judged,
	all: { [Player]: Fighters.Fighter },
	now: number,
	size: number,
	difficulty: number
)
	local t = now - judged.Act.At
	for _, mark in judged.Marks do
		local blow = BLOWS[mark.Blow]
		for player, fighter in all do
			local parts = fighter.Parts
			if not parts or mark.Hit[player] then
				continue
			end
			local at = t - lagOf(player)
			local before = mark.Seen[player] or at - 0.05
			mark.Seen[player] = at
			local place = parts.Root.Position
			if Timeline.IsHit(mark, place, before, at) and isLevel(mark, fighter, now) then
				mark.Hit[player] = true
				local push = wayOf(mark, place) * blow.Out * math.sqrt(size) + Vector3.new(0, blow.Up, 0)
				Fighters.Hit(fighter, blow.Damage * SHARES[difficulty], push, now)
			end
		end
		-- Clones and bots fly off as well. Nobody aims at them, so they are thrown without a scratch.
		if mark.Blow ~= "ring" and t >= mark.Hits then
			local before: number = mark.Seen.Copies or mark.Hits - 0.05
			mark.Seen.Copies = t
			for _, copy in if before <= mark.Until then Copies.GetAll() else {} do
				local place = Copies.PlaceOf(copy)
				if
					not mark.Hit[copy]
					and math.abs(place.Y - mark.Place.Y) < HIGH
					and Timeline.IsHit(mark, place, before, t)
				then
					mark.Hit[copy] = true
					Copies.Push(copy, wayOf(mark, place) * blow.Out + Vector3.new(0, blow.Up, 0))
				end
			end
		end
	end
end

--- Burns whoever stands where the beam ends.
function Blows.Burn(
	all: { [Player]: Fighters.Fighter },
	spot: Vector3,
	now: number,
	size: number,
	difficulty: number
)
	for _, fighter in all do
		local parts = fighter.Parts
		if not parts then
			continue
		end
		local away = (parts.Root.Position - spot) * Vector3.new(1, 0, 1)
		if away.Magnitude <= Timeline.BEAM_REACH * size and math.abs(fighter.Feet.Y - spot.Y) < 6 then
			Fighters.Hit(fighter, BEAM * SHARES[difficulty], nil, now)
		end
	end
end

--- What a small bot at a place does to somebody.
function Blows.Touch(fighter: Fighters.Fighter, from: Vector3, now: number, difficulty: number)
	local parts = fighter.Parts
	if parts then
		local away = (parts.Root.Position - from) * Vector3.new(1, 0, 1)
		local way = if away.Magnitude > 0.1 then away.Unit else Vector3.xAxis
		Fighters.Hit(fighter, TOUCH * SHARES[difficulty], way * 24 + Vector3.new(0, 16, 0), now)
	end
end

--- Pushes everybody away from a place who is within some studs, without hurting them.
function Blows.Shove(all: { [Player]: Fighters.Fighter }, place: Vector3, reach: number, now: number)
	for _, fighter in all do
		local parts = fighter.Parts
		if parts and ((parts.Root.Position - place) * Vector3.new(1, 0, 1)).Magnitude <= reach then
			local away = (parts.Root.Position - place) * Vector3.new(1, 0, 1)
			local way = if away.Magnitude > 0.5 then away.Unit else Vector3.xAxis
			Fighters.Hit(fighter, 0, way * 46 + Vector3.new(0, 20, 0), now)
		end
	end
end

return Blows
