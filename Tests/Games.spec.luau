--[[
	Hide and seek, tag and races: Services/Games and Commands/Games. What the server decides, whom it spares, that nobody gets
	in or out in a way that they shouldn't, and that everybody is as before in the end. See GamesWorld for how people move
	here. How a game feels and looks has to be seen in Studio.
]]

local Harness = require("./Harness")
local GamesWorld = require("./GamesWorld")
local Instances = require("./Harness/Instances")

local G = GamesWorld
local CFrame, Vector3 = G.CFrame, G.Vector3
local test, expect, near, says = G.test, G.expect, G.near, G.says
local start, server, run, try, request = G.start, G.server, G.run, G.try, G.request
local has, viewOf, rowOf, roleOf, withRole = G.has, G.viewOf, G.rowOf, G.roleOf, G.withRole
local rootOf, put, walk, scatter, play, meet = G.rootOf, G.put, G.walk, G.scatter, G.play, G.meet

local function anyGame(world, people)
	for _, player in people do
		if player.Parent and (has(world, player, "Game") or has(world, player, "GameInvite")) then
			return true
		end
	end
	return false
end

--- Everybody who isn't one of these.
local function others(people, ...)
	local list = {}
	for _, name in G.NAMES do
		if people[name] and not table.find({ ... }, people[name]) then
			table.insert(list, people[name])
		end
	end
	return list
end

--- Ends the time of what goes on.
local function waitForEnd(world, player)
	local view = viewOf(world, player)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.3)
end

------------------------------------------------------------------------------------- the invitation

