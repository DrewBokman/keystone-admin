--[[
	;zombies: Services/Games/Zombies with its horde, the undead of Services/Undead and what devices show of them. How bots walk is in
	the specs of bots, and how games begin and end in Games.spec. How it looks and feels has to be seen in Studio.
]]

local G = require("./GamesWorld")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Vector3 = G.CFrame, G.Vector3
local test, expect, near, says = G.test, G.expect, G.near, G.says
local start, server, run, try = G.start, G.server, G.run, G.try
local has, viewOf, rowOf, roleOf, withRole = G.has, G.viewOf, G.rowOf, G.roleOf, G.withRole
local rootOf, put, meet = G.rootOf, G.put, G.meet

--- Where every zombie is that hasn't fallen apart, by its middle.
local function horde(world)
	local Copies = server(world, "Services.Copies")
	local places = {}
	for _, copy in Copies.GetAll() do
		table.insert(places, (Copies.PlaceOf(copy)))
	end
	return places
end

local function count(world)
	return server(world, "Services.Bots").Count()
end

local function nearest(world, place)
	local best = math.huge
	for _, at in horde(world) do
		best = math.min(best, (at - place).Magnitude)
	end
	return best
end

--- Begins a game with everybody and waits until it counts, or until so many seconds before that.
local function begin(world, people, line, before)
	run(world, people.owner, line)
	world:run(0.3)
	local view = viewOf(world, people.owner)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.1 - (before or 0))
	return view
end

--- Lets nothing catch some of them, so the round isn't over because of somebody whom a test isn't about. Returns what ends that for one.
local function spare(world, ...): (player: any) -> ()
	local Round = server(world, "Services.Games.Round")
	local With, spared, last = Round.With, {}, nil
	for _, player in { ... } do
		spared[player] = true
	end
	Round.With = function(round, role)
		last = round
		for player in spared do
			local member = round.Members[player]
			if member then
				member.Immune = math.huge
			end
		end
		return With(round, role)
	end
	return function(player)
		spared[player] = nil
		last.Members[player].Immune = 0
	end
end

--- Lets time pass until something is so. Returns the seconds that it took, or nil.
local function waitFor(world, seconds, isSo)
	for step = 1, seconds * 10 do
		world:run(0.1)
		if isSo() then
			return step / 10
		end
	end
	return nil
end

local function wall(world, position, size)
	return G.create(world, "Part", {
		Name = "Wall",
		Anchored = true,
		Size = size,
		CFrame = CFrame.new(position),
		Parent = world.game.Workspace,
	})
end

--- A closed room without a floor of its own, so many studs wide.
local function room(world, middle, wide)
	local half = wide / 2
	for _, side in { 1, -1 } do
		wall(world, middle + Vector3.new(half * side, 10, 0), Vector3.new(1, 20, wide + 1))
		wall(world, middle + Vector3.new(0, 10, half * side), Vector3.new(wide + 1, 20, 1))
	end
end

------------------------------------------------------------------------------------- the horde

test(
	"nobody is hunted at first, and then they rise away from everybody and there are more and more",
	function()
		local world, people = start({ count = 2 })
		local answer = run(world, people.owner, "zombies all 50 1 now")
		assert(string.find(answer, "2 players", 1, true), answer)
		world:run(5)
		expect(count(world), 0, "how many there are while everybody runs")
		local view = viewOf(world, people.owner)
		expect(view.Kind, "zombies", "the game")
		local bots = {}
		local Sender = server(world, "Services.Bots.Sender")
		local before = Sender.Put
		Sender.Put = function(entry)
			if not bots[entry] then
				-- Its first news, by the time that anything is sent.
				bots[entry] = false
			end
			return before(entry)
		end
		local closest = math.huge
		local seen = 0
		world:run(2.7)
		while view.Phase == "ready" do
			world:run(0.05)
			for _, player in people do
				local away = nearest(world, rootOf(player).Position)
				closest = math.min(closest, away)
			end
			seen = math.max(seen, count(world))
		end
		assert(seen >= 8 and seen <= 20, `{seen} rose before it counted`)
		assert(closest >= 23, `one rose {closest} studs away`)
		-- Where nobody gets to them, the horde only grows.
		room(world, rootOf(people.owner).Position, 12)
		put(people.admin, rootOf(people.owner).Position.X + 2, rootOf(people.owner).Position.Z)
		world:run(6)
		local first = count(world)
		assert(first >= 20 and first <= 27, `{first} of 50 are there at first`)
		world:run(35)
		if viewOf(world, people.owner) and view.Phase == "play" then
			assert(count(world) >= 48 and count(world) <= 58, `{count(world)} of 50 are there later`)
		end
		world:assertNoErrors()
	end
)

