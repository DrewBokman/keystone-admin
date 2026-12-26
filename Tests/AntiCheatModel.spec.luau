--[[
	The model behind the movement checks: how often it is wrong about honest players, and how soon it notices
	cheats. It is driven with made-up tracks over made-up connections, so passing shows that the design holds, and
	not that it works in Roblox. The server's part is in AntiCheatMovement.spec.luau.
]]
local Harness = require("./Harness")
local Tracks = require("./Fixtures/anticheat/Tracks")

local test = Harness.test

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

local Model
do
	local world = Harness.new():bootServer()
	Model = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Model)
end

local GRAVITY, JUMP = Tracks.GRAVITY, Tracks.JUMP_POWER
local FREE = { Speed = 0, Rise = 0, FreeAir = false, Walls = false, Any = false }
local ORDER = { "good", "mobile", "awful", "jitter300", "freeze2s20", "freeze5s300" }
--- Those that only count.
local UNSCORED = { Drop = true, Blink = true }

--- A sample of someone who stands on the ground, with some fields changed.
local function sampleOf(fields)
	local sample = {
		At = 0,
		X = 0,
		Y = 0,
		Z = 0,
		Floor = 0,
		CarriedX = 0,
		CarriedY = 0,
		CarriedZ = 0,
		FloorSpeed = 0,
		WalkSpeed = 16,
		JumpSpeed = JUMP,
		JumpHeight = JUMP * JUMP / (2 * GRAVITY),
		Gravity = GRAVITY,
		Factor = 1.12,
		NormalSpeed = 0,
		Ping = 0.05,
		Limits = FREE,
		Skip = false,
		HasPads = false,
		KnowsTeleports = true,
	}
	for key, value in fields do
		sample[key] = value
	end
	return sample
end

--- What the model finds in the samples of Tracks.network. The options are more fields for every sample.
local function judge(samples, net, options)
	local first = samples[1]
	local state = Model.new(first.t, first.x, first.y, 0)
	local all = {}
	for index = 2, #samples do
		local s = samples[index]
		if options and options.announce and s.floor ~= samples[index - 1].floor then
			-- The track is put up there, as by a command.
			Model.Arrive(state, s.x, s.y, 0, 0.75, false)
		end
		local sample = sampleOf({
			At = s.t,
			X = s.x,
			Y = s.y,
			Floor = s.floor,
			WalkSpeed = s.walk,
			Ping = net.base * 2,
		})
		for key, value in if options then options.fields or {} else {} do
			sample[key] = value
		end
		for _, found in Model.Step(state, sample) do
			table.insert(all, found)
		end
	end
	return all, state
end

local function countScored(found)
	local count = 0
	for _, entry in found do
		if not UNSCORED[entry.Check] then
			count += 1
		end
	end
	return count
end

--- Incidents that give points, per hour of honest play.
local function rate(kind, number, name, players, options)
	local count = 0
	for _ = 1, players do
		local samples = Tracks.network(Tracks.truth(600, kind, number), Tracks.nets[name])
		count += countScored(judge(samples, Tracks.nets[name], options))
	end
	return count / players * 6
end

test("2000 minutes of walking and jumping on six connections give nothing", function()
	math.randomseed(11)
	for _, name in ORDER do
		same(rate("walk", 1, name, 34), 0, name)
	end
end)

test("stairs, long falls, launch pads and a lowered speed are fine", function()
	math.randomseed(12)
	for _, name in ORDER do
		same(rate("stairs", 1, name, 8), 0, `stairs, {name}`)
		same(rate("fall", 500, name, 8, { announce = true }), 0, `fall, {name}`)
		same(rate("pad", 200, name, 8, { fields = { HasPads = true } }), 0, `pad, {name}`)
		local lowered = rate("lowered", 1, name, 8)
		assert(lowered <= if Tracks.nets[name].len >= 2 then 2 else 0, `lowered, {name}: {lowered}`)
	end
end)

--- The most points that a player has at any time from incidents of 10 points, and the share of the time with 30.
local function scoreOf(found, seconds)
	local score, recent, last, over = 0, 0, 0, 0
	local from = 0
	for index = 1, #found + 1 do
		local entry = found[index]
		local at = if entry then entry.At else seconds
		if score >= 30 then
			-- Until it has faded below, or the next one.
			over += math.min(at - from, 180 * math.log(score / 30, 2))
		end
		score *= 0.5 ^ ((at - from) / 180)
		from = at
		if entry then
			recent *= 0.5 ^ ((at - last) / 60)
			last = at
			score = math.min(60, score + 10 * entry.Strength * math.max(0.2, 0.6 ^ recent))
			recent += 1
		end
	end
	return over / seconds
end

