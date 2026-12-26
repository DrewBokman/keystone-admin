--!strict
--[[
	The flight of a camera through a few points, for ;film: what a film is, whether one that a device sent makes sense, and
	where the camera is at each moment.

		local film, problem = FilmPath.Check(anything)      -- a clean copy, or why not
		local path = FilmPath.New(film)
		local frame, fov = path.At(1.5)                     -- seconds since it began

	The way is a curve through every point that never swings out far. How fast the camera goes along it is worked out on its
	own, so neither the way nor the speed has a kink anywhere. Directions are turned as up and down, around and tilt, each
	of them the short way and never beyond its two points: the picture can't turn upside down between them.

	At some points the camera has to do something else all of a sudden, such as going back, or turning where it stands after
	it has flown there. It slows down before those and gets going again after them, the more the sharper they are, also at
	even speed. Otherwise each of them would be a jerk.

	Points are plain numbers, because that is how they are saved. When a film goes along with somebody, they are meant from
	where that person is, see Along.
]]

export type Point = {
	X: number,
	Y: number,
	Z: number,
	--- Degrees: up and down, around, and tilt.
	Pitch: number,
	Yaw: number,
	Roll: number,
	Fov: number,
	--- Seconds from here to the next point, and seconds that the camera rests here first.
	Time: number,
	Hold: number,
}

export type Film = {
	Points: { Point },
	--- Whether the camera goes equally fast all the way, instead of taking the time of each point.
	Even: boolean,
	--- Whether it gets going and comes to rest gently.
	Ease: boolean,
	--- Whether it goes on from the last point to the first.
	Loop: boolean,
	--- 2 is twice as fast.
	Speed: number,
	--- As if somebody held the camera.
	Handheld: boolean,
	--- Black bars, a 3-2-1 before it begins, and nothing on the screen but the picture.
	Bars: boolean,
	Count: boolean,
	Clean: boolean,
	--- Whether it always looks at somebody, and whether it goes where they go.
	Aim: boolean,
	Along: boolean,
}

export type Path = {
	--- Seconds that it takes, at the speed of the film.
	Length: number,
	--- When the camera gets to each point.
	Times: { number },
	--- Where the camera is, and its field of view. After the end it stays at the last point, unless the film goes on.
	At: (seconds: number) -> (CFrame, number),
	--- Places along the way, for drawing it: about this many between two points.
	Trace: (steps: number) -> { Vector3 },
}

local FilmPath = {}

FilmPath.MAX_POINTS = 40
FilmPath.MIN_TIME, FilmPath.MAX_TIME = 0.1, 60
FilmPath.MAX_HOLD = 30
FilmPath.MIN_SPEED, FilmPath.MAX_SPEED = 0.25, 4
FilmPath.MIN_FOV, FilmPath.MAX_FOV = 10, 100
--- Seconds of the longest film that is shown to others.
FilmPath.LONGEST_SHOW = 120

--- Studs from the middle of the world, or from whom it goes along with.
local FARTHEST, FARTHEST_ALONG = 50000, 500
--- Up and down stops right before straight, where around loses its meaning.
local STEEPEST = 89
--- Turning by one radian, and changing the field of view by one degree, counts as this many studs. It decides how fast
--- the camera turns where it hardly moves.
local TURN_STUDS, FOV_STUDS = 12, 0.3
--- Pieces that each stretch between two points is measured in.
local PIECES = 64
--- Seconds of getting going at even speed, and the part of a stretch that takes at most.
local RAMP, RAMP_SHARE = 1.5, 0.35
--- What a stretch without any way counts as.
local TINY = 1e-4
--- Two points closer than this many studs are the same place, so the camera only turns there.
local SAME = 0.05
--- Seconds before and after a point that are compared to see how sharp it is.
local LOOK = 0.3
--- How much the camera goes on as before after a point, from 1 for straight on to -1 for back: from GOES on it isn't
--- slowed down there, and up to STOPS it comes to a stop.
local GOES, STOPS = 0.8, 0.15
--- Seconds of slowing down at even speed, and the part of the way to the next such point that takes at most.
local SLOWS, SLOWS_SHARE = 0.8, 0.4

local SWITCHES = { "Even", "Ease", "Loop", "Handheld", "Bars", "Count", "Clean", "Aim", "Along" }

