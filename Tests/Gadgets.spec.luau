--!nocheck
--[[
	The portal gun, the grapple hook, the jetpack and the hoverboard, with the devices of their players and the whole anti-cheat
	running, see GadgetWorld. GadgetsFair.spec has how they are judged over bad connections. How they feel and look has to be seen in
	Studio.
]]

local GadgetWorld = require("./GadgetWorld")
local Harness = require("./Harness")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

local ADMIN, BOB, EVE = 20, 30, 31
local LEVEL = Vector3.new(1, 0, 1)

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function between(actual, least, most, what)
	if not (actual >= least and actual <= most) then
		error(`{what} is {actual}, not between {least} and {most}`, 2)
	end
end

local function start(options, at)
	local map = GadgetWorld.new(options)
	return map, map.join("Bob", BOB, at or CFrame.new(0, 3, 0))
end

--- Everything on somebody that this put there.
local function leftovers(map, player)
	local found = {}
	for _, name in
		{
			"KeystoneJetpack",
			"KeystoneHoverboard",
			"KeystoneGrapple",
			"KeystoneFling",
		}
	do
		for _, one in player.Character:GetDescendants() do
			if one.Name == Harness.nameOf(map.world, name) and not one:IsA("Attachment") then
				table.insert(found, `{one.ClassName} {name}`)
			end
		end
	end
	return table.concat(found, ", ")
end

------------------------------------------------------------------------------------------------ the jetpack

test("a jetpack flies while jump is held, runs out, lands softly, and nobody is blamed", function()
	local map, bob = start()
	map.run(map.owner.Player, "jetpack bob", "Gave Bob a jetpack")
	assert(bob.Player.Character:FindFirstChild("KeystoneJetpack"), "it isn't on their back")
	map.live(1)
	bob.Walk(Vector3.xAxis)
	map.jump(bob, true)
	local highest, fastest = 0, 0
	map.live(6, function()
		highest = math.max(highest, bob.Root().Position.Y)
		fastest = math.max(fastest, (bob.Velocity * LEVEL).Magnitude)
	end)
	between(highest, 60, 150, "how high a full tank gets")
	between(fastest, 40, 48, "how fast it is")
	map.jump(bob, false)
	bob.Walk(nil)
	local hardest = 0
	map.live(8, function()
		if bob.Root().Position.Y < 9 then
			hardest = math.max(hardest, -bob.Velocity.Y)
		end
	end)
	between(bob.Root().Position.Y, 2, 5, "where they stand afterwards")
	assert(hardest < 45, `they came down at {hardest} studs per second`)
	expect(bob.Taken(), 0, "what still moves them on the ground")
	map.needClean("a flight with an empty tank")
	-- It has filled up by now.
	map.live(3)
	map.jump(bob, true)
	map.live(2)
	assert(bob.Root().Position.Y > 25, "it didn't fill up")
	map.jump(bob, false)
	map.live(6)
	map.needClean("the second flight")
	map.run(map.owner.Player, "unjetpack bob")
	map.live(0.5)
	expect(leftovers(map, bob.Player), "", "what is left")
end)

test("walking and jumping with a jetpack is as always", function()
	local map, bob = start()
	map.run(map.owner.Player, "jetpack bob")
	map.live(1)
	map.jump(bob, true)
	map.live(0.1)
	map.jump(bob, false)
	local highest, taken = 0, 0
	map.live(1.5, function()
		highest = math.max(highest, bob.Root().Position.Y)
		taken = math.max(taken, bob.Taken())
	end)
	between(highest, 5, 12, "how high a jump is")
	expect(taken, 0, "what moved them in it")
	map.needClean("a jump")
end)

