--[[
	Whole devices with the four scripts of the anti-cheat, and what the server makes of them: honest players in every
	situation that looks odd, scripts that are blocked or changed, hooks, the console, panic and silence.

	The devices are the harness, not Roblox. A hook here is a function that takes the place of another. Whether real
	ones can be seen the same way has to be tried in Roblox.
]]

local Harness = require("./Harness")
local Clients = require("./Fixtures/anticheat/Clients")
local Instances = require("./Harness/Instances")
local test = Harness.test

local SCRIPTS = { "Link", "Body", "Engine", "Face" }

--- The scripts on a device that ran at least once, and what is known about it.
local function statusOf(game, player)
	return game.Beat.GetState(player).Status
end

local function expectStatus(game, player, status)
	local state = game.Beat.GetState(player)
	assert(state.Status == status, `{state.Status}, not {status}: {table.concat(state.Slots, " | ")}`)
end

--- Asks everyone only what is in the list, by script, so that a test doesn't have to wait for its question.
local function askOnly(game, questions)
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local ask = Answers.Ask
	Answers.Ask = function(device, copies, slots)
		local asked, subject, pushes = ask(device, copies, slots)
		for slot, list in asked do
			local wanted = questions[slot]
			if wanted then
				table.clear(list)
				for _, check in wanted do
					table.insert(list, { Check = check, Parameter = 1234567 })
				end
			end
		end
		return asked, subject, pushes
	end
end

--- As if so many others gave the usual answer to what is compared between players.
local function fillWithOthers(game, count)
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	for index = 1, count do
		local player = { UserId = 1e6 + index }
		local device = Answers.new(player)
		device.Known = { At = 0, Trail = {}, IsMoved = false, Sent = {}, Received = {} }
		for slot = 1, 4 do
			for _, check in { 1, 2, 7, 8, 14 } do
				Answers.Judge(
					device,
					{ Slot = slot, Player = player },
					{ { Check = check, Parameter = 0 } },
					{ 0 },
					function() end
				)
			end
		end
	end
end

-- Honest players

test("four scripts answer on every device, and nothing is found", function()
	local game = Clients.new()
	local bob, ann = game:join("Bob"), game:join("Ann")
	game:run(1)
	expectStatus(game, bob, "starting")
	game:run(120)
	for _, player in { bob, ann } do
		local state = game.Beat.GetState(player)
		assert(state.Status == "healthy", state.Status)
		for slot = 1, 4 do
			assert(state.Slots[slot] == "Answers", `{SCRIPTS[slot]}: {state.Slots[slot]}`)
		end
	end
	game:assertClean()
end)

test("nothing on a device tells what the scripts are", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	game:run(70)
	for _, name in SCRIPTS do
		local container = assert(game:find(bob, name), `{name} isn't there`)
		for _, instance in container:GetDescendants() do
			local lower = string.lower(instance.Name)
			for _, word in { "keystone", "link", "body", "engine", "face", "beat", "cheat", "channel" } do
				assert(not string.find(lower, word, 1, true), `one is called {instance.Name}`)
			end
		end
	end
	game:assertClean()
end)

