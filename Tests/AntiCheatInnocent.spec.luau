--!nocheck
--[[
	Honest players whose devices look odd to the server: games that empty PlayerGui, phones that sleep, slow loading, and
	a version of Roblox that not everyone has. Everything may act here, so whatever goes wrong would cost them their
	place. The rest of the honest cases are in AntiCheatClient.spec.luau.

	The devices are the harness, not Roblox.
]]

local Harness = require("./Harness")
local Clients = require("./Fixtures/anticheat/Clients")
local Emulator = require("./Fixtures/anticheat/Emulator")
local test = Harness.test

local Vector3 = Harness.types.Vector3
local SCRIPTS = Emulator.SCRIPTS

--- A place where everything may act and that never saw a silent device.
local function start(options)
	options = options or {}
	options.live = true
	local game = Clients.new(options)
	game:noteSessions(1000)
	return game
end

local function describe(game, player)
	return `{Emulator.describe(game, player)}. {Emulator.incidents(game, player)}`
end

--- Fails when anything about anyone's device was found or told.
local function expectNothing(game)
	for _, player in game.players do
		assert(not Emulator.isNoticed(game, player), `{player.Name}: {describe(game, player)}`)
	end
	assert(#game.world.kicks == 0, "somebody was removed")
end

--- What a LocalScript of the game does that empties PlayerGui: the server doesn't hear of it. It only matters for scripts
--- that stay there, see AntiCheatHiding.spec.luau for the others.
local function clearOnDevice(game, player)
	local client = game.clients[player]
	for _, container in game:containers(player) do
		game:cut(client, container)
		client:run(function()
			container:Destroy()
		end)
	end
end

test("a script that stopped comes back in a new container, and the device is fine again", function()
	local game = start({ stay = true })
	local bob, ann = game:join("Bob"), game:join("Ann")
	game:run(70)
	local before = game:containers(bob)
	clearOnDevice(game, bob)
	game:run(100)
	local after = game:containers(bob)
	for _, name in SCRIPTS do
		assert(after[name] and after[name] ~= before[name], `{name} wasn't sent again`)
		assert(game:containers(ann)[name], `{name} is missing on another device`)
	end
	for slot, text in game.Beat.GetState(bob).Slots do
		assert(text == "Answers", `{SCRIPTS[slot]}: {text}`)
	end
	game:run(300)
	assert(Emulator.status(game, bob) == "healthy", describe(game, bob))
	expectNothing(game)
end)

test("the same when it happens as somebody respawns", function()
	local game = start({ stay = true })
	game:joinOthers(3)
	local bob = game:join("Bob")
	game:run(70)
	for _ = 1, 6 do
		game.world:await(function()
			bob:LoadCharacter()
		end)
		clearOnDevice(game, bob)
		game:run(60)
	end
	game:run(60)
	assert(Emulator.status(game, bob) == "healthy", describe(game, bob))
	expectNothing(game)
end)

for _, period in { 10, 20, 60, 90, 180 } do
	test(`a game that empties PlayerGui on every device each {period} seconds removes nobody`, function()
		local game = start({ stay = true })
		game:joinOthers(4)
		for second = 1, 600, 10 do
			game:run(10)
			if second // period ~= (second + 10) // period then
				for _, player in game.players do
					clearOnDevice(game, player)
				end
			end
		end
		assert(#game.world.kicks == 0, "somebody was removed")
		for _, player in game.players do
			assert(game:count("Forged", player) == 0, describe(game, player))
			-- Faster than that, new copies are gone before they answer, which nobody can tell from blocking them. It is
			-- only told to staff, and paused once it happens to three players.
			assert(period < 60 or game:count("Blocked", player) == 0, describe(game, player))
		end
		-- All but one leave, so that nobody else is silent at the same time any more.
		while #game.players > 1 do
			game.world:removePlayer(table.remove(game.players))
		end
		for second = 1, 390, 10 do
			game:run(10)
			if second // period ~= (second + 10) // period then
				clearOnDevice(game, game.players[1])
			end
		end
		assert(#game.world.kicks == 0, "the last one was removed")
	end)
end

test("phones that wake up after a while aren't taken for forgers", function()
	local game = start()
	local players = {}
	for index = 1, 8 do
		players[index] = game:join(`Phone{index}`)
	end
	game:run(35)
	for _, away in { 30, 60, 180 } do
		for _, player in players do
			game.clients[player]:sleep()
		end
		game:run(away, { still = true })
		for _, player in players do
			game.clients[player]:wake()
		end
		game:run(45)
	end
	expectNothing(game)
	for _, player in players do
		assert(Emulator.status(game, player) == "healthy", describe(game, player))
	end
end)

test("a sleeping phone is shown as quiet, and not as if it answered", function()
	local game = start()
	local bob = game:join("Bob")
	game:run(70)
	game.clients[bob]:sleep()
	game:run(240, { still = true })
	assert(Emulator.status(game, bob) == "quiet", describe(game, bob))
	assert(string.find(game.Beat.GetState(bob).Slots[1], "Last answered", 1, true), describe(game, bob))
	expectNothing(game)
end)

test("somebody whose phone sleeps while a script of the server moves them isn't playing", function()
	local game = start()
	game:joinOthers(3)
	local bob = game:join("Bob")
	table.remove(game.players, table.find(game.players, bob))
	game:run(70)
	game.clients[bob]:sleep()
	-- A ride, a push or a line of people that a script does.
	for second = 1, 480 do
		local root = bob.Character.HumanoidRootPart
		root.CFrame += Vector3.new(if second % 2 == 0 then 3 else -3, 0, 0)
		game:run(1)
	end
	assert(#game.world.kicks == 0 and not Emulator.isNoticed(game, bob), describe(game, bob))
end)

test("nobody is removed when few others are there whose devices answer", function()
	for others = 0, 2 do
		local game = start()
		game:joinOthers(others)
		local bob = game:join("Bob")
		game:run(40)
		game:block(bob, table.unpack(SCRIPTS))
		game:run(450)
		assert(game:count("Silence", bob) == 1, "staff weren't told")
		assert(#game.world.kicks == 0, `removed with {others} others`)
	end
end)

test("a new version of the place starts over with how rare silence is, and one silent visit fades", function()
	local place = start().place
	local Learning = place:module("AntiCheat.Learning")
	local document = Learning.new()
	local function isRare(version)
		local sessions = document.Sessions
		return sessions.Version == version
			and sessions.Total >= 200
			and sessions.Silent < sessions.Total * 0.001
	end
	for _ = 1, 500 do
		Learning.NoteSession(document, 7, false)
	end
	assert(isRare(7))
	Learning.NoteSession(document, 8, false)
	assert(not isRare(8) and not isRare(7), "the visits of the last version still count")
	Learning.NoteSession(document, 7, false)
	assert(document.Sessions.Total == 1, "a server of the last version changed it")
	Learning.NoteSession(document, 8, true)
	for _ = 1, 500 do
		Learning.NoteSession(document, 8, false)
	end
	assert(not isRare(8))
	for _ = 1, 2000 do
		Learning.NoteSession(document, 8, false)
	end
	assert(isRare(8), "one silent visit counts for ever")
	assert(isRare(8) == (Learning.Read(document).Sessions.Total >= 200), "it isn't read as it was saved")
end)

test("a version of Roblox that only some players have is held against none of them", function()
	for _, count in { 2, 5, 7, 12 } do
		local place = Clients.new({ live = true }).place
		local Answers = place:module("AntiCheat.Beat.Answers")
		local blamed = 0
		local function say(userId, value)
			local player = { UserId = userId }
			local device = Answers.new(player)
			device.Known = { At = 0, Trail = {}, IsMoved = false, Sent = {}, Received = {} }
			return function()
				local questions = { { Check = 1, Parameter = 0 } }
				Answers.Judge(device, { Slot = 1, Player = player }, questions, { value }, function()
					blamed += 1
				end)
			end
		end
		local devices = {}
		for index = 1, 40 do
			devices[index] = say(index, if index <= count then 5 else 0)
		end
		for _ = 1, 20 do
			for _, answer in devices do
				answer()
			end
		end
		assert(blamed == 0, `{count} of 40: {blamed} times`)
	end
end)

test("an effect that starts late or never works on a device is no sign, and one that stops is", function()
	local game = start({ creatorId = 1 })
	local owner, bob = game:join("Olivia", { UserId = 1 }), game:join("Bob", { boot = false })
	game:run(3)
	-- The game shows a loading screen for 90 seconds. The scripts answer before that, and Keystone starts after it.
	local world = game.world
	local isLoaded = false
	local hello = Harness.remotes(world).Request
	local client = world:bootClient(bob)
	game.clients[bob] = client
	client:hook("InvokeServer", function(original, remote, ...)
		while remote == hello and not isLoaded do
			world:env().task.wait(1)
		end
		return original(remote, ...)
	end)
	local response = game.clients[owner]:run(function()
		return hello:InvokeServer("run", "fly bob")
	end)
	assert(response.Results[1].Ok)
	game:run(90, { still = true })
	isLoaded = true
	game:run(60, { still = true })
	assert(game:count("C13", bob) == 0, describe(game, bob))
end)

test("an error of Roblox that names a player isn't taken for code with that name", function()
	local game = start()
	local bob = game:join("Bob")
	game:join("hookfunction")
	game:run(30)
	game.clients[bob]:console("Failed to load the avatar of hookfunction", "error")
	game:run(120)
	assert(game:count("Console", bob) == 0)
end)

test("somebody who only stands there isn't told about because nothing ever started", function()
	local game = start()
	game:join("Ann")
	game:join("Bob", { boot = false })
	game:run(900, { still = true })
	expectNothing(game)
end)

Harness.finish()
