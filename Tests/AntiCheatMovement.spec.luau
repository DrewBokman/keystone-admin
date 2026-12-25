--[[
	The movement checks on the server: what they need to know about the world, who has an excuse, and what is done
	about those who don't. How well movement itself is judged is in AntiCheatModel.spec.luau.

	The harness has no physics and nothing that a player's device does, so a test says where everyone is. Passing
	doesn't show that it works in Roblox.
]]
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Place = require("./Fixtures/anticheat/Place")
local Tracks = require("./Fixtures/anticheat/Tracks")

local test = Harness.test
local Vector3, CFrame, Enum = Harness.types.Vector3, Harness.types.CFrame, Harness.types.Enum

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

-- The harness has no terrain. This is all of it: water up to a height, while a test sets one.
local waterLevel = nil
local raycast = Instances.methods.WorldRoot.Raycast
Instances.define("methods", "Terrain", {
	ReadVoxelChannels = function(_, _, region)
		local wet = if waterLevel and region.CFrame.Position.Y < waterLevel then 1 else 0
		return { Size = Vector3.one, LiquidOccupancy = { { { wet } }, Size = Vector3.one } }
	end,
})
Instances.define("methods", "WorldRoot", {
	Raycast = function(record, world, origin, direction, params)
		local only = params
			and params.FilterType == Enum.RaycastFilterType.Include
			and params.FilterDescendantsInstances[1]
		if waterLevel and only and only.ClassName == "Terrain" then
			return {}
		end
		return raycast(record, world, origin, direction, params)
	end,
})

--- Those that only count.
local UNSCORED = { Drop = true, Blink = true }

local FRAME = 1 / 60
local FEET = Vector3.new(0, 3, 0)

--- A place where every movement check acts, and somebody who has stood in it for a while.
local function start(options, ...)
	local place = Place.new(options)
	if select("#", ...) > 0 then
		place:arm(...)
	else
		place:arm()
	end
	-- The baseplate is too small for some of these.
	local ground = place.world:env().Instance.new("Part")
	ground.Anchored = true
	ground.Size = Vector3.new(2048, 1, 2048)
	ground.CFrame = CFrame.new(0, -0.5, 0)
	ground.Parent = place.world.game.Workspace
	local bob = place:join("Bob")
	place.world:moveCharacter(bob, Vector3.new(60, 3, 0))
	place.world:run(7)
	place.incidents = {}
	return place, bob
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

--- Moves a player frame by frame, to where the function says they are after so many seconds.
local function follow(place, player, seconds, where)
	for index = 1, math.floor(seconds / FRAME) do
		place.world:moveCharacter(player, where(index * FRAME)):step()
	end
end

--- Goes in a direction from where they are now.
local function go(place, player, seconds, velocity)
	local origin = rootOf(player).Position
	follow(place, player, seconds, function(at)
		return origin + velocity * at
	end)
end

--- Goes on from wherever they are put, as a cheat does, until the time is over or the function returns true.
local function insist(place, player, seconds, velocity, isDone)
	for _ = 1, math.floor(seconds / FRAME) do
		local root = rootOf(player)
		if not root.Anchored then
			place.world:moveCharacter(player, root.Position + velocity * FRAME)
		end
		place.world:step()
		if isDone and isDone() then
			return true
		end
	end
	return false
end

local function part(place, position, size, fields)
	local new = place.world:env().Instance.new("Part")
	new.Anchored = true
	new.Size = size
	new.CFrame = CFrame.new(position)
	for key, value in fields or {} do
		new[key] = value
	end
	new.Parent = place.world.game.Workspace
	return new
end

local function clean(place, what)
	for _, incident in place.incidents do
		if not UNSCORED[incident.Check] then
			error(`{what}: {incident.Check} {table.concat(incident.Numbers, ", ")}`)
		end
	end
	place.world:assertNoErrors()
end

test("somebody who walks, jumps and rests has nothing to fear", function()
	math.randomseed(21)
	local place, bob = start()
	place:play(bob, Tracks.network(Tracks.truth(60, "walk", 1), Tracks.nets.mobile))
	place.world:run(5)
	go(place, bob, 5, Vector3.new(0, 0, 16))
	clean(place, "walking")
end)

test("somebody too fast is put back after the second time", function()
	local place, bob = start(nil, "Speed")
	local origin = rootOf(bob).Position
	local far = 0
	insist(place, bob, 12, Vector3.new(0, 0, 32), function()
		local z = rootOf(bob).Position.Z
		if z < far - 5 then
			return true
		end
		far = math.max(far, z)
		return false
	end)
	assert(place:count("Speed", bob) >= 2, "incidents")
	assert(rootOf(bob).Position.Z < far - 5, "put back")
	same(rootOf(bob).Anchored, false)
	assert(origin.Z <= rootOf(bob).Position.Z + 1, "not further than where they came from")
	place.world:assertNoErrors()
end)

test("a check that isn't armed or may only watch puts nobody back", function()
	for _, mode in { "watch", "notice" } do
		local place, bob = start({
			configure = function(config)
				config.AntiCheat.Checks = { Speed = mode }
			end,
		}, "Speed")
		go(place, bob, 12, Vector3.new(0, 0, 32))
		assert(rootOf(bob).Position.Z > 380, mode)
	end
	local place, bob = start(nil, "Hover")
	go(place, bob, 12, Vector3.new(0, 0, 32))
	assert(place:count("Speed", bob) >= 2)
	assert(rootOf(bob).Position.Z > 380, "not armed")
end)

