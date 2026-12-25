--!nocheck
--[[
	Many bots after one person: 60 and 1000 around a wide corner, over a ramp and through a door, how wide the group is there, how
	many are too near to each other, with lanes and without, and how many requests and rays the worst frame has. Each prints what it
	measured. BOT_CROWD=300 takes that many instead of 1000.

	Ways come from Tests/BotCourse and take 0.08 s, so these numbers say how bots behave, and nothing about Roblox.
]]
local process = require("@lune/process")

local BotCourse = require("./BotCourse")
local BotMap = require("./BotMap")
local Harness = require("./Harness")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test
local MANY = tonumber(process.env.BOT_CROWD) or 1000

--- The ramp goes up 10 studs from 30 to 70.
local function rampAt(_, z)
	return math.clamp((z - 30) / 4, 0, 10)
end

local COURSES = {
	corner = {
		options = {
			walls = { { -30, -360, 30, 60 } },
			gates = { corner = { 30, 60, 75, 105 }, after = { 30, 0, 90, 0 } },
		},
		from = { -60, 0 },
		places = { { -60, 75 }, { 45, 75 }, { 45, -100 } },
	},
	door = {
		options = {
			walls = { { -200, 30, -3, 32 }, { 3, 30, 200, 32 } },
			gates = { door = { -4, 31, 4, 31 }, behind = { -50, 62, 50, 62 } },
		},
		from = { 0, -20 },
		places = { { 0, 100 } },
	},
	ramp = {
		options = {
			heightAt = rampAt,
			-- Whoever is next to the ramp or under it has to go back to where it begins.
			leave = function(place)
				if place.Z > 28 and place.Z < 75 and place.Y < rampAt(0, place.Z) - 1.5 then
					return Vector3.new(place.X, 0, 27)
				end
				return nil
			end,
			closed = { { -200, 28, -5, 72 }, { 5, 28, 200, 72 } },
			gates = { ramp = { -8, 50, 8, 50 } },
		},
		from = { 0, -20 },
		places = { { 0, 130 } },
	},
}

