--!nocheck
--[[
	How the cloth of the SmartCape add-on moves, how much each cape is worth, and the mesh. These run the modules
	alone, without a character.
]]

local fs = require("@lune/fs")

local Harness = require("../Harness")

local test = Harness.test
local create, dot, magnitude = vector.create, vector.dot, vector.magnitude

local world = Harness.new({ addons = { SmartCape = "addons/SmartCape/src" } })
local addon = world.game.ServerScriptService.Keystone.Addons.SmartCape
local Shape = world:require(addon.Shape)
local Solver = world:require(addon.Client.Solver)
local Levels = world:require(addon.Client.Levels)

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

test("levels follow the height on the screen and don't flicker", function()
	for height, level in { [0.2] = 3, [0.05] = 2, [0.02] = 1, [0.01] = 0, [0] = 0 } do
		assert(Levels.Wanted(height, 0) == level, `{height} gets level {Levels.Wanted(height, 0)}`)
	end
	for level, height in { 0.015, 0.035, 0.07 } do
		for _, near in { height * 0.85, height * 1.15 } do
			assert(Levels.Wanted(near, level) == level, `{near} leaves level {level}`)
			assert(Levels.Wanted(near, level - 1) == level - 1, `{near} leaves level {level - 1}`)
		end
	end
end)

test("each device moves no more capes than it can take", function()
	for name, expected in { Weak = "0 4 12 44", Touch = "4 8 16 32", Strong = "12 20 28 0" } do
		local capes = newCapes(60, 0.5)
		Levels.Assign(capes, Levels[name], 1, 100)
		assert(tally(capes) == expected, `{name} has {tally(capes)}, not {expected}`)
	end
	local capes = newCapes(60, 0.5)
	Levels.Assign(capes, Levels.Strong, 1, 40)
	assert(tally(capes) == "12 20 8 20", `with a limit of 40 there are {tally(capes)}`)
	-- The player's own is the smallest here and still comes first.
	capes = newCapes(60, 0.5)
	capes[60].IsOwn = true
	local own = capes[60]
	Levels.Assign(capes, Levels.Weak, 0.1, 40)
	assert(own.Level == 2, `the own cape is at level {own.Level}`)
end)

test("a device that needs too long moves fewer, and more again later", function()
	local load = Levels.NewLoad()
	for _ = 1, 29 do
		Levels.Measure(load, Levels.Weak, 1e-3, 1 / 30)
	end
	assert(load.Share == 1, "it reacts to a moment")
	for _ = 1, 600 do
		Levels.Measure(load, Levels.Weak, 1e-3, 1 / 30)
	end
	assert(load.Share < 0.2 and load.Share >= 0.1, `the share is {load.Share}`)
	for _ = 1, 3000 do
		Levels.Measure(load, Levels.Weak, 1e-5, 1 / 30)
	end
	assert(load.Share == 1, `the share is {load.Share} later`)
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

test("the licence is in the model", function()
	local text = addon.License.Value
	assert(text == fs.readFile("LICENSE") and string.find(text, "Permission is hereby granted"), "it is not")
end)

Harness.finish()
