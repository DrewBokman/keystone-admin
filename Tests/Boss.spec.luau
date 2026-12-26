--[[
	;boss: Features/Boss/Server/Boss with its people, its blows and its end, the numbers of
	Features/Boss/Shared/BossTimeline, and what devices show of it. The harness has no physics and draws nothing. What
	it looks, sounds and feels like has to be seen in Studio.
]]

local BossWorld = require("./BossWorld")
local Harness = require("./Harness")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test
local expect, put, refuse, succeed, told, health =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told, ShowWorld.health
local start, arrive, fighter, waitFor =
	BossWorld.start, BossWorld.arrive, BossWorld.fighter, BossWorld.waitFor

--- Puts everybody far away from it but still in the fight.
local function spread(people)
	for index, name in { "owner", "admin", "other", "mod", "bob" } do
		if people[name] then
			put(people[name], index * 12 - 30, 120)
		end
	end
end

--- Shoots at a place until something is so, as fast as the server lets somebody. Returns how many shots counted.
local function shootUntil(world, player, getPlace, seconds, isSo)
	local counted = 0
	for _ = 1, seconds / 0.24 do
		local answer = BossWorld.ask(world, player, "shoot", BossWorld.aimAt(player, getPlace()))
		counted += if answer.Ok and answer.Kind then 1 else 0
		world:run(0.24)
		if isSo() then
			break
		end
	end
	return counted
end

--- Takes health of the giant as many good shots would, without waiting for them.
local function wound(world, share)
	local fight = BossWorld.fight(world)
	local hurt = fight.Health - share
	fight.Health = math.max(hurt, 0.0001)
end

------------------------------------------------------------------------------------- starting one