test("hard knockbacks are rarely taken for speed, and never add up", function()
	math.randomseed(13)
	for _, speed in { 50, 80, 120 } do
		local over, total = 0, 0
		for _, name in ORDER do
			local count, players = 0, 5
			for _ = 1, players do
				local samples = Tracks.network(Tracks.truth(1200, "knock", speed), Tracks.nets[name])
				local found = judge(samples, Tracks.nets[name])
				local scored = {}
				for _, entry in found do
					if not UNSCORED[entry.Check] then
						same(entry.Check, "Speed")
						table.insert(scored, entry)
					end
				end
				count += #scored
				over += scoreOf(scored, 1200)
				total += 1
			end
			local hourly = count / players * 3
			assert(hourly <= 13, `{speed}, {name}: {hourly} an hour`)
		end
		assert(over / total <= 0.001, `{speed}: 30 points for {over / total * 100} % of the time`)
	end
end)

--- The share of players who are noticed and the median time to it.
local function notice(kind, number, name, start, players)
	local first = {}
	for _ = 1, players do
		local samples = Tracks.network(Tracks.truth(60, kind, number), Tracks.nets[name])
		local earliest = nil
		for _, entry in judge(samples, Tracks.nets[name]) do
			if not UNSCORED[entry.Check] then
				earliest = math.min(earliest or math.huge, entry.At)
			end
		end
		if earliest then
			table.insert(first, earliest - start)
		end
	end
	table.sort(first)
	return #first / players, first[math.ceil(#first / 2)] or math.huge
end

test("cheats are noticed as soon as the design promises", function()
	math.randomseed(14)
	-- Kind, number, when it starts, and the medians on good, mobile and awful connections, with a quarter added.
	for _, case in
		{
			{ "speed", 1.25, 0, 12.8, 14.5, 17.4 },
			{ "speed", 1.5, 0, 4.3, 5.3, 6.3 },
			{ "speed", 2, 0, 1.9, 2.4, 3 },
			{ "speed", 5, 0, 0.7, 0.8, 1 },
			{ "hop", 3, 5, 4, 5.3, 4 },
			{ "hop", 10, 5, 19, 10, 10 },
			{ "hopwalk", 1.3, 0, 5, 10.3, 14 },
			{ "hopwalk", 1.7, 0, 2.5, 3.7, 5 },
			{ "fly", 0, 5, 1, 1, 1 },
			{ "glide", 10, 5, 1, 1, 2.2 },
			{ "airjump", 0, 5, 1, 1, 1 },
			{ "high", 1.4, 0, 26, 26, 31 },
			{ "floors", 30, 10, 0.5, 0.5, 0.6 },
		}
	do
		for index, name in { "good", "mobile", "awful" } do
			local kind, number = case[1], case[2]
			local share, median = notice(kind, number, name, case[3], 20)
			assert(share >= 0.95, `{kind} {number}, {name}: only {share * 100} % noticed`)
			assert(median <= case[3 + index], `{kind} {number}, {name}: {median} s`)
		end
	end
end)

