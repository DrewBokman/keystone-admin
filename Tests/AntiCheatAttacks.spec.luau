--!nocheck
--[[
	What somebody can get away with who controls their device and has read the source: answers that are held back, made
	up, copied or left out, and what they do to others. Each test says what still holds. Those about what nobody can
	prevent begin with "a limit".

	The devices are the harness, not Roblox.
]]

local Harness = require("./Harness")
local Clients = require("./Fixtures/anticheat/Clients")
local Emulator = require("./Fixtures/anticheat/Emulator")
local test = Harness.test

local SCRIPTS = Emulator.SCRIPTS
local UNKNOWN = Emulator.UNKNOWN

--- A place where everything may act, with others whose devices answer.
local function start(others)
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	game:joinOthers(others or 1)
	return game
end

local function describe(game, player)
	return `{Emulator.describe(game, player)}. {Emulator.incidents(game, player)}`
end

--- Fails when 20 minutes of play without any check having run led to nothing for a player.
local function expectNoticed(game, player)
	assert(Emulator.isNoticed(game, player), `nothing was noticed. Staff see: {describe(game, player)}`)
end

local function expectNobodyElse(game, player)
	for _, other in game.players do
		assert(
			other == player or not Emulator.isNoticed(game, other),
			`{other.Name}: {describe(game, other)}`
		)
	end
end

-- Not answering, or not really

test("good answers only now and then, and old ones or none at all in between, are noticed", function()
	local game = start(3)
	local eve = game:join("Eve", { boot = false })
	local good, goodAt = nil, -math.huge
	local device = Emulator.new(game, eve, function(self, beat)
		local now = game.world.scheduler.now
		if now - goodAt > 240 then
			good, goodAt = beat, now
			self:answer(beat, Emulator.honest(self))
		end
	end)
	local hasNote = false
	Emulator.run(game, 1500, { device }, function(second)
		hasNote = hasNote or game.Beat.GetState(eve).Note ~= nil
		local copy = device:any()
		if good and copy and second % 10 == 0 then
			device:send(copy, Emulator.encode(good, {}))
			device:send(
				copy,
				Emulator.encode(good, Emulator.entries(game, device.beats[good], Emulator.honest(device)))
			)
		end
	end)
	expectNoticed(game, eve)
	assert(string.find(Emulator.describe(game, eve), "degraded", 1, true), describe(game, eve))
	assert(hasNote, "their page didn't say how little is answered")
	assert(#game.world.kicks == 0, "a bad connection looks the same")
	expectNobodyElse(game, eve)
end)

test("answers that are always held back too long are noticed, and still judged", function()
	local game = start(3)
	local eve = game:join("Eve", { boot = false })
	local waiting = {}
	local device = Emulator.new(game, eve, function(_, beat)
		table.insert(waiting, { Beat = beat, At = game.world.scheduler.now + 12 })
	end)
	Emulator.run(game, 900, { device }, function()
		if waiting[1] and game.world.scheduler.now >= waiting[1].At then
			device:answer(table.remove(waiting, 1).Beat, function()
				return 1
			end)
		end
	end)
	assert(game:count("C5", eve) > 0, `a wrong answer that came late was taken: {describe(game, eve)}`)
	assert(#Emulator.notices(game, eve) == 1, "staff weren't told")
	expectNobodyElse(game, eve)
end)

test("the same wrong answers in time are found", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, function()
			return 1
		end)
	end)
	Emulator.run(game, 400, { device })
	expectNoticed(game, eve)
end)

