--!strict
--!native
--[[
	Carries a bot along a way: step by step over the ground, around whoever stands there, up stairs, over edges and up trusses.

	Nothing pushes it and it pushes nobody. It is only a place and an angle that change here, ten times a second or less, and devices
	draw everything in between. Its way has been looked at before, by Roblox or by rays, so it only looks closely where somebody is
	near to see it: down in every step, and ahead as far as it doesn't know yet. The others go up and down evenly from one place of
	their way to the next, and look now and then. All of it stays within the rays of a frame, see Rays.

	Those who walk together keep apart: they push each other to the side, whoever has somebody right in front goes no faster than
	they do and waits where it is narrow, and each passes corners in a lane of its own, see Lanes.

	Step says what happened: "arrived", "stuck" when something is in the way that it couldn't get around, or "lost" when it fell
	where no ground is.
]]

local Workspace = game:GetService("Workspace")

local Apart = require(script.Parent.Apart)
local Joins = require(script.Parent.Joins)
local Lanes = require(script.Parent.Lanes)
local Places = require(script.Parent.Places)
local Rays = require(script.Parent.Rays)

--- "stands", "walks", "jumps", "falls", "climbs" or "glides", which is onto a seat and off it.
export type Mode = string

type Leap = {
	From: Vector3,
	To: Vector3,
	Up: number,
	Gravity: number,
	Takes: number,
	--- Seconds after which it goes to the side, and after which it has got there.
	Goes: number,
	Comes: number,
	Since: number,
}
type Glide = {
	From: Vector3,
	To: Vector3,
	FromFacing: number,
	Facing: number,
	Takes: number,
	Since: number,
	IsOntoSeat: boolean,
}

export type Legs = {
	--- Its number in the grid of all bots.
	Id: number,
	Scale: number,
	--- Studs from its middle to the ground.
	Foot: number,
	Place: Vector3,
	--- The way that it faces, as the angle around Y, and the one that it turns to while it stands.
	Facing: number,
	Towards: number,
	Mode: Mode,
	Route: { Joins.Leg },
	Index: number,
	--- How fast it should go and how fast it goes now, in studs per second.
	Pace: number,
	Speed: number,
	--- Studs per second up and to the sides while it falls.
	Up: number,
	Drift: Vector3,
	--- Seconds that it has been falling.
	FallsFor: number,
	Leap: Leap?,
	Glide: Glide?,
	--- The nearest that it has come to the next place of its way, and when.
	Nearest: number,
	NearestAt: number,
	--- How often it has tried to get around something since it last got on.
	Tries: number,
	BlockedFor: number,
	--- Where it was when it last had come a few studs, and when.
	Mark: Vector3,
	MarkAt: number,
	--- Where others stand that it has to go around. Somebody else keeps this up to date.
	Others: { Vector3 },
	--- Studs to the nearest person. Somebody else keeps this up to date.
	Away: number,
	--- Its lane in its group, from -1 on the left to 1 on the right, and studs that the group is wide to each side.
	Lane: number,
	Width: number,
	--- Where it began to walk to the next place of its way.
	Start: Vector3,
	--- The last corner for which it has looked for a place in its lane, and the one after that.
	Corner: Vector3?,
	After: Vector3?,
	Spot: Vector3?,
	Comes: Vector3?,
	Through: Vector3?,
	--- Which way other bots around it push it, and how fast it can go behind those in front of it.
	PushX: number,
	PushZ: number,
	Most: number,
	--- Seconds that it has been waiting behind others, and until when it doesn't any more.
	WaitsFor: number,
	HurriesUntil: number,
	--- Studs that are known to be free ahead, on that way, and to its left and right for so many studs more of walking.
	Free: number,
	FreeWay: Vector3,
	OffLine: number,
	--- For how many more studs of walking it is careful, because there is a wall or was one.
	ByWall: number,
	Rooms: { number },
	RoomFor: number,
	RoomWay: Vector3,
	--- In how many steps it hasn't looked down, whether the ground was level the last time, and when that was.
	Unseen: number,
	IsLevel: boolean,
	SawAt: number,
	--- Until when it walks on although somebody stands there.
	ThroughUntil: number,
	--- When it last looked whether there still is ground.
	LookedAt: number,
	--- Where it was when it last looked for ground below it while it falls.
	FellFrom: Vector3,
	--- Which rays are next.
	Turn: number,
}

local Legs = {
	--- Studs from people within which those who walk look closely. Bots makes it smaller while that takes too many rays.
	Within = 150,
	--- Counts the steps that all of them make together.
	Tick = 0,
	--- Where all of them are.
	Grid = Apart.new(),
}

