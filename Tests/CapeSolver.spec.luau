--!nocheck
--[[
	How the cloth of capes moves, how much each cape is worth, how much a device can take, and the mesh. These run
	the modules alone, without a character.
]]

local Harness = require("./Harness")

local test = Harness.test
local create, dot, magnitude = vector.create, vector.dot, vector.magnitude

local world = Harness.new()
local keystone = world.game.ServerScriptService.Keystone
local Shape = world:require(keystone.Features.Capes.Shared.CapeShape)
local Solver = world:require(keystone.Features.Capes.Client.Capes.Solver)
local Levels = world:require(keystone.Features.Capes.Client.Capes.Levels)
local Pace = world:require(keystone.Features.Capes.Client.Capes.Pace)

local COLUMNS, ROWS = Shape.Columns, Shape.Rows
local UP = create(0, 1, 0)
--- As far as a string may point up and to the side, from the solver.
local LIFT, ASIDE = 0.17, 0.45

--- A cape with all columns, as it is up close.
local function newCloth(...)
	local cloth = Solver.New(...)
	Solver.Pose(cloth)
	Solver.SetWide(cloth, true)
	return cloth
end

--- Legs that swing from the hips, as Body.ReadLegs writes them.
local function setLegs(cloth, swing: number)
	local scale = cloth.Scale
	for place, column in { 1, COLUMNS } do
		local angle = if column == 1 then swing else -swing
		local at = (place - 1) * 6
		cloth.Legs[at + 1], cloth.Legs[at + 2] = -2 * scale, -0.58 * scale
		cloth.Legs[at + 3], cloth.Legs[at + 4] = -math.cos(angle) * 2 * scale, math.sin(angle) * 2 * scale
		cloth.Legs[at + 5], cloth.Legs[at + 6] = 0.5 * scale, column
	end
	cloth.LegCount = 12
end

--- How deep a point is in a leg, which is a capsule as wide as its part of the cape.
local function getDepth(cloth, point, column: number): number
	local deepest = -math.huge
	for at = 1, cloth.LegCount, 6 do
		local legs = cloth.Legs
		if column == Shape.Middle or column == legs[at + 5] then
			local top, way = create(0, legs[at], legs[at + 1]), create(0, legs[at + 2], legs[at + 3])
			local flat = create(0, point.y, point.z)
			local along = math.clamp(dot(flat - top, way) / dot(way, way), 0, 1)
			deepest = math.max(deepest, legs[at + 4] - magnitude(flat - top - way * along))
		end
	end
	return deepest
end

--- Raises when a cape breaks one of its rules.
local function check(cloth, when: string)
	for row = 1, ROWS do
		for column = 1, COLUMNS do
			if not cloth.Wide and column ~= Shape.Middle then
				continue
			end
			local index = (row - 1) * COLUMNS + column
			local point = cloth.Points[index]
			local above = if row > 1
				then cloth.Points[index - COLUMNS]
				else create((column - Shape.Middle) * cloth.Top, 0, 0)
			local way = (point - above) / cloth.Length
			local name = `{when}: point {column} of row {row}`
			assert(magnitude(point) < 100, `{name} is at {point}`)
			assert(math.abs(magnitude(way) - 1) < 1e-4, `{name} has a string of {magnitude(way)}`)
			assert(way.y <= LIFT + 1e-4, `{name} points up by {way.y}`)
			assert(math.abs(way.x) <= ASIDE + 1e-4, `{name} points aside by {way.x}`)
			assert(point.z >= -1e-4, `{name} is {-point.z} deep in the back`)
			local depth = getDepth(cloth, point, column)
			assert(depth <= 1e-3 * cloth.Scale, `{name} is {depth} deep in a leg`)
		end
	end
end

--- Walks forwards for some seconds and returns the angle of the middle column from the vertical, in degrees.
local function walk(cloth, seconds: number, rate: number, speed: number, hasLegs: boolean, after)
	local angle, count = 0, 0
	for index = 1, seconds * rate do
		if hasLegs then
			setLegs(cloth, math.sin(index / rate * speed * 0.55) * 0.66)
		end
		Solver.Advance(cloth, 1 / rate, create(0, 0, speed / rate), vector.zero, vector.zero, UP)
		Solver.Pose(cloth)
		if after then
			after()
		end
		if index > seconds * rate / 2 then
			local hem = cloth.Middles[ROWS]
			angle += math.deg(math.atan2(hem.z, -hem.y))
			count += 1
		end
	end
	return angle / count