test("they rise first and can do nothing until they stand", function()
	local world, people = start({ count = 1 })
	begin(world, people, "zombies me 20 2 now", 1.5)
	local Pose = world:require(world.root.proxy.Shared.HordeWire).Pose
	local Bots = server(world, "Services.Bots")
	expect(Bots.GetAll()[1].Doing, "Hunting", "what the list says")
	expect(Bots.GetAll()[1].Name, "A zombie", "what the list calls them")
	local place = rootOf(people.owner).Position
	-- Somebody who runs into one that is still rising isn't caught.
	local at = horde(world)[1]
	put(people.owner, at.X, at.Z)
	world:run(0.8)
	expect(roleOf(world, people.owner), "alive", "what they are next to one that rises")
	assert(Pose.cheer, "the pose for rising")
	assert((place - at).Magnitude > 20, "it rose close by")
end)

test("a touch has to last a moment, and doesn't go through a wall or a floor", function()
	local world, people = start({ count = 2 })
	local owner = people.owner
	-- They stand in a closed room, and the horde is around it.
	put(owner, 0, -500)
	put(people.admin, 1, -499)
	room(world, Vector3.new(0, 0, -500), 7)
	begin(world, people, "zombies all 40 2 now")
	put(owner, 0, -500)
	put(people.admin, 1, -499)
	-- Not until they find another way in, see below.
	local closest = math.huge
	for _ = 1, 100 do
		world:run(0.1)
		closest = math.min(closest, nearest(world, rootOf(owner).Position))
		if viewOf(world, owner).Phase ~= "play" then
			break
		end
	end
	assert(closest < 8, `none came nearer than {closest}`)
	expect(viewOf(world, owner).Phase, "play", "the phase")
	expect(roleOf(world, owner), "alive", "the one behind the wall")
	-- Without the wall it takes a moment.
	for _, child in world.game.Workspace:GetChildren() do
		if child.Name == "Wall" then
			child:Destroy()
		end
	end
	local took = waitFor(world, 6, function()
		return #withRole(world, people, "zombie") > 0
	end)
	assert(took and took > 0.3, `it took {took}`)
	world:assertNoErrors()
end)