local FLAT = Vector3.new(1, 0, 1)
--- The longest step in seconds while it walks, and in the air. After a pause of the server it takes several.
local LONGEST, LONGEST_FLYING, MOST_STEPS = 0.1, 0.034, 6
--- Studs from people from which on it makes fewer and longer steps, even fewer, and hardly any.
local SELDOM_FROM, ALONE = { 120, 200 }, 500
--- Studs within which bots push each other while they walk, and studs per second that they do so.
local APART, PUSHES = 2.9, 11
--- How strongly others have to push it back until it does step back, how fast it does for that, and at most, in studs per second.
local TOO_NEAR, SHUFFLES, MOST_SHUFFLE = 0.3, 4, 2.4
--- Studs to the middle of whoever walks in front of it that it keeps, and that it keeps when it has been waiting for long. How many
--- seconds are long, and for how many it squeezes through then.
local KEEPS, SQUEEZES, WAITS, HURRIES = 2.3, 1.8, 3, 1.5
--- Studs from people within which it looks down in every step. A little farther it does in every third one while the ground is level, and
--- beyond Within so many seconds pass between two looks.
local CLOSELY, SELDOM = 45, 0.7
--- Studs that it looks ahead, near people and far from them.
local AHEAD, FAR_AHEAD = 6, 14
--- Studs that it goes on without looking when there are no rays.
local BLINDLY = 2
--- Studs that it may get off the line that it has looked along.
local OFF_LINE = 0.35
--- The same next to a wall, and how many studs of walking after it still count as that.
local OFF_LINE_BY_WALL, CAREFUL = 0.05, 3
--- Studs that it looks to the side when somebody pushes it, and studs of walking for which that counts.
local ASIDE, ASIDE_FOR = 2.5, 2
--- With less room next to a shoulder than this it may touch a wall, and studs to the side in one step for which it looks again.
local TIGHT, FAR_ASIDE = 0.15, 0.6
--- Rays that getting around something takes at most, or about.
local TROUBLE = 40
--- Studs to a corner from which on it stays in its lane.
local IN_LANE = 30
--- Studs to the side that it gets back to its lane at most for each stud on the way to a corner.
local CROSSES = 0.25
--- Studs that it can be pushed past a corner without going back to it.
local PAST = 4
--- Studs per second that it gets faster and slower, in a second, and slower behind others.
local ACCELERATION, BRAKES, STOPS = 34, 42, 110
--- How fast it turns, in radians per second and as the share of what is left.
local TURNS, EASES = 9, 9
--- Studs to the place below an edge from which on it jumps off.
local DROPS_WITHIN = 2.6
--- Studs in front of a wall.
local ROOM = 1.1
--- Studs from its middle to the side in which no wall should be, and the same for its shoulder while it walks.
local SHOULDERS, SHOULDER = 1.2, 0.8
--- Studs around its middle that never get into a wall.
local HIPS = 0.7
--- The share of that with which it looks once more next to walls.
local TOUCHING = 0.7
--- Studs per second that it steps to the side when only one shoulder is in the way.
local SIDEWAYS = 9
--- Ground that is steeper is a wall.
local STEEP = 0.5
--- How near is near enough: to a place on the way and to the last one.
local PASSED, REACHED = 1.1, 0.35
--- The same for places on the way that it doesn't get nearer to for some seconds.
local NEAR_ENOUGH, NEAR_ENOUGH_AFTER = 2.6, 0.35
--- Studs below a place on its way from which on it isn't up there yet.
local HALF_UP = 0.6
--- Studs over a place on its way, or below it, from which on it isn't there.
local OFF_WAY = 3.5
--- Seconds in which it has to come so many studs, whatever it tries.
local ON_THE_SPOT, MARKS = 5, 3
--- Studs that it may go down off an edge when its way leads there.
local HIGHEST_DROP = 16
--- The least studs per second that it goes up and down on steps, beside its pace.
local STEPS = 9
local CLIMBS = 7
--- Studs from an edge to a ladder that leads down from there.
local TO_LADDER = 6
--- Studs that a jump gets it up, and how fast it flies at most.
local JUMP, JUMP_CLEARS, FASTEST_JUMP = 6.8, 1.4, 24
--- The share of the height of what it jumps over that it is up before it goes to the side.
local CLEARED = 0.8
--- Studs to the side that it can jump. It walks nearer first when that is farther away.
local FARTHEST_JUMP = 14
local LEAST_GRAVITY = 25
--- Seconds without getting on after which something is in the way, and in which it can't move at all.
local NO_PROGRESS, BLOCKED = 1.5, 0.25
--- Tries to get around something by itself.
local MOST_TRIES = 2
--- How far ahead and to the side somebody is in the way, in studs, and from where on nobody can get past them.
local SEES, WIDE, CLOSE = 6, 2.6, 2.1
--- Seconds between looks at the ground below it while it stands, near people and far from them.
local LOOKS, LOOKS_FAR = 0.5, 2.5
--- Studs over the depth in which Roblox destroys everything, and seconds after which one that falls won't land any more. Some
--- experiences put that depth very far down.
local DEPTH, LONGEST_FALL = 25, 8

--- Studs between two corners that are the same one.
local SAME = 1.5

--- The angle around Y at which something looks that way.
function Legs.AngleOf(way: Vector3): number
	return math.atan2(-way.X, -way.Z)
end

--- The way that something looks at an angle.
function Legs.WayOf(angle: number): Vector3
	return Vector3.new(-math.sin(angle), 0, -math.cos(angle))
end

--- How far it is from one angle to another, the short way around.
local function turnBetween(from: number, to: number): number
	return (to - from + math.pi) % (2 * math.pi) - math.pi
end

local function setMode(legs: Legs, mode: Mode)
	if legs.Mode == "walks" and mode ~= "walks" then
		Apart.SetWay(Legs.Grid, legs.Id, 0, 0)
	end
	legs.Mode = mode
	if mode == "stands" then
		legs.Speed = 0
	end
end

--- For a bot that stands with its middle at a place.
function Legs.new(id: number, scale: number, foot: number, place: Vector3, facing: number): Legs
	local legs: Legs = {
		Id = id,
		Scale = scale,
		Foot = foot,
		Place = place,
		Facing = facing,
		Towards = facing,
		Mode = "stands",
		Route = {},
		Index = 1,
		Pace = 0,
		Speed = 0,
		Up = 0,
		Drift = Vector3.zero,
		FallsFor = 0,
		Nearest = math.huge,
		NearestAt = 0,
		Tries = 0,
		BlockedFor = 0,
		Mark = Vector3.zero,
		MarkAt = 0,
		Others = {},
		Away = 0,
		Lane = 0,
		Width = 0,
		Start = place,
		PushX = 0,
		PushZ = 0,
		Most = math.huge,
		WaitsFor = 0,
		HurriesUntil = 0,
		Free = 0,
		FreeWay = Vector3.zero,
		OffLine = 0,
		ByWall = CAREFUL,
		Rooms = { 0, 0, 0 },
		RoomFor = 0,
		RoomWay = Vector3.zero,
		Unseen = 0,
		IsLevel = false,
		SawAt = 0,
		ThroughUntil = 0,
		LookedAt = 0,
		FellFrom = place,
		Turn = id,
	}
	Apart.Set(Legs.Grid, id, place.X, place.Z, place.Y)
	return legs
end

--- Begins anew from where it is, for after something else had it.
function Legs.Reset(legs: Legs, place: Vector3, facing: number)
	legs.Place, legs.Facing, legs.Towards = place, facing, facing
	legs.Leap, legs.Glide = nil, nil
	legs.Route, legs.Index = {}, 1
	-- It may hang in the air by now.
	legs.LookedAt, legs.Free, legs.RoomFor, legs.ByWall = 0, 0, 0, CAREFUL
	setMode(legs, "stands")
	Apart.Set(Legs.Grid, legs.Id, place.X, place.Z, place.Y)
end

--- Takes it out of the grid.
function Legs.End(legs: Legs)
	Apart.Remove(Legs.Grid, legs.Id)
end

--- Whether there are rays for something that has to be looked at now. They come out of what is kept for others.
local function mustLook(count: number): boolean
	return Rays.HasAny(count)
end

--- Whether it is on its feet, so that it can begin something else.
function Legs.IsFree(legs: Legs): boolean
	return legs.Mode == "stands" or legs.Mode == "walks"
end

--- Sends it along a way. In the air it lands first. A corner that it was going to already it passes where it wanted to.
function Legs.Go(legs: Legs, route: { Joins.Leg }, pace: number)
	legs.Route, legs.Index = route, 1
	legs.Pace = pace
	legs.Start = legs.Place
	legs.Nearest, legs.NearestAt = math.huge, os.clock()
	legs.Tries, legs.BlockedFor = 0, 0
	if legs.Mode ~= "walks" then
		legs.Mark, legs.MarkAt = legs.Place, os.clock()
	end
	if legs.Mode == "stands" then
		legs.Mode = "walks"
		legs.Free, legs.RoomFor, legs.WaitsFor = 0, 0, 0
	end
