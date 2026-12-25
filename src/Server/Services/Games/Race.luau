--!strict
--[[
	Races along the course that staff have set, on foot or in whatever the experience has.

	Everyone is held behind the start line until the signal. The server looks where everybody is twenty times a second and
	takes the way between two looks, so nobody is too fast for a checkpoint, and times are exact to about a hundredth.
	Checkpoints only count in their order: whoever cuts the course has to go back to the one that they left out. Somebody who
	was moved in the middle of it, or fell, goes on from the last one they passed. The anti-cheat watches as always.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Course = require(script.Parent.Course)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Readings = require(Server.Services.Readings)
local Round = require(script.Parent.Round)
local Sounds = require(Server.Services.Sounds)
local Travel = require(Server.Services.Travel)

type Round = Round.Round
type Member = Round.Member

--- People next to each other at the start, studs between them, and between the line and the first of them.
local ABREAST, SPACING, BEHIND = 4, 5, 4
--- Seconds that the others have after the first one is there.
local AFTER_FIRST = 60
--- Studs that the ground at the start may go up or down.
local UNEVEN = 8

local FLAT = Vector3.new(1, 0, 1)

--- Which way it goes from a point to another one.
local function wayBetween(from: Vector3, to: Vector3): Vector3
	local way = (to - from) * FLAT
	return if way.Magnitude > 0.1 then way.Unit else -Vector3.zAxis
end

--- "1:05.32", or "42.10 seconds".
local function format(seconds: number): string
	local hundredths = math.floor(seconds * 100 + 0.5)
	local minutes = hundredths // 6000
	local rest = (hundredths % 6000) / 100
	return if minutes > 0
		then string.format("%d:%05.2f", minutes, rest)
		else string.format("%.2f seconds", rest)
end

--- When somebody came through a checkpoint on a straight way, as a part of it from 0 to 1. Nil when they didn't.
local function crossing(from: Vector3, to: Vector3, point: Vector3): number?
	local way = (to - from) * FLAT
	local before = (point - from) * FLAT
	local along = if way.Magnitude > 1e-3 then math.clamp(before:Dot(way) / way:Dot(way), 0, 1) else 0
	local place = from:Lerp(to, along)
	local off = place - point
	return if (off * FLAT).Magnitude <= GameTypes.GATE and math.abs(off.Y) <= GameTypes.GATE_HEIGHT
		then along
		else nil
end

--- Sorts by who is ahead, and gives everybody their place.
local function rank(round: Round): { Member }
	local points = round.View.Points :: { Vector3 }
	local all = Round.All(round)
	local left: { [Member]: number } = {}
	for _, member in all do
		local point = points[GameTypes.NextPoint(member.Row.Score, #points)]
		local place = if member.Parts then member.Parts.Root.Position else member.Notes.LastPlace
		local away = if place then (place - point).Magnitude else math.huge
		-- A place that isn't a number can't be compared, and sorting would fail for everybody.
		left[member] = if away == away then away else math.huge
	end
	table.sort(all, function(a: Member, b: Member): boolean
		if a.Row.Time or b.Row.Time then
			return (a.Row.Time or math.huge) < (b.Row.Time or math.huge)
		elseif a.Row.Score ~= b.Row.Score then
			return a.Row.Score > b.Row.Score
		elseif left[a] ~= left[b] then
			return left[a] < left[b]
		end
		return a.Notes.Order < b.Notes.Order
	end)
	for place, member in all do
		if member.Row.Place ~= place then
			member.Row.Place = place
			Round.Touch(round, member)
		end
	end
	return all
end

--- Ends it once nobody is on the way any more.
local function finishIfOver(round: Round, isTimeUp: boolean)
	if not isTimeUp and #Round.With(round, "racer") > 0 then
		return
	end
	local all = rank(round)
	local first = all[1]
	if first and first.Row.Time then
		local winners: { Member } = {}
		for _, member in all do
			if member.Row.Time then
				table.insert(winners, member)
			end
		end
		Round.Finish(round, `{first.Row.Name} wins`, `In {format(first.Row.Time)}.`, winners)
	else
		Round.Finish(round, "Nobody finished", "The time is over.", {})
	end
end

--- Puts somebody at the last checkpoint they passed, looking at the next one.
local function putBack(round: Round, member: Member)
	local points = round.View.Points :: { Vector3 }
	local passed = member.Row.Score
	local last = points[passed % #points + 1]
	local next = points[GameTypes.NextPoint(passed, #points)]
	Round.Put(member, CFrame.lookAlong(last, wayBetween(last, next)))
end

--- Somebody passed the checkpoint that was next.
local function pass(round: Round, member: Member, at: number)
	local points = round.View.Points :: { Vector3 }
	local row = member.Row
	row.Score += 1
	local took = at - round.View.At
	local splits: { number } = round.Notes.Splits
	local best = splits[row.Score]
	splits[row.Score] = best or took
	if row.Score >= GameTypes.CountPasses(#points, round.View.Laps) then
		row.Time = took
		Round.SetRole(round, member, "finished")
		rank(round)
		Round.Call(member, "good", if row.Place == 1 then "First!" else `Place {row.Place}`, format(took))
		Round.Note(round, `{row.Name} finished in {format(took)}`)
		if member.Parts then
			Sounds.At("GravityGrab", member.Parts.Root.Position)
		end
		if not round.Notes.HasFinisher then
			round.Notes.HasFinisher = true
			Round.Set(round, "Ends", math.min(round.View.Ends, Round.Now() + AFTER_FIRST))
		end
		Round.Send(round, true)
		finishIfOver(round, false)
		return
	end
	Round.Touch(round, member)
	-- Against whoever was here first. Nothing to say when racing alone.
	if best then
		Round.Call(member, "plain", string.format("+%.2f", took - best), "Behind the first")
	else
		Round.Call(member, "good", format(took))
	end
end

local Race: Round.Rules = {
	Title = "Race",
	About = "Be the first through all the checkpoints.",
	Least = 1,
	ReadySeconds = 5,
	MayJoin = function()
		return false
	end,
	MayReturn = function()
		return false
	end,

	--- Behind the start line in rows, with ground below them and no wall between them and the line.
	GetPlaces = function(round, count)
		local points = round.View.Points :: { Vector3 }
		local start = points[1]
		local ahead = wayBetween(start, points[2])
		local side = ahead:Cross(Vector3.yAxis)
		local params = Readings.SolidParams()
		local floor = Workspace:Raycast(start, Vector3.new(0, -20, 0), params)
		local height = if floor then start.Y - floor.Position.Y else 3
		local places: { CFrame } = {}
		for row = 0, math.ceil(count / ABREAST) + 1 do
			for column = 1, ABREAST do
				local place = start
					- ahead * (BEHIND + row * SPACING)
					+ side * ((column - (ABREAST + 1) / 2) * SPACING)
				local ground = Workspace:Raycast(
					place + Vector3.new(0, UNEVEN, 0),
					Vector3.new(0, -2 * UNEVEN - height, 0),
					params
				)
				local isOpen = Workspace:Raycast(start, place - start, params) == nil
				if #places < count and ground and isOpen then
					local above = Vector3.new(place.X, ground.Position.Y + height, place.Z)
					table.insert(places, CFrame.lookAlong(above, ahead))
				end
			end
		end
		if #places < count then
			-- Too narrow. Around the line there is always room for somebody.
			local others = Travel.FindSpots(CFrame.lookAlong(start, ahead), count - #places, false)
			table.move(others, 1, #others, #places + 1, places)
		end
		return places
	end,

	Prepare = function(round, members)
		Course.HideAll()
		round.Notes.Splits = {}
		for _, member in members do
			Round.SetRole(round, member, "racer")
			Round.Hold(member)
		end
	end,

	Start = function(round)
		for _, member in Round.All(round) do
			Round.Release(member)
		end
		rank(round)
	end,

	Step = function(round, now)
		if round.View.Phase ~= "play" then
			return
		end
		local points = round.View.Points :: { Vector3 }
		for _, member in Round.With(round, "racer") do
			local from, place = member.Notes.From :: Vector3?, member.Notes.LastPlace :: Vector3?
			if member.Parts and from and place then
				local along = crossing(from, place, points[GameTypes.NextPoint(member.Row.Score, #points)])
				if along then
					local since: number = member.Notes.FromAt
					pass(round, member, since + (now - since) * along)
					if round.View.Phase ~= "play" then
						return
					end
				end
			end
		end
		if now >= (round.Notes.RankAt or 0) then
			round.Notes.RankAt = now + 0.5
			rank(round)
		end
	end,

	Joined = function() end,

	Left = function(round)
		if round.View.Phase == "play" then
			finishIfOver(round, false)
		end
	end,

	Died = function() end,

	Spawned = function(round, member)
		if member.Row.Role == "racer" then
			putBack(round, member)
		end
	end,

	Leapt = function(round, member)
		if round.View.Phase == "play" and member.Row.Role == "racer" then
			putBack(round, member)
			Round.Call(
				member,
				"plain",
				"Back on the course",
				"You were moved, so you go on from your last checkpoint."
			)
		end
	end,

	TimeUp = function(round)
		finishIfOver(round, true)
	end,
}

return Race
