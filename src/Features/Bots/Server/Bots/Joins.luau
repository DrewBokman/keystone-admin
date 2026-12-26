--!strict
--[[
	How somebody who walks gets onto a way that has just come. It was asked for a moment ago, and begins where they were then or
	were going to be. So they join it where they are now: whoever went back to its beginning first would walk back and forth all the time.

	Only numbers, and nothing of the map.
]]

--- Something to walk to, on the ground, and how: "walk", "jump", "climb", or "drop" for off an edge.
export type Leg = {
	Place: Vector3,
	How: string,
	--- For places that legs have put into their way themselves.
	IsAside: boolean?,
	--- Where to pass it, for whoever has a lane of their own, once somebody has looked for that.
	Spot: Vector3?,
	--- The way that everybody comes there, and the one that they go when they pass it, which is between that and the one on from there.
	Comes: Vector3?,
	Through: Vector3?,
}

local Joins = {}

local FLAT = Vector3.new(1, 0, 1)
--- Studs next to a way that still are on it, and up or down.
local BESIDE, OVER = 4, 4.5
--- How much nearer a later part of a way has to be to be meant.
local LATER = 1

--- Studs along the ground from a place over all that is left of a way.
function Joins.LengthOf(place: Vector3, route: { Leg }, first: number): number
	local length, last = 0, place
	for index = first, #route do
		local next = route[index].Place
		length += ((next - last) * FLAT).Magnitude
		last = next
	end
	return length
end

--- Where the place of somebody is on a way that begins at a start: the number of the place that comes next, and how many studs
--- they are away from it to the side. Nil when it doesn't lead past them. Slack is how many more studs they may be off it.
function Joins.Find(place: Vector3, start: Vector3, route: { Leg }, slack: number): (number?, number)
	local best: number?, nearest = nil, math.huge
	local last = start
	for index, leg in route do
		local next = leg.Place
		if leg.How == "walk" then
			local way = (next - last) * FLAT
			local length = way.Magnitude
			local share = if length > 0.01
				then math.clamp(((place - last) * FLAT):Dot(way) / (length * length), 0, 1)
				else 1
			local spot = last + (next - last) * share
			local away = ((place - spot) * FLAT).Magnitude
			if math.abs(spot.Y - place.Y) < OVER and away < nearest - (if best then LATER else 0) then
				-- At its very end it goes on to the next one.
				best = if share > 0.999 and route[index + 1] then index + 1 else index
				nearest = away
			end
		elseif index == 1 and ((place - last) * FLAT).Magnitude < nearest then
			best, nearest = 1, ((place - last) * FLAT).Magnitude
		end
		last = next
	end
	if best and nearest <= BESIDE + slack then
		return best, nearest
	end
	return nil, nearest
end

--- Whether somebody on an old way should stay on it, although a new one has come. Only for when they would have to turn around,
--- which is worth it if that is shorter than going on to the end of the old one, and from there to the new goal.
function Joins.IsOldBetter(
	place: Vector3,
	heading: Vector3,
	old: { Leg },
	index: number,
	new: { Leg },
	first: number
): boolean
	local next, last = new[first], old[#old]
	if not next or not last or not old[index] then
		return false
	end
	local toNext = (next.Place - place) * FLAT
	if toNext.Magnitude < 0.5 or toNext.Unit:Dot(heading) > -0.2 then
		return false
	end
	local goal = new[#new].Place
	local far = goal - last.Place
	if math.abs(far.Y) > OVER then
		return false
	end
	return Joins.LengthOf(place, old, index) + (far * FLAT).Magnitude * 1.2
		< Joins.LengthOf(place, new, first) + 4
end

return Joins