test("those who go on flying are held, longer each time", function()
	local place, bob = start(nil, "Hover", "Rise")
	local world = place.world
	local clock = world:env().os.clock
	local held = {}
	local since = nil
	for _ = 1, 100 / FRAME do
		local root = rootOf(bob)
		if root.Anchored then
			since = since or clock()
		else
			if since then
				table.insert(held, math.round(clock() - since))
				since = nil
			end
			-- Up to 30 studs and then along.
			local up = if root.Position.Y < 33 then 20 else 0
			world:moveCharacter(bob, root.Position + Vector3.new(0, up, 10) * FRAME)
		end
		world:step()
	end
	assert(#held >= 4, `held {#held} times`)
	same(table.concat(held, " ", 1, 4), "3 5 10 10")
	local lines = table.concat(place:module("AntiCheat.Movement").Describe(bob), "\n")
	assert(string.find(lines, "held 5 times", 1, true), lines)
	world:assertNoErrors()
end)

--- Flies until they are held.
local function getHeld(place, player)
	local done = insist(place, player, 60, Vector3.new(0, 20, 0), function()
		return rootOf(player).Anchored
	end)
	assert(done, "never held")
end

test("a hold ends with death, with ;acclear, for a freeze and for a teleport", function()
	local place, bob = start(nil, "Hover", "Rise")
	local world = place.world
	local Movement = place:module("AntiCheat.Movement")
	local Effects, Characters = place:module("Effects"), place:module("Characters")
	getHeld(place, bob)
	Movement.Release(bob)
	same(rootOf(bob).Anchored, false, "released")

	place, bob = start(nil, "Hover", "Rise")
	world, Characters = place.world, place:module("Characters")
	getHeld(place, bob)
	Characters.Teleport(bob, CFrame.new(-100, 3, 0))
	world:run(0.5)
	same(rootOf(bob).Anchored, false, "teleported")
	same(rootOf(bob).Position, Vector3.new(-100, 3, 0))

	place, bob = start(nil, "Hover", "Rise")
	world, Effects = place.world, place:module("Effects")
	getHeld(place, bob)
	Effects.Start(bob, "Freeze", function(parts)
		return place:module("Hold").Start(bob, parts)
	end)
	world:run(20)
	same(rootOf(bob).Anchored, true, "still frozen")
	Effects.Stop(bob, "Freeze")
	same(rootOf(bob).Anchored, false, "thawed")

	place, bob = start(nil, "Hover", "Rise")
	world = place.world
	getHeld(place, bob)
	local root = rootOf(bob)
	bob.Character.Humanoid.Health = 0
	world:run(0.2)
	same(root.Anchored, false, "dead")

	place, bob = start(nil, "Hover", "Rise")
	getHeld(place, bob)
	place.world:removePlayer(bob)
	place.world:run(20)
	place.world:assertNoErrors()
end)

test("whoever takes off the anchor stays held, and is let go in time", function()
	local place, bob = start(nil, "Hover", "Rise")
	local world = place.world
	getHeld(place, bob)
	local root = rootOf(bob)
	local at = root.Position
	for _ = 1, 2 / FRAME do
		root.Anchored = false
		root.CFrame += Vector3.new(30, 5, 0)
		world:step()
		assert(root.Anchored, "the anchor stays off")
		assert((root.Position - at).Magnitude < 0.1, `got {(root.Position - at).Magnitude} studs away`)
	end
	world:run(4)
	same(root.Anchored, false, "after the time is over")
	root.CFrame += Vector3.new(3, 0, 0)
	world:run(0.5)
	assert((root.Position - at).Magnitude > 2, "still pulled back")
	world:assertNoErrors()
end)

test("nobody who is jailed, frozen or dead is put back", function()
	for _, effect in { "Jail", "Freeze", "Stun" } do
		local place, bob = start()
		place:module("Effects").Start(bob, effect, function()
			return nil
		end)
		same(place:module("AntiCheat.Movement").Correct(bob, true), false, effect)
	end
	local place, bob = start()
	local Movement = place:module("AntiCheat.Movement")
	Movement.Moved(bob, Vector3.new(500, 3, 0), "somewhere")
	same(Movement.Correct(bob, true), false, "being teleported")
	place, bob = start()
	Movement = place:module("AntiCheat.Movement")
	same(Movement.Correct(bob, false), true)
	place, bob = start()
	bob.Character.Humanoid.Health = 0
	same(place:module("AntiCheat.Movement").Correct(bob, true), false, "dead")
end)

test("somebody is put back five times in five minutes at most", function()
	local place, bob = start()
	local Movement = place:module("AntiCheat.Movement")
	local times = 0
	for _ = 1, 20 do
		if Movement.Correct(bob, false) then
			times += 1
		end
		place.world:run(5)
	end
	same(times, 5)
	place.world:run(300)
	same(Movement.Correct(bob, false), true)
end)

test("an announced teleport is fine, but only once", function()
	local place, bob = start(nil, "Speed")
	local Movement = place:module("AntiCheat.Movement")
	place:module("AntiCheat.Checks").LiveTested.Teleport = true
	local there, back = Vector3.new(-150, 3, 60), Vector3.new(60, 3, 0)
	Movement.Moved(bob, there, "goto")
	place.world:moveCharacter(bob, there):run(5)
	clean(place, "announced")
	-- Moving on a little keeps them from having credit for standing.
	go(place, bob, 3, Vector3.new(0, 0, 14))
	place.world:moveCharacter(bob, back):run(5)
	assert(place:count("Teleport", bob) == 1, "back by themselves")
	go(place, bob, 3, Vector3.new(0, 0, 14))
	place.world:moveCharacter(bob, there):run(5)
	same(place:count("Teleport", bob), 2, "there a second time")
end)

test("whoever jumps or runs on while they are put somewhere has arrived all the same", function()
	for _, gone in { Vector3.new(0, 20, 0), Vector3.new(13, 6, 0), Vector3.new(0, -14, 0) } do
		local place, bob = start(nil, "Speed", "Step", "Rise")
		place:module("AntiCheat.Checks").LiveTested.Teleport = true
		local there = Vector3.new(-150, 23, 60)
		place:module("AntiCheat.Movement").Moved(bob, there, "swap")
		place.world:moveCharacter(bob, there + gone):run(0.1)
		same(place:count("Teleport", bob), 0, tostring(gone))
		same(place:count("Step", bob), 0, tostring(gone))
	end
end)

test("an announcement ends after ten seconds, and is for one place", function()
	local place, bob = start(nil, "Speed")
	local Movement = place:module("AntiCheat.Movement")
	Movement.Moved(bob, Vector3.new(-150, 3, 60), "goto")
	go(place, bob, 11, Vector3.new(0, 0, 14))
	place.world:moveCharacter(bob, Vector3.new(-150, 3, 60)):run(5)
	same(place:count("Teleport", bob), 1, "too late")
	place, bob = start(nil, "Speed")
	place:module("AntiCheat.Movement").Moved(bob, Vector3.new(-150, 3, 60), "goto")
	go(place, bob, 3, Vector3.new(0, 0, 14))
	place.world:moveCharacter(bob, Vector3.new(-150, 3, -60)):run(5)
	same(place:count("Teleport", bob), 1, "elsewhere")
end)

test("teleports by scripts on the server are heard, those by the player aren't", function()
	local place, bob = start()
	go(place, bob, 3, Vector3.new(0, 0, 14))
	for index = 1, 5 do
		bob.Character:PivotTo(CFrame.new(index * 100 * (-1) ^ index, 3, 0))
		go(place, bob, 3, Vector3.new(0, 0, 14))
	end
	clean(place, "PivotTo")
	place.world:moveCharacter(bob, Vector3.new(0, 3, 200)):run(4)
	same(place:count("Teleport", bob), 1)
end)

test("when the server hears of walking, it can't tell teleports apart", function()
	local place = Place.new({ movementFiresSignals = true })
	local bob = place:join("Bob")
	local reasons = {}
	place:module("AntiCheat.Calibration").KeepOnWatch = function(check, reason)
		reasons[check] = reason
	end
	place.world:run(7)
	go(place, bob, 6, Vector3.new(0, 0, 14))
	assert(reasons.Teleport, "kept on watch")
	place.incidents = {}
	-- Now a teleport by a script looks like one by the player. It must not count as speed.
	bob.Character:PivotTo(CFrame.new(-200, 3, 0))
	place.world:run(5)
	same(place:count("Speed", bob), 0)
	same(place:count("Teleport", bob), 1)
end)

test("being put back and going there again anyway counts", function()
	local place, bob = start(nil, "Speed", "Hover", "Rise")
	local Movement = place:module("AntiCheat.Movement")
	go(place, bob, 2, Vector3.new(0, 0, 10))
	local target = Vector3.new(60, 3, 220)
	place.world:moveCharacter(bob, target)
	same(Movement.Correct(bob, false), true)
	place.world:step()
	assert(rootOf(bob).Position.Z < 30, "put back")
	-- Their device doesn't care.
	for _ = 1, 5 / FRAME do
		place.world:moveCharacter(bob, target):step()
	end
	assert(place:count("Speed", bob) + place:count("Teleport", bob) > 0, "found")
end)

test("what Keystone allows is allowed, and not for ever", function()
	local place, bob = start()
	local Movement = place:module("AntiCheat.Movement")
	Movement.Allow(bob, "Fly", { Any = true, Speed = 65 })
	same(Movement.Describe(bob)[1], "Fly: may move freely, move at 65 studs/s")
	go(place, bob, 4, Vector3.new(0, 10, 0))
	go(place, bob, 8, Vector3.new(0, 0, 60))
	clean(place, "flying")
	go(place, bob, 6, Vector3.new(0, 0, -160))
	assert(place:count("Speed", bob) > 0, "faster than allowed")
	place.incidents = {}
	Movement.Revoke(bob, "Fly")
	place.world:run(2)
	same(#Movement.Describe(bob) > 0, true, "a tail")
	go(place, bob, 8, Vector3.new(0, 0, 10))
	assert(place:count("Hover", bob) > 0, "flying without")

	place, bob = start()
	Movement = place:module("AntiCheat.Movement")
	Movement.Allow(bob, "MoonGravity", { FreeAir = true })
	go(place, bob, 5, Vector3.new(0, 4, 0))
	go(place, bob, 5, Vector3.new(0, -4, 0))
	clean(place, "free in the air")
	Movement.Revoke(bob, "MoonGravity", 6)
	go(place, bob, 2, Vector3.new(0, 4, 0))
	go(place, bob, 2, Vector3.new(0, -4, 0))
	clean(place, "a longer tail")
end)

test("platforms, elevators and conveyors carry people", function()
	local place, bob = start()
	local platform = part(place, Vector3.new(0, 20, 0), Vector3.new(20, 2, 20))
	local up = Vector3.new(0, 1, 0) + FEET
	bob.Character:PivotTo(CFrame.new(platform.Position + up))
	place.world:run(1)
	-- Without a velocity, as a tween moves them. The player is seen where it was 0.1 seconds ago.
	local trail = {}
	local function ride(seconds, where)
		for index = 1, seconds / FRAME do
			platform.CFrame = CFrame.new(where(index * FRAME))
			table.insert(trail, platform.Position + up)
			place.world:moveCharacter(bob, if #trail > 6 then table.remove(trail, 1) else trail[1]):step()
		end
	end
	ride(12, function(at)
		return Vector3.new(50 * math.sin(at), 20, 50 * math.cos(at) - 50)
	end)
	clean(place, "platform")
	local from = platform.Position
	ride(4, function(at)
		return from + Vector3.new(0, 30 * at, 0)
	end)
	clean(place, "elevator")

	local belt = part(place, Vector3.new(0, 0.5, 0), Vector3.new(20, 1, 400), {
		AssemblyLinearVelocity = Vector3.new(0, 0, 25),
	})
	bob.Character:PivotTo(CFrame.new(belt.Position + Vector3.new(0, 3.5, -190)))
	place.world:run(1)
	go(place, bob, 8, Vector3.new(0, 0, 40))
	clean(place, "conveyor")
end)

test("a loose part carries somebody only when it lies on something", function()
	local place, bob = start()
	local crate = part(place, Vector3.new(60, 4, 0), Vector3.new(8, 8, 8), { Anchored = false })
	crate:SetNetworkOwner(bob)
	bob.Character:PivotTo(CFrame.new(60, 11, 0))
	place.world:run(1)
	follow(place, bob, 5, function(at)
		return Vector3.new(60 + math.sin(at * 4), 11, 0)
	end)
	clean(place, "on a crate")
	-- Now it flies, with them on top.
	follow(place, bob, 8, function(at)
		crate.CFrame = CFrame.new(60 + at, 4 + at * 8, 0)
		return Vector3.new(60 + at, 11 + at * 8, 0)
	end)
	assert(place:count("Rise", bob) + place:count("Hover", bob) > 0, "a flying crate")
end)

test(
	"a loose body with the joints of new experiences is no way to fly, and what a script holds up carries",
	function()
		--- Stands on a loose part that rises, which hangs on another one by a constraint.
		local function rise(isBody)
			local place, bob = start()
			local model = Instances.build(
				place.world,
				"Model",
				{ Name = "Dummy" },
				place.world:serviceRecord("Workspace")
			)
			if isBody then
				Instances.build(place.world, "Humanoid", {}, model)
			end
			local chest = part(place, Vector3.new(60, 4, 0), Vector3.new(8, 8, 8), { Anchored = false })
			local other = part(place, Vector3.new(60, 4, 9), Vector3.new(2, 2, 2), { Anchored = not isBody })
			chest.Parent, other.Parent = model.proxy, model.proxy
			chest:SetNetworkOwner(bob)
			if isBody then
				other:SetNetworkOwner(bob)
			end
			local first = Instances.build(place.world, "Attachment", {}, Instances.record(chest))
			local second = Instances.build(place.world, "Attachment", {}, Instances.record(other))
			Instances.build(place.world, if isBody then "AnimationConstraint" else "PrismaticConstraint", {
				Attachment0 = first.proxy,
				Attachment1 = second.proxy,
			}, Instances.record(chest))
			bob.Character:PivotTo(CFrame.new(60, 11, 0))
			place.world:run(1)
			place.incidents = {}
			follow(place, bob, 8, function(at)
				chest.CFrame = CFrame.new(60, 4 + at * 8, 0)
				return Vector3.new(60, 11 + at * 8, 0)
			end)
			return place:count("Rise", bob) + place:count("Hover", bob)
		end
		assert(rise(true) > 0, "a flying body")
		same(rise(false), 0, "incidents on a lift")
	end
)

test("a raft of their own is theirs to move, and what a script holds is no way to fly", function()
	local place, bob = start()
	local raft = part(place, Vector3.new(60, 2, 0), Vector3.new(12, 4, 12), { Anchored = false })
	raft:SetNetworkOwner(bob)
	bob.Character:PivotTo(CFrame.new(60, 7, 0))
	place.world:run(1)
	follow(place, bob, 8, function(at)
		raft.CFrame = CFrame.new(60 + at * 70, 2, 0)
		return Vector3.new(60 + at * 70, 7, 0)
	end)
	for _, incident in place.incidents do
		assert(UNSCORED[incident.Check] or incident.Strength <= 0.25, `{incident.Check} counts in full`)
	end
	same(rootOf(bob).Anchored, false, "held")
	assert((rootOf(bob).Position - raft.Position).Magnitude < 40, "put back")
end)

test("two who fly on each other don't hold each other up", function()
	local place, bob = start()
	local eve = place:join("Eve")
	place.world:run(7)
	place.incidents = {}
	for index = 1, 8 / FRAME do
		local height = 3 + math.min(index * FRAME * 10, 40)
		place.world:moveCharacter(eve, Vector3.new(60, height, 0))
		place.world:moveCharacter(bob, Vector3.new(60, height + 5, 0)):step()
	end
	assert(place:count("Rise") + place:count("Hover") > 0, "both in the air")
end)

test("being beside a wall isn't holding on to its edge", function()
	local place, bob = start()
	part(place, Vector3.new(63, 100, 0), Vector3.new(4, 200, 40))
	-- Longer than jumping from one wall to the next is taken for.
	go(place, bob, 12, Vector3.new(0, 11, 0))
	assert(place:count("Rise", bob) + place:count("Hover", bob) > 0, "up along a wall")

	place, bob = start()
	part(place, Vector3.new(63, 10, 0), Vector3.new(4, 20, 40))
	place:module("AntiCheat.Movement").Moved(bob, Vector3.new(59.5, 23, 0), "test")
	bob.Character:PivotTo(CFrame.new(59.5, 23, 0))
	place.world:run(5)
	clean(place, "standing on the edge")
end)

test("a conveyor that lies flush with the floor is noticed at once", function()
	local place, bob = start()
	part(place, Vector3.new(60, -0.45, 0), Vector3.new(20, 1, 400), {
		AssemblyLinearVelocity = Vector3.new(0, 0, 40),
	})
	for _ = 1, 4 do
		place:module("AntiCheat.Movement").Moved(bob, Vector3.new(80, 3, -190), "test")
		bob.Character:PivotTo(CFrame.new(80, 3, -190))
		place.world:run(1)
		go(place, bob, 1, Vector3.new(-16, 0, 0))
		go(place, bob, 4, Vector3.new(0, 0, 56))
	end
	clean(place, "conveyor")
end)

test("a floor that goes away, or lets people through, holds nobody up", function()
	for _, isGone in { true, false } do
		local place, bob = start()
		local floor = part(place, Vector3.new(60, 30, 0), Vector3.new(40, 1, 40))
		place:module("AntiCheat.Movement").Moved(bob, Vector3.new(60, 33.5, 0), "test")
		bob.Character:PivotTo(CFrame.new(60, 33.5, 0))
		place.world:run(3)
		clean(place, "on the floor")
		if isGone then
			floor:Destroy()
		else
			floor.CanCollide = false
		end
		insist(place, bob, 6, Vector3.new(2, 0, 0))
		assert(place:count("Hover", bob) > 0, `without a floor, {isGone}`)
	end
end)

test("a ladder that goes away holds nobody up", function()
	local place, bob = start()
	local truss = place.world:env().Instance.new("TrussPart")
	truss.Anchored = true
	truss.Size = Vector3.new(2, 60, 2)
	truss.CFrame = CFrame.new(60, 30, 2.5)
	truss.Parent = place.world.game.Workspace
	go(place, bob, 3, Vector3.new(0, 11, 0))
	place.world:run(4)
	clean(place, "on the ladder")
	truss:Destroy()
	insist(place, bob, 6, Vector3.new(0, 0, -0.1))
	assert(place:count("Hover", bob) > 0, "without a ladder")
end)

test("trusses, ladders and water hold somebody", function()
	local function climb(place, player)
		local from = rootOf(player).Position
		go(place, player, 4, Vector3.new(0, 11, 0))
		local top = rootOf(player).Position
		follow(place, player, 3, function(at)
			return top + Vector3.new(0, math.sin(at * 5) * 0.4, 0)
		end)
		go(place, player, 4, Vector3.new(0, -11, 0))
		return from
	end
	local place, bob = start()
	local truss = place.world:env().Instance.new("TrussPart")
	truss.Anchored = true
	truss.Size = Vector3.new(2, 60, 2)
	truss.CFrame = CFrame.new(60, 30, 2.5)
	truss.Parent = place.world.game.Workspace
	climb(place, bob)
	clean(place, "truss")

	place, bob = start()
	for index = 1, 40 do
		part(place, Vector3.new(60, index * 1.5, 2), Vector3.new(4, 0.4, 0.4))
	end
	climb(place, bob)
	clean(place, "ladder")

	place, bob = start()
	climb(place, bob)
	assert(place:count(nil, bob) > 0, "without anything")
end)

test("water holds somebody", function()
	local place, bob = start()
	waterLevel = 40
	go(place, bob, 4, Vector3.new(4, 8, 0))
	go(place, bob, 4, Vector3.new(8, 0, 0))
	local _, problem = pcall(clean, place, "swimming")
	place.world:moveCharacter(bob, Vector3.new(60, 60, 0))
	go(place, bob, 4, Vector3.new(8, 0, 0))
	waterLevel = nil
	assert(problem == nil, problem)
	assert(place:count("Hover", bob) > 0, "over the water")
end)

--- What is left of a player's score, and how often they were put back or held.
local function standing(place, player)
	local Score = place:module("AntiCheat.Score")
	local record = Score.Find(player.UserId)
	return Score.Get(player).Total, if record then record.Back + record.Held else 0
end

--- Through a wall at x = 80 and back, some times.
local function pass(place, player, times, y)
	for index = 1, times do
		local x = if index % 2 == 1 then { 64, 92 } else { 96, 68 }
		place:module("AntiCheat.Movement").Moved(player, Vector3.new(x[1], y or 3, 0), "test")
		player.Character:PivotTo(CFrame.new(x[1], y or 3, 0))
		place.world:run(2)
		go(place, player, 2, Vector3.new((x[2] - x[1]) / 2, 0, 0))
		place.world:run(1)
	end
end

test("going through thick walls is found at once, through others the third time", function()
	local place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	pass(place, bob, 2)
	same(place:count("Walls", bob), 2, "thick")

	place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(2, 40, 200))
	pass(place, bob, 2)
	same(place:count("Walls", bob), 0, "two")
	pass(place, bob, 1)
	same(place:count("Walls", bob), 1, "three")

	place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(0.6, 40, 200))
	pass(place, bob, 6)
	clean(place, "too thin")

	place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200), { CanCollide = false })
	pass(place, bob, 2)
	place:module("AntiCheat.Movement").Allow(bob, "Noclip", { Walls = true })
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	pass(place, bob, 2)
	clean(place, "not solid, or allowed")

	place, bob = start()
	local gate = part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	local gateway = place.world:env().Instance.new("NoCollisionConstraint")
	gateway.Part0, gateway.Part1 = gate, rootOf(bob)
	gateway.Parent = gate
	pass(place, bob, 3)
	clean(place, "a gate for them alone")