end

--- Whether it is about to pass a corner in its lane, on the way to about where a place is. Whoever left that lane now would be in the
--- way of everybody else there.
function Legs.IsInLane(legs: Legs, place: Vector3): boolean
	local leg = legs.Route[legs.Index]
	local spot = leg and leg.Spot
	if not spot or legs.Mode ~= "walks" or not legs.Route[legs.Index + 1] then
		return false
	end
	local way = (spot - legs.Place) * FLAT
	return way.Magnitude < IN_LANE and way:Dot(place - legs.Place) > 0
end

--- Studs along the ground that are left of its way.
function Legs.LengthOf(legs: Legs): number
	return Joins.LengthOf(legs.Place, legs.Route, legs.Index)
end

--- Where its feet will be in so many seconds, as far as its way says that by now.
function Legs.Ahead(legs: Legs, seconds: number): Vector3
	local down = Vector3.new(0, legs.Foot, 0)
	if legs.Mode == "jumps" and legs.Leap then
		return legs.Leap.To - down
	end
	local feet = legs.Place - down
	local left = if legs.Mode == "walks" then legs.Speed * seconds else 0
	for index = legs.Index, #legs.Route do
		local leg = legs.Route[index]
		if left <= 0 or leg.How ~= "walk" then
			break
		end
		local way = (leg.Spot or leg.Place) - feet
		local length = way.Magnitude
		if length > left then
			return feet + way * (left / length)
		end
		feet += way
		left -= length
	end
	return feet
end

--- Lets it stop where it is.
function Legs.Stop(legs: Legs)
	legs.Route, legs.Index = {}, 1
	if legs.Mode == "walks" then
		legs.Towards = legs.Facing
		setMode(legs, "stands")
	end
end

--- Turns it to a place while it stands.
function Legs.Face(legs: Legs, place: Vector3)
	local way = (place - legs.Place) * FLAT
	if way.Magnitude > 0.2 then
		legs.Towards = Legs.AngleOf(way)
	end
end

--- Moves it smoothly onto a seat, or off it to a place that others have looked at.
function Legs.Slide(legs: Legs, to: Vector3, facing: number, seconds: number, isOntoSeat: boolean)
	legs.Route, legs.Index = {}, 1
	legs.Glide = {
		From = legs.Place,
		To = to,
		FromFacing = legs.Facing,
		Facing = facing,
		Takes = seconds,
		Since = os.clock(),
		IsOntoSeat = isOntoSeat,
	}
	setMode(legs, "glides")
end

------------------------------------------------------------------------------------- in the air

--- Begins a jump to a middle. The faster it has to go there, the higher it jumps. Over is how many studs what lies between
--- is higher than where it stands.
local function leap(legs: Legs, to: Vector3, over: number?)
	local from = legs.Place
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
	local rise = to.Y - from.Y
	local top = math.max(rise, over or 0, 0) + JUMP_CLEARS * legs.Scale
	local up = math.sqrt(2 * gravity * top)
	local takes = (up + math.sqrt(math.max(up * up - 2 * gravity * rise, 0))) / gravity
	local far = ((to - from) * FLAT).Magnitude
	-- It is mostly over what is in the way before it goes to the side, and until it comes down behind that.
	local clears = math.max(over or 0, 0) * CLEARED
	if clears > 0 then
		local half = math.sqrt(2 * gravity * (top - clears)) / gravity
		local goes = up / gravity - half
		local comes = if rise > clears then takes else up / gravity + half
		legs.Leap = {
			From = from,
			To = to,
			Up = up,
			Gravity = gravity,
			Takes = takes,
			Goes = goes,
			Comes = comes,
			Since = 0,
		}
		setMode(legs, "jumps")
		legs.Speed = far / (comes - goes)
		return
	end
	if far / takes > FASTEST_JUMP then
		takes = far / FASTEST_JUMP
		up = (rise + gravity * takes * takes / 2) / takes
	end
	legs.Leap = {
		From = from,
		To = to,
		Up = up,
		Gravity = gravity,
		Takes = takes,
		Goes = 0,
		Comes = takes,
		Since = 0,
	}
	setMode(legs, "jumps")
	legs.Speed = far / takes
end

local function fall(legs: Legs, drift: Vector3, up: number)
	legs.Leap, legs.Glide = nil, nil
	legs.Drift, legs.Up, legs.FallsFor = drift, up, 0
	legs.FellFrom = legs.Place
	setMode(legs, "falls")
end

--- It is on its feet again. Returns "arrived" when that was the end of its way.
local function land(legs: Legs): string?
	legs.Leap = nil
	legs.Nearest, legs.NearestAt = math.huge, os.clock()
	legs.Start, legs.Free, legs.RoomFor = legs.Place, 0, 0
	-- It has a look at what it stands on soon.
	legs.LookedAt, legs.IsLevel, legs.ByWall = 0, false, CAREFUL
	if legs.Route[legs.Index] then
		setMode(legs, "walks")
		return nil
	end
	local hadRoute = legs.Index > 1
	legs.Route, legs.Index = {}, 1
	setMode(legs, "stands")
	return if hadRoute then "arrived" else nil
end

--- Whether a wall is right ahead of it, on a way of so many studs, or so many studs to the side of that.
local function isWallAhead(legs: Legs, way: Vector3, studs: number, up: number, aside: number): RaycastResult?
	local side = Vector3.new(-way.Z, 0, way.X) * aside * legs.Scale
	-- From the middle to the shoulder, because that could be in a wall already, where rays see nothing.
	local hit =
		Rays.Cast(legs.Place + Vector3.new(0, up * legs.Scale, 0), way * (studs + ROOM * legs.Scale) + side)
	return if hit and hit.Normal.Y < STEEP then hit else nil
end

