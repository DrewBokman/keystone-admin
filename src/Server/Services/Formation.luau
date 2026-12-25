--!strict
--[[
	Finds places on the ground for a group next to somebody: on both sides of them and in rows behind them, like dancers behind
	the one in front. Where a wall, a cliff or somebody else is in the way a place is left out, and when there is no more
	room behind them the group goes on around them.

		local formation = Formation.New(frame, 1, taken)
		local spot = Formation.Next(formation, function() task.wait() end)

	Every place is one that can be walked to from a place that was good before it, so nobody ends up behind a wall, on
	another floor or beyond a gap. Nothing in here changes the map.
]]

local Workspace = game:GetService("Workspace")

local Readings = require(script.Parent.Readings)

--- Somebody who stands somewhere already: the middle of their body, or their feet, and how large they are.
export type Taken = { Place: Vector3, Scale: number }

export type Formation = {
	--- The ground under whoever is in front, and which way they face, without up and down.
	Frame: CFrame,
	Scale: number,
	Taken: { Taken },
	--- Places on the ground that were good.
	Good: { Vector3 },
	--- Which slot comes next.
	Index: number,
}

type Slot = { Place: Vector3, Cost: number }

local Formation = {
	--- Studs between two people in a row, and between two rows.
	GAP = 5,
	--- Studs next to somebody in which nobody else stands, for the scale of one of them.
	BODY = 1.6,
}

local LEVEL = Vector3.new(1, 0, 1)

--- Rows that are filled one after another, and the most studs to the side in them. Each is wider than the one in front.
local ROWS, FIRST_WIDTH, WIDER, WIDEST = 9, 5, 2.5, 17.5
--- Studs around the one in front in which there are slots at all, which is enough for a thousand.
local REACH = 92
--- What is in front of somebody counts as so many studs farther away, or the group would hide them.
local IN_FRONT = 26

--- Studs over the last good place from which ground is looked for, and how far down that may be, for each stud away. This
--- is as much as somebody climbs or gets down.
local HEAD, DEEPER, DEEPER_PER_STUD = 4.5, 1, 0.7
local CLIMBS, CLIMBS_PER_STUD = 1, 0.5
--- Steeper ground is no place to stand.
local STEEP = 0.75
--- Studs that a body needs: over the ground, and from its middle to a wall. Walls are looked for at the height of the chest.
local HEADROOM, ELBOWS, CHEST = 5.5, 1.3, 3

local SIDES = { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis }

--- To the right and behind, in studs, the best first. For everybody the same, and made when it is needed first.
local slots: { Vector3 }? = nil

local function getSlots(): { Vector3 }
	if slots then
		return slots
	end
	local gap = Formation.GAP
	local found: { Slot } = {}
	local most = math.floor(REACH / gap)
	for row = -most, most do
		-- Every other row stands in the gaps of the one in front of it.
		local shift = if row % 2 == 0 then 0 else gap / 2
		for column = -most - 1, most do
			local slot = Vector3.new(column * gap + shift, 0, row * gap)
			local away, aside = slot.Magnitude, math.abs(slot.X)
			if away > REACH or away < 0.1 then
				continue
			end
			local isRow = row >= 0 and row < ROWS and aside <= math.min(FIRST_WIDTH + WIDER * row, WIDEST)
			-- From the middle of a row to its ends, first to the right.
			local order = aside + if slot.X < 0 then 0.1 else 0
			local cost = if isRow
				then row * 100 + order
				else 10000 + (away + if row < 0 then IN_FRONT else 0) * 100 + order
			table.insert(found, { Place = slot, Cost = cost })
		end
	end
	table.sort(found, function(a: Slot, b: Slot)
		return a.Cost < b.Cost
	end)
	local list: { Vector3 } = {}
	for _, slot in found do
		table.insert(list, slot.Place)
	end
	slots = list
	return list
end

--- A group around a place on the ground. Taken are those who stand there already, and can be added to later.
function Formation.New(frame: CFrame, scale: number, taken: { Taken }): Formation
	local _, heading = frame:ToOrientation()
	return {
		Frame = CFrame.new(frame.Position) * CFrame.Angles(0, heading, 0),
		Scale = scale,
		Taken = taken,
		Good = { frame.Position },
		Index = 0,
	}
end

--- Whether nobody stands at a place. Who is far above or below doesn't count.
local function isFree(formation: Formation, place: Vector3): boolean
	for _, other in formation.Taken do
		local offset = other.Place - place
		local room = Formation.BODY * (formation.Scale + other.Scale)
		if (offset * LEVEL).Magnitude < room and math.abs(offset.Y) < 3 * room then
			return false
		end
	end
	return true
end

--- The good place that is nearest to another.
local function nearest(formation: Formation, place: Vector3): Vector3
	local best, distance = formation.Good[1], math.huge
	for _, good in formation.Good do
		local away = ((good - place) * LEVEL).Magnitude
		if away < distance then
			best, distance = good, away
		end
	end
	return best
end

--- The ground at a place, if a body can stand there and get there.
local function check(formation: Formation, place: Vector3): Vector3?
	local scale, params = formation.Scale, Readings.SolidParams()
	local from = nearest(formation, place)
	local away = ((place - from) * LEVEL).Magnitude
	local head, deeper = HEAD * scale, DEEPER + DEEPER_PER_STUD * away
	local ground = Workspace:Raycast(
		Vector3.new(place.X, from.Y + head, place.Z),
		Vector3.new(0, -head - deeper, 0),
		params
	)
	if
		not ground
		or ground.Normal.Y < STEEP
		or ground.Position.Y - from.Y > CLIMBS + CLIMBS_PER_STUD * away
		or ground.Material == Enum.Material.Water
		or ground.Material == Enum.Material.CrackedLava
	then
		return nil
	end
	local spot = ground.Position
	local chest = Vector3.new(0, CHEST * scale, 0)
	if
		Workspace:Raycast(spot + Vector3.new(0, 0.1, 0), Vector3.new(0, HEADROOM * scale, 0), params)
		or Workspace:Raycast(from + chest, spot - from, params)
	then
		return nil
	end
	for _, side in SIDES do
		if Workspace:Raycast(spot + chest, side * ELBOWS * scale, params) then
			return nil
		end
	end
	return spot
end

--- The next place on the ground for somebody, or nil when there is no more. It is taken from then on. Pace is called for
--- every slot that is looked at, and may wait.
function Formation.Next(formation: Formation, pace: () -> ()): Vector3?
	local all = getSlots()
	while formation.Index < #all do
		formation.Index += 1
		pace()
		local place = (formation.Frame * CFrame.new(all[formation.Index] * formation.Scale)).Position
		if isFree(formation, place) then
			local spot = check(formation, place)
			if spot then
				table.insert(formation.Good, spot)
				table.insert(formation.Taken, { Place = spot, Scale = formation.Scale })
				return spot
			end
		end
	end
	return nil
end

return Formation