test("a phone in the background for half an hour, and somebody who only stands there", function()
	local game = Clients.new({ live = true })
	local bob, ann = game:join("Bob"), game:join("Ann")
	game:run(40)
	-- Its scripts stop, as they do in the background. Nothing of it moves.
	for _, name in SCRIPTS do
		local container = game:find(bob, name)
		if container then
			game:cut(game.clients[bob], container)
		end
	end
	for _ = 1, 6 do
		game.world:run(300)
	end
	game:assertClean(bob)
	game:assertClean(ann)
	assert(#game.world.kicks == 0)
end)

test("a game that clears PlayerGui on every spawn", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	bob.CharacterAdded:Connect(function()
		bob:FindFirstChildOfClass("PlayerGui"):ClearAllChildren()
	end)
	for _ = 1, 8 do
		game.world:await(function()
			bob:LoadCharacter()
		end)
		game:run(30)
	end
	game:assertClean()
	assert(statusOf(game, bob) == "healthy" or statusOf(game, bob) == "degraded", statusOf(game, bob))
end)

test("a device that takes 25 seconds to load before anything runs", function()
	local game = Clients.new()
	local bob = game:join("Bob", { boot = false })
	game:run(25)
	game.clients[bob] = game.world:bootClient(bob)
	game:run(60)
	expectStatus(game, bob, "healthy")
	game:assertClean()
end)

test("a device on which nothing ever starts is told to staff once, and never more", function()
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	game:join("Ann")
	local bob = game:join("Bob", { boot = false })
	game:run(700)
	expectStatus(game, bob, "unstarted")
	game:run(1500)
	assert(#game.notices == 1 and game.notices[1].Player == bob, `{#game.notices} notices`)
	assert(#game.place.incidents == 0 and #game.world.kicks == 0, "it was held against them")
end)

test("parts of a script that arrive late, in any order", function()
	for _, isReversed in { false, true } do
		local game = Clients.new()
		local bob = game:join("Bob")
		local Delivery = game.place:module("Delivery")
		local replace = Delivery.Replace
		-- Takes everything but the script out of each container, and gives it back bit by bit.
		Delivery.Replace = function(player, slot)
			local channel = replace(player, slot)
			local container = channel.Parent
			local held = {}
			for _, child in container:GetChildren() do
				if not child:IsA("LocalScript") then
					table.insert(held, if isReversed then 1 else #held + 1, child)
				end
			end
			game.world:env().task.defer(function()
				for _, child in held do
					child.Parent = nil
				end
				for _, child in held do
					game.world:env().task.wait(0.7)
					child.Parent = container
				end
			end)
			return channel
		end
		game:run(120)
		expectStatus(game, bob, "healthy")
		game:assertClean()
	end
end)

test("in Studio everything runs, and nothing is held against anyone", function()
	local game = Clients.new({ isStudio = true, creatorId = 1, live = true })
	local owner = game:join("Olivia", { UserId = 1 })
	game:run(100)
	expectStatus(game, owner, "healthy")
	game:assertClean()
	game:block(owner, table.unpack(SCRIPTS))
	game:run(450)
	assert(#game.place.incidents == 0 and #game.notices == 0 and #game.world.kicks == 0)
	local Beat = game.Beat
	assert(Beat.Trusted(owner))
	game.world:assertNoErrors()
end)

--- Uses a command as somebody.
local function use(game, player, line)
	local response = game.clients[player]:run(function()
		return Harness.remotes(game.world).Request:InvokeServer("run", line)
	end)
	assert(response and response.Ok and response.Results[1].Ok, `"{line}" failed`)
end

test("effects that the server gives are no sign of anything, and one that doesn't run is", function()
	local game = Clients.new({ creatorId = 1 })
	local owner, bob = game:join("Olivia", { UserId = 1 }), game:join("Bob")
	game:run(3)
	for _, line in { "fly bob", "noclip bob", "speed bob 60" } do
		use(game, owner, line)
	end
	askOnly(game, { { 3, 1 }, { 15, 9, 12 }, { 5, 7, 14 }, { 3, 4, 8 } })
	-- Link is asked about effects as usual, so that the server knows which one it asked about.
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local ask = Answers.Ask
	local asked = 0
	local Effects = game.place:module("Effects")
	local Disguise = game.world:require(game.world.root.proxy.Shared.Disguise)
	Answers.Ask = function(device, copies, slots)
		local questions, _, pushes = ask(device, copies, slots)
		local name = nil
		for _, effect in Effects.GetClientEffects(device.Player) do
			name = Disguise.Get(`Keystone_{effect.Name}`)
		end
		if questions[1] and name and device.Effects.Fly then
			questions[1] = { { Check = 13, Parameter = 0 } }
			device.Known.Effect = name
			asked += 1
		end
		return questions, name, pushes
	end
	game:run(120, { still = true })
	assert(asked > 3, `asked {asked} times`)
	game:assertClean()
	game.clients[bob]:hook("GetAttribute", function(original, self, name)
		if self == bob then
			return nil
		end
		return original(self, name)
	end)
	game:run(75, { still = true })
	assert(game:count("C13", bob) > 0, "nobody noticed")
end)

-- Blocking and changing the scripts

for _, name in { "Link", "Body" } do
	test(`{name} alone being blocked is noticed, since the others say so`, function()
		local game = Clients.new()
		local bob, ann = game:join("Bob"), game:join("Ann")
		game:run(30)
		game:block(bob, name)
		game:run(230)
		assert(game:count("Blocked", bob) > 0, "nobody noticed")
		assert(game:count("Silence", bob) == 0, "it isn't silence")
		expectStatus(game, bob, "suspicious")
		game:assertClean(ann)
	end)
end

test("staff read that a script was removed, and that the rest of Keystone was", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	-- Body always comes right after Link, so that it is Body that notices.
	local Plan = game.place:module("AntiCheat.Beat.Plan")
	local new = Plan.new
	Plan.new = function(...)
		local round = new(...)
		table.sort(round.Order)
		return round
	end
	game:run(30)
	local container = game:find(bob, "Link")
	local folder = Harness.tree(game.world)
	game:cut(game.clients[bob], container)
	game.clients[bob]:run(function()
		container:Destroy()
		folder.Parent = nil
	end)
	local wasSaid = false
	for _ = 1, 45 do
		game:run(1)
		local state = game.Beat.GetState(bob)
		wasSaid = wasSaid or state.Slots[1] == "Was removed or turned off on their device"
	end
	assert(wasSaid, "nobody said that it was removed")
	assert(game.Beat.GetState(bob).Note, "nobody said that the folder is gone")
	assert(#game.place.incidents == 0, "it counted already")
end)

test("somebody who only uses things while nothing answers is told to staff, and no more", function()
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	local bob = game:join("Bob")
	game:join("Ann")
	game:run(40)
	game:block(bob, table.unpack(SCRIPTS))
	local Traffic = game.place:module("AntiCheat.Traffic")
	local expected, count = Traffic.Expected, 0
	Traffic.Expected = function(player)
		count += 1
		return if player == bob then { Buy = count } else expected(player)
	end
	game:run(640, { still = true })
	assert(#game.notices == 1 and game.notices[1].Player == bob, `{#game.notices} notices`)
	assert(#game.place.incidents == 0 and #game.world.kicks == 0)
end)

test("the scripts use nothing that Roblox's rules forbid, and nothing that says who somebody is", function()
	local fs = require("@lune/fs")
	local paths = { "Link.local.luau", "Body.local.luau", "Engine/Engine.local.luau", "Face.local.luau" }
	for _, path in paths do
		local source = fs.readFile(`src/Fragments/{path}`)
		assert(#source < 25000, `{path} has {#source} characters`)
		for _, word in
			{
				"getfenv",
				"setfenv",
				"loadstring",
				"require(",
				"HttpService",
				"MarketplaceService",
				"UserInputService",
				"GuiService",
				"StarterGui",
				"TeleportService",
				"GetHardware",
				"GetClientId",
				"LocaleId",
				"while true do",
				":Kick(",
				"Shutdown",
				"GetLogHistory",
				"getgenv",
				"ClassName",
				"GetFocusedTextBox",
			}
		do
			assert(not string.find(source, word, 1, true), `{path} uses {word}`)
		end
	end
end)

test("an answer that was changed, made up or sent for another round is noticed", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	game:run(30)
	local client = game.clients[bob]
	-- Something on the device puts a 0 where the first result of each entry is.
	client:hook("FireServer", function(original, remote, message, ...)
		if typeof(message) == "buffer" and buffer.len(message) > 14 and buffer.readu8(message, 0) == 2 then
			local copy = buffer.create(buffer.len(message))
			buffer.copy(copy, 0, message)
			buffer.writeu8(copy, 10, bit32.bxor(buffer.readu8(copy, 10), 1))
			return original(remote, copy, ...)
		end
		return original(remote, message, ...)
	end)
	game:run(60)
	assert(game:count("Forged", bob) > 0, "it was taken")
	expectStatus(game, bob, "suspicious")
	game.world:assertNoErrors()
end)

test("a script that starts twice gets a new copy, and asking for keys again and again is noticed", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	game:run(5)
	local got = 0
	for time = 1, 3 do
		local container = game:find(bob, "Link")
		local channel = container:FindFirstChildOfClass("RemoteEvent")
		game.clients[bob]:run(function()
			channel.OnClientEvent:Connect(function(message)
				got += if buffer.readu8(message, 0) == 3 then 1 else 0
			end)
			channel:FireServer(buffer.fromstring("\6\1\1\0"))
		end)
		game:run(3)
		assert(got == 0, "the key was given again")
		assert(game:count("Twice", bob) == (if time == 3 then 1 else 0), `{time} times`)
		assert((game:find(bob, "Link") ~= container) == (time < 3), `{time} times`)
	end
	game:run(60)
	assert(game.Beat.GetState(bob).Slots[1] == "Answers", "the new copy doesn't work")
end)

test("nonsense through the channels does nothing", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	game:run(20)
	local container = game:find(bob, "Body")
	game.clients[bob]:run(function()
		for _, class in { "RemoteEvent", "UnreliableRemoteEvent" } do
			local channel = container:FindFirstChildOfClass(class)
			for _, value in
				{ 1, "x", true, {}, buffer.create(0), buffer.create(900), buffer.fromstring("\2\1") }
			do
				channel:FireServer(value)
			end
			channel:FireServer()
		end
	end)
	game:run(3)
	assert(#game.place.incidents == 0)
	game.world:assertNoErrors()
end)

-- What the scripts find

test("a hook on any of the functions that are looked at is found once others are known", function()
	for _, target in { "IsA", "GetAttribute", "FindFirstChild", "FireServer", "GetService" } do
		local game = Clients.new()
		local bob, ann = game:join("Bob"), game:join("Ann")
		fillWithOthers(game, 30)
		askOnly(game, { { 1, 2 }, { 15 }, { 1, 2 }, { 8 } })
		game:run(5)
		game.clients[bob]:hook(target, function(original, ...)
			return original(...)
		end)
		game:run(62)
		assert(game:count("C1", bob) > 0, `{target} wasn't noticed`)
		game:assertClean(ann)
		game.world:assertNoErrors()
	end
end)

test("the same hook is held against nobody while too few others have answered", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	game:join("Ann")
	askOnly(game, { { 1 }, { 15 }, { 1 }, { 8 } })
	game:run(5)
	game.clients[bob]:hook("IsA", function(original, ...)
		return original(...)
	end)
	game:run(90)
	assert(game:count("C1") == 0)
end)

for check, hook in
	{
		C2 = function(original, self, ...)
			if self.Name == "Secret" then
				return nil
			end
			return original(self, ...)
		end,
		C7 = function(original, ...)
			local ok, result = pcall(original, ...)
			return if ok then result else nil
		end,
	}
do
	local name = if check == "C2" then "looks at what it is called on" else "swallows errors"
	test(`a listener that {name} is found`, function()
		local game = Clients.new()
		local bob = game:join("Bob")
		fillWithOthers(game, 30)
		askOnly(game, { { 2 }, { 15 }, { 7 }, { 8 } })
		game:run(5)
		game.clients[bob]:hook("GetAttribute", hook)
		game:run(75)
		assert(game:count(check, bob) > 0)
		assert(game:count(if check == "C2" then "C7" else "C2") == 0 and game:count("Panic") == 0)
		game.world:assertNoErrors()
	end)
end

test("a hook that only one of the two states has is found without anybody else", function()
	local game = Clients.new()
	local bob = game:join("Bob")
	askOnly(game, { { 6 }, { 15 }, { 6 }, { 8 } })
	game:run(60)
	assert(#game.place.incidents == 0)
	-- The one in the Actor has its own functions, which this can't reach: only what Link says is changed.
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local compare = Answers.Compare
	Answers.Compare = function(device, questions, results, report)
		if results[1] then
			results[1][1] = bit32.bxor(results[1][1], 8)
		end
		return compare(device, questions, results, report)
	end
	game:run(60)
	assert(game:count("C6", bob) > 0)
end)

test("the console: each signature is reported as a number, and nothing else leaves the device", function()
	local game = Clients.new()
	local Signatures = game.place:module("AntiCheat.Signatures")
	local list = Signatures.Get()
	assert(#list >= 8)
	local bob = game:join("Bob")
	game:join("Ann")
	game:run(30)
	local client = game.clients[bob]
	local seen = #game.world.traffic
	for index, signature in list do
		client:console(
			`attempt to call a nil value (global '{signature:upper()}') of my private thing`,
			"error"
		)
		client:console(`only printed {signature}`, "print")
		client:console(`nothing to see here {index}`, "error")
		game:run(1)
	end
	game:run(100)
	local found = {}
	for _, incident in game.place.incidents do
		if incident.Check == "Console" then
			assert(incident.Player == bob and #incident.Numbers == 1)
			found[incident.Numbers[1]] = true
		end
	end
	for index in list do
		assert(found[index], `{list[index]} wasn't found`)
	end
	-- No text that was in the console is in anything that was sent.
	for index = seen + 1, #game.world.traffic do
		local entry = game.world.traffic[index]
		local text = ""
		for _, value in entry.args or entry.arguments or {} do
			text ..= if typeof(value) == "buffer" then buffer.tostring(value) else tostring(value)
		end
		assert(not string.find(string.lower(text), "private", 1, true), "a text left the device")
	end
end)

test("the console: what comes from the game is no sign, and neither is what the owner turned off", function()
	local game = Clients.new()
	local bob, ann, cid = game:join("Bob"), game:join("Ann"), game:join("Cid")
	game:run(30)
	-- A script of the game says it, with where it is from.
	game.clients[bob]:console(
		"Workspace.Door.Script:12: attempt to call a nil value (global 'getrawmetatable')",
		"error"
	)
	-- Two have the same.
	for _, player in { ann, cid } do
		game.clients[player]:console("attempt to call a nil value (global 'setreadonly')", "error")
	end
	-- More than anyone can read.
	for _ = 1, 5 do
		for line = 1, 500 do
			game.clients[bob]:console(`x = {line}`, "error")
		end
		game:run(1)
	end
	game:run(100)
	assert(game:count("Console") == 0)
	expectStatus(game, bob, "healthy")

	local off = Clients.new({
		configure = function(config)
			config.AntiCheat.Checks = { Console = "off" }
		end,
	})
	local dan = off:join("Dan")
	off:run(30)
	off.clients[dan]:console("attempt to call a nil value (global 'getrawmetatable')", "error")
	off:run(100)
	assert(off:count("Console") == 0)
end)

test(
	"sizes, values and speeds that differ on a device are found, and the same for everyone aren't",
	function()
		local game = Clients.new()
		local bob, ann = game:join("Bob"), game:join("Ann")
		askOnly(game, { { 3 }, { 15, 10 }, { 5 }, { 4 } })
		game:run(60)
		assert(#game.place.incidents == 0)
		local container = game:find(bob, "Body")
		game.clients[bob]:hook("GetAttribute", function(original, self, name)
			return if self == container and name == "Value" then 5 else original(self, name)
		end)
		game:run(60)
		assert(game:count("C10", bob) > 0, "an old value was taken")
		assert(ann.Parent)
		game.world:assertNoErrors()
	end
)

-- Panic

test(
	"two kinds of hooks at once: the scripts stop, staff hear of it, and nothing happens before a live test",
	function()
		local game = Clients.new()
		local bob, ann = game:join("Bob"), game:join("Ann")
		askOnly(game, { { 1, 2 }, { 15 }, { 7, 5 }, { 8 } })
		game:run(8)
		game.clients[bob]:hook("GetAttribute", function(original, self, ...)
			if self.Name == "Secret" then
				return nil
			end
			return original(self, ...)
		end)
		game:run(90)
		assert(game:count("Panic", bob) == 1, `{game:count("Panic", bob)} times`)
		expectStatus(game, bob, "panic")
		assert(game.Beat.Trusted(bob), "it wasn't tried in Roblox yet")
		assert(#game.world.kicks == 0)
		game:assertClean(ann)
	end
)

test("one kind alone is no panic, however long it lasts", function()
	local game = Clients.new({ live = true })
	local bob = game:join("Bob")
	askOnly(game, { { 1, 2 }, { 15 }, { 1, 7 }, { 8 } })
	game:run(8)
	game.clients[bob]:hook("IsA", function(original, ...)
		return original(...)
	end)
	game:run(400)
	assert(game:count("Panic") == 0 and #game.world.kicks == 0)
	expectStatus(game, bob, "healthy")
end)

test("a method that was odd from the start is no reason for a panic", function()
	local game = Clients.new({ live = true })
	local Players = game.place.players
	assert(Players == nil)
	local bob = game:join("Bob", { boot = false })
	local side = game.world:clientOf(Instances.record(bob))
	side.hooks = {
		GetAttribute = function(original, self, ...)
			if self.Name == "Secret" then
				return nil
			end
			return original(self, ...)
		end,
	}
	game.clients[bob] = game.world:bootClient(bob)
	askOnly(game, { { 1, 2 }, { 15 }, { 1, 7 }, { 8 } })
	game:run(200)
	assert(game:count("Panic") == 0)
	expectStatus(game, bob, "healthy")
	game.world:assertNoErrors()
end)

--- Somebody whose scripts say that they are tampered with, in a place where everything may act.
local function startPanic(isSuppressed)
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	local bob = game:join("Bob")
	game:joinOthers(3)
	askOnly(game, { { 1, 2 }, { 15 }, { 7, 5 }, { 8 } })
	game:run(8)
	game.clients[bob]:hook("GetAttribute", function(original, self, ...)
		if self.Name == "Secret" then
			return nil
		end
		return original(self, ...)
	end)
	if isSuppressed then
		game.clients[bob]:hook("FireServer", function(original, remote, message, ...)
			if typeof(message) == "buffer" and buffer.readu8(message, 0) == 7 then
				return nil
			end
			return original(remote, message, ...)
		end)
	end
	return game, bob
end

for _, isSuppressed in { false, true } do
	test(
		`after a panic {if isSuppressed then "that was held back" else "that arrived"} it ends as silence`,
		function()
			local game, bob = startPanic(isSuppressed)
			local second = 0
			while bob.Parent and second < 560 do
				game:run(10)
				second += 10
			end
			assert(#game.world.kicks == 1, `{#game.world.kicks} kicks after {second} seconds`)
			assert(second >= 300, `after {second} seconds already`)
			assert(string.find(game.world.kicks[1].message, "K-12", 1, true), game.world.kicks[1].message)
		end
	)
end

-- Silence

for _, isRare in { true, false } do
	test(
		`nothing answers any more, {if isRare then "where that never happens" else "where nobody knows yet"}`,
		function()
			local game = Clients.new({ live = true })
			game:noteSessions(if isRare then 1000 else 50)
			local bob, ann = game:join("Bob"), game:join("Ann")
			game:joinOthers(2)
			game:run(40)
			game:block(bob, table.unpack(SCRIPTS))
			game:run(260)
			assert(#game.world.kicks == 0 and game:count("Silence") == 0, "too early")
			game:run(220)
			assert(game:count("Silence", bob) == 1, `{game:count("Silence", bob)} times`)
			if isRare then
				assert(#game.world.kicks == 1 and string.find(game.world.kicks[1].message, "K-12", 1, true))
				assert(
					not string.find(string.lower(game.world.kicks[1].message), "cheat", 1, true),
					"it says why"
				)
			else
				assert(#game.world.kicks == 0)
				expectStatus(game, bob, "silent")
			end
			game:assertClean(ann)
		end
	)
end

test("two who go silent together are most likely the server's fault", function()
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	local bob, ann = game:join("Bob"), game:join("Ann")
	game:join("Cid")
	game:run(40)
	game:block(bob, table.unpack(SCRIPTS))
	game:block(ann, table.unpack(SCRIPTS))
	game:run(480)
	assert(#game.world.kicks == 0 and game:count("Silence") == 0)
end)

test("silence is only told until it was tried in Roblox", function()
	local game = Clients.new()
	game:noteSessions(1000)
	local bob = game:join("Bob")
	game:join("Ann")
	game:run(40)
	game:block(bob, table.unpack(SCRIPTS))
	game:run(480)
	assert(game:count("Silence", bob) == 1 and #game.world.kicks == 0)
end)

-- Mistakes of our own, and turning it off

test("a mistake in the server's part ends it for that player, and is held against nobody", function()
	local game = Clients.new({ live = true })
	game:noteSessions(1000)
	local bob, ann = game:join("Bob"), game:join("Ann")
	game:run(30)
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local ask = Answers.Ask
	Answers.Ask = function(device, ...)
		assert(device.Player ~= bob, "a mistake")
		return ask(device, ...)
	end
	game:run(400)
	expectStatus(game, bob, "off")
	expectStatus(game, ann, "healthy")
	assert(#game.place.incidents == 0 and #game.notices == 0 and #game.world.kicks == 0)
end)

test("it can be turned off in Config and with ;acmode client", function()
	local off = Clients.new({
		configure = function(config)
			config.AntiCheat.Client = false
		end,
	})
	local bob = off:join("Bob")
	off:run(90)
	expectStatus(off, bob, "off")
	assert(not off:find(bob, "Link") and not off:find(bob, "Face"))
	off.world:assertNoErrors()

	local game = Clients.new()
	local ann = game:join("Ann")
	game:run(40)
	assert(game:find(ann, "Link"))
	local Calibration = game.place:module("AntiCheat.Calibration")
	local function set(isOn)
		game.world:await(function()
			Calibration.SetClient(isOn)
		end)
	end
	set(false)
	game:run(3)
	expectStatus(game, ann, "off")
	assert(not game:find(ann, "Link") and not game:find(ann, "Engine"), "they are still there")
	set(true)
	game:run(60)
	expectStatus(game, ann, "healthy")
	game:assertClean()
end)

Harness.finish()