--- A film without any points, as it starts out.
function FilmPath.Empty(): Film
	return {
		Points = {},
		Even = false,
		Ease = true,
		Loop = false,
		Speed = 1,
		Handheld = false,
		Bars = true,
		Count = true,
		Clean = true,
		Aim = false,
		Along = false,
	}
end

--- A number within its limits, or nil when it isn't one.
local function number(value: unknown, min: number, max: number): number?
	if type(value) ~= "number" or value ~= value or value < min or value > max then
		return nil
	end
	-- Enough for a camera, and a tenth of the characters to save.
	return math.round(value * 1000) / 1000
end

local function checkPoint(raw: unknown, farthest: number): Point?
	if type(raw) ~= "table" then
		return nil
	end
	local given = raw :: any
	local x = number(given.X, -farthest, farthest)
	local y = number(given.Y, -farthest, farthest)
	local z = number(given.Z, -farthest, farthest)
	local pitch, yaw = number(given.Pitch, -90, 90), number(given.Yaw, -360, 360)
	local roll = number(given.Roll, -180, 180)
	local fov = number(given.Fov, FilmPath.MIN_FOV, FilmPath.MAX_FOV)
	local time = number(given.Time, FilmPath.MIN_TIME, FilmPath.MAX_TIME)
	local hold = number(given.Hold, 0, FilmPath.MAX_HOLD)
	if not (x and y and z and pitch and yaw and roll and fov and time and hold) then
		return nil
	end
	return { X = x, Y = y, Z = z, Pitch = pitch, Yaw = yaw, Roll = roll, Fov = fov, Time = time, Hold = hold }
end

--- Copies a film that came from a device or from saved data, with nothing in it that doesn't belong there. Returns nil and
--- a reason when it can't be used.
function FilmPath.Check(raw: unknown): (Film?, string?)
	if type(raw) ~= "table" or type((raw :: any).Points) ~= "table" then
		return nil, "That isn't a film."
	end
	local given = raw :: any
	local film = FilmPath.Empty() :: any
	for _, name in SWITCHES do
		if type(given[name]) ~= "boolean" then
			return nil, "That isn't a film."
		end
		film[name] = given[name]
	end
	local speed = number(given.Speed, FilmPath.MIN_SPEED, FilmPath.MAX_SPEED)
	if not speed then
		return nil, `The speed has to be from {FilmPath.MIN_SPEED} to {FilmPath.MAX_SPEED}.`
	end
	film.Speed = speed
	-- Not #, which says little about a table that somebody made up.
	local count = 0
	for _ in given.Points do
		count += 1
		if count > FilmPath.MAX_POINTS then
			return nil, `A film can have at most {FilmPath.MAX_POINTS} points. Remove some first.`
		end
	end
	if count < 2 then
		return nil, "A film needs at least two points. Fly somewhere else and set another one."
	end
	for index = 1, count do
		local point = checkPoint(given.Points[index], if film.Along then FARTHEST_ALONG else FARTHEST)
		if not point then
			return nil,
				if film.Along
					then `Point {index} is too far from whom the film goes along with. Move it closer.`
					else `Point {index} is too far away, or isn't a point.`
		end
		film.Points[index] = point
	end
	return film, nil
end

--- A point from where a camera is.
function FilmPath.ToPoint(frame: CFrame, roll: number, fov: number, time: number?, hold: number?): Point
	local pitch, yaw = frame:ToOrientation()
	return {
		X = frame.X,
		Y = frame.Y,
		Z = frame.Z,
		Pitch = math.clamp(math.deg(pitch), -STEEPEST, STEEPEST),
		Yaw = math.deg(yaw),
		Roll = roll,
		Fov = math.clamp(fov, FilmPath.MIN_FOV, FilmPath.MAX_FOV),
		Time = time or 3,
		Hold = hold or 0,
	}
end

local function toFrame(position: Vector3, pitch: number, yaw: number, roll: number): CFrame
	return CFrame.new(position) * CFrame.fromOrientation(math.rad(pitch), math.rad(yaw), math.rad(roll))
end

--- Where a camera at a point is.
function FilmPath.ToFrame(point: Point): CFrame
	return toFrame(Vector3.new(point.X, point.Y, point.Z), point.Pitch, point.Yaw, point.Roll)
end