local function flyOn(legs: Legs, delta: number): string?
	local jump = legs.Leap
	if jump then
		jump.Since += delta
		local time = jump.Since
		local flat = (jump.To - jump.From) * FLAT
		local way = if flat.Magnitude > 0.1 then flat.Unit else Legs.WayOf(legs.Facing)
		legs.Towards = Legs.AngleOf(way)
		if time >= jump.Takes then
			legs.Place = jump.To
			return land(legs)
		end
		local up = jump.Up - jump.Gravity * time
		if up < 0 and mustLook(1) and isWallAhead(legs, way, legs.Speed * delta, Places.KNEE, 0) then
			fall(legs, Vector3.zero, up)
			return nil
		end
		local height = jump.Up * time - jump.Gravity * time * time / 2
		local share = math.clamp((time - jump.Goes) / (jump.Comes - jump.Goes), 0, 1)
		legs.Place = jump.From + flat * share + Vector3.new(0, height, 0)
		return nil
	end
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
	local rise = legs.Up * delta - gravity * delta * delta / 2
	legs.Up -= gravity * delta
	legs.FallsFor += delta
	local aside = legs.Drift * delta
	local place = legs.Place + aside + Vector3.new(0, rise, 0)
	-- When it has to wait for a ray, that one goes back to where the last one was, so that it lands all the same.
	if legs.Up <= 0 and mustLook(2) then
		if aside.Magnitude > 0.01 and isWallAhead(legs, aside.Unit, aside.Magnitude, Places.KNEE, 0) then
			legs.Drift = Vector3.zero
			place -= aside
		end
		local ground = Places.Below(
			Vector3.new(place.X, legs.FellFrom.Y, place.Z),
			math.max(legs.FellFrom.Y - place.Y, 0) + legs.Foot
		)
		legs.FellFrom = place
		if ground then
			legs.Place = Vector3.new(place.X, ground.Position.Y + legs.Foot, place.Z)
			return land(legs)
		end
	end
	legs.Place = place
	local isLost = legs.FallsFor > LONGEST_FALL or legs.Place.Y < Workspace.FallenPartsDestroyHeight + DEPTH
	return if isLost then "lost" else nil
end

------------------------------------------------------------------------------------- on the ground

--- Puts a place to the side into its way, to get around something right ahead. Returns false without room on either side.
local function sidestep(legs: Legs, way: Vector3): boolean
	local first = if legs.Turn % 2 == 0 then 1 else -1
	for _, sign in { first, -first } do
		local side = Vector3.new(-way.Z, 0, way.X) * sign
		local to = legs.Place + (side * 3.2 + way * 0.4) * legs.Scale
		local ground = Places.Below(to, legs.Foot + Places.STEP * legs.Scale)
		if ground and Places.IsStraight(legs.Place, ground.Position, legs.Foot, legs.Scale) then
			table.insert(legs.Route, legs.Index, { Place = ground.Position, How = "walk", IsAside = true })
			return true
		end
	end
	return false
end

--- Whether there is room for its shoulders around a middle.
local function hasRoom(legs: Legs, middle: Vector3): boolean
	for _, way in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		if Rays.Cast(middle, way * SHOULDERS * legs.Scale) then
			return false
		end
	end
	-- Between those rays could be a corner.
	return not Places.IsInside(middle, legs.Scale)
end

--- Jumps over or onto something low right ahead, if there is room behind it. Returns false when that isn't possible.
local function hop(legs: Legs, way: Vector3): boolean
	local over = Vector3.new(0, JUMP * legs.Scale, 0)
	if Rays.Cast(legs.Place, over) then
		return false
	end
	for _, studs in { 3, 5.5 } do
		local to = legs.Place + way * studs * legs.Scale
		if Rays.Cast(legs.Place + over, to - legs.Place) then
			return false
		end
		-- That ray goes past the end of a wall which the body would go through.
		for _, along in { 0.5, 1.5 } do
			if Places.IsInside(legs.Place + over + way * along * legs.Scale, legs.Scale) then
				return false
			end
		end
		local ground = Places.Below(to + over, JUMP * legs.Scale + legs.Foot + Places.STEP)
		if ground and ground.Normal.Y > 0.8 and not Places.IsBad(ground) then
			local middle = ground.Position + Vector3.new(0, legs.Foot, 0)
			if
				middle.Y - legs.Place.Y < JUMP * legs.Scale - 1
				and not Places.IsDeadly(ground.Position)
				and hasRoom(legs, middle)
			then
				-- What is in the way counts too, or its legs would go through it.
				local between = legs.Place + way * math.min(ROOM + 0.4, studs / 2) * legs.Scale
				local down = Vector3.new(0, -JUMP * legs.Scale - legs.Foot, 0)
				local top = Rays.CastWide(between + over, SHOULDER * legs.Scale, down)
				leap(legs, middle, if top then top.Position.Y + legs.Foot - legs.Place.Y else nil)
				return true
			end
		end
	end
	return false
end

--- Jumps off an edge, to where it doesn't scrape down along it. Returns false if there is no such place.
local function hopOff(legs: Legs, way: Vector3): boolean
	local side = Vector3.new(-way.Z, 0, way.X)
	for _, out in { way, way + side, way - side, side, -side } do
		local reach = out.Unit * 3.2 * legs.Scale
		if not Rays.Cast(legs.Place, reach * 1.4) then
			local ground = Places.Below(legs.Place + reach, legs.Foot + HIGHEST_DROP * legs.Scale)
			local middle = if ground then ground.Position + Vector3.new(0, legs.Foot, 0) else nil
			if
				ground
				and middle
				and middle.Y < legs.Place.Y - 1
				and not Places.IsBad(ground)
				and hasRoom(legs, middle)
			then
				leap(legs, middle)
				return true
			end
		end
	end
	return false
end

--- Tries something against what is in the way. Returns "stuck" when nothing is left to try.
local function struggle(legs: Legs, way: Vector3): string?
	legs.BlockedFor = 0
	legs.Nearest, legs.NearestAt = math.huge, os.clock()
	legs.Tries += 1
	if legs.Tries <= MOST_TRIES then
		if legs.Tries == 1 and hop(legs, way) then
			return nil
		elseif sidestep(legs, way) then
			return nil
		end
	end
	Legs.Stop(legs)
	return "stuck"
end

--- Bends its way around whoever stands there. The second result is whether somebody is so near that it has to wait.
local function goAround(legs: Legs, way: Vector3): (Vector3, boolean)
	if os.clock() < legs.ThroughUntil then
		return way, false
	end
	local side = Vector3.new(-way.Z, 0, way.X)
	local bend, isClose = 0, false
	for _, other in legs.Others do
		local offset = other - legs.Place
		if math.abs(offset.Y) > 4 * legs.Scale then
			continue
		end
		local ahead, aside = offset:Dot(way), offset:Dot(side)
		if ahead > 0 and ahead < SEES * legs.Scale and math.abs(aside) < WIDE * legs.Scale then
			-- Two that meet both go to their right, so they get past each other.
			local sign = if aside > 0.3 then -1 else 1
			local near = 1 - ahead / (SEES * legs.Scale)
			bend += sign * (0.35 + near) * (1.15 - math.abs(aside) / (WIDE * legs.Scale))
			isClose = isClose or (ahead < CLOSE * legs.Scale and math.abs(aside) < 1.1 * legs.Scale)
		end
	end
	if bend == 0 then
		return way, false
	end
	local bent = (way + side * math.clamp(bend, -1.6, 1.6)).Unit
	-- Not into a wall or off an edge.
	local to = legs.Place + bent * 1.5 * legs.Scale
	if
		isWallAhead(legs, bent, 0.8, Places.KNEE, 0)
		or not Places.Below(to, legs.Foot + Places.STEP * legs.Scale)
	then
		return way, isClose
	end
	return bent, false
