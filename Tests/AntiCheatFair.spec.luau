--!nocheck
--[[
	Honest players who look like cheats to the anti-cheat's scripts on devices, because of the game or of their phone, and
	cheats that hide behind what those are forgiven. The first may cost nobody their name or their place, and the
	second still have to be told to staff.

	The devices are the harness, not Roblox.
]]

local Harness = require("./Harness")
local Clients = require("./Fixtures/anticheat/Clients")
local Emulator = require("./Fixtures/anticheat/Emulator")
local test = Harness.test

local Vector3, CFrame = Harness.types.Vector3, Harness.types.CFrame
local OWNER = 1

local function describe(game, player)
	return `{Emulator.describe(game, player)}. {Emulator.incidents(game, player)}. {table.concat(
		Emulator.notices(game, player),
		" / "
	)}`
end

--- What somebody was shown in toasts.
local function toasts(game, player)
	local list = {}
	for _, entry in game.world.traffic do
		if entry.player == player.Name and entry.arguments[1] == "toast" then
			table.insert(list, entry.arguments[2].Text)
		end
	end
	return list
end

local function countToasts(game, player, text)
	local count = 0
	for _, toast in toasts(game, player) do
		count += if string.find(toast, text, 1, true) then 1 else 0
	end
	return count
end

--- A place where time passes in larger steps, since these tests take many minutes of it.
local function start(options)
	local game = Clients.new(options)
	game.step = 1 / 10
	return game
end

--- Something to stand or sit on, far from everything else.
local function create(game, class, size, place)
	local part = game.world:env().Instance.new(class)
	part.Size = size
	part.CFrame = place
	return part
end

-- Phones that sleep

--- A phone that sleeps for some seconds on a floor that a script moves. Returns the seconds that count as playing.
local function sleepOn(game, moves, seconds)
	local world = game.world
	local ann = game:join("Ann")
	local floor = create(game, "Part", Vector3.new(80, 1, 80), CFrame.new(300, 20, 300))
	floor.Anchored = true
	floor.Parent = world.game.Workspace
	world:run(1)
	ann.Character:PivotTo(CFrame.new(310, 23.5, 300))
	world:run(1)
	local start = world.scheduler.now
	local function step(seconds, isAwake)
		for _ = 1, seconds * 5 do
			local before = floor.CFrame
			floor.CFrame = moves(world.scheduler.now - start)
			if isAwake then
				local root = ann.Character.HumanoidRootPart
				world:moveCharacter(ann, floor.CFrame * before:PointToObjectSpace(root.Position))
			end
			world:run(0.2, 0.1)
		end
	end
	step(40, true)
	game.clients[ann]:sleep()
	local at = ann.Character.HumanoidRootPart.Position
	local Movement = game.place:module("AntiCheat.Movement")
	local active = 0
	for _ = 1, seconds do
		step(1, false)
		if not ann.Parent then
			break
		end
		active += if Movement.IsActive(ann) then 1 else 0
	end
	assert(not ann.Parent or ann.Character.HumanoidRootPart.Position == at, "it moved, so this shows nothing")
	return ann, active
end

test("a phone that sleeps on a floor that turns or slides isn't playing", function()
	for name, moves in
		{
			turns = function(t)
				return CFrame.new(300, 20, 300) * CFrame.Angles(0, math.rad(20) * t, 0)
			end,
			slides = function(t)
				return CFrame.new(300 + 20 * math.sin(t / 3), 20, 300)
			end,
		}
	do
		local game = start()
		local ann, active = sleepOn(game, moves, 150)
		assert(active <= 2, `it {name}: {active} seconds count as playing`)
		assert(Emulator.status(game, ann) == "quiet", `it {name}: {describe(game, ann)}`)
		assert(not Emulator.isNoticed(game, ann), `it {name}: {describe(game, ann)}`)
	end
end)

test("somebody who walks on a floor that moves is playing", function()
	local game = start()
	local world = game.world
	local ann = game:join("Ann")
	local floor = create(game, "Part", Vector3.new(200, 1, 200), CFrame.new(300, 20, 300))
	floor.Anchored = true
	floor.Parent = world.game.Workspace
	world:run(1)
	ann.Character:PivotTo(CFrame.new(300, 23.5, 300))
	world:run(6)
	local Movement = game.place:module("AntiCheat.Movement")
	local active = 0
	for second = 1, 10 do
		for _ = 1, 10 do
			floor.CFrame += Vector3.new(0.3, 0, 0)
			local root = ann.Character.HumanoidRootPart
			world:moveCharacter(
				ann,
				root.Position + Vector3.new(0.3, 0, if second % 4 < 2 then 1.4 else -1.4)
			)
			world:run(0.1, 0.1)
		end
		active += if Movement.IsActive(ann) then 1 else 0
	end
	assert(active == 10, `{active} of 10 seconds`)
end)