end

for _, scale in { 0.5, 1, 3 } do
	test(`a cape of size {scale} keeps its rules in long random movement`, function()
		local seed = 7
		local function pick(low: number, high: number): number
			-- The same every time.
			seed = (seed * 16807) % 2147483647
			return low + (high - low) * seed / 2147483647
		end
		local cloth = newCloth(scale, 1, 0)
		Solver.Pose(cloth)
		local speed, spin, wind, swing, phase = vector.zero, 0, vector.zero, 0, 0
		for index = 1, 9000 do
			if index % 40 == 1 then
				speed = create(pick(-60, 60), pick(-120, 80), pick(-60, 120)) * pick(0, 1)
				spin = pick(-12, 12) * pick(0, 1)
				wind = create(pick(-30, 30), pick(-10, 10), pick(-30, 30)) * pick(0, 1)
				swing = pick(0, 1.5)
			end
			if index % 170 == 0 then
				Solver.SetWide(cloth, not cloth.Wide)
			end
			local seconds = if index % 211 == 0 then 2 else pick(1 / 240, 1 / 12)
			phase += seconds * 8
			setLegs(cloth, math.sin(phase) * swing)
			local tilt = pick(-0.2, 0.2)
			Solver.Advance(
				cloth,
				seconds,
				speed * seconds,
				create(0, spin * seconds, 0),
				wind,
				create(0, math.cos(tilt), math.sin(tilt))
			)
			Solver.Pose(cloth)
			check(cloth, `step {index}`)
		end
	end)
end

test("walking lifts a cape by the same angle at every frame rate", function()
	local usual = walk(newCloth(1, 1, 0), 6, 60, 16, true)
	assert(usual > 25 and usual < 50, `it is lifted by {usual} degrees`)
	for _, rate in { 15, 30, 144, 240 } do
		local angle = walk(newCloth(1, 1, 0), 6, rate, 16, true)
		assert(math.abs(angle - usual) < 3, `at {rate} frames it is {angle} degrees, not {usual}`)
	end
end)

test("changing the level moves nothing at once", function()
	local cloth = newCloth(1, 1, 0)
	Solver.Pose(cloth)
	--- Where every point is seen.
	local function look()
		local places = {}
		for row = 1, ROWS do
			local middle, right, up = cloth.Middles[row], cloth.Rights[row], cloth.Ups[row]
			for column = 1, COLUMNS do
				local outer = if column == Shape.Middle then vector.zero else Solver.Outer(cloth, row, column)
				table.insert(
					places,
					middle + right * outer.x + up * outer.y + vector.cross(right, up) * outer.z
				)
			end
		end
		return places
	end
	local function furthest(before): number
		local far = 0
		for index, place in look() do
			far = math.max(far, magnitude(place - before[index]))
		end
		return far
	end
	-- The most that anything moves in a step by itself.
	local usual, last = 0, nil
	walk(cloth, 3, 60, 16, true, function()
		if last then
			usual = math.max(usual, furthest(last))
		end
		last = look()
	end)
	for index = 1, 12 do
		local before = look()
		Solver.SetWide(cloth, index % 2 == 0)
		Solver.Pose(cloth)
		local jump = furthest(before)
		assert(jump < 1e-4, `change {index} moves something by {jump}`)
		walk(cloth, 1 / 60, 60, 16, true)
		jump = furthest(before)
		assert(jump < 1.6 * usual, `after change {index} something moves by {jump}, and {usual} is usual`)
		-- Also in the middle of passing over.
		walk(cloth, if index % 3 == 0 then 0.1 else 0.8, 60, 16, true)
	end
end)