end

--- Whether it can cut the corner on its way to the next place.
local function isClearTo(legs: Legs, place: Vector3): boolean
	local offset = (place - legs.Place) * FLAT
	if offset.Magnitude < 0.1 then
		return true
	end
	local studs = math.min(offset.Magnitude, 4 * legs.Scale)
	return not isWallAhead(legs, offset.Unit, studs, Places.KNEE, 1.1)
		and not isWallAhead(legs, offset.Unit, studs, Places.KNEE, -1.1)
end

--- What its hips run into on a way, and how wide they are. Away from walls it looks as far to the sides as it may get off its line,
--- unless this is about one step only: what is so near already is left out of that, and the step may lead into it.
local function castHips(legs: Legs, way: Vector3, isStep: boolean?): (RaycastResult?, number)
	local hips = HIPS * legs.Scale
	if legs.ByWall <= 0 and not isStep then
		return Rays.CastWide(legs.Place, hips + OFF_LINE * 1.3, way), hips
	end
	local hit = Rays.CastWide(legs.Place, hips, way)
	if hit or not Rays.Has(1) then
		return hit, hips
	end
	-- What it touches already is left out of that.
	hips *= TOUCHING
	return Rays.CastWide(legs.Place, hips, way), hips
end

--- Whether its hips get through a step. Without a ray for that they don't.
local function isOpen(legs: Legs, move: Vector3): boolean
	if move.Magnitude < 1e-3 then
		return true
	elseif not Rays.Has(1) then
		return false
	end
	local hit = castHips(legs, move + move.Unit * 0.05, true)
	return not hit or hit.Normal.Y >= STEEP
end

--- Puts it on the ground a step further, which it goes up or down to.
local function moveTo(legs: Legs, x: number, height: number, z: number, delta: number): string?
	-- Whoever only gets on in fits and starts is in front of something too.
	legs.BlockedFor = math.max(legs.BlockedFor - delta / 4, 0)
	local rise = height + legs.Foot - legs.Place.Y
	local steps = math.max(STEPS, legs.Speed * 1.6) * delta
	legs.Place = Vector3.new(x, legs.Place.Y + math.clamp(rise, -steps, steps), z)
	return nil
end

--- Looks for the place in its lane beside the corner that comes next. It only does so once for each, also when a newer way leads
--- around the same one.
local function shape(legs: Legs, leg: Joins.Leg, next: Joins.Leg)
	local corner, after = legs.Corner, legs.After
	if
		corner
		and after
		and (corner - leg.Place).Magnitude < SAME
		and ((next.Place - after).Magnitude < SAME * 4 or (next.Place - corner):Dot(after - corner) > 0)
	then
		leg.Spot, leg.Comes, leg.Through = legs.Spot, legs.Comes, legs.Through
		return
	end
	local spot, comes, through = Lanes.Find(
		legs.Place - Vector3.new(0, legs.Foot, 0),
		leg.Place,
		next.Place,
		legs.Lane,
		legs.Width,
		legs.Scale
	)
	if spot then
		leg.Spot, leg.Comes, leg.Through = spot, comes, through
		legs.Comes, legs.Through = comes, through
		legs.Corner, legs.After, legs.Spot = leg.Place, next.Place, spot
	end
end

--- Where it passes a corner now, and whether it has. That is at its place beside it, but among many it isn't always in its lane. Then
--- it only goes back there little by little, because it would have to cross those of others, and passes wherever that leads.
local function aimAt(legs: Legs, leg: Joins.Leg): (Vector3, boolean)
	local spot, comes, through = leg.Spot, leg.Comes, leg.Through
	if not spot or not comes or not through then
		return spot or leg.Place, false
	end
	local out, off = (spot - leg.Place) * FLAT, (legs.Place - leg.Place) * FLAT
	local studs = out.Magnitude
	out = out.Unit
	-- Where a line on the way that everybody comes would lead it.
	local aside = (off.X * comes.Z - off.Z * comes.X) / (out.X * comes.Z - out.Z * comes.X)
	local on, along = off:Dot(through), off:Dot(out)
	local isPast = on >= 0 and on < PAST * legs.Scale and along > -0.5 and along < studs + PAST * 2
	if legs.BlockedFor > 0 then
		return spot, isPast
	end
	local most = off.Magnitude * CROSSES
	aside = math.clamp(aside + math.clamp(studs - aside, -most, most), 0, studs + PAST * 2)
	return leg.Place + out * aside + (spot - leg.Place) * Vector3.yAxis * (aside / studs), isPast
end

--- Studs that are free next to it or behind it, and never more than ASIDE. Which one of its Rooms that is comes first, and then
--- the way there. What it knows about them counts for a few studs in about the same direction.
local function roomOn(legs: Legs, side: number, way: Vector3): number
	local rooms = legs.Rooms
	if legs.RoomFor <= 0 then
		rooms[1], rooms[2], rooms[3], legs.RoomFor = -1, -1, -1, ASIDE_FOR
	end
	local room = rooms[side]
	if room < 0 then
		if not Rays.Has(1) then
			return 0
		end
		-- Narrower than its hips, or it wouldn't see what those touch.
		local narrow, more = HIPS * TOUCHING * legs.Scale, HIPS * (1 - TOUCHING) * legs.Scale + 0.05
		local hit = Rays.CastWide(legs.Place, narrow, way * (ASIDE * legs.Scale + more))
		room = if hit then math.max(hit.Distance - more, 0) else ASIDE * legs.Scale
		if hit then
			legs.ByWall = math.max(legs.ByWall, CAREFUL)
		end
		rooms[side] = room
	end
	return room
end

--- Goes so many studs to one of those sides, or as far as there is room, and returns how many that is.
local function useRoom(legs: Legs, side: number, way: Vector3, studs: number): number
	studs = math.min(studs, roomOn(legs, side, way))
	legs.Rooms[side] -= studs
	-- There is room for that where it comes from.
	local other = if side == 3 then nil else 3 - side
	if other and legs.Rooms[other] >= 0 then
		legs.Rooms[other] += studs
	end
	return studs
end

--- How far others push it to the side in a step, as far as there is room, and how far it steps back from them. That is never more
--- than a shuffle, and it goes on looking the way that it wants to go.
local function pushed(legs: Legs, way: Vector3, delta: number): (number, number)
	if legs.PushX == 0 and legs.PushZ == 0 then
		return 0, 0
	end
	if legs.RoomWay:Dot(way) < 0.95 then
		legs.RoomWay, legs.RoomFor = way, 0
	end
	local against = legs.PushX * way.X + legs.PushZ * way.Z
	local aside = (legs.PushZ * way.X - legs.PushX * way.Z) * PUSHES * delta
	local back = 0
	if against < -TOO_NEAR and legs.Speed < MOST_SHUFFLE then
		back = useRoom(legs, 3, -way, math.min(-against * SHUFFLES, MOST_SHUFFLE) * delta)
	end
	if math.abs(aside) < 0.02 then
		return 0, back
	end
	local sign = math.sign(aside)
	aside = useRoom(legs, if sign > 0 then 2 else 1, Vector3.new(-way.Z, 0, way.X) * sign, math.abs(aside))
	return aside * sign, back