test("everyone is asked, and only those who accept are taken along and brought back", function()
	local world, people = start()
	local before = rootOf(people.bob).Position
	local answer = run(world, people.owner, "tag")
	assert(string.find(answer, "Asked 4 players", 1, true), answer)
	for _, player in others(people, people.owner) do
		assert(has(world, player, "GameInvite"), `{player.Name} wasn't asked`)
	end
	expect(has(world, people.bob, "Game"), false, "whether Bob plays without having said yes")
	run(world, people.bob, "joingame")
	run(world, people.eve, "leavegame")
	expect(has(world, people.eve, "GameInvite"), false, "whether Eve still sees it")
	world:run(21)
	assert(viewOf(world, people.owner) and viewOf(world, people.bob), "it didn't start")
	expect(#viewOf(world, people.owner).Rows, 2, "how many play")
	for _, name in { "admin", "eve", "mod" } do
		expect(has(world, people[name], "Game") or has(world, people[name], "GameInvite"), false, name)
	end
	assert((rootOf(people.bob).Position - rootOf(people.owner).Position).Magnitude < 20, "they are apart")
	run(world, people.owner, "stopgame")
	world:run(0.5)
	near(rootOf(people.bob).Position, before, 0.1, "where Bob is after it")
	expect(anyGame(world, people), false, "whether anything is left")
	world:assertNoErrors()
end)

test("it starts as soon as everyone has answered, or when staff say so", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag")
	run(world, people.bob, "joingame")
	world:run(0.2)
	expect(viewOf(world, people.owner), nil, "whether it started while Admin hasn't answered")
	run(world, people.admin, "leavegame")
	world:run(0.2)
	assert(viewOf(world, people.bob), "it still waits")
	run(world, people.owner, "stopgame")
	-- Joining takes a moment between two times.
	world:run(2)

	run(world, people.owner, "tag")
	says(try(world, people.owner, "startgame"), "needs 2 players", "starting alone")
	says(try(world, people.bob, "startgame"), "", "starting it without the permission")
	run(world, people.bob, "joingame")
	run(world, people.admin, "startgame")
	world:run(0.2)
	assert(viewOf(world, people.bob), "it didn't start")
	world:assertNoErrors()
end)

test("with too few people nothing starts, and those who wait are told why", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag")
	world:run(21)
	expect(anyGame(world, people), false, "whether something is left")
	near(rootOf(people.owner).Position, Vector3.new(0, 3, -500), 0.1, "where the owner is")
	says(try(world, people.owner, "tag bob"), "needs 2 players", "tag with one player")
	says(try(world, people.owner, "tag bob,me 3 freeze"), "needs 3 players", "freeze tag with two players")
end)

test("there is only one game at a time, and the refusal says why", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag")
	says(
		try(world, people.admin, "hideandseek"),
		"being asked to play tag",
		"a second one during the invitation"
	)
	run(world, people.bob, "joingame")
	run(world, people.owner, "startgame")
	world:run(0.5)
	says(try(world, people.admin, "hideandseek"), "game of tag is on", "a second one during the game")
	run(world, people.admin, "stopgame")
	says(try(world, people.admin, "stopgame"), "no game to stop", "stopping nothing")
	world:run(2)
	says(try(world, people.bob, "leavegame"), "aren't in a game", "leaving nothing")
	says(try(world, people.bob, "joingame"), "no game to join", "joining nothing")
	run(world, people.admin, "hideandseek")
	world:assertNoErrors()
end)

test("now takes along who ranks below, and still asks everybody else", function()
	local world, people = start()
	run(world, people.admin, "tag all 3 classic now")
	expect(has(world, people.owner, "GameInvite"), true, "whether the owner is asked")
	world:run(21)
	expect(viewOf(world, people.owner), nil, "whether an admin can take the owner along")
	for _, name in { "admin", "bob", "eve", "mod" } do
		assert(viewOf(world, people[name]), `{name} isn't in it`)
	end
	world:assertNoErrors()
end)

test("a game for some people is only for them", function()
	local world, people = start()
	run(world, people.owner, "tag bob,eve,me")
	expect(has(world, people.mod, "GameInvite"), false, "whether Mod is asked")
	says(
		try(world, people.mod, "joingame"),
		"only for those who were asked",
		"joining without having been asked"
	)
	run(world, people.bob, "joingame")
	run(world, people.owner, "startgame")
	world:run(0.5)
	says(
		try(world, people.mod, "joingame"),
		"only for those who were asked",
		"joining later without having been asked"
	)
	run(world, people.eve, "joingame")
	expect(#viewOf(world, people.owner).Rows, 3, "how many play")
	world:assertNoErrors()
end)

test("nobody floods the others by joining and leaving over and over", function()
	local world, people = start()
	--- How often somebody else is told something while Bob sends a line as fast as he may.
	local function count(line)
		local before = #world.traffic
		for _ = 1, 25 do
			request(world, people.bob, "run", line)
			world:run(0.2)
		end
		local told = 0
		for index = before + 1, #world.traffic do
			local entry = world.traffic[index]
			if entry.player == people.eve.Name and entry.arguments[1] == "effectData" then
				told += 1
			end
		end
		return told
	end
	run(world, people.admin, "tag")
	for _, line in { "joingame && leavegame && joingame && leavegame", "leavegame && leavegame" } do
		local told = count(line)
		assert(told > 0 and told <= 8, `"{line}" told Eve something {told} times in 5 seconds`)
	end
	world:run(2)

	-- A changed mind still counts at once, and being refused costs no wait.
	run(world, people.owner, "speed bob 40")
	run(world, people.owner, "fly bob")
	says(try(world, people.bob, "joingame"), "while you fly", "joining while flying")
	run(world, people.owner, "unfly bob")
	run(world, people.bob, "joingame")
	run(world, people.bob, "leavegame")
end)

test("whoever joins the server is asked as well, and can join a game that is on", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag")
	local eve = world:addPlayer({ Name = "Eve", UserId = G.IDS.eve })
	world:run(7)
	expect(has(world, eve, "GameInvite"), true, "whether Eve is asked")
	run(world, people.bob, "joingame")
	run(world, people.owner, "startgame")
	world:run(1)
	local dan = world:addPlayer({ Name = "Dan", UserId = G.IDS.dan })
	world:run(7)
	expect(has(world, dan, "GameInvite"), true, "whether Dan is asked during the game")
	run(world, dan, "joingame")
	expect(roleOf(world, dan), "free", "what Dan is")
	expect(has(world, dan, "GameInvite"), false, "whether the invitation is still there")
	world:assertNoErrors()
end)

test("nobody plays while flying, invisible or held, and whoever gets that is out", function()
	local world, people = start()
	run(world, people.owner, "fly me")
	run(world, people.owner, "tag")
	says(try(world, people.owner, "joingame"), "while you fly", "joining while flying")
	run(world, people.bob, "joingame")
	run(world, people.eve, "joingame")
	run(world, people.mod, "joingame")
	run(world, people.owner, "startgame")
	world:run(1)
	expect(viewOf(world, people.owner), nil, "whether the owner plays")
	expect(#viewOf(world, people.bob).Rows, 3, "how many play")
	run(world, people.owner, "noclip eve")
	run(world, people.owner, "jail mod")
	local jailed = rootOf(people.mod).Position
	world:run(1)
	expect(viewOf(world, people.eve), nil, "whether Eve still plays")
	expect(viewOf(world, people.mod), nil, "whether Mod still plays")
	near(rootOf(people.mod).Position, jailed, 1, "where Mod is, who was jailed")
	world:run(9)
	expect(anyGame(world, people), false, "whether it goes on alone")
	world:assertNoErrors()
end)

test("a game can start without a person, for events", function()
	local world, people = start({ count = 3 })
	local Games = server(world, "Services.Games")
	local asked = world:await(function()
		return Games.Invite({
			Kind = "tag",
			Mode = "classic",
			Players = { people.owner, people.bob },
			IsForAll = true,
			IsNow = false,
			Seconds = 60,
		})
	end)
	expect(asked, 2, "how many were asked")
	run(world, people.bob, "joingame")
	run(world, people.owner, "joingame")
	world:run(0.5)
	assert(viewOf(world, people.bob), "it didn't start")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ tag

test("a touch makes somebody else it, with a moment of peace after it", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	world:run(4)
	local it = withRole(world, people, "it")
	expect(#it, 1, "how many are it")
	local hunter = it[1]
	local free = withRole(world, people, "free")
	meet(world, hunter, free[1])
	expect(roleOf(world, free[1]), "it", "whoever was touched")
	expect(roleOf(world, hunter), "free", "whoever touched them")
	world:run(1)
	expect(roleOf(world, hunter), "free", "whoever was it, right after that")
	assert(rowOf(world, hunter, hunter).Since, "their time doesn't count")
	-- They stand next to each other until the peace is over.
	world:run(5)
	expect(roleOf(world, hunter), "it", "whoever stayed next to them")
	world:assertNoErrors()
end)

test("a wall is between them, or too much height, or too much distance", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	local place = rootOf(target).Position
	for what, off in { far = Vector3.new(8, 0, 0), above = Vector3.new(0, 9, 0) } do
		put(hunter, place.X + 30, place.Z)
		world:run(3)
		put(hunter, place.X + off.X, place.Z, 3 + off.Y)
		world:run(0.5)
		expect(roleOf(world, target), "free", `somebody who is {what}`)
	end
	local wall = G.create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(0.5, 12, 12),
		Position = place + Vector3.new(1.5, 0, 0),
		Parent = world.game.Workspace,
	})
	put(hunter, place.X + 3, place.Z)
	world:run(3)
	expect(roleOf(world, target), "free", "somebody behind a wall")
	wall:Destroy()
	world:run(0.3)
	expect(roleOf(world, target), "it", "somebody without the wall")
	world:assertNoErrors()
end)

test("whoever jumps across the map can't tag from there at once", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	local place = rootOf(target).Position
	put(hunter, place.X + 3, place.Z)
	world:run(1.5)
	expect(roleOf(world, target), "free", "somebody who was reached with a teleport")
	world:assertNoErrors()
end)

test("somebody with a bad connection tags whom they saw, but not from long ago", function()
	--- Whether a hunter gets somebody who runs past at 40 studs a second and was where the hunter is some time ago.
	local function tags(ping, ago)
		local world, people = start({ count = 3 })
		play(world, people, "tag all 3 classic now")
		scatter(world, people)
		world:run(4)
		local hunter = withRole(world, people, "it")[1]
		local target = withRole(world, people, "free")[1]
		world:setPing(hunter, ping)
		local place = rootOf(target).Position
		put(hunter, place.X, place.Z + 40)
		-- Whoever was somewhere else at once can't tag for a moment.
		world:run(3)
		put(target, place.X - 20, place.Z)
		for x = -20, 40 * ago, 2 do
			put(target, place.X + x, place.Z)
			world:run(0.05)
		end
		put(hunter, place.X, place.Z)
		world:run(0.05)
		world:assertNoErrors()
		return roleOf(world, target) == "it"
	end
	expect(tags(0.02, 0.3), false, "whether a good connection reaches back")
	expect(tags(0.25, 0.3), true, "whether a bad connection sees them where they were")
	expect(tags(5, 0.8), false, "whether a very bad one reaches back for long")
end)

test("classic tag counts the time that somebody is free, and the longest wins", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 1 classic now")
	scatter(world, people)
	local it = withRole(world, people, "it")[1]
	waitForEnd(world, people.owner)
	local view = viewOf(world, people.owner)
	expect(view.Phase, "over", "the phase")
	assert(string.find(view.Result.Title, "wins", 1, true), view.Result.Title)
	assert(view.Result.Winners[1] ~= it.UserId or #view.Rows == 1, "who was it at the start won")
	for _, row in view.Rows do
		expect(row.Since, nil, "whether a score still counts")
		assert(row.Score >= 0 and row.Score <= 60.5, `a score of {row.Score}`)
	end
	world:run(9)
	expect(anyGame(world, people), false, "whether something is left")
	world:assertNoErrors()
end)

test("when whoever is it does nothing, somebody else gets a turn", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	local it = withRole(world, people, "it")[1]
	world:run(46)
	expect(roleOf(world, it), "free", "whoever was it")
	expect(#withRole(world, people, "it"), 1, "how many are it")
	world:assertNoErrors()
end)

test("dying next to whoever is it doesn't help, and nobody is hurt by a tag", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	local place = rootOf(target).Position
	put(hunter, place.X + 15, place.Z)
	world:run(3)
	target.Character.Humanoid.Health = 0
	world:run(0.2)
	expect(roleOf(world, target), "it", "whoever died next to them")
	world:run(7)
	assert(
		(rootOf(target).Position - viewOf(world, hunter).Middle).Magnitude < 10,
		"they didn't come back to the field"
	)
	expect(hunter.Character.Humanoid.Health, hunter.Character.Humanoid.MaxHealth, "the health of the hunter")
	world:assertNoErrors()
end)

test("freeze tag: a touch freezes, a friend frees, and with nobody left it is over", function()
	local world, people = start({ count = 4 })
	play(world, people, "tag all 3 freeze now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local free = withRole(world, people, "free")
	meet(world, hunter, free[1])
	expect(roleOf(world, free[1]), "frozen", "whoever was touched")
	expect(rootOf(free[1]).Anchored, true, "whether they are held")
	expect(has(world, free[1], "Ice"), true, "whether there is ice")
	-- The hunter goes, and a friend comes.
	put(hunter, 100, -560)
	world:run(1)
	meet(world, free[2], free[1])
	world:run(0.3)
	expect(roleOf(world, free[1]), "free", "whoever was freed")
	expect(rootOf(free[1]).Anchored, false, "whether they are still held")
	expect(rowOf(world, hunter, free[2]).Score, 1, "what the friend gets for it")
	-- Dying doesn't get anybody out of the ice.
	put(free[2], -100, -500)
	world:run(5)
	meet(world, hunter, free[1])
	expect(roleOf(world, free[1]), "frozen", "whoever was touched again")
	free[1].Character.Humanoid.Health = 0
	world:run(7)
	expect(roleOf(world, free[1]), "frozen", "whoever reset to get out")
	expect(rootOf(free[1]).Anchored, true, "whether they are held after that")
	meet(world, hunter, free[2])
	world:run(1)
	meet(world, hunter, free[3])
	world:run(0.5)
	local view = viewOf(world, hunter)
	expect(view.Phase, "over", "the phase with everyone frozen")
	expect(view.Result.Winners[1], hunter.UserId, "who won")
	expect(rootOf(free[1]).Anchored, false, "whether anybody is still held")
	world:assertNoErrors()
end)

test("whoever is frozen high in the air stands on the ground, where a friend can get to them", function()
	local world, people = start({ count = 4 })
	play(world, people, "tag all 3 freeze now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	local place = rootOf(target).Position
	put(target, place.X, place.Z, 28)
	put(hunter, place.X + 3, place.Z, 28)
	world:run(3)
	expect(roleOf(world, target), "frozen", "whoever was touched")
	near(rootOf(target).Position, place, 0.5, "where they stand")
	world:assertNoErrors()
end)

test("an infection spreads, and the last one is the winner", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 infection now")
	scatter(world, people)
	world:run(4)
	local first = withRole(world, people, "infected")[1]
	local free = withRole(world, people, "free")
	meet(world, first, free[1])
	expect(#withRole(world, people, "infected"), 2, "how many are infected")
	meet(world, free[1], free[2])
	local view = viewOf(world, first)
	expect(view.Phase, "over", "the phase")
	expect(view.Result.Winners[1], free[2].UserId, "who held out the longest")
	world:assertNoErrors()
end)

test("the game goes on when whoever is it leaves the server", function()
	local world, people = start({ count = 4 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	local hunter = withRole(world, people, "it")[1]
	if hunter == people.owner then
		run(world, people.owner, "leavegame")
	else
		world:removePlayer(hunter)
	end
	world:run(0.5)
	local someone = others(people, hunter)[1]
	expect(#viewOf(world, someone).Rows, 3, "how many are on the board")
	local found = 0
	for _, row in viewOf(world, someone).Rows do
		found += if row.Role == "it" then 1 else 0
	end
	expect(found, 1, "how many are it")
	world:assertNoErrors()
end)

test("nobody gets out of being it or frozen by leaving for a moment", function()
	local world, people = start({ count = 5 })
	play(world, people, "tag all 3 freeze now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	meet(world, hunter, target)
	expect(roleOf(world, target), "frozen", "whoever was touched")
	run(world, target, "leavegame")
	says(try(world, target, "joingame"), "left it", "coming back")
	expect(rootOf(target).Anchored, false, "whether they are held after they left")
	run(world, people.owner, "stopgame")
	world:assertNoErrors()
end)

test("the last one who is free doesn't lose just because nobody can catch them", function()
	for _, mode in { "infection", "freeze" } do
		local world, people = start({ count = 3 })
		play(world, people, `tag all 3 {mode} now`)
		scatter(world, people)
		world:run(4)
		local hunter = withRole(world, people, if mode == "freeze" then "it" else "infected")[1]
		local target = withRole(world, people, "free")[1]
		meet(world, hunter, target)
		local last = withRole(world, people, "free")[1]
		local place = rootOf(hunter).Position
		for step = 1, 50 do
			put(hunter, place.X, place.Z + step % 2 * 12)
			world:run(1)
		end
		expect(roleOf(world, last), "free", `the last one in {mode}`)
		-- And when nobody comes for them at all.
		world:run(50)
		expect(viewOf(world, last).Phase, "play", `the phase of {mode}`)
		expect(roleOf(world, last), "free", `the last one in {mode} while nobody moves`)
		world:assertNoErrors()
	end
end)

test("whoever becomes it while they are dead doesn't keep the speed after the game", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	scatter(world, people)
	world:run(4)
	local hunter = withRole(world, people, "it")[1]
	local target = withRole(world, people, "free")[1]
	local place = rootOf(target).Position
	put(hunter, place.X + 12, place.Z)
	world:run(1)
	target.Character.Humanoid.Health = 0
	world:run(0.3)
	expect(roleOf(world, target), "it", "whoever died next to them")
	run(world, people.owner, "stopgame")
	world:run(12)
	expect(has(world, target, "Speed"), false, "whether they still have the effect")
	expect(target.Character.Humanoid.WalkSpeed, 16, "their speed after the respawn")
	-- A speed that staff gave meanwhile is theirs, not the game's.
	play(world, people, "tag all 3 classic now")
	run(world, people.owner, "speed all 40")
	run(world, people.owner, "stopgame")
	world:run(1)
	for _, player in people do
		expect(player.Character.Humanoid.WalkSpeed, 40, `the speed of {player.Name} from staff`)
	end
	world:assertNoErrors()
end)

test("a new body changes nothing: the frozen stay frozen, and whoever hides stays there", function()
	local world, people = start({ count = 5 })
	play(world, people, "tag all 3 freeze now")
	scatter(world, people)
	world:run(4)
	local target = withRole(world, people, "free")[1]
	meet(world, withRole(world, people, "it")[1], target)
	run(world, people.owner, `refresh {target.Name}`)
	world:run(2)
	expect(roleOf(world, target), "frozen", "their role after refresh")
	expect(rootOf(target).Anchored, true, "whether they are held after refresh")
	run(world, people.owner, "stopgame")
	world:run(1)
	play(world, people, "hideandseek all 3 seek now")
	local hider = withRole(world, people, "hider")[1]
	local place = rootOf(hider).Position
	-- In Roblox there is no character for a while.
	local model = hider.Character
	hider.Character = nil
	world:run(0.5)
	expect(roleOf(world, hider), "hider", "whoever has no body for a moment")
	hider.Character = model
	world:run(1)
	expect(roleOf(world, hider), "hider", "whoever has one again")
	near(rootOf(hider).Position, place, 1, "where they are")
	world:assertNoErrors()
end)

test("with two people, the one who is left hasn't lost when the other one goes", function()
	local world, people = start({ count = 2 })
	play(world, people, "tag all 3 infection now")
	local hunter = withRole(world, people, "infected")[1]
	local other = withRole(world, people, "free")[1]
	run(world, hunter, "leavegame")
	world:run(0.2)
	expect(viewOf(world, other).Result.Detail, "Everybody else has left.", "what they read")
	world:assertNoErrors()
end)

test("speed is a little higher for whoever is it and exactly as before after that", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "speed bob 30")
	play(world, people, "tag all 1 infection now")
	world:run(0.2)
	local first = withRole(world, people, "infected")[1]
	for _, player in people do
		local usual = if player == people.bob then 30 else 16
		local speed = player.Character.Humanoid.WalkSpeed
		if player == first and player ~= people.bob then
			assert(speed > usual and speed < 1.2 * usual, `a hunter's speed of {speed}`)
		else
			expect(speed, usual, `the speed of {player.Name}`)
		end
	end
	-- Staff set another speed in the middle of it, and that stays what it was set over.
	run(world, people.owner, `speed {first.Name} 50`)
	run(world, people.owner, "stopgame")
	expect(first.Character.Humanoid.WalkSpeed, 50, "the speed that staff set")
	run(world, people.owner, `resetstats {first.Name}`)
	if first ~= people.bob then
		run(world, people.owner, "resetstats bob")
	end
	for _, player in people do
		expect(player.Character.Humanoid.WalkSpeed, 16, `the speed of {player.Name} in the end`)
	end
	world:assertNoErrors()
end)

test("whoever leaves the field is brought back, and the setting for its size counts", function()
	local world, people = start({
		count = 3,
		configure = function(config)
			config.Games.Area = 100
		end,
	})
	play(world, people, "tag all 3 classic now")
	local view = viewOf(world, people.bob)
	expect(view.Radius, 100, "the radius")
	for step = 1, 5 do
		put(people.bob, view.Middle.X + 28 * step, view.Middle.Z)
		world:run(0.1)
	end
	world:run(5)
	assert((rootOf(people.bob).Position - view.Middle).Magnitude > 100, "Bob was brought back too early")
	world:run(4)
	assert((rootOf(people.bob).Position - view.Middle).Magnitude < 10, "Bob is still outside")
	world:assertNoErrors()
end)

-------------------------------------------------------------------------------------- hide and seek

--- What the effect of a seeker sends for a click on a place, from above and behind themselves.
local function click(world, player, place)
	local from = rootOf(player).Position + Vector3.new(0, 3, 0)
	return request(world, player, "find", { Origin = from, Direction = (place - from).Unit })
end

test("seekers are held while the others hide, and find somebody by a touch", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "hideandseek all 2 seek now")
	world:run(1)
	local seeker = withRole(world, people, "seeker")[1]
	local hiders = withRole(world, people, "hider")
	expect(#hiders, 2, "how many hide")
	expect(rootOf(seeker).Anchored, true, "whether the seeker is held")
	local view = viewOf(world, seeker)
	expect(view.Phase, "ready", "the phase")
	expect(request(world, seeker, "find").Message, UNKNOWN or "Not available.", "finding before it starts")
	seeker.Character.Humanoid.Health = 0
	world:run(7)
	expect(rootOf(seeker).Anchored, true, "whether a seeker who reset is held again")
	scatter(world, hiders, view.Middle)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.5)
	expect(viewOf(world, seeker).Phase, "play", "the phase after that")
	expect(rootOf(seeker).Anchored, false, "whether the seeker is still held")
	meet(world, seeker, hiders[1])
	expect(roleOf(world, hiders[1]), "seeker", "whoever was found")
	expect(rowOf(world, seeker, seeker).Score, 1, "what the seeker has")
	assert(rowOf(world, seeker, hiders[1]).Time, "there is no time for whoever was found")
	meet(world, seeker, hiders[2])
	local result = viewOf(world, seeker).Result
	assert(result and string.find(result.Title, "seekers win", 1, true), "the seekers didn't win")
	expect(result.Winners[1], seeker.UserId, "the best seeker")
	world:assertNoErrors()
end)

--- A game of hide and seek that counts, with the hiders far from the seeker.
local function hiding(options, line)
	local world, people = start(options)
	run(world, people.owner, line or "hideandseek all 2 seek now")
	world:run(1)
	local seeker = withRole(world, people, "seeker")[1]
	local hiders = withRole(world, people, "hider")
	world:run(26)
	local middle = viewOf(world, seeker).Middle
	for index, hider in hiders do
		for step = 1, 3 do
			put(hider, middle.X + 25 * step, middle.Z + 13 * step * (index - 1))
			world:run(0.1)
		end
	end
	world:run(viewOf(world, seeker).Ends - world.game.Workspace:GetServerTimeNow() + 0.5)
	expect(viewOf(world, seeker).Phase, "play", "the phase")
	world:run(1)
	return world, people, seeker, hiders
end

test("a click finds whoever is close by and in sight, and only for seekers", function()
	local world, people, seeker, hiders = hiding({ count = 4 }, "hideandseek all 2 watch now")
	local target = hiders[1]
	local place = rootOf(target).Position
	expect(click(world, target, place).Message, "Not available.", "a click of a hider")
	put(seeker, place.X - 40, place.Z)
	world:run(3)
	click(world, seeker, place)
	expect(roleOf(world, target), "hider", "somebody who is 40 studs away")
	world:run(0.5)
	-- One that says it comes from right above them.
	request(
		world,
		seeker,
		"find",
		{ Origin = place + Vector3.new(0, 9, 0), Direction = Vector3.new(0, -1, 0) }
	)
	expect(roleOf(world, target), "hider", "somebody who was clicked from another place")
	walk(world, seeker, place - Vector3.new(12, 0, 0), 40)
	world:run(0.5)
	local wall = G.create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(1, 20, 20),
		Position = place - Vector3.new(6, 0, 0),
		Parent = world.game.Workspace,
	})
	expect(click(world, seeker, place).Ok, true, "a click at a wall")
	expect(roleOf(world, target), "hider", "somebody behind a wall")
	wall:Destroy()
	world:run(0.5)
	click(world, seeker, place)
	expect(roleOf(world, target), "found", "somebody who was clicked from 12 studs away")
	expect(click(world, target, place).Message, "Not available.", "a click of somebody who only watches")
	world:assertNoErrors()
end)

test("clicks with nonsense, or too many of them, do nothing", function()
	local world, _, seeker, hiders = hiding({ count = 3 })
	local nan, huge = 0 / 0, math.huge
	for _, payload in
		{
			0,
			"x",
			{},
			{ Origin = 1, Direction = 2 },
			{ Origin = Vector3.new(nan, 0, 0), Direction = Vector3.new(0, 1, 0) },
			{ Origin = Vector3.new(huge, 0, 0), Direction = Vector3.new(0, 1, 0) },
			{ Origin = Vector3.zero, Direction = Vector3.zero },
			{ Origin = Vector3.zero, Direction = Vector3.new(0, nan, 0) },
		}
	do
		local answer = request(world, seeker, "find", payload)
		assert(answer.Ok == false or roleOf(world, hiders[1]) == "hider", "nonsense found somebody")
		world:run(0.3)
	end
	local place, count = rootOf(seeker).Position + Vector3.new(0, 0, 9), 0
	world:run(5)
	for _ = 1, 20 do
		if click(world, seeker, place).Ok then
			count += 1
		end
	end
	expect(count, 1, "clicks that count at once")
	world:assertNoErrors()
end)

test("nobody can search with something on that shows where people are", function()
	local world, people = start()
	run(world, people.owner, "esp")
	run(world, people.owner, "hideandseek")
	says(try(world, people.owner, "joingame"), "shows where people are", "joining with esp")
	run(world, people.owner, "unesp")
	run(world, people.owner, "joingame")
	run(world, people.bob, "joingame")
	run(world, people.eve, "joingame")
	run(world, people.owner, "startgame")
	world:run(1)
	run(world, people.owner, "track bob")
	world:run(1)
	expect(viewOf(world, people.owner), nil, "whether the owner still plays")
	world:assertNoErrors()
end)

test("a click also finds somebody whom a low wall covers to the shoulders", function()
	local world, _, seeker, hiders = hiding({ count = 4 }, "hideandseek all 2 watch now")
	local place = rootOf(hiders[1]).Position
	G.create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(1, 3.6, 12),
		Position = Vector3.new(place.X + 2, 1.8, place.Z),
		Parent = world.game.Workspace,
	})
	put(seeker, place.X + 10, place.Z)
	world:run(3)
	local camera, head = Vector3.new(place.X + 20, 7, place.Z), place + Vector3.new(0, 1.5, 0)
	request(world, seeker, "find", { Origin = camera, Direction = (head - camera).Unit })
	expect(roleOf(world, hiders[1]), "found", "whoever looked over a wall")
	world:assertNoErrors()
end)

test("somebody else searches when the only seeker is away, but not everybody at once", function()
	local world, people = start({ count = 5 })
	play(world, people, "hideandseek all 5 seek now")
	world:run(38)
	expect(#withRole(world, people, "seeker"), 1, "seekers before that")
	world:run(4)
	expect(#withRole(world, people, "seeker"), 2, "seekers after 40 seconds without a step")
	world:run(20)
	expect(#withRole(world, people, "seeker"), 2, "seekers a little later")
	world:assertNoErrors()
end)

test("it ends when everybody who hides has left before the search", function()
	local world, people = start({ count = 6 })
	people.seven = world:addPlayer({ Name = "Seven", UserId = 78 })
	world:run(7)
	run(world, people.owner, "hideandseek all 1 seek now")
	world:run(1)
	local seeker
	for _, player in people do
		if roleOf(world, player) == "hider" then
			run(world, player, "leavegame")
		else
			seeker = player
		end
	end
	world:run(30)
	expect(viewOf(world, seeker).Phase, "over", "the phase with nobody to find")
	world:assertNoErrors()
end)

test("hints come late, are off by some studs, and only seekers get them", function()
	local world, people, seeker, hiders = hiding({ count = 3 })
	local pushed = {}
	local Network = server(world, "Network")
	local original = Network.Push
	Network.Push = function(player, kind, payload)
		if kind == "effectData" and payload.Name == "Game" and payload.Data.Hints then
			table.insert(pushed, { Player = player, Places = payload.Data.Hints })
		end
		return original(player, kind, payload)
	end
	--- Whoever searches walks about, or somebody else would have to.
	local place = rootOf(seeker).Position
	local function search(seconds)
		for step = 1, seconds / 10 do
			put(seeker, place.X - 12 * (step % 2), place.Z)
			world:run(10)
		end
	end
	search(60)
	expect(#pushed, 0, "hints in the first minute")
	search(50)
	assert(#pushed >= 2, "there were no hints")
	for _, hint in pushed do
		expect(hint.Player, seeker, "who gets a hint")
		expect(#hint.Places, 2, "how many places are in it")
		for _, place in hint.Places do
			local least = math.huge
			for _, hider in hiders do
				least = math.min(least, (rootOf(hider).Position - place).Magnitude)
			end
			assert(least <= 20.1, `a hint is off by {least} studs`)
		end
	end
	waitForEnd(world, people.owner)
	local result = viewOf(world, people.owner).Result
	assert(string.find(result.Title, "hiders win", 1, true), result.Title)
	world:assertNoErrors()
end)

test("somebody else searches when the only seeker leaves, and dying gives a hider away", function()
	local world, people, seeker, hiders = hiding({ count = 5 })
	run(world, seeker, "leavegame")
	world:run(0.3)
	local seekers = withRole(world, people, "seeker")
	expect(#seekers, 1, "how many search")
	assert(seekers[1] ~= seeker and table.find(hiders, seekers[1]), "nobody new searches")
	local hider = withRole(world, people, "hider")[1]
	hider.Character.Humanoid.Health = 0
	world:run(0.3)
	expect(roleOf(world, hider), "seeker", "a hider who died")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- races

local COURSE =
	{ Vector3.new(0, 3, 0), Vector3.new(100, 3, 0), Vector3.new(100, 3, 100), Vector3.new(0, 3, 100) }

--- Sets a course by standing at its points.
local function setCourse(world, player, points)
	for _, point in points or COURSE do
		player.Character:PivotTo(CFrame.new(point))
		run(world, player, "racepoint")
	end
end

test("staff set a course by walking along it, and mistakes are answered", function()
	local world, people = start({ count = 3 })
	says(try(world, people.owner, "race"), "no course", "a race without a course")
	says(try(world, people.owner, "racepoint undo"), "empty already", "undoing nothing")
	says(try(world, people.bob, "racepoint"), "", "a player who sets a point")
	setCourse(world, people.owner)
	says(try(world, people.owner, "racepoint"), "too close to checkpoint 3", "the same place twice")
	expect(has(world, people.owner, "Course"), true, "whether the owner sees it")
	expect(has(world, people.admin, "Course"), false, "whether somebody else sees it")
	run(world, people.owner, "racepoint undo")
	expect(#server(world, "Services.Games.Course").Get(), 3, "points after undoing one")
	world:run(62)
	expect(has(world, people.owner, "Course"), false, "whether the owner sees it a minute later")
	run(world, people.owner, "racepoint clear")
	says(try(world, people.owner, "race"), "no course", "a race after clearing it")
	world:assertNoErrors()
end)

test("the course is there again in the next server", function()
	local datastores = {}
	local world, people = start({ count = 2, datastores = datastores })
	setCourse(world, people.owner)
	world:run(3)
	local other = start({ count = 2, datastores = datastores })
	other:run(2)
	local points = server(other, "Services.Games.Course").Get()
	expect(#points, 4, "points in the next server")
	near(points[3], COURSE[3], 0.02, "the third point")
end)

test("the course reaches the other servers, also when a message gets lost", function()
	local shared = { count = 2, datastores = {}, bus = {} }
	local world, people = start(table.clone(shared))
	local other = start(table.clone(shared))
	setCourse(world, people.owner)
	other:run(1)
	local course = server(other, "Services.Games.Course")
	expect(#course.Get(), 4, "points in the other server")
	other.loseMessages = true
	run(world, people.owner, "racepoint undo")
	other:run(1)
	expect(#course.Get(), 4, "points where the message got lost")
	other:run(400, 1)
	expect(#course.Get(), 3, "points there some minutes later")
	world:assertNoErrors()
	other:assertNoErrors()
end)

test("a server that knows an older course doesn't overwrite it", function()
	local datastores = {}
	local world, people = start({ count = 1, datastores = datastores })
	local other, others = start({ count = 1, datastores = datastores })
	setCourse(world, people.owner)
	for _, line in { "racepoint", "racepoint undo", "racepoint clear" } do
		-- Makes this one's copy the older one again.
		run(world, people.owner, "racepoint undo")
		others.owner.Character:PivotTo(CFrame.new(300, 3, 0))
		says(try(other, others.owner, line), "changed in another server", line)
		local course = server(other, "Services.Games.Course")
		local count = #server(world, "Services.Games.Course").Get()
		expect(#course.Get(), count, `points after {line}, which was refused`)
		expect(
			#datastores["Keystone_v1/global"][`course_{world.game.PlaceId}`].value,
			count,
			`saved points after {line}`
		)
	end
	-- Whoever has seen it can change it.
	run(other, others.owner, "racepoint")
	world:assertNoErrors()
	other:assertNoErrors()
end)

test("a course that can't be saved isn't changed, and the answer says so", function()
	local world, people = start({ count = 1 })
	setCourse(world, people.owner)
	local course = server(world, "Services.Games.Course")
	world.failDataStores = true
	people.owner.Character:PivotTo(CFrame.new(300, 3, 0))
	for _, line in { "racepoint", "racepoint undo", "racepoint clear" } do
		says(try(world, people.owner, line), "could not be saved", line)
		expect(#course.Get(), 4, `points after {line}`)
	end
	world.failDataStores = false
	run(world, people.owner, "racepoint clear")
	expect(#course.Get(), 0, "points after clearing it")
	world:assertNoErrors({ allowWarnings = true })
end)

test("two who set points at the same time both get theirs, and leaving meanwhile leaves nothing", function()
	local world, people = start({ count = 2 })
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local answered = 0
	for index, player in { people.owner, people.admin } do
		player.Character:PivotTo(CFrame.new(index * 200, 3, 0))
		world.scheduler:spawn(world:clientOf(world.players[index]), function()
			local answer = remote:InvokeServer("run", "racepoint")
			assert(answer.Results[1].Ok, answer.Results[1].Message)
			answered += 1
		end)
	end
	world:waitFor(function()
		return answered == 2
	end)
	expect(#server(world, "Services.Games.Course").Get(), 2, "points")

	world.scheduler:spawn(world:clientOf(world.players[2]), function()
		remote:InvokeServer("run", "racepoint undo")
	end)
	world:step()
	world:removePlayer(people.admin)
	world:run(2)
	expect(#server(world, "Services.Games.Course").Get(), 1, "points after somebody took one and left")
	world:run(65, 0.5)
	world:assertNoErrors()
end)

test("a race: held at the line, checkpoints in order, places and times", function()
	local world, people = start({ count = 3 })
	setCourse(world, people.owner)
	run(world, people.owner, "race all 1 now")
	world:run(0.5)
	for _, player in people do
		expect(rootOf(player).Anchored, true, `whether {player.Name} is held`)
		assert(rootOf(player).Position.X <= -3.5, `{player.Name} isn't behind the line`)
	end
	says(try(world, people.owner, "racepoint clear"), "race on this course", "changing the course in a race")
	says(try(world, people.eve or people.bob, "joingame"), "in the game already", "joining twice")
	world:run(5)
	expect(viewOf(world, people.bob).Phase, "play", "the phase")
	expect(rootOf(people.bob).Anchored, false, "whether Bob is still held")

	-- Bob runs it, the admin cuts through the middle.
	walk(world, people.bob, COURSE[2], 60)
	expect(rowOf(world, people.bob, people.bob).Score, 1, "what Bob passed")
	walk(world, people.admin, COURSE[4], 60)
	expect(rowOf(world, people.bob, people.admin).Score, 0, "what somebody passed who cut the course")
	expect(roleOf(world, people.admin), "racer", "whether they are through")
	walk(world, people.bob, COURSE[3], 60)
	walk(world, people.bob, COURSE[4], 60)
	local took = world.game.Workspace:GetServerTimeNow() - viewOf(world, people.bob).At
	local row = rowOf(world, people.bob, people.bob)
	expect(row.Role, "finished", "what Bob is")
	expect(row.Place, 1, "Bob's place")
	near(row.Time, took, 0.3, "Bob's time")
	-- The others have a minute from then on.
	local left = viewOf(world, people.bob).Ends - world.game.Workspace:GetServerTimeNow()
	assert(left <= 60 and left > 50, `the others have {left} seconds`)
	walk(world, people.owner, COURSE[2], 60)
	walk(world, people.owner, COURSE[3], 60)
	walk(world, people.owner, COURSE[4], 60)
	expect(rowOf(world, people.bob, people.owner).Place, 2, "the owner's place")
	waitForEnd(world, people.bob)
	local result = viewOf(world, people.bob).Result
	expect(result.Title, "Bob wins", "the result")
	expect(#result.Winners, 2, "how many are on it")
	world:assertNoErrors()
end)

test("with laps the course is a circuit that ends at the start line", function()
	local world, people = start({ count = 2 })
	setCourse(world, people.owner)
	run(world, people.owner, "race me 2")
	world:run(6)
	for lap = 1, 2 do
		for index = 2, 5 do
			walk(world, people.owner, COURSE[(index - 1) % 4 + 1], 90)
			local isLast = lap == 2 and index == 5
			expect(
				roleOf(world, people.owner),
				if isLast then "finished" else "racer",
				`lap {lap}, point {index}`
			)
		end
	end
	expect(viewOf(world, people.owner).Phase, "over", "the phase")
	world:assertNoErrors()
end)

test("a fast one doesn't miss a checkpoint, and somebody who jumps goes back to the last", function()
	local world, people = start({ count = 2 })
	setCourse(world, people.owner)
	run(world, people.owner, "race me")
	world:run(6.5)
	-- In steps of 30 studs, so that no look is within the checkpoint exactly.
	for x = -5, 115, 30 do
		put(people.owner, x, 9)
		world:run(0.05)
	end
	expect(rowOf(world, people.owner, people.owner).Score, 1, "what a fast one passed")
	put(people.owner, 0, 100)
	world:run(0.3)
	expect(rowOf(world, people.owner, people.owner).Score, 1, "what somebody passed who jumped to the finish")
	near(rootOf(people.owner).Position, COURSE[2], 1, "where they are")
	people.owner.Character.Humanoid.Health = 0
	world:run(7)
	near(rootOf(people.owner).Position, COURSE[2], 1, "where they are after they died")
	world:assertNoErrors()
end)

test("a racer whose connection hangs goes on where they are", function()
	local world, people = start({ count = 2 })
	setCourse(world, people.owner)
	run(world, people.owner, "race me")
	world:run(6.5)
	walk(world, people.owner, Vector3.new(30, 3, 0), 100)
	-- For everybody else they stand still, and then they are where they went meanwhile.
	world:run(0.6)
	put(people.owner, 88, 0)
	world:run(0.3)
	near(rootOf(people.owner).Position, Vector3.new(88, 3, 0), 1, "where they are")
	put(people.owner, 120, 0)
	world:run(0.1)
	expect(rowOf(world, people.owner, people.owner).Score, 1, "what they passed")
	world:assertNoErrors()
end)

test("a racer who is nowhere doesn't stop the race for the others", function()
	local world, people = start({ count = 5 })
	setCourse(world, people.owner)
	run(world, people.owner, "race all 1 now")
	world:run(6.5)
	local view = viewOf(world, people.owner)
	for _ = 1, 20 do
		rootOf(people.bob).CFrame = CFrame.new(0 / 0, 3, 0)
		world:run(0.05)
	end
	expect(viewOf(world, people.owner), view, "the race of the others")
	expect(view.Phase, "play", "its phase")
	world:assertNoErrors()
end)

test("staff who take somebody elsewhere take them out of a race, or out of the field", function()
	local world, people = start({ count = 5 })
	setCourse(world, people.owner)
	run(world, people.owner, "race bob,eve,me 1 now")
	world:run(6.5)
	run(world, people.owner, "jail bob")
	world:run(1)
	expect(viewOf(world, people.bob), nil, "the race of somebody in jail")
	assert(rootOf(people.bob).Position.Y > 1000, "Bob isn't in his cell")
	put(people.admin, 600, 600)
	run(world, people.admin, "bring eve")
	world:run(1)
	expect(viewOf(world, people.eve), nil, "the race of somebody who was brought")
	near(rootOf(people.eve).Position, Vector3.new(600, 3, 600), 8, "where Eve is")
	run(world, people.owner, "stopgame")
	world:run(1)
	near(rootOf(people.eve).Position, Vector3.new(600, 3, 600), 8, "where Eve is after the race")

	put(people.owner, 0, 0)
	run(world, people.owner, "tag mod,eve,me 3 classic now")
	world:run(8)
	put(people.admin, 60, 0)
	run(world, people.admin, "bring eve")
	world:run(1)
	assert(viewOf(world, people.eve), "Eve is out, though she is on the field")
	put(people.admin, 600, 600)
	run(world, people.admin, "bring eve")
	world:run(10)
	expect(viewOf(world, people.eve), nil, "the game of somebody who was brought out of the field")
	near(rootOf(people.eve).Position, Vector3.new(600, 3, 600), 8, "where Eve is after ten seconds")
	world:assertNoErrors()
end)

test("the anti-cheat has nothing against what games do with people", function()
	local world, people = start({ count = 4 })
	setCourse(world, people.owner)
	world:run(20)
	run(world, people.owner, "race all 1 now")
	world:run(8)
	local moved = rootOf(people.bob).Position
	world:run(3)
	near(rootOf(people.bob).Position, moved, 0.5, "where Bob is")
	run(world, people.owner, "stopgame")
	world:run(5)
	run(world, people.owner, "tag all 1 freeze now")
	world:run(12)
	run(world, people.owner, "stopgame")
	world:run(5)
	local Staff = server(world, "AntiCheat.Staff")
	for _, name in { "owner", "bob", "eve" } do
		local details = Staff.GetDetails(people.owner, people[name].UserId)
		expect(details.IsOn, true, "whether the anti-cheat is on")
		expect(#details.Timeline, 0, `what it has against {name}`)
	end
	world:assertNoErrors()
end)

test("whoever was dead when it began or ended comes back as well", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag all 3 classic")
	run(world, people.bob, "joingame")
	people.bob.Character.Humanoid.Health = 0
	run(world, people.admin, "joingame")
	world:run(9)
	assert(rootOf(people.bob).Position.Z < -450, "Bob isn't on the field")
	people.admin.Character.Humanoid.Health = 0
	run(world, people.owner, "stopgame")
	world:run(1)
	assert(rootOf(people.bob).Position.Z > -50, "Bob isn't where he came back to life")
	world:run(8)
	near(rootOf(people.admin).Position, Vector3.new(60, 3, -500), 1, "where the admin is")
	world:assertNoErrors()
end)

test("a late invitation is gone with its game, and doesn't take the next one with it", function()
	local world, people = start({ count = 3 })
	play(world, people, "tag all 3 classic now")
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	world:run(7)
	expect(has(world, late, "GameInvite"), true, "whether they are asked")
	run(world, people.owner, "stopgame")
	expect(has(world, late, "GameInvite"), false, "whether they are asked after it ended")
	world:run(10)
	run(world, people.owner, "tag all 3 classic")
	world:run(12)
	expect(has(world, late, "GameInvite"), true, "whether the next card is still there")
	world:assertNoErrors()
end)

test("a game that was stopped while it was starting doesn't end the next one", function()
	local world, people = start({ count = 3 })
	run(world, people.owner, "tag all 3 classic")
	run(world, people.bob, "joingame")
	-- With Bob in the air there are too few for the first one, which must not matter to the second.
	run(world, people.owner, "startgame && stopgame && fly bob && tag me,admin 3 infection")
	world:run(1)
	expect(server(world, "Services.Games").IsOn(), true, "whether people are still asked")
	run(world, people.admin, "joingame")
	world:run(1)
	expect(viewOf(world, people.admin).Mode, "infection", "the game after it")
	world:assertNoErrors()
end)

test("a game that everybody leaves while its place loads is over, and there can be a next one", function()
	for _, line in { "tag bob,eve 3 classic now", "hideandseek bob,eve 5 seek now" } do
		local world, people = start({ count = 4 })
		Instances.record(world.game.Workspace).props.StreamingEnabled = true
		world.latency = 1
		run(world, people.owner, line)
		world:run(0.5)
		world:removePlayer(people.bob)
		world:removePlayer(people.eve)
		world:run(4)
		expect(server(world, "Services.Games").IsOn(), false, `whether "{line}" is still on`)
		local isTold = false
		for _, entry in world.traffic do
			isTold = isTold
				or entry.player == people.owner.Name
					and entry.arguments[1] == "toast"
					and entry.arguments[2].Text == "The game didn't start. Everybody who joined has left."
		end
		assert(isTold, "the host isn't told")
		world.latency = 0
		run(world, people.owner, "tag admin,owner 3 classic now")
		world:run(3)
		expect(#viewOf(world, people.admin).Rows, 2, "how many play the next one")
		world:assertNoErrors()
	end
end)

test("a mistake while a game begins ends it, and there can be a next one", function()
	local world, people = start({ count = 4 })
	local Tag = server(world, "Services.Games.Tag")
	local prepare = Tag.Prepare
	Tag.Prepare = function()
		error("a mistake")
	end
	run(world, people.owner, "tag bob,eve 3 classic now")
	world:run(3)
	local errors = world:clearErrors()
	assert(#errors == 1, `{#errors} errors`)
	expect(server(world, "Services.Games").IsOn(), false, "whether it is still on")
	Tag.Prepare = prepare
	run(world, people.owner, "tag bob,eve 3 classic now")
	world:run(3)
	expect(#viewOf(world, people.bob).Rows, 2, "how many play the next one")
	world:assertNoErrors()
end)

test("nobody else is told about a game, and nothing has a name that says what it is", function()
	local world, people = start({ count = 4, hidden = true })
	run(world, people.owner, "tag bob,me")
	expect(has(world, people.eve, "GameInvite"), false, "whether Eve is told")
	run(world, people.bob, "joingame")
	world:run(1)
	for _, player in people do
		for name in player:GetAttributes() do
			assert(not string.find(name, "Keystone"), `{player.Name} has an attribute called {name}`)
		end
	end
	for _, instance in world.game.Workspace:GetDescendants() do
		assert(not string.find(instance.Name, "Keystone"), `something is called {instance.Name}`)
	end
	run(world, people.owner, "stopgame")
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- devices

local function gui(client, name)
	return client:gui():FindFirstChild(name)
end

--- A button by what it says.
local function button(client, layer, label)
	for _, thing in layer:GetDescendants() do
		if thing:IsA("TextLabel") and thing.Text == label and client:isVisible(thing) then
			return thing:FindFirstAncestorWhichIsA("TextButton")
		end
	end
	return nil
end

local function shows(client, layer, words)
	for _, thing in layer:GetDescendants() do
		if thing:IsA("TextLabel") and string.find(thing.Text, words, 1, true) and client:isVisible(thing) then
			return true
		end
	end
	return false
end

for _, platform in { "desktop", "touch" } do
	test(`somebody without a role answers the invitation with buttons, {platform}`, function()
		local world, people = start({ count = 4 })
		local viewport = if platform == "touch" then Harness.types.Vector2.new(844, 390) else nil
		local client = world:bootClient(people.bob, { platform = platform, viewport = viewport })
		world:run(2)
		local before = #client:gui():GetChildren()
		run(world, people.owner, "tag all 3 classic")
		world:run(1)
		local card = gui(client, "KeystoneInvite")
		assert(card, "there is no invitation")
		expect(
			#client:gui():GetChildren(),
			before + 1,
			"how much of the interface somebody without a role has"
		)
		assert(shows(client, card, "From Staff"), "it doesn't say from whom")
		client:click(button(client, card, "Play"))
		world:run(1)
		expect(server(world, "Effects").Has(people.bob, "GameInvite"), true, "whether the card stays")
		assert(shows(client, card, "You're in"), "it doesn't say that they are in")
		client:click(button(client, card, "Leave"))
		world:run(1)
		expect(gui(client, "KeystoneInvite"), nil, "the invitation after leaving")
		expect(#client:gui():GetChildren(), before, "how much is left")
		run(world, people.owner, "stopgame")
		world:run(1)
		world:assertNoErrors()
	end)
end

test("a device shows the time, the board and who is it, and nothing of it is left", function()
	local world, people = start({ count = 4 })
	local client = world:bootClient(people.bob)
	world:run(2)
	local before = #client:gui():GetChildren()
	local workspaceBefore = client:run(function()
		return #world.game.Workspace:GetChildren()
	end)
	play(world, people, "tag all 1 classic now")
	world:run(0.5)
	local layer = gui(client, "KeystoneGame")
	assert(layer, "there is nothing of the game")
	assert(shows(client, layer, "Leave the game"), "there is no board")
	assert(shows(client, layer, "Owner"), "the board has no names")
	local marked = 0
	for _, thing in
		client:run(function()
			return world.game.Workspace:GetDescendants()
		end)
	do
		if thing:IsA("Highlight") then
			marked += 1
			local who = world.game.Players:GetPlayerFromCharacter(thing.Adornee)
			expect(roleOf(world, who), "it", "the role of whoever has an outline")
		end
	end
	expect(marked, if roleOf(world, people.bob) == "it" then 0 else 1, "how many have an outline")
	client:click(button(client, layer, "Leave the game"))
	world:run(1)
	expect(viewOf(world, people.bob), nil, "the game of somebody who left")
	expect(#client:gui():GetChildren(), before, "how much of the interface is left")
	expect(
		client:run(function()
			return #world.game.Workspace:GetChildren()
		end),
		workspaceBefore,
		"how much is left in the world"
	)
	run(world, people.owner, "stopgame")
	world:assertNoErrors()
end)

test("with streaming the word over whoever is it comes back with their head", function()
	local world, people = start({ count = 3 })
	local clients = {}
	for name, player in people do
		clients[name] = world:bootClient(player)
	end
	world:run(2)
	play(world, people, "tag all 1 classic now")
	world:run(0.5)
	local it = withRole(world, people, "it")[1]
	local viewer = if it == people.owner then clients.bob else clients.owner
	local function adornee()
		for _, thing in
			viewer:run(function()
				return world.game.Workspace:GetDescendants()
			end)
		do
			if thing:IsA("BillboardGui") and thing.Name == "KeystoneRole" then
				return thing.Adornee
			end
		end
		return nil
	end
	local head = it.Character.Head
	expect(adornee(), head, "what the word is over")
	head.Name = "Gone"
	world:run(1)
	expect(adornee(), rootOf(it), "what it is over without a head")
	head.Name = "Head"
	world:run(1)
	expect(adornee(), head, "what it is over with one again")
	world:assertNoErrors()
end)

test("a seeker sees nothing while the others hide, and finds one with a click", function()
	local world, people = start({ count = 2 })
	local clients = { owner = world:bootClient(people.owner), admin = world:bootClient(people.admin) }
	world:run(2)
	run(world, people.owner, "hideandseek all 1 seek now")
	world:run(1)
	local seeker = withRole(world, people, "seeker")[1]
	local name = if seeker == people.owner then "owner" else "admin"
	local other = if name == "owner" then "admin" else "owner"
	local cover = gui(clients[name], "KeystoneBlind")
	expect(cover.Enabled, true, "whether the seeker is blind")
	expect(cover.Cover.BackgroundTransparency, 0, "how much shines through")
	expect(gui(clients[other], "KeystoneBlind").Enabled, false, "whether the one who hides is blind")
	local place = rootOf(seeker).Position
	walk(world, people[other], place + Vector3.new(60, 0, 0), 30)
	world:run(viewOf(world, people.owner).Ends - world.game.Workspace:GetServerTimeNow() + 0.1)
	world:run(1)
	expect(cover.Enabled, false, "whether the seeker is blind while they search")
	local humanoid = people[other].Character.Humanoid
	expect(
		clients[name]:run(function()
			return humanoid.DisplayDistanceType
		end),
		Harness.types.Enum.HumanoidDisplayDistanceType.None,
		"the name over the head of somebody who hides"
	)
	-- Close enough for a click, too far for a touch.
	walk(world, people[other], place + Vector3.new(12, 0, 0), 30)
	clients[name]:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Harness.types.Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(place, place + Vector3.new(12, 0, 0))
	end)
	expect(roleOf(world, people[other]), "hider", "the role before the click")
	clients[name]:click(Harness.types.Vector2.new(640, 360))
	world:run(0.5)
	expect(viewOf(world, people.owner).Phase, "over", "the phase after the last one was found")
	world:run(9)
	expect(gui(clients[name], "KeystoneGame"), nil, "what is left of the game")
	expect(
		clients[name]:run(function()
			return humanoid.DisplayDistanceType
		end),
		Harness.types.Enum.HumanoidDisplayDistanceType.Viewer,
		"the name over their head after that"
	)
	world:assertNoErrors()
end)

Harness.finish()
