--!strict
--[[
	Records where players go, only while somebody follows them. Several viewers of the same player
	share one recording.

	Each point says how the player got there from the one before:
		"g"  along the ground
		"a"  through the air
		"f"  much faster than their walking speed
		"w"  through something solid
		"b"  not at all: a new character, or the first point
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Readings = require(script.Parent.Readings)

--- Seconds between looks at where someone is.
local INTERVAL = 0.1
--- Seconds that are kept.
local KEPT = 120
--- Studs someone has to move for a new point.
local STEP = 0.3
--- Studs over the ground that are still on it: steps, slopes and a bouncing hip.
local GROUND = 1.5
--- Faster than this many times the walking speed, plus some studs per second for pushes and lag, is
--- too fast.
local FAST_FACTOR = 1.6
local FAST_EXTRA = 16

export type Point = { Position: Vector3, Kind: string, At: number }

export type Path = {
	Target: Player,
	Points: { Point },
	--- How many older points were dropped. Added to an index, it numbers points for good.
	Dropped: number,
	Followers: number,
}

type Recording = {
	Path: Path,
	Connection: RBXScriptConnection?,
	Character: Model?,
	--- Where they were at the last look, and when.
	Position: Vector3,
	At: number,
}

local Paths = {}

Paths.MAX_SECONDS = KEPT

local recordings: { [Player]: Recording } = {}

--- How someone got from one place to the next.
local function judge(parts: Characters.Parts, from: Vector3, to: Vector3, seconds: number): string
	local params = Readings.SolidParams()
	local hit = Workspace:Raycast(from, to - from, params)
	-- Things that move can pass someone who stands still.
	if hit and (hit.Instance :: BasePart).Anchored then
		return "w"
	end
	local moved = to - from
	local speed = Vector3.new(moved.X, 0, moved.Z).Magnitude / seconds
	local isSeated = parts.Humanoid.SeatPart ~= nil
	if not isSeated and speed > parts.Humanoid.WalkSpeed * FAST_FACTOR + FAST_EXTRA then
		return "f"
	end
	local height = Readings.HeightOverGround(parts, params)
	return if height and height <= GROUND then "g" else "a"
end

local function look(recording: Recording, now: number)
	local parts = Characters.Get(recording.Path.Target)
	if not parts then
		recording.Character = nil
		return
	end
	local points = recording.Path.Points
	local position = parts.Root.Position
	if recording.Character ~= parts.Character then
		recording.Character = parts.Character
		recording.Position, recording.At = position, now
		table.insert(points, { Position = position, Kind = "b", At = now })
	elseif (position - recording.Position).Magnitude >= STEP then
		local kind = judge(parts, recording.Position, position, now - recording.At)
		table.insert(points, { Position = position, Kind = kind, At = now })
		recording.Position, recording.At = position, now
	else
		-- Someone who hardly moves drifts from where they were drawn, but took no time to get there.
		recording.At = now
	end

	local old = 0
	while points[old + 1] and points[old + 1].At < now - KEPT do
		old += 1
	end
	if old > 0 then
		table.move(points, old + 1, #points + old, 1)
		recording.Path.Dropped += old
	end
end

--- Starts recording a player, or joins a recording that is going on. Call Release once for each.
function Paths.Follow(target: Player): Path
	local recording = recordings[target]
	if not recording then
		local new: Recording = {
			Path = { Target = target, Points = {}, Dropped = 0, Followers = 0 },
			Position = Vector3.zero,
			At = 0,
		}
		recording = new
		recordings[target] = new
		local waited = INTERVAL
		new.Connection = RunService.Heartbeat:Connect(function(delta: number)
			waited += delta
			if waited >= INTERVAL then
				waited %= INTERVAL
				look(new, os.clock())
			end
		end)
	end
	recording.Path.Followers += 1
	return recording.Path
end

--- Lets go of a recording. It ends with the last one who followed it.
function Paths.Release(path: Path)
	path.Followers -= 1
	local recording = recordings[path.Target]
	if path.Followers <= 0 and recording and recording.Path == path then
		recordings[path.Target] = nil
		if recording.Connection then
			recording.Connection:Disconnect()
		end
	end
end

--- Whether anything is being recorded about a player.
function Paths.IsRecording(target: Player): boolean
	return recordings[target] ~= nil
end

return Paths
