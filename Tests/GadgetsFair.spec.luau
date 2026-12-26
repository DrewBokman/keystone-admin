--[[
	What the anti-cheat makes of a jetpack, a grapple hook and a hoverboard: honest people who use them as hard as they can over
	bad connections give it nothing to say, and whoever wears or holds one and goes faster, higher or longer than it can is
	still found. The ways are worked out by the same modules that move people in the experience, without Roblox's physics.
]]

local Harness = require("./Harness")
local Tracks = require("./Fixtures/anticheat/Tracks")

local Vector3 = Harness.types.Vector3
local test = Harness.test

local world = Harness.new():bootServer()
local Model = world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat.Movement.Model)
local Shared = world.root.proxy.Shared
local Grapple, Hoverboard, Jetpack =
	world:require(world.root.proxy.Features.Gadgets.Shared.Grapple),
	world:require(world.root.proxy.Features.Gadgets.Shared.Hoverboard),
	world:require(world.root.proxy.Features.Gadgets.Shared.Jetpack)

local GRAVITY, DT = Tracks.GRAVITY, 1 / 60
local ORDER = { "good", "mobile", "awful", "jitter300", "freeze2s20" }
--- Those that only count.
local UNSCORED = { Drop = true, Blink = true }

--- The limits as Allowances puts them together.
local function merge(limits)
	return {
		Speed = limits.Speed or 0,
		Rise = limits.Rise or 0,
		FreeAir = limits.FreeAir == true,
		Walls = false,
		Any = false,
		Hover = limits.Hover,
		Climb = limits.Climb,
	}
end

--- What the model finds in a track that a server sees over a connection. Limits can depend on the time.
local function judge(track, name, limits)
	local net = Tracks.nets[name]
	local samples = Tracks.network(track, net)
	local first = samples[1]
	local state = Model.new(first.t, first.x, first.y, 0)
	local found = {}
	for index = 2, #samples do
		local s = samples[index]
		local step = Model.Step(state, {
			At = s.t,
			X = s.x,
			Y = s.y,
			Z = 0,
			Floor = s.floor,
			CarriedX = 0,
			CarriedY = 0,
			CarriedZ = 0,
			FloorSpeed = 0,
			WalkSpeed = 16,
			JumpSpeed = Tracks.JUMP_POWER,
			JumpHeight = Tracks.JUMP_POWER ^ 2 / (2 * GRAVITY),
			Gravity = GRAVITY,
			Factor = 1.12,
			NormalSpeed = 0,
			Ping = net.base * 2,
			Limits = merge(if type(limits) == "function" then limits(s.t) else limits),
			Skip = false,
			HasPads = false,
			KnowsTeleports = true,
			IsLoose = false,
		})
		for _, entry in step do
			if not UNSCORED[entry.Check] then
				table.insert(found, entry)
			end
		end
	end
	return found
end

local function describe(found)
	local first = found[1]
	return if first
		then `{#found} times, first {first.Check} at {string.format("%.1f", first.At)} ({first.Numbers[1]})`
		else "nothing"
end

local function newTrack()
	return { X = {}, Y = {}, F = {}, W = {} }
end

local function add(track, x, y)
	table.insert(track.X, x)
	table.insert(track.Y, y)
	table.insert(track.F, 0)
	table.insert(track.W, 16)
end

---------------------------------------------------------------------------------- the jetpack

--- Somebody who uses a jetpack in one of several ways, for some seconds on flat ground.
local function flies(style, fuel, seconds)
	local track = newTrack()
	local flight = Jetpack.new(fuel)
	local x, y, velocity, isFlying, side = 0, 0, Vector3.zero, false, 1
	local restsUntil, highest, longest, airborne = 1, 0, 0, 0
	for frame = 1, seconds * 60 do
		local t = frame * DT
		if math.random() < DT / 4 then
			side = math.random(-1, 1)
		end
		if y <= 0 and not isFlying then
			Jetpack.Rest(flight, fuel, DT)
			velocity = Vector3.new(16 * side, 0, 0)
			airborne = 0
			local isFull = fuel <= 0 or flight.Fuel >= fuel * (if style == "hasty" then 0.2 else 1)
			if t > restsUntil and isFull then
				isFlying, velocity = true, Vector3.new(velocity.X, Tracks.JUMP_POWER, 0)
			end
		end
		if isFlying then
			airborne += DT
			local isUp = airborne > 0.3
			if style == "hovers" then
				-- As sparingly as anyone can: up once, and then never higher than needed.
				isUp = isUp and velocity.Y < (if flight.Fuel > 0.5 * fuel then 20 else 0)
			elseif style == "pulses" then
				isUp = isUp and velocity.Y < -11
			elseif style == "taps" then
				isUp = isUp and t % 0.5 < 0.25
			end
			velocity = Jetpack.Step(flight, velocity, Vector3.new(side, 0, 0), isUp, GRAVITY, y, DT)
			y += velocity.Y * DT
			if y <= 0 then
				y, isFlying, velocity = 0, false, Vector3.zero
				restsUntil = t + math.random() * 0.6
			end
		end
		x += velocity.X * DT
		highest, longest = math.max(highest, y), math.max(longest, airborne)
		add(track, x, y)
	end
	return track, highest, longest