end)

test("nobody gets into a wall sideways or slowly without being seen", function()
	-- Along the wall, and a little closer with each step.
	local place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 2000))
	go(place, bob, 1, Vector3.new(14, 0, 0))
	go(place, bob, 15, Vector3.new(1, 0, 14))
	go(place, bob, 1, Vector3.new(0, 0, 14))
	assert(place:count("Walls", bob) > 0, "sideways")

	-- From a little further each time, since it depends on where they are when somebody looks.
	for index = 0, 9 do
		place, bob = start()
		part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
		go(place, bob, 1, Vector3.new(16.5 + index * 0.0055, 0, 0))
		go(place, bob, 8, Vector3.new(0.3, 0, 0))
		assert(place:count("Walls", bob) > 0, `slowly, {index}`)
	end
end)

test("going through the same wall again and again may be a door on their device", function()
	local place, bob = start()
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	pass(place, bob, 5)
	local full = 0
	for _, incident in place.incidents do
		full += if incident.Check == "Walls" and incident.Strength == 1 then 1 else 0
	end
	assert(full <= 1, `{full} in full`)
	assert(place:count("Walls", bob) >= 4, "still told")
end)

test("doors, corners and what is passable for players are no walls", function()
	-- Closes behind them.
	local place, bob = start()
	local door = part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200), { CanCollide = false })
	for _ = 1, 4 do
		door.CanCollide = false
		pass(place, bob, 1)
		door.CanCollide = true
		place.world:run(3)
	end
	clean(place, "a door that was open")

	-- One that slides away on every device a moment before it does here.
	place, bob = start()
	door = part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	bob.Character:PivotTo(CFrame.new(64, 3, 0))
	place.world:run(2)
	go(place, bob, 1.1, Vector3.new(14, 0, 0))
	door.CFrame = CFrame.new(80, 60, 0)
	place.world:run(2)
	clean(place, "a door that opens")

	-- Around the end of a wall, with pauses in which they go on. Straight from one sample to the next they would
	-- have gone through it.
	place, bob = start()
	part(place, Vector3.new(80, 20, -50), Vector3.new(6, 40, 100))
	local corners = { Vector3.new(75.5, 3, -9), Vector3.new(75.5, 3, 1.5), Vector3.new(84.5, 3, 1.5) }
	table.insert(corners, Vector3.new(84.5, 3, -9))
	bob.Character:PivotTo(CFrame.new(corners[1]))
	place.world:run(2)
	for round = 1, 12 do
		local way = {}
		for index = 1, 3 do
			local from, to = corners[index], corners[index + 1]
			for step = 1, (to - from).Magnitude / 16 / FRAME do
				table.insert(way, from + (to - from).Unit * 16 * FRAME * step)
			end
		end
		for index = 1, #way do
			-- A pause of up to a second, somewhere else each time.
			if index < round * 6 or index > round * 6 + 60 then
				local at = if round % 2 == 1 then index else #way - index + 1
				place.world:moveCharacter(bob, way[at])
			end
			place.world:step()
		end
		place.world:run(1)
	end
	clean(place, "around a corner")

	-- Trusted players go through it all the time.
	place = start()
	place:module("AntiCheat.Calibration").IsTeacher = function()
		return true
	end
	part(place, Vector3.new(80, 20, 0), Vector3.new(6, 40, 200))
	for index = 1, 3 do
		local teacher = place:join(`Teacher{index}`)
		place.world:run(6)
		pass(place, teacher, 1)
	end
	place.world:run(6)
	place.incidents = {}
	local eve = place:join("Eve")
	place.world:run(6)
	pass(place, eve, 3)
	clean(place, "passable")