end

--- Counts how long whoever walks in front of it lets it wait, and returns how fast it goes.
local function queue(legs: Legs, now: number, delta: number, wanted: number): number
	if legs.Most > 1.5 then
		legs.WaitsFor = math.max(legs.WaitsFor - delta, 0)
	else
		legs.WaitsFor += delta
		if legs.WaitsFor > WAITS then
			-- After a while it squeezes through, but not into others.
			legs.HurriesUntil, legs.WaitsFor = now + HURRIES, 0
		end
		-- That is no reason to give up.
		legs.NearestAt, legs.MarkAt = legs.NearestAt + delta, legs.MarkAt + delta
	end
	return math.min(wanted, legs.Most)
end

--- Whether it looks down in this step.
local function looksDown(legs: Legs, now: number): boolean
	if legs.Away > Legs.Within then
		return now - legs.SawAt > SELDOM and Rays.Has(1)
	end
	return (legs.Away < CLOSELY or not legs.IsLevel or legs.Unseen >= 2) and Rays.Has(1)
end

local function walkOn(legs: Legs, now: number, delta: number): string?
	local leg = legs.Route[legs.Index]
	if not leg then
		Legs.Stop(legs)
		return "arrived"
	end
	local scale = legs.Scale
	local nextLeg = legs.Route[legs.Index + 1]
	local isLast = nextLeg == nil
	if nextLeg and not leg.Spot and legs.Width > 0 and leg.How == "walk" and nextLeg.How == "walk" then
		shape(legs, leg, nextLeg)
	end
	local target, isThrough = aimAt(legs, leg)
	local middle = target + Vector3.new(0, legs.Foot, 0)
	local offset = (target - legs.Place) * FLAT
	local distance = offset.Magnitude

	if leg.How == "climb" then
		setMode(legs, "climbs")
		return nil
	elseif
		leg.How == "drop"
		and distance > 0.5
		and distance < DROPS_WITHIN * scale
		and hopOff(legs, offset.Unit)
	then
		legs.Index += 1
		return nil
	elseif leg.How == "jump" and distance > 0.5 and distance < FARTHEST_JUMP * scale then
		-- The place before was the one to jump from.
		legs.Index += 1
		leap(legs, middle)
		return nil
	end
	if (legs.Place - legs.Mark).Magnitude > MARKS * scale then
		legs.Mark, legs.MarkAt = legs.Place, now
	elseif now - legs.MarkAt > ON_THE_SPOT then
		-- Whatever it is, it doesn't get on.
		Legs.Stop(legs)
		return "stuck"
	end
	-- A place right next to a wall can't be reached, and doesn't have to. Others can have pushed it past one, too.
	local passed = if now - legs.NearestAt > NEAR_ENOUGH_AFTER then NEAR_ENOUGH else PASSED
	local isPast = not isLast
		and ((distance < PAST * scale and offset:Dot(target - legs.Start) <= 0) or isThrough)
	-- It has to be up on a step before it goes on to the next one, or it would cut the corner and end up beside them.
	local isUnder = middle.Y - legs.Place.Y > HALF_UP * scale
	if
		(isPast and not isUnder)
		or distance < (if isLast then REACHED else passed * scale)
			and (isLast or distance < REACHED or passed == NEAR_ENOUGH or (not isUnder and isClearTo(
				legs,
				(nextLeg :: Joins.Leg).Place
			)))
	then
		-- Right over or below it isn't there. One that is high above it means that it walks next to stairs instead of on them.
		local above = middle.Y - legs.Place.Y
		if above > OFF_WAY * scale or (isLast and above < -OFF_WAY * scale) then
			Legs.Stop(legs)
			return "stuck"
		end
		legs.Index += 1
		legs.Start = legs.Place
		legs.Nearest, legs.NearestAt = math.huge, now
		if not leg.IsAside then
			legs.Tries = 0
		end
		if isLast then
			Legs.Stop(legs)
			return "arrived"
		end
		return walkOn(legs, now, delta)
	end

	if distance < legs.Nearest - 0.3 then
		legs.Nearest, legs.NearestAt = distance, now
	end
	local way, mustWait = offset.Unit, false
	if #legs.Others > 0 then
		way, mustWait = goAround(legs, way)
	end
	if now - legs.NearestAt > NO_PROGRESS then
		if mustWait then
			Legs.Stop(legs)
			return "stuck"
		elseif not mustLook(TROUBLE) then
			legs.NearestAt += delta
			return nil
		end
		return struggle(legs, way)
	end

	-- It turns first and goes then, slower around corners and in the end.
	local angle = Legs.AngleOf(way)
	local left = turnBetween(legs.Facing, angle)
	legs.Facing += math.clamp(left * math.min(EASES * delta, 1), -TURNS * delta, TURNS * delta)
	legs.Towards = legs.Facing
	local wanted = legs.Pace * math.clamp(math.cos(left) * 1.2, 0.12, 1)
	if mustWait then
		wanted = 0
	elseif isLast then
		wanted = math.min(wanted, math.max(math.sqrt(2 * BRAKES * 0.5 * distance), 1.5))
	end
	local free = queue(legs, now, delta, wanted)
	local brakes = if free < wanted then STOPS else BRAKES
	legs.Speed += math.clamp(free - legs.Speed, -brakes * delta, ACCELERATION * delta)
	Apart.SetWay(Legs.Grid, legs.Id, way.X, way.Z, legs.Speed, Legs.Tick)
	local aside, back = pushed(legs, way, delta)
	local studs = math.min(legs.Speed * delta, distance) - back
	if math.abs(studs) + math.abs(aside) < 1e-3 then
		return nil
	end
	legs.RoomFor -= math.abs(studs)

	-- Walls: as far ahead as it doesn't know yet, at the knee and at the head in turns.
	legs.Turn += 1
	local isNear = legs.Away <= Legs.Within
	local room = ROOM * scale
	-- What it knows is about one line, and it may be a little off that at the end.
	local turned = math.abs(way.X * legs.FreeWay.Z - way.Z * legs.FreeWay.X)
	local most = if legs.ByWall > 0 then OFF_LINE_BY_WALL else OFF_LINE
	if turned * legs.Free + legs.OffLine + math.abs(aside) > most or way:Dot(legs.FreeWay) <= 0 then
		legs.Free = 0
	end
	local isAlong = false
	if legs.Free < studs and Rays.Has(1) then
		local reach = math.min(if isNear then AHEAD else FAR_AHEAD, distance) + room
		local right = Vector3.new(-way.Z, 0, way.X)
		legs.FreeWay, legs.OffLine, legs.Free = way, 0, reach - room
		-- Its hips always, and in turns one knee and the head. Those far from people do that less often.
		local third, knee = legs.Turn % 3, if legs.Turn % 2 == 0 then 1 else -1
		local hit: RaycastResult?, normal, side, off = nil, -way, 0, room
		for _, look in { 2, knee, 0 } do
			local isTurn = look == 2 or (look == 0 and third == 0) or (look ~= 0 and (isNear or third == 1))
			if not isTurn or not Rays.Has(1) then
				continue
			end
			if look == 2 then
				-- Rays miss corners, so something as wide as that goes there. Steps are below it.
				local corner, hips = castHips(legs, way * reach)
				if corner and corner.Normal.Y < STEEP then
					local to = (corner.Position - legs.Place) * FLAT
					local on, beside = to:Dot(way), math.abs(to.X * way.Z - to.Z * way.X)
					-- Until it is past that. Beside it a cast as wide as this one doesn't see it any more.
					legs.ByWall = math.max(legs.ByWall, math.max(on, 0) + CAREFUL)
					if beside >= hips then
						-- It gets past that, but has a closer look there.
						legs.Free = math.min(legs.Free, math.max(on, studs))
						continue
					end
					local open = on - math.sqrt(hips * hips - beside * beside) - 0.05
					if open < legs.Free then
						local away = (legs.Place + way * corner.Distance - corner.Position) * FLAT
						away = if away.Magnitude > 0.01 then away.Unit else -way
						legs.Free, hit, normal, side, off = open, corner, away, 0, -to:Dot(away)
					end
				end
				continue
			end
			local eyes = legs.Place
				+ Vector3.new(0, (if look == 0 then Places.HEAD else Places.KNEE) * scale, 0)
			local ahead, shoulder = way * reach, right * look * SHOULDER * scale
			local beside = if look == 0 then -1 else legs.Rooms[if look > 0 then 2 else 1]
			if legs.ByWall > 0 or (beside >= 0 and beside < TIGHT) then
				-- That shoulder may be in a wall already, where rays see nothing.
				ahead += shoulder
			else
				eyes += shoulder
			end
			local wall = Rays.Cast(eyes, ahead)
			if not wall or wall.Normal.Y >= STEEP then
				continue
			end
			local away = wall.Normal * FLAT
			away = if away.Magnitude > 0.01 then away.Unit else -way
			-- How far its middle is from that wall, and how far it can go until that is too near.
			local fromIt = (legs.Place - wall.Position):Dot(away)
			local open = (fromIt - room) / math.max(-way:Dot(away), 0.05)
			if open < legs.Free then
				legs.Free, hit, normal, side, off = open, wall, away, look, fromIt
			end
		end
		if hit then
			legs.ByWall = math.max(legs.ByWall, CAREFUL)
			if legs.Free < studs then
				legs.Free = 0
				-- Along it, as long as that still is about the right way.
				local along = way - normal * way:Dot(normal)
				if side ~= 0 and along.Magnitude < 0.35 and legs.BlockedFor < BLOCKED * 0.6 then
					-- Only that shoulder may be in the way, as at the edge of a door.
					legs.BlockedFor += delta
					legs.Speed *= 0.5
					legs.RoomFor = 0
					local step = useRoom(legs, if side < 0 then 2 else 1, right * -side, SIDEWAYS * delta)
					-- Along that, and not nearer to it.
					local sideways = right * -side
					local move = (sideways - normal * math.min(sideways:Dot(normal) - 0.12, 0)) * step
					if step > 0.01 and isOpen(legs, move) then
						legs.Place += move
					end
					return nil
				elseif
					hit.Distance < 0.05
					or along.Magnitude < 0.35
					or not mustLook(1)
					or isWallAhead(legs, along.Unit, studs, Places.KNEE, 0)
				then
					legs.Speed = 0
					legs.BlockedFor += delta
					return if legs.BlockedFor > BLOCKED and mustLook(TROUBLE)
						then struggle(legs, way)
						else nil
				end
				-- And a little away from it, or it would scrape along.
				way = (along.Unit + normal * (if off < room then 0.3 else 0.05)).Unit
				studs *= along.Magnitude
				aside, isAlong = 0, true
			end
		end
	end
	if legs.Free < studs and (legs.ByWall > 0 or legs.Free < -BLINDLY) and not Rays.Has(1) then
		-- There is no ray left to see how near the next wall is. It looks in the next step.
		studs, aside = math.min(studs, math.max(legs.Free, 0)), 0
	end
	legs.Free -= studs
	if (legs.ByWall > 0 and (isAlong or aside ~= 0)) or math.abs(aside) > FAR_ASIDE then
		-- What it knows is about other ways than this one, so its hips go there first.
		if aside ~= 0 and not isOpen(legs, way * studs + Vector3.new(-way.Z, 0, way.X) * aside) then
			aside = 0
		end
		if isAlong and aside == 0 and not isOpen(legs, way * studs) then
			legs.Speed = 0
			legs.BlockedFor += delta
			return if legs.BlockedFor > BLOCKED and mustLook(TROUBLE) then struggle(legs, way) else nil
		end
	end

	-- Only now, because this step was still next to the wall.
	legs.ByWall = math.max(legs.ByWall - math.abs(studs), 0)
	-- Also when it has just looked, because that was along the line that it leaves now.
	legs.OffLine += math.abs(aside)
	if math.abs(aside) > OFF_LINE then
		-- It is where it hasn't looked. The next look is as wide as its hips, because a wider one may touch a wall there already.
		legs.ByWall = math.max(legs.ByWall, 0.01)
	end

	-- Up or down as its way does, unless it looks.
	local next = legs.Place + way * studs + Vector3.new(-way.Z, 0, way.X) * aside
	legs.Unseen += 1
	if not looksDown(legs, now) then
		local rise = (target.Y - (legs.Place.Y - legs.Foot)) * math.min(studs / distance, 1)
		return moveTo(legs, next.X, legs.Place.Y - legs.Foot + rise, next.Z, delta)
	end
	legs.Unseen, legs.SawAt = 0, now
	local knee = Vector3.new(0, Places.KNEE * scale, 0)
	local reach = legs.Foot + (Places.KNEE + Places.STEP) * scale
	local ground = Places.Below(next + knee, reach)
	if not ground and aside ~= 0 then
		-- Others don't push it off an edge.
		next = legs.Place + way * studs
		ground = Places.Below(next + knee, reach)
	end
	if not ground then
		if nextLeg and nextLeg.How == "climb" and distance < TO_LADDER * scale then
			-- The top of a ladder is beside the roof that it leads to.
			leap(legs, middle)
			return nil
		end
		local below = Places.Below(next, legs.Foot + HIGHEST_DROP * scale)
		if below and middle.Y < legs.Place.Y - 1.5 and not Places.IsBad(below) then
			if not hopOff(legs, way) then
				fall(legs, way * math.max(legs.Speed, 6) * 0.8, 0)
			end
			return nil
		elseif not below and not Places.Below(legs.Place + knee, reach) then
			-- What it was on is gone.
			fall(legs, Vector3.zero, 0)
			return nil
		end
		legs.Speed = 0
		legs.BlockedFor += delta
		return if legs.BlockedFor > BLOCKED and mustLook(TROUBLE) then struggle(legs, way) else nil
	end
	local rise = ground.Position.Y + legs.Foot - legs.Place.Y
	local isBad = Places.IsBad(ground) or ground.Normal.Y < STEEP
	if isBad then
		-- Whoever stands in it already may leave.
		local here = Places.Below(legs.Place + knee, reach)
		isBad = here ~= nil and not Places.IsBad(here)
	end
	if rise > Places.STEP * scale or isBad then
		legs.Speed = 0
		legs.BlockedFor += delta
		return if legs.BlockedFor > BLOCKED and mustLook(TROUBLE) then struggle(legs, way) else nil
	end
	legs.IsLevel = math.abs(rise) < 0.05 and ground.Normal.Y > 0.999
	return moveTo(legs, next.X, ground.Position.Y, next.Z, delta)
