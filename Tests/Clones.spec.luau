--[[
	;clone and ;clearclones, run through the real server: that clones stay, where they stand, how many there can be, who can
	take them away, and that nothing is left of them. What tools do to them is in PowerTools.spec.luau.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, SECOND, BOB, ANN = 1, 2, 3, 30, 31

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} should be {expected}, not {actual}`, 2)
	end
end

local function create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent or world.game.Workspace
	return instance
end

local function block(world, position, size, more)
	local properties = { Name = "Block", Anchored = true, Size = size, Position = position }
	for name, value in more or {} do
		properties[name] = value
	end
	return create(world, "Part", properties)
end

--- A server with a wide floor whose top is at height 0. Bob looks to the north, which is -Z, and nobody is near him.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		maxPlayers = options.maxPlayers,
		hidden = options.hidden,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			config.Limits.Clones = options.most or config.Limits.Clones
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN, SECOND }
				end
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	local spawn = world.game.Workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn then
		spawn.Position = Vector3.new(0, 0.5, 600)
	end
	local floor = block(world, Vector3.new(0, -1, 0), options.floor or Vector3.new(2000, 2, 2000))
	world:bootServer()
	world:run(0.5)
	local people = {
		owner = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		admin = world:addPlayer({ Name = "Adam", UserId = ADMIN }),
		second = world:addPlayer({ Name = "Sven", UserId = SECOND }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB, DisplayName = "Bobby" }),
		ann = world:addPlayer({ Name = "Ann", UserId = ANN }),
	}
	world:run(1)
	for index, name in { "owner", "admin", "second", "ann" } do
		people[name].Character:PivotTo(CFrame.new(index * 20 - 50, 3, 300))
	end
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	return world, people, floor
end

local function server(world, path)
	return world:require(Harness.find(world.game.ServerScriptService.Keystone, "Server", path))
end

local function try(world, player, text)
	local folder = world.game.ReplicatedStorage:FindFirstChild("Keystone")
		or server(world, "Network").GetFolder()
	local response =
		world:invokeRemote(player, folder:FindFirstChild(Harness.nameOf(world, "Request")), "run", text)
	return response.Results[#response.Results]
end

local function run(world, player, text, expected)
	local last = try(world, player, text)
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	if expected then
		expect(last.Message, expected, `the answer to "{text}"`)
	end
	return last.Message
end

local function refuse(world, player, text, words)
	local last = try(world, player, text)
	assert(not last.Ok, `"{text}" worked: {last.Message}`)
	assert(string.find(last.Message, words, 1, true), `"{text}" answered "{last.Message}"`)
end

--- Whether somebody was told something apart from the answer.
local function wasTold(world, name, words)
	for _, entry in world.traffic do
		if entry.player == name and entry.arguments[1] == "toast" then
			if string.find(entry.arguments[2].Text, words, 1, true) then
				return true
			end
		end
	end
	return false
end

--- Starts making clones without waiting for them. Returns what tells how many there are and why it isn't more, once that is
--- known.
local function begin(world, player, count, level)
	local Clones = server(world, "Clones")
	local made, problem = nil, nil
	world.scheduler:spawn(world.test, function()
		made, problem = Clones.Make(player, count, { Level = level or 1000, MakerId = OWNER })
	end)
	world:flush()
	return function()
		return made, problem
	end
end

local function clones(world)
	local list = {}
	for _, child in world.game.Workspace:GetChildren() do
		if child.Name == Harness.nameOf(world, "KeystoneCopy") then
			table.insert(list, child)
		end
	end
	return list
end

local function flat(a, b)
	return ((a - b) * Vector3.new(1, 0, 1)).Magnitude
end

--- Checks that everybody in a list stands on the ground and that nobody stands in anybody.
local function isTidy(world, list, height)
	for index, clone in list do
		local place = clone.HumanoidRootPart.Position
		assert(clone.HumanoidRootPart.Anchored, "one isn't anchored")
		assert(math.abs(place.Y - 3 - (height or 0)) < 0.05, `one stands at {place}`)
		for other = index + 1, #list do
			local away = flat(place, list[other].HumanoidRootPart.Position)
			assert(away > 3, `two stand {away} studs from each other, at {place}`)
		end
		for _, player in world.game.Players:GetPlayers() do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			assert(not root or flat(place, root.Position) > 3, `one stands in {player.Name}, at {place}`)
		end
	end
end

--- How many threads wait on something. It is the fewest of a few moments, because the server rereads its saved data now and
--- then, and a thread that is in the middle of that is gone a moment later. One that never ends is in all of them.
local function threads(world)
	local fewest = math.huge
	for _ = 1, 8 do
		local count = 0
		for thread in world.scheduler.waiting do
			count += if debug.traceback(thread) ~= "" then 1 else 0
		end
		fewest = math.min(fewest, count)
		world:run(1)
	end
	return fewest
end

------------------------------------------------------------------------------------------- staying

test("clones stay for hours while people die, respawn and leave, and nothing grows", function()
	local world, people = start()
	run(
		world,
		people.admin,
		"clone bob",
		"Made a dancing clone of Bobby. It stays until you use clearclones."
	)
	run(
		world,
		people.admin,
		"clone bob 11",
		"Made 11 dancing clones of Bobby. They stay until you use clearclones."
	)
	local group = clones(world)
	expect(#group, 12, "the number of clones")
	isTidy(world, group)
	for _, clone in group do
		expect(#clone.Humanoid.Animator:GetPlayingAnimationTracks(), 1, "how many dances one does")
		expect(clone.Humanoid.EvaluateStateMachine, false, "whether it tries to walk")
		for _, instance in clone:GetDescendants() do
			assert(not instance:IsA("LuaSourceContainer"), "one has a script")
			if instance:IsA("BasePart") then
				assert(
					not (instance.CanCollide or instance.CanTouch or instance.CanQuery),
					`{instance.Name} can be touched`
				)
			end
		end
	end
	local function where()
		local places = {}
		for index, clone in group do
			places[index] = clone.HumanoidRootPart.Position
		end
		return places
	end
	local before = where()

	run(world, people.owner, "refresh bob && respawn bob && kill bob")
	world:run(8)
	run(world, people.owner, "invisible bob && visible bob && hearts bob && clearfx all && refresh all")
	world:removePlayer(people.bob)
	world:removePlayer(people.admin)
	world:run(20)
	local waiting, instances = threads(world), #world.game.Workspace:GetDescendants()
	for _ = 1, 60 do
		world:step(60)
	end
	expect(#clones(world), 12, "the number after an hour")
	expect(threads(world), waiting, "the threads after an hour")
	expect(#world.game.Workspace:GetDescendants(), instances, "the instances after an hour")
	for index, place in where() do
		assert((place - before[index]).Magnitude < 0.01, "one has moved")
	end
	world:assertNoErrors({ allowWarnings = true })
end)

test("a clone that has a time goes when it is over, and only that one", function()
	local world, people = start()
	run(world, people.owner, "clone bob 1 5m", "Made a dancing clone of Bobby for 5 minutes.")
	run(world, people.owner, "clone bob 2 perm")
	world:run(298)
	expect(#clones(world), 3, "the number before 5 minutes")
	world:run(4)
	expect(#clones(world), 2, "the number after 5 minutes")
	refuse(world, people.owner, "clone bob 1 2s", "can't be shorter than 5 seconds")
	-- The time of one that was taken away isn't waited for.
	world:run(5)
	local waiting = threads(world)
	run(world, people.owner, "clone bob 5 1h && clearclones")
	world:run(1)
	expect(threads(world), waiting, "the threads that wait")
	world:assertNoErrors()
end)

test("whoever types a time where the number goes is told how to give one", function()
	local world, people = start()
	local advice = "For a time, write it after how many, as in clone bob 1 5m."
	refuse(world, people.owner, "clone bob 300", advice)
	refuse(world, people.owner, "clone bob 60", `There can be at most 50 clones in this server. {advice}`)
	refuse(world, people.owner, "clone bob 5m", advice)
	refuse(world, people.owner, "clone bob 0", "can't be lower than 1")
	refuse(world, people.owner, "clone bob 1.5", "whole number")
	refuse(world, people.owner, "clone bob nan", "needs a number")
	refuse(world, people.owner, "clone bob 1e9", "needs a number")
	expect(#clones(world), 0, "the number of clones")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- where

test("clones stand beside and behind whom they look like and look the same way", function()
	local world, people = start()
	people.bob.Character:PivotTo(CFrame.new(100, 3, 50) * CFrame.Angles(0, math.rad(90), 0))
	run(world, people.owner, "clone bob 12")
	local bob = people.bob.Character.HumanoidRootPart.CFrame
	local group = clones(world)
	isTidy(world, group)
	for _, clone in group do
		local frame = bob:ToObjectSpace(clone.HumanoidRootPart.CFrame)
		assert(frame.Position.Z > -0.1, `one stands in front of him, at {frame.Position}`)
		assert(frame.Position.Magnitude < 22, `one is far away, at {frame.Position}`)
		assert(frame.LookVector:Dot(-Vector3.zAxis) > 0.99, "one looks another way")
	end
	-- He has gone a few steps and turned around. More of him join the group instead of starting another.
	people.bob.Character:PivotTo(CFrame.new(97, 3, 51))
	run(world, people.owner, "clone bob 12")
	isTidy(world, clones(world))
	local facing = nil
	for _, clone in clones(world) do
		facing = facing or clone.HumanoidRootPart.CFrame.LookVector
		assert(facing:Dot(clone.HumanoidRootPart.CFrame.LookVector) > 0.99, "one looks another way")
	end
	-- Giants need more room.
	run(world, people.owner, "clearclones")
	run(world, people.owner, "size bob 3 && clone bob 3")
	for index, clone in clones(world) do
		for other = index + 1, 3 do
			local away = flat(clone.HumanoidRootPart.Position, clones(world)[other].HumanoidRootPart.Position)
			assert(away > 11, `two giants stand {away} studs from each other`)
		end
	end
	world:assertNoErrors()
end)

test("none stands in a wall, behind one, over a cliff, in the air or in anybody", function()
	-- An island of 30 by 30 studs, with a wall behind him, a crate and somebody else next to him.
	local world, people = start({ floor = Vector3.new(30, 2, 30) })
	block(world, Vector3.new(0, 6, 9), Vector3.new(30, 12, 1))
	block(world, Vector3.new(4, 4, 0), Vector3.new(4, 8, 4))
	people.ann.Character:PivotTo(CFrame.new(-4, 3, 0))
	for _, name in { "owner", "admin", "second" } do
		people[name].Character.HumanoidRootPart.Anchored = true
	end
	-- He is in the air.
	people.bob.Character:PivotTo(CFrame.new(0, 30, 0))
	run(world, people.owner, "clone bob 20")
	local group = clones(world)
	expect(#group, 20, "the number of clones")
	isTidy(world, group)
	for _, clone in group do
		local place = clone.HumanoidRootPart.Position
		assert(math.abs(place.X) <= 15 and place.Z >= -15, `one is over the edge, at {place}`)
		assert(place.Z < 7.5, `one is in the wall or behind it, at {place}`)
		assert(
			math.abs(place.X - 4) > 2.5 or math.abs(place.Z) > 2.5,
			`one is in the crate or on it, at {place}`
		)
	end
	-- The rest finds no room, and that is said.
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	local answer = run(world, people.owner, "clone bob 30")
	local count = #clones(world) - 20
	assert(count > 0 and count < 30, `{count} more found room`)
	isTidy(world, clones(world))
	expect(
		answer,
		`Made {count} dancing clones of Bobby. They stay until you use clearclones.`,
		"what is said about those that found some"
	)
	assert(
		wasTold(world, "Olga", "There is no more room on the ground near Bobby."),
		"nobody says why it isn't 30"
	)
	refuse(world, people.owner, "clone bob", "There is no room on the ground near Bobby.")

	-- Nothing at all below him.
	people.bob.Character:PivotTo(CFrame.new(500, 3, 500))
	refuse(world, people.owner, "clone bob 3", "There is no room on the ground near Bobby.")
	expect(server(world, "Clones").Count(), #clones(world), "the places that are taken")
	world:assertNoErrors()
end)

test("none stands beyond a gap, and a small platform is given up on soon", function()
	local world, people = start({ floor = Vector3.new(12, 2, 12) })
	-- As high as his platform, 14 studs away from it.
	block(world, Vector3.new(0, -1, 50), Vector3.new(60, 2, 60))
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	people.bob.Character.HumanoidRootPart.Anchored = true
	local Formation = server(world, "Formation")
	local next, looks = Formation.Next, 0
	Formation.Next = function(formation, pace)
		return next(formation, function()
			looks += 1
			pace()
		end)
	end
	run(world, people.owner, "clone bob 30")
	local group = clones(world)
	assert(#group > 0 and #group < 30, `{#group} found room`)
	isTidy(world, group)
	for _, clone in group do
		local place = clone.HumanoidRootPart.Position
		assert(math.abs(place.X) <= 6 and math.abs(place.Z) <= 6, `one is beyond the gap, at {place}`)
	end
	assert(looks < 300, `{looks} places were looked at`)
	world:assertNoErrors()
end)

test("they walk up stairs and slopes, but not on water, lava or another floor", function()
	local world, people = start()
	block(world, Vector3.new(0, 14, 0), Vector3.new(200, 1, 200))
	block(
		world,
		Vector3.new(30, 0.05, 0),
		Vector3.new(40, 0.1, 200),
		{ Material = Enum.Material.CrackedLava }
	)
	for step = 1, 4 do
		block(world, Vector3.new(0, step / 2, 6 + step * 4), Vector3.new(200, step, 4))
	end
	run(world, people.owner, "clone bob 40")
	local highest = 0
	for _, clone in clones(world) do
		local place = clone.HumanoidRootPart.Position
		highest = math.max(highest, place.Y - 3)
		assert(place.Y < 8, `one is on the floor above, at {place}`)
		assert(place.Z > 7.9 or place.X < 10 or place.X > 50, `one is in lava, at {place}`)
	end
	expect(highest, 4, "how high the highest stands")
	expect(#clones(world), 40, "the number of clones")
	world:assertNoErrors()
end)

test("a clone of somebody invisible is refused, and one that was there says nothing about them", function()
	local world, people = start()
	run(world, people.owner, "clone bob")
	run(world, people.owner, "invisible bob")
	refuse(world, people.owner, "clone bob 2", "Bobby is invisible, and this would show where.")
	expect(#clones(world), 1, "the number of clones")
	-- Not even the gap in a group does.
	people.bob.Character:PivotTo(CFrame.new(-30, 3, 296))
	run(world, people.owner, "clone me 12")
	local own = people.owner.Character.HumanoidRootPart
	people.bob.Character:PivotTo(CFrame.new(700, 3, 700))
	run(world, people.owner, "clearclones me && clone me 12")
	local places = {}
	for _, clone in clones(world) do
		places[clone.HumanoidRootPart.Position.X * 1000 + clone.HumanoidRootPart.Position.Z] = true
	end
	assert(own)
	run(world, people.owner, "clearclones me")
	people.bob.Character:PivotTo(CFrame.new(-34, 3, 300))
	run(world, people.owner, "clone me 12")
	for _, clone in clones(world) do
		assert(
			places[clone.HumanoidRootPart.Position.X * 1000 + clone.HumanoidRootPart.Position.Z],
			"somebody invisible is left room"
		)
	end
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- how many

test(
	"a full server says so, fewer than asked is said too, and everybody gets one before somebody gets two",
	function()
		local world, people = start({ most = 12 })
		run(
			world,
			people.owner,
			"clone all 3",
			"Made 12 dancing clones of 5 players. They stay until you use clearclones."
		)
		expect(#clones(world), 12, "the number of clones")
		local said = "There is only room for 12 clones in this server, so it is 12 instead of 15."
		assert(wasTold(world, "Olga", said), "nobody says that it is fewer")
		local counts = {}
		for _, copy in server(world, "Services.Copies").GetAll() do
			counts[copy.Name] = (counts[copy.Name] or 0) + 1
		end
		for name, count in counts do
			assert(count == 2 or count == 3, `there are {count} of {name}`)
		end
		refuse(
			world,
			people.owner,
			"clone bob",
			"There are 12 clones in this server already, which is the most. Make room with clearclones."
		)
		run(world, people.owner, "clearclones bob")
		run(world, people.owner, "clone bob 2")
		isTidy(world, clones(world))
		world:assertNoErrors()
	end
)

test("a failed avatar is said and takes no room, and one is asked for once", function()
	local world, people = start({ most = 10 })
	world.failing["Players.CreateHumanoidModelFromDescriptionAsync"] = true
	refuse(world, people.owner, "clone all 2", "The avatar of 5 players could not be copied.")
	expect(server(world, "Clones").Count(), 0, "the places that are taken")
	world.failing["Players.CreateHumanoidModelFromDescriptionAsync"] = nil
	world:clearErrors()
	local Copies = server(world, "Services.Copies")
	local build, asked = Copies.Build, 0
	Copies.Build = function(...)
		asked += 1
		return build(...)
	end
	run(world, people.owner, "clone bob 10")
	expect(asked, 1, "how often Roblox is asked for the avatar")
	world:assertNoErrors()
end)

test("scripts of the experience can change each clone and bot before it is in the world", function()
	local world, people = start()
	local api = world:require(world.game.ServerScriptService.Keystone.API)
	local told = {}
	api.OnCopy(function()
		error("a script that is broken")
	end)
	api.OnCopy(function(player, body)
		table.insert(told, { Player = player, InWorld = body.Parent ~= nil })
		local hat = create(world, "Part", { Name = "Hat", CanCollide = true, CanQuery = true, Parent = body })
		hat:SetAttribute("Mine", true)
		body:AddTag("Walker")
	end)
	run(world, people.owner, "clone bob 2")
	run(world, people.owner, "bot bob 1")
	world:run(2)
	assert(#told >= 2, `it was told of {#told}`)
	for _, one in told do
		expect(one.Player, people.bob, "whom it looks like")
		expect(one.InWorld, false, "whether it was in the world already")
	end
	local clones = 0
	for _, body in world:service("CollectionService"):GetTagged("Walker") do
		if body:IsDescendantOf(world.game.Workspace) then
			clones += 1
		end
		assert(not body.Hat.CanCollide and not body.Hat.CanQuery, "what a script put on it gets in the way")
	end
	expect(clones, 2, "how many clones have the tag")

	-- One that takes the body apart, so nothing can be made of it.
	api.OnCopy(function(_, body)
		body.HumanoidRootPart:Destroy()
	end)
	assert(not try(world, people.owner, "clone bob").Ok, "a clone was made of nothing")
	for _, entry in world:clearErrors() do
		assert(string.find(entry.message, "a script that is broken", 1, true), entry.message)
	end
end)

test("clones for people in one place at the same time never stand in each other", function()
	local world, people = start()
	local names = { "owner", "admin", "second", "ann", "bob" }
	for _, name in names do
		people[name].Character:PivotTo(CFrame.new(0, 3, 0))
	end
	-- More than fits into a frame, so that some wait in the middle while others begin.
	for _ = 1, 3 do
		for _, name in names do
			begin(world, people[name], 3)
			world:step(1 / 60)
		end
	end
	world:run(2.5)
	expect(#clones(world), 45, "the number of clones")
	isTidy(world, clones(world))
	world:assertNoErrors()
end)

test("a script that takes clones out of the map is said, and uses no places up", function()
	local world, people = start()
	-- What a script does that watches the map and runs right away.
	local Copies = server(world, "Services.Copies")
	local add = Copies.Add
	Copies.Add = function(parts)
		parts.Character:Destroy()
		error("It is gone.")
	end
	refuse(world, people.owner, "clone bob 5", "Something in this game takes clones of Bobby away.")
	expect(server(world, "Clones").Count(), 0, "the places that are taken")
	expect(#clones(world), 0, "the number of clones")
	world:clearErrors()
	Copies.Add = add
	run(world, people.owner, "clone bob 5")
	expect(#clones(world), 5, "the number of clones after that")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- clearing

test("clearclones takes all or those of some, also of people who have left", function()
	local world, people = start()
	refuse(world, people.owner, "clearclones", "There are no clones.")
	refuse(world, people.owner, "clearclones bob", "There is no clone of Bobby.")
	run(world, people.owner, "clone bob 3 && clone ann 2 && clone me")
	run(world, people.owner, "unclone ann", "Took away 2 clones of Ann.")
	expect(#clones(world), 4, "the number without those of Ann")
	world:removePlayer(people.bob)
	world:run(1)
	refuse(world, people.owner, "clearclones carl", 'No player here is called "carl".')
	-- The whole name of somebody who is here isn't the beginning of another one.
	local bo = world:addPlayer({ Name = "Bo", UserId = 40 })
	world:run(0.5)
	refuse(world, people.owner, "clearclones bo", "There is no clone of Bo.")
	world:removePlayer(bo)
	world:run(0.5)
	run(world, people.owner, "clearclones bo", "Took away 3 clones of Bobby.")
	run(world, people.owner, "clone ann,me && clearclones -ann", "Took away 2 clones of Olga.")
	run(world, people.owner, "clearclones", "Took away 1 clone.")
	expect(#clones(world), 0, "the number in the end")
	world:assertNoErrors()
end)

test("the interface is told whose clones there are, once for each change", function()
	local world, people = start()
	local function lists()
		local found = {}
		for _, entry in world.traffic do
			if entry.player == "Olga" and entry.arguments[1] == "catalog" then
				table.insert(found, table.concat(entry.arguments[2].Lists.clone, " "))
			end
		end
		return found
	end
	world:bootClient(people.owner)
	world:run(2)
	local before = #lists()
	run(world, people.owner, "clone bob 5 && clone bob 5 && clone ann")
	world:run(1)
	local after = lists()
	expect(after[#after], "Ann Bob", "the names")
	assert(#after - before <= 2, `{#after - before} updates`)
	world:removePlayer(people.bob)
	run(world, people.owner, "clearclones ann")
	world:run(1)
	after = lists()
	expect(after[#after], "Bob", "the name of who has left")
	world:assertNoErrors()
end)

test("nobody takes away what somebody above them made, in no state, and that is said", function()
	local world, people = start()
	run(world, people.owner, "clone bob 2")
	run(world, people.admin, "clone bob 3")
	refuse(world, people.ann, "clearclones", "There is no command")
	-- Another one of the same role may.
	run(world, people.second, "clearclones bob", "Took away 3 clones of Bobby.")
	refuse(world, people.admin, "clearclones", "2 clones stay, because whoever made them ranks above you.")
	expect(#clones(world), 2, "the number of clones of the owner")
	run(world, people.admin, "clone ann 4")
	run(world, people.admin, "clearclones", "Took away 4 clones.")
	assert(
		wasTold(world, "Adam", "2 clones stay, because whoever made them ranks above you."),
		"nobody says why some stay"
	)
	-- Whatever became of them.
	local Copies = server(world, "Services.Copies")
	world:await(Copies.Push, Copies.GetAll()[1], Vector3.new(0, 30, 40))
	refuse(world, people.admin, "clearclones bob", "2 clones stay")
	run(world, people.owner, "clearclones", "Took away 2 clones.")
	world:assertNoErrors()
end)

test("they go in every state, also while they are being made", function()
	local world, people = start()
	local Copies, Clones = server(world, "Services.Copies"), server(world, "Clones")
	run(world, people.owner, "clone bob 6")
	local copies = Copies.GetAll()
	local freed = 0
	local function onFree()
		freed += 1
	end
	world:await(Copies.Hold, copies[1], true, onFree)
	world:await(Copies.Hold, copies[2], false, onFree)
	world:await(Copies.Push, copies[3], Vector3.new(0, 30, 40))
	world:await(Copies.Push, copies[4], Vector3.new(10, 5, 0))
	world:await(Copies.Hurt, copies[5], 500, Vector3.new(0, 20, 0))
	world:run(0.5)
	expect(copies[5].State, "broken", "what became of the one without health")
	run(world, people.owner, "clearclones bob", "Took away 6 clones of Bobby.")
	expect(freed, 2, "how many holders were told")
	expect(#clones(world), 0, "the number of clones")
	expect(Clones.Count(), 0, "the places that are taken")

	-- Before the avatar is there, and in the middle of it.
	for _, seconds in { 0, 0.8 } do
		local result = begin(world, people.bob, 40)
		if seconds > 0 then
			world:run(seconds)
			local count = #clones(world)
			assert(count > 0 and count < 40, `there are {count} after {seconds} seconds`)
		end
		expect(Clones.Count(), 40, "the places that are taken while they are made")
		refuse(world, people.admin, "clearclones", "40 clones stay")
		run(world, people.owner, "clearclones", "Took away 40 clones.")
		world:run(2)
		expect(#clones(world), 0, `the number of clones after {seconds} seconds`)
		expect(Clones.Count(), 0, "the places that are taken")
		local _, problem = result()
		expect(problem, "cleared", "why there are fewer")
	end
	world:assertNoErrors()
end)

test("one that loses what moves it stops no other, however it goes on", function()
	-- An experience may take away what moves bodies, such as against people who fly.
	for _, remove in
		{
			function(copy)
				copy.Pull:Destroy()
			end,
			function(copy)
				copy.Pull.Parent:Destroy()
			end,
		}
	do
		local world, people = start()
		local Copies = server(world, "Services.Copies")
		run(world, people.owner, "clone bob 4")
		local copies = Copies.GetAll()
		for _, copy in copies do
			world:await(Copies.Push, copy, Vector3.new(0, 40, 40))
		end
		world:run(0.2)
		remove(copies[1])
		remove(copies[2])
		world:await(Copies.Hurt, copies[2], 500, Vector3.new(0, 20, 0))
		expect(copies[2].State, "broken", "what became of the one without health")
		world:run(8)
		for index, copy in copies do
			if index ~= 2 then
				expect(copy.State, "stands", `what clone {index} does`)
				expect(copy.Parts.Root.Anchored, true, `whether clone {index} is anchored`)
			end
			assert(not copy.Parts.Root:FindFirstChildWhichIsA("AlignOrientation", true), "a constraint stays")
		end
		world:assertNoErrors()
	end
end)

test("an emptied map and the end of the server leave nothing behind", function()
	local world, people = start()
	run(world, people.owner, "clone bob 8 1h")
	run(world, people.owner, "clone ann 3")
	for _, clone in clones(world) do
		clone:Destroy()
	end
	world:run(0.2)
	expect(server(world, "Clones").Count(), 0, "the places that are taken")
	refuse(world, people.owner, "clearclones", "There are no clones.")
	run(world, people.owner, "clone bob 8 1h")
	for _, clone in clones(world) do
		clone.Parent = world.game.ServerStorage
	end
	world:run(0.2)
	refuse(world, people.owner, "clearclones", "There are no clones.")
	run(world, people.owner, "clone bob 8")
	world:shutdown()
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the most

test("tools find and move every one of 50, and a frame stays short", function()
	local world, people = start()
	local longest = 0
	local result = begin(world, people.bob, 50)
	local most, before = 0, 0
	for _ = 1, 60 * 6 do
		local began = os.clock()
		world:step(1 / 60)
		longest = math.max(longest, os.clock() - began)
		local now = #clones(world)
		most, before = math.max(most, now - before), now
	end
	expect(result(), 50, "how many were made after 6 seconds")
	expect(#clones(world), 50, "the number of clones")
	assert(most <= 4, `{most} were made in one frame`)
	isTidy(world, clones(world))

	local Copies = server(world, "Services.Copies")
	local copies = Copies.GetAll()
	for _, copy in copies do
		local place = copy.Parts.Root.Position
		local from = place + Vector3.new(0, 30, 0)
		expect(Copies.Find(from, -Vector3.yAxis, 100, Copies.BODY), copy, "which one is hit from above")
		local release = world:await(Copies.Hold, copy, false, function() end)
		expect(copy.State, "held", "what a frozen one does")
		world:await(release)
	end
	-- Thrown all at once. The harness needs far longer for a ray than Roblox, so how long that takes says nothing.
	local function measure(frames)
		local began = os.clock()
		for _ = 1, frames do
			world:step(1 / 60)
		end
		return (os.clock() - began) / frames * 1000
	end
	local still = measure(120)
	for _, copy in copies do
		world:await(Copies.Push, copy, Vector3.new(0, 30, 30))
	end
	world:run(0.1)
	for _, copy in copies do
		expect(copy.State, "flies", "what a thrown one does")
	end
	run(world, people.owner, "clearclones", "Took away 50 clones.")
	world:run(1)
	local none = measure(120)
	print(
		string.format(
			"        a frame with 50 that dance: %.2f ms, without any: %.2f ms, the longest while they are made: %.1f ms",
			still,
			none,
			longest * 1000
		)
	)
	world:assertNoErrors()
end)

test("what was set for unclone is found under its new name", function()
	local world = start()
	local Schema = server(world, "Settings.Schema")
	expect(Schema.Rename("Commands.unclone.Enabled"), "Commands.clearclones.Enabled", "the name")
	expect(Schema.Rename("Commands.clone.Enabled"), "Commands.clone.Enabled", "a name that stays")
end)

test("with hidden names nothing says what they are", function()
	local world, people = start({ hidden = true })
	run(world, people.owner, "clone bob 3")
	expect(#clones(world), 3, "the number of clones")
	for _, clone in clones(world) do
		for _, instance in clone:GetDescendants() do
			assert(not string.find(string.lower(instance.Name), "clone"), instance.Name)
			assert(not string.find(instance.Name, "Keystone"), instance.Name)
		end
	end
	world:assertNoErrors()
end)

Harness.finish()