end)

--- Puts a character into a collision group, as scripts for teams and passes do.
local function setGroup(player, group)
	for _, found in player.Character:GetDescendants() do
		if found:IsA("BasePart") then
			found.CollisionGroup = group
		end
	end
end

--- Somebody in a place where members go through doors, and balconies hold nobody but members.
local function startGroups()
	local place, bob = start()
	local groups = place.world.game:GetService("PhysicsService")
	for _, name in { "Member", "Door", "Balcony" } do
		groups:RegisterCollisionGroup(name)
	end
	groups:CollisionGroupSetCollidable("Door", "Member", false)
	groups:CollisionGroupSetCollidable("Balcony", "Default", false)
	return place, bob
end

--- Two thick walls, 20 studs apart.
local function twoWalls(place, group)
	for x = 80, 100, 20 do
		part(place, Vector3.new(x, 20, 0), Vector3.new(6, 40, 200), { CollisionGroup = group })
	end
end

test("whoever gets another collision group after the spawn may go where that one may", function()
	local place, bob = startGroups()
	twoWalls(place, "Door")
	setGroup(bob, "Member")
	place.world:run(0.5)
	go(place, bob, 4, Vector3.new(14, 0, 0))
	place.world:run(1)
	clean(place, "a member at their own doors")
	same(select(2, standing(place, bob)), 0, "put back")

	-- And without it they are walls again, except for a device that hasn't heard of it yet.
	setGroup(bob, "Default")
	go(place, bob, 1.5, Vector3.new(-14, 0, 0))
	place.world:run(2)
	clean(place, "right after it was taken away")
	go(place, bob, 2.5, Vector3.new(-14, 0, 0))
	place.world:run(1)
	assert(place:count("Walls", bob) > 0, "no member any more")
end)

