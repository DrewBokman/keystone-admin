--!strict
--[[
	Where things are on their way into a black hole: along the ground at first, then up and around it in an ever closer spiral,
	and in the end faster than anybody can follow. Everything turns against the clock, seen from above, as the disk does.
]]

local Client = script.Parent.Parent.Parent
local Lens = require(script.Parent.Lens)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

local Course = {}

--- How late things leave the ground, and how suddenly they fall in at the end. 1 would be evenly.
local RISES, PLUNGES = 1.7, 0.5

--- Where something is that began on the ground, at an angle and so many studs from below the middle, and has done this part of its
--- way, from 0 to 1. Turns are how far it gets around, in radians.
function Course.spiral(
	stage: Stage.Stage,
	from: Vector3,
	angle: number,
	away: number,
	turns: number,
	share: number
): Vector3
	local out = away * (1 - share) ^ PLUNGES
	local now = angle - turns * share ^ 1.8
	local up = from.Y + (stage.Middle.Y - from.Y) * share ^ RISES
	return Vector3.new(stage.Middle.X + out * math.cos(now), up, stage.Middle.Z + out * math.sin(now))
end

--- Where the camera sees the place of the disk that is this way from the middle, seen from above.
function Course.onDisk(stage: Stage.Stage, radius: number, angle: number): Vector3
	local frame = stage.Lens.CFrame
	local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local own = math.atan2(-way:Dot(frame.ZVector), way:Dot(frame.XVector))
	local place = Lens.bend(Lens.onDisk(radius, own, stage.Tilt), stage.Distance)
	return frame * (place * stage.Radius)
end

--- The outer edge of the disk in studs.
function Course.edge(stage: Stage.Stage): number
	return Timeline.OUTER * stage.Radius
end

return Course