test("standing still for 9 seconds whenever a question arrives doesn't help", function()
	local game = start(3)
	local eve = game:join("Eve", { boot = false })
	table.remove(game.players, table.find(game.players, eve))
	local stillUntil, moved = 0, 0
	local device = Emulator.new(game, eve, function(self, beat)
		if beat <= 2 then
			self:answer(beat, Emulator.honest(self))
		end
		stillUntil = game.world.scheduler.now + 9
	end)
	Emulator.run(game, 900, { device }, function()
		local root = eve.Parent and eve.Character and eve.Character:FindFirstChild("HumanoidRootPart")
		if root and game.world.scheduler.now >= stillUntil then
			moved += 1
			local step = Harness.types.Vector3.new(if moved % 2 == 0 then 6 else -6, 0, 0)
			game.world:moveCharacter(eve, root.Position + step)
		end
	end)
	assert(game:count("Silence", eve) > 0 and #game.world.kicks == 1, describe(game, eve))
end)

test("respawning once for every copy that is sent doesn't help", function()
	local game = start(3)
	local eve = game:join("Eve")
	game:run(70)
	game:block(eve, table.unpack(SCRIPTS))
	for _ = 1, 30 do
		if eve.Parent then
			game.world:await(function()
				eve:LoadCharacter()
			end)
			game:run(30)
			if eve.Parent then
				for slot, text in game.Beat.GetState(eve).Slots do
					assert(text ~= "Answers" or game.world.scheduler.now < 180, `slot {slot} still "Answers"`)
				end
			end
		end
	end
	assert(game:count("Silence", eve) > 0 and #game.world.kicks == 1, describe(game, eve))
end)

test("two who silence their devices together are told to staff, but neither is removed", function()
	local game = Clients.new({ live = true, creatorId = 1 })
	game:noteSessions(1000)
	local owner = game:join("Olivia", { UserId = 1 })
	game:joinOthers(3)
	local eve, mal = game:join("Eve"), game:join("Mal")
	game:run(40)
	game:block(eve, table.unpack(SCRIPTS))
	game:block(mal, table.unpack(SCRIPTS))
	game:run(560)
	local told = 0
	for _, entry in game.world.traffic do
		local payload = entry.arguments[2]
		if entry.player == owner.Name and entry.arguments[1] == "toast" then
			told += if string.find(payload.Text, "2 players' devices stopped answering", 1, true)
				then 1
				else 0
		end
	end
	assert(told == 1, `staff were told {told} times`)
	assert(#game.world.kicks == 0)
	-- Nobody can tell any more whose fault it is in this server, also when the next one is alone.
	local cid = game:join("Cid")
	game.world:removePlayer(eve)
	game.world:removePlayer(mal)
	game:run(320)
	game:block(cid, table.unpack(SCRIPTS))
	game:run(460)
	assert(game:count("Silence", cid) == 1 and #game.world.kicks == 0, describe(game, cid))
end)

test("a device that never answered isn't shown as if it was about to", function()
	local game = Clients.new({ live = true })
	-- Others of this version of the place have answered, in servers before this one.
	game:noteSessions(30)
	local eve = game:join("Eve", { boot = false })
	game:run(700)
	assert(Emulator.status(game, eve) == "unstarted", describe(game, eve))
	assert(#Emulator.notices(game, eve) == 1, "nobody was told")
end)

test("garbage instead of answers is found, and doesn't count as a sign of life", function()
	local game = start(3)
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat, asks)
		if beat == 1 then
			self:answer(beat, Emulator.honest(self))
			return
		end
		local entries = {}
		for _, slot in asks[next(asks)].Order do
			table.insert(entries, { Slot = slot, Flags = 0, Previous = 255, Results = {}, Tag = 1 })
		end
		self:send(self:any(), Emulator.encode(beat, entries))
	end)
	Emulator.run(game, 700, { device })
	assert(game:count("Forged", eve) > 0)
	assert(#game.world.kicks == 1, `no valid answer, and still here: {describe(game, eve)}`)
end)

test("a device that says of everything that it can't tell isn't shown as fine", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, function()
			return UNKNOWN
		end)
	end)
	Emulator.run(game, 300, { device })
	local note = game.Beat.GetState(eve).Note
	assert(note and string.find(note, "can't tell", 1, true), describe(game, eve))
	-- It may be a device on which nothing can be looked at, so nobody is blamed.
	assert(not Emulator.isNoticed(game, eve))
	for _, player in game.players do
		assert(player == eve or not game.Beat.GetState(player).Note, "an honest device is shown the same way")
	end
end)

test("leaving out the results is an answer that was changed", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, function(_, question)
			return if question then 0 else "none"
		end)
	end)
	Emulator.run(game, 90, { device })
	assert(game:count("Forged", eve) > 0)
end)

test("a script that worked and is then blocked isn't explained with the device", function()
	local game = start()
	local eve = game:join("Eve")
	game:run(60)
	assert(game.Beat.GetState(eve).Slots[3] == "Answers")
	game:block(eve, "Engine")
	game:run(200)
	local text = game.Beat.GetState(eve).Slots[3]
	assert(string.find(text, "worked here at first", 1, true), text)
end)

-- Copied and made up

test("the answer of another player on one's own channel is forged, and nothing for the other", function()
	local game = start()
	local ann = game:join("Ann", { boot = false })
	local eve = game:join("Eve", { boot = false })
	local taken
	local one = Emulator.new(game, ann, function(self, beat)
		taken = Emulator.entries(game, self.beats[beat], Emulator.honest(self))
		self:answer(beat, Emulator.honest(self))
	end)
	local two = Emulator.new(game, eve, function(self, beat)
		if taken then
			self:send(self:any(), Emulator.encode(beat, taken))
		end
	end)
	Emulator.run(game, 150, { one, two })
	assert(game:count("Forged", eve) > 0 and not Emulator.isNoticed(game, ann))
end)