end

local function climbOn(legs: Legs, delta: number): string?
	local leg = legs.Route[legs.Index]
	if not leg or leg.How ~= "climb" then
		return land(legs)
	end
	local to = leg.Place + Vector3.new(0, legs.Foot, 0)
	local offset = to - legs.Place
	local flat = offset * FLAT
	if flat.Magnitude > 0.4 then
		legs.Facing += turnBetween(legs.Facing, Legs.AngleOf(flat)) * math.min(EASES * delta, 1)
		legs.Towards = legs.Facing
	end
	-- Up first, or it would go through the edge that it climbs onto.
	local way = if offset.Y > 0.2
		then Vector3.new(0, offset.Y, 0)
		elseif flat.Magnitude > 0.1 then flat
		else offset
	legs.Speed = CLIMBS
	local studs = CLIMBS * delta
	if offset.Magnitude <= studs + 0.1 then
		legs.Place = to
		legs.Index += 1
		local next = legs.Route[legs.Index]
		if not next or next.How ~= "climb" then
			return land(legs)
		end
	else
		legs.Place += way.Unit * math.min(studs, way.Magnitude)
	end
	return nil
end

local function slideOn(legs: Legs, now: number): string?
	local glide = legs.Glide :: Glide
	local share = math.clamp((now - glide.Since) / glide.Takes, 0, 1)
	local eased = share * share * (3 - 2 * share)
	legs.Place = glide.From:Lerp(glide.To, eased)
	legs.Facing = glide.FromFacing + turnBetween(glide.FromFacing, glide.Facing) * eased
	legs.Towards = legs.Facing
	if share == 1 then
		legs.Glide = nil
		setMode(legs, "stands")
		-- A seat holds it, whatever is below.
		legs.LookedAt = if glide.IsOntoSeat then math.huge else 0
		return "arrived"
	end
	return nil
