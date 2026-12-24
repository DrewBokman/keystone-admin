--!nocheck
--[[
	The scripts of the anti-cheat leave PlayerGui on a device, and what happens where Roblox doesn't let them go on that
	way: nobody honest is blamed or named, and the device ends up with its scripts in PlayerGui.

	The devices are the harness, not Roblox. What nobody knows yet about the real one is an option there, see
	Harness/Instances, and every combination of them is tried here.
]]

local Harness = require("./Harness")
local Clients = require("./Fixtures/anticheat/Clients")
local Emulator = require("./Fixtures/anticheat/Emulator")
local Instances = require("./Harness/Instances")
local test = Harness.test

local SCRIPTS = Emulator.SCRIPTS
local ENGINE = 3

--- A place where everything may act, so that whatever goes wrong would cost somebody their place.
local function start(options)
	options = table.clone(options or {})
	options.live = true
	local game = Clients.new(options)
	game:noteSessions(1000)
	return game
end

local function describe(game, player)
	return `{Emulator.describe(game, player)}. {Emulator.incidents(game, player)}`
end

--- Fails when anything about anyone's device was found or told, or something went wrong.
local function expectNothing(game)
	for _, player in game.players do
		assert(not Emulator.isNoticed(game, player), `{player.Name}: {describe(game, player)}`)
	end
	assert(#game.world.kicks == 0, "somebody was removed")
	game.world:assertNoErrors()
end

--- Fails unless all scripts of these players answer.
local function expectHealthy(game, players)
	for _, player in players or game.players do
		assert(Emulator.status(game, player) == "healthy", `{player.Name}: {describe(game, player)}`)
		for slot, text in game.Beat.GetState(player).Slots do
			assert(text == "Answers", `{player.Name}, {SCRIPTS[slot]}: {text}`)
		end
	end
end

--- What a script on somebody's device sees of the anti-cheat's scripts in the DataModel: how many LocalScripts and
--- how many remotes in PlayerGui, and how many remotes in ReplicatedStorage.
local function look(game, player)
	return game.clients[player]:run(function()
		local inGui, remotes, stored = 0, 0, 0
		for _, instance in player.PlayerGui:GetDescendants() do
			inGui += if instance:IsA("LocalScript") then 1 else 0
			remotes += if instance:IsA("BaseRemoteEvent") then 1 else 0
		end
		for _, instance in game.world.game.ReplicatedStorage:GetChildren() do
			stored += if instance:IsA("BaseRemoteEvent") then 1 else 0
		end
		return inGui, remotes, stored
	end)
end

--- On how many devices each script is away, and on how many it had to stay.
local function count(game, slot)
	local counts = game.Beat.CountAway()[slot]
	return counts.Away, counts.Staying
end

--- A LocalScript of the game that empties PlayerGui.
local function empty(game, player)
	game.clients[player]:run(function()
		player.PlayerGui:ClearAllChildren()
	end)
end

--- The script instance of a slot on the server, which is the same record for all sides.
local function scriptOf(game, player, name)
	local container = game:find(player, name)
	return container:FindFirstChildWhichIsA("LocalScript", true)
end

local function hasEnded(game, player, script)
	local record = Instances.record(script)
	return record.ended ~= nil and record.ended[game.clients[player].side] == true
end

-- When everything works

test("the scripts leave PlayerGui at once, and answer from outside of it", function()
	local game = start()
	local bob, ann = game:join("Bob"), game:join("Ann")
	game.world:run(1)
	local scripts, remotes, stored = look(game, bob)
	assert(scripts == 0 and remotes == 0 and stored == 6, `{scripts} scripts, {remotes} and {stored} remotes`)
	game:run(120)
	expectHealthy(game)
	scripts, remotes, stored = look(game, ann)
	assert(scripts == 0 and remotes == 0 and stored == 8, `{scripts} scripts, {remotes} and {stored} remotes`)
	for slot in SCRIPTS do
		local away, staying = count(game, slot)
		assert(away == 2 and staying == 0, `{SCRIPTS[slot]}: {away} away, {staying} staying`)
	end
	expectNothing(game)
end)

test("nothing that they leave behind ties them to each other", function()
	local game = start()
	local bob = game:join("Bob")
	game:run(70)
	local names = {}
	game.clients[bob]:run(function()
		for _, instance in game.world.game.ReplicatedStorage:GetChildren() do
			if instance:IsA("BaseRemoteEvent") then
				assert(not names[instance.Name], "two have the same name")
				names[instance.Name] = true
				assert(#instance:GetChildren() == 0)
				for name in instance:GetAttributes() do
					assert(name == "Entry" or name == "Value", name)
				end
			end
		end
	end)
	for _, name in SCRIPTS do
		assert(not names[game:find(bob, name).Name], `{name} has the name of its container`)
	end
end)

test("a LocalScript that keeps emptying PlayerGui doesn't stop them", function()
	local game = start()
	game:joinOthers(3)
	local bob = game:join("Bob")
	game:run(3)
	local before = {}
	for _ = 1, 30 do
		empty(game, bob)
		game:run(5)
		for _, name in SCRIPTS do
			local container = game:find(bob, name)
			assert(not before[name] or before[name] == container, `{name} was sent again`)
			before[name] = container
		end
	end
	expectHealthy(game)
	expectNothing(game)
end)

test("a script of the server that empties PlayerGui ends them, and new ones leave it again", function()
	for _, isSpared in { false, true } do
		local game = start({ destroySparesMoved = isSpared })
		local bob = game:join("Bob")
		game:run(70)
		local old = scriptOf(game, bob, "Link")
		bob.PlayerGui:ClearAllChildren()
		game:run(60)
		expectHealthy(game)
		local _, _, stored = look(game, bob)
		assert(isSpared or stored == 8 and hasEnded(game, bob, old), `{stored} remotes`)
		-- What isn't told to stop does it by itself, once nothing has come for long enough.
		game:run(300)
		_, _, stored = look(game, bob)
		assert(stored == 8, `{stored} remotes`)
		assert(select(2, count(game, 1)) == 0, "they had to stay")
		expectNothing(game)
	end
end)

test("the values that the server sets reach a script outside, and a wrong one is still noticed", function()
	local game = start()
	local bob = game:join("Bob")
	local Answers = game.place:module("AntiCheat.Beat.Answers")
	local ask = Answers.Ask
	Answers.Ask = function(device, copies, slots)
		local questions, subject, pushes = ask(device, copies, slots)
		if questions[2] then
			-- Drawn as usual, so that the server sets a new value.
			for _ = 1, 100 do
				if table.find(slots, 2) and copies[2].Board:GetAttribute("Value") ~= device.Value then
					ask(device, copies, slots)
				end
			end
			questions[2] = { { Check = 10, Parameter = 0 } }
		end
		return questions, subject, pushes
	end
	game:run(100)
	expectHealthy(game)
	expectNothing(game)
	game.clients[bob]:hook("GetAttribute", function(original, self, name)
		return if name == "Value" then 7 else original(self, name)
	end)
	game:run(90)
	assert(game:count("C10", bob) > 0, describe(game, bob))
end)

test("turning them off, on, and off again leaves nothing behind", function()
	for _, isSpared in { false, true } do
		local game = start({ destroySparesMoved = isSpared })
		local Calibration = game.place:module("AntiCheat.Calibration")
		local bob = game:join("Bob")
		local isOn = true
		Calibration.IsClientOn = function()
			return isOn
		end
		game:run(70)
		for _ = 1, 2 do
			isOn = false
			game:run(6)
			local _, _, stored = look(game, bob)
			assert(stored == 0, `{stored} remotes are left`)
			assert(game.Beat.GetState(bob).Status == "off")
			isOn = true
			game:run(90)
			expectHealthy(game)
			_, _, stored = look(game, bob)
			assert(stored == 8, `{stored} remotes`)
		end
		expectNothing(game)
	end
end)

test("it can be turned off, and then all is as if there was no such thing", function()
	local game = start()
	game.place:module("AntiCheat.Beat.Hiding").IsOn = false
	local bob = game:join("Bob")
	game:run(90)
	local scripts, remotes, stored = look(game, bob)
	assert(scripts == 4 and remotes == 8 and stored == 0, `{scripts} scripts, {remotes} and {stored} remotes`)
	expectHealthy(game)
	expectNothing(game)
end)

-- When something works in another way than expected

--- What there is to choose from for each thing that nobody knows. The first is what is likely.
local UNKNOWNS = {
	{ Name = "nilScriptsEnd", Values = { false, 0, 100 } },
	{ Name = "nilActorsEnd", Values = { false, 0 } },
	{ Name = "movedRemotesFail", Values = { false, true, "toClient" } },
	{ Name = "moveDropsSent", Values = { false } },
	{ Name = "movedAttributesFail", Values = { false, true } },
	{ Name = "destroySparesMoved", Values = { false, true } },
}

--- Every combination, as a list of options.
local function combine(index)
	if index > #UNKNOWNS then
		return { {} }
	end
	local list = {}
	for _, rest in combine(index + 1) do
		for _, value in UNKNOWNS[index].Values do
			local options = table.clone(rest)
			options[UNKNOWNS[index].Name] = value
			table.insert(list, options)
		end
	end
	return list
end

local function nameOf(options)
	local words = {}
	for _, unknown in UNKNOWNS do
		local value = options[unknown.Name]
		if value then
			table.insert(words, `{unknown.Name} {value}`)
		end
	end
	return if #words > 0 then table.concat(words, ", ") else "all as expected"
end

local combinations = combine(1)
table.insert(combinations, { moveDropsSent = true })
table.insert(combinations, { nilActorsEnd = 100 })
table.insert(combinations, { movedRemotesFail = "toServer" })
for _, options in combinations do
	test(`honest players are fine: {nameOf(options)}`, function()
		local game = start(options)
		game.step = 1 / 20
		game:joinOthers(3)
		-- Where not even its last message arrives, a script is tried twice. So it takes up to two minutes until the last
		-- one, which comes after the first, is sent to stay.
		game:run(if options.nilScriptsEnd == 100 or options.nilActorsEnd == 100 then 280 else 230)
		if not options.movedAttributesFail then
			expectHealthy(game)
		end
		expectNothing(game)
		local fails = options.nilScriptsEnd or options.movedRemotesFail
		for slot in SCRIPTS do
			local isBroken = if slot == ENGINE
				then options.nilActorsEnd or options.movedRemotesFail
				else fails
			local away, staying = count(game, slot)
			assert(
				if isBroken then away == 0 and staying == 3 else staying == 0 or options.movedAttributesFail,
				`{SCRIPTS[slot]}: {away} away, {staying} staying`
			)
		end
	end)
end

test("once it failed for three players, nobody else's scripts leave PlayerGui", function()
	local game = start({ nilScriptsEnd = 0 })
	game:joinOthers(3)
	game:run(100)
	local ann = game:join("Ann")
	game:run(2)
	local scripts = look(game, ann)
	assert(scripts == 2, `{scripts} scripts in PlayerGui`)
	game:run(110)
	scripts = look(game, ann)
	assert(scripts == 3, `{scripts} scripts in PlayerGui`)
	assert(count(game, ENGINE) == 4, "Engine has to stay although it works")
	expectHealthy(game)
	expectNothing(game)
end)

test("one device on which it fails changes nothing for the others", function()
	local game = start()
	game:joinOthers(3)
	local Hiding = game.place:module("AntiCheat.Beat.Hiding")
	game:run(70)
	for userId = 1, 3 do
		Hiding.NoteFailed(9000 + userId, 1)
		assert(Hiding.May(123, 1) == (userId < 3), `{userId} failed`)
	end
	game:joinOthers(1)
	game:run(1)
	Hiding.NoteFine(9100, 1)
	assert(Hiding.May(123, 1), "more devices are fine than not")
	assert(not Hiding.May(9001, 1), "it is tried again for somebody who rejoins")
	assert(Hiding.May(9001, 2), "another script has to stay as well")
end)

test(
	"a script that the server's values don't reach outside is sent again to stay, and nothing else is",
	function()
		local game = start({ movedAttributesFail = true })
		game.step = 1 / 20
		game:joinOthers(2)
		game:run(900)
		for slot, name in SCRIPTS do
			local away, staying = count(game, slot)
			assert(
				if name == "Body" then staying == 2 else away == 2,
				`{name}: {away} away, {staying} staying`
			)
		end
		expectHealthy(game)
		expectNothing(game)
	end
)

test("scripts that can't see each other outside are sent again to stay, and it counts for nothing", function()
	local game = start()
	game:joinOthers(3)
	local bob = game:join("Bob")
	game.clients[bob]:hook("GetAttribute", function(original, self, name)
		return if name == "Entry" and self:IsA("RemoteEvent") then nil else original(self, name)
	end)
	game:run(300)
	expectHealthy(game)
	expectNothing(game)
	-- One that is alone out there does no harm.
	local stays = 0
	for slot in SCRIPTS do
		stays += select(2, count(game, slot))
	end
	assert(stays >= 3, `{stays} stay`)
end)

test("a phone that sleeps with its scripts outside goes on with the same ones", function()
	local game = start()
	local bob = game:join("Bob")
	game:run(70)
	local before = game:containers(bob)
	game.clients[bob]:sleep()
	game:run(900, { still = true })
	game.clients[bob]:wake()
	game:run(60)
	for name, container in game:containers(bob) do
		assert(before[name] == container, `{name} was sent again`)
	end
	expectHealthy(game)
	expectNothing(game)
end)

-- Somebody who stops them on purpose

test("whoever stops them outside has the usual rules after one new copy of each", function()
	local game = start()
	game:joinOthers(3)
	local eve = game:join("Eve")
	game:run(70)
	game:block(eve, table.unpack(SCRIPTS))
	game:run(100)
	assert(not Emulator.isNoticed(game, eve), "the first time counted")
	game:run(420)
	assert(game:count("Silence", eve) == 1 and #game.world.kicks == 1, describe(game, eve))
	for _, player in game.players do
		assert(player == eve or not Emulator.isNoticed(game, player), describe(game, player))
	end
end)

for _, name in { "Link", "Body" } do
	test(`whoever stops only {name} is noticed`, function()
		local game = start()
		game:joinOthers(3)
		local eve = game:join("Eve")
		game:run(70)
		game:block(eve, name)
		game:run(330)
		assert(game:count("Blocked", eve) > 0, describe(game, eve))
	end)
end

test("one after another, scripts that never start don't put off that a device is silent", function()
	local game = start()
	game:joinOthers(3)
	local eve = game:join("Eve", { boot = false })
	local device = Emulator.new(game, eve, function(self, beat)
		self:answer(beat, Emulator.honest(self))
	end)
	Emulator.run(game, 100, { device })
	-- From now on nothing answers. Each script still says for a while that it starts, and then its next copy doesn't.
	device.isMute, device.policy = true, function() end
	local seen = {}
	for _, name in SCRIPTS do
		seen[game:find(eve, name)] = true
	end
	local starts = { Engine = 0, Body = 200, Link = 450, Face = 700 }
	local at = nil
	Emulator.run(game, 700, { device }, function(second)
		for name, seconds in starts do
			local container = eve.Parent and game:find(eve, name)
			if container and not seen[container] then
				seen[container] = true
				if second < seconds then
					game.world:fireRemote(
						eve,
						container:FindFirstChildOfClass("RemoteEvent"),
						Emulator.ready(1)
					)
				end
			end
		end
		at = at or (if game:count("Silence", eve) > 0 then second else nil)
	end)
	assert(at and at <= 480, `it took {at} seconds. {describe(game, eve)}`)
end)

test("a copy that is removed before it could leave is followed by one that leaves", function()
	local game = start()
	game:joinOthers(3)
	local bob = game:join("Bob")
	-- The device gets the channel a moment after the rest, and in between a script of the game empties PlayerGui.
	local Delivery = game.place:module("Delivery")
	local replace = Delivery.Replace
	Delivery.Replace = function(player, ...)
		local channel = replace(player, ...)
		if player == bob then
			Instances.record(channel).hidden = { [game.clients[bob].side] = true }
		end
		return channel
	end
	game:run(3)
	empty(game, bob)
	Delivery.Replace = replace
	for _ = 1, 15 do
		game:run(20)
		empty(game, bob)
	end
	expectHealthy(game)
	expectNothing(game)
	for slot, name in SCRIPTS do
		assert(select(2, count(game, slot)) == 0, `{name} had to stay`)
	end
end)

test("a value that always arrives after the question is no reason to stay", function()
	local game = start()
	local bob = game:join("Bob")
	local last, current = nil, nil
	game.clients[bob]:hook("GetAttribute", function(original, self, name)
		local value = original(self, name)
		if name ~= "Value" then
			return value
		elseif value ~= current then
			last, current = current, value
		end
		return last
	end)
	game:run(900)
	expectHealthy(game)
	expectNothing(game)
	assert(select(2, count(game, 2)) == 0, "Body had to stay")
end)

test("a script that is told to stop is over, wherever its container is", function()
	local game = start({ destroySparesMoved = true })
	local Calibration = game.place:module("AntiCheat.Calibration")
	local bob = game:join("Bob")
	local isOn = true
	Calibration.IsClientOn = function()
		return isOn
	end
	game:run(70)
	local old = {}
	for _, name in SCRIPTS do
		old[name] = scriptOf(game, bob, name)
	end
	isOn = false
	game:run(6)
	for name, script in old do
		assert(hasEnded(game, bob, script), `{name} still listens`)
	end
	expectNothing(game)
end)

test("turning it off takes away what waits to be sent again", function()
	local game = start({ stay = true })
	local Calibration = game.place:module("AntiCheat.Calibration")
	game:joinOthers(3)
	local bob = game:join("Bob")
	local isOn = true
	Calibration.IsClientOn = function()
		return isOn
	end
	game:run(70)
	game:block(bob, "Link")
	-- The copy that this is said about is still there, and the next one comes after a pause.
	for _ = 1, 400 do
		game:run(1)
		if game:count("Blocked", bob) > 0 then
			break
		end
	end
	assert(game:count("Blocked", bob) > 0 and game:find(bob, "Link"))
	isOn = false
	game:run(6)
	for _, name in SCRIPTS do
		assert(not game:find(bob, name), `{name} is still there`)
	end
end)

test("a channel that is destroyed on the device ends its script, and a new one comes", function()
	local game = start()
	local bob = game:join("Bob")
	game:run(70)
	local old = game:find(bob, "Link")
	local channel = old:FindFirstChildOfClass("RemoteEvent")
	game.clients[bob]:run(function()
		channel:Destroy()
	end)
	game:run(90)
	assert(game:find(bob, "Link") ~= old, "it wasn't sent again")
	expectHealthy(game)
	local away, staying = count(game, 1)
	assert(away == 0 and staying == 1, "the new one left as well")
	local _, _, stored = look(game, bob)
	assert(stored == 6, `{stored} remotes`)
	expectNothing(game)
end)

test("staff read in the setup report where the scripts are", function()
	for _, isBroken in { false, true } do
		local game = start({ nilActorsEnd = if isBroken then 0 else nil })
		game:join("Bob")
		game:run(90)
		local Doctor = game.place:module("AntiCheat.Doctor")
		local text = game.world:await(function()
			local lines = {}
			for _, finding in Doctor.Report() do
				table.insert(lines, `{finding.Kind} {finding.Text}`)
			end
			return table.concat(lines, "\n")
		end)
		assert(
			string.find(text, if isBroken then "Engine on 1 of 1" else "ok Keystone's scripts on", 1, true),
			text
		)
	end
end)

Harness.finish()
