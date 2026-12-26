--!nocheck
--[[
	The flight of the camera for ;film: that it goes through every point, that nothing about it jerks, and what of a film that
	a device sent is taken. These run the module alone.
]]

local Harness = require("./Harness")

local test = Harness.test
local CFrame, Vector3 = Harness.types.CFrame, Harness.types.Vector3

local world = Harness.new()
local FilmPath = world:require(world.game.ServerScriptService.Keystone.Features.Films.Shared.FilmPath)

local FRAME = 1 / 60

local function near(actual, expected, by, what)
	assert(math.abs(actual - expected) <= by, `{what} is {actual}, not about {expected}`)
end

local function point(x, y, z, extra)
	local made = { X = x, Y = y, Z = z, Pitch = 0, Yaw = 0, Roll = 0, Fov = 70, Time = 2, Hold = 0 }
	for name, value in extra or {} do
		made[name] = value
	end
	return made
end

local function film(points, extra)
	local made = FilmPath.Empty()
	made.Points = points
	for name, value in extra or {} do
		made[name] = value
	end
	return made
end

--- A crooked flight with uneven distances, turns past the back and different times.
local function crooked(extra)
	return film({
		point(0, 10, 0, { Yaw = 170 }),
		point(30, 12, 5, { Yaw = -170, Pitch = -20, Time = 1 }),
		point(34, 30, 40, { Yaw = -100, Pitch = 30, Roll = 20, Fov = 40, Time = 4 }),
		point(-60, 25, 44, { Yaw = 60, Pitch = -70, Time = 3 }),
		point(-62, 5, 46, { Yaw = 100, Fov = 90 }),
	}, extra)
end

--- The angle between two directions, in degrees.
local function angle(a, b)
	return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
end

--- Goes through a flight and says how far, how fast and how suddenly it went.
local function fly(made, from, to)
	local path = FilmPath.New(made)
	local most, change, turn = 0, 0, 0
	local least = math.huge
	local before, frame = nil, path.At(from or 0)
	for at = (from or 0) + FRAME, to or path.Length, FRAME do
		local now = path.At(at)
		local velocity = (now.Position - frame.Position) / FRAME
		if before then
			change = math.max(change, (velocity - before).Magnitude)
		end
		turn = math.max(turn, angle(now.LookVector, frame.LookVector))
		assert(now.UpVector.Y > -1e-6, `it is upside down at {at}`)
		most, least = math.max(most, velocity.Magnitude), math.min(least, velocity.Magnitude)
		before, frame = velocity, now
	end
	return { Most = most, Least = least, Change = change, Turn = turn, Path = path }
end