test("what is only solid for a collision group is a wall for those in it", function()
	local place, bob = startGroups()
	twoWalls(place, "Balcony")
	go(place, bob, 4, Vector3.new(14, 0, 0))
	place.world:run(1)
	clean(place, "not solid for this one")
	setGroup(bob, "Member")
	place.world:run(3)
	go(place, bob, 4, Vector3.new(-14, 0, 0))
	place.world:run(1)
	same(place:count("Walls", bob), 2, "after the change")

	-- Changing it is no way through what was solid before and still is.
	place, bob = startGroups()
	twoWalls(place, "Default")
	for index = 1, 40 do
		setGroup(bob, if index % 2 == 0 then "Default" else "Member")
		go(place, bob, 0.1, Vector3.new(14, 0, 0))
	end
	place.world:run(1)
	same(place:count("Walls", bob), 2, "while it changes")
end)

test("a floor that only holds a collision group holds whoever is in it now", function()
	local place, bob = startGroups()
	part(place, Vector3.new(60, 40, 0), Vector3.new(40, 1, 40), { CollisionGroup = "Balcony" })
	setGroup(bob, "Member")
	place.world:run(3)
	place:module("Characters").Teleport(bob, CFrame.new(60, 43.5, 0))
	place.world:run(3)
	go(place, bob, 1, Vector3.new(14, 0, 0))
	place.world:run(1)
	clean(place, "on the floor")
	-- Half over the edge, where no ray from the middle finds it.
	go(place, bob, 1, Vector3.new(6.8, 0, 0))
	go(place, bob, 4, Vector3.new(0, 0, 3))
	clean(place, "at its edge")
	-- And nobody else.
	setGroup(bob, "Default")
	place.world:run(1)
	go(place, bob, 4, Vector3.new(-3, 0, 0))
	assert(place:count("Hover", bob) > 0, "no member any more")
end)