test("an old answer under a new number is forged", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local first
	local device = Emulator.new(game, eve, function(self, beat)
		first = first or Emulator.entries(game, self.beats[beat], Emulator.honest(self))
		self:send(self:any(), Emulator.encode(beat, first))
	end)
	Emulator.run(game, 150, { device })
	assert(game:count("Forged", eve) > 0, describe(game, eve))
end)

test("whoever sends through the channel of somebody else does nothing to them", function()
	local game = start()
	local ann, eve = game:join("Ann"), game:join("Eve")
	game:run(20)
	for _, name in { "Link", "Body", "Engine" } do
		local channel = game:find(ann, name):FindFirstChildOfClass("RemoteEvent")
		local panic = buffer.create(2)
		buffer.writeu8(panic, 0, Emulator.PANIC)
		for _, message in { panic, Emulator.ready(1), Emulator.encode(1, {}) } do
			game.world:fireRemote(eve, channel, message)
		end
	end
	game:run(60)
	assert(Emulator.status(game, ann) == "healthy" and not Emulator.isNoticed(game, ann), describe(game, ann))
end)

test("junk through the channels doesn't raise, and doesn't turn anything off", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local random = Harness.new({}):env().Random.new(3)
	local device = Emulator.new(game, eve, function(self, beat)
		-- Right tags over the oddest numbers.
		self:answer(beat, function()
			local pick = { 0, 1, 2 ^ 31, 2 ^ 32 - 2, 2 ^ 32 - 1, random:NextInteger(0, 2 ^ 32 - 1) }
			return pick[random:NextInteger(1, #pick)]
		end)
	end)
	Emulator.run(game, 240, { device }, function(second)
		local copy = device:any()
		if not copy or second % 3 ~= 0 then
			return
		end
		local size = random:NextInteger(0, 140)
		local noise = buffer.create(size)
		for at = 0, size - 1 do
			buffer.writeu8(noise, at, random:NextInteger(0, 255))
		end
		if size > 1 then
			buffer.writeu8(noise, 0, Emulator.ANSWER)
			buffer.writeu8(noise, 1, 1)
		end
		for _, message in { noise, "text", 0 / 0, { {} }, eve, true } do
			game.world:fireRemote(eve, copy.Channel, message)
		end
	end)
	assert(Emulator.status(game, eve) ~= "off", "it was turned off for them")
	game.world:assertNoErrors()
end)

test("a flood through all channels costs the server little", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, Emulator.honest(self))
	end)
	Emulator.run(game, 90, { device })
	-- The dearest message: a beat that is over, and four new entries for it.
	local beat = device.done
	local entries = Emulator.entries(game, device.beats[beat], Emulator.honest(device))
	for _, entry in entries do
		entry.Tag = bit32.bxor(entry.Tag, 1)
	end
	local message = Emulator.encode(beat, entries)
	local Verify = game.place:module("AntiCheat.Beat.Verify")
	local judged, judge = 0, Verify.Judge
	Verify.Judge = function(...)
		judged += 1
		return judge(...)
	end
	for _ = 1, 10 do
		for _, copy in device.copies do
			for _ = 1, 100 do
				if copy.Channel.Parent then
					game.world:fireRemote(eve, copy.Channel, message)
				end
			end
		end
		game.world:run(1)
	end
	assert(judged <= 4 * 20 * 2 + 4, `{judged} were looked at`)
	game.world:assertNoErrors()
end)

test("one account that reports every message of the console doesn't excuse others", function()
	local game = start()
	local bob = game:join("Bob")
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		local honest = Emulator.honest(self)
		self:answer(beat, function(slot, question, copy)
			return if question and question.Check == 15 then 4095 else honest(slot, question, copy)
		end)
	end)
	Emulator.run(game, 60, { device })
	game.clients[bob]:console("attempt to call a nil value (global 'getrawmetatable')", "error")
	game:run(120)
	assert(game:count("Console", bob) == 1)
end)

test("one account can't decide what is usual, whatever it answers and however often it joins", function()
	local game = start()
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local blamed = 0
	local function say(userId, value)
		local player = { UserId = userId }
		local device = Answers.new(player)
		device.Known = { At = 0, Trail = {}, IsMoved = false, Sent = {}, Received = {} }
		for _ = 1, 2 do
			Answers.Judge(
				device,
				{ Slot = 1, Player = player },
				{ { Check = 1, Parameter = 0 } },
				{ value },
				function()
					blamed += 1
				end
			)
		end
	end
	for index = 1, 25 do
		say(index, 0)
	end
	for value = 1, 200 do
		say(99, value)
	end
	assert(blamed > 0, "it can't be found any more")
	blamed = 0
	for index = 1, 25 do
		say(index, 0)
	end
	assert(blamed == 0, "others were blamed")
end)