test("the speed that is measured is the real one", function()
	math.randomseed(15)
	for _, name in { "good", "mobile", "freeze2s20" } do
		local bands = {}
		for _ = 1, 10 do
			local samples = Tracks.network(Tracks.truth(120, "sprint", 24), Tracks.nets[name])
			for _, found in judge(samples, Tracks.nets[name]) do
				if found.Check == "Speed" then
					table.insert(bands, found.Band)
				end
			end
		end
		table.sort(bands)
		local median = bands[#bands // 2]
		assert(math.abs(median / 1.5 - 1) < 0.06, `{name}: {median}`)
		assert(bands[#bands // 10] > 1.4 and bands[#bands * 9 // 10] < 1.65, name)
	end
end)

--- Runs a movement through the model at one sample per 0.15 s. step(sample, seconds) fills in each sample.
local function drive(seconds, step, look)
	local first = sampleOf({})
	step(first, 0)
	local state = Model.new(0, first.X, first.Y, 0)
	local all = {}
	for index = 1, math.floor(seconds / 0.15) do
		local sample = sampleOf({ At = index * 0.15 })
		step(sample, index * 0.15, state)
		for _, found in Model.Step(state, sample, look) do
			table.insert(all, found)
		end
	end
	return all, state
end

test("whatever carries players doesn't count as their speed", function()
	-- A platform that goes back and forth, seen by the player 0.3 seconds late.
	local function place(at)
		return 60 * math.abs(at / 4 % 2 - 1)
	end
	local found = drive(60, function(sample, at)
		sample.X = place(at - 0.3) + math.sin(at) * 3
		sample.CarriedX = place(at) - place(at - 0.15)
		sample.FloorSpeed = math.abs(sample.CarriedX) / 0.15
	end)
	same(countScored(found), 0, "platform")

	-- A conveyor stands still and pushes.
	same(
		countScored(drive(60, function(sample, at)
			sample.X = at * (16 + 30)
			sample.FloorSpeed = 30
		end)),
		0,
		"conveyor"
	)
	assert(countScored(drive(60, function(sample, at)
		sample.X = at * (16 + 30)
	end)) > 5, "the same without a conveyor")

	-- An elevator that is 40 studs a second fast.
	same(
		countScored(drive(6, function(sample, at)
			sample.Y = at * 40
			sample.Floor = at * 40
			sample.CarriedY = 6
		end)),
		0,
		"elevator"
	)
end)

test("a place's own factor and top speed count", function()
	local function run(fields)
		return countScored(drive(60, function(sample, at)
			sample.X = at * 24
			for key, value in fields do
				sample[key] = value
			end
		end))
	end
	assert(run({}) > 5, "24 studs a second")
	same(run({ Factor = 1.55 }), 0, "learned")
	same(run({ WalkSpeed = math.huge }), 0, "no limit")
	-- Somebody who can't walk is pushed around by others.
	same(
		countScored(drive(60, function(sample, at)
			sample.X = at * 8
			sample.WalkSpeed, sample.JumpSpeed, sample.JumpHeight = 0, 0, 0
		end)),
		0,
		"pushed"
	)
	same(run({ NormalSpeed = 24 }), 0, "said by the experience")
	same(
		run({ Limits = { Speed = 30, Rise = 0, FreeAir = false, Walls = false, Any = false } }),
		0,
		"allowed"
	)
end)

test("ladders and water hold, and walls only for six hops", function()
	-- Slowly up, with a pause now and then.
	local function climb(hold)
		return countScored(drive(60, function(sample, at)
			sample.Y = at * 10
			sample.Floor = if at < 0.5 then sample.Y else nil
		end, {
			GetHold = function()
				return hold
			end,
			GetPush = function()
				return nil
			end,
		}))
	end
	same(climb("held"), 0, "held")
	assert(climb(nil) > 5, "nothing to hold on to")

	-- Jumps from one wall to the next, each 7 studs up.
	local hops = 0
	local function hop(count)
		hops = 0
		return countScored(drive(count * 0.6, function(sample, at)
			local during = at % 0.6
			sample.Y = math.floor(at / 0.6) * 6 + 50 * during - GRAVITY / 2 * during * during
			sample.Floor = if at < 0.3 then 0 else nil
		end, {
			GetHold = function()
				hops += 1
				return "wall"
			end,
			GetPush = function()
				return nil
			end,
		}))
	end
	same(hop(6), 0, "six hops")
	assert(hop(60) > 0, "sixty hops")
end)

test("nobody who was pushed is blamed, but two who race or spin don't excuse each other for ever", function()
	local function push(kind, seconds, isThrown)
		return drive(seconds or 120, function(sample, at)
			sample.X = at * 80
		end, {
			GetHold = function()
				return nil
			end,
			GetPush = function()
				return kind, isThrown
			end,
		})
	end
	local function run(kind, seconds)
		return countScored(push(kind, seconds))
	end
	same(run("spin", 8), 0, "thrown")
	assert(run("spin") > 5, "spun next to somebody")
	assert(run("fast") > 5, "raced next to somebody")
	assert(run(nil) > 5)
	-- Who was seen to be thrown each time isn't put back, but it does count.
	local found = push("spin", 120, true)
	assert(countScored(found) > 5, "thrown for ever")
	for _, entry in found do
		assert(
			UNSCORED[entry.Check] or (entry.IsSoft and not entry.Gross and entry.Strength <= 0.25),
			`{entry.Check} counts like a clear case`
		)
	end
end)

test("a long jump only counts for its speed where teleports by scripts are known", function()
	local function run(knows)
		local found = drive(30, function(sample, at)
			sample.X = at * 10 + math.floor(at / 10) * 200
			sample.KnowsTeleports = knows
		end)
		local kinds = {}
		for _, entry in found do
			kinds[entry.Check] = (kinds[entry.Check] or 0) + 1
		end
		return kinds
	end
	local known, unknown = run(true), run(false)
	assert(known.Teleport == 2 or known.Teleport == 3, `{known.Teleport} teleports`)
	assert(known.Speed, "speed")
	assert(unknown.Teleport, "teleports")
	same(unknown.Speed, nil, "speed")
end)

test("where teleports aren't known, only so many jumps are taken for one", function()
	-- Hops of so many studs, as often as said.
	local function run(size, every, seconds)
		return drive(seconds, function(sample, at)
			sample.X = at * 14 + math.floor(at / every) * size
			sample.KnowsTeleports = false
		end)
	end
	local function speeds(found)
		local count = 0
		for _, entry in found do
			count += if entry.Check == "Speed" then 1 else 0
		end
		return count
	end
	for _, size in { 30, 40, 60, 200 } do
		same(speeds(run(size, 20, 120)), 0, `{size} studs now and then`)
		assert(speeds(run(size, 1, 60)) > 3, `{size} studs every second`)
	end
end)

test("being thrown again and again counts, but nobody is put back for it", function()
	-- Up like a ball and down again on the floor, every so many seconds.
	local function up(every, seconds, speed)
		return drive(seconds, function(sample, at)
			local during = at % every
			local height = speed * during - GRAVITY / 2 * during * during
			sample.Y = math.max(0, height)
			sample.Floor = if height <= 0 then 0 else nil
		end)
	end
	same(countScored(up(35, 120, 100)), 0, "a few")
	local found = up(3, 60, 100)
	local soft = 0
	for _, entry in found do
		if entry.Check == "Rise" then
			assert(entry.IsSoft and not entry.Gross and entry.Strength <= 0.25, "counts like a clear case")
			soft += 1
		end
	end
	assert(soft > 5, `only {soft}`)
	-- Nothing throws people that often.
	local hard = 0
	for _, entry in up(2, 200, 100) do
		hard += if entry.Check == "Rise" and not entry.IsSoft then 1 else 0
	end
	assert(hard > 5, "for ever")
end)

test("somebody who hangs in the air and sends nothing isn't left there", function()
	local found = drive(40, function(sample, at)
		sample.Y = math.min(at, 1) * 12
		sample.Floor = if at < 0.2 then 0 else nil
	end)
	local hovers = 0
	for _, entry in found do
		hovers += if entry.Check == "Hover" then 1 else 0
	end
	assert(hovers >= 2, `{hovers} times`)
end)

test("landing and jumping again during a pause isn't staying in the air", function()
	-- With little gravity a jump is long and high, and the ground too far below to be seen near its top.
	local gravity, height = 60, JUMP * JUMP / 120
	local function jumps(at)
		at %= 2 * JUMP / gravity
		return JUMP * at - gravity / 2 * at * at
	end
	local function see(from, long, ends)
		return drive(12, function(sample, at)
			local shown = if at > from and at < from + long then from else at
			sample.Gravity, sample.JumpHeight = gravity, height
			sample.X = 14 * shown
			sample.Y = if ends and at >= from + long then ends(at) else jumps(shown)
			sample.Floor = if sample.Y < 8 then 0 else nil
		end)
	end
	for index = 1, 40 do
		local found = see(4 + index * 0.05, 0.4 + index % 5 * 0.15)
		for _, one in found do
			assert(UNSCORED[one.Check], `a pause at {4 + index * 0.05}: {one.Check}`)
		end
	end
	-- One jump too many that no pause explains, and staying up there after it.
	local hovers = 0
	for _, one in
		see(4, 0.6, function()
			return 15
		end)
	do
		hovers += if one.Check == "Hover" then 1 else 0
	end
	assert(hovers > 2, `staying up: {hovers}`)
end)

test("sitting down from far away is a teleport, and from nearby it isn't", function()
	local function sit(from)
		return drive(5, function(sample, at)
			sample.X = if at < 2 then 0 else from
			sample.SeatSpeed = if at < 2 then nil else 500
		end)
	end
	same(#sit(10), 0, "a seat beside them")
	same(#sit(60), 0, "a prompt that puts them in a seat")
	local found = sit(400)
	same(#found, 1)
	same(found[1].Check, "Teleport")
	same(math.round(found[1].Numbers[1]), 400)
end)

test("a position that can't exist doesn't keep a teleport open for ever", function()
	local state = Model.new(0, 0, 0, 0)
	Model.Arrive(state, 500, 0, 0, 0.75, true)
	for index = 1, 30 do
		Model.Step(state, sampleOf({ At = index / 10, X = 0 / 0 }))
	end
	same(state.Arrival, nil, "arriving")
	same(state.X, 500, "judged from there")
end)

test("positions that can't exist are found, and leave no trace", function()
	for _, value in { 0 / 0, math.huge, -math.huge, 2e6 } do
		local found, state = drive(3, function(sample, at)
			sample.X = if at > 1 and at < 2 then value else at * 10
		end)
		same(#found, 1, "findings")
		same(found[1].Check, "Invalid")
		assert(state.X > 25 and state.X < 31, `now at {state.X}`)
	end
end)

test("sixty players cost less than 0.4 ms per frame", function()
	math.randomseed(16)
	local samples = Tracks.network(Tracks.truth(600, "walk", 1), Tracks.nets.mobile)
	local best = math.huge
	for _ = 1, 5 do
		local before = os.clock()
		judge(samples, Tracks.nets.mobile)
		best = math.min(best, (os.clock() - before) / #samples)
	end
	local perFrame = best * 60 / Tracks.SAMPLE / 60 * 1000
	assert(perFrame < 0.4, `{perFrame} ms`)
end)

Harness.finish()