test("the one who is flung isn't blamed, the one who spins is", function()
	local function fling(spin, seconds, isFirst)
		local place, bob = start()
		local eve = place:join("Eve")
		place.world:run(6)
		eve.Character:PivotTo(CFrame.new(66, 3, 0))
		place.world:run(4)
		rootOf(eve).AssemblyAngularVelocity = Vector3.new(0, spin, 0)
		place.world:run(seconds)
		place.incidents = {}
		go(place, bob, 4, Vector3.new(-120, 20, 0))
		go(place, bob, 1, Vector3.new(-20, -80, 0))
		if not isFirst then
			-- One alone may have run past somebody who was hit by something.
			local carl = place:join("Carl")
			carl.Character:PivotTo(CFrame.new(72, 3, 0))
			place.world:run(8)
			place.incidents = {}
			go(place, carl, 4, Vector3.new(120, 20, 0))
			same(place:count(nil, carl), 0, "the second victim")
		end
		place.world:run(4)
		return place, bob, eve
	end
	local place, bob, eve = fling(5000, 1)
	same(place:count(nil, bob), 0, "the victim")
	same(place:count("Fling", eve), 1, "the flinger")
	place, bob, eve = fling(5000, 1, true)
	same(place:count(nil, bob), 0, "the only victim")
	same(place:count("Fling", eve), 0, "with one victim")
	place, bob, eve = fling(5000, 0.1)
	same(place:count("Fling", eve), 0, "spun only when they met")
	same(place:count("Speed", bob), 0)
	place, bob, eve = fling(63, 1)
	same(place:count(nil, eve), 0, ";spin")
	same(place:count("Speed", bob), 0)
	place, bob, eve = fling(0, 1, true)
	assert(place:count("Speed", bob) > 0, "nobody spun")
	same(place:count(nil, eve), 0)
end)

test("whoever is thrown again and again by the same one is never put back, and that one is named", function()
	--- Eve comes to where Bob stands each time, and spins. He falls like anything that was thrown.
	local function throwing(hasWalls)
		local place, bob = start()
		local eve = place:join("Eve")
		place.world:run(6)
		rootOf(eve).AssemblyAngularVelocity = Vector3.new(0, 5000, 0)
		-- Those who tumble beside them didn't do it.
		local others = { place:join("Carl"), place:join("Dan"), place:join("Finn") }
		for _, other in others do
			rootOf(other).AssemblyAngularVelocity = Vector3.new(0, 40, 0)
		end
		place.world:run(6)
		place.incidents = {}
		local up, air = 255, 2.6
		for round = 1, 12 do
			local at = rootOf(bob).Position
			eve.Character:PivotTo(CFrame.new(at.X + 3, 3, at.Z))
			for index, other in others do
				other.Character:PivotTo(CFrame.new(at.X, 3, at.Z + 5 + index))
			end
			place.world:run(0.7)
			local origin = rootOf(bob).Position
			local side = if origin.X > 0 then -1 else 1
			-- Another one each time, because going through the same one again counts for little anyway.
			local wall = if hasWalls
				then part(place, origin + Vector3.new(side * 200, 0, 0), Vector3.new(6, 1000, 200))
				else nil
			follow(place, bob, air + 0.3, function(t)
				local s = math.min(t, air)
				return Vector3.new(
					origin.X + side * 300 * s,
					math.max(3, 3 + up * t - 98.1 * t * t),
					origin.Z
				)
			end)
			place.world:run(3)
			if wall then
				wall:Destroy()
			end
			local total, undone = standing(place, bob)
			same(undone, 0, `put back or held in round {round}`)
			assert(total < 30, `round {round}: {total} points, which staff are told about`)
		end
		return place, bob, eve
	end
	local place, bob, eve = throwing(false)
	assert(place:count(nil, bob) > 0, "it still counts a little after the first times")
	assert(place:count("Fling", eve) > 0, "nobody hears of who does it")
	place.world:assertNoErrors()
	place, bob = throwing(true)
	assert(place:count("Walls", bob) > 0, "the walls weren't seen")
	for _, incident in place.incidents do
		assert(
			incident.Player ~= bob or UNSCORED[incident.Check] or incident.Strength <= 0.25,
			`{incident.Check} in full`
		)
	end
end)

test("whoever is thrown again and again without a long spin is never put back either", function()
	-- Some cheats give their own body a huge speed for a moment, or only spin while they touch somebody.
	for _, property in { "AssemblyLinearVelocity", "AssemblyAngularVelocity" } do
		local place, bob = start()
		local eve = place:join("Eve")
		place.world:run(6)
		place.incidents = {}
		local up, air = 255, 2.6
		for round = 1, 12 do
			local at = rootOf(bob).Position
			eve.Character:PivotTo(CFrame.new(at.X + 3, 3, at.Z))
			place.world:run(0.7)
			local origin = rootOf(bob).Position
			local side = if origin.X > 0 then -1 else 1
			rootOf(eve)[property] = Vector3.new(0, 5000, 0)
			follow(place, bob, air + 0.3, function(t)
				if t > 0.2 then
					rootOf(eve)[property] = Vector3.zero
				end
				local s = math.min(t, air)
				return Vector3.new(
					origin.X + side * 300 * s,
					math.max(3, 3 + up * t - 98.1 * t * t),
					origin.Z
				)
			end)
			place.world:run(3)
			local total, undone = standing(place, bob)
			same(undone, 0, `{property}: put back or held in round {round}`)
			assert(total < 30, `{property}, round {round}: {total} points, which staff are told about`)
		end
		place.world:assertNoErrors()
	end
end)