test("the command starts one, says how tall it is, and refuses a second one", function()
	local world, people = start()
	succeed(world, people.owner, "boss bob 3", "34 studs tall, against 5 players")
	refuse(world, people.admin, "boss mod", "There is a boss already")
	refuse(world, people.owner, "zombies", "There is a boss fight")
	local fight = BossWorld.fight(world)
	expect(fight.Params.Title, "Giant Bob", "its title")
	expect(#told(world, people.mod, "Boss"), 1, "how often Mod is told")
	succeed(world, people.owner, "stopboss", "leaves")
	refuse(world, people.owner, "stopboss", "There is no boss")
	world:run(11)
	expect(world.game.Workspace:FindFirstChild("KeystoneGiant", true), nil, "its body afterwards")
	succeed(world, people.owner, "boss bob")
	world:assertNoErrors()
end)

test("there is none next to a game, and none without room", function()
	local world, people = start({
		build = function(world)
			-- A wood in which nothing of that size can stand.
			for x = -28, 28 do
				for z = -28, 28 do
					if math.abs(x) > 1 or math.abs(z) > 1 then
						ShowWorld.create(world, "Part", {
							Name = "Tree",
							Anchored = true,
							Size = Vector3.new(3, 60, 3),
							Position = Vector3.new(x * 9, 30, z * 9),
							Parent = world.game.Workspace,
						})
					end
				end
			end
		end,
	})
	refuse(world, people.owner, "boss bob", "There is no room for a giant here")
	world:assertNoErrors()
end)

test("whoever starts it is in it with everybody below them, and others are only asked", function()
	local world, people = start()
	BossWorld.begin(world, people, "x" and "boss bob")
	world:run(0.5)
	local fight = BossWorld.fight(world)
	for _, name in { "owner", "admin", "other", "mod", "bob" } do
		expect(fighter(fight, people[name]).IsIn, true, `whether {name} is in it`)
	end
	succeed(world, people.owner, "stopboss")
	world:run(11)

	succeed(world, people.admin, "boss mod")
	world:run(0.5)
	fight = BossWorld.fight(world)
	expect(
		fighter(fight, people.owner).State,
		"away",
		"the state of the owner, whom an admin can't take along"
	)
	expect(fighter(fight, people.other).State, "away", "the state of another admin")
	expect(fighter(fight, people.bob).State, "up", "the state of Bob")
	local answer = BossWorld.ask(world, people.owner, "boss", { Do = "join" })
	assert(answer.Ok, answer.Message)
	world:run(0.2)
	expect(fighter(fight, people.owner).State, "up", "the state of the owner after joining")
	assert(BossWorld.ask(world, people.bob, "boss", { Do = "leave" }).Ok, "Bob can't sit it out")
	world:run(0.7)
	expect(fighter(fight, people.bob).State, "away", "the state of Bob after leaving")
	expect(people.bob.Character:FindFirstChildOfClass("Tool"), nil, "what Bob holds after leaving")
	for _, payload in { false, {}, { Do = 1 }, { Do = "win" }, "join" } do
		expect(BossWorld.ask(world, people.bob, "boss", payload).Ok, false, "whether nonsense works")
	end
	world:assertNoErrors()
end)

test("only those who were named are in it, and nobody else can join", function()
	local world, people = start()
	succeed(world, people.owner, "boss bob 2 mod")
	world:run(0.7)
	local fight = BossWorld.fight(world)
	expect(fighter(fight, people.mod).State, "up", "the state of Mod")
	expect(fighter(fight, people.bob), nil, "Bob as a fighter")
	expect(BossWorld.ask(world, people.bob, "boss", { Do = "join" }).Ok, false, "whether Bob can join")
	expect(#told(world, people.bob, "Boss"), 1, "how often Bob is shown it")
	local late = world:addPlayer({ Name = "Late", UserId = 90 })
	world:run(1)
	expect(fighter(fight, late), nil, "somebody who comes later, as a fighter")
	world:assertNoErrors()
end)

test("nobody can make a giant of somebody who ranks above them, or gives away who is invisible", function()
	local world, people = start()
	refuse(world, people.admin, "boss owner", "")
	succeed(world, people.owner, "invisible mod")
	refuse(world, people.owner, "boss mod", "visible")
	succeed(world, people.owner, "boss bob")
	world:run(1)
	local fight = BossWorld.fight(world)
	expect(fighter(fight, people.mod).State, "away", "the state of somebody invisible")
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player ~= "Mod" and entry.arguments[1] ~= "listing" then
			local function look(value)
				if type(value) == "table" and getmetatable(value) == nil then
					expect(value.UserId ~= 20 or value.State == nil, true, "that somebody is told about Mod")
					for _, inner in value do
						look(inner)
					end
				end
			end
			if type(entry.arguments[2]) == "table" and entry.arguments[2].Name == "Boss" then
				look(entry.arguments[2])
			end
		end
	end
	world:assertNoErrors()
end)

test("a user who isn't here can be the giant as well", function()
	local world, people = start()
	local gone = world:addPlayer({ Name = "Gone", UserId = 77 })
	world:run(0.5)
	world:removePlayer(gone)
	world:run(0.5)
	succeed(world, people.owner, "boss @Gone", "A giant Gone")
	world:run(2)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- what it does to people

test("every attack is announced long enough to get away from it", function()
	local world = start()
	local Timeline = BossWorld.shared(world, "BossTimeline")
	local Mind = BossWorld.server(world, "Boss.Mind")
	local seen = {}
	for difficulty = 1, 5 do
		for phase = 1, 3 do
			local mind = Mind.New(difficulty * 10 + phase)
			for round = 1, 160 do
				local place = Vector3.new(0, 0, -(round % 8) * 14 - 12)
				local view = {
					Place = Vector3.zero,
					Yaw = 0,
					Size = 1,
					Leg = 13,
					Home = Vector3.zero,
					Reach = 150,
					Targets = { { Place = place + Vector3.new(0, 3, 0), Feet = place } },
					Difficulty = difficulty,
					Phase = phase,
					Walk = 16,
					CanJump = true,
					Calls = 3,
					Now = round * 20,
				}
				local act = mind:Next(view)
				seen[act.Kind] = (seen[act.Kind] or 0) + 1
				for _, mark in Timeline.Marks(act, 1) do
					-- Blows that run on follow a mark that was there from the start, and a ring can be jumped over.
					local warned = mark.Hits - mark.Shown
					assert(
						warned >= 0.85,
						`{act.Kind} warns for {warned} seconds with difficulty {difficulty} in phase {phase}`
					)
				end
				if act.Kind == "beam" then
					assert(Timeline.HitAt(act) > 1, "the beam comes too soon")
				end
			end
		end
	end
	for _, kind in { "stomp", "sweep", "slam", "throw", "charge", "beam", "leap", "call" } do
		assert((seen[kind] or 0) > 10, `it hardly ever does {kind}`)
	end
end)

--- The most seconds that somebody can stand there and do nothing, and still walk away from all that an act does.
local function longestWait(Timeline, act, size, place, speed)
	local marks = Timeline.Marks(act, size)
	local function isSafe(wait, way)
		for _, mark in marks do
			-- A ring is jumped over.
			local at = if mark.Shape == "wave" then math.huge else math.max(mark.Hits - 0.05, 0)
			while at <= mark.Until + 0.1 do
				local spot = place + way * math.max(at - wait - mark.Shown, 0)
				if Timeline.IsHit(mark, spot, at - 0.05, at) then
					return false
				end
				at += 0.05
			end
		end
		return true
	end
	for wait = 12, 0, -1 do
		for side = 1, 16 do
			local angle = side / 8 * math.pi
			if isSafe(wait / 10, Vector3.new(math.cos(angle), 0, math.sin(angle)) * speed) then
				return wait / 10
			end
		end
	end
	return -1
end

test("whoever walks gets away from everything in time, also where people are slow", function()
	local world = start()
	local Timeline = BossWorld.shared(world, "BossTimeline")
	local Mind = BossWorld.server(world, "Boss.Mind")
	local size = 34 / 30
	for _, speed in { 16, 9 } do
		for _, difficulty in { 1, 3, 5 } do
			for _, phase in { 1, 3 } do
				local mind = Mind.New(difficulty * 10 + phase)
				for round = 1, 90 do
					local place = Vector3.new(0, 0, -12 - (round * 7) % 60)
					local act = mind:Next({
						Place = Vector3.zero,
						Yaw = 0,
						Size = size,
						Leg = 14,
						Home = Vector3.zero,
						Reach = 150,
						Targets = { { Place = place, Feet = place } },
						Difficulty = difficulty,
						Phase = phase,
						Walk = speed,
						CanJump = true,
						Calls = 0,
						Now = round * 20,
					})
					local wait = longestWait(Timeline, act, size, place, speed)
					local least = if difficulty <= 3 and phase < 3 then 0.6 else 0.4
					assert(
						wait >= least,
						`{act.Kind} at {-place.Z} studs leaves {wait} s, difficulty {difficulty}, phase {phase}, speed {speed}`
					)
				end
			end
		end
	end
end)

test("a stomp costs health of the fight only, pushes, and spares who is outside or protected", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	spread(people)
	local Timeline = BossWorld.shared(world, "BossTimeline")
	order("stomp", { Side = 1 })
	assert(waitFor(world, 3, function()
		return fight.Act.Kind == "stomp"
	end))
	local disc = Timeline.Marks(fight.Act, fight.Body.Size)[1]
	put(people.bob, disc.Place.X + 2, disc.Place.Z)
	put(people.mod, disc.Place.X - 3, disc.Place.Z)
	succeed(world, people.owner, "god mod")
	put(people.admin, disc.Place.X + disc.Radius + 3, disc.Place.Z)
	world:run(Timeline.HitAt(fight.Act) - 0.2)
	expect(fighter(fight, people.bob).Health, 100, "Bob's health before it hits")
	world:run(0.45)
	assert(fighter(fight, people.bob).Health < 80, "the stomp did nothing to Bob")
	expect(health(people.bob), 100, "the health of Bob's character")
	expect(fighter(fight, people.mod).Health, 100, "the health of somebody in god mode")
	assert(ShowWorld.push(people.bob), "Bob isn't pushed")
	-- One foot, one hit.
	local left = fighter(fight, people.bob).Health
	world:run(0.5)
	expect(fighter(fight, people.bob).Health, left, "Bob's health after the same stomp")
	world:assertNoErrors()
end)

test("the ring of a stomp hits who stands and passes below who jumps", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	spread(people)
	local Timeline = BossWorld.shared(world, "BossTimeline")
	order("stomp", { Side = 1 })
	assert(waitFor(world, 3, function()
		return fight.Act.Kind == "stomp"
	end))
	local ring = Timeline.Marks(fight.Act, fight.Body.Size)[2]
	expect(ring.Shape, "wave", "the second mark")
	put(people.bob, ring.Place.X, ring.Place.Z + 50)
	put(people.mod, ring.Place.X + 50, ring.Place.Z)
	-- It is there after about a second and a half more.
	local passes = ring.Hits + (50 - (ring.Radius - (ring.Until - ring.Hits) * ring.Speed)) / ring.Speed
	world:run(fight.Act.At + passes - BossWorld.now(world) - 0.15)
	put(people.mod, ring.Place.X + 50, ring.Place.Z, 4.5)
	world:run(0.5)
	put(people.mod, ring.Place.X + 50, ring.Place.Z)
	world:run(0.3)
	assert(fighter(fight, people.bob).Health < 100, "the ring did nothing to who stood there")
	expect(fighter(fight, people.mod).Health, 100, "the health of who jumped")
	world:assertNoErrors()
end)

test("an arm hits in front of it and not behind, and later on the other side", function()
	local world = start()
	local Timeline = BossWorld.shared(world, "BossTimeline")
	local act =
		{ Id = 1, Kind = "sweep", At = 0, Place = Vector3.zero, From = 0, Yaw = 0, Pace = 1, Side = 1 }
	local mark = Timeline.Marks(act, 1)[1]
	local function hitAt(place)
		for step = 1, 400 do
			if Timeline.IsHit(mark, place, (step - 1) / 50, step / 50) then
				return step / 50
			end
		end
		return nil
	end
	expect(hitAt(Vector3.new(0, 0, 20)), nil, "when it hits who is behind it")
	expect(hitAt(Vector3.new(0, 0, -40)), nil, "when it hits who is far away")
	local right, front, left =
		hitAt(Vector3.new(20, 0, 0)), hitAt(Vector3.new(0, 0, -20)), hitAt(Vector3.new(-20, 0, 0))
	assert(right and front and left, "it misses somebody in front of it")
	assert(right < front and front < left, "it doesn't come from the right")
	act.Side = -1
	mark = Timeline.Marks(act, 1)[1]
	assert(
		hitAt(Vector3.new(-20, 0, 0)) < hitAt(Vector3.new(20, 0, 0)),
		"the left arm doesn't come from the left"
	)
end)

test(
	"a charge runs over who stays in its lane, rocks land where they are shown, and the beam burns",
	function()
		local world, people = start()
		local fight, order = arrive(world, people)
		spread(people)
		local Timeline = BossWorld.shared(world, "BossTimeline")
		local place = fight.Body.Stand.Position
		put(people.bob, place.X + 40, place.Z)
		put(people.mod, place.X + 40, place.Z + 20)
		local goal = Vector3.new(place.X + 70, place.Y, place.Z)
		order("charge", { Spots = { place, goal }, Speed = 50, Step = 20, Yaw = -math.pi / 2 })
		assert(waitFor(world, 4, function()
			return fight.Act.Kind == "charge"
		end))
		world:run(Timeline.Length(fight.Act) - 0.3)
		assert(fighter(fight, people.bob).Health < 70, "the charge did nothing to Bob")
		expect(fighter(fight, people.mod).Health, 100, "the health of who stood beside the lane")
		assert((fight.Body.Stand.Position - goal).Magnitude < 1, "it isn't where it ran to")

		local spot = goal + Vector3.new(60, 0, 40)
		put(people.admin, spot.X, spot.Z)
		order("throw", { Spots = { spot, spot + Vector3.new(30, 0, 0) } })
		assert(waitFor(world, 4, function()
			return fight.Act.Kind == "throw"
		end))
		world:run(Timeline.RockLands(fight.Act, 1) + 0.4)
		assert(fighter(fight, people.admin).Health < 85, "the rock did nothing")

		order("beam")
		spread(people)
		put(people.other, goal.X, goal.Z - 40)
		assert(waitFor(world, 4, function()
			return fight.Act.Kind == "beam"
		end))
		world:run(Timeline.HitAt(fight.Act) - 0.2)
		expect(fighter(fight, people.other).Health, 100, "health before the beam burns")
		-- It is slower than somebody who walks, but whoever stays gets it.
		assert(
			waitFor(world, 5.5, function()
				return fighter(fight, people.other).Health < 100
			end),
			"the beam never got to somebody who stood still"
		)
		expect(health(people.other), 100, "the health of their character")
		world:assertNoErrors()
	end
)

test("small ones come out of the ground, cost health by touching, and fall to a few shots", function()
	local world, people = start()
	local fight, order = arrive(world, people, "boss bob 3")
	spread(people)
	order("call")
	assert(
		waitFor(world, 4, function()
			return fight.Minions:Count() > 0
		end),
		"nobody came"
	)
	world:run(1.5)
	expect(fight.Minions:Count(), 6, "how many came")
	assert(
		waitFor(world, 25, function()
			for _, one in fight.All do
				if one.Health < 100 then
					return true
				end
			end
			return false
		end),
		"none of them ever got to anybody"
	)
	local Copies = BossWorld.server(world, "Services.Copies")
	local before = fight.Minions:Count()
	shootUntil(
		world,
		people.owner,
		function()
			local root = people.owner.Character.HumanoidRootPart.Position
			local best, least = Vector3.new(0, 3, 0), math.huge
			for _, copy in Copies.GetAll() do
				local away = (Copies.PlaceOf(copy) - root).Magnitude
				if fight.Minions:Has(copy) and away < least then
					best, least = Copies.PlaceOf(copy), away
				end
			end
			return best
		end,
		8,
		function()
			return fight.Minions:Count() < before
		end
	)
	assert(fight.Minions:Count() < before, "shots did nothing to them")
	succeed(world, people.owner, "stopboss")
	world:run(5)
	expect(fight.Minions:Count(), 0, "how many are left after the end")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- what people do to it

test("shots of the blaster take health, no faster than it fires, and not through a wall", function()
	local world, people = start()
	local fight = arrive(world, people)
	expect(fight.Health, 1, "its health at first")
	assert(
		people.owner.Character:FindFirstChildOfClass("Tool"),
		"nobody put the blaster into the owner's hand"
	)
	local chest = function()
		return (fight.Body.Stand * fight.Body.Places.LowerTorso).Position
	end
	local counted = shootUntil(world, people.owner, chest, 3, function()
		return false
	end)
	assert(counted >= 11, `only {counted} shots counted`)
	assert(fight.Health < 0.99, "it lost nothing")

	-- A device that asks as fast as it can doesn't do more than others, nor one that always aims at the weak spot.
	local before, most, since = fight.Health, fight.Most, BossWorld.now(world)
	for _ = 1, 300 do
		BossWorld.ask(world, people.owner, "shoot", BossWorld.aimAt(people.owner, chest()))
		world:run(0.02)
	end
	local perSecond = (before - fight.Health) * most / (BossWorld.now(world) - since)
	assert(perSecond < 90, `somebody did {perSecond} damage per second`)

	before = fight.Health
	ShowWorld.create(world, "Part", {
		Name = "Wall",
		Anchored = true,
		Size = Vector3.new(80, 80, 2),
		Position = Vector3.new(0, 40, -8),
		Parent = world.game.Workspace,
	})
	world:run(1)
	expect(
		shootUntil(world, people.owner, chest, 2, function()
			return false
		end),
		0,
		"shots that count through a wall"
	)
	expect(fight.Health, before, "its health behind a wall")
	-- And not from a camera that is behind it either.
	local answer = BossWorld.ask(world, people.owner, "shoot", {
		Origin = Vector3.new(0, 8, -30),
		Direction = Vector3.new(0, 0, -1),
	})
	assert(not answer.Ok or not answer.Kind, "a camera behind the wall hits it")
	world:assertNoErrors()
end)

test("nonsense from a device hits nothing, nor does somebody who isn't in it", function()
	local world, people = start()
	succeed(world, people.owner, "boss bob 3 owner,mod")
	world:run(9)
	local fight = BossWorld.fight(world)
	local before = fight.Health
	local aim = BossWorld.aimAt(people.bob, fight.Body.Stand.Position + Vector3.new(0, 18, 0))
	expect(BossWorld.ask(world, people.bob, "shoot", aim).Ok, false, "whether Bob can shoot, who isn't in it")
	local nan = 0 / 0
	for index, payload in
		{
			"x",
			{},
			{ Origin = Vector3.new(nan, 0, 0), Direction = Vector3.new(0, 0, -1) },
			{ Origin = Vector3.zero, Direction = Vector3.new(nan, 0, 0) },
			{ Origin = Vector3.zero, Direction = Vector3.zero },
			{ Origin = Vector3.new(math.huge, 0, 0), Direction = Vector3.new(0, 0, -1) },
			{ Origin = Vector3.new(100, 3, 0), Direction = Vector3.new(-0.8, 0, -0.6) },
			{ Origin = 5, Direction = true },
		}
	do
		local answer = BossWorld.ask(world, people.owner, "shoot", payload)
		assert(not answer.Ok or not answer.Kind, `nonsense {index} hit something`)
		world:run(0.3)
	end
	expect(fight.Health, before, "its health after all of that")
	-- Nobody has a blaster without a fight.
	succeed(world, people.owner, "stopboss")
	world:run(0.5)
	expect(BossWorld.ask(world, people.owner, "shoot", aim).Ok, false, "whether somebody can shoot after it")
	expect(people.owner.Character:FindFirstChildOfClass("Tool"), nil, "what the owner holds after it")
	world:assertNoErrors()
end)

test(
	"a weak spot takes more, and once it is broken it goes down on its knees and another one shows",
	function()
		local world, people = start()
		local fight = arrive(world, people)
		put(people.owner, 0, fight.Body.Stand.Position.Z + 45)
		local usual = BossWorld.ask(
			world,
			people.owner,
			"shoot",
			BossWorld.aimAt(people.owner, (fight.Body.Stand * fight.Body.Places.RightUpperLeg).Position)
		)
		expect(usual.Kind, "boss", "what a shot at its leg hits")
		world:run(0.3)
		local weak = BossWorld.ask(
			world,
			people.owner,
			"shoot",
			BossWorld.aimAt(people.owner, fight.Body:WeakPlace(fight.Body, fight.WeakIndex))
		)
		expect(weak.Kind, "weak", "what a shot at its weak spot hits")
		assert(weak.Damage > usual.Damage * 2, "it takes no more there")
		shootUntil(
			world,
			people.owner,
			function()
				return fight.Body:WeakPlace(fight.Body, fight.WeakIndex)
			end,
			12,
			function()
				return fight.Act.Kind == "stagger"
			end
		)
		expect(fight.Act.Kind, "stagger", "what it does after that")
		expect(fighter(fight, people.owner).Broken, 1, "how many the owner has broken")
		world:run(6)
		expect(fight.WeakIndex, 2, "which spot shows next")
		expect(fight.WeakLeft, 1, "what is left of that")
		world:assertNoErrors()
	end
)

test("tools of the experience hurt it as well, for whoever holds one", function()
	local world, people = start()
	local fight = arrive(world, people)
	local hull = world.game.Workspace:FindFirstChild("KeystoneGiant")
	assert(hull and hull:FindFirstChildOfClass("Humanoid"), "tools find no body with a Humanoid")
	-- Nobody holds anything: something of the map can't win the fight.
	hull.Humanoid.Health -= 50
	world:run(0.2)
	expect(fight.Health, 1, "its health after damage of nobody")
	local sword = ShowWorld.create(world, "Tool", { Name = "Sword", Parent = people.bob.Character })
	world:run(0.2)
	hull.Humanoid.Health -= 25
	world:run(0.2)
	assert(fight.Health < 1, "a sword does nothing")
	assert(fighter(fight, people.bob).Damage > 0, "Bob isn't credited")
	-- One that kills everything doesn't.
	local before = fight.Health
	hull.Humanoid.Health = 0
	world:run(0.2)
	assert(before - fight.Health < 0.03, "one blow took too much")
	assert(hull.Parent, "its body died")
	sword:Destroy()
	world:run(3)
	-- Tools that say whose blow it was.
	local tag = ShowWorld.create(
		world,
		"ObjectValue",
		{ Name = "creator", Value = people.mod, Parent = hull.Humanoid }
	)
	hull.Humanoid.Health -= 25
	world:run(0.2)
	assert(fighter(fight, people.mod).Damage > 0, "Mod isn't credited")
	tag:Destroy()
	world:assertNoErrors()
end)

test("a blow that it was kept from hits nobody, but what it has thrown comes down", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	spread(people)
	local bob = fighter(fight, people.bob)
	local spot = (fight.Body.Stand * CFrame.new(3, 0, -7)).Position
	put(people.bob, spot.X, spot.Z)
	--- Lets it begin something, breaks its weak spot after some seconds, and returns what that costs Bob.
	local function cut(kind, seconds)
		bob.Health, bob.SafeUntil = 100, 0
		order(kind, if kind == "throw" then { Spots = { spot } } else nil)
		assert(waitFor(world, 12, function()
			return fight.Act.Kind == kind
		end))
		world:run(seconds)
		fight.Next = "stagger"
		local least = 100
		for _ = 1, 60 do
			world:run(0.05)
			least = math.min(least, bob.Health)
		end
		expect(fight.Act.Kind, "stagger", "what it does")
		put(people.bob, spot.X, spot.Z)
		return 100 - least
	end
	for _, kind in { "stomp", "sweep", "slam", "throw" } do
		expect(cut(kind, 0.3), 0, `what a {kind} costs that never came`)
	end
	assert(cut("throw", 2.1) > 0, "a rock that was in the air hits nobody")
	world:assertNoErrors()
end)

test("an experience that destroys what tools hit of it doesn't end the fight", function()
	local world, people = start()
	local fight = arrive(world, people)
	put(people.owner, 0, fight.Body.Stand.Position.Z + 20)
	local function find()
		for _, model in world.game.Workspace:GetChildren() do
			local humanoid = model:IsA("Model") and model:FindFirstChildOfClass("Humanoid")
			if
				humanoid
				and not world.game.Players:GetPlayerFromCharacter(model)
				and humanoid.Health > 1e5
			then
				return model, humanoid
			end
		end
		return nil
	end
	local first = assert(find(), "there is nothing to hit")
	first:Destroy()
	world:run(0.3)
	local second, humanoid = find()
	assert(second and second ~= first, "nothing can be hit any more")
	humanoid:Destroy()
	world:run(0.3)
	assert(find(), "nothing can be hit without a humanoid")
	expect(BossWorld.fight(world), fight, "the fight")
	succeed(world, people.owner, "stopboss")
	world:run(0.3)
	expect(find(), nil, "what is left of it")
	world:assertNoErrors()
end)

test("each phase waits until it has roared, and nobody can skip one", function()
	local world, people = start()
	local fight = arrive(world, people)
	put(people.owner, 0, fight.Body.Stand.Position.Z + 45)
	fight.Health = 0.661
	local chest = function()
		return (fight.Body.Stand * fight.Body.Places.LowerTorso).Position
	end
	shootUntil(world, people.owner, chest, 4, function()
		return fight.Act.Kind == "roar"
	end)
	expect(fight.Act.Kind, "roar", "what it does")
	expect(fight.Phase, 2, "the phase")
	expect(fight.Health, 0.66, "its health while it roars")
	shootUntil(world, people.owner, chest, 1.5, function()
		return false
	end)
	expect(fight.Health, 0.66, "its health after shots at it while it roars")
	world:run(3)
	shootUntil(world, people.owner, chest, 1, function()
		return false
	end)
	assert(fight.Health < 0.66, "it can't be hurt any more")
	world:assertNoErrors()
end)

test("a weak spot that breaks right when a phase ends isn't forgotten", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	put(people.owner, 0, fight.Body.Stand.Position.Z + 45)
	-- Nothing interrupts a roar, so both happen before it can go on.
	order("roar")
	assert(waitFor(world, 3, function()
		return fight.Act.Kind == "roar"
	end))
	fight.WeakLeft, fight.Next, fight.Health = 0, "roar", 0.66
	assert(
		waitFor(world, 12, function()
			return fight.Act.Kind == "stagger"
		end),
		"it never goes down for the weak spot"
	)
	expect(fight.Phase, 2, "the phase")
	assert(
		waitFor(world, 8, function()
			return fight.WeakLeft == 1
		end),
		"no other weak spot shows"
	)
	world:assertNoErrors()
end)

test("it takes more the more people really fight", function()
	local world, people = start()
	local fight = arrive(world, people)
	local alone = fight.Most
	for _ = 1, 40 do
		for _, name in { "owner", "admin", "other", "mod" } do
			BossWorld.ask(
				world,
				people[name],
				"shoot",
				BossWorld.aimAt(people[name], fight.Body.Stand.Position + Vector3.new(0, 18, 0))
			)
		end
		world:run(0.25)
	end
	assert(
		fight.Most > alone * 2.5 and fight.Most < alone * 4,
		`with four it has {fight.Most / alone} times as much`
	)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- being down

test("whoever is down kneels, is held, gets up with help or alone, and is out after that", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	put(people.bob, 100, 120)
	local bob = fighter(fight, people.bob)
	local Fighters = BossWorld.server(world, "Boss.Fighters")
	local function down()
		bob.SafeUntil = 0
		Fighters.Hit(bob, 500, nil, BossWorld.now(world))
	end
	down()
	world:run(1)
	expect(bob.State, "down", "Bob's state")
	expect(health(people.bob), 100, "the health of his character")
	assert(bob.Release, "nothing holds him")
	local answer =
		BossWorld.ask(world, people.bob, "shoot", BossWorld.aimAt(people.bob, Vector3.new(0, 18, -78)))
	expect(answer.Ok, false, "whether he can shoot")
	put(people.mod, 104, 120)
	world:run(2.6)
	expect(bob.State, "up", "Bob's state after Mod helped")
	expect(bob.Tries, 3, "his tries after that")
	expect(fighter(fight, people.mod).Helps, 1, "how many Mod helped")
	expect(bob.Release, nil, "what holds him then")
	spread(people)
	put(people.bob, 100, 120)
	for tries = 2, 0, -1 do
		down()
		world:run(9)
		expect(bob.State, "up", "his state after a while")
		expect(bob.Tries, tries, "his tries")
	end
	down()
	world:run(17)
	expect(bob.State, "out", "his state without tries")
	expect(people.bob.Character:FindFirstChildOfClass("Tool"), nil, "what he holds then")
	expect(bob.Release, nil, "what holds him when he is out")
	expect(
		BossWorld.ask(world, people.bob, "boss", { Do = "join" }).Ok,
		false,
		"whether he can just join again"
	)
	world:assertNoErrors()
end)

test("dying, respawning and leaving while down leave nothing behind and are no way around it", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	local Fighters = BossWorld.server(world, "Boss.Fighters")
	local bob, mod = fighter(fight, people.bob), fighter(fight, people.mod)
	for _, one in { bob, mod } do
		one.SafeUntil = 0
		Fighters.Hit(one, 500, nil, BossWorld.now(world))
	end
	put(people.bob, 100, 160)
	put(people.mod, -100, 160)
	world:run(1.5)
	people.bob.Character.Humanoid.Health = 0
	world:run(8)
	expect(bob.State, "up", "Bob's state after coming back")
	expect(bob.Tries, 2, "Bob's tries after dying")
	expect(people.bob.Character.HumanoidRootPart.Anchored, false, "whether his new body is anchored")
	BossWorld.ask(world, people.mod, "boss", { Do = "leave" })
	world:run(0.3)
	expect(mod.Release, nil, "what holds Mod after leaving the fight")
	BossWorld.ask(world, people.mod, "boss", { Do = "join" })
	world:run(0.3)
	assert(mod.Health < 100, "leaving and joining heals")
	assert(mod.Tries < 3, "leaving and joining costs no try")
	mod.SafeUntil = 0
	Fighters.Hit(mod, 500, nil, BossWorld.now(world))
	world:run(1.5)
	world:removePlayer(people.mod)
	world:run(1)
	expect(fighter(fight, people.mod), nil, "Mod after leaving the server")
	world:assertNoErrors()
end)

test("when nobody is left it has won, and leaves", function()
	local world, people = start()
	succeed(world, people.owner, "boss bob 3 mod")
	local fight = BossWorld.fight(world)
	world:run(9)
	local Fighters = BossWorld.server(world, "Boss.Fighters")
	local mod = fighter(fight, people.mod)
	mod.Tries, mod.SafeUntil = 0, 0
	Fighters.Hit(mod, 500, nil, BossWorld.now(world))
	assert(
		waitFor(world, 12, function()
			return fight.IsOver
		end),
		"it never ends"
	)
	expect(fight.Params.Over.IsWon, false, "whether they won")
	expect(fight.Act.Kind, "leave", "what it does")
	world:run(1)
	expect(mod.Release, nil, "what holds Mod")
	expect(people.mod.Character.HumanoidRootPart.Anchored, false, "whether Mod is anchored")
	world:run(11)
	expect(BossWorld.fight(world), nil, "the fight in the end")
	world:assertNoErrors()
end)

test("time runs out, and a server where nobody fights isn't kept busy", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	fight.Params.Ends = BossWorld.now(world) + 1
	assert(
		waitFor(world, 8, function()
			return fight.IsOver
		end),
		"it goes on for ever"
	)
	expect(fight.Params.Over.Text, "Time ran out.", "why it ended")
	world:run(11)
	fight = arrive(world, people)
	for _, name in { "owner", "admin", "other", "mod", "bob" } do
		put(people[name], 900, 900)
	end
	assert(
		waitFor(world, 50, function()
			return fight.IsOver
		end),
		"it waits for ever"
	)
	expect(fight.Params.Over.Text, "Nobody was there to fight.", "why it ended")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- its end

test("the last blow makes it fall, names the best, and takes everything back", function()
	local world, people = start()
	local fight = arrive(world, people)
	put(people.owner, 0, fight.Body.Stand.Position.Z + 45)
	fight.Phase, fight.Health = 3, 0.0005
	fighter(fight, people.mod).Helps = 2
	succeed(world, people.owner, "invisible bob")
	fighter(fight, people.bob).Damage = 0.9
	shootUntil(
		world,
		people.owner,
		function()
			return (fight.Body.Stand * fight.Body.Places.LowerTorso).Position
		end,
		3,
		function()
			return fight.IsOver
		end
	)
	expect(fight.IsOver, true, "whether it is over")
	local over = fight.Params.Over
	expect(over.IsWon, true, "whether they won")
	expect(fight.Act.Kind, "fall", "what it does")
	expect(#over.Best, 2, "how many are named")
	expect(over.Best[1].Name, "Mod", "who helped most")
	for _, best in over.Best do
		assert(best.UserId ~= 30, "somebody invisible is named")
	end
	world:run(0.5)
	for _, name in { "owner", "admin", "other", "mod" } do
		local player = people[name]
		expect(player.Character:FindFirstChildOfClass("Tool"), nil, `what {name} holds`)
		expect(#player.Backpack:GetChildren(), 0, `what {name} has`)
	end
	expect(world.game.Workspace:FindFirstChild("KeystoneGiant"), nil, "its boxes")
	world:run(18)
	expect(BossWorld.fight(world), nil, "the fight in the end")
	expect(world.game.ReplicatedStorage:FindFirstChild("KeystoneGiant", true), nil, "its look")
	succeed(world, people.owner, "boss mod")
	world:assertNoErrors()
end)

test("undo and Clear end it at once, whoever started it", function()
	local world, people = start()
	arrive(world, people)
	succeed(world, people.owner, "undo")
	world:run(0.3)
	expect(BossWorld.fight(world), nil, "the fight after undo")
	expect(world.game.Workspace:FindFirstChild("KeystoneGiant"), nil, "its boxes")
	expect(people.bob.Character:FindFirstChildOfClass("Tool"), nil, "what Bob holds")
	local updates = told(world, people.bob, "Boss")
	expect(updates[#updates].Enabled, false, "the last that Bob's device hears")
	world:assertNoErrors()
end)

test("it goes on when whoever started it leaves, and whoever comes later sees it and fights", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	world:removePlayer(people.owner)
	order("walk", {
		Spots = { fight.Body.Stand.Position, fight.Body.Stand.Position + Vector3.new(80, 0, 0) },
		Speed = 10,
		Step = 11,
	})
	world:run(1)
	expect(fight.IsOver, false, "whether it is over")
	local late = world:addPlayer({ Name = "Late", UserId = 90 })
	world:run(1)
	put(late, 20, 60)
	world:run(1)
	local updates = told(world, late, "Boss")
	expect(#updates, 1, "how often somebody is told who comes later")
	expect(updates[1].Params.Act.Id, fight.Act.Id, "what they see it do")
	expect(fighter(fight, late).State, "up", "their state")
	world:assertNoErrors()
end)

test("somebody who comes later and doesn't rank below whoever started it is asked", function()
	local world, people = start()
	arrive(world, { owner = people.admin })
	world:removePlayer(people.other)
	local late = world:addPlayer({ Name = "Late", UserId = 90 })
	local same = world:addPlayer({ Name = "Same", UserId = 11 })
	world:run(1)
	local function latest(player)
		for index = #world.traffic, 1, -1 do
			local entry = world.traffic[index]
			local data = entry.arguments[2]
			if
				entry.direction == "client"
				and entry.player == player.Name
				and entry.arguments[1] == "effectData"
				and data.Name == "Boss"
				and data.Data.Own
			then
				return data.Data.Own
			end
		end
		error(`{player.Name} never learns whether they can join`)
	end
	expect(latest(late).IsIn, true, "whether somebody without a role is in it")
	expect(latest(same).IsIn, false, "whether another admin is in it")
	expect(latest(same).MayJoin, true, "whether another admin can join")
	world:assertNoErrors()
end)

test("getting in and out of it again and again doesn't keep somebody from being hit", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	local Fighters = BossWorld.server(world, "Boss.Fighters")
	local bob = fighter(fight, people.bob)
	world:run(3)
	local open, looks = 0, 0
	for _ = 1, 8 do
		BossWorld.ask(world, people.bob, "boss", { Do = "leave" })
		world:run(0.2)
		BossWorld.ask(world, people.bob, "boss", { Do = "join" })
		for _ = 1, 20 do
			world:run(0.1)
			looks += 1
			open += if Fighters.CanBeHit(bob, BossWorld.now(world)) then 1 else 0
		end
	end
	assert(open > looks * 0.6, `he could be hit in {open} of {looks} looks`)
	world:assertNoErrors()
end)

test("leaving the server and coming back gives nobody new tries", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	local bob = fighter(fight, people.bob)
	bob.Tries, bob.Damage, bob.Health = 0, 0.1, 40
	local mod = fighter(fight, people.mod)
	mod.IsOut, mod.Tries = true, 0
	world:run(0.2)
	world:removePlayer(people.bob)
	world:removePlayer(people.mod)
	world:run(1)
	local again = world:addPlayer({ Name = "Bob", UserId = 30 })
	local out = world:addPlayer({ Name = "Mod", UserId = 20 })
	world:run(1.5)
	put(again, 100, 120)
	put(out, 120, 120)
	world:run(1)
	expect(fighter(fight, again).Tries, 0, "Bob's tries after coming back")
	expect(fighter(fight, again).Damage, 0.1, "what Bob has done")
	assert(fighter(fight, again).Health < 60, "coming back heals")
	expect(fighter(fight, again).State, "up", "Bob's state after coming back")
	assert(
		again.Backpack:FindFirstChildOfClass("Tool") or again.Character:FindFirstChildOfClass("Tool"),
		"he has no blaster"
	)
	expect(fighter(fight, out).State, "out", "the state of somebody who was out")
	world:assertNoErrors()
end)

test("whoever was named and loses their connection is in it again when they are back", function()
	local world, people = start()
	local fight = arrive(world, people, "boss bob 3 mod,bob")
	expect(fighter(fight, people.bob).State, "up", "Bob's state")
	world:removePlayer(people.bob)
	world:run(1)
	local again = world:addPlayer({ Name = "Bob", UserId = 30 })
	local new = world:addPlayer({ Name = "Someone", UserId = 31 })
	world:run(2)
	assert(fighter(fight, again), "he can't come back")
	expect(fighter(fight, again).State, "up", "Bob's state after coming back")
	expect(fighter(fight, new), nil, "somebody who wasn't named")
	world:assertNoErrors()
end)

test("whoever comes back to life has the blaster in their hand again", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	assert(people.bob.Character:FindFirstChildOfClass("Tool"), "there is none at first")
	people.bob.Character.Humanoid.Health = 0
	world:run(8)
	expect(fighter(fight, people.bob).State, "up", "Bob's state")
	assert(people.bob.Character:FindFirstChildOfClass("Tool"), "it isn't in his hand")
	world:assertNoErrors()
end)

test("a new body that the experience gives somebody costs nothing in the fight", function()
	local world, people = start()
	local fight = arrive(world, people)
	spread(people)
	local bob = fighter(fight, people.bob)
	bob.Health = 60
	bob.HitAt = BossWorld.now(world)
	-- Between two rounds many experiences leave people without one for a moment.
	people.bob.Character:Destroy()
	people.bob.Character = nil
	world:run(0.5)
	world:await(function()
		people.bob:LoadCharacterAsync()
	end)
	put(people.bob, 100, 120)
	world:run(1)
	expect(bob.State, "up", "Bob's state")
	expect(bob.Tries, 3, "Bob's tries")
	assert(bob.Health >= 60 and bob.Health < 75, `his health is {bob.Health}`)
	assert(people.bob.Character:FindFirstChildOfClass("Tool"), "he has no blaster in his hand")
	world:assertNoErrors()
end)

test("where nobody can jump or people are slow, it does nothing that they can't get away from", function()
	local world, people = start()
	local fight = arrive(world, people)
	local seen
	local mind = fight.Mind
	fight.Mind = {
		Next = function(_, view)
			seen = view
			return mind:Next(view)
		end,
		Make = mind.Make,
	}
	spread(people)
	for _, one in people do
		one.Character.Humanoid.WalkSpeed = 10
		one.Character.Humanoid.JumpHeight = 0
		one.Character.Humanoid.UseJumpPower = false
	end
	world:run(1)
	expect(seen.Walk, 10, "how fast it thinks that people are")
	expect(seen.CanJump, false, "whether it thinks that people can jump")
	local Mind = BossWorld.server(world, "Boss.Mind")
	for _, target in seen.Targets do
		target.Feet = seen.Place + Vector3.new(0, 0, 35)
	end
	local function stomps(canJump)
		local fresh, count = Mind.New(5), 0
		seen.CanJump = canJump
		for round = 1, 60 do
			seen.Now = round * 20
			count += if fresh:Next(seen).Kind == "stomp" then 1 else 0
		end
		return count
	end
	assert(stomps(true) > 0, "it never stomps, so this shows nothing")
	expect(stomps(false), 0, "stomps where nobody can jump over the ring")
	world:assertNoErrors()
end)

test("somebody who leaves while the avatar loads still starts it for everybody below them", function()
	local world, people = start()
	local Copies = BossWorld.server(world, "Services.Copies")
	local buildFrom = Copies.BuildFrom
	Copies.BuildFrom = function(...)
		world:env().task.wait(2)
		return buildFrom(...)
	end
	world:env().task.spawn(function()
		BossWorld.server(world, "Boss").Start({
			Owner = people.owner,
			UserId = 30,
			Name = "Bob",
			Player = people.bob,
			Difficulty = 3,
			Players = { people.bob, people.mod, people.admin },
			IsForAll = true,
			Root = people.owner.Character.HumanoidRootPart.CFrame,
		})
	end)
	world:run(1)
	world:removePlayer(people.owner)
	world:run(3)
	Copies.BuildFrom = buildFrom
	local fight = BossWorld.fight(world)
	assert(fight and fight.All, "there is no fight")
	expect(fighter(fight, people.bob).IsIn, true, "whether Bob is in it")
	expect(fighter(fight, people.admin).IsIn, true, "whether the admin is in it")
	world:assertNoErrors()
end)

test("whatever it does when it ends, it falls or leaves from the ground", function()
	for _, isWon in { true, false } do
		for _, kind in { "leap", "drop", "climb" } do
			local world, people = start()
			local Boss = BossWorld.server(world, "Boss")
			local fight
			if kind == "leap" then
				local order
				fight, order = arrive(world, people)
				order("leap", { Spots = { fight.Body.Stand.Position + Vector3.new(40, 0, 0) } })
				assert(waitFor(world, 3, function()
					return fight.Act.Kind == "leap" and fight.Body.Stand.Position.Y > 12
				end))
			else
				fight = BossWorld.begin(world, people)
				fight.Act.Kind = kind
				world:run(1.6)
				assert(math.abs(fight.Body.Stand.Position.Y) > 12, "it is on the ground already")
			end
			local before = fight.Body.Stand.Position
			Boss.Finish(isWon, "Because.")
			world:run(0.05)
			local after = fight.Body.Stand.Position
			assert((after - before).Magnitude < 70, `a {kind} jumps from {before} to {after}`)
			world:run(1.3)
			assert(
				math.abs(fight.Body.Stand.Position.Y) < 0.5,
				`{fight.Act.Kind} after {kind} is at the height {fight.Body.Stand.Position.Y}`
			)
			world:run(14)
			expect(BossWorld.fight(world), nil, "the fight in the end")
			world:assertNoErrors()
		end
	end
end)

test("nobody can shoot from so far away that it never comes for them", function()
	local world, people = start()
	local fight = arrive(world, people)
	put(people.bob, fight.Body.Stand.Position.X, fight.Body.Stand.Position.Z + 335)
	world:run(0.5)
	people.bob.Character.Humanoid:EquipTool(
		people.bob.Backpack:FindFirstChildOfClass("Tool")
			or people.bob.Character:FindFirstChildOfClass("Tool")
	)
	world:run(0.3)
	local chest = (fight.Body.Stand * fight.Body.Places.LowerTorso).Position
	local answer = BossWorld.ask(world, people.bob, "shoot", BossWorld.aimAt(people.bob, chest))
	assert(answer.Ok, answer.Message)
	expect(answer.Kind, nil, "what a shot from there hits")
	world:assertNoErrors()
end)

test("somebody with a slow connection hits it where they see it", function()
	local world, people = start()
	local fight, order = arrive(world, people)
	spread(people)
	local Timeline = BossWorld.shared(world, "BossTimeline")
	local place = fight.Body.Stand.Position
	order("charge", {
		Spots = { place, place + Vector3.new(90, 0, 0) },
		Speed = 55,
		Step = 20,
		Yaw = -math.pi / 2,
	})
	assert(waitFor(world, 4, function()
		return fight.Act.Kind == "charge"
	end))
	world:setPing(people.bob, 0.25)
	put(people.bob, place.X + 45, place.Z + 90)
	local hits = 0
	world:run(Timeline.HitAt(fight.Act) + 0.35)
	for _ = 1, 4 do
		-- What they saw when they fired.
		local seen = Timeline.Frame(fight.Act, BossWorld.now(world) - fight.Act.At - 0.25, fight.Body.Size)
		local answer = BossWorld.ask(
			world,
			people.bob,
			"shoot",
			BossWorld.aimAt(people.bob, seen.Position + Vector3.new(0, 20, 0))
		)
		hits += if answer.Ok and answer.Kind then 1 else 0
		world:run(0.25)
	end
	assert(hits >= 3, `only {hits} of 4 shots hit it`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- the map

test("it never stands in a house, stays near its start, and changes nothing of the map", function()
	local houses = {}
	local world, people = start({
		build = function(world)
			for x = -3, 3 do
				for z = -4, 2 do
					if (x + z) % 2 == 0 and not (math.abs(x) <= 0 and z >= -2) then
						table.insert(
							houses,
							ShowWorld.create(world, "Part", {
								Name = "House",
								Anchored = true,
								Size = Vector3.new(30, 26, 30),
								Position = Vector3.new(x * 55, 13, z * 55),
								Parent = world.game.Workspace,
							})
						)
					end
				end
			end
		end,
	})
	assert(#houses > 15, "there are hardly any houses")
	local before = {}
	for index, house in houses do
		before[index] = house.CFrame
	end
	local fight = BossWorld.begin(world, people, "boss bob 4")
	math.randomseed(4)
	local stood, kinds = 0, {}
	for step = 1, 260 do
		world:run(0.5)
		if fight.IsOver then
			break
		end
		if step % 12 == 0 then
			for _, name in { "owner", "admin", "other", "mod", "bob" } do
				-- Between the houses, and sometimes on one of them.
				local isHigh = math.random() < 0.2
				local x, z = math.random(-3, 3) * 55, math.random(-3, 2) * 55
				put(
					people[name],
					if isHigh then x else x + 27,
					if isHigh then z else z + 27,
					if isHigh then 26 else 0
				)
			end
			for _, one in fight.All do
				one.Health, one.Tries = 100, 3
			end
		end
		kinds[fight.Act.Kind] = true
		if fight.Act.Kind == "leap" or fight.Act.Kind == "drop" or fight.Act.Kind == "climb" then
			continue
		end
		stood += 1
		local place = fight.Body.Stand.Position
		for _, house in houses do
			local away = (place - house.Position):Abs()
			assert(
				away.X > 17 or away.Z > 17 or place.Y > 20,
				`it stands in a house while it does {fight.Act.Kind}`
			)
		end
		assert(((place - fight.Home) * Vector3.new(1, 0, 1)).Magnitude < 175, "it went too far away")
	end
	assert(stood > 100, "it hardly ever stood")
	assert(kinds.leap, "it never leaped")
	for index, house in houses do
		expect(house.CFrame, before[index], "where a house is")
		assert(house.Parent and house.Anchored, "a house is gone")
	end
	-- Nobody listens to what the server sends for so long.
	world:assertNoErrors({ allowWarnings = true })
end)

------------------------------------------------------------------------------------- on devices

--- A device that sees a fight. Returns the world, its people, the fight, what orders it, and the device.
local function watch(options)
	options = options or {}
	local world, people = start(options)
	local client = world:bootClient(people.owner, options.device)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local fight, order = arrive(world, people)
	return world, people, fight, order, client, before
end

local function gui(world, player, name)
	return player.PlayerGui:FindFirstChild(name)
end

test("a device draws it where the server has it, with a bar, and nothing is left afterwards", function()
	local world, people, fight, order, client, before = watch()
	local base = world.game.Workspace:FindFirstChild("KeystoneBoss")
	assert(base, "the device draws nothing")
	local model = client:run(function()
		return base:FindFirstChildOfClass("Model")
	end)
	assert(model, "there is no giant")
	order("stomp", { Side = 1 })
	order("slam")
	order("throw", { Spots = { Vector3.new(0, 0, 20) } })
	world:run(3)
	local root = client:run(function()
		return model.PrimaryPart.Position
	end)
	-- The root of a body is a little above its hips.
	local server = (fight.Body.Stand * fight.Body.Places.LowerTorso).Position + Vector3.new(0, 5.2, 0)
	assert(
		(root - server).Magnitude < 2,
		`it is {(root - server).Magnitude} studs from where the server has it`
	)
	client:run(function()
		local layer = gui(world, people.owner, "KeystoneBossBar")
		assert(layer:FindFirstChild("Boss", true).Visible, "there is no bar")
		expect(layer:FindFirstChild("Title", true).Text, "Giant Bob", "its name")
		assert(layer:FindFirstChild("Own", true).Visible, "there is no own health")
	end)
	world:run(8)
	succeed(world, people.owner, "stopboss")
	world:run(4)
	client:run(function()
		assert(
			gui(world, people.owner, "KeystoneBossBar"):FindFirstChild("Result", true),
			"there is no result"
		)
	end)
	world:run(9)
	expect(gui(world, people.owner, "KeystoneBossBar"), nil, "what is on the screen")
	expect(gui(world, people.owner, "KeystoneBossNumbers"), nil, "numbers on the screen")
	-- The blaster was in the backpack.
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
end)

test("the marks of a blow that never comes go away", function()
	local world, _, fight, order, client = watch()
	local stand = fight.Body.Stand
	--- How many edges of marks and how many rocks can be seen.
	local function count()
		return client:run(function()
			local edges, rocks = 0, 0
			for _, part in world.game.Workspace.KeystoneBoss:GetDescendants() do
				if part:IsA("BasePart") and part.Transparency < 0.95 then
					edges += if part.Name == "Edge" or part.Name == "Ring" then 1 else 0
					rocks += if part.Name == "Rock" then 1 else 0
				end
			end
			return edges, rocks
		end)
	end
	for _, one in { { "stomp", 0.6 }, { "sweep", 0.6 }, { "slam", 0.6 }, { "throw", 1.5 } } do
		local kind, at = table.unpack(one)
		order(kind, if kind == "throw" then { Spots = { stand.Position + Vector3.new(0, 0, 60) } } else nil)
		assert(waitFor(world, 12, function()
			return fight.Act.Kind == kind
		end))
		world:run(at)
		assert(count() > 0, `there is no mark of a {kind}`)
		fight.Next = "stagger"
		world:run(0.6)
		expect(fight.Act.Kind, "stagger", "what it does")
		for _ = 1, 12 do
			local edges, rocks = count()
			expect(edges, 0, `edges after a {kind} that never came`)
			expect(rocks, 0, `rocks after a {kind} that never came`)
			world:run(0.2)
		end
	end
	world:assertNoErrors()
end)

test("marks and rings lie on the ground, and not on the heads of people", function()
	local world, people, fight, order, client = watch()
	local ground = fight.Body.Stand.Position.Y
	-- A crowd all around, so that something of each mark is where somebody stands.
	local crowd = { people.bob, people.mod, people.admin, people.other, people.owner }
	local all = 0
	for index = 1, 30 do
		table.insert(crowd, world:addPlayer({ Name = `Crowd{index}`, UserId = 500 + index }))
	end
	world:run(1)
	for index, player in crowd do
		local angle = index / #crowd * 2 * math.pi
		local spot = fight.Body.Stand.Position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 33
		put(player, spot.X, spot.Z)
	end
	order("sweep")
	order("stomp")
	local highest = 0
	assert(waitFor(world, 9, function()
		client:run(function()
			for _, part in world.game.Workspace.KeystoneBoss:GetDescendants() do
				if
					part:IsA("BasePart")
					and (part.Name == "Edge" or part.Name == "Ring")
					and part.Transparency < 0.9
				then
					all += 1
					highest = math.max(highest, part.Position.Y - ground)
				end
			end
		end)
		return fight.Act.Kind == "idle" and all > 1000
	end))
	assert(highest < 2, `something of a mark is {highest} studs over the ground`)
	world:assertNoErrors()
end)

test("an avatar with fifteen parts takes the poses that were made for it", function()
	local world = Harness.new({})
	local Body, Timeline = BossWorld.shared(world, "BossBody"), BossWorld.shared(world, "BossTimeline")
	local skeleton = Body.Read(world:buildCharacter("New", CFrame.identity, nil).proxy)
	expect(skeleton.Old, nil, "what is only there with six parts")
	-- These are what everybody knows, so nothing that is for other bodies may change them.
	for kind, places in
		{
			slam = {
				Head = Vector3.new(0, 1.603, -2.666),
				LeftHand = Vector3.new(-1.582, -0.574, -1.807),
				RightFoot = Vector3.new(0.994, 0.252, 0.421),
				UpperTorso = Vector3.new(0, 1.348, -1.303),
			},
			sweep = {
				Head = Vector3.new(0.033, 2.166, -2.326),
				LeftHand = Vector3.new(-2.667, 0.984, -0.665),
				RightFoot = Vector3.new(1.146, 0.15, 0.192),
				UpperTorso = Vector3.new(0.013, 1.631, -1.048),
			},
			stagger = {
				Head = Vector3.new(0, 1.813, -2.258),
				LeftHand = Vector3.new(-1.695, -0.063, -1.824),
				RightFoot = Vector3.new(0.728, 0.46, 0.909),
				UpperTorso = Vector3.new(0, 1.54, -0.943),
			},
		}
	do
		local act =
			{ Id = 1, Kind = kind, At = 0, Place = Vector3.zero, From = 0, Yaw = 0, Pace = 1, Side = 1 }
		local pose = Body.Pose()
		Timeline.Pose(act, 1.4, 1.4, skeleton.Leg, 1, nil, pose)
		local all = Body.Place(skeleton, pose)
		for name, place in places do
			local away = (all[name].Position - place).Magnitude
			assert(away < 0.002, `{name} is {away} studs from where it was during {kind}`)
		end
	end
end)

test("an avatar with the joints that new experiences have moves as well", function()
	local world, _, fight, order, client = watch({ newJoints = true })
	local function read()
		return client:run(function()
			local model = world.game.Workspace.KeystoneBoss:FindFirstChildOfClass("Model")
			assert(model, "there is no giant")
			local list = {}
			for _, motor in model:GetDescendants() do
				if motor:IsA("Motor6D") then
					list[motor.Parent.Name] = motor.C0 * motor.Transform
				end
			end
			return list
		end)
	end
	local before = read()
	order("slam")
	assert(waitFor(world, 3, function()
		return fight.Act.Kind == "slam"
	end))
	world:run(0.8)
	local moved = 0
	for name, frame in read() do
		moved += if frame ~= before[name] then 1 else 0
	end
	assert(moved >= 10, `only {moved} of its joints move`)
	world:assertNoErrors()
end)

test("every part of it is on devices where the server has it, whatever it does", function()
	local world, _, fight, order, client = watch()
	for _, kind in { "stomp", "sweep", "slam", "beam", "call", "roar" } do
		order(kind)
		assert(waitFor(world, 9, function()
			return fight.Act.Kind == kind
		end))
		for _ = 1, 4 do
			world:run(0.35)
			client:run(function()
				local model = world.game.Workspace.KeystoneBoss:FindFirstChildOfClass("Model")
				local frames = { HumanoidRootPart = model.PrimaryPart.CFrame }
				--- Joints don't move anything in the harness.
				local function frameOf(part)
					if not frames[part.Name] then
						local motor = part:FindFirstChildOfClass("Motor6D")
						frames[part.Name] = frameOf(motor.Part0)
							* motor.C0
							* motor.Transform
							* motor.C1:Inverse()
					end
					return frames[part.Name]
				end
				for name, place in fight.Body.Places do
					local part = model:FindFirstChild(name)
					if part and name ~= "HumanoidRootPart" then
						local away = (frameOf(part).Position - (fight.Body.Stand * place).Position).Magnitude
						assert(away < 1.5, `{name} is {away} studs away from there during {fight.Act.Kind}`)
					end
				end
			end)
		end
	end
	world:assertNoErrors()
end)

test("holding the button fires, shows numbers, and stops on letting go", function()
	local world, people, fight, _, client = watch()
	put(people.owner, 0, fight.Body.Stand.Position.Z + 45)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		local eye = people.owner.Character.HumanoidRootPart.Position + Vector3.new(0, 3, 8)
		camera.CameraType = Types.Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(eye, fight.Body:WeakPlace(fight.Body, 1))
	end)
	local tool = people.owner.Character:FindFirstChildOfClass("Tool")
	assert(tool, "the owner holds nothing")
	local view = client:run(function()
		return world.game.Workspace.CurrentCamera.ViewportSize
	end)
	client:hover(view / 2)
	tool:Activate()
	world:run(1.5)
	local after = fight.Health
	assert(after < 1, "holding it does nothing")
	client:run(function()
		local numbers = gui(world, people.owner, "KeystoneBossNumbers")
		local shown = 0
		for _, label in numbers:GetChildren() do
			shown += if label:IsA("TextLabel") and label.Visible then 1 else 0
		end
		assert(shown > 0, "no number shows")
	end)
	tool:Deactivate()
	world:run(0.5)
	after = fight.Health
	world:run(1)
	expect(fight.Health, after, "its health after letting go")
	world:assertNoErrors()
end)

test("many hits on the weak spot don't make it flash more than three times in a second", function()
	local world, _, fight, _, client = watch()
	world:run(1)
	local Link = client:require(world.game.ReplicatedStorage.Keystone.Features.Boss.Client.Effects.Boss.Link)
	local flashes, isBright = 0, false
	for step = 1, 180 do
		client:run(function()
			if step % 3 == 0 then
				Link.Current.Score(fight.Body.Stand.Position, 22, "weak")
			end
		end)
		world:run(1 / 60)
		local now = client:run(function()
			local brightest = 0
			for _, emitter in world.game.Workspace.KeystoneBoss:GetDescendants() do
				if emitter:IsA("ParticleEmitter") and emitter.Name == "Glow" then
					brightest = math.max(brightest, emitter.Brightness)
				end
			end
			return brightest > 2.2
		end)
		flashes += if now and not isBright then 1 else 0
		isBright = now
	end
	assert(flashes >= 3 and flashes <= 9, `it flashed {flashes} times in three seconds`)
	world:assertNoErrors()
end)

test(
	"rocks that land one after another don't light up the ground more than three times in a second",
	function()
		local world, _, fight, order, client = watch()
		local spots = {}
		for index = 1, 6 do
			spots[index] = Vector3.new(index * 40 - 140, 0, 60)
		end
		order("throw", { Spots = spots })
		assert(waitFor(world, 3, function()
			return fight.Act.Kind == "throw"
		end))
		local isBright, rises, landed = {}, {}, 0
		for step = 1, 300 do
			world:run(1 / 60)
			client:run(function()
				for _, part in world.game.Workspace.KeystoneBoss:GetChildren() do
					if part.Name == "Whole" then
						local now = part.Color.B > 0.6 and part.Transparency < 1
						if now and not isBright[part] then
							table.insert(rises, step)
						end
						isBright[part] = now
					end
				end
			end)
		end
		for _ in isBright do
			landed += 1
		end
		assert(landed == 6, `{landed} marks were there`)
		assert(#rises >= 1, "none lit up")
		for index = 4, #rises do
			assert(rises[index] - rises[index - 3] > 60, "four of them lit up within a second")
		end
		world:assertNoErrors()
	end
)

test("a phone gets a button that is large enough, and nothing covers anything", function()
	for _, viewport in { Types.Vector2.new(844, 390), Types.Vector2.new(390, 844) } do
		local world, people, _, _, client = watch({ device = { platform = "touch", viewport = viewport } })
		client:run(function()
			local fire = gui(world, people.owner, "KeystoneBlasterButton"):FindFirstChild("Fire")
			assert(fire.Visible and fire.AbsoluteSize.X >= 60, "there is no button to fire")
			local layer = gui(world, people.owner, "KeystoneBossBar")
			local bar, own = layer:FindFirstChild("Boss"), layer:FindFirstChild("Own")
			for _, one in { bar, own, fire } do
				local from, to = one.AbsolutePosition, one.AbsolutePosition + one.AbsoluteSize
				assert(
					from.X >= 0 and to.X <= viewport.X and from.Y >= 0 and to.Y <= viewport.Y,
					`{one.Name} sticks out`
				)
			end
			assert(bar.AbsoluteSize.Y >= 44, "the bar is too low for a finger")
			local function covers(one, other)
				local from, to = one.AbsolutePosition, one.AbsolutePosition + one.AbsoluteSize
				local start, stop = other.AbsolutePosition, other.AbsolutePosition + other.AbsoluteSize
				return from.X < stop.X and start.X < to.X and from.Y < stop.Y and start.Y < to.Y
			end
			assert(not covers(fire, own), "the button covers the health")
			assert(not covers(bar, own), "its health covers that of the player")
			local Top = client:require(Harness.tree(world).Client.Effects.Overlay.Top)
			for _, one in { bar, own } do
				local isAtTop = one.AbsolutePosition.X + one.AbsoluteSize.X > viewport.X / 2
				local low = one.AbsolutePosition.Y + one.AbsoluteSize.Y
				assert(not isAtTop or Top.Taken:get() >= low, `the banner of a battle would cover {one.Name}`)
			end
			-- The player is in the middle of the screen, and has to see what is on the ground around them.
			assert(
				own.AbsolutePosition.Y + own.AbsoluteSize.Y < 0.32 * viewport.Y,
				"their health covers the player themselves"
			)
		end)
		world:assertNoErrors()
	end
end)

test("whoever goes down on a low screen reads what to do", function()
	for tries, text in
		{ [2] = "Wait, or let somebody stand next to you", [0] = "Somebody has to stand next to you" }
	do
		local world, people, fight, _, client =
			watch({ device = { platform = "touch", viewport = Types.Vector2.new(844, 390) } })
		local mine = fighter(fight, people.owner)
		mine.Tries, mine.SafeUntil = tries, 0
		BossWorld.server(world, "Boss.Fighters").Hit(mine, 500, nil, BossWorld.now(world))
		world:run(0.5)
		expect(mine.State, "down", "their state")
		local told = client:run(function()
			local call = gui(world, people.owner, "KeystoneBossBar"):FindFirstChild("Call")
			local detail = call and call:FindFirstChild("Detail")
			return detail and detail.Text
		end)
		expect(told, text, `what they read with {tries} tries`)
		world:assertNoErrors()
	end
end)

test("somebody who joins in the middle sees the same giant", function()
	local world, _, fight, order, client = watch()
	order("walk", {
		Spots = { fight.Body.Stand.Position, fight.Body.Stand.Position + Vector3.new(30, 0, 0) },
		Speed = 12,
		Step = 11,
		Yaw = -math.pi / 2,
	})
	world:run(1)
	local late = world:addPlayer({ Name = "Late", UserId = 90 })
	local other = world:bootClient(late)
	world:run(1.2)
	local function where(device)
		return device:run(function()
			local model = world.game.Workspace.KeystoneBoss:FindFirstChildOfClass("Model")
			return model and model.PrimaryPart.Position
		end)
	end
	local first, second = where(client), where(other)
	assert(first and second, "somebody sees no giant")
	assert((first - second).Magnitude < 0.5, `they are {(first - second).Magnitude} studs apart`)
	world:assertNoErrors()
end)

Harness.finish()