--- Points on a circle around a place, from where the camera is, once around it.
function FilmPath.Orbit(from: CFrame, middle: Vector3, fov: number, seconds: number): { Point }
	local out = from.Position - middle
	local flat = Vector3.new(out.X, 0, out.Z)
	if flat.Magnitude < 2 then
		flat = Vector3.new(0, 0, 12)
	end
	local points: { Point } = {}
	local steps = 8
	for step = 0, steps - 1 do
		local place = middle
			+ CFrame.Angles(0, step / steps * 2 * math.pi, 0) * flat
			+ Vector3.new(0, out.Y, 0)
		local frame = CFrame.lookAt(place, middle)
		points[step + 1] = FilmPath.ToPoint(frame, 0, fov, seconds / steps)
	end
	return points
end

--- Shortest way from one angle to another, in degrees.
local function turnTo(from: number, to: number): number
	return from + (to - from + 180) % 360 - 180
end

--- What a value does along the knots without ever going beyond two that follow each other.
local function gentleSlopes(knots: { number }, values: { number }, isLoop: boolean): { number }
	local count = #values
	local slopes: { number } = table.create(count, 0)
	local function between(index: number): (number, number)
		local width = knots[index + 1] - knots[index]
		return (values[index + 1] - values[index]) / width, width
	end
	local function middle(before: number, widthBefore: number, after: number, widthAfter: number): number
		if before * after <= 0 then
			return 0
		end
		local a, b = 2 * widthAfter + widthBefore, widthAfter + 2 * widthBefore
		return (a + b) / (a / before + b / after)
	end
	for index = 2, count - 1 do
		local before, widthBefore = between(index - 1)
		local after, widthAfter = between(index)
		slopes[index] = middle(before, widthBefore, after, widthAfter)
	end
	local first, widthFirst = between(1)
	local last, widthLast = between(count - 1)
	if isLoop then
		slopes[1] = middle(last, widthLast, first, widthFirst)
		slopes[count] = slopes[1]
	else
		slopes[1], slopes[count] = first, last
	end
	return slopes
end

--- The curve between two values with the slopes at them. Share is from 0 to 1.
local function curve(from: any, slopeFrom: any, to: any, slopeTo: any, width: number, share: number): any
	local two, three = share * share, share * share * share
	return from * (2 * three - 3 * two + 1)
		+ slopeFrom * (width * (three - 2 * two + share))
		+ to * (3 * two - 2 * three)
		+ slopeTo * (width * (three - two))
end

--- The index of the last knot at or before a value, but never the last one of all.
local function find(knots: { number }, value: number): number
	local low, high = 1, #knots - 1
	while low < high do
		local middle = (low + high + 1) // 2
		if knots[middle] <= value then
			low = middle
		else
			high = middle - 1
		end
	end
	return low
end

--- How far somebody is who gets going within a while, as a part of the way at full speed.
local function ramped(share: number): number
	return share ^ 3 - share ^ 4 / 2
end

--- What the camera does at even speed from one point where it slows down to the next: when, from where to where, how fast,
--- how much of that speed it has at both ends, and the seconds that it takes to change it.
type Stretch = {
	From: number,
	To: number,
	At: number,
	Length: number,
	Speed: number,
	Before: number,
	After: number,
	RampIn: number,
	RampOut: number,
}

--- The seconds of a film without working out where the camera is, which takes far longer.
function FilmPath.GetLength(film: Film): number
	local points, seconds = film.Points, 0
	local isLoop = film.Loop and #points > 1
	for index, point in points do
		seconds += point.Hold
		if index < #points or isLoop then
			seconds += math.max(point.Time, FilmPath.MIN_TIME)
		end
	end
	return math.max(seconds, FilmPath.MIN_TIME) / film.Speed
end