test("whoever wears one and flies higher or faster than it can is still caught", function()
	for name, velocity in { faster = Vector3.new(66, 0, 0), higher = Vector3.new(0, 60, 0) } do
		local map, bob = start()
		map.run(map.owner.Player, "jetpack bob")
		map.live(5)
		table.remove(map.bodies)
		local place = bob.Root().Position
		for _ = 1, 9 / GadgetWorld.STEP do
			place += velocity * GadgetWorld.STEP
			map.world:moveCharacter(bob.Player, place)
			map.world:step(GadgetWorld.STEP)
		end
		assert(#map.incidents() > 0, `nobody noticed somebody who flew {name}`)
	end
end)

test("taken away high up, it lets them down unharmed", function()
	local map, bob = start()
	map.run(map.owner.Player, "jetpack bob")
	map.live(1)
	map.jump(bob, true)
	map.live(3)
	assert(bob.Root().Position.Y > 50)
	map.run(map.owner.Player, "unjetpack bob")
	map.jump(bob, false)
	map.live(0.3)
	expect(bob.Taken(), 0, "what moves them without it")
	map.live(8)
	between(bob.Root().Position.Y, 2, 5, "where they are afterwards")
	expect(bob.Player.Character.Humanoid.Health, 100, "their health")
	map.needClean("losing it in the air")
	expect(leftovers(map, bob.Player), "", "what is left")
end)

test("it stays after a respawn, not after they leave, and a jail and ice hold them", function()
	local map, bob = start()
	map.run(map.owner.Player, "jetpack bob")
	map.world:await(function()
		bob.Player:LoadCharacterAsync()
	end)
	map.live(1)
	assert(bob.Player.Character:FindFirstChild("KeystoneJetpack"), "it is gone after a respawn")
	for _, hold in { "jail", "freeze" } do
		bob.Player.Character:PivotTo(CFrame.new(0, 3, 0))
		map.live(0.5)
		map.run(map.owner.Player, `{hold} bob`)
		map.live(0.2)
		local held = bob.Root().Position
		map.jump(bob, true)
		map.live(2)
		assert((bob.Root().Position - held).Magnitude < 8, `they flew out of {hold}`)
		expect(bob.Taken(), 0, `what moves them in {hold}`)
		map.jump(bob, false)
		map.run(map.owner.Player, `un{hold} bob`)
		map.live(1)
	end
	map.needClean("jail and ice")
end)

test("the setting decides how long it burns, and 0 is forever", function()
	local map = GadgetWorld.new({
		configure = function(config)
			config.Gadgets.JetpackFuel = 0
		end,
	})
	local bob = map.join("Bob", BOB, CFrame.new(0, 3, 0))
	map.run(map.owner.Player, "jetpack bob")
	map.live(1)
	map.jump(bob, true)
	map.live(9)
	assert(bob.Root().Position.Y > 230, `they only got {bob.Root().Position.Y} studs up`)
	map.needClean("an endless tank")
end)

------------------------------------------------------------------------------------------------ the grapple hook

test("a grapple hook holds on to a wall, swings and reels, and a jump lets go", function()
	local map, bob = start(nil, CFrame.new(-6, 3, 0))
	map.arm(bob, "grapple")
	-- On the roof side: a ceiling over them to swing below.
	bob.Player.Character:PivotTo(CFrame.new(84, 3, 0))
	map.live(0.5)
	local client = bob.Client
	map.aim(bob, Vector3.new(100, 40, 0))
	map.trigger(bob, true)
	map.live(0.1)
	map.trigger(bob, false)
	map.live(0.5)
	local hooks = map.news(map.owner.Player, "Ropes")
	assert(hooks[1] and hooks[1].Hook, "nobody was told about the hook")
	expect(hooks[1].Hook.Kind, "holds", "what it does")
	assert(bob.Has("Swing"), "the anti-cheat doesn't know that they hang on it")
	expect(bob.Taken(), 0, "what moves them before they reel in")

	client:pressKey(Enum.KeyCode.E)
	local fastest = 0
	map.live(0.6, function()
		fastest = math.max(fastest, bob.Velocity.Magnitude)
	end)
	client:releaseKey(Enum.KeyCode.E)
	assert(bob.Root().Position.Y > 9, `reeling in only got them to {bob.Root().Position}`)
	between(fastest, 25, 96, "how fast it reels")
	-- They swing on without reeling.
	bob.Walk(Vector3.xAxis)
	local least, most = math.huge, -math.huge
	map.live(3, function()
		least, most = math.min(least, bob.Root().Position.X), math.max(most, bob.Root().Position.X)
		assert(
			(bob.Root().Position - Vector3.new(100, 40, 0)).Magnitude < 45,
			"the rope is longer than it was"
		)
	end)
	assert(most - least > 6, `they only swung {most - least} studs`)
	map.jump(bob, true)
	map.live(0.2)
	map.jump(bob, false)
	map.live(6)
	expect(bob.Taken(), 0, "what moves them after they landed")
	expect(bob.Has("Swing"), false, "whether the anti-cheat still lets them")
	map.needClean("swinging")
	map.run(map.owner.Player, "ungrapple bob")
	map.live(0.3)
	expect(leftovers(map, bob.Player), "", "what is left")
end)

test("a rope is no way to fly: who stays above the hook or gets too far away is cut off", function()
	for name, goal in { above = Vector3.new(0, 90, -30), far = Vector3.new(1000, 3, 0) } do
		local map, bob = start()
		map.arm(bob, "grapple")
		local answer = map.use(bob, "hook", Vector3.new(0, 20, -40), { Do = "shoot" })
		assert(answer.Ok, answer.Message)
		map.live(0.5)
		assert(bob.Has("Swing"))
		table.remove(map.bodies)
		local place = bob.Root().Position
		local way = (goal - place).Unit * 85
		for _ = 1, 20 / GadgetWorld.STEP do
			if (goal - place).Magnitude > 4 then
				place += way * GadgetWorld.STEP
			end
			map.world:moveCharacter(bob.Player, place)
			map.world:step(GadgetWorld.STEP)
		end
		local isCut = false
		for _, news in map.news(map.owner.Player, "Ropes") do
			isCut = isCut or news.Over ~= nil
		end
		assert(isCut, `the rope held somebody {name}`)
		assert(#map.incidents() > 0, `nobody noticed somebody {name}`)
	end
end)

test("freezing, jail and putting it away end the rope", function()
	local map, bob = start()
	map.arm(bob, "grapple")
	for _, how in { "freeze bob", "jail bob", "tool" } do
		bob.Player.Character:PivotTo(CFrame.new(0, 3, 0))
		map.live(1)
		local tool = map.toolOf(bob.Player, "grapple")
		if tool.Parent ~= bob.Player.Character then
			bob.Player.Character.Humanoid:EquipTool(tool)
			map.live(0.3)
		end
		local before = #map.news(map.owner.Player, "Ropes")
		assert(map.use(bob, "hook", Vector3.new(0, 20, -40), { Do = "shoot" }).Ok)
		if how == "tool" then
			bob.Player.Character.Humanoid:UnequipTools()
		else
			map.run(map.owner.Player, how)
		end
		map.live(0.6)
		local news = map.news(map.owner.Player, "Ropes")
		expect(#news - before, 2, `what everybody hears ({how})`)
		assert(news[#news].Over, `the rope still holds ({how})`)
		if how ~= "tool" then
			local answer = map.use(bob, "hook", Vector3.new(0, 20, -40), { Do = "shoot" })
			expect(answer.Ok, false, `a shot while held ({how})`)
			map.run(map.owner.Player, "un" .. how)
		end
	end
	map.needClean("ropes that end")
end)

test("a hook pulls small loose things and bots over, and leaves what works alone", function()
	local map, bob = start()
	map.arm(bob, "grapple")
	local crate = map.part("Crate", Vector3.new(30, 1.5, 0), Vector3.new(3, 3, 3), { Anchored = false })
	assert(map.use(bob, "hook", crate.Position, { Do = "shoot" }).Ok)
	map.live(0.4)
	local speed = crate.AssemblyLinearVelocity
	assert(speed.X < -15 and speed.Y > 10, `the crate flies at {speed}`)
	expect(bob.Has("Swing"), false, "whether they hang on a crate")
	local heavy = map.part("Truck", Vector3.new(30, 6, 30), Vector3.new(12, 12, 12), { Anchored = false })
	map.live(0.5)
	local answer = map.use(bob, "hook", heavy.Position, { Do = "shoot" })
	expect(answer.Ok, false, "a hook on something large and loose")
	assert(string.find(answer.Message, "too loose", 1, true), answer.Message)

	map.run(map.owner.Player, "clone owner 1")
	map.live(1)
	local Copies = map.server("Services.Copies")
	local copy = Copies.GetAll()[1]
	assert(copy, "there is no clone")
	local before = Copies.PlaceOf(copy)
	assert(map.use(bob, "hook", before, { Do = "shoot" }).Ok)
	map.live(2.5)
	local after = Copies.PlaceOf(copy)
	assert(
		(after - bob.Root().Position).Magnitude < (before - bob.Root().Position).Magnitude - 15,
		`the clone went from {before} to {after}`
	)
	map.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ the hoverboard

test("a hoverboard rides, jumps, spins, goes over water, and nobody is blamed", function()
	local map, bob = start()
	map.arm(bob, "hoverboard")
	assert(bob.Player.Character:FindFirstChild("KeystoneHoverboard"), "there is no board")
	map.live(0.5)
	expect(bob.Taken(), 1, "what moves them")
	between(bob.Root().Position.Y, 4.5, 6, "how high they stand")
	bob.Walk(Vector3.xAxis)
	local fastest = 0
	map.live(3, function()
		fastest = math.max(fastest, bob.Velocity.Magnitude)
	end)
	between(fastest, 45, 53, "how fast it is")
	bob.Walk(Vector3.zAxis)
	map.live(1)
	map.jump(bob, true)
	map.live(0.2)
	map.jump(bob, false)
	map.live(0.1)
	map.jump(bob, true)
	local before = bob.Root().CFrame.LookVector
	map.live(0.25)
	assert(bob.Root().CFrame.LookVector:Dot(before) < 0.5, "the second jump doesn't turn them")
	map.jump(bob, false)
	map.live(2)
	bob.Walk(nil)
	map.live(3)
	map.needClean("a ride")
	map.run(map.owner.Player, "flood")
	map.live(26)
	assert(bob.Root().Position.Y > 6 or not bob.Has("Ride"), `the board sank to {bob.Root().Position}`)
	map.needClean("a ride on a flood")
	map.run(map.owner.Player, "stopflood")
	map.live(8)
	map.run(map.owner.Player, "unhoverboard bob")
	map.live(0.5)
	expect(leftovers(map, bob.Player), "", "what is left")
	expect(bob.Taken(), 0, "what moves them without it")
end)

test("what holds somebody takes them off the board, and they are on it again after that", function()
	local map, bob = start()
	map.arm(bob, "hoverboard")
	map.live(0.5)
	map.run(map.owner.Player, "freeze bob")
	map.live(0.5)
	expect(bob.Player.Character:FindFirstChild("KeystoneHoverboard"), nil, "the board while frozen")
	expect(bob.Taken(), 0, "what moves them while frozen")
	map.run(map.owner.Player, "unfreeze bob")
	map.live(0.8)
	assert(bob.Player.Character:FindFirstChild("KeystoneHoverboard"), "the board isn't back")
	bob.Player.Character.Humanoid:UnequipTools()
	map.live(0.5)
	expect(leftovers(map, bob.Player), "", "what is left when it is put away")
	between(bob.Root().Position.Y, 2, 5, "where they stand")
	map.needClean("off and on")
end)

test(
	"what throws people around has them while they use one, and they come down unharmed and without blame",
	function()
		for _, gadget in { "jetpack", "hoverboard", "grapple" } do
			local map, bob = start()
			if gadget == "jetpack" then
				map.run(map.owner.Player, "jetpack bob")
			else
				map.arm(bob, gadget)
			end
			map.live(0.5)
			for _, line in { "launch bob", "tornado e5", "nuke" } do
				map.jump(bob, true)
				map.run(map.owner.Player, line)
				map.live(3)
				map.jump(bob, false)
				map.live(9)
			end
			map.run(map.owner.Player, "untornado")
			map.live(6)
			assert(bob.Player.Character.Humanoid.Health > 0, `somebody with {gadget} died`)
			between(bob.Root().Position.Y, 1, 45, `how high somebody with {gadget} is after it`)
			map.run(map.owner.Player, `un{gadget} bob`)
			map.live(1)
			expect(leftovers(map, bob.Player), "", `what is left of {gadget}`)
			map.needClean(`{gadget} in a disaster`)
		end
	end
)

------------------------------------------------------------------------------------------------ the portal gun

local function shootPortal(map, body, which, at)
	local answer = map.use(body, "portal", at, { Do = "shoot", Which = which })
	map.live(0.7)
	return answer
end

--- One on the wall ahead and one on the floor beside Bob, or elsewhere.
local function openPair(map, body, first, second)
	for which, at in { first, second } do
		local answer = shootPortal(map, body, which, at)
		assert(answer.Ok, answer.Message)
	end
end

local function portals(map)
	local found = {}
	for _, news in map.news(map.owner.Player, "Portals") do
		if news.Portal then
			found[news.Portal.Id] = news.Portal
		elseif news.Closed then
			found[news.Closed] = nil
		end
	end
	local byWhich = {}
	for id, portal in found do
		if not byWhich[portal.Which] or byWhich[portal.Which].Id < id then
			byWhich[portal.Which] = portal
		end
	end
	return byWhich
end

test("a portal needs a firm, flat and large enough place that can be walked to", function()
	local map, bob = start()
	map.arm(bob, "portalgun")
	local function refuse(at, words)
		local answer = shootPortal(map, bob, 1, at)
		expect(answer.Ok, false, `a portal at {at}`)
		assert(string.find(answer.Message, words, 1, true), `it says "{answer.Message}", not "{words}"`)
	end
	-- Next to the edge of the wall it moves over, and it stands on the ground.
	assert(shootPortal(map, bob, 1, Vector3.new(39.5, 1, -40)).Ok)
	local frame = portals(map)[1].Frame
	assert(frame.Position.X < 37.5, `it sticks out at {frame.Position}`)
	between(frame.Position.Y, 4.1, 5.3, "how high its middle is")

	map.part("Post", Vector3.new(-30, 10, -20), Vector3.new(3, 20, 3))
	refuse(Vector3.new(-30, 8, -18.5), "enough room")
	map.part("Crate", Vector3.new(0, 6, 25), Vector3.new(12, 12, 12), { Anchored = false })
	refuse(Vector3.new(0, 6, 19), "stays where it is")
	map.wall:SetAttribute("NoPortals", true)
	refuse(Vector3.new(0, 10, -40), "turned off")
	map.wall:SetAttribute("NoPortals", nil)
	refuse(Vector3.new(0, 400, -20), "Nothing is there")
	-- A window that a body doesn't fit through.
	for x = -30, 30, 2 do
		map.part("Bar", Vector3.new(x, 10, -20), Vector3.new(0.4, 20, 0.4))
	end
	refuse(Vector3.new(1, 5, -40), "in the way")
	map.needClean("portals that don't open")
end)

test(
	"from a ledge a portal opens on the ground below, over the thin lines of a road, but not past a door there",
	function()
		local map, bob = start(nil, CFrame.new(-20, 33.5, -6.6))
		map.part("Ledge", Vector3.new(-20, 30, -3), Vector3.new(8, 1, 8))
		map.part("Line", Vector3.new(-20, 0, -17), Vector3.new(0.8, 0.24, 16))
		map.arm(bob, "portalgun")
		assert(shootPortal(map, bob, 1, Vector3.new(-20, 0, -17)).Ok, "it doesn't open below the ledge")
		local frame = portals(map)[1].Frame
		between(frame.Position.Y, 0.11, 0.3, "how high it lies, over the line and not in it")
		map.watch(map.part("Door", Vector3.new(-20, 15, -11), Vector3.new(20, 28, 1), { CanCollide = false }))
		local answer = shootPortal(map, bob, 2, Vector3.new(-20, 0, -26))
		expect(answer.Ok, false, "one behind a door below the ledge")
		assert(string.find(answer.Message, "door", 1, true), answer.Message)
		map.needClean("a ledge")
	end
)

test(
	"no portal leads past a door that a script watches, nor stays when its owner goes through one",
	function()
		local map, bob = start()
		map.arm(bob, "portalgun")
		assert(shootPortal(map, bob, 1, Vector3.new(20, 0, 10)).Ok)
		-- A door that lets through whoever a script knows.
		local door = map.part("Door", Vector3.new(0, 10, -25), Vector3.new(60, 20, 1), { CanCollide = false })
		map.watch(door)
		local answer = shootPortal(map, bob, 2, Vector3.new(0, 5, -40))
		expect(answer.Ok, false, "a portal behind a door")
		assert(string.find(answer.Message, "door", 1, true), answer.Message)
		assert(portals(map)[1], "the first one is gone")
		bob.Walk(-Vector3.zAxis)
		map.live(2.2)
		bob.Walk(nil)
		assert(bob.Root().Position.Z < -28, "they aren't through the door")
		expect(portals(map)[1], nil, "the portal before the door")
		map.needClean("a door")
	end
)

test("somebody walks in and comes out with their way, and the camera turns", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
	local both = portals(map)
	assert(both[1] and both[2], "there aren't two")
	local function look()
		return bob.Client:run(function()
			return map.world.game.Workspace.CurrentCamera.CFrame.LookVector * LEVEL
		end)
	end
	bob.Walk(-Vector3.zAxis)
	local isTurned = false
	map.live(1.6, function()
		-- They hold the same key all the time, which is another way once the camera has turned.
		if not isTurned and bob.Root().Position.X > 15 then
			isTurned = true
			map.live(0.35)
			bob.Walk(look())
		end
	end)
	local place = bob.Root().Position
	between(place.X, 20, 30, "where they come out")
	assert(bob.Velocity.Z > 5, `they walk on at {bob.Velocity}`)
	assert(look().Z > 0.5, `the camera looks to {look()}`)
	bob.Walk(nil)
	map.live(1)
	map.needClean("walking through")
	local passed = 0
	for _, news in map.news(map.owner.Player, "Portals") do
		passed += if news.Passed then 1 else 0
	end
	expect(passed, 1, "how often everybody sees them go through")
end)

test("whoever falls into the floor is shot out of a wall, and lands without blame", function()
	local map, bob = start(nil, CFrame.new(-70, 3, 30))
	map.owner.Player.Character:PivotTo(CFrame.new(-60, 3, 0))
	map.live(1)
	map.arm(map.owner, "portalgun")
	-- Theirs would close when they are brought up there.
	openPair(map, map.owner, Vector3.new(-50, 0, 14), Vector3.new(-30, 16, -40))
	local floor = portals(map)[1].Frame.Position
	map.server("Characters").Teleport(bob.Player, CFrame.new(floor.X, 60, floor.Z))
	local fastest, out = 0, 0
	map.live(1.6, function()
		if bob.Root().Position.Z < floor.Z - 8 then
			fastest = math.max(fastest, bob.Velocity.Z)
			out += if fastest > 0 then 1 else 0
		end
	end)
	assert(out > 0, `they are at {bob.Root().Position}`)
	between(fastest, 100, 160, "how fast they come out of the wall")
	map.live(6)
	between(bob.Root().Position.Y, 2, 5, "where they end up")
	expect(bob.Taken(), 0, "what still moves them")
	expect(bob.Has("Portal"), false, "whether the anti-cheat still lets them")
	expect(bob.Player.Character.Humanoid.Health, 100, "their health")
	map.needClean("a long shot")
end)

test("a floor and a ceiling over each other are an endless fall that ends well", function()
	local map, bob = start(nil, CFrame.new(100, 3, 12))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(100, 0, 0), Vector3.new(100, 40, 0))
	bob.Walk(-Vector3.zAxis)
	map.live(0.7)
	bob.Walk(nil)
	map.live(6)
	local passed = 0
	for _, news in map.news(map.owner.Player, "Portals") do
		passed += if news.Passed then 1 else 0
	end
	assert(passed > 3, `they only went through {passed} times`)
	map.run(map.owner.Player, "unportalgun bob")
	map.live(3)
	between(bob.Root().Position.Y, 2, 5, "where they land when it is over")
	expect(#map.news(map.owner.Player, "Portals") > 0, true, "the news")
	map.needClean("an endless fall")
end)

test(
	"a pause of the connection right before a portal is no crime, and one that they aren't at is no excuse",
	function()
		for _, case in { { From = -34, Clean = true }, { From = 20, Clean = false } } do
			local map, bob = start(nil, CFrame.new(0, 3, case.From))
			map.arm(map.owner, "portalgun")
			map.owner.Player.Character:PivotTo(CFrame.new(-10, 3, 0))
			map.live(1)
			openPair(map, map.owner, Vector3.new(0, 5, -40), Vector3.new(35, 5, -40))
			table.remove(map.bodies)
			local place = bob.Root().Position
			-- Nothing of them arrives for a while, and then they are on the other side.
			map.live(0.5)
			-- Who was at no portal does it again and again, from where they were.
			for _ = 1, if case.Clean then 1 else 8 do
				place = Vector3.new(35, place.Y, -33)
				for _ = 1, 2 / GadgetWorld.STEP do
					place += Vector3.new(0, 0, 16) * GadgetWorld.STEP
					map.world:moveCharacter(bob.Player, place)
					map.world:step(GadgetWorld.STEP)
				end
			end
			local found = map.incidents()
			if case.Clean then
				expect(table.concat(found, "; "), "", "what the anti-cheat has against them")
			else
				assert(#found > 0, "nobody noticed somebody who was at no portal")
			end
		end
	end
)

test("walking in place through two portals never bounces, and who is held stays", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
	bob.Walk(-Vector3.zAxis)
	map.live(1.5)
	bob.Walk(nil)
	map.live(3)
	local passed = 0
	for _, news in map.news(map.owner.Player, "Portals") do
		passed += if news.Passed then 1 else 0
	end
	expect(passed, 1, "how often they went through")
	-- In jail right before one.
	bob.Player.Character:PivotTo(CFrame.new(25, 3, -33))
	map.live(0.5)
	map.run(map.owner.Player, "jail bob")
	bob.Player.Character:PivotTo(CFrame.new(25, 3, -39.5))
	map.live(1)
	assert(bob.Root().Position.X > 15, "they left their jail")
	map.world:assertNoErrors()
end)

test("rockets, bots and loose things go through as well, and keep their way", function()
	local map, bob = start(nil, CFrame.new(0, 3, -12))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
	local ball = map.part("Ball", Vector3.new(0, 4, -30), Vector3.new(2, 2, 2), { Anchored = false })
	ball.AssemblyLinearVelocity = Vector3.new(0, 0, -40)
	local after = nil
	for _ = 1, 30 do
		ball.CFrame += ball.AssemblyLinearVelocity * GadgetWorld.STEP
		map.live(GadgetWorld.STEP)
		if ball.Position.X > 15 then
			after = ball.AssemblyLinearVelocity
			break
		end
	end
	assert(after, `the ball is at {ball.Position}`)
	assert(after.Z > 30, `the ball flies on at {after}`)

	map.arm(bob, "rocketlauncher")
	bob.Player.Character:PivotTo(CFrame.new(0, 3, -12))
	map.live(1.2)
	assert(map.use(bob, "rocket", Vector3.new(0, 4.6, -40)).Ok)
	map.live(2)
	local legs, burst = 0, nil
	for _, news in map.news(map.owner.Player, "Rockets") do
		legs += if news.Leg then 1 elseif news.Rocket then #news.Rocket.Legs else 0
		burst = if news.Burst then news.Burst else burst
	end
	expect(legs, 1, "how often the rocket went through")

	map.run(map.owner.Player, "clone owner 1")
	map.live(1)
	local Copies = map.server("Services.Copies")
	local copy = Copies.GetAll()[1]
	assert(Copies.Emerge(copy, Vector3.new(0, 4, -32), 0, Vector3.new(0, 12, -34)), "the clone doesn't move")
	map.live(1.5)
	local place = Copies.PlaceOf(copy)
	assert(place.X > 15 and place.Z > -39, `the clone is at {place}`)
	map.needClean("everything that goes through")
end)

test("without a gun nobody can use them when the setting says so", function()
	local map = GadgetWorld.new({
		configure = function(config)
			config.Gadgets.PortalsForEveryone = false
		end,
	})
	local bob = map.join("Bob", BOB, CFrame.new(0, 3, -20))
	local eve = map.join("Eve", EVE, CFrame.new(5, 3, 20))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
	eve.Player.Character:PivotTo(CFrame.new(0, 3, -30))
	eve.Walk(-Vector3.zAxis)
	map.live(1.5)
	assert(eve.Root().Position.X < 10, "somebody without a gun went through")
	map.needClean("a wall for others")
end)

test("portals close with the gun, with their wall, and on request", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.arm(bob, "portalgun")
	local function open()
		openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 0, 0))
		assert(portals(map)[1] and portals(map)[2], "there aren't two")
	end
	open()
	assert(map.use(bob, "portal", Vector3.zero, { Do = "close" }).Ok)
	map.live(0.2)
	expect(next(portals(map)), nil, "what is open after closing them")
	open()
	map.wall.Parent = nil
	map.live(1)
	expect(portals(map)[1], nil, "the portal on a wall that is gone")
	map.run(map.owner.Player, "unportalgun bob")
	map.live(0.3)
	expect(next(portals(map)), nil, "what is open without the gun")
	map.needClean("closing")
end)

------------------------------------------------------------------------------------------------ all of them

local TOOLS = { portalgun = "portal", grapple = "hook", hoverboard = false }

test("only those who may can give them, and nobody to somebody above them", function()
	local map, bob = start()
	map.place:join("Adam", { UserId = ADMIN })
	local admin = map.world.game.Players:FindFirstChild("Adam")
	map.live(0.5)
	for _, command in { "portalgun", "grapple", "hoverboard", "jetpack" } do
		for _, line in { `{command} me`, `un{command} me` } do
			expect(map.try(bob.Player, line), false, `{line} by a player`)
		end
		expect(map.try(admin, `{command} owner`), false, `{command} for somebody above`)
		map.run(admin, `{command} bob`)
		map.run(admin, `{command} bob`)
		map.live(0.3)
		map.run(admin, `un{command} bob`)
		map.live(0.3)
		expect(map.try(admin, `un{command} bob`), false, `taking the {command} twice`)
	end
	expect(#bob.Player.Backpack:GetChildren(), 0, "what is left in the backpack")
	map.needClean("giving and taking")
end)

test(
	"without the tool a request doesn't exist, forged ones do nothing, and nobody shoots too often",
	function()
		local map, bob = start()
		local request = Harness.remotes(map.world).Request
		local function send(kind, payload)
			return map.world:invokeRemote(bob.Player, request, kind, payload)
		end
		local nan, inf = 0 / 0, math.huge
		for command, kind in TOOLS do
			if not kind then
				continue
			end
			for _, payload in
				{ false, { Do = "shoot", Which = 1, Origin = Vector3.zero, Direction = Vector3.xAxis } }
			do
				expect(send(kind, payload).Message, "Not available.", `{kind} without the tool`)
			end
			map.arm(bob, command)
			local here = bob.Root().Position
			for index, payload in
				{
					false,
					"text",
					{},
					{ Origin = here },
					{ Origin = here, Direction = Vector3.zero },
					{ Origin = here, Direction = Vector3.new(nan, 0, 0) },
					{ Origin = here, Direction = Vector3.new(inf, 0, 0) },
					{ Origin = Vector3.new(nan, nan, nan), Direction = -Vector3.zAxis },
					{ Origin = Vector3.new(0, 1e30, 0), Direction = -Vector3.zAxis },
					{ Origin = here, Direction = -Vector3.zAxis, Which = 3 },
					{ Origin = here, Direction = -Vector3.zAxis, Which = nan },
					{ Origin = here, Direction = -Vector3.zAxis, Which = "1" },
					{ Origin = here, Direction = -Vector3.zAxis, Do = "everything" },
				}
			do
				if type(payload) == "table" then
					payload.Do = payload.Do or "shoot"
					if kind == "hook" and payload.Which then
						continue
					end
					payload.Which = payload.Which or 1
				end
				expect(send(kind, payload).Ok, false, `forged {kind} {index}`)
				map.live(0.6)
			end
			-- Many at once.
			local done = 0
			for _ = 1, 10 do
				done += if map.use(bob, kind, Vector3.new(0, 10, -40), { Do = "shoot", Which = 1 }).Ok
					then 1
					else 0
			end
			expect(done, 1, `how many of ten {kind} at once are done`)
			map.live(1)
			map.run(map.owner.Player, `un{command} bob`)
			map.live(0.3)
		end
		map.needClean("forged requests")
	end
)

test("whoever leaves while they use one leaves nothing behind", function()
	for _, command in { "portalgun", "grapple", "hoverboard", "jetpack" } do
		local map, bob = start(nil, CFrame.new(0, 3, -20))
		if command == "jetpack" then
			map.run(map.owner.Player, "jetpack bob")
		else
			map.arm(bob, command)
		end
		if command == "portalgun" then
			openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
		elseif command == "grapple" then
			assert(map.use(bob, "hook", Vector3.new(0, 30, -40), { Do = "shoot" }).Ok)
		end
		map.live(0.5)
		table.remove(map.bodies)
		map.world:removePlayer(bob.Player)
		-- Devices wait a while for somebody else who gets one.
		map.live(32)
		if command == "portalgun" then
			expect(next(portals(map)), nil, "portals of somebody who left")
		elseif command == "grapple" then
			local news = map.news(map.owner.Player, "Ropes")
			assert(news[#news].Over, "their rope is still there")
		end
		local left = map.owner.Client:run(function()
			local found = {}
			for _, one in map.world.game.Workspace:GetChildren() do
				for _, name in { "KeystonePortals", "KeystoneRopes", "KeystoneBoards", "KeystoneJets" } do
					if one.Name == Harness.nameOf(map.world, name) then
						table.insert(found, name)
					end
				end
			end
			return found
		end)
		expect(#left, 0, `what others still have of {command} ({table.concat(left, ", ")})`)
		map.world:assertNoErrors()
	end
end)

--- How often something went through a portal.
local function countPasses(map)
	local count = 0
	for _, news in map.news(map.owner.Player, "Portals") do
		count += if news.Passed then 1 else 0
	end
	return count
end

test("whoever comes out of a floor lands beside it, and a loose thing doesn't bounce for ever", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(15, 0, -10), Vector3.new(-15, 0, -10))
	for _, off in { Vector3.zero, Vector3.new(0, 0, 3.5), Vector3.new(-1, 0, 2) } do
		local before = countPasses(map)
		map.server("Characters").Teleport(bob.Player, CFrame.new(Vector3.new(15, 12, -10) + off))
		map.live(4)
		local passed = countPasses(map) - before
		assert(passed >= 1 and passed <= 3, `they went through {passed} times from {off}`)
	end
	map.needClean("floors")

	local crate = map.part("Crate", Vector3.new(15, 6, -10), Vector3.new(2, 2, 2), { Anchored = false })
	local before = countPasses(map)
	for _ = 1, 20 / GadgetWorld.STEP do
		local velocity = crate.AssemblyLinearVelocity - Vector3.new(0, 196 * GadgetWorld.STEP, 0)
		local place = crate.Position + velocity * GadgetWorld.STEP
		if place.Y < 1 then
			place, velocity = Vector3.new(place.X, 1, place.Z), Vector3.zero
		end
		crate.CFrame, crate.AssemblyLinearVelocity = CFrame.new(place), velocity
		map.live(GadgetWorld.STEP)
	end
	local passed = countPasses(map) - before
	assert(passed >= 1 and passed <= 4, `the crate went through {passed} times`)
end)

test("nobody comes out inside of something, nor who is too large for the other side", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(25, 5, -40))
	local block = map.part("Block", Vector3.new(25, 5, -36), Vector3.new(10, 10, 7.8))
	map.live(1)
	bob.Walk(-Vector3.zAxis)
	map.live(1.5)
	assert(math.abs(bob.Root().Position.X) < 3, `they are inside of the block, at {bob.Root().Position}`)
	block:Destroy()
	map.live(1)
	assert(bob.Root().Position.X > 20, "they can't go through once it is gone")
	bob.Walk(nil)

	map.server("Characters").Teleport(bob.Player, CFrame.new(0, 3, -20))
	bob.Player.Character:ScaleTo(3)
	map.live(1)
	bob.Walk(-Vector3.zAxis)
	map.live(2)
	bob.Walk(nil)
	assert(math.abs(bob.Root().Position.X) < 3, `a giant is in the wall, at {bob.Root().Position}`)
	map.needClean("a blocked portal")
end)

test("whoever is thrown off the map by a portal is put back to where they stood", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.floor.Size = Vector3.new(300, 2, 300)
	map.part("EdgeWall", Vector3.new(100, 20, 120), Vector3.new(60, 40, 2))
	map.owner.Player.Character:PivotTo(CFrame.new(60, 3, 145))
	bob.Player.Character:PivotTo(CFrame.new(100, 3, 140))
	map.live(1)
	map.arm(map.owner, "portalgun")
	openPair(map, map.owner, Vector3.new(60, 0, 135), Vector3.new(100, 20, 121))
	map.server("Characters").Teleport(bob.Player, CFrame.new(60, 90, 135))
	local furthest = 0
	map.live(6, function()
		furthest = math.max(furthest, bob.Root().Position.Z)
	end)
	assert(furthest > 155, `the portal only got them to {furthest}`)
	local place = bob.Root().Position
	assert(bob.Health() == 100 and place.Y > 2 and place.Z < 150, `they are at {place}`)
	expect(bob.Has("Portal"), false, "whether the portal still counts")
	map.needClean("off the map")
end)

test("portals are no place for a speed cheat", function()
	for _, other in { Vector3.new(25, 5, -40), Vector3.new(25, 0, 0) } do
		local map, bob = start(nil, CFrame.new(0, 3, -36))
		map.owner.Player.Character:PivotTo(CFrame.new(0, 3, 0))
		map.live(1)
		map.arm(map.owner, "portalgun")
		openPair(map, map.owner, Vector3.new(0, 5, -40), other)
		table.remove(map.bodies)
		local place, way = bob.Root().Position, 1
		for _ = 1, 8 / GadgetWorld.STEP do
			way = if place.X > 12 then -1 elseif place.X < -12 then 1 else way
			place = Vector3.new(place.X + 70 * way * GadgetWorld.STEP, 3, -36)
			map.world:moveCharacter(bob.Player, place)
			map.world:step(GadgetWorld.STEP)
			expect(bob.Has("Portal"), false, "whether they may go faster")
		end
		assert(#map.incidents() > 0, "nobody noticed them")
	end
end)

test("a bot that is put next to a portal goes through as fast as it was, and lands in front of it", function()
	local map, bob = start(nil, CFrame.new(0, 3, -10))
	map.arm(bob, "portalgun")
	openPair(map, bob, Vector3.new(0, 5, -40), Vector3.new(35, 5, -40))
	map.run(map.owner.Player, "bot me 2 stay")
	map.live(1)
	local Copies = map.server("Services.Copies")
	for _, copy in Copies.GetAll() do
		assert(copy.Parts == nil, "it isn't a light one")
		assert(Copies.Emerge(copy, Vector3.new(0, 4, -32), 0, Vector3.new(0, 12, -34)))
	end
	map.live(3)
	for _, copy in Copies.GetAll() do
		local place = Copies.PlaceOf(copy)
		assert(place.X > 30 and place.Z < -5, `it is at {place}`)
	end
	map.needClean("bots")
end)

test("a hoverboard keeps the speed that a portal gives it for a moment", function()
	local map, bob = start(nil, CFrame.new(-70, 3, 30))
	map.owner.Player.Character:PivotTo(CFrame.new(-60, 3, 0))
	map.live(1)
	map.arm(map.owner, "portalgun")
	openPair(map, map.owner, Vector3.new(-50, 0, 14), Vector3.new(-30, 16, -40))
	map.arm(bob, "hoverboard")
	map.server("Characters").Teleport(bob.Player, CFrame.new(-50, 80, 14))
	local fast, last = 0, 0
	map.live(4, function()
		if bob.Root().Position.X > -35 then
			last = (bob.Velocity * Vector3.new(1, 0, 1)).Magnitude
			fast += if last > 80 then GadgetWorld.STEP else 0
		end
	end)
	between(fast, 0.4, 1.5, "how long it is fast")
	assert(last < 53, `it still goes {last}`)
	map.needClean("a board out of a portal")
end)

test("two portals on one floor don't lie over each other", function()
	local map, bob = start(nil, CFrame.new(20, 3, 45))
	map.arm(bob, "portalgun")
	-- One behind the other, along their long side.
	openPair(map, bob, Vector3.new(20, 0, 20), Vector3.new(20, 0, 13.5))
	local at = {}
	for _, news in map.news(map.owner.Player, "Portals") do
		if news.Portal then
			at[news.Portal.Which] = news.Portal.Frame.Position
		end
	end
	local apart = (at[1] - at[2]).Magnitude
	-- As long as one is.
	assert(apart >= 8.4 or math.abs(at[1].X - at[2].X) > 3, `they are {apart} studs apart: {at[1]}, {at[2]}`)
end)

test("a jetpack takes over from a rope that let go", function()
	local map, bob = start(nil, CFrame.new(84, 3, 0))
	map.run(map.owner.Player, "jetpack bob")
	map.arm(bob, "grapple")
	map.aim(bob, Vector3.new(100, 40, 0))
	map.trigger(bob, true)
	map.live(0.1)
	map.trigger(bob, false)
	map.live(0.5)
	bob.Client:pressKey(Enum.KeyCode.E)
	map.live(0.7)
	bob.Client:releaseKey(Enum.KeyCode.E)
	map.jump(bob, true)
	map.live(0.1)
	map.jump(bob, false)
	map.live(0.3)
	assert(bob.Velocity.Y < 0, "they don't fall yet")
	map.jump(bob, true)
	map.live(1.6)
	assert(bob.Velocity.Y > 25, `they go up at {bob.Velocity.Y}`)
	map.jump(bob, false)
	map.live(6)
	expect(bob.Taken(), 0, "what moves them after they landed")
	expect(bob.Has("Swing"), false, "whether the rope still counts")
	map.needClean("a jetpack after a rope")
end)

test("on a phone everything can be reached by touch, and buttons are large enough", function()
	local map = GadgetWorld.new({ platform = "touch", viewport = Types.Vector2.new(844, 390) })
	local bob = map.join("Bob", BOB, CFrame.new(84, 3, 0))
	local function buttons()
		local found = {}
		for _, one in bob.Client:gui():GetDescendants() do
			if one:IsA("GuiButton") and one:FindFirstAncestor(Harness.nameOf(map.world, "KeystoneRide")) then
				if one.Visible and one.AbsoluteSize.X > 0 then
					assert(
						one.AbsoluteSize.X >= 44 and one.AbsoluteSize.Y >= 44,
						`{one.Name} is only {one.AbsoluteSize} large`
					)
					assert(
						one.AbsolutePosition.X >= 0
							and one.AbsolutePosition.X + one.AbsoluteSize.X <= 844
							and one.AbsolutePosition.Y + one.AbsoluteSize.Y <= 390,
						`{one.Name} is off the screen`
					)
					found[one.Name] = one
				end
			end
		end
		return found
	end
	local function names(found)
		local list = {}
		for name in found do
			table.insert(list, name)
		end
		table.sort(list)
		return table.concat(list, ", ")
	end
	map.arm(bob, "grapple")
	map.aim(bob, Vector3.new(100, 40, 0))
	bob.Client:click(bob.Client.side.viewport / 2)
	map.trigger(bob, true)
	map.live(0.1)
	map.trigger(bob, false)
	map.live(1)
	expect(names(buttons()), "Let out, Reel in", "the buttons on a rope")
	map.run(map.owner.Player, "ungrapple bob")
	map.arm(bob, "portalgun")
	map.live(0.6)
	expect(names(buttons()), "Close, Switch", "the buttons of a portal gun")
	map.run(map.owner.Player, "unportalgun bob")
	map.arm(bob, "hoverboard")
	map.live(0.6)
	expect(names(buttons()), "", "the buttons of a board, which only needs the one to jump")
	map.needClean("touch")
end)

test(
	"the bar of a gadget leaves the character in sight on a phone, and makes room for the air that is left",
	function()
		local map = GadgetWorld.new({ platform = "touch", viewport = Types.Vector2.new(844, 390) })
		local bob = map.join("Bob", BOB, CFrame.new(84, 3, 0))
		map.run(map.owner.Player, "jetpack bob")
		map.live(0.6)
		local gui = bob.Client:gui():FindFirstChild(Harness.nameOf(map.world, "KeystoneRide"))
		assert(gui, "it has no bar")
		local bar = gui:FindFirstChild(Harness.nameOf(map.world, "Bar"), true)
			or gui:FindFirstChild("Bar", true)
		-- Of the whole screen, with the bar of Roblox at its upper edge.
		local function topOf()
			return bar.AbsolutePosition.Y + 390 - gui.AbsoluteSize.Y
		end
		local top = topOf()
		assert(bar.AbsoluteSize.Y <= 44, `without buttons it is {bar.AbsoluteSize.Y} high`)
		assert(top > 390 / 2 + 60, `it begins at {top}, over the character`)
		local signs = bob.Client:require(map.world.game.ReplicatedStorage.Keystone.Client.Effects.Surge.Signs)
		signs:set(1)
		map.live(0.1)
		assert(topOf() + bar.AbsoluteSize.Y <= 390 - 134, "it lies over the sign")
		signs:set(0)
		map.needClean("the bar")
	end
)

test("nobody plays a game with one", function()
	local map, bob = start(nil, CFrame.new(0, 3, -20))
	map.join("Eve", EVE, CFrame.new(10, 3, -20))
	for command, words in
		{
			jetpack = "wear a jetpack",
			grapple = "have a grapple hook",
			hoverboard = "have a hoverboard",
			portalgun = "have a portal gun",
		}
	do
		map.run(map.owner.Player, `{command} bob`)
		map.run(map.owner.Player, "tag")
		local isDone, message = map.try(bob.Player, "joingame")
		expect(isDone, false, `whether they join with a {command}`)
		assert(string.find(message, words, 1, true), message)
		map.run(map.owner.Player, "stopgame")
		map.run(map.owner.Player, `un{command} bob`)
		map.live(1)
	end
end)

Harness.finish()
