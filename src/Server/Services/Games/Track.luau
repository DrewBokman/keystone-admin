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
}

--- Studs between the middles of two people who touch, to the side and up and down.
local REACH, REACH_UP = 4.6, 5
--- Seconds that a device shows others behind what it was sent, and the most that counts together with the ping.
local SMOOTHING, MOST_LAG = 0.1, 0.4
--- Studs between two looks, a twentieth of a second apart, that aren't walking or driving.
local LEAP = 45

local Track = {}

function Track.new(): Track
	return { Places = {}, Times = {}, LeaptAt = -math.huge }
end

--- Forgets where they were, for after they were moved.
function Track.Clear(track: Track)
	table.clear(track.Places)
	table.clear(track.Times)
end

--- Notes where somebody is. Returns where they were at the last look and when, and whether they leapt from there.
function Track.Note(track: Track, place: Vector3, now: number): (Vector3?, number, boolean)
	local places, times = track.Places, track.Times
	local before, at = places[#places], times[#times] or now
	-- Written so that a place that isn't a number is a leap, too.
	local isLeap = before ~= nil and not ((place - before).Magnitude <= LEAP)
	if isLeap then
		Track.Clear(track)
		track.LeaptAt = now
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