-- What the game does to everyone

--- Players whose devices answer every question, or only one of three when the game clears PlayerGui all the time.
local function answerSome(game, names, isCleared)
	local devices = {}
	for _, name in names do
		local player = game:join(name, { boot = false })
		local rounds = 0
		table.insert(
			devices,
			Emulator.new(game, player, function(self, beat)
				rounds += 1
				if not isCleared(name) or rounds % 3 == 1 then
					self:answer(beat, Emulator.honest(self))
				end
			end)
		)
	end
	-- Until there are enough questions to say something about.
	Emulator.run(game, 1100, devices)
end

--- Whether the visit of somebody who leaves now counts as one in which their device fell silent, which speaks against
--- kicking for that in this place.
local function leaveAsSilent(game, player)
	local Calibration = game.place:module("AntiCheat.Calibration")
	local note, isSilent = Calibration.NoteSession, nil
	Calibration.NoteSession = function(value)
		isSilent = value
		return note(value)
	end
	game.world:removePlayer(player)
	game.world:run(0.1)
	Calibration.NoteSession = note
	assert(isSilent ~= nil, "the visit wasn't counted at all")
	return isSilent
end

test("a game that keeps clearing PlayerGui has nobody named", function()
	local game = start({ creatorId = OWNER })
	local owner = game:join("Olivia", { UserId = OWNER })
	answerSome(game, { "Ann", "Bob", "Cid", "Dan" }, function()
		return true
	end)
	for _, player in game.players do
		assert(#Emulator.notices(game, player) == 0, `{player.Name}: {describe(game, player)}`)
	end
	assert(
		string.find(game.Beat.GetState(game.players[2]).Note or "", "were answered in time", 1, true),
		"their page doesn't say so"
	)
	local told = countToasts(game, owner, "only answer now and then")
	assert(told == 1, `the owner was told {told} times: {table.concat(toasts(game, owner), " / ")}`)
	assert(#game.world.kicks == 0)
	assert(leaveAsSilent(game, game.players[2]), "nothing speaks for the game")
end)

test("one device that answers now and then, among others that always do, is told", function()
	local game = start({ creatorId = OWNER })
	local owner = game:join("Olivia", { UserId = OWNER })
	answerSome(game, { "Ann", "Bob", "Cid", "Eve" }, function(name)
		return name == "Eve"
	end)
	for _, player in game.players do
		assert(
			#Emulator.notices(game, player) == (if player.Name == "Eve" then 1 else 0),
			`{player.Name}: {describe(game, player)}`
		)
	end
	assert(countToasts(game, owner, "only answer now and then") == 0)
	-- Otherwise a single cheat would switch the kick for silence off for everybody.
	assert(leaveAsSilent(game, game.players[5]) == false, "one cheat speaks for the game")
end)

test("phones on which the scripts never start aren't named when there are several", function()
	local game = start({ creatorId = OWNER })
	local owner = game:join("Olivia", { UserId = OWNER })
	game:joinOthers(2)
	for index = 1, 4 do
		game:join(`Phone{index}`, { boot = false })
	end
	game:run(660)
	for _, player in game.players do
		assert(#Emulator.notices(game, player) == 0, `{player.Name}: {describe(game, player)}`)
	end
	assert(
		countToasts(game, owner, "4 players have devices on which") == 1,
		table.concat(toasts(game, owner), " / ")
	)
end)

test("checks that may only watch ask the owner nothing", function()
	local game = start({ creatorId = OWNER })
	local owner = game:join("Olivia", { UserId = OWNER })
	local Calibration = game.place:module("AntiCheat.Calibration")
	local devices = {}
	for index = 1, 3 do
		local player = game:join(`Mal{index}`, { boot = false, AccountAge = 400 })
		for _ = 1, 30 do
			Calibration.NoteActive(player, 60)
		end
		table.insert(
			devices,
			Emulator.new(game, player, function(self, beat)
				local honest = Emulator.honest(self)
				self:answer(beat, function(slot, question, copy)
					local check = question and question.Check
					if check == 3 or check == 4 or check == 5 then
						return 1
					end
					return honest(slot, question, copy)
				end)
			end)
		)
	end
	Emulator.run(game, 360, devices)
	local wrong = game:count("C4") + game:count("C5")
	assert(wrong >= 3, `only {wrong} answers were found to be wrong`)
	for _, check in { "Messages dropped", "Two ways, two answers" } do
		assert(countToasts(game, owner, check) == 0, table.concat(toasts(game, owner), " / "))
	end
end)

test("an error in the name of somebody who has just left is no sign", function()
	for _, leaves in { false, true } do
		local game = start({ live = true })
		local bob = game:join("Bob")
		game:join("Ann")
		local eve = game:join("getconnections")
		game:run(40)
		game.clients[bob]:console("Failed to load the character of getconnections (HTTP 500)", "error")
		game:run(1)
		if leaves then
			game.world:removePlayer(eve)
			table.remove(game.players, table.find(game.players, eve))
		end
		game:run(110)
		assert(game:count("Console", bob) == 0, `blamed when they {if leaves then "leave" else "stay"}`)
	end
end)

-- What still has to be told

test("some scripts that never ran beside one that does are shown, and told once", function()
	local game = start({ live = true })
	game:noteSessions(1000)
	game:joinOthers(4)
	local eve = game:join("Eve")
	game:block(eve, "Link", "Body", "Engine")
	game:run(420)
	assert(Emulator.status(game, eve) == "degraded", describe(game, eve))
	assert(string.find(game.Beat.GetState(eve).Note or "", "never ran", 1, true), "their page doesn't say so")
	local notices = Emulator.notices(game, eve)
	assert(
		#notices == 1 and string.find(notices[1], "never answered, although others did", 1, true),
		describe(game, eve)
	)
	assert(#game.world.kicks == 0 and game:count("Blocked", eve) == 0, "it counts")
	for _, player in game.players do
		assert(
			player == eve or not Emulator.isNoticed(game, player),
			`{player.Name}: {describe(game, player)}`
		)
	end
end)

test("scripts that never run for several players are about the game", function()
	local game = start({ live = true, creatorId = OWNER })
	local owner = game:join("Olivia", { UserId = OWNER })
	game:noteSessions(1000)
	game:joinOthers(3)
	local first, second = game:join("Eve"), game:join("Mal")
	game:block(first, "Body")
	game:block(second, "Body")
	game:run(420)
	for _, player in { first, second } do
		assert(Emulator.status(game, player) == "degraded", describe(game, player))
	end
	local named = #Emulator.notices(game, first) + #Emulator.notices(game, second)
	-- The first can be named, as long as nothing speaks for the game yet.
	assert(named <= 1, `{named} were named`)
	assert(countToasts(game, owner, "2 players have devices on which only some") == 1)
end)

test("an Engine that doesn't run is no sign", function()
	local game = start({ live = true })
	game:joinOthers(4)
	local ann = game:join("Ann")
	game:block(ann, "Engine")
	game:run(300)
	assert(Emulator.status(game, ann) == "healthy", describe(game, ann))
	assert(not Emulator.isNoticed(game, ann), describe(game, ann))
end)

--- Somebody whose device answers nothing any more, on something with a seat. Moves the seat as moves says.
local function sit(class, owns, isMoving)
	local game = start({ live = true })
	local world = game.world
	game:noteSessions(1000)
	game:joinOthers(3)
	local eve = game:join("Eve")
	game:run(70)
	game:block(eve, "Link", "Body", "Engine", "Face")
	table.remove(game.players, table.find(game.players, eve))
	local seat = create(game, class, Vector3.new(4, 1, 4), CFrame.new(-60, 2, 60))
	seat.Parent = world.game.Workspace
	seat:SetNetworkOwner(if owns then eve else nil)
	world:run(0.3)
	seat:Sit(eve.Character.Humanoid)
	world:run(0.3)
	for second = 1, 660 do
		if isMoving then
			local step = Vector3.new(if second % 40 < 20 then 40 else -40, 0, 0)
			seat.CFrame += step
			world:moveCharacter(eve, eve.Character.HumanoidRootPart.Position + step)
		end
		-- What a device said last stays when it sleeps.
		seat.AssemblyLinearVelocity = Vector3.new(40, 0, 0)
		game:run(1)
	end
	assert(eve.Character.Humanoid.SeatPart == seat, "they got up")
	return game, eve
end

test("a device that is silent on a seat that it drives is told to staff", function()
	local game, eve = sit("Seat", true, true)
	assert(#Emulator.notices(game, eve) == 1, describe(game, eve))
	assert(
		string.find(game.Beat.GetState(eve).Note or "", "drives something", 1, true),
		"their page doesn't say so"
	)
	assert(#game.world.kicks == 0)
end)

test("a passenger, and a phone that sleeps in a car, are none of that", function()
	local game, eve = sit("Seat", false, true)
	assert(#Emulator.notices(game, eve) == 0, `a passenger: {describe(game, eve)}`)
	game, eve = sit("VehicleSeat", true, false)
	assert(#Emulator.notices(game, eve) == 0, `in a car that stands: {describe(game, eve)}`)
end)

Harness.finish()