test("passing from one column to three can't be seen on a cape that swings aside", function()
	--- The most that anything moves in the update after some time with one column.
	local function change(time: number, isWide: boolean): number
		local cloth = newCloth(1, 1, 0)
		local function go(updates: number)
			for _ = 1, updates do
				local shift, turn = create(0, 0, 16 / 60), create(0, 3 / 60, 0)
				Solver.Advance(cloth, 1 / 60, shift, turn, vector.zero, UP)
				Solver.Pose(cloth)
			end
		end
		local function look()
			local places = {}
			for row = 1, ROWS do
				local right, up = cloth.Rights[row], cloth.Ups[row]
				for _, column in { 1, COLUMNS } do
					local outer = Solver.Outer(cloth, row, column)
					local back = vector.cross(right, up)
					table.insert(places, cloth.Middles[row] + right * outer.x + up * outer.y + back * outer.z)
				end
			end
			return places
		end
		go(90)
		Solver.SetWide(cloth, false)
		go(time)
		local before, far = look(), 0
		Solver.SetWide(cloth, isWide)
		go(1)
		for index, place in look() do
			far = math.max(far, magnitude(place - before[index]))
		end
		return far
	end
	for _, time in { 5, 20, 24, 60, 77 } do
		local moved, usual = change(time, true), change(time, false)
		assert(moved < usual + 0.03, `after {time} updates it moves by {moved}, and {usual} is usual`)
	end
end)

test("a cape at rest falls asleep, and one that stops sinks down", function()
	local cloth = newCloth(1, 1, 0)
	walk(cloth, 2, 60, 16, true)
	assert(not Solver.IsAsleep(cloth), "it sleeps while walking")
	walk(cloth, 4, 60, 0, true)
	assert(Solver.IsAsleep(cloth), `it still moves, quiet for {cloth.Quiet}`)
	check(cloth, "asleep")

	walk(cloth, 2, 60, 16, false)
	local updates = 0
	repeat
		updates += 1
		local isDown = Solver.Settle(cloth, 1 / 30)
	until isDown or updates > 100
	assert(updates < 60, "it never comes down")
	assert(updates > 15, `it drops within {updates} updates`)
	Solver.Pose(cloth)
	local lean = math.deg(math.atan2(cloth.Middles[ROWS].z, -cloth.Middles[ROWS].y))
	assert(math.abs(lean - 10) < 2, `it leans by {lean} degrees`)
end)