-- Panic

--- Whether a message says that a script stopped: the panic itself, or an answer with that flag of any script.
local function saysStopped(message)
	if typeof(message) ~= "buffer" then
		return false
	elseif buffer.readu8(message, 0) == Emulator.PANIC then
		return true
	elseif buffer.readu8(message, 0) ~= Emulator.ANSWER then
		return false
	end
	local offset = 6
	while offset < buffer.len(message) do
		if buffer.readu8(message, offset + 1) >= 128 then
			return true
		end
		offset += 8 + 4 * buffer.readu8(message, offset + 3)
	end
	return false
end

test(
	"a panic that is kept from the server and from the other scripts isn't forgotten with a new copy",
	function()
		local game = start(3)
		local Answers = game.place:module("AntiCheat.Beat.Answers")
		local ask = Answers.Ask
		Answers.Ask = function(device, copies, slots)
			local questions, subject, pushes = ask(device, copies, slots)
			for slot, checks in { { 1, 2 }, { 15 }, { 7, 5 }, { 8 } } do
				for index = 1, if questions[slot] then #questions[slot] else 0 do
					questions[slot][index] = checks[index] and { Check = checks[index], Parameter = 1234567 }
				end
			end
			return questions, subject, pushes
		end
		local eve = game:join("Eve")
		game:run(35)
		-- It looks at what it is called on, which two kinds of checks see, and hides that a script stopped.
		game.clients[eve]:hook("GetAttribute", function(original, self, ...)
			if self.Name == "Secret" then
				return nil
			end
			local value = original(self, ...)
			if (...) == "Entry" and type(value) == "string" then
				if (tonumber(string.sub(value, 13, 14), 16) or 0) >= 128 then
					return nil
				end
			end
			return value
		end)
		local held = 0
		game.clients[eve]:hook("FireServer", function(original, remote, message, ...)
			if saysStopped(message) then
				held += 1
				return nil
			end
			return original(remote, message, ...)
		end)
		for _ = 1, 60 do
			if eve.Parent then
				game:run(10)
			end
		end
		assert(held > 0, "there was no panic")
		assert(
			game:count("Panic", eve) == 1 and #game.world.kicks == 1,
			`it was forgotten: {describe(game, eve)}`
		)
		expectNobodyElse(game, eve)
	end
)

-- Names

test(
	"what is in the containers of the scripts doesn't tell the remotes that nothing uses from the others",
	function()
		local game = start()
		local bob = game:join("Bob")
		game:run(70)
		local remotes = {}
		for _, child in Harness.tree(game.world):GetChildren() do
			if child:IsA("RemoteEvent") or child:IsA("RemoteFunction") then
				table.insert(remotes, child.Name)
			end
		end
		assert(#remotes >= 4, `{#remotes} remotes`)
		for name, container in game:containers(bob) do
			for attribute, value in container:GetAttributes() do
				assert(not table.find(remotes, value), `{name} has the name of a remote in {attribute}`)
			end
		end
	end
)

-- What nobody can prevent

test("a limit: a device that says what a clean one would is believed, and is no danger to others", function()
	local game = start()
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, Emulator.honest(self))
	end)
	Emulator.run(game, 300, { device })
	assert(Emulator.status(game, eve) == "healthy", describe(game, eve))
	expectNobodyElse(game, eve)
	game.world:assertNoErrors()
end)

test(
	"a limit: three who have played here turn a check off together, but make nobody else guilty, and new ones can't",
	function()
		local game = start()
		game.place:arm()
		local Calibration = game.place:module("AntiCheat.Calibration")
		local devices = {}
		for index = 1, 3 do
			local mal = game:join(`Mal{index}`, { boot = false })
			table.insert(
				devices,
				Emulator.new(game, mal, function(self, beat, asks)
					local entries = Emulator.entries(game, asks, Emulator.honest(self))
					entries[1].Tag = 1
					self:send(self:any(), Emulator.encode(beat, entries))
				end)
			)
		end
		Emulator.run(game, 60, devices)
		assert(game.place:count("Forged") > 0, "nothing was found")
		assert(not Calibration.GetStatus("Forged").Suspended, "they have only just come")
		for index = 1, 3 do
			local mal = game.world.game:GetService("Players"):FindFirstChild(`Mal{index}`)
			for _ = 1, 3 do
				Calibration.NoteActive(mal, 60)
			end
		end
		Emulator.run(game, 60, devices)
		assert(Calibration.GetStatus("Forged").Suspended)
		assert(not Emulator.isNoticed(game, game.players[1]))
	end
)

Harness.finish()