end

--- Turns to where it should look, and falls when the ground is gone.
local function stand(legs: Legs, now: number, delta: number)
	local left = turnBetween(legs.Facing, legs.Towards)
	if math.abs(left) > 0.01 then
		legs.Facing += math.clamp(left * math.min(EASES * 0.6 * delta, 1), -TURNS * delta, TURNS * delta)
	end
	-- Not all of them in the same step.
	local pause = if legs.Away < CLOSELY then LOOKS else LOOKS_FAR
	if now - legs.LookedAt <= pause * (0.8 + legs.Id * 0.618 % 0.4) then
		return
	elseif not (if legs.LookedAt > 0 then Rays.Has(1) else mustLook(1)) then
		return
	end
	local place, foot = legs.Place, legs.Foot
	legs.LookedAt = now
	local knee = Places.KNEE * legs.Scale
	local ground = Places.Below(place + Vector3.new(0, knee, 0), foot + knee + 0.6)
	if not ground then
		fall(legs, Vector3.zero, 0)
	else
		local middle = ground.Position.Y + foot
		if math.abs(middle - place.Y) > 0.02 then
			-- What it stands on moves.
			legs.Place = Vector3.new(place.X, middle, place.Z)
		end
	end
end

--- Seconds between two steps of one that is so many studs from people. Devices hear of those far away less often as well.
function Legs.PauseOf(away: number): number
	return if away < SELDOM_FROM[1]
		then 0
		elseif away < SELDOM_FROM[2] then 0.2
		elseif away < ALONE then 0.3
		else 0.5
end

--- Moves it on by some seconds. Only while nothing else has it.
function Legs.Step(legs: Legs, now: number, delta: number): string?
	local news: string? = nil
	local before = legs.Place
	if legs.Mode == "stands" then
		stand(legs, now, delta)
		if legs.Place == before then
			return nil
		end
	else
		local longest = if legs.Mode == "walks"
			then math.max(LONGEST, Legs.PauseOf(legs.Away))
			elseif Rays.Has(1) then LONGEST_FLYING
			else LONGEST
		local steps = math.clamp(math.ceil(delta / longest - 0.01), 1, MOST_STEPS)
		local part = delta / steps
		if legs.Mode == "walks" then
			local leg = legs.Route[legs.Index]
			local way = if leg then ((leg.Spot or leg.Place) - before) * FLAT else Vector3.zero
			way = if way.Magnitude > 0.01 then way.Unit else Vector3.zero
			legs.PushX, legs.PushZ, legs.Most = Apart.Feel(
				Legs.Grid,
				legs.Id,
				APART * legs.Scale,
				(if os.clock() < legs.HurriesUntil then SQUEEZES else KEEPS) * legs.Scale,
				way.X,
				way.Z,
				Legs.Tick,
				delta
			)
		end
		for _ = 1, steps do
			if legs.Mode == "walks" then
				news = walkOn(legs, now, part) or news
			elseif legs.Mode == "jumps" or legs.Mode == "falls" then
				news = flyOn(legs, part) or news
			elseif legs.Mode == "climbs" then
				news = climbOn(legs, part) or news
			elseif legs.Mode == "glides" then
				news = slideOn(legs, now) or news
			else
				break
			end
		end
	end
	local place = legs.Place
	Apart.Set(Legs.Grid, legs.Id, place.X, place.Z, place.Y)
	return news
end

return Legs