--- Lets a group walk along one of them behind somebody at some studs a second, and then waits for so many seconds. Steps can get
--- fewer rays in a frame than usual.
local function walk(name, count, rest, hasLanes, speed, stepRays)
	local case = COURSES[name]
	local course = BotCourse.new(case.options)
	if name == "ramp" then
		local angle = math.atan2(10, 40)
		BotMap.part(course.world, "Ramp", Vector3.zero, Vector3.new(14, 1, math.sqrt(1700)), {
			CFrame = CFrame.new(0, 5, 50) * CFrame.Angles(-angle, 0, 0) * CFrame.new(0, -0.5, 0),
		})
		BotMap.part(course.world, "Plateau", Vector3.new(0, 5, 170), Vector3.new(400, 10, 200))
	end
	course.Lanes.IsOn = hasLanes
	course.Bots.Budget.StepRays = stepRays or course.Bots.Budget.StepRays
	course.put(case.from[1], case.from[2])
	course.start(count)
	if count > 100 then
		course.live(10)
	end
	course.clear()
	course.lead(case.places, speed or 16)
	course.live(rest)
	local result, away = course.result(), course.away()
	local widths = {}
	for gate, width in result.Widths do
		table.insert(widths, string.format("%s %.1f wide, %d through", gate, width, result[`{gate}Count`]))
	end
	table.sort(widths)
	print(
		string.format(
			"        %s, %d %s lanes, leader at %d: %s; %.1f pairs under 2 studs for 100 that walk; back %d, at most %d; in walls %d; "
				.. "rays %.0f, worst %d; requests %.0f/s, worst frame %d; median %.0f, last %.0f away",
			name,
			count,
			if hasLanes then "with" else "without",
			speed or 16,
			table.concat(widths, "; "),
			result.Near,
			result.Back,
			result.MostBack,
			result.InWalls,
			result.Rays,
			result.WorstRays,
			result.Requests,
			result.WorstRequests,
			away[math.ceil(#away / 2)],
			away[#away]
		)
	)
	course.world:assertNoErrors()
	assert(#away == count, `{#away} of {count} are left`)
	assert(result.WorstRays <= course.Rays.MOST, `{result.WorstRays} rays in one frame`)
	assert(result.WorstRequests <= 34, `{result.WorstRequests} requests in one frame`)
	return result, away
end

test("60 around a wide corner: they go side by side, and nobody is too near", function()
	for _, hasLanes in { true, false } do
		local result, away = walk("corner", 60, 10, hasLanes)
		assert(away[60] < 45, `the last is {away[60]} studs away`)
		assert(result.InWalls <= 5, `somebody was in the wall {result.InWalls} times`)
		assert(result.Near < 2, `{result.Near} of 100 are too near`)
		assert(result.Widths.corner > 9, `the group is {result.Widths.corner} studs wide`)
	end
end)

test("60 around it to somebody who is out of sight: lanes make them wider, and fewer are too near", function()
	local with, away = walk("corner", 60, 20, true, 60)
	assert(away[60] < 45, `the last is {away[60]} studs away`)
	assert(with.InWalls <= 5, `somebody was in the wall {with.InWalls} times`)
	local without = walk("corner", 60, 20, false, 60)
	assert(
		with.Widths.corner > without.Widths.corner * 1.4,
		`lanes make {with.Widths.corner} studs of {without.Widths.corner}`
	)
	assert(with.Near < without.Near, `with lanes {with.Near} are too near, and without {without.Near}`)
end)

test("60 through a door: a short queue, nobody in the wall, and side by side again behind it", function()
	local result, away = walk("door", 60, 12, true)
	assert(away[60] < 60, `the last is {away[60]} studs away`)
	assert(result.InWalls <= 5, `somebody was in the wall {result.InWalls} times`)
	assert(result.Near < 8, `{result.Near} of 100 are too near`)
	assert(result.Widths.door < 5, `they are {result.Widths.door} studs wide in the door`)
	assert(
		result.behindCount > 45 and result.Widths.behind > 9,
		`behind it they are {result.Widths.behind} studs wide`
	)
end)

test(
	"60 through a door with almost no rays: slower, but nobody goes through a wall and nothing fails",
	function()
		local result, away = walk("door", 60, 25, true, 16, 3)
		assert(away[45] < 60, `three quarters are up to {away[45]} studs away`)
		assert(result.InWalls <= 15, `somebody was in the wall {result.InWalls} times`)
	end
)

test("60 up a ramp: all go up on it, and nobody ends below", function()
	local result, away = walk("ramp", 60, 14, true)
	assert(result.rampCount >= 58, `{result.rampCount} went over the ramp`)
	assert(away[57] < 45, `the last but three is {away[57]} studs away`)
	assert(result.Near < 6, `{result.Near} of 100 are too near`)
end)

test(
	`{MANY} around a wide corner: they flow, each frame has its limits, and hardly anybody is in a wall`,
	function()
		local result, away = walk("corner", MANY, 25, true)
		assert(result.cornerCount > math.min(MANY * 0.7, 330), `only {result.cornerCount} got around it`)
		assert(result.Near < 12, `{result.Near} of 100 are too near`)
		assert(result.InWalls < MANY / 10, `somebody was in the wall {result.InWalls} times`)
		assert(away[1] < 25, `the first is {away[1]} studs away`)
	end
)

test(`{MANY} across open ground: all get there`, function()
	local course = BotCourse.new({ floor = Vector3.new(1600, 4, 1600) })
	course.put(-100, 0)
	course.start(MANY)
	course.live(8)
	course.clear()
	course.lead({ { 100, 0 }, { 100, 100 } }, 16)
	course.live(12)
	local result, away = course.result(), course.away()
	print(
		string.format(
			"        open, %d: %.1f pairs under 2 studs for 100 that walk; back %d, at most %d; rays %.0f, worst %d; "
				.. "requests %.0f/s, worst frame %d; median %.0f, last %.0f away",
			MANY,
			result.Near,
			result.Back,
			result.MostBack,
			result.Rays,
			result.WorstRays,
			result.Requests,
			result.WorstRequests,
			away[math.ceil(#away / 2)],
			away[#away]
		)
	)
	assert(#away == MANY, `{#away} are left`)
	-- The disc is as wide as so many need.
	assert(away[#away] < 20 + 5 * math.sqrt(MANY), `the last is {away[#away]} studs away`)
	assert(result.WorstRays <= course.Rays.MOST, `{result.WorstRays} rays in one frame`)
	course.world:assertNoErrors()
end)

Harness.finish()
