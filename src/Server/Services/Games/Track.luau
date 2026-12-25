--!strict
--[[
	Where somebody in a game was during the last moments, as the server saw it.

	Whoever chases somebody sees them where they were a moment ago, by their ping. So a tag counts when it would have on
	the screen of the one who chases, but never further back than MOST_LAG, however slow somebody makes their connection.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Readings = require(Server.Services.Readings)

export type Track = {
	--- Oldest first.
	Places: { Vector3 },
	Times: { number },
	--- When they were last somewhere else at once, which nobody can walk.
	LeaptAt: number,
	--- When they last were somewhere else than at the look before.
	MovedAt: number,
}

--- Studs between the middles of two people who touch, to the side and up and down.
local REACH, REACH_UP = 4.6, 5
--- Seconds that a device shows others behind what it was sent, and the most that counts together with the ping.
local SMOOTHING, MOST_LAG = 0.1, 0.4
--- Studs between two looks, a twentieth of a second apart, that aren't walking or driving.
local LEAP = 45
--- Studs a second that nobody is faster than on their own, for looks that are further apart than that, and for somebody whose
--- connection hung: they stand still for everybody else, and then they are where they went meanwhile. Seconds of that at most.
local LOOK, FASTEST, MOST_HANGING = 0.05, 120, 1.5
--- Studs to the side within the seconds that are kept that are too many to touch somebody with.
local TOO_FAST = 75

--- From the middle of somebody to their eyes.
local EYES = Vector3.new(0, 1.5, 0)

local Track = {}

function Track.new(): Track
	return { Places = {}, Times = {}, LeaptAt = -math.huge, MovedAt = -math.huge }
end

--- Forgets where they were, for after they were moved.
function Track.Clear(track: Track)
	table.clear(track.Places)
	table.clear(track.Times)
end

--- Notes where somebody is. Returns where they were at the last look and when, and whether they leapt from there. After a
--- leap that a bad connection explains they can't tag either, but nothing else is wrong with it, so it isn't returned.
function Track.Note(track: Track, place: Vector3, now: number): (Vector3?, number, boolean)
	local places, times = track.Places, track.Times
	local before, at = places[#places], times[#times] or now
	local isLeap = false
	if before then
		local moved = (place - before).Magnitude
		-- Written so that a place that isn't a number is a leap, too.
		if not (moved <= LEAP + FASTEST * math.clamp(now - at - LOOK, 0, MOST_HANGING)) then
			local hung = math.clamp(now - track.MovedAt, 0, MOST_HANGING)
			isLeap = not (moved <= FASTEST * hung)
			Track.Clear(track)
			track.LeaptAt = now
		elseif not (((place - places[1]) * Vector3.new(1, 0, 1)).Magnitude <= TOO_FAST) then
			track.LeaptAt = now
		end
		if moved > 0.01 then
			track.MovedAt = now
		end
	end
	table.insert(places, place)
	table.insert(times, now)
	while times[1] < now - MOST_LAG - 0.1 do
		table.remove(places, 1)
		table.remove(times, 1)
	end
	return before, at, isLeap
end

--- Whether a wall is between two places.
function Track.IsBlocked(from: Vector3, to: Vector3): boolean
	return Workspace:Raycast(from, to - from, Readings.SolidParams()) ~= nil
end

--- Whether somebody can see another one from where they stand, also over something that only covers them to the shoulders.
function Track.IsInSight(from: Vector3, to: Vector3): boolean
	return not Track.IsBlocked(from, to) or not Track.IsBlocked(from + EYES, to + EYES)
end

--- Whether somebody touches another one, by where that one was on their screen.
function Track.Touches(player: Player, own: Track, other: Track, now: number): boolean
	local from = own.Places[#own.Places]
	if not from then
		return false
	end
	local since = now - math.min(player:GetNetworkPing() + SMOOTHING, MOST_LAG)
	for index = #other.Places, 1, -1 do
		local place = other.Places[index]
		local way = place - from
		if math.abs(way.Y) <= REACH_UP and Vector2.new(way.X, way.Z).Magnitude <= REACH then
			return not Track.IsBlocked(from, place)
		elseif other.Times[index] < since then
			break
		end
	end
	return false
end

return Track