end

test("whoever flies a jetpack as far as it goes is left alone on every connection", function()
	math.randomseed(21)
	for _, fuel in { 4, 1, 12 } do
		local limits = Jetpack.Limits(fuel, GRAVITY)
		for _, style in { "climbs", "hovers", "pulses", "taps", "hasty" } do
			for _, name in ORDER do
				for _ = 1, 2 do
					local track, highest = flies(style, fuel, 180)
					assert(highest > 5, "it never flew")
					assert(highest < Jetpack.Reach(fuel), `it got {highest} studs up`)
					local found = judge(track, name, limits)
					assert(#found == 0, `{style} with {fuel} s of fuel, {name}: {describe(found)}`)
				end
			end
		end
	end
end)

test("nobody lands hard with a jetpack, however empty it is", function()
	for _, from in { 20, 60, 200, 800 } do
		local flight = Jetpack.new(4)
		flight.Fuel = 0
		local y, velocity = from, Vector3.zero
		while y > 0 do
			velocity = Jetpack.Step(flight, velocity, Vector3.zero, true, GRAVITY, y, DT)
			y += velocity.Y * DT
		end
		assert(-velocity.Y < 32, `from {from} studs it lands at {-velocity.Y}`)
	end
end)

--- Somebody whose device flies them as it likes.
local function cheats(up, side, seconds, stops)
	local track = newTrack()
	local x, y = 0, 0
	for frame = 1, seconds * 60 do
		local t = frame * DT
		if t > 2 then
			y = math.min(y + up * DT, stops)
			x += side * DT
		end
		add(track, x, y)
	end
	return track
end

test("a cheater with a jetpack is found who flies faster, higher or longer than it can", function()
	math.randomseed(22)
	local limits = Jetpack.Limits(Jetpack.FUEL, GRAVITY)
	local WAYS = {
		{ Name = "too fast to the side", Up = 30, Side = 80, Stops = 60, Check = "Speed" },
		{ Name = "too fast up", Up = 90, Side = 0, Stops = 100, Check = "Rise" },
		{ Name = "too high", Up = 30, Side = 0, Stops = 400, Check = "Rise" },
		{ Name = "too long", Up = 30, Side = 20, Stops = 40, Check = "Hover" },
	}
	for _, way in WAYS do
		for _, name in ORDER do
			local found = judge(cheats(way.Up, way.Side, 30, way.Stops), name, limits)
			local isFound = false
			for _, entry in found do
				-- A pause in the connection can hide which of them it was.
				isFound = isFound or entry.Check == way.Check or Tracks.nets[name].len > 0
			end
			assert(isFound, `{way.Name}, {name}: {describe(found)}`)
		end
	end
	-- One that never runs empty may stay up, and still has a top speed both ways.
	local endless = Jetpack.Limits(0, GRAVITY)
	assert(
		#judge(cheats(30, 40, 60, 500), "good", endless) == 0,
		"flying without an end is taken for cheating"
	)
	assert(#judge(cheats(90, 0, 20, 2000), "good", endless) > 0, "nobody notices how fast it goes up")
	assert(
		#judge(cheats(30, 90, 20, 100), "good", endless) > 0,
		"nobody notices how fast it goes to the side"
	)
end)

test("without a jetpack all of that is noticed as before", function()
	math.randomseed(23)
	for _, name in ORDER do
		assert(#judge(flies("climbs", 4, 60), name, {}) > 0, `{name}: flying is left alone`)
	end
end)

---------------------------------------------------------------------------------- the grapple hook

--- Somebody who swings from hook to hook under a ceiling, as wildly as they can. Returns when they hung on one as well.
local function swings(style, seconds)
	local track = newTrack()
	local rope, velocity, x, y, isFree, waits = nil, Vector3.zero, 0, 0, false, 0
	local hangs = {}
	local side, since, fastest = 1, 0, 0
	for frame = 1, seconds * 60 do
		since += DT
		waits -= DT
		if rope then
			local reel = if style == "reels" then 1 elseif style == "pumps" and since % 1.6 < 0.4 then 1 else 0
			if style == "lets out" then
				reel = if since < 0.5 then 1 else -1
			end
			local wish = Vector3.new(if style == "pumps" then math.sign(velocity.X) else side, 0, 0)
			velocity = Grapple.Step(rope, Vector3.new(x, y, 0), velocity, wish, reel, GRAVITY, DT)
			if since > (if style == "holds on" then 8 else 1.1) + math.random() then
				velocity, rope, isFree = Grapple.Leave(velocity, math.random() < 0.8), nil, true
				waits = math.random() * 0.8
			end
		elseif isFree or y > 0 then
			velocity = Grapple.Fall(velocity, Vector3.new(side, 0, 0), GRAVITY, DT)
		else
			velocity = Vector3.new(16 * side, 0, 0)
		end
		if not rope and waits <= 0 then
			side = if math.random() < 0.3 then -side else side
			rope, since =
				Grapple.new(Vector3.new(x + side * math.random(15, 60), 70, 0), Vector3.new(x, y, 0)), 0
			isFree = false
			if y <= 0 then
				velocity = Vector3.new(0, 40, 0)
				y = 0.1
			end
		end
		x += velocity.X * DT
		y += velocity.Y * DT
		if y <= 0 then
			y, velocity, isFree = 0, velocity * Vector3.new(1, 0, 1), false
		end
		fastest = math.max(fastest, velocity.Magnitude)
		hangs[frame] = rope ~= nil
		add(track, x, y)
	end
	return track, hangs, fastest
end

--- What somebody may do at a time who hangs on a rope in some of the frames, as the server hears of that.
local function whileHanging(hangs, delay)
	return function(t)
		for frame = math.max(math.floor((t - delay - 1.2) * 60), 1), math.min(math.ceil((t - delay * 0.5) * 60), #hangs) do
			if hangs[frame] then
				return Grapple.Limits()
			end
		end
		return Grapple.LeavingLimits(GRAVITY)
	end
end

test("whoever swings as wildly as they can is left alone on every connection", function()
	math.randomseed(24)
	for _, style in { "swings", "reels", "pumps", "lets out", "holds on" } do
		for _, name in ORDER do
			local track, hangs, fastest = swings(style, 240)
			assert(fastest > 40, `{style}: it never gets faster than {fastest}`)
			local found = judge(track, name, whileHanging(hangs, Tracks.nets[name].base))
			assert(#found == 0, `{style}, {name}: {describe(found)}`)
		end
	end
end)

test("a rope keeps its length, swings somebody up to where they came from, and pulls them in", function()
	local anchor = Vector3.new(0, 100, 0)
	local place, velocity = Vector3.new(40, 100, 0), Vector3.zero
	local rope = Grapple.new(anchor, place)
	local furthest, lowest, over = 0, math.huge, 0
	for _ = 1, 60 * 3 do
		velocity = Grapple.Step(rope, place, velocity, Vector3.zero, 0, GRAVITY, DT)
		place += velocity * DT
		furthest = math.min(furthest, place.X)
		lowest = math.min(lowest, place.Y)
		over = math.max(over, (place - anchor).Magnitude - rope.Length)
	end
	assert(over < 3.5, `it stretches by {over} studs`)
	assert(lowest < 62 and lowest > 55, `the lowest point is {lowest}`)
	assert(furthest < -20, `it swings only to {furthest}`)
	for _ = 1, 60 * 3 do
		velocity = Grapple.Step(rope, place, velocity, Vector3.zero, 1, GRAVITY, DT)
		place += velocity * DT
	end
	assert((place - anchor).Magnitude < 8, `reeling in ends {(place - anchor).Magnitude} studs away`)
	assert(velocity.Magnitude < 12, `there it still swings at {velocity.Magnitude}`)
	assert(Grapple.Sag(50, 50) == 0 and Grapple.Sag(50, 60) > 5, "a slack rope doesn't sag")
end)

test("nobody hangs on a rope that is too long, or over its hook", function()
	local anchor = Vector3.new(0, 50, 0)
	local isNear, isUnder = Grapple.Holds(anchor, Vector3.new(60, 0, 0), 5)
	assert(isNear and isUnder, "a usual place isn't one")
	assert(not Grapple.Holds(anchor, Vector3.new(200, 0, 0), 5), "it is as long as anybody likes")
	assert(not select(2, Grapple.Holds(anchor, Vector3.new(0, 80, 0), 5)), "somebody hangs over the hook")
end)

test("a cheater with a grapple hook is found who goes on flying after it let go, or is too fast", function()
	math.randomseed(25)
	for _, name in ORDER do
		local after = judge(cheats(0, 30, 20, 0), name, function()
			return Grapple.LeavingLimits(GRAVITY)
		end)
		assert(#after == 0, `running fast enough on the ground: {describe(after)}`)
		assert(#judge(cheats(25, 30, 20, 40), name, Grapple.LeavingLimits(GRAVITY)) > 0, `{name}: may fly on`)
		assert(
			#judge(cheats(0, 150, 20, 0), name, Grapple.Limits()) > 0,
			`{name}: may be as fast as they like`
		)
	end
end)

---------------------------------------------------------------------------------- the hoverboard

--- Somebody who rides over hills and jumps.
local function rides(seconds)
	local track = newTrack()
	local ride = Hoverboard.new(0)
	local x, y, velocity, side = 0, Hoverboard.FEET, Vector3.zero, 1
	local highest = 0
	local function groundAt(at)
		return 6 * math.sin(at / 40) + (if at % 120 > 100 then 2 else 0)
	end
	for _ = 1, seconds * 60 do
		if math.random() < DT / 3 then
			side = math.random(-1, 1)
		end
		local ground = groundAt(x)
		local below = y - Hoverboard.THICK - ground
		local slope = (groundAt(x + 0.2) - groundAt(x - 0.2)) / 0.4
		slope = if math.abs(slope) > 1 then 0 else slope
		if math.random() < DT then
			velocity = Hoverboard.Jump(ride, velocity)
		end
		local floor = if below < Hoverboard.FEELS
			then { Height = below, Normal = Vector3.new(-slope, 1, 0).Unit }
			else nil
		velocity = Hoverboard.Step(ride, velocity, Vector3.new(side, 0, 0), floor, GRAVITY, DT)
		x += velocity.X * DT
		y += velocity.Y * DT
		if y < groundAt(x) + Hoverboard.THICK then
			y = groundAt(x) + Hoverboard.THICK
			velocity = velocity * Vector3.new(1, 0, 1)
		end
		highest = math.max(highest, y - groundAt(x))
		add(track, x, y)
		track.F[#track.F] = groundAt(x)
	end
	return track, highest
end

test("whoever rides a hoverboard over hills and jumps is left alone on every connection", function()
	math.randomseed(26)
	for _, name in ORDER do
		for _ = 1, 3 do
			local track, highest = rides(240)
			assert(highest > 5 and highest < 18, `it jumps {highest} studs high`)
			local found = judge(track, name, Hoverboard.Limits(false, GRAVITY))
			assert(#found == 0, `{name}: {describe(found)}`)
		end
	end
end)

test("a cheater on a hoverboard is found who is too fast or flies", function()
	math.randomseed(27)
	local limits = Hoverboard.Limits(false, GRAVITY)
	for _, name in ORDER do
		assert(#judge(cheats(0, 100, 20, 0), name, limits) > 0, `{name}: may be as fast as they like`)
		assert(#judge(cheats(20, 30, 20, 8), name, limits) > 0, `{name}: may float`)
		assert(#judge(cheats(20, 30, 20, 100), name, limits) > 0, `{name}: may fly up`)
	end
	assert(
		#judge(cheats(150, 0, 20, 3000), "good", Hoverboard.Limits(true, GRAVITY)) > 0,
		"water lets them fly up"
	)
end)

test("a hoverboard leans into its curves, brakes before it turns back, and finds its height", function()
	local ride = Hoverboard.new(0)
	local velocity = Vector3.new(0, 0, -40)
	local floor = { Height = 0.8, Normal = Vector3.yAxis }
	for _ = 1, 20 do
		velocity = Hoverboard.Step(ride, velocity, Vector3.new(1, 0, 0), floor, GRAVITY, DT)
	end
	assert(ride.Lean < -0.05, `it leans by {ride.Lean} to the right`)
	assert(velocity.X > 5, "it doesn't turn")
	for _ = 1, 60 do
		velocity = Hoverboard.Step(ride, velocity, -velocity.Unit, floor, GRAVITY, DT)
	end
	assert(velocity.Magnitude < 20, "it doesn't brake")
	local y = 3
	velocity = Vector3.zero
	for _ = 1, 120 do
		velocity = Hoverboard.Step(
			ride,
			velocity,
			Vector3.zero,
			if y < 2.6 then { Height = y, Normal = Vector3.yAxis } else nil,
			GRAVITY,
			DT
		)
		y += velocity.Y * DT
		assert(y > 0, "it falls into the ground")
	end
	assert(math.abs(y - 0.8) < 0.1, `it floats at {y}`)
	assert(ride.Spin == 0)
	ride.Jumped = 1
	local jumped, what = Hoverboard.Jump(ride, velocity)
	assert(what == "jump" and jumped.Y >= 50)
	ride.Airborne = 0.4
	assert(select(2, Hoverboard.Jump(ride, jumped)) == "spin", "a second jump doesn't spin")
end)

Harness.finish()
