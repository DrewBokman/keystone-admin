--!strict
--!native
--[[
	What a bot does, as the animation that shows it. All levels ask here, so a bot does the same whichever draws it, and goes on
	with its steps where the other one was. Knows nothing about instances.
]]

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Gaits = require(script.Parent.Gaits)
local Wire = require(Client.Parent.Shared.HordeWire)

--- Studs per second at which an animation looks right when it is played as it is.
local WALK_SPEED, RUN_SPEED, R6_SPEED, CLIMB_SPEED = 6.4, 12.8, 14.5, 5
--- From this speed on it runs, below that one it walks again, and below the last it stands.
local RUNS, WALKS, STANDS = 13, 12, 0.8
--- How fast it plays its fall while it flies, which looks like it flails.
local FLAILS = 1.7
--- How quickly the speed of the animation follows, as the share of what is left in a second, and the most seconds at once.
local EVENS, LONGEST = 10, 0.25

local POSE = Wire.Pose
--- By pose, the animation for a gesture or dance.
local GESTURES: { [number]: string } = {}
for _, name in { "wave", "point", "cheer", "laugh", "dance", "dance2", "dance3" } do
	GESTURES[(POSE :: any)[name]] = name
end
--- What to play instead when an avatar doesn't have it.
local INSTEAD: { [string]: string } = { run = "walk", walk = "run" }

local Act = {
	--- Seconds in which one thing turns into another.
	FADE = 0.2,
	GESTURE_FADE = 0.25,
	GESTURES = GESTURES,
}

--- Whether an animation goes on until something else begins.
function Act.IsLooped(name: string): boolean
	return name ~= "jump" and name ~= "wave" and name ~= "point" and name ~= "cheer" and name ~= "laugh"
end

--- The id of the animation that an avatar has for something, or nil. One with a gait of its own uses none.
function Act.IdOf(look: Wire.Look, name: string): string?
	if look.Gait then
		return nil
	end
	local ids = look.Set[name] or look.Set[INSTEAD[name] or "idle"]
	return ids and ids[1]
end

--- The animation of what it does all the time, and how fast that goes. Once for each time that it is drawn.
function Act.Step(entry: Book.Entry, look: Wire.Look, now: number): (string, number)
	local isNew = entry.ActAt == 0
	local delta = math.min(now - entry.ActAt, LONGEST)
	entry.ActAt = now
	entry.Pace += (entry.Speed - entry.Pace) * if isNew then 1 else math.min(EVENS * delta, 1)
	local pose, pace = entry.Pose, entry.Pace / look.Scale
	local own = if look.Gait then Gaits.Pace(look.Gait) else nil
	local name, speed = "idle", 1
	if pose == POSE.Sits then
		name = "sit"
	elseif pose == POSE.Jumps then
		name = "jump"
	elseif pose == POSE.Falls then
		name = "fall"
	elseif pose == POSE.Climbs then
		name, speed = "climb", pace / CLIMB_SPEED
		if own then
			speed = math.max(speed, own.Climbs)
		end
	elseif pose == POSE.Thrown or pose == POSE.Lies then
		name, speed = "fall", if pose == POSE.Thrown then FLAILS else 0
	elseif pace > STANDS and (pose == POSE.Walks or entry.IsArriving) then
		local runs, walks = if own then own.Runs else RUNS, if own then own.Walks else WALKS
		local isRunning = pace > (if entry.Act == "run" then walks else runs)
		name = if isRunning then "run" else "walk"
		if own then
			speed = pace / if isRunning then own.Run else own.Walk
		else
			speed = pace / if not look.IsR15 then R6_SPEED elseif isRunning then RUN_SPEED else WALK_SPEED
		end
	end
	if name ~= entry.Act then
		local goesOn = (name == "run" or name == "walk") and (entry.Act == "run" or entry.Act == "walk")
		if not goesOn then
			-- Those that do the same aren't in step.
			entry.Phase = if Act.IsLooped(name) then entry.Id * 0.37 % 1 else 0
		end
		entry.Act = name
	end
	return name, speed
end

--- The gesture that it makes now, and for how many seconds it has.
function Act.Gesture(entry: Book.Entry, look: Wire.Look, now: number): (string?, number)
	local name = GESTURES[entry.Pose]
	if not name or not look.Gait and not look.Set[name] then
		return nil, 0
	end
	return name, now - entry.PoseSince
end

return Act