test("the camera is at each point when it should be, with its direction, tilt and field of view", function()
	for _, extra in { {}, { Even = true }, { Loop = true }, { Speed = 2 }, { Ease = false } } do
		local made = crooked(extra)
		local path = FilmPath.New(made)
		assert(#path.Times == #made.Points, "every point has a time")
		for index, wanted in made.Points do
			local frame, fov = path.At(path.Times[index])
			local real = FilmPath.ToFrame(wanted)
			near((frame.Position - real.Position).Magnitude, 0, 0.05, `the distance to point {index}`)
			near(angle(frame.LookVector, real.LookVector), 0, 0.3, `the angle at point {index}`)
			near(angle(frame.UpVector, real.UpVector), 0, 0.3, `the tilt at point {index}`)
			near(fov, wanted.Fov, 0.2, `the field of view at point {index}`)
		end
	end
end)

test("the times of the points add up, and speed divides them", function()
	near(FilmPath.New(crooked()).Length, 10, 1e-6, "the length")
	near(FilmPath.New(crooked({ Speed = 2 })).Length, 5, 1e-6, "the length at twice the speed")
	-- The way back to the start takes the time of the last point.
	near(FilmPath.New(crooked({ Loop = true })).Length, 12, 1e-6, "the length of a round")
	local path = FilmPath.New(crooked())
	for index, at in { 0, 2, 3, 7, 10 } do
		near(path.Times[index], at, 1e-6, `the time of point {index}`)
	end
end)

test("nothing jerks: the speed and the direction change a little each frame", function()
	for name, extra in { plain = {}, even = { Even = true }, loop = { Loop = true }, hard = { Ease = false } } do
		local flown = fly(crooked(extra))
		-- A kink at 60 frames a second would change the speed by about as much as it is.
		assert(flown.Change < flown.Most * 0.12, `{name}: the speed jumps by {flown.Change} of {flown.Most}`)
		assert(flown.Turn < 4, `{name}: it turns by {flown.Turn} degrees in one frame`)
	end
end)

test("even speed is the same all the way", function()
	local flown =
		fly(film({ point(0, 5, 0), point(10, 5, 0), point(90, 5, 30), point(100, 30, 60, { Time = 9 }) }, {
			Even = true,
			Ease = false,
		}))
	assert(flown.Least > flown.Most * 0.95, `it goes from {flown.Least} to {flown.Most} studs/s`)
	local round = fly(
		film(FilmPath.Orbit(CFrame.new(0, 10, 20), Vector3.zero, 70, 12), { Even = true, Loop = true }),
		0,
		24
	)
	assert(round.Least > round.Most * 0.95, "two rounds of an orbit aren't even")
end)

test("it starts and ends gently, unless that is turned off", function()
	local function speedAt(made, at)
		local path = FilmPath.New(made)
		return (path.At(at + 0.01).Position - path.At(at).Position).Magnitude / 0.01
	end
	for _, even in { true, false } do
		local soft, hard = crooked({ Even = even }), crooked({ Even = even, Ease = false })
		assert(speedAt(soft, 0) < 1 and speedAt(soft, 9.98) < 1, "it isn't gentle")
		assert(speedAt(hard, 0) > 3 and speedAt(hard, 9.98) > 3, "it begins or ends slowly anyway")
	end
end)

test("a hold rests, and is reached and left without a jerk", function()
	for _, even in { true, false } do
		local made = crooked({ Even = even })
		made.Points[3].Hold = 1.5
		local flown = fly(made)
		near(flown.Path.Length, 11.5, 1e-6, "the length")
		local at = flown.Path.Times[3]
		near(
			(flown.Path.At(at + 0.1).Position - flown.Path.At(at + 1.4).Position).Magnitude,
			0,
			0.01,
			"how far it goes while it rests"
		)
		assert(flown.Change < flown.Most * 0.12, `the speed jumps by {flown.Change}`)
	end
end)

test("directions go the short way around", function()
	local path = FilmPath.New(film({ point(0, 0, 0, { Yaw = 175 }), point(10, 0, 0, { Yaw = -175 }) }))
	for at = 0, 2, 0.1 do
		assert(path.At(at).LookVector.Z > 0.99, "it turns all the way around")
	end
	-- Between two that look down there is nothing that looks up.
	path = FilmPath.New(film({
		point(0, 0, 0, { Pitch = -80 }),
		point(5, 0, 0, { Pitch = -80 }),
		point(40, 0, 0, { Pitch = 80 }),
		point(41, 0, 0, { Pitch = 80 }),
	}))
	for at = 0, path.Length, FRAME do
		local pitch = path.At(at):ToOrientation()
		assert(math.abs(math.deg(pitch)) <= 80.01, `it swings past a point to {math.deg(pitch)}`)
	end
end)

test("turning on the spot, points in one place and a single one work", function()
	local turned = fly(film({ point(0, 0, 0), point(0, 0, 0, { Yaw = 90 }) }))
	near(
		angle(turned.Path.At(1).LookVector, FilmPath.ToFrame(point(0, 0, 0, { Yaw = 45 })).LookVector),
		0,
		1,
		"half"
	)
	for _, points in { { point(1, 2, 3), point(1, 2, 3), point(1, 2, 3) }, { point(1, 2, 3) } } do
		for _, extra in { {}, { Even = true }, { Loop = true } } do
			local frame, fov = FilmPath.New(film(points, extra)).At(0.7)
			assert(
				(frame.Position - Vector3.new(1, 2, 3)).Magnitude < 1e-6 and fov == 70,
				"it is somewhere else"
			)
		end
	end
	-- Only the zoom changes.
	local _, fov = FilmPath.New(film({ point(0, 0, 0), point(0, 0, 0, { Fov = 30 }) })).At(1)
	near(fov, 50, 1, "the field of view halfway")
end)

test("an orbit is a circle that looks at its middle", function()
	local middle = Vector3.new(5, 8, 5)
	local path = FilmPath.New(
		film(FilmPath.Orbit(CFrame.new(5, 14, 25), middle, 60, 12), { Loop = true, Even = true })
	)
	near(path.Length, 12, 1e-6, "the length")
	for at = 0, 12, 0.25 do
		local frame = path.At(at)
		local flat = (frame.Position - middle) * Vector3.new(1, 0, 1)
		near(flat.Magnitude, 20, 0.25, "how far away it is")
		near(angle(frame.LookVector, (middle - frame.Position).Unit), 0, 1, "how far it looks past it")
	end
end)

test("a film from a device is copied with only what belongs in it", function()
	local sent = crooked()
	sent.Extra, sent.Points[1].Extra = "hello", { 1 }
	local taken = assert(FilmPath.Check(sent))
	assert(taken.Extra == nil and taken.Points[1].Extra == nil, "it kept something else")
	assert(taken ~= sent and taken.Points[1] ~= sent.Points[1], "it isn't a copy")
	assert(#taken.Points == 5 and taken.Points[3].Fov == 40, "something is missing")
end)

test("what isn't a film is refused with a reason", function()
	local function refused(change, part)
		local sent = crooked()
		sent = change(sent) or sent
		local taken, reason = FilmPath.Check(sent)
		assert(taken == nil, `it was taken: {part}`)
		assert(string.find(reason, part, 1, true), `"{reason}" doesn't say "{part}"`)
	end
	for _, value in { 5, "film", true, {} } do
		refused(function()
			return value
		end, "isn't a film")
	end
	for _, name in { "X", "Y", "Z", "Pitch", "Yaw", "Roll", "Fov", "Time", "Hold" } do
		for _, value in { 0 / 0, math.huge, -math.huge, 1e9, "1", {} } do
			refused(function(sent)
				sent.Points[2][name] = value
			end, "Point 2")
		end
	end
	refused(function(sent)
		sent.Speed = 0 / 0
	end, "speed")
	refused(function(sent)
		sent.Loop = "yes"
	end, "isn't a film")
	refused(function(sent)
		sent.Points = { sent.Points[1] }
	end, "two points")
	refused(function(sent)
		for index = 1, 41 do
			sent.Points[index] = point(index, 0, 0)
		end
	end, "at most 40")
	refused(function(sent)
		sent.Points = { point(0, 0, 0), nil, point(1, 0, 0) }
		sent.Points.first = point(1, 1, 1)
	end, "Point 2")
	refused(function(sent)
		sent.Along = true
		sent.Points[4].X = 600
	end, "too far from whom")
end)

test("the camera slows down before it goes back or turns on the spot, instead of jerking", function()
	local ways = {
		["there and back"] = { point(0, 10, 0), point(20, 10, 0), point(0, 10, 0) },
		["there, a turn, and on"] = {
			point(0, 10, 0),
			point(20, 10, 0),
			point(20, 10, 0, { Yaw = 90 }),
			point(40, 10, 0, { Yaw = 90 }),
		},
		["a look around and back"] = { point(0, 10, 0), point(0, 10, 0, { Yaw = 60 }), point(0, 10, 0) },
		["a sharp corner next to another point"] = {
			point(0, 10, 0),
			point(30, 10, 0, { Yaw = 40 }),
			point(29, 10, 2, { Yaw = -40 }),
			point(60, 10, 30),
		},
	}
	for name, points in ways do
		for _, isEven in { false, true } do
			local path = FilmPath.New(film(points, { Even = isEven }))
			local frame = path.At(0)
			local velocity, spin
			local fastest, quickest, jerk, twist = 0.01, 0.01, 0, 0
			for at = FRAME, path.Length, FRAME do
				local now = path.At(at)
				local v, w = now.Position - frame.Position, now.LookVector - frame.LookVector
				if velocity then
					jerk = math.max(jerk, (v - velocity).Magnitude)
					twist = math.max(twist, (w - spin).Magnitude)
				end
				fastest, quickest = math.max(fastest, v.Magnitude), math.max(quickest, w.Magnitude)
				velocity, spin, frame = v, w, now
			end
			-- Going back at full speed would be 2.
			assert(jerk < fastest * 0.25, `{name}, even {isEven}: it jerks by {jerk / fastest} of its speed`)
			assert(twist < quickest * 0.25, `{name}, even {isEven}: it twists by {twist / quickest}`)
			near(path.At(path.Length).X, points[#points].X, 1e-3, `the end of {name}`)
		end
	end
end)

test("the camera stands still while it turns on the spot", function()
	local path = FilmPath.New(film({
		point(0, 10, 0),
		point(20, 10, 0),
		point(20, 10, 0, { Yaw = 90 }),
		point(40, 10, 0, { Yaw = 90 }),
	}))
	for at = path.Times[2], path.Times[3], FRAME do
		near(path.At(at).X, 20, 0.02, `where it is at {at}`)
	end
end)

test("where points look doesn't slow down a camera that always looks at somebody", function()
	local points = { point(0, 10, 0), point(20, 10, 0, { Yaw = 170 }), point(40, 10, 0) }
	local seen = fly(film(points, { Aim = true, Even = true, Ease = false }))
	near(seen.Least, seen.Most, 0.2, "the least speed")
end)

test("how long a film takes is known without flying it", function()
	for _, extra in { {}, { Loop = true }, { Speed = 2, Even = true }, { Ease = false } } do
		local made = crooked(extra)
		made.Points[2].Hold = 1.5
		near(FilmPath.GetLength(made), FilmPath.New(made).Length, 1e-6, "the length")
	end
end)

Harness.finish()