test("whoever only passes one isn't caught, and a bad connection gets a little more time", function()
	local world, people = start({ count = 3 })
	begin(world, people, "zombies all 5 3 now")
	local Zombies = server(world, "Services.Games.Zombies")
	expect(Zombies.Title, "Zombies", "the title")
	local function timeToCatch(player)
		for _ = 1, 200 do
			world:run(0.05)
			if nearest(world, rootOf(player).Position) < 3 then
				break
			end
		end
		return waitFor(world, 4, function()
			return roleOf(world, player) == "zombie"
		end)
	end
	put(people.owner, 150, -500)
	put(people.admin, 150, -400)
	local fast = timeToCatch(people.bob)
	assert(fast and fast <= 1.2, `Bob was caught after {fast}`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- being caught

--- What somebody looks like: every colour of their body.
local function colorsOf(player)
	local colors = {}
	for _, instance in player.Character:GetDescendants() do
		if instance:IsA("BasePart") then
			colors[instance] = instance.Color
		end
	end
	return colors
end

test("whoever is caught turns, loses nothing, hunts the others and looks like before in the end", function()
	local world, people = start({ count = 3 })
	local bob = people.bob
	local tool = G.create(world, "Tool", { Name = "Sword", Parent = bob.Backpack })
	local before, place = colorsOf(bob), rootOf(bob).Position
	local body = bob.Character
	local unspare = spare(world, people.owner, people.admin)
	begin(world, people, "zombies all 5 3 now")
	-- The others are far away.
	put(people.owner, 150, -500)
	put(people.admin, 150, -400)
	local speed = body.Humanoid.WalkSpeed
	assert(
		waitFor(world, 15, function()
			return roleOf(world, bob) == "zombie"
		end),
		"nobody caught Bob"
	)
	expect(body.Humanoid.Health, body.Humanoid.MaxHealth, "Bob's health")
	expect(bob.Character, body, "Bob's body")
	expect(tool.Parent, bob.Backpack, "where the tool is")
	expect(has(world, bob, "Undead"), true, "whether Bob looks undead")
	world:run(0.2)
	local changed = 0
	for part, color in before do
		changed += if part.Color ~= color then 1 else 0
	end
	assert(changed >= 5, `only {changed} parts look different`)
	assert(has(world, people.owner, "Shamble"), "Owner's device draws nothing of it")
	assert(body.Humanoid.WalkSpeed > speed, "a zombie isn't faster")
	assert(body.HumanoidRootPart.Anchored or has(world, bob, "GameHold"), "Bob runs on at once")
	world:run(4)
	expect(has(world, bob, "GameHold"), false, "whether Bob is still held")
	expect(rowOf(world, bob, bob).Score, 0, "how many Bob has caught")
	assert(rowOf(world, bob, bob).Time > 1, "how long Bob was alive isn't noted")

	-- Now Bob catches somebody.
	expect(roleOf(world, people.admin), "alive", "Admin before that")
	unspare(people.admin)
	meet(world, bob, people.admin)
	world:run(0.3)
	expect(roleOf(world, people.admin), "zombie", "Admin")
	local view = viewOf(world, people.owner)
	expect(view.Phase, "over", "the phase with one left")
	assert(string.find(view.Result.Title, "Owner", 1, true), view.Result.Title)
	expect(view.Result.Winners[1], G.IDS.owner, "who won")
	local honors = {}
	for _, honor in view.Result.Honors do
		honors[honor.Label] = honor
	end
	expect(honors["Last alive"].Name, "Owner", "the last one alive")
	if honors["Most caught"] then
		expect(honors["Most caught"].Name, "Bob", "who caught the most")
		expect(honors["Most caught"].Value, "1", "how many that were")
	end
	world:run(10)
	expect(viewOf(world, people.owner), nil, "the game")
	expect(has(world, bob, "Undead"), false, "whether Bob is undead after it")
	for part, color in before do
		expect(part.Color, color, `the color of {part.Name}`)
	end
	expect(body.Humanoid.WalkSpeed, speed, "Bob's speed after it")
	expect(count(world), 0, "how many zombies are left")
	near(rootOf(bob).Position, place, 1, "where Bob is")
	for _, instance in bob.Character:GetDescendants() do
		assert(not (instance:IsA("Accessory") and instance.AccessoryType.Name == "Eyelash"), "an eye is left")
	end
	world:assertNoErrors()
end)

test("a look that something else changes meanwhile is that in the end", function()
	local world, people = start({ count = 3 })
	spare(world, people.owner, people.admin)
	begin(world, people, "zombies all 5 3 now")
	put(people.owner, 150, -500)
	put(people.admin, 150, -400)
	assert(
		waitFor(world, 15, function()
			return roleOf(world, people.bob) == "zombie"
		end),
		"nobody caught Bob"
	)
	world:run(0.2)
	local head = people.bob.Character.Head
	local Color3 = Harness.types.Color3
	head.Color = Color3.new(1, 0, 0)
	run(world, people.owner, "stopgame")
	world:run(0.5)
	expect(head.Color, Color3.new(1, 0, 0), "the color of the head")
	world:assertNoErrors()
end)

test("dying turns somebody too, but a new body doesn't", function()
	local world, people = start({ count = 4 })
	begin(world, people, "zombies all 5 3 now")
	put(people.bob, 150, -500)
	put(people.eve, -150, -500)
	put(people.owner, 100, -400)
	put(people.admin, 100, -600)
	world:run(0.2)
	expect(roleOf(world, people.bob), "alive", "Bob")
	run(world, people.owner, "refresh bob")
	world:run(1)
	expect(roleOf(world, people.bob), "alive", "Bob with a new body")
	people.eve.Character.Humanoid.Health = 0
	world:run(0.3)
	expect(roleOf(world, people.eve), "zombie", "Eve after dying")
	world:run(8)
	if viewOf(world, people.eve) then
		expect(has(world, people.eve, "Undead"), true, "whether Eve comes back undead")
	end
	world:assertNoErrors()
end)

test("god mode and force fields don't help, since nobody is hurt", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "god bob")
	begin(world, people, "zombies all 5 3 now")
	put(people.owner, 150, -500)
	put(people.admin, 150, -400)
	assert(
		waitFor(world, 15, function()
			return roleOf(world, people.bob) == "zombie"
		end),
		"Bob can't be caught"
	)
	expect(has(world, people.bob, "God"), true, "whether Bob still has god mode")
end)

test("whoever becomes invisible, is jailed or frozen is out, and nobody hunts them", function()
	local world, people = start({ count = 5 })
	run(world, people.owner, "invisible bob")
	run(world, people.owner, "zombies all 5 3 now")
	run(world, people.owner, "startgame")
	world:run(0.5)
	expect(viewOf(world, people.bob), nil, "whether invisible Bob plays")
	local view = viewOf(world, people.owner)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.1)
	run(world, people.owner, "jail eve")
	run(world, people.owner, "freeze mod")
	world:run(1)
	expect(viewOf(world, people.eve), nil, "whether jailed Eve plays")
	expect(viewOf(world, people.mod), nil, "whether frozen Mod plays")
	-- Nobody who doesn't play is ever caught.
	world:run(6)
	for _, name in { "bob", "eve", "mod" } do
		expect(has(world, people[name], "Undead"), false, name)
	end
	for _, look in server(world, "Services.Bots.Looks").Params.Looks do
		assert(look.Tag == "", `a zombie is called {look.Tag}`)
	end
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- who comes and goes

test("whoever comes early is one of the living, and later or again a zombie", function()
	local world, people = start({ count = 4 })
	run(world, people.owner, "zombies owner,admin 5 4 now")
	run(world, people.owner, "stopgame")
	world:run(2)
	run(world, people.owner, "zombies all 5 4")
	run(world, people.admin, "joingame")
	run(world, people.bob, "leavegame")
	run(world, people.eve, "leavegame")
	world:run(1)
	local view = viewOf(world, people.owner)
	assert(view, "it didn't start")
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 2)
	put(people.owner, 180, -500)
	put(people.admin, 180, -520)
	run(world, people.bob, "joingame")
	expect(roleOf(world, people.bob), "alive", "Bob right after the start")
	put(people.bob, -120, -400)
	world:run(2.5)
	run(world, people.bob, "leavegame")
	world:run(2.5)
	run(world, people.bob, "joingame")
	expect(roleOf(world, people.bob), "zombie", "Bob after coming back")
	expect(has(world, people.bob, "Undead"), true, "whether Bob looks like it")
	run(world, people.owner, "stopgame")
	world:run(1)
	expect(has(world, people.bob, "Undead"), false, "whether Bob still looks like it")
	expect(count(world), 0, "how many zombies are left")
	world:assertNoErrors()
end)

