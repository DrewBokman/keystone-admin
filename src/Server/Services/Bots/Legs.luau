--!strict
--[[
	Carries a bot along a way: step by step over the ground, around whoever stands there, up stairs, over edges and up trusses.

	Nothing pushes it and it pushes nobody. Humanoids would walk by themselves, but only with bodies that collide, and those can
	lock people in or shove them. So every step is worked out here with a few rays, in front of walls and over ground, and given
	to Copies.Walk. That also means that a bot can never be anywhere that wasn't looked at first.

	Step says what happened: "arrived", "stuck" when something is in the way that it couldn't get around, or "lost" when it fell
	where no ground is.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Copies = require(Server.Services.Copies)
local Places = require(script.Parent.Places)
local Readings = require(Server.Services.Readings)
local Routes = require(script.Parent.Routes)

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
	Copy: Copies.Copy,
	Scale: number,
	--- Studs from its middle to the ground.
	Foot: number,
	Place: Vector3,
	--- The way that it faces, as the angle around Y, and the one that it turns to while it stands.
	Facing: number,
	Towards: number,
	Mode: Mode,
	Route: { Routes.Leg },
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
	--- Until when it walks on although somebody stands there.
	ThroughUntil: number,
	--- When it began to stand, and when it last looked whether there still is ground.
	StillSince: number,
	LookedAt: number,
	--- Which rays are next.
	Turn: number,
}

local Legs = {}

local FLAT = Vector3.new(1, 0, 1)
--- The longest step in seconds. After a pause of the server it takes several.
local LONGEST, MOST_STEPS = 1 / 30, 6
--- Studs per second that it gets faster and slower, in a second.
local ACCELERATION, BRAKES = 34, 42
--- How fast it turns, in radians per second and as the share of what is left.
local TURNS, EASES = 9, 9
--- Studs in front of a wall.
local ROOM = 1.3
--- Studs from its middle to the side in which no wall should be.
local SHOULDERS = 1.2
--- The same for its shoulder while it walks, and studs per second that it steps to the side when that isn't free.
local SHOULDER, SIDEWAYS = 0.9, 9
--- Studs around its middle that never get into a wall.
local HIPS = 0.7
--- Studs per second from which on it runs.
local RUNS = 12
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
--- Seconds that it stands before it is anchored, and between looks at the ground below it then.
local RESTS_AFTER, LOOKS = 1.5, 0.5
--- Studs over the depth in which Roblox destroys everything, and seconds after which one that falls won't land any more. Some
--- experiences put that depth very far down.
local DEPTH, LONGEST_FALL = 25, 8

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
	legs.Mode = mode
	if mode == "stands" then
		legs.Speed = 0
		legs.StillSince = os.clock()
	end
end

function Legs.new(copy: Copies.Copy): Legs
	local legs: Legs = {
		Copy = copy,
		Scale = copy.Scale,
		Foot = copy.Foot,
		Place = Vector3.zero,
		Facing = 0,
		Towards = 0,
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
		ThroughUntil = 0,
		StillSince = 0,
		LookedAt = 0,
		Turn = 0,
	}
	Legs.Reset(legs)
	return legs
end

--- Begins anew from where its body is, for after something else had it.
function Legs.Reset(legs: Legs)
	local root = legs.Copy.Parts.Root
	legs.Place = root.Position
	local look = root.CFrame.LookVector * FLAT
	legs.Facing = if look.Magnitude > 0.1 then Legs.AngleOf(look) else legs.Facing
	legs.Towards = legs.Facing
	legs.Leap, legs.Glide = nil, nil
	legs.Route, legs.Index = {}, 1
	-- It may hang in the air by now.
	legs.LookedAt = 0
	setMode(legs, "stands")
end

--- Whether it is on its feet, so that it can begin something else.
function Legs.IsFree(legs: Legs): boolean
	return legs.Mode == "stands" or legs.Mode == "walks"
end

--- Sends it along a way. In the air it lands first.
function Legs.Go(legs: Legs, route: { Routes.Leg }, pace: number)
	legs.Route, legs.Index = route, 1
	legs.Pace = pace
	legs.Nearest, legs.NearestAt = math.huge, os.clock()
	legs.Tries, legs.BlockedFor = 0, 0
	legs.Mark, legs.MarkAt = legs.Place, os.clock()
	if legs.Mode == "stands" then
		legs.Mode = "walks"
	end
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
	setMode(legs, "falls")
end

--- It is on its feet again. Returns "arrived" when that was the end of its way.
local function land(legs: Legs): string?
	legs.Leap = nil
	legs.Nearest, legs.NearestAt = math.huge, os.clock()
	-- It has a look at what it stands on soon.
	legs.LookedAt = 0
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
	local hit = Workspace:Raycast(
		legs.Place + Vector3.new(0, up * legs.Scale, 0),
		way * (studs + ROOM * legs.Scale) + side,
		Readings.SolidParams()
	)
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
		if up < 0 and isWallAhead(legs, way, legs.Speed * delta, Places.KNEE, 0) then
			fall(legs, Vector3.zero, up)
			return nil
		end
		local height = jump.Up * time - jump.Gravity * time * time / 2
		local share = math.clamp((time - jump.Goes) / (jump.Comes - jump.Goes), 0, 1)
		legs.Place = jump.From + flat * share + Vector3.new(0, height, 0)
		return nil
	end
	legs.Up -= math.max(Workspace.Gravity, LEAST_GRAVITY) * delta
	local down = math.max(-legs.Up * delta, 0)
	local aside = legs.Drift * delta
	if aside.Magnitude > 0.01 and isWallAhead(legs, aside.Unit, aside.Magnitude, Places.KNEE, 0) then
		legs.Drift, aside = Vector3.zero, Vector3.zero
	end
	local place = legs.Place + aside
	local ground = if legs.Up <= 0 then Places.Below(place, legs.Foot + down) else nil
	if ground then
		legs.Place = Vector3.new(place.X, ground.Position.Y + legs.Foot, place.Z)
		return land(legs)
	end
	legs.Place = place + Vector3.new(0, legs.Up * delta, 0)
	legs.FallsFor += delta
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
		if Workspace:Raycast(middle, way * SHOULDERS * legs.Scale, Readings.SolidParams()) then
			return false
		end
	end
	-- Between those rays could be a corner.
	return not Places.IsInside(middle, legs.Scale)
end

--- Jumps over or onto something low right ahead, if there is room behind it. Returns false when that isn't possible.
local function hop(legs: Legs, way: Vector3): boolean
	local params = Readings.SolidParams()
	local over = Vector3.new(0, JUMP * legs.Scale, 0)
	if Workspace:Raycast(legs.Place, over, params) then
		return false
	end
	for _, studs in { 3, 5.5 } do
		local to = legs.Place + way * studs * legs.Scale
		if Workspace:Raycast(legs.Place + over, to - legs.Place, params) then
			return false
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
				local top = Workspace:Spherecast(between + over, SHOULDER * legs.Scale, down, params)
				leap(legs, middle, if top then top.Position.Y + legs.Foot - legs.Place.Y else nil)
				return true
			end
		end
	end
	return false
end

--- Jumps off an edge, to where it doesn't scrape down along it.
local function hopOff(legs: Legs, way: Vector3)
	local side = Vector3.new(-way.Z, 0, way.X)
	for _, out in { way, way + side, way - side, side, -side } do
		local reach = out.Unit * 3.2 * legs.Scale
		if not Workspace:Raycast(legs.Place, reach * 1.4, Readings.SolidParams()) then
			local ground = Places.Below(legs.Place + reach, legs.Foot + HIGHEST_DROP * legs.Scale)
			local middle = if ground then ground.Position + Vector3.new(0, legs.Foot, 0) else nil
			if ground and middle and not Places.IsBad(ground) and hasRoom(legs, middle) then
				leap(legs, middle)
				return
			end
		end
	end
	fall(legs, way * math.max(legs.Speed, 6) * 0.8, 0)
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

local function walkOn(legs: Legs, now: number, delta: number): string?
	local leg = legs.Route[legs.Index]
	if not leg then
		Legs.Stop(legs)
		return "arrived"
	end
	local scale = legs.Scale
	local isLast = legs.Route[legs.Index + 1] == nil
	local middle = leg.Place + Vector3.new(0, legs.Foot, 0)
	local offset = (leg.Place - legs.Place) * FLAT
	local distance = offset.Magnitude

	if leg.How == "climb" then
		legs.Mode = "climbs"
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
	-- A place right next to a wall can't be reached, and doesn't have to.
	local passed = if now - legs.NearestAt > NEAR_ENOUGH_AFTER then NEAR_ENOUGH else PASSED
	-- It has to be up on a step before it goes on to the next one, or it would cut the corner and end up beside them.
	local isUnder = middle.Y - legs.Place.Y > HALF_UP * scale
	if
		distance < (if isLast then REACHED else passed * scale)
		and (
			isLast
			or distance < REACHED
			or passed == NEAR_ENOUGH
			or (not isUnder and isClearTo(legs, legs.Route[legs.Index + 1].Place))
		)
	then
		-- Right over or below it isn't there. One that is high above it means that it walks next to stairs instead of on them.
		local above = middle.Y - legs.Place.Y
		if above > OFF_WAY * scale or (isLast and above < -OFF_WAY * scale) then
			Legs.Stop(legs)
			return "stuck"
		end
		legs.Index += 1
		legs.Nearest, legs.NearestAt = math.huge, now
		if not leg.IsAside then
			legs.Tries = 0
		end
		if isLast then
			Legs.Stop(legs)
			return "arrived"
		end
		return nil
	end

	if distance < legs.Nearest - 0.3 then
		legs.Nearest, legs.NearestAt = distance, now
	end
	local way, mustWait = goAround(legs, offset.Unit)
	if now - legs.NearestAt > NO_PROGRESS then
		if mustWait then
			Legs.Stop(legs)
			return "stuck"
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
	legs.Speed += math.clamp(wanted - legs.Speed, -BRAKES * delta, ACCELERATION * delta)
	local studs = math.min(legs.Speed * delta, distance)
	if studs < 1e-4 then
		return nil
	end

	-- Walls: one ray at the shoulders, left and right in turns, and one at the head.
	legs.Turn += 1
	local sign = if legs.Turn % 2 == 0 then 1 else -1
	local wall = isWallAhead(legs, way, studs, if legs.Turn % 4 < 2 then Places.HEAD else Places.KNEE, 0)
	local shoulder = if wall then nil else isWallAhead(legs, way, studs, Places.KNEE, sign * SHOULDER)
	if shoulder then
		-- Only a shoulder is in the way, so it goes past it on the other side.
		local free = Vector3.new(-way.Z, 0, way.X) * -sign
		if isWallAhead(legs, free, studs, Places.KNEE, 0) then
			wall = shoulder
		else
			way = (way * 0.35 + free).Unit
			studs = math.min(studs, SIDEWAYS * scale * delta)
		end
	end
	if wall then
		-- Along it, as long as that still is about the right way.
		local normal = wall.Normal * FLAT
		normal = if normal.Magnitude > 0.01 then normal.Unit else -way
		local along = way - normal * way:Dot(normal)
		if along.Magnitude < 0.35 or isWallAhead(legs, along.Unit, studs, Places.KNEE, 0) then
			legs.Speed = 0
			legs.BlockedFor += delta
			return if legs.BlockedFor > BLOCKED then struggle(legs, way) else nil
		end
		-- And a little away from it, or it would scrape along.
		way = (along.Unit + normal * 0.12).Unit
		studs *= along.Magnitude
	end

	-- Around corners its shoulders keep off the wall too. Whoever runs has to look ahead for that.
	local side = Vector3.new(-way.Z, 0, way.X) * (if legs.Turn % 2 == 0 then 1 else -1)
	local beside = Workspace:Raycast(
		legs.Place + Vector3.new(0, Places.KNEE * scale, 0),
		(if legs.Turn % 4 < 2 and legs.Speed < RUNS * scale then side else (side + way).Unit)
			* SHOULDERS
			* scale,
		Readings.SolidParams()
	)
	if beside and beside.Normal.Y < STEEP then
		-- The nearer, the more.
		way = (way - side * (0.7 + math.max(SHOULDER - beside.Distance / scale, 0) * 1.5)).Unit
	end

	-- Corners are between those rays, so something as wide as its hips goes first. Steps are below that.
	local corner =
		Workspace:Spherecast(legs.Place, HIPS * scale, way * (studs + 0.05), Readings.SolidParams())
	if corner and corner.Normal.Y < STEEP then
		legs.Speed = 0
		legs.BlockedFor += delta
		return if legs.BlockedFor > BLOCKED then struggle(legs, way) else nil
	end

	-- Ground: nothing goes where there is none.
	local next = legs.Place + way * studs
	local knee = Vector3.new(0, Places.KNEE * scale, 0)
	local reach = legs.Foot + (Places.KNEE + Places.STEP) * scale
	local ground = Places.Below(next + knee, reach)
	if not ground then
		local after = legs.Route[legs.Index + 1]
		if after and after.How == "climb" and distance < TO_LADDER * scale then
			-- The top of a ladder is beside the roof that it leads to.
			leap(legs, middle)
			return nil
		end
		local below = Places.Below(next, legs.Foot + HIGHEST_DROP * scale)
		if below and middle.Y < legs.Place.Y - 1.5 and not Places.IsBad(below) then
			hopOff(legs, way)
			return nil
		end
		legs.Speed = 0
		legs.BlockedFor += delta
		return if legs.BlockedFor > BLOCKED then struggle(legs, way) else nil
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
		return if legs.BlockedFor > BLOCKED then struggle(legs, way) else nil
	end
	-- Whoever only gets on in fits and starts is in front of something too.
	legs.BlockedFor = math.max(legs.BlockedFor - delta / 4, 0)
	local steps = math.max(STEPS, legs.Speed * 1.6) * delta
	legs.Place = Vector3.new(next.X, legs.Place.Y + math.clamp(rise, -steps, steps), next.Z)
	return nil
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

--- Turns to where it should look, and falls when the ground is gone. Returns whether anything is left to do.
local function stand(legs: Legs, now: number, delta: number): boolean
	local left = turnBetween(legs.Facing, legs.Towards)
	if math.abs(left) > 0.01 then
		legs.Facing += math.clamp(left * math.min(EASES * 0.6 * delta, 1), -TURNS * delta, TURNS * delta)
		legs.StillSince = now
	end
	if now - legs.LookedAt > LOOKS then
		legs.LookedAt = now
		local knee = Places.KNEE * legs.Scale
		local ground = Places.Below(legs.Place + Vector3.new(0, knee, 0), legs.Foot + knee + 0.6)
		if not ground then
			fall(legs, Vector3.zero, 0)
		else
			local height = ground.Position.Y + legs.Foot
			if math.abs(height - legs.Place.Y) > 0.02 then
				-- What it stands on moves.
				legs.Place = Vector3.new(legs.Place.X, height, legs.Place.Z)
				legs.StillSince = now
			end
		end
	end
	return now - legs.StillSince < RESTS_AFTER
end

--- Moves it on by some seconds and tells its body. Call it before every step of the physics, only while nothing else has it.
function Legs.Step(legs: Legs, now: number, delta: number): string?
	local news: string? = nil
	local steps = math.clamp(math.ceil(delta / LONGEST - 0.01), 1, MOST_STEPS)
	local part = math.min(delta / steps, LONGEST)
	for _ = 1, steps do
		if legs.Mode == "walks" then
			news = walkOn(legs, now, part) or news
		elseif legs.Mode == "jumps" or legs.Mode == "falls" then
			news = flyOn(legs, part) or news
		elseif legs.Mode == "climbs" then
			news = climbOn(legs, part) or news
		elseif legs.Mode == "glides" then
			news = slideOn(legs, now) or news
		elseif not stand(legs, now, part) then
			Copies.Rest(legs.Copy)
			return news
		end
	end
	Copies.Walk(legs.Copy, legs.Place, legs.Facing)
	return news
end

return Legs