test("the sides of a cape sink down along with its middle", function()
	local cloth = newCloth(1, 1, 0)
	walk(cloth, 2, 60, 24, true)
	assert(cloth.Wide, "only its middle was moved")
	assert(cloth.Points[#cloth.Points].z > 2, "it was not lifted")
	local updates = 0
	repeat
		updates += 1
		local isDown = Solver.Settle(cloth, 1 / 30)
		Solver.Pose(cloth)
	until isDown or updates > 100
	assert(updates < 60, "it never comes down")
	for row = 1, ROWS do
		local right = cloth.Rights[row]
		assert(math.abs(right.x - 1) < 1e-3, `row {row} faces {right}`)
		for column = 1, COLUMNS, 2 do
			local away = Solver.Outer(cloth, row, column)
				- create(cloth.Aside[(row - 1) * COLUMNS + column], 0, 0)
			assert(magnitude(away) < 1e-3, `row {row}, column {column} is off by {away}`)
		end
	end
end)

test("a cape makes no garbage", function()
	local cloth = newCloth(1, 1, 0)
	walk(cloth, 1, 60, 16, true)
	local before = gcinfo()
	for _ = 1, 3000 do
		Solver.Advance(cloth, 1 / 60, create(0, 0, 0.27), vector.zero, vector.zero, UP)
		Solver.Pose(cloth)
	end
	assert(gcinfo() - before < 16, `it made {gcinfo() - before} KB`)
end)

------------------------------------------------------------------------------------------------- levels

local function newCapes(count: number, height: number)
	local capes = {}
	for index = 1, count do
		capes[index] = { Level = 0, Height = height - index * 1e-5, IsOwn = false }
	end
	return capes
end

local function tally(capes)
	local counts = { [0] = 0, 0, 0, 0 }
	for _, cape in capes do
		counts[cape.Level] += 1
	end
	return `{counts[3]} {counts[2]} {counts[1]} {counts[0]}`
end

local LISTS = { Computer = Levels.Computer, Touch = Levels.Touch }

test("levels follow the height on the screen and don't flicker, at every step", function()
	local usual = Levels.Computer[3].Heights
	for height, level in { [0.2] = 3, [0.05] = 2, [0.02] = 1, [0.01] = 0, [0] = 0 } do
		local wanted = Levels.Wanted(height, 0, usual)
		assert(wanted == level, `{height} gets level {wanted}`)
	end
	for name, steps in LISTS do
		for step, details in steps do
			for level, height in details.Heights do
				for _, near in { height * 0.85, height * 1.15 } do
					local what = `{name} {step}: {near}`
					assert(
						Levels.Wanted(near, level, details.Heights) == level,
						`{what} leaves level {level}`
					)
					local below = Levels.Wanted(near, level - 1, details.Heights)
					assert(below == level - 1, `{what} leaves level {level - 1}`)
				end
			end
		end
	end
end)

test("every step has more of everything than the one before, and touch never more than computers", function()
	local function atMost(low, high, what: string)
		for name, value in low do
			if type(value) == "table" then
				atMost(value, high[name], `{what}.{name}`)
			elseif name == "Heights" or name == "Legs" or string.find(what, "Heights") then
				assert(value >= high[name], `{what}.{name} goes from {value} to {high[name]}`)
			else
				assert(value <= high[name], `{what}.{name} goes from {value} to {high[name]}`)
			end
		end
	end
	for name, steps in LISTS do
		assert(#steps == 5, `{name} has {#steps} steps`)
		for step = 1, #steps do
			atMost(steps[step], Levels.Computer[step], `{name} {step} and that of computers`)
			assert(steps[step].Most[1] >= steps[step].Most[2] and steps[step].Most[2] >= steps[step].Most[3])
			if step > 1 then
				atMost(steps[step - 1], steps[step], `{name} {step}`)
				assert(steps[step - 1].Budget < steps[step].Budget, `the budget of {name} {step}`)
			end
		end
	end
end)

test("no step moves more capes than it can have", function()
	for name, expected in
		{
			Computer = { "0 4 8 58", "3 9 12 46", "12 20 8 30", "20 20 10 20", "30 20 10 10" },
			Touch = { "0 3 7 60", "2 5 11 52", "4 8 16 42", "6 10 16 38", "8 12 16 34" },
		}
	do
		for step, wanted in expected do
			local capes = newCapes(70, 0.5)
			Levels.Assign(capes, LISTS[name][step], 1)
			assert(tally(capes) == wanted, `{name} {step} has {tally(capes)}, not {wanted}`)
			-- The player's own is the smallest here and still comes first, also when time is short.
			capes = newCapes(70, 0.5)
			local own, load = capes[70], Levels.NewLoad()
			for _ = 1, 1000 do
				Levels.Measure(load, LISTS[name][step], 1, 1)
			end
			own.IsOwn = true
			Levels.Assign(capes, LISTS[name][step], load.Share)
			assert(own.Level == math.min(step + 1, 3), `{name} {step}: the own cape is at level {own.Level}`)
		end
	end
end)

test("only the closest capes get more than 60 updates, and only at the highest quality", function()
	for name, steps in LISTS do
		for step, details in steps do
			local capes = newCapes(40, 0.5)
			capes[40].IsOwn, capes[40].Height = true, 0.4
			Levels.Assign(capes, details, 1)
			for place, cape in capes do
				local isQuick = name == "Computer" and step == 5 and place <= 4
				local rate = if isQuick then 120 else details.Rates[cape.Level] or 0
				assert(cape.Rate == rate, `{name} {step}: cape {place} has {cape.Rate} updates, not {rate}`)
			end
			assert(capes[1].IsOwn, "the own cape isn't the first")
		end
	end
end)

test("two capes that look alike don't take turns at the last place", function()
	local details = Levels.Computer[3]
	local capes = newCapes(13, 0.5)
	for index, cape in capes do
		cape.Name = index
		cape.Height = 0.5
	end
	Levels.Assign(capes, details, 1)
	local levels = {}
	for _, cape in capes do
		levels[cape.Name] = cape.Level
	end
	for round = 1, 20 do
		for _, cape in capes do
			cape.Height = 0.5 + ((cape.Name * 7 + round * 5) % 13) * 1e-3
		end
		Levels.Assign(capes, details, 1)
		for _, cape in capes do
			assert(cape.Level == levels[cape.Name], `cape {cape.Name} changes in round {round}`)
		end
	end
end)

test("a device that needs too long moves fewer, and more again later", function()
	local load, details = Levels.NewLoad(), Levels.Computer[1]
	for _ = 1, 29 do
		Levels.Measure(load, details, 1e-3, 1 / 30)
	end
	assert(load.Share == 1, "it reacts to a moment")
	for _ = 1, 600 do
		Levels.Measure(load, details, 1e-3, 1 / 30)
	end
	assert(load.Share < 0.1 and load.Share > 0, `the share is {load.Share}`)
	for _ = 1, 3000 do
		Levels.Measure(load, details, 1e-5, 1 / 30)
	end
	assert(load.Share == 1, `the share is {load.Share} later`)
end)

test("capes that take too long in every other frame only become fewer too", function()
	local load, details = Levels.NewLoad(), Levels.Computer[3]
	for index = 1, 200 do
		Levels.Measure(load, details, if index % 2 == 0 then 3e-3 else 1e-4, 1 / 60)
	end
	assert(load.Share < 1, "it doesn't react")
	load = Levels.NewLoad()
	for index = 1, 600 do
		Levels.Measure(load, details, if index % 120 == 0 then 0.02 else 5e-4, 1 / 60)
	end
	assert(load.Share == 1, "it reacts to a frame every two seconds")
end)

test("on a fast screen capes never take more than a tenth of a frame", function()
	local load, details = Levels.NewLoad(), Levels.Computer[5]
	for _ = 1, 100 do
		Levels.Measure(load, details, 1.2e-3, 1 / 60)
	end
	assert(load.Share == 1, "it is too much at 60 frames")
	for _ = 1, 100 do
		Levels.Measure(load, details, 1.2e-3, 1 / 144)
	end
	assert(load.Share < 1, "it is fine at 144 frames")
end)

test("a device that is short of time keeps as many capes at another step", function()
	local load, steps = Levels.NewLoad(), Levels.Computer
	Levels.Change(load, steps[1], steps[5])
	assert(load.Share == 1, "one that wasn't gets fewer")
	load.Share = 0.4
	Levels.Change(load, steps[5], steps[3])
	assert(math.abs(load.Share - 0.6) < 1e-6, `the share is {load.Share} for fewer`)
	Levels.Change(load, steps[3], steps[1])
	assert(load.Share == 1, `the share is {load.Share} for the fewest`)
end)

-------------------------------------------------------------------------------------------------- pace

--- Plays frames of these lengths over and over. Returns the steps that the pace went through.
local function play(pace, seconds: number, lengths, most: number?): string
	local now, index = 0, 0
	local steps = { pace.Step }
	while now < seconds do
		index += 1
		local length = lengths[(index - 1) % #lengths + 1]
		now += length
		Pace.Note(pace, length, 3, most or 4)
		if steps[#steps] ~= pace.Step then
			table.insert(steps, pace.Step)
		end
	end
	return table.concat(steps, " ")
end

--- What a screen with 60 pictures a second shows of a device that needs a little too long for each.
local SLOW = { 1 / 60, 1 / 30, 1 / 30, 1 / 60, 1 / 30 }

test("slow frames take detail away after some seconds, and only a long good time gives it back", function()
	local pace = Pace.New(3)
	assert(play(pace, 3, SLOW) == "3", "it reacts too early")
	assert(play(pace, 3, SLOW) == "3 2", "it doesn't react")
	assert(play(pace, 30, SLOW) == "2 1", "it doesn't go on")
	assert(play(pace, 15, { 1 / 60 }) == "1", "more comes too early")
	assert(play(pace, 60, { 1 / 60 }) == "1 2 3 4", "it doesn't recover")
	assert(play(pace, 300, { 1 / 60 }) == "4", "it goes too far")
	-- Even frames that are too few for any limit are slow as well.
	assert(play(Pace.New(3), 10, { 1 / 20 }) == "3 2 1", "a steady 20 is fine")
	assert(play(Pace.New(3), 20, { 0.5 }) == "3 2 1", "a steady 2 is fine")
end)

test("a limit of frames is no weak device, and a hitch isn't either", function()
	for name, lengths in
		{
			["30"] = { 1 / 30 },
			["30 with some noise"] = { 0.0333, 0.0341, 0.0326, 0.0338, 0.0329 },
			["30 on a screen with 144"] = { 5 / 144, 5 / 144, 5 / 144, 5 / 144, 4 / 144 },
			["40"] = { 1 / 40 },
		}
	do
		local pace = Pace.New(3)
		assert(play(pace, 300, lengths) == "3", `a limit of {name} changes something`)
		pace.Step = 1
		assert(play(pace, 100, lengths) == "1 2 3", `a limit of {name} never recovers`)
	end
	for _, usual in { 1 / 60, 1 / 30 } do
		for _, length in { 0.2, 1, 5 } do
			-- One, and one every few seconds.
			local pace = Pace.New(3)
			play(pace, 5, { usual })
			assert(
				play(pace, 6, { length, table.unpack(table.create(1000, usual)) }) == "3",
				`a hitch of {length}`
			)
			local frames = table.create(math.floor(4 / usual), usual)
			table.insert(frames, length)
			local steps = play(Pace.New(3), 120, frames, 3)
			assert(steps == "3", `a hitch of {length} every 4 seconds: {steps}`)
		end
	end
end)

test("detail that is too much is tried less and less often", function()
	local pace = Pace.New(3)
	local changes, late = 0, 0
	local now = 0
	while now < 1800 do
		local before = pace.Step
		-- Runs smoothly up to step 2 only.
		local length = if before >= 3 then SLOW[1 + math.floor(now * 60) % 5] else 1 / 60
		now += length
		Pace.Note(pace, length, 3, 4)
		if pace.Step ~= before then
			changes += 1
			late += if now > 900 then 1 else 0
			assert(pace.Step >= 2 and pace.Step <= 3, `it goes to {pace.Step}`)
		end
	end
	assert(changes >= 3 and changes <= 16, `{changes} changes in half an hour`)
	assert(late <= 6, `{late} of them in the second half`)
end)

test("a game that is slow now and then for its own reasons doesn't keep the detail low", function()
	for _, every in { 120, 240, 600 } do
		local pace = Pace.New(3)
		local now, low = 0, 0
		while now < 3600 do
			-- Eight seconds of loading.
			local length = if now % every < 8 then 1 / 20 else 1 / 60
			now += length
			Pace.Note(pace, length, 3, 4)
			low += if pace.Step < 3 then length else 0
		end
		assert(low < 3600 * 0.45, `slow every {every} seconds: the detail is low for {low} of 3600 seconds`)
	end
end)

--------------------------------------------------------------------------------------------------- mesh

test("the mesh is closed, centred, faces outwards, and every point hangs on its bones", function()
	local mesh, bones = Shape.Mesh(), Shape.Bones()
	assert(#mesh.Triangles < 500, `it has {#mesh.Triangles} triangles`)
	local low, high = create(9, 9, 9), create(-9, -9, -9)
	for index, vertex in mesh.Vertices do
		low, high = vector.min(low, vertex.Position), vector.max(high, vertex.Position)
		local sum = 0
		assert(#vertex.Bones == #vertex.Weights and #vertex.Bones <= 4, `point {index} has odd bones`)
		for place, bone in vertex.Bones do
			assert(bones[bone], `point {index} hangs on nothing`)
			sum += vertex.Weights[place]
		end
		assert(math.abs(sum - 1) < 1e-6, `the weights of point {index} are {sum}`)
	end
	assert(magnitude(low + high) < 1e-5, `its middle is at {(low + high) / 2}`)
	assert(
		magnitude(high - low - create(Shape.Width, Shape.Height, Shape.Thickness)) < 1e-5,
		`it is as large as {high - low}`
	)

	local edges = {}
	local function key(point): string
		return string.format("%.4f %.4f %.4f", point.x, point.y, point.z)
	end
	for index, triangle in mesh.Triangles do
		local a, b, c = mesh.Vertices[triangle[1]], mesh.Vertices[triangle[2]], mesh.Vertices[triangle[3]]
		local facing = vector.cross(b.Position - a.Position, c.Position - a.Position)
		assert(dot(facing, a.Normal + b.Normal + c.Normal) > 0, `triangle {index} faces the wrong way`)
		for _, edge in { { a, b }, { b, c }, { c, a } } do
			local there, back = key(edge[1].Position), key(edge[2].Position)
			edges[`{there}|{back}`] = (edges[`{there}|{back}`] or 0) + 1
			edges[`{back}|{there}`] = (edges[`{back}|{there}`] or 0) - 1
		end
	end
	for edge, count in edges do
		assert(count == 0, `there is a hole at {edge}`)
	end
	for index, bone in bones do
		assert(not bone.Parent or bone.Parent < index, `{bone.Name} comes before its parent`)
	end
end)

Harness.finish()