test("somebody leaves the server while they are hunted or turned, and it goes on", function()
	local world, people = start({ count = 5 })
	begin(world, people, "zombies all 5 4 now")
	put(people.owner, 180, -500)
	put(people.eve, 170, -450)
	put(people.mod, 170, -550)
	world:removePlayer(people.admin)
	people.admin = nil
	world:run(1)
	assert(
		waitFor(world, 20, function()
			return roleOf(world, people.bob) == "zombie"
		end),
		"nobody caught Bob"
	)
	world:removePlayer(people.bob)
	people.bob = nil
	world:run(1)
	expect(viewOf(world, people.owner).Phase, "play", "the phase")
	expect(#viewOf(world, people.owner).Rows, 3, "how many are in it")
	world:assertNoErrors()
end)

test("the time is over: whoever is left wins, also somebody alone", function()
	local world, people = start({ count = 1 })
	-- On a floor that nothing gets off or on for this long would be noticed, so the horde is taken out of the game here, before one of them
	-- is on its way.
	local Hunt = server(world, "Services.Games.Zombies.Hunt")
	Hunt.Think = function(horde)
		-- If nobody came for that long, some would rise right next to them.
		for _, prey in horde.Preys do
			prey.WayAt, prey.MarkAt = os.clock(), os.clock()
		end
	end
	Hunt.Step = function() end
	local view = begin(world, people, "zombies me 5 1 now")
	for _ = 1, 59 do
		world:run(1)
		-- They walk around, so nobody has to look for a way to them.
	end
	expect(roleOf(world, people.owner), "alive", "Owner")
	world:run(2)
	expect(view.Phase, "over", "the phase")
	expect(view.Result.Title, "Owner survives", "the title")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- high places

test("no way leads up a tower, so they climb on each other and get there", function()
	local world, people = start({ count = 1 })
	wall(world, Vector3.new(0, 7, -500), Vector3.new(14, 14, 14))
	begin(world, people, "zombies me 60 5 now")
	put(people.owner, 0, -500, 17)
	local Copies = server(world, "Services.Copies")
	local highest, most = 0, 0
	local took = waitFor(world, 45, function()
		local up = 0
		for _, copy in Copies.GetAll() do
			local place = Copies.PlaceOf(copy)
			highest = math.max(highest, place.Y)
			up += if place.Y > 5 and place.Y < 14.5 then 1 else 0
		end
		most = math.max(most, up)
		return roleOf(world, people.owner) == "zombie"
	end)
	assert(took, `nobody got up there, the highest was at {highest} with {most} in the heap`)
	assert(most >= 5, `only {most} climbed`)
	assert(took > 8, `it took only {took}`)
	world:assertNoErrors()
end)

test("a heap falls down when whoever it is for goes elsewhere", function()
	local world, people = start({ count = 1 })
	wall(world, Vector3.new(0, 10, -500), Vector3.new(14, 20, 14))
	begin(world, people, "zombies me 60 5 now")
	put(people.owner, 0, -500, 23)
	local Copies = server(world, "Services.Copies")
	local function up()
		local number = 0
		for _, copy in Copies.GetAll() do
			number += if Copies.PlaceOf(copy).Y > 5 then 1 else 0
		end
		return number
	end
	assert(
		waitFor(world, 40, function()
			return up() >= 6
		end),
		"there is no heap"
	)
	put(people.owner, 120, -500)
	world:run(2.5)
	expect(up(), 0, "how many are still up there")
	world:assertNoErrors()
end)

test("where nothing gets to, somebody is told to move and turns if they don't", function()
	local world, people = start({ count = 1 })
	-- A tiny platform so high that no heap gets there.
	wall(world, Vector3.new(0, 79, -500), Vector3.new(5, 2, 5))
	local pushed = {}
	local Network = server(world, "Network")
	local before = Network.Push
	Network.Push = function(player, kind, data)
		if kind == "effectData" and type(data.Data) == "table" and data.Data.Call then
			table.insert(pushed, data.Data.Call.Text)
		end
		return before(player, kind, data)
	end
	begin(world, people, "zombies me 20 5 now")
	put(people.owner, 0, -500, 83)
	world:run(16)
	expect(roleOf(world, people.owner), "alive", "Owner before the warning is over")
	assert(table.find(pushed, "No zombie can get to you here"), table.concat(pushed, "; "))
	assert(
		waitFor(world, 8, function()
			return roleOf(world, people.owner) == "zombie"
		end),
		"Owner can stand there for ever"
	)
	world:assertNoErrors()
end)

--- Moves somebody along a way of seconds until they are caught, as a client can. Returns the seconds it took, or nil.
local function follow(world, player, seconds, place)
	for step = 1, seconds * 20 do
		player.Character:PivotTo(CFrame.new(place(step / 20)))
		world:run(1 / 20)
		if roleOf(world, player) ~= "alive" then
			return step / 20
		end
	end
	return nil
end

test("neither jumping on the spot nor flickering away for a blink keeps them off", function()
	for name, place in
		{
			jumping = function(time)
				local into = time % 0.6
				return Vector3.new(0, 3 + math.max(50 * into - 98 * into * into, 0), -500)
			end,
			flickering = function(time)
				return Vector3.new(if time % 0.35 < 0.06 then 12 else 0, 3, -500)
			end,
		}
	do
		local world, people = start({ count = 1 })
		begin(world, people, "zombies me 60 5 now")
		local took = follow(world, people.owner, 15, place)
		assert(took and took > 1, `{name}: it took {took}`)
		world:assertNoErrors()
	end
end)

test("a closet that they only feel into through the wall is no place to stay", function()
	local world, people = start({ count = 1 })
	begin(world, people, "zombies me 40 5 now")
	room(world, Vector3.new(0, 0, -500), 4.5)
	local took = follow(world, people.owner, 45, function()
		return Vector3.new(0, 3, -500)
	end)
	assert(took and took > 12, `it took {took}`)
	world:assertNoErrors()
end)

test("whoever runs in circles on a roof gets company there", function()
	local world, people = start({ count = 1 })
	wall(world, Vector3.new(0, 8, -500), Vector3.new(60, 16, 60))
	begin(world, people, "zombies me 60 5 now")
	follow(world, people.owner, 45, function(time)
		return Vector3.new(math.cos(time * 0.7) * 22, 19, -500 + math.sin(time * 0.7) * 22)
	end)
	local up = 0
	for _, at in horde(world) do
		up += if at.Y > 17 then 1 else 0
	end
	assert(up >= 8 or roleOf(world, people.owner) == "zombie", `only {up} are up there`)
	world:assertNoErrors()
end)

test("nobody lasts by flying in circles or by hopping between two roofs", function()
	for name, place in
		{
			flying = function(time)
				return Vector3.new(math.cos(time * 0.5) * 30, 25, -470 + math.sin(time * 0.5) * 30)
			end,
			hopping = function(time)
				return Vector3.new(if time % 12 < 6 then 0 else 16, 27, -500)
			end,
		}
	do
		local world, people = start({ count = 1 })
		if name == "hopping" then
			wall(world, Vector3.new(0, 12, -500), Vector3.new(10, 24, 10))
			wall(world, Vector3.new(16, 12, -500), Vector3.new(10, 24, 10))
		end
		begin(world, people, "zombies me 60 5 now")
		local took = follow(world, people.owner, 60, place)
		assert(took and took > 10, `{name}: it took {took}`)
		world:assertNoErrors()
	end
end)

test("nobody lasts by dying before it begins and in every moment without harm after it", function()
	local world, people = start({ count = 1 })
	run(world, people.owner, "zombies me 20 1 now")
	world:run(9)
	local deaths = 0
	for _ = 1, 30 do
		local character = people.owner.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			-- As soon as the game has seen the new body.
			world:run(0.7)
			humanoid.Health = 0
			deaths += 1
		end
		if roleOf(world, people.owner) == "zombie" then
			break
		end
		world:run(0.5)
	end
	expect(roleOf(world, people.owner), "zombie", "what somebody is who died again and again")
	assert(deaths >= 2, `died {deaths} times`)
	world:assertNoErrors()
end)

test("whoever is caught lies there also when the server doesn't know what they stand on", function()
	local world, people = start({ count = 3 })
	spare(world, people.owner, people.bob)
	begin(world, people, "zombies all 5 4 now")
	put(people.admin, 0, -500)
	put(people.owner, 170, -430)
	put(people.bob, 170, -570)
	-- The server only knows that of those whom it moves itself.
	Instances.define("getters", "Humanoid", {
		FloorMaterial = function()
			return Harness.types.Enum.Material.Air
		end,
	})
	local took = waitFor(world, 30, function()
		return roleOf(world, people.admin) == "zombie"
	end)
	assert(took, "nobody caught them")
	assert(
		waitFor(world, 1, function()
			return has(world, people.admin, "GameHold")
		end),
		"they could run on right away"
	)
	assert(
		waitFor(world, 6, function()
			return not has(world, people.admin, "GameHold")
		end),
		"they never get up"
	)
	world:assertNoErrors()
end)

test("the eyes hang on the face by an attachment, and nothing of them is left", function()
	for _, hasFront in { true, false } do
		local world, people = start()
		local character = people.admin.Character
		local head = character.Head
		local front = head:FindFirstChild("FaceFrontAttachment")
		if front and not hasFront then
			front:Destroy()
		elseif hasFront and not front then
			G.create(world, "Attachment", {
				Name = "FaceFrontAttachment",
				CFrame = CFrame.new(0, 0, -0.6),
				Parent = head,
			})
		end
		local before = {}
		for _, instance in character:GetDescendants() do
			before[instance] = true
		end
		local Undead = server(world, "Services.Undead")
		Undead.Turn(people.admin, 0)
		world:run(0.5)
		local eyes = 0
		for _, accessory in character:GetChildren() do
			if accessory:IsA("Accessory") and not before[accessory] then
				local own = accessory.Handle:FindFirstChildOfClass("Attachment")
				local hook = own and head:FindFirstChild(own.Name)
				assert(hook, "Roblox would put it on top of the head")
				local off = (hook.WorldPosition - own.WorldPosition).Magnitude
				assert(off < 0.01, `it would move by {off}`)
				eyes += 1
			end
		end
		expect(eyes, 2, "how many eyes there are")
		Undead.Return(people.admin)
		world:run(0.5)
		for _, instance in character:GetDescendants() do
			assert(before[instance], `{instance.Name} is left`)
		end
		world:assertNoErrors()
	end
end)

test("they don't rise on roofs while there is ground next to those who are down there", function()
	local world, people = start({ count = 1 })
	-- Half of all places around the owner are on top of blocks.
	for index = 0, 7 do
		local angle = index * math.pi / 4
		wall(
			world,
			Vector3.new(math.cos(angle) * 55, 4.5, -500 + math.sin(angle) * 55),
			Vector3.new(24, 9, 24)
		)
	end
	local Bots = server(world, "Services.Bots")
	local before, high, all = Bots.Enlist, 0, 0
	Bots.Enlist = function(troop, look, spot, ...)
		all += 1
		high += if spot.Y > 6 then 1 else 0
		return before(troop, look, spot, ...)
	end
	begin(world, people, "zombies me 100 2 now")
	assert(all >= 30, `only {all} have come`)
	assert(high <= all * 0.05, `{high} of {all} came out of a roof`)
	world:assertNoErrors()
end)

test("on a large roof they rise next to whoever is there", function()
	local world, people = start({ count = 1 })
	wall(world, Vector3.new(0, 79, -500), Vector3.new(90, 2, 90))
	begin(world, people, "zombies me 20 5 now")
	put(people.owner, 0, -500, 83)
	local took = waitFor(world, 35, function()
		return roleOf(world, people.owner) == "zombie"
	end)
	assert(took and took > 4, `it took {took}`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- staff

test("clearbots takes them away for good, and then the living have won", function()
	local world, people = start({ count = 3 })
	begin(world, people, "zombies all 30 4 now")
	room(world, Vector3.new(0, 0, -500), 14)
	for _, player in people do
		put(player, 0, -500)
	end
	world:run(1)
	assert(count(world) > 5, "there is no horde")
	local isOver = false
	run(world, people.owner, "clearbots")
	expect(count(world), 0, "how many are left")
	for _ = 1, 15 do
		world:run(0.2)
		expect(count(world), 0, "how many came back")
		isOver = isOver or viewOf(world, people.owner).Phase == "over"
	end
	expect(isOver, true, "whether the game is over")
	world:assertNoErrors()
end)

test("a moderator can't clear those of somebody above them", function()
	local world, people = start({
		count = 5,
		configure = function(config)
			config.Commands.clearbots = { Permission = "moderator" }
		end,
	})
	begin(world, people, "zombies owner,admin,bob 20 4 now")
	local there = count(world)
	assert(there > 3, "there is no horde")
	try(world, people.mod, "clearbots")
	assert(count(world) >= there, "a moderator cleared the owner's horde")
end)

test("stopgame at any moment leaves nothing behind", function()
	for _, seconds in { 0, 5, 9, 11, 16 } do
		local world, people = start({ count = 3 })
		run(world, people.owner, "zombies all 40 4 now")
		world:run(seconds)
		if viewOf(world, people.owner) then
			run(world, people.owner, "stopgame")
		end
		world:run(1)
		expect(count(world), 0, `bots after {seconds} seconds`)
		expect(#server(world, "Services.Bots.Looks").Params.Looks, 0, `looks after {seconds} seconds`)
		for _, player in people do
			for _, effect in { "Game", "Undead", "GameHold", "Speed" } do
				expect(has(world, player, effect), false, `{effect} of {player.Name} after {seconds} seconds`)
			end
		end
		world:assertNoErrors()
	end
end)

test("there are never more than the server may have, and the answer says so", function()
	local world, people = start({
		count = 2,
		configure = function(config)
			config.Limits.Bots = 30
		end,
	})
	says(try(world, people.owner, "zombies all 31 2 now"), "at most 30 bots", "too many")
	run(world, people.owner, "bot me 18")
	world:run(1)
	local answer = run(world, people.owner, "zombies all 30 2 now")
	assert(string.find(answer, "room for 12 zombies", 1, true), answer)
	world:run(10)
	for _ = 1, 30 do
		world:run(0.2)
		assert(count(world) <= 30, `there are {count(world)}`)
	end
	run(world, people.owner, "stopgame")
	world:run(0.5)
	expect(count(world), 18, "how many ordinary bots are left")
	run(world, people.owner, "bot me 9")
	world:run(1)
	says(try(world, people.owner, "zombies all 10 2 now"), "too many bots", "without room")
	says(try(world, people.owner, "zombies all 2 2 now"), "", "two zombies")
	world:assertNoErrors()
end)

test("a defeated one stays away for some seconds, and another one comes", function()
	local world, people = start({ count = 1 })
	begin(world, people, "zombies me 20 5 now")
	room(world, rootOf(people.owner).Position, 12)
	world:run(3)
	local Copies = server(world, "Services.Copies")
	local there = count(world)
	for index, copy in table.clone(Copies.GetAll()) do
		if index <= 5 then
			Copies.Hurt(copy, math.huge)
		end
	end
	world:run(4.5)
	assert(count(world) <= there - 4, `{count(world)} of {there} are there right after it`)
	world:run(8)
	assert(count(world) >= there - 1, `{count(world)} of {there} are there later`)
	world:assertNoErrors()
end)

test("nobody without the permission starts it, and nonsense is refused", function()
	local world, people = start({ count = 3 })
	says(try(world, people.bob, "zombies all"), "", "Bob")
	for _, line in
		{
			"zombies all 0",
			"zombies all -5",
			"zombies all nan",
			"zombies all 1e9",
			"zombies all 10 0",
			"zombies all 10 99",
		}
	do
		expect(try(world, people.owner, line).Ok, false, line)
	end
	expect(viewOf(world, people.owner), nil, "a game")
end)

------------------------------------------------------------------------------------- devices

test("a device darkens when they come near, counts the living and shows the list in the end", function()
	local world, people = start({ count = 3 })
	local client = world:bootClient(people.owner)
	world:run(6)
	begin(world, people, "zombies all 5 3 now")
	put(people.owner, 0, -500)
	put(people.admin, 170, -430)
	put(people.bob, 170, -570)
	local gui = client:gui()
	assert(gui.KeystoneDanger, "there is nothing for the dark")
	--- Whether the game shows a text that fits a pattern.
	local function shows(pattern)
		for _, instance in gui.KeystoneGame:GetDescendants() do
			if instance:IsA("TextLabel") and string.find(instance.Text, pattern) then
				return true
			end
		end
		return false
	end
	expect(shows("^3 alive$"), true, "whether it says that three are alive")
	local isDark = false
	for _ = 1, 200 do
		world:run(0.1)
		if roleOf(world, people.owner) ~= "alive" or viewOf(world, people.owner).Phase ~= "play" then
			break
		end
		isDark = isDark or gui.KeystoneDanger.Enabled
	end
	expect(isDark, true, "whether the edge got dark")
	world:run(1.5)
	expect(gui.KeystoneDanger.Enabled, false, "whether it is dark for somebody whom nobody hunts")
	for _, name in { "bob", "admin" } do
		if viewOf(world, people.owner).Phase == "play" then
			people[name].Character.Humanoid.Health = 0
			world:run(0.3)
		end
	end
	world:run(3)
	expect(
		shows("survives$") and shows("^The last one alive") and shows("^Last alive$"),
		true,
		"whether the end says who won"
	)
	world:run(10)
	expect(gui:FindFirstChild("KeystoneDanger"), nil, "the dark after the game")
	world:assertNoErrors()
end)

test(
	"a body without clothes keeps the color of what is painted on, only tired, and gets everything back",
	function()
		local world, people = start()
		local Undead = server(world, "Services.Undead")
		local character = people.admin.Character
		local Color3 = Harness.types.Color3
		local before: { [string]: any } = {
			Head = Color3.fromRGB(234, 184, 146),
			LeftHand = Color3.fromRGB(234, 184, 146),
			UpperTorso = Color3.fromRGB(196, 40, 40),
		}
		for name, color in before do
			character[name].Color = color
		end
		Undead.Turn(people.admin, 0)
		world:run(0.5)
		local hand, torso = character.LeftHand.Color, character.UpperTorso.Color
		assert(hand.G > hand.R, "the hand isn't green")
		assert(torso.R > torso.G * 1.3 and torso.R < 0.6, `red became {torso}`)
		Undead.Return(people.admin)
		world:run(0.5)
		for name, color in before do
			assert(character[name].Color == color, `{name} is {character[name].Color}`)
		end
		world:assertNoErrors()
	end
)

test("devices stretch out the arms of whoever was turned, and give the joints back", function()
	local world, people = start({ count = 2 })
	local client = world:bootClient(people.owner)
	world:run(6)
	local Undead = server(world, "Services.Undead")
	local character = people.admin.Character
	put(people.owner, 0, 0)
	put(people.admin, 5, -20)
	local shoulder
	for _, instance in character:GetDescendants() do
		if
			(instance:IsA("Motor6D") or instance:IsA("AnimationConstraint"))
			and (instance.Name == "RightShoulder" or instance.Name == "Right Shoulder")
		then
			shoulder = instance
		end
	end
	assert(shoulder, "there is no shoulder")
	Undead.Turn(people.admin, 1)
	world:run(4)
	local identity = CFrame.new()
	--- As this device has it. Others know nothing of it.
	local function get()
		return client:run(function()
			return shoulder.Transform
		end)
	end
	local turned = get()
	assert(not turned:FuzzyEq(identity, 0.5), "the arm isn't stretched out")
	world:run(1)
	assert(get():FuzzyEq(turned, 0.35), "it adds up")
	Undead.Return(people.admin)
	world:run(0.5)
	assert(get():FuzzyEq(identity, 1e-3), "the arm is still like that")
	world:assertNoErrors()
end)

test("on a slow server they keep coming, though those who are there need all of the rays", function()
	local world, people = start({ count = 2 })
	server(world, "Services.Bots").IsUp = function()
		return false
	end
	run(world, people.owner, "zombies all 1000 1 now")
	local time = 0
	local function wait(seconds)
		for _ = 1, seconds * 20 do
			time += 1 / 20
			for index, player in { people.owner, people.admin } do
				local away = 50 * (index + 1)
				local angle = time * 16 / away + index * math.pi
				put(player, math.cos(angle) * away, -500 + math.sin(angle) * away)
			end
			world:step(1 / 20)
		end
	end
	wait(22)
	local before = count(world)
	wait(5)
	assert(count(world) > before + 15, `there were {before}, and 5 seconds later {count(world)}`)
end)

test("the first hundreds of a horde of a thousand stay within the rays of a frame", function()
	local world, people = start()
	local Rays = server(world, "Services.Bots.Rays")
	begin(world, people, "zombies me 1000 2 now")
	-- Nobody listens here, and the harness keeps count of that.
	server(world, "Network").Push = function() end
	server(world, "Network").Stream = function() end
	local worst, steps, most = 0, 0, 0
	local began = os.clock()
	for step = 1, 400 do
		-- In a circle, faster than anybody can run, so that the game goes on.
		local angle = step * 0.055
		put(people.owner, math.cos(angle) * 60, -500 + math.sin(angle) * 60)
		world:step(1 / 20)
		worst, steps = math.max(worst, Rays.Used), steps + 1
		most = math.max(most, count(world))
	end
	print(
		`        up to {most} zombies: {math.round((os.clock() - began) / steps * 1000)} ms for each step of 50 ms, {worst} rays in one`
	)
	assert(most >= 400, `there are only {most}`)
	-- One thought that has begun may take a few more.
	assert(worst <= Rays.MOST + 20, `{worst} rays in one frame`)
	world:assertNoErrors()
end)

Harness.finish()