function FilmPath.New(film: Film): Path
	local points = table.clone(film.Points)
	assert(#points > 0, "a film needs a point")
	local isLoop = film.Loop and #points > 1
	if #points == 1 then
		local only = table.clone(points[1])
		only.Time = FilmPath.MIN_TIME
		points = { only, only }
	elseif isLoop then
		table.insert(points, points[1])
	end
	local count = #points
	-- Whoever is looked at decides where the camera turns, so the points don't slow it down for that.
	local turnStuds = if film.Aim then 0 else TURN_STUDS

	local places: { Vector3 } = {}
	local pitches, yaws, rolls, fovs = {}, {}, {}, {}
	for index, point in points do
		places[index] = Vector3.new(point.X, point.Y, point.Z)
		pitches[index] = math.clamp(point.Pitch, -STEEPEST, STEEPEST)
		yaws[index] = if index > 1 then turnTo(yaws[index - 1], point.Yaw) else point.Yaw
		rolls[index] = if index > 1 then turnTo(rolls[index - 1], point.Roll) else point.Roll
		fovs[index] = point.Fov
	end

	-- Knots by the root of the distance: the curve then has no loops or swings between points at uneven distances.
	local knots: { number } = { 0 }
	for index = 2, count do
		local far = (places[index] - places[index - 1]).Magnitude
		local turned =
			math.rad(math.abs(yaws[index] - yaws[index - 1]) + math.abs(pitches[index] - pitches[index - 1]))
		knots[index] = knots[index - 1] + math.sqrt(math.max(far, turned, 0.01))
	end
	local slopes: { Vector3 } = table.create(count, Vector3.zero)
	local function between(index: number): (Vector3, number)
		local width = knots[index + 1] - knots[index]
		return (places[index + 1] - places[index]) / width, width
	end
	local function through(before: Vector3, widthBefore: number, after: Vector3, widthAfter: number): Vector3
		return (before * widthAfter + after * widthBefore) / (widthBefore + widthAfter)
	end
	for index = 2, count - 1 do
		local before, widthBefore = between(index - 1)
		local after, widthAfter = between(index)
		-- Where it only turns, it doesn't sway.
		if before.Magnitude * widthBefore > SAME and after.Magnitude * widthAfter > SAME then
			slopes[index] = through(before, widthBefore, after, widthAfter)
		end
	end
	local first, widthFirst = between(1)
	local last, widthLast = between(count - 1)
	if isLoop then
		slopes[1] = through(last, widthLast, first, widthFirst)
		slopes[count] = slopes[1]
	else
		slopes[1] = if count > 2 then first * 1.5 - slopes[2] * 0.5 else first
		slopes[count] = if count > 2 then last * 1.5 - slopes[count - 1] * 0.5 else last
	end
	local pitchSlopes = gentleSlopes(knots, pitches, isLoop)
	local yawSlopes = gentleSlopes(knots, yaws, isLoop)
	local rollSlopes = gentleSlopes(knots, rolls, isLoop)
	local fovSlopes = gentleSlopes(knots, fovs, isLoop)

	local function placeAt(index: number, share: number): Vector3
		local width = knots[index + 1] - knots[index]
		return curve(places[index], slopes[index], places[index + 1], slopes[index + 1], width, share)
	end
	local function valueAt(values: { number }, own: { number }, index: number, share: number): number
		return curve(
			values[index],
			own[index],
			values[index + 1],
			own[index + 1],
			knots[index + 1] - knots[index],
			share
		)
	end

	-- How long the way is up to each piece, and up to each point.
	local lengths: { number } = { 0 }
	local pointLengths: { number } = { 0 }
	local total = 0
	for index = 1, count - 1 do
		local place = places[index]
		local pitch, yaw, roll, fov = pitches[index], yaws[index], rolls[index], fovs[index]
		for piece = 1, PIECES do
			local share = piece / PIECES
			local nextPlace = placeAt(index, share)
			local nextPitch = valueAt(pitches, pitchSlopes, index, share)
			local nextYaw = valueAt(yaws, yawSlopes, index, share)
			local nextRoll = valueAt(rolls, rollSlopes, index, share)
			local nextFov = valueAt(fovs, fovSlopes, index, share)
			local flat = (nextYaw - yaw) * math.cos(math.rad((pitch + nextPitch) / 2))
			local turned = math.rad(math.sqrt((nextPitch - pitch) ^ 2 + flat ^ 2 + (nextRoll - roll) ^ 2))
			total += math.max(
				(nextPlace - place).Magnitude,
				turned * turnStuds,
				math.abs(nextFov - fov) * FOV_STUDS,
				TINY
			)
			table.insert(lengths, total)
			place, pitch, yaw, roll, fov = nextPlace, nextPitch, nextYaw, nextRoll, nextFov
		end
		table.insert(pointLengths, total)
	end

	-- When it is where. Every rest ends one stretch and begins the next.
	local moments: { number } = {}
	local marks: { number } = {}
	local rests: { [number]: boolean } = {}
	local arrivals: { number } = {}
	local clock = 0
	for index = 1, count do
		arrivals[index] = clock
		local isOver = index == count
		table.insert(moments, clock)
		table.insert(marks, pointLengths[index])
		-- The first point comes again at the end of a loop, and rests only once.
		local hold = if isOver and isLoop then 0 else points[index].Hold
		if hold > 0 then
			rests[#moments] = true
			clock += hold
			table.insert(moments, clock)
			table.insert(marks, pointLengths[index])
			rests[#moments] = true
		end
		if not isOver then
			clock += math.max(points[index].Time, FilmPath.MIN_TIME)
		end
	end
	local isResting = next(rests) ~= nil
	-- A loop that rests somewhere has to begin and end each round at the same speed, and that is none.
	local isGentle = if isLoop then isResting else film.Ease
	if isGentle then
		rests[1], rests[#moments] = true, true
	end
	local length = clock

	--- Which piece is somewhere along the way: the point before it, and the share of the way to the next.
	local function locate(mark: number): (number, number)
		local piece = find(lengths, mark)
		local width = lengths[piece + 1] - lengths[piece]
		local step = piece - 1 + math.clamp((mark - lengths[piece]) / width, 0, 1)
		local index = math.min(step // PIECES + 1, count - 1)
		return index, step / PIECES - (index - 1)
	end
	--- What there is to see of the camera somewhere, each in studs: its place, and how it is turned and zoomed. Flat is
	--- how much turning around counts, which is less when it looks up or down.
	local function lookAt(mark: number, flat: number): (Vector3, Vector3, number)
		local index, share = locate(mark)
		return placeAt(index, share),
			Vector3.new(
				valueAt(pitches, pitchSlopes, index, share),
				valueAt(yaws, yawSlopes, index, share) * flat,
				valueAt(rolls, rollSlopes, index, share)
			) * math.rad(turnStuds),
			valueAt(fovs, fovSlopes, index, share) * FOV_STUDS
	end
	--- How much of its speed the camera can keep at a point without a jerk, from 0 to 1. Speed is the one it would have.
	local function smoothness(index: number, speed: number): number
		local isSeam = index == 1 or index == count
		if isSeam and not isLoop then
			return 1
		end
		local ends = pointLengths[if isSeam then count else index]
		local begins = pointLengths[if isSeam then 1 else index]
		local back = ends - pointLengths[(if isSeam then count else index) - 1]
		local ahead = pointLengths[(if isSeam then 1 else index) + 1] - begins
		-- Not less than a few pieces, or it would see nothing but their edges.
		local function reach(way: number): number
			return math.max(speed * LOOK, way * 3 / PIECES)
		end
		local flat = math.cos(math.rad(pitches[index]))
		local place, turned, zoom = lookAt(math.max(ends - reach(back), 0), flat)
		local placeHere, turnedHere, zoomHere = lookAt(ends, flat)
		local a, b, c = placeHere - place, turnedHere - turned, zoomHere - zoom
		-- Around has gone on by whole turns when a loop is back at its beginning.
		place, turned, zoom = lookAt(begins, flat)
		placeHere, turnedHere, zoomHere = lookAt(math.min(begins + reach(ahead), total), flat)
		local d, e, f = placeHere - place, turnedHere - turned, zoomHere - zoom
		local sizes = math.sqrt((a:Dot(a) + b:Dot(b) + c * c) * (d:Dot(d) + e:Dot(e) + f * f))
		if sizes < 1e-9 then
			return 0
		end
		local alike = math.clamp(((a:Dot(d) + b:Dot(e) + c * f) / sizes - STOPS) / (GOES - STOPS), 0, 1)
		return alike * alike * (3 - 2 * alike)
	end

	local stretches: { Stretch } = {}
	local speeds: { number } = {}

	--- Goes at even speed from one rest to the next, by their place in the moments.
	local function addEven(from: number, to: number)
		local seconds = moments[to] - moments[from]
		local usual = (marks[to] - marks[from]) / seconds
		-- Where it slows down, and how much of its speed is left there.
		local gates: { { Mark: number, Keeps: number } } = {
			{ Mark = marks[from], Keeps = if rests[from] then 0 else smoothness(1, usual) },
		}
		for index = 2, count - 1 do
			local mark = pointLengths[index]
			if mark > marks[from] + TINY and mark < marks[to] - TINY then
				local keeps = smoothness(index, usual)
				if keeps < 0.98 then
					table.insert(gates, { Mark = mark, Keeps = keeps })
				end
			end
		end
		table.insert(gates, { Mark = marks[to], Keeps = if rests[to] then 0 else smoothness(count, usual) })

		-- The slower it is somewhere, the faster it has to be elsewhere, and then slowing down takes less time.
		local ramps: { { number } } = {}
		local full = usual
		for _ = 1, 24 do
			local lost = 0
			for index = 1, #gates - 1 do
				local alone = (gates[index + 1].Mark - gates[index].Mark) / full
				local function ramp(gate: number): number
					local isEnd = gate == 1 or gate == #gates
					local keeps = gates[gate].Keeps
					if keeps >= 1 then
						return 0
					elseif isEnd and #gates == 2 then
						return math.min(RAMP, seconds * RAMP_SHARE)
					end
					return math.min(if isEnd then RAMP else SLOWS, alone * SLOWS_SHARE * 2 / (1 + keeps))
				end
				local own = { ramp(index), ramp(index + 1) }
				ramps[index] = own
				lost += own[1] * (1 - gates[index].Keeps) / 2 + own[2] * (1 - gates[index + 1].Keeps) / 2
			end
			full = (full + (marks[to] - marks[from]) / (seconds - math.min(lost, seconds * 0.8))) / 2
		end
		local at = moments[from]
		for index = 1, #gates - 1 do
			local before, after, own = gates[index], gates[index + 1], ramps[index]
			local takes = (after.Mark - before.Mark) / full
				+ own[1] * (1 - before.Keeps) / 2
				+ own[2] * (1 - after.Keeps) / 2
			table.insert(stretches, {
				From = before.Mark,
				To = after.Mark,
				At = at,
				Length = takes,
				Speed = full,
				Before = before.Keeps,
				After = after.Keeps,
				RampIn = own[1],
				RampOut = own[2],
			})
			at += takes
		end
	end
	if film.Even then
		local from = 1
		for index = 2, #moments do
			if index == #moments or rests[index] then
				if marks[index] > marks[from] then
					addEven(from, index)
				end
				from = index
			end
		end
	else
		speeds = gentleSlopes(moments, marks, isLoop and not isResting)
		-- Without rests there is one moment for each point.
		local point = 1
		for index in moments do
			if index > 1 and marks[index] > marks[index - 1] then
				point += 1
			end
			speeds[index] = if rests[index] then 0 else speeds[index] * smoothness(point, speeds[index])
		end
	end

	--- How far along the way the camera is.
	local function markAt(at: number): number
		if not film.Even then
			local index = find(moments, at)
			local width = moments[index + 1] - moments[index]
			local share = math.clamp((at - moments[index]) / width, 0, 1)
			return curve(marks[index], speeds[index], marks[index + 1], speeds[index + 1], width, share)
		end
		local current = stretches[1]
		for _, stretch in stretches do
			if at >= stretch.At then
				current = stretch
			end
		end
		local since = math.clamp(at - current.At, 0, current.Length)
		local into, out, full = current.RampIn, current.RampOut, current.Speed
		local left = current.Length - since
		if since < into then
			local share = since / into
			return current.From
				+ full * into * (current.Before * share + (1 - current.Before) * ramped(share))
		elseif left < out then
			local share = left / out
			return current.To - full * out * (current.After * share + (1 - current.After) * ramped(share))
		end
		return current.From + full * (since - into * (1 - current.Before) / 2)
	end

	if film.Even then
		-- The times of the points only add up here, so each is looked for.
		for index = 2, count - 1 do
			local low, high = 0, length
			for _ = 1, 30 do
				local middle = (low + high) / 2
				if markAt(middle) < pointLengths[index] - TINY / 2 then
					low = middle
				else
					high = middle
				end
			end
			arrivals[index] = high
		end
	end

	local speed = film.Speed
	for index, at in arrivals do
		arrivals[index] = at / speed
	end
	if isLoop then
		table.remove(arrivals)
	end

	local function at(seconds: number): (CFrame, number)
		local now = seconds * speed
		now = if isLoop then now % length else math.clamp(now, 0, length)
		local index, share = locate(math.clamp(markAt(now), 0, total))
		return toFrame(
			placeAt(index, share),
			valueAt(pitches, pitchSlopes, index, share),
			valueAt(yaws, yawSlopes, index, share),
			valueAt(rolls, rollSlopes, index, share)
		),
			valueAt(fovs, fovSlopes, index, share)
	end

	return {
		Length = length / speed,
		Times = arrivals,
		At = at,
		Trace = function(steps)
			local trace = { places[1] }
			for index = 1, count - 1 do
				for step = 1, steps do
					table.insert(trace, placeAt(index, step / steps))
				end
			end
			return trace
		end,
	}
end

return FilmPath