test("what hits somebody is found among everything else that is there", function()
	for _, isLoaded in { false, true } do
		local place, bob = start()
		-- Pebbles on the ground all around, more than anybody would look at one by one.
		for index = 0, 299 do
			part(place, Vector3.new(50 + index % 20, 0, index // 20 - 7), Vector3.one)
		end
		if isLoaded then
			-- Without anybody whose device moves it, so that it isn't their own.
			local ball = part(place, Vector3.new(63, 4, 0), Vector3.new(3, 3, 3), { Anchored = false })
			ball:SetNetworkOwner(nil)
			ball.AssemblyLinearVelocity = Vector3.new(0, 0, 200)
		end
		place.world:run(1)
		place.incidents = {}
		go(place, bob, 4, Vector3.new(-120, 20, 0))
		go(place, bob, 1, Vector3.new(-20, -80, 0))
		place.world:run(4)
		same(place:count(nil, bob) == 0, isLoaded, if isLoaded then "hit by a ball" else "hit by nothing")
	end
end)

test("nobody is excused for moving on beside somebody who spins or races", function()
	-- Two who do it together: one spins or claims a huge speed, the other one is too fast or flies, and they stay side by
	-- side.
	for name, velocity in
		{
			fast = Vector3.new(36, 0, 0),
			faster = Vector3.new(56, 0, 0),
			up = Vector3.new(0, 100, 0),
			["fast, racing"] = Vector3.new(36, 0, 0),
			["faster, racing"] = Vector3.new(56, 0, 0),
			["up, racing"] = Vector3.new(0, 100, 0),
		}
	do
		local isRacing = string.find(name, "racing", 1, true) ~= nil
		local place, bob = start()
		local eve = place:join("Eve")
		place.world:run(6)
		place.incidents = {}
		for step = 1, 60 / FRAME do
			local way = if (step * FRAME) % 20 < 10 then velocity else -velocity
			if isRacing then
				rootOf(eve).AssemblyLinearVelocity = Vector3.new(5000, 0, 0)
			else
				rootOf(eve).AssemblyAngularVelocity = Vector3.new(0, 5000, 0)
			end
			local root = rootOf(bob)
			if not root.Anchored then
				place.world:moveCharacter(bob, root.Position + way * FRAME)
			end
			eve.Character:PivotTo(CFrame.new(root.Position + Vector3.new(3, 0, 0)))
			place.world:step()
		end
		local full = 0
		for _, incident in place.incidents do
			full += if incident.Player == bob and incident.Strength >= 0.5 then 1 else 0
		end
		assert(full >= 3, `{name}: only {full} in full`)
		assert(select(2, standing(place, bob)) > 0, `{name}: never put back`)
	end
end)

test("a force that a script on the server put on somebody explains their speed", function()
	local place, bob = start()
	local new = place.world:env().Instance.new
	local attachment = new("Attachment")
	attachment.Parent = rootOf(bob)
	local force = new("LinearVelocity")
	force.Attachment0 = attachment
	force.MaxForce = 1e6
	force.VectorVelocity = Vector3.new(0, 0, 60)
	force.Parent = rootOf(bob)
	go(place, bob, 6, Vector3.new(0, 0, 60))
	clean(place, "pushed")
	place.world:run(4)
	go(place, bob, 6, Vector3.new(0, 0, 200))
	assert(place:count("Speed", bob) > 0, "faster than it pushes")
	force.Enabled = false
	place.world:run(6)
	go(place, bob, 6, Vector3.new(0, 0, 60))
	assert(place:count("Speed", bob) > 0, "without")
end)

test("vehicles may be fast, and only as fast as they are here", function()
	local place, bob = start()
	local Calibration = place:module("AntiCheat.Calibration")
	local noted = 0
	Calibration.NoteVehicle = function(_, speed)
		noted = math.max(noted, speed)
	end
	local seat = place.world:env().Instance.new("Seat")
	seat.CFrame = CFrame.new(-60, 2, 0)
	seat.Parent = place.world.game.Workspace
	seat:SetNetworkOwner(bob)
	place.world:run(1)
	seat:Sit(bob.Character.Humanoid)
	place.world:run(1)
	local function drive(speed, seconds)
		local origin = rootOf(bob).Position
		follow(place, bob, seconds, function(at)
			return origin + Vector3.new(0, 0, speed * at)
		end)
	end
	drive(150, 5)
	clean(place, "while nothing is known")
	assert(noted > 140 and noted < 160, `noted {noted}`)
	Calibration.GetVehicleSpeed = function()
		return 160
	end
	drive(-150, 5)
	clean(place, "as fast as others")
	-- Jumping off at full speed.
	bob.Character.Humanoid.Sit = false
	go(place, bob, 1, Vector3.new(0, 0, -100))
	go(place, bob, 4, Vector3.new(0, 0, -14))
	clean(place, "jumping off")
	seat:Sit(bob.Character.Humanoid)
	place.world:run(1)
	drive(600, 4)
	assert(place:count("Speed", bob) > 0, "too fast")

	-- Whoever is driven around can't help it.
	place, bob = start()
	local eve = place:join("Eve")
	place:module("AntiCheat.Calibration").GetVehicleSpeed = function()
		return 160
	end
	local bench = place.world:env().Instance.new("Seat")
	bench.CFrame = CFrame.new(-60, 2, 0)
	bench.Parent = place.world.game.Workspace
	bench:SetNetworkOwner(eve)
	place.world:run(5)
	bench:Sit(bob.Character.Humanoid)
	place.world:run(1)
	place.incidents = {}
	drive(600, 4)
	clean(place, "a passenger")
end)

test("what only hangs on somebody explains nothing, and a coil only the jumps that it makes", function()
	local new
	local function push(class, fields)
		local place, bob = start()
		new = place.world:env().Instance.new
		local mover = new(class)
		for key, value in fields do
			mover[key] = value
		end
		mover.Parent = rootOf(bob)
		return place, bob, mover
	end
	-- Without a force it does nothing.
	local place, bob = push("BodyVelocity", { Velocity = Vector3.new(0, 0, 200), MaxForce = Vector3.zero })
	go(place, bob, 6, Vector3.new(0, 0, 60))
	assert(place:count("Speed", bob) > 0, "a push without a force")

	-- Its attachment is on something else.
	place, bob = start()
	new = place.world:env().Instance.new
	local balloon = part(place, Vector3.new(0, 60, 0), Vector3.one)
	local attachment = new("Attachment")
	attachment.Parent = balloon
	local force = new("LinearVelocity")
	force.Attachment0 = attachment
	force.MaxForce = 1e6
	force.VectorVelocity = Vector3.new(0, 0, 200)
	force.Parent = bob.Character
	go(place, bob, 6, Vector3.new(0, 0, 60))
	assert(place:count("Speed", bob) > 0, "a balloon")

	-- One that is gone after a moment, as for a dash.
	local dash
	place, bob, dash =
		push("BodyVelocity", { Velocity = Vector3.new(0, 0, 90), MaxForce = Vector3.new(1e6, 0, 1e6) })
	go(place, bob, 0.3, Vector3.new(0, 0, 90))
	dash:Destroy()
	go(place, bob, 1, Vector3.new(0, 0, 60))
	clean(place, "a dash")
end)

test("somebody who jumps far more often than scripts do has no excuse left", function()
	local place, bob = start()
	local Movement = place:module("AntiCheat.Movement")
	-- From this it is known that the server hears of them.
	Movement.Moved(bob, Vector3.new(0, 3, 0), "test")
	bob.Character:PivotTo(CFrame.new(0, 3, 0))
	place.world:run(6)
	place.incidents = {}
	go(place, bob, 4, Vector3.new(14, 0, 0))
	same(Movement.HasBlinked(bob), false, "walking")
	place.world:moveCharacter(bob, rootOf(bob).Position + Vector3.new(200, 0, 0))
	same(Movement.HasBlinked(bob), true, "before the next sample")
	place.world:run(0.5)
	same(Movement.HasBlinked(bob), true, "after it")
	place.world:run(3)
	same(Movement.HasBlinked(bob), false, "later")
	Movement.Moved(bob, Vector3.new(0, 3, 0), "test")
	bob.Character:PivotTo(CFrame.new(0, 3, 0))
	place.world:step()
	same(Movement.HasBlinked(bob), false, "by a script")
end)

test("a pause of the server isn't held against anyone, but only for so long", function()
	local place, bob = start()
	go(place, bob, 3, Vector3.new(0, 0, 16))
	for _ = 1, 3 do
		local z = rootOf(bob).Position.Z
		place.world:moveCharacter(bob, Vector3.new(60, 3, z + 32)):step(2)
		go(place, bob, 5, Vector3.new(0, 0, -14))
	end
	clean(place, "a slow server")
	-- Slow all the time is how the server is, and no excuse.
	for _ = 1, 100 do
		local z = rootOf(bob).Position.Z
		place.world:moveCharacter(bob, Vector3.new(60, 3, z + 40)):step(0.2)
	end
	assert(place:count("Speed", bob) > 0, "too fast on a slow server")
end)

test("a pause of the server doesn't leave everyone's turn in the same frame", function()
	local place = start()
	for index = 1, 39 do
		place:join(`Guest{index}`)
	end
	-- Replays ask for everybody's ping as well, now and then. Only the turns of this check are counted here.
	place:module("AntiCheat.Replay.Recorder").SetOn(false)
	place.world:run(8)
	place.world:step(2)
	local calls = place.world.server.calls
	local worst, all = 0, 0
	for _ = 1, 60 do
		local before = calls.GetNetworkPing
		place.world:step()
		worst = math.max(worst, calls.GetNetworkPing - before)
		all += calls.GetNetworkPing - before
	end
	assert(worst <= 7, `{worst} people in a frame`)
	assert(all >= 40 * 6, `{all} samples in a second`)
end)

test("a server that becomes slow looks at everyone as often as it can", function()
	local place = start()
	for index = 1, 39 do
		place:join(`Guest{index}`)
	end
	place.world:run(8)
	local calls = place.world.server.calls
	place.world:step(0.2)
	-- Everyone is due in each of these frames.
	for frame = 1, 5 do
		local before = calls.GetNetworkPing
		place.world:step(0.2)
		local count = calls.GetNetworkPing - before
		assert(count >= 40, `{count} people in long frame {frame}`)
	end
end)

test("spawning gives time to arrive, and isn't a way to go anywhere", function()
	local place = Place.new()
	place:arm()
	local bob = place:join("Bob")
	go(place, bob, 4, Vector3.new(20, 0, 0))
	place.world:run(4)
	clean(place, "spawning")
	place.world:await(function()
		bob:LoadCharacterAsync()
	end)
	place.world:run(2)
	place.world:moveCharacter(bob, Vector3.new(0, 3, 240))
	go(place, bob, 1, Vector3.new(0, 0, 200))
	place.world:run(4)
	same(place:count("Teleport", bob), 1, "far from the spawn")
	place.world:assertNoErrors()
end)

test("others can ask where somebody was, and whether they are playing", function()
	local place, bob = start()
	local Movement = place:module("AntiCheat.Movement")
	same(Movement.IsActive(bob), false, "standing")
	local from = rootOf(bob).Position
	local active = 0
	place:module("AntiCheat.Calibration").NoteActive = function(player, seconds)
		same(player, bob)
		active += seconds
	end
	go(place, bob, 21, Vector3.new(0, 0, 10))
	same(Movement.IsActive(bob), true, "walking")
	assert(active > 19 and active < 22, `{active} seconds`)
	local now = rootOf(bob).Position
	same(Movement.PositionAt(bob, 0), now)
	for _, ago in { 0.4, 1, 1.4 } do
		local was = Movement.PositionAt(bob, ago)
		local expected = now.Z - 10 * ago
		assert(math.abs(was.Z - expected) < 1.6, `{ago} s ago: {was.Z}, expected {expected}`)
	end
	assert(from.Z < now.Z)
	place.world:run(3)
	same(Movement.IsActive(bob), false, "standing again")
	bob.Character:Destroy()
	place.world:run(0.5)
	same(Movement.PositionAt(bob, 0), nil)
	same(Movement.PositionAt(bob, 1), nil)
	place.world:removePlayer(bob)
	same(Movement.PositionAt(bob, 0), nil)
	same(#Movement.Describe(bob), 0)
end)

test("a position that can't exist is corrected at once", function()
	local place, bob = start(nil, "Invalid")
	local from = rootOf(bob).Position
	place.world:moveCharacter(bob, Vector3.new(0 / 0, 3, 0)):run(0.5)
	same(place:count("Invalid", bob), 1)
	assert((rootOf(bob).Position - from).Magnitude < 1, tostring(rootOf(bob).Position))
	place.world:assertNoErrors()
end)

test("with server authority only positions that can't exist are looked at", function()
	local place, bob = start({ authorityMode = "Server" })
	local Movement = place:module("AntiCheat.Movement")
	local Calibration = place:module("AntiCheat.Calibration")
	for index = 1, 10 do
		rootOf(bob).CFrame = CFrame.new(60, 40, index * 50)
		place.world:run(1)
	end
	clean(place, "server authority")
	assert(string.find(Movement.Describe(bob)[1], "Roblox simulates movement", 1, true))
	assert(
		string.find(Calibration.GetStatus("Speed").Reason or "", "Roblox simulates", 1, true),
		"the status"
	)
end)

test("everything is let go of when players leave", function()
	local place = Place.new()
	place:arm()
	for index = 1, 5 do
		local player = place:join(`Guest{index}`)
		place:module("AntiCheat.Movement").Allow(player, "Fly", { Any = true })
		place.world:run(1)
		place.world:removePlayer(player)
		place:module("AntiCheat.Movement").Moved(player, Vector3.zero, "too late")
		place:module("AntiCheat.Movement").Revoke(player, "Fly")
		same(#place:module("AntiCheat.Movement").Describe(player), 0)
	end
	place.world:run(3)
	place.world:assertNoErrors()
end)

Harness.finish()
