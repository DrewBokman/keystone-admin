--!nocheck
--[[
	Features/Bots/Server/Bots, how the bots find and walk their ways: straight on, however late Roblox answers, through
	sharp turns, after somebody who jumps, and without any answers. And what is behind that: how fast it asks, who comes
	first, where somebody gets onto a new way, who keeps away from whom, and who has which place.
]]

local BotCourse = require("./BotCourse")
local Harness = require("./Harness")

local Vector3 = Harness.types.Vector3
local Random = Harness.types.Random
local test = Harness.test

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} should be {expected} and is {actual}`, 2)
	end
end

local function near(actual, expected, what)
	if math.abs(actual - expected) > 1e-3 then
		error(`{what} should be {expected} and is {actual}`, 2)
	end
end

--- A module of the bots, by its name.
local function get(course, name)
	return course.world:require(course.world.root.proxy.Features.Bots.Server.Bots[name])
end

--- Lets nobody go anywhere without a way.
local function forbidStraight(course)
	get(course, "Places").IsFree = function()
		return false
	end
end

--- Nobody is farther away than this once the leader has been standing for a few seconds.
local function checkThere(course, most)
	local away = course.away()
	assert(away[#away] < most, `the last is {away[#away]} studs away`)
end

------------------------------------------------------------------------------------- late answers

for _, late in { 0, 0.1, 0.5, 2 } do
	for _, kind in { "by ways only", "by sight" } do
		test(`nobody walks back and forth in a straight line, {kind}, with answers after {late} s`, function()
			local course = BotCourse.new({})
			course.answer = function()
				return late
			end
			if kind == "by ways only" then
				forbidStraight(course)
			end
			course.put(-100, 0)
			course.start(12)
			-- They have begun to walk by then.
			course.lead({ { -70, 0 } }, 16)
			course.clear()
			course.lead({ { 100, 0 } }, 16)
			local result = course.result()
			expect(result.Back, 0, "how often somebody turned around")
			-- What an answer says is as old as itself and the one before by the time that it is used up.
			checkThere(course, 45 + 32 * late)
			course.live(4 + 6 * late)
			checkThere(course, 20)
			assert(result.WorstRequests <= 12, `{result.WorstRequests} requests in one frame`)
			course.world:assertNoErrors()
		end)
	end
end

test("sharp turns: each turns around as often as the leader does, and no more", function()
	for _, late in { 0.1, 0.5 } do
		local course = BotCourse.new({})
		course.answer = function()
			return late
		end
		forbidStraight(course)
		course.start(12)
		course.lead({ { 60, 0 }, { 60, 50 }, { 0, 50 }, { 60, 45 }, { -40, 0 } }, 16)
		course.live(4)
		local result = course.result()
		-- One at each of the two sharp ones, and one for those whom the leader comes toward.
		assert(result.MostBack <= 4, `with {late} s somebody turned around {result.MostBack} times`)
		checkThere(course, 20)
		course.world:assertNoErrors()
	end
end)

test("after somebody who jumps all the time they stay on the ground and go straight on", function()
	local course = BotCourse.new({})
	forbidStraight(course)
	course.start(12)
	course.lead({ { 30, 0 } }, 16)
	course.clear()
	local highest = 0
	local live = course.live
	course.live = function(seconds)
		live(seconds)
		for _, copy in course.Copies.GetAll() do
			highest = math.max(highest, copy.Place.Y)
		end
	end
	course.lead({ { 160, 0 } }, 16, function(t)
		return 7 * math.abs(math.sin(t * 4))
	end)
	local result = course.result()
	expect(result.Back, 0, "how often somebody turned around")
	assert(highest < 3.3 and result.Lowest > 2.7, `they went from {result.Lowest} to {highest}`)
	checkThere(course, 45)
	course.world:assertNoErrors()
end)

------------------------------------------------------------------------------------- dangers

test("300 in the middle of a danger: each soon knows where to run", function()
	local course = BotCourse.new({ floor = Vector3.new(1000, 4, 1000) })
	local Mind, bots = get(course, "Mind"), {}
	local think = Mind.Think
	Mind.Think = function(bot, ...)
		bots[bot.Id] = bot
		return think(bot, ...)
	end
	course.start(300)
	course.lead({ { 60, 0 } }, 16)
	local place = course.map.owner.Character.HumanoidRootPart.Position
	course.world:require(course.world.root.proxy.Server.Services.Dangers).Note("test", place, 60, 8)
	local count = 0
	for _ in bots do
		count += 1
	end
	expect(count, 300, "how many had a thought")
	local lost, longest = {}, 0
	course.live(3, function(passed)
		for id, bot in bots do
			local isLost = bot.Plan.Kind == "flees" and not bot.Plan.Goal
			lost[id] = if isLost then (lost[id] or 0) + passed else 0
			longest = math.max(longest, lost[id])
		end
	end)
	assert(longest < 0.6, `one ran for {longest} s without knowing where to`)
	-- In 3 seconds they get 51 studs far at most, without turning around first.
	for _, copy in course.Copies.GetAll() do
		local away = ((copy.Place - place) * Vector3.new(1, 0, 1)).Magnitude
		assert(away > 40, `one is still {away} studs from the middle of it`)
	end
	course.world:assertNoErrors()
end)

----------------------------------------------------------------------------- no answers

for _, kind in { "fail", "none" } do
	test(
		`around a corner without answers ({kind}) nobody runs into the wall for ever, and all come once there are some`,
		function()
			local course = BotCourse.new({ walls = { { -30, -200, 30, 30 } } })
			course.put(-60, 0)
			course.start(15)
			course.answer = function()
				return kind
			end
			course.lead({ { -60, 45 }, { 45, 45 }, { 45, -20 } }, 16)
			course.live(4)
			local result = course.result()
			expect(result.InWalls, 0, "how often somebody was in the wall")
			assert(result.Requests < 60, `{result.Requests} requests in a second although nothing comes back`)
			course.answer = function()
				return 0.1
			end
			course.live(25)
			checkThere(course, 22)
			course.world:assertNoErrors()
		end
	)
end

test("the rate falls when answers take long or fail, and comes back slowly", function()
	local course = BotCourse.new({})
	local Routes = course.Routes
	local late = 0.08
	course.answer = function()
		return late
	end
	local function ask(count, seconds)
		for _ = 1, seconds * 10 do
			for _ = 1, count / 10 do
				Routes.Ask({
					From = function()
						return Vector3.zero
					end,
					Goal = Vector3.new(50, 0, 0),
					Scale = 1,
					Away = 0,
					IsAvoided = function()
						return false
					end,
					Answer = function() end,
				})
			end
			-- Nobody has a bot, so nothing calls it but this.
			for _ = 1, 6 do
				course.world:step(1 / 60)
				Routes.Step(course.world.scheduler.now, math.huge)
				course.Rays.Used = 0
			end
		end
	end
	local before = Routes.Rate
	ask(100, 3)
	assert(Routes.Rate > before, `the rate stayed at {Routes.Rate}`)
	ask(100, 30)
	expect(Routes.Rate, Routes.MOST, "the rate after a while")
	late = 0.6
	ask(100, 2)
	assert(Routes.Rate <= Routes.MOST / 4, `the rate is {Routes.Rate} with slow answers`)
	ask(100, 6)
	expect(Routes.Rate, Routes.LEAST, "the rate with slow answers for long")
	late = 0.08
	ask(20, 5)
	assert(
		Routes.Rate > Routes.LEAST and Routes.Rate < Routes.MOST / 4,
		`the rate is {Routes.Rate} after 5 s`
	)
	ask(20, 40)
	assert(Routes.Rate > Routes.MOST / 2, `the rate is {Routes.Rate} after 45 s`)
	late = "fail"
	ask(20, 6)
	assert(Routes.Rate < 60, `the rate is {Routes.Rate} with errors`)
end)

test("whoever is near comes first, but nobody waits for ever, and no frame gets too many", function()
	local course = BotCourse.new({})
	local Routes = course.Routes
	Routes.Rate = 100
	local world = course.world
	-- Answers that neither raise the rate nor lower it.
	course.answer = function()
		return 0.2
	end
	local order, waited, most = {}, 0, 0
	local function ask(name, away)
		local since = world.scheduler.now
		Routes.Ask({
			From = function()
				return Vector3.zero
			end,
			Goal = Vector3.new(50, 0, 0),
			Scale = 1,
			Away = away,
			IsAvoided = function()
				return false
			end,
			Answer = function()
				table.insert(order, name)
				if name == "far" then
					waited = world.scheduler.now - since
				end
			end,
		})
	end
	for frame = 1, 60 * 32 do
		if frame == 60 then
			ask("far", 900)
		end
		-- Three times as many as it can do, so those who came before have to go first.
		for _ = 1, 5 do
			ask("near", 10)
		end
		local before = course.requests
		world:step(1 / 60)
		Routes.Step(world.scheduler.now, math.huge)
		course.Rays.Used = 0
		if frame > 10 then
			most = math.max(most, course.requests - before)
		end
	end
	expect(order[1], "near", "who came first")
	assert(waited > 0.5 and waited < 28, `the one far away waited {waited} s`)
	assert(most <= 4, `{most} in one frame`)
	-- A thousand at once are spread as well.
	Routes.Clear()
	Routes.Rate = 1000
	most = 0
	for _ = 1, 1000 do
		ask("all", 0)
	end
	for _ = 1, 60 do
		local before = course.requests
		world:step(1 / 60)
		Routes.Step(world.scheduler.now, math.huge)
		course.Rays.Used = 0
		most = math.max(most, course.requests - before)
	end
	assert(most <= 34, `{most} of a thousand in one frame`)
	Routes.Clear()
	local queued, running = Routes.Count()
	expect(queued + running, 0, "who waits after that")
end)

------------------------------------------------------------------------------------- what is behind it

test("a new way is joined where somebody is by now", function()
	local Joins = get(BotCourse.new({}), "Joins")
	local function walk(x, z)
		return { Place = Vector3.new(x, 0, z), How = "walk" }
	end
	local route = { walk(20, 0), walk(20, 30) }
	expect(Joins.Find(Vector3.new(8, 0, 1), Vector3.zero, route, 0), 1, "what comes next on the first part")
	expect(Joins.Find(Vector3.new(21, 0, 9), Vector3.zero, route, 0), 2, "what comes next on the second")
	expect(
		(Joins.Find(Vector3.new(0, 0, 25), Vector3.zero, route, 0)),
		nil,
		"what comes next far away from it"
	)
	expect(
		(Joins.Find(Vector3.new(8, 12, 1), Vector3.zero, route, 0)),
		nil,
		"what comes next on the floor above"
	)
	near(Joins.LengthOf(Vector3.new(10, 0, 0), route, 1), 40, "what is left of it")
	local old = { walk(30, 0) }
	local east = Vector3.new(1, 0, 0)
	assert(
		Joins.IsOldBetter(Vector3.new(10, 0, 0), east, old, 1, { walk(5, 0), walk(5, 3), walk(32, 3) }, 1),
		"it turns around for a way that isn't shorter"
	)
	assert(
		not Joins.IsOldBetter(Vector3.new(10, 0, 0), east, old, 1, { walk(-20, 0) }, 1),
		"it goes on although the goal is behind it"
	)
end)

test("who is near is found without looking at everybody, and nobody walks into who is in front", function()
	local Apart = get(BotCourse.new({}), "Apart")
	local grid = Apart.new()
	local random = Random.new(3)
	local places = {}
	for step = 1, 2400 do
		local id = if step <= 400 then step else random:NextInteger(1, 400)
		if step > 400 and step % 7 == 0 then
			Apart.Remove(grid, id)
			places[id] = nil
		else
			places[id] = { random:NextNumber(-60, 60), random:NextNumber(-60, 60) }
			Apart.Set(grid, id, places[id][1], places[id][2], 0)
		end
	end
	for _, reach in { 3, 12, 1000 } do
		local found, right = {}, 0
		local count = Apart.Near(grid, 5, -3, reach, found)
		for id, place in places do
			if (place[1] - 5) ^ 2 + (place[2] + 3) ^ 2 <= reach * reach then
				right += 1
				assert(table.find(found, id), `{id} is missing within {reach}`)
			end
		end
		expect(count, right, `who is within {reach}`)
	end

	--- Two pushes and the speed of one that goes to the right.
	local function feel(id)
		return Apart.Feel(grid, id, 2.9, 2.3, 1, 0, 1, 0.1)
	end
	grid = Apart.new()
	Apart.Set(grid, 1, 0, 0, 0)
	Apart.Set(grid, 2, 1.45, 0, 0)
	local x, z, most = feel(1)
	near(x, -0.5, "the push")
	near(z, 0, "the push to the side")
	expect(most, math.huge, "how fast it goes past one that stands")
	-- One that walks in front, on its own and on another floor, next to it and toward it.
	Apart.SetWay(grid, 2, 1, 0, 10, 0)
	_, _, most = feel(1)
	assert(most < 10, `it goes {most} right behind one that goes 10`)
	Apart.Set(grid, 2, 2.3, 0, 0)
	_, _, most = feel(1)
	near(most, 10, "how fast it goes behind one that is as far as it should be")
	Apart.Set(grid, 2, 2.3, 0, 12)
	x, _, most = feel(1)
	expect(most, math.huge, "how fast it goes under somebody")
	expect(x, 0, "the push from the floor above")
	Apart.Set(grid, 2, 0.5, 2.2, 0)
	_, _, most = feel(1)
	expect(most, math.huge, "how fast it goes next to one")
	Apart.Set(grid, 2, 2.3, 0, 0)
	Apart.SetWay(grid, 2, -1, 0, 10, 0)
	_, _, most = feel(1)
	expect(most, math.huge, "how fast it goes past one that comes toward it")
	-- That one has gone on by a stud in this step, and was as far as it should be before.
	Apart.SetWay(grid, 2, 1, 0, 10, 1)
	Apart.Set(grid, 2, 3.3, 0, 0)
	_, _, most = feel(1)
	near(most, 10, "how fast it goes behind one that was first in this step")
	-- Each is in the way of the other: one of them goes.
	Apart.Set(grid, 2, 1.5, 1.5, 0)
	Apart.SetWay(grid, 2, 0, -1, 10, 0)
	Apart.SetWay(grid, 1, 1, 0, 10, 0)
	_, _, most = feel(1)
	local _, _, others = Apart.Feel(grid, 2, 2.9, 2.3, 0, -1, 1, 0.1)
	assert((most == math.huge) ~= (others == math.huge), `they go {most} and {others}`)

	Apart.SetWay(grid, 2, nil, nil)
	Apart.Set(grid, 2, 0, 0, 0)
	x, z = feel(1)
	local otherX, otherZ = feel(2)
	assert(
		math.abs(x + otherX) + math.abs(z + otherZ) < 1e-6 and x * x + z * z > 0.9,
		"two in one place stay there"
	)
	for id = 3, 1000 do
		Apart.Set(grid, id, id / 1e4, 0, 0)
	end
	x, z = feel(1)
	assert(x * x + z * z <= 9.01, "a crowd pushes without an end")
	for id = 1, 1000 do
		Apart.Remove(grid, id)
		Apart.Remove(grid, id)
	end
	expect(grid.Count, 0, "who is left")
	expect((next(grid.Cells)), nil, "cells that are left")
	expect(Apart.Near(grid, 0, 0, 100, {}), 0, "who is near then")
	for name, list in grid do
		if type(list) == "table" and name ~= "Spare" then
			expect((next(list)), nil, `what is left in {name}`)
		end
	end
end)

test("each has a place of their own behind the leader", function()
	local Crew = get(BotCourse.new({}), "Crew")
	local crew = Crew.new(Vector3.zero, 3.5)
	for id = 1, 1000 do
		Crew.Add(crew, id * 3, Vector3.new(id % 30, 0, id // 30))
	end
	expect(Crew.Count(crew), 1000, "how many there are")
	local function checkApart(when)
		local places = {}
		for id = 1, 1000 do
			local x, z = Crew.PlaceOf(crew, id * 3)
			if x then
				local cell = math.floor(x / 4) * 10000 + math.floor(z / 4)
				for aside = -10000, 10000, 10000 do
					for along = -1, 1 do
						for _, other in places[cell + aside + along] or {} do
							local away = math.sqrt((other[1] - x) ^ 2 + (other[2] - z) ^ 2)
							assert(away > 2, `{when} two places are {away} studs apart`)
						end
					end
				end
				places[cell] = places[cell] or {}
				table.insert(places[cell], { x, z })
			end
		end
	end
	checkApart("at first")
	-- While the leader walks back through them, nobody moves.
	Crew.Move(crew, Vector3.new(0, 0, -20))
	local x, z = Crew.PlaceOf(crew, 3)
	for step = 1, 60 do
		Crew.Move(crew, Vector3.new(0, 0, -20 + step))
	end
	local againX, againZ = Crew.PlaceOf(crew, 3)
	assert(x == againX and z == againZ, "somebody has to move although the leader walks toward them")
	Crew.Move(crew, Vector3.new(0, 0, -500))
	local nearest = math.huge
	for id = 1, 1000 do
		local _, placeZ = Crew.PlaceOf(crew, id * 3)
		nearest = math.min(nearest, placeZ + 500)
	end
	assert(nearest > 4 and nearest < 9, `the nearest is {nearest} studs behind the leader`)
	-- Sides are those of a walker: to the right of somebody who goes along -Z is +X.
	for id = 1, 1000 do
		local placeX = Crew.PlaceOf(crew, id * 3)
		local side = Crew.SideOf(crew, id * 3, 0, -1)
		assert(math.abs(side) <= 1 and side * (placeX - crew.X) >= 0, `{placeX - crew.X} is at {side}`)
	end
	-- When half of them go, the others move in.
	for id = 1, 1000, 2 do
		Crew.Remove(crew, id * 3)
		Crew.Remove(crew, id * 3)
	end
	expect(Crew.Count(crew), 500, "how many are left")
	assert(crew.Last <= 512, `the outermost has place {crew.Last}`)
	checkApart("after some went")
	expect((Crew.PlaceOf(crew, 3)), nil, "the place of one who is gone")
	for id = 2, 1000, 2 do
		Crew.Remove(crew, id * 3)
	end
	expect(Crew.Count(crew) + crew.Last, 0, "who is left in the end")
	Crew.Add(crew, 7)
	assert(Crew.PlaceOf(crew, 7), "nobody can come any more")
end)

test("lanes: outside goes wide, a door has only one, and nobody is led off an edge", function()
	local course = BotCourse.new({
		floor = Vector3.new(400, 4, 400),
		walls = { { -30, -100, 30, 30 }, { -100, 100, -3, 102 }, { 3, 100, 100, 102 } },
	})
	local Lanes, Rays = course.Lanes, course.Rays
	local function find(from, corner, next, lane, width)
		Rays.Used = 0
		return Lanes.Find(from, corner, next, lane, width, 1)
	end
	local from, corner, next = Vector3.new(-20, 0, 32), Vector3.new(32, 0, 32), Vector3.new(32, 0, -60)
	-- The turn is to the left, so the left lane is the inner one.
	local places = {}
	for index, lane in { -1, 0, 1 } do
		places[index] = find(from, corner, next, lane, 10)
	end
	local inner, middle, outer = table.unpack(places)
	assert((inner - corner).Magnitude < 1, `the inner one passes at {inner}`)
	assert(outer.X > middle.X + 5 and outer.Z > middle.Z + 5, `outside is {outer} and the middle {middle}`)
	assert((outer - corner).Magnitude < 36, `the outer one passes at {outer}`)
	for _, lane in { -1, 0, 1 } do
		local spot =
			find(Vector3.new(lane * 8, 0, 80), Vector3.new(0, 0, 101), Vector3.new(0, 0, 140), lane, 10)
		assert(math.abs(spot.X) < 1.6, `lane {lane} goes through the door at {spot}`)
	end
	-- The floor ends at 200.
	local spot = find(Vector3.new(150, 0, 190), Vector3.new(195, 0, 190), Vector3.new(195, 0, 100), 1, 10)
	assert(spot.X < 200 and spot.Z < 200, `it leads over the edge to {spot}`)
	-- Without rays it says so, and is asked again.
	Rays.Used = Rays.MOST
	expect(Lanes.Find(from, corner, next, 1, 10, 1), nil, "a lane without rays")
	Rays.Used = 0
end)

test("nothing is left of any of it once they are gone, however often", function()
	local course = BotCourse.new({ walls = { { -30, -200, 30, 30 } } })
	local Legs = course.Legs
	local first
	for round = 1, 4 do
		course.put(-60, 0)
		course.start(40)
		course.lead({ { -60, 45 }, { 20, 45 } }, 16)
		-- In the middle of it, with requests under way.
		local ok, message = course.map.run(course.map.owner, "clearbots")
		assert(ok, message)
		course.live(1)
		local queued, running = course.Routes.Count()
		expect(queued + running, 0, "requests that are left")
		expect(Legs.Grid.Count, 0, "bots in the grid")
		expect(#course.Copies.GetAll(), 0, "bodies that are left")
		local requests, rays = course.requests, course.Rays.Total
		course.live(5)
		expect(course.requests, requests, "requests without a bot")
		expect(course.Rays.Total, rays, "rays without a bot")
		local count = #course.world.game.Workspace:GetDescendants()
		first = first or count
		expect(count, first, `instances after round {round}`)
	end
	course.world:assertNoErrors()
end)

Harness.finish()
