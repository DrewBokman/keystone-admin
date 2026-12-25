--[[
	Guard for the experience's own remotes, prompts, hits and hazards, and what watches Keystone's own remotes:
	traffic, decoys, tools, errors in handlers and the setup report.

	The score and the kick are replaced here, so that only what is found and refused is tested. There is no physics
	and no real prompt or click: the events come in as they would from a device that nobody can trust.
]]
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Place = require("./Fixtures/anticheat/Place")

local test = Harness.test
local Enum, Vector3, CFrame = Harness.types.Enum, Harness.types.Vector3, Harness.types.CFrame

-- The harness only lets a character hold one tool, as an honest device does. The tests need the other kind.
Instances.parented.Tool = nil

local function same(actual, expected, what)
	assert(actual == expected, `{what or "value"}: got {tostring(actual)}, expected {tostring(expected)}`)
end

--- A place whose score takes everything that isn't in `declined`, with every check armed.
local function newPlace(options)
	local place = Place.new(options)
	place:arm()
	place.declined, place.kicks, place.notes = {}, {}, {}
	place:module("AntiCheat.Score").Add = function(incident)
		table.insert(place.incidents, incident)
		return not place.declined[incident.Check]
	end
	place:module("AntiCheat.Actions").Kick = function(player, code)
		table.insert(place.kicks, { Player = player, Code = code, At = place.world.scheduler.now })
		return true
	end
	place:module("AntiCheat.Notices").Note = function(player, check, text)
		table.insert(place.notes, { Player = player, Check = check, Text = text })
	end
	place.Guard = place:module("AntiCheat.Guard")
	return place
end

--- Lets players join and waits until their roles are known.
local function join(place, ...)
	local players = {}
	for index, name in { ... } do
		players[index] = place:join(name)
	end
	place.world:run(1)
	return table.unpack(players)
end

--- Makes an instance on the server.
local function make(place, className, properties, parent)
	local instance = place.world:env().Instance.new(className)
	for name, value in properties or {} do
		instance[name] = value
	end
	instance.Parent = parent or place.world.game:GetService("Workspace")
	return instance
end

local function newRemote(place, className)
	return make(place, className or "RemoteEvent", {}, place.world.game:GetService("ReplicatedStorage"))
end

local function newPart(place, position, size, properties)
	local part = make(place, "Part", { Anchored = true, Size = size or Vector3.new(2, 2, 2) })
	part.CFrame = CFrame.new(position)
	for name, value in properties or {} do
		part[name] = value
	end
	return part
end

--- Has an event of an instance arrive on the server, as the engine does it.
local function fire(place, instance, event, ...)
	Instances.fire(Instances.record(instance), event, nil, ...)
	place.world:flush()
end

--- Puts a player somewhere, long enough ago that no earlier place counts.
local function put(place, player, position)
	place.world:moveCharacter(player, position)
	place.world:run(2)
end

------------------------------------------------------------------------------------------- arguments

test("every kind of argument is checked", function()
	local place = newPlace()
	local Rules = place:module("AntiCheat.Guard.Rules")
	local workspace = place.world.game:GetService("Workspace")
	local part = newPart(place, Vector3.new(0, 5, 0))
	local loose = make(place, "Folder", {}, place.world.game:GetService("ReplicatedStorage"))
	local nan, inf = 0 / 0, math.huge

	-- rule, value, what is wrong with it
	for index, case in
		{
			{ "string", "a" },
			{ "string", 1, "type" },
			{ "string", nil, "type" },
			{ { Type = "string", Optional = true }, nil },
			{ { Type = "string", Optional = true }, 5, "type" },
			{ { Type = "string", MaxLength = 3 }, "abc" },
			{ { Type = "string", MaxLength = 3 }, "abcd", "value" },
			{ { Type = "string", OneOf = { "a", "b" } }, "b" },
			{ { Type = "string", OneOf = { "a", "b" } }, "c", "value" },
			{ "number", -1.5 },
			{ "number", "1", "type" },
			{ "number", nan, "value" },
			{ "number", inf, "value" },
			{ "number", -inf, "value" },
			{ { Type = "number", Min = 0, Max = 10 }, 0 },
			{ { Type = "number", Min = 0, Max = 10 }, 10 },
			{ { Type = "number", Min = 0, Max = 10 }, 10.1, "value" },
			{ { Type = "number", Min = 0, Max = 10 }, -0.1, "value" },
			{ { Type = "number", Min = 0, Max = 10 }, nan, "value" },
			{ "integer", 3 },
			{ "integer", 3.5, "value" },
			{ "integer", nan, "value" },
			{ "integer", inf, "value" },
			{ "boolean", false },
			{ "boolean", 0, "type" },
			{ "Vector3", Vector3.new(1, 2, 3) },
			{ "Vector3", Vector3.new(1, nan, 3), "value" },
			{ "Vector3", Vector3.new(inf, 0, 0), "value" },
			{ "Vector3", CFrame.new(1, 2, 3), "type" },
			{ "CFrame", CFrame.new(1, 2, 3) },
			{ "CFrame", CFrame.new(1, nan, 3), "value" },
			{ "Instance", part },
			{ "Instance", {}, "type" },
			-- What was destroyed meanwhile arrives as nil, for honest players too.
			{ "Instance", nil, "value" },
			{ { Type = "Instance", IsA = "BasePart" }, part },
			{ { Type = "Instance", IsA = "Model" }, part, "value" },
			{ { Type = "Instance", Under = workspace }, part },
			{ { Type = "Instance", Under = workspace }, loose, "value" },
		}
	do
		same(Rules.Check(case[1], case[2]), case[3], `case {index}`)
	end
end)

test("rules with a mistake are refused at once, so that nothing is left open", function()
	local place = newPlace()
	local remote = newRemote(place)
	local function complains(rules, text)
		local ok, problem = pcall(place.Guard.Remote, remote, rules, function() end)
		assert(not ok, `"{text}" was accepted`)
		assert(string.find(tostring(problem), text, 1, true), `expected "{text}", got "{problem}"`)
	end
	complains({}, "need Args")
	complains({ Args = {}, rate = 5 }, 'no rule "rate"')
	complains({ Args = { "text" } }, `"text" isn't a type`)
	complains({ Args = { { Type = "string", Max = 5 } } }, `Max doesn't go with "string"`)
	complains({ Args = { { Type = "number", Maximum = 5 } } }, 'no condition "Maximum"')
	complains({ Args = {}, Rate = 0 }, "Rate must be")
	complains({ Args = {}, Burst = 5 }, "needs a Rate")
	complains({ Args = { "string" }, Near = 1 }, "isn't an Instance")
	complains({ Args = {}, Near = "Shop" }, "Near must be")
	-- None of them connected anything, so the remote still keeps what comes.
	place.world:fireRemote(join(place, "Bob"), remote, "text")
	assert(next(Instances.record(remote).queues), "something listens")
end)

test("only calls that follow the rules reach the handler", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote = newRemote(place)
	local got = {}
	place.Guard.Remote(remote, {
		Args = { { Type = "string", MaxLength = 5 }, { Type = "integer", Min = 1, Max = 9, Optional = true } },
		Check = function(_, name)
			return name ~= "never"
		end,
	}, function(player, ...)
		same(player, bob)
		table.insert(got, table.pack(...))
	end)

	place.world:fireRemote(bob, remote, "apple", 3)
	place.world:fireRemote(bob, remote, "pear")
	place.world:fireRemote(bob, remote, "pear", nil, nil)
	same(#got, 3)
	same(got[1][2], 3)

	place.world:fireRemote(bob, remote, "apples", 3)
	place.world:fireRemote(bob, remote, "apple", 10)
	place.world:fireRemote(bob, remote, "apple", 0 / 0)
	place.world:fireRemote(bob, remote, "never")
	same(#place.incidents, 0, "incidents for values that anyone can send")

	place.world:fireRemote(bob, remote, 5)
	same(place:count("Arguments", bob), 1)
	same(place.incidents[1].Numbers[1], 1)
	-- Again and again is one incident in ten seconds.
	for _ = 1, 20 do
		place.world:fireRemote(bob, remote)
	end
	same(place:count("Arguments", bob), 1)
	place.world:run(11)
	place.world:fireRemote(bob, remote, "apple", 3, "more")
	same(place:count("Arguments", bob), 2)
	same(place.incidents[2].Numbers[1], 3)
	same(#got, 3)
	place.world:assertNoErrors()
end)

test("a remote function answers, and gives nothing for refused calls", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote = newRemote(place, "RemoteFunction")
	place.Guard.Remote(remote, { Args = { "number" } }, function(_, number)
		place.world:env().task.wait(0.2)
		return number * 2
	end)
	same(place.world:invokeRemote(bob, remote, 4), 8)
	same(place.world:invokeRemote(bob, remote, "4"), nil)
	place.world:assertNoErrors()
end)

test("three players with the same wrong kind of value are a mistake of the game", function()
	local place = newPlace()
	local players = { join(place, "Ann", "Bob", "Cat", "Dan") }
	local remote, other = newRemote(place), newRemote(place)
	place.Guard.Remote(remote, { Args = { "number" } }, function() end)
	place.Guard.Remote(other, { Args = { "number" } }, function() end)
	for _, player in players do
		place.world:fireRemote(player, remote, "1")
		place.world:run(11)
		place.world:fireRemote(player, remote, "1")
	end
	same(place:count("Arguments", players[3]), 0)
	same(place:count("Arguments", players[4]), 0)
	-- From then on it says nothing about the first two either.
	local before = #place.incidents
	place.world:run(11)
	place.world:fireRemote(players[1], remote, "1")
	same(#place.incidents, before)
	-- Another remote is another matter.
	place.world:fireRemote(players[1], other, "1")
	same(#place.incidents, before + 1)
	-- The developer hears of it once.
	local said = place.world:clearErrors()
	same(#said, 1)
	assert(string.find(said[1].message, "from several players", 1, true), said[1].message)
end)

test("nobody gets points for what Dex can do, but the call is refused all the same", function()
	local place = newPlace({ creatorId = 77 })
	local owner = place:join("Olga", { UserId = 77 })
	place.world:run(1)
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = { "number" } }, function()
		called += 1
	end)
	place.world:fireRemote(owner, remote, "1")
	same(called, 0)
	same(#place.incidents, 0)
end)

------------------------------------------------------------------------------------------------ rate

test("calls that come too fast are refused, and only far too many are a sign", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = {}, Rate = 5 }, function()
		called += 1
	end)
	-- A connection that stood still for five seconds delivers all of it at once.
	for _ = 1, 25 do
		place.world:fireRemote(bob, remote)
	end
	same(called, 10, "calls at once")
	-- Clicking as fast as a person can for half a minute.
	for _ = 1, 30 * 15 do
		place.world:fireRemote(bob, remote)
		place.world:run(1 / 15)
	end
	same(place:count("Rate"), 0, "for a person")
	-- Nobody clicks sixty times a second.
	called = 0
	for _ = 1, 25 * 60 do
		place.world:fireRemote(bob, remote)
		place.world:step(1 / 60)
	end
	assert(called >= 120 and called <= 140, `{called} calls in 25 seconds`)
	assert(place:count("Rate", bob) >= 1, "a flood wasn't noticed")
	assert(place.incidents[1].Numbers[1] > 20, tostring(place.incidents[1].Numbers[1]))
	same(place.incidents[1].Numbers[2], 5)
	place.world:assertNoErrors()
end)

test("a remote that everybody calls too often is no sign", function()
	local place = newPlace()
	local players = { join(place, "Ann", "Bob", "Cat") }
	local remote = newRemote(place)
	place.Guard.Remote(remote, { Args = {}, Rate = 5 }, function() end)
	for _, player in players do
		for _ = 1, 11 * 40 do
			place.world:fireRemote(player, remote)
			place.world:step(1 / 40)
		end
	end
	same(place:count("Rate", players[2]), 1)
	same(place:count("Rate", players[3]), 0)
end)

test("calls at exactly the allowed rate all arrive", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = {}, Rate = 10, Burst = 1 }, function()
		called += 1
	end)
	for _ = 1, 100 do
		place.world:fireRemote(bob, remote)
		place.world:run(0.1)
	end
	same(called, 100)
end)

-------------------------------------------------------------------------------------------- distance

test("something far away can't be used", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local shop = newPart(place, Vector3.new(100, 3, 0), Vector3.new(10, 6, 10))
	local fixed, named = newRemote(place), newRemote(place)
	local called = 0
	local function handler()
		called += 1
	end
	place.Guard.Remote(fixed, { Args = {}, Near = shop }, handler)
	place.Guard.Remote(named, { Args = { "Instance" }, Near = 1 }, handler)

	-- 20 studs from its side, not from its middle.
	put(place, bob, Vector3.new(76, 3, 0))
	place.world:fireRemote(bob, fixed)
	place.world:fireRemote(bob, named, shop)
	same(called, 2)

	put(place, bob, Vector3.new(0, 3, 0))
	place.world:fireRemote(bob, fixed)
	place.world:fireRemote(bob, named, shop)
	same(called, 2)
	same(place:count("Reach", bob), 2)
	same(math.round(place.incidents[1].Numbers[1]), 95)
	-- Any device can call what it finds. Naming something that is far away takes more than that.
	same(place.incidents[1].Strength, 0.25)
	same(place.incidents[2].Strength, 1)

	-- Things that aren't anywhere in the world are near to nobody, and no sign of anything.
	local template = make(place, "Part", {}, place.world.game:GetService("ReplicatedStorage"))
	place.world:fireRemote(bob, named, template)
	place.world:fireRemote(bob, named, place.world.game:GetService("Workspace"))
	same(called, 2)
	same(place:count("Reach"), 2)
end)

test("all of something large can be used, also what comes after the first few hundred parts", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	for _, kind in { "Model", "Folder" } do
		local shop = make(place, kind)
		for index = 0, 499 do
			local tile = newPart(
				place,
				Vector3.new(200 + (index // 10) * 4, 0, (index % 10) * 4),
				Vector3.new(4, 1, 4)
			)
			tile.Parent = shop
		end
		local fixed, named = newRemote(place), newRemote(place)
		local called = 0
		local function handler()
			called += 1
		end
		place.Guard.Remote(fixed, { Args = {}, Near = shop }, handler)
		place.Guard.Remote(named, { Args = { "Instance" }, Near = 1 }, handler)
		local function use()
			called = 0
			place.world:fireRemote(bob, fixed)
			place.world:fireRemote(bob, named, shop)
			return called
		end

		put(place, bob, Vector3.new(396, 3.5, 20))
		same(use(), 2, `{kind}: on its last row`)
		put(place, bob, Vector3.new(200, 3.5, 20))
		same(use(), 2, `{kind}: on its first row`)
		same(place:count("Reach"), 0, `{kind}: near`)

		-- 26 studs from the last row, and far from what is looked at first. That is hardly too far.
		put(place, bob, Vector3.new(424, 3.5, 20))
		same(use(), 0, `{kind}: a little too far`)
		same(place:count("Reach"), 2, `{kind}: a little too far`)
		for _, incident in place.incidents do
			if incident.Check == "Reach" then
				same(math.round(incident.Numbers[1]), 26, `{kind}: how far`)
				assert(incident.Strength < 0.5, `{kind}: {incident.Strength} for a few studs`)
			end
		end
		place.incidents = {}
		put(place, bob, Vector3.new(0, 3.5, 20))
		same(use(), 0, `{kind}: far away`)
		same(place:count("Reach"), 2, `{kind}: far away`)
		same(place.incidents[#place.incidents].Strength, 1, `{kind}: far away`)
		place.incidents = {}
	end
end)

test("a large thing whose first few hundred instances aren't parts can be used", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local shop = make(place, "Folder")
	for index = 0, 399 do
		local shelf = make(place, "Model", {}, shop)
		newPart(place, Vector3.new(200 + (index // 10) * 4, 0, (index % 10) * 4), Vector3.new(4, 1, 4)).Parent =
			shelf
	end
	local remote = newRemote(place)
	local called = 0
	place.Guard.Remote(remote, { Args = {}, Near = shop }, function()
		called += 1
	end)
	for x, expected in { [200] = 1, [356] = 1, [0] = 0 } do
		called = 0
		put(place, bob, Vector3.new(x, 3.5, 20))
		place.world:fireRemote(bob, remote)
		same(called, expected, `at {x}`)
	end
	same(place:count("Reach"), 0, "nobody knows how far it was")

	-- Something without any part is nowhere, and says nothing about anybody.
	local nothing = make(place, "Folder")
	for _ = 1, 400 do
		make(place, "Model", {}, nothing)
	end
	local other = newRemote(place)
	place.Guard.Remote(other, { Args = {}, Near = nothing }, function()
		called += 1
	end)
	called = 0
	place.world:fireRemote(bob, other)
	same(called, 0, "near to nothing")
	same(place:count("Reach"), 0, "nothing to measure")
end)

test("a player at no place at all is near to nothing", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = {}, Near = newPart(place, Vector3.zero) }, function()
		called += 1
	end)
	place:module("AntiCheat.Movement").PositionAt = function()
		return Vector3.new(0 / 0, 0, 0)
	end
	place.world:moveCharacter(bob, Vector3.new(0 / 0, 0 / 0, 0 / 0))
	place.world:fireRemote(bob, remote)
	same(called, 0)
end)

test("the dead can't do what needs somebody alive", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = {}, Alive = true }, function()
		called += 1
	end)
	place.world:fireRemote(bob, remote)
	bob.Character.Humanoid.Health = 0
	place.world:fireRemote(bob, remote)
	same(called, 1)
	same(#place.incidents, 0)
end)

------------------------------------------------------------------------------- prompts, clicks, touch

local function newPrompt(place, position, properties)
	local part = newPart(place, position)
	local prompt = make(place, "ProximityPrompt", { MaxActivationDistance = 10 }, part)
	for name, value in properties or {} do
		prompt[name] = value
	end
	local calls = { count = 0 }
	place.Guard.Prompt(prompt, function()
		calls.count += 1
	end)
	return prompt, calls
end

test("a prompt works nearby and not from afar", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local prompt, calls = newPrompt(place, Vector3.new(50, 3, 0))
	put(place, bob, Vector3.new(41, 3, 0))
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 1)
	prompt.Enabled = false
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 1, "while it is off")
	prompt.Enabled = true
	put(place, bob, Vector3.new(0, 3, 0))
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 1, "from afar")
	same(place:count("Reach", bob), 1)
end)

test("a prompt doesn't work through a wall, but it does over one that a camera looks across", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local prompt, calls = newPrompt(place, Vector3.new(50, 3, 0))
	put(place, bob, Vector3.new(43, 3, 0))
	local wall = newPart(place, Vector3.new(46, 20, 0), Vector3.new(1, 60, 60))
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 0, "through a wall")
	same(#place.incidents, 0, "a wall is no sign of cheating")

	wall.Transparency = 0.7
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 1, "through a window")
	wall.Transparency = 0
	wall.CanCollide = false
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 2, "through a curtain")
	wall.CanCollide = true
	wall.Size = Vector3.new(1, 6, 60)
	wall.CFrame = CFrame.new(46, 3, 0)
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 3, "over a counter")
	wall.Size = Vector3.new(1, 60, 60)
	prompt.RequiresLineOfSight = false
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 4, "when it doesn't need to be seen")
end)

test("a prompt has to be held, once the server hears about holding", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local prompt, calls = newPrompt(place, Vector3.new(0, 3, 6), { HoldDuration = 2 })
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(3, 3, 0))
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 1, "while nobody knows whether that is announced")

	fire(place, prompt, "PromptButtonHoldBegan", ann)
	place.world:run(2)
	fire(place, prompt, "Triggered", ann)
	same(calls.count, 2)
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 2, "without holding")
	fire(place, prompt, "PromptButtonHoldBegan", bob)
	place.world:run(0.3)
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 2, "held too briefly")
	-- The end can arrive earlier than it was, compared with the beginning.
	fire(place, prompt, "PromptButtonHoldBegan", bob)
	place.world:run(1.7)
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 3, "on an uneven connection")
	same(#place.incidents, 0)
end)

test("holding a prompt only counts from nearby, and not after letting go", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local prompt, calls = newPrompt(place, Vector3.new(0, 3, 6), { HoldDuration = 2 })
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(200, 3, 0))
	-- Starting from anywhere, and being there just for the end.
	fire(place, prompt, "PromptButtonHoldBegan", bob)
	place.world:run(3)
	put(place, bob, Vector3.new(3, 3, 0))
	fire(place, prompt, "Triggered", bob)
	same(calls.count, 0, "started from afar")
	fire(place, prompt, "PromptButtonHoldBegan", ann)
	place.world:run(0.2)
	fire(place, prompt, "PromptButtonHoldEnded", ann)
	place.world:run(3)
	fire(place, prompt, "Triggered", ann)
	same(calls.count, 0, "let go of long ago")
	-- The two events of a real one can arrive in any order.
	fire(place, prompt, "PromptButtonHoldBegan", ann)
	place.world:run(2)
	fire(place, prompt, "PromptButtonHoldEnded", ann)
	place.world:run(0.1)
	fire(place, prompt, "Triggered", ann)
	same(calls.count, 1)
end)

test("a click detector works within its distance", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local folder = make(place, "Folder")
	newPart(place, Vector3.new(500, 3, 0)).Parent = folder
	newPart(place, Vector3.new(30, 3, 0)).Parent = folder
	local detector = make(place, "ClickDetector", { MaxActivationDistance = 32 }, folder)
	local count = 0
	place.Guard.Click(detector, function()
		count += 1
	end)
	put(place, bob, Vector3.new(0, 3, 0))
	place.world:clickDetector(bob, detector)
	place.world:flush()
	same(count, 1, "one of its parts is near")
	put(place, bob, Vector3.new(-100, 3, 0))
	place.world:clickDetector(bob, detector)
	place.world:flush()
	same(count, 1)
	same(place:count("Reach", bob), 1)
end)

test("touching something needs to have been there", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local coin = newPart(place, Vector3.new(60, 3, 0))
	local count = 0
	place.Guard.Touch(coin, function(player)
		same(player, bob)
		count += 1
	end)
	put(place, bob, Vector3.new(58, 3, 0))
	place.world:touch(coin, bob.Character.HumanoidRootPart)
	place.world:flush()
	same(count, 1)
	put(place, bob, Vector3.new(0, 3, 0))
	place.world:touch(coin, bob.Character.HumanoidRootPart)
	place.world:touch(coin, newPart(place, Vector3.new(60, 5, 0)))
	place.world:flush()
	same(count, 1)
	same(place:count("Reach", bob), 1)
end)

------------------------------------------------------------------------------------------------ hits

--- Has the history of positions give what a function says, by player and seconds ago.
local function withHistory(place, positions)
	place:module("AntiCheat.Movement").PositionAt = function(player, ago)
		return positions[player](ago)
	end
end

test("a hit needs range, and what a bad connection makes of it is allowed", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local rules = { Range = 10 }
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(9, 3, 0))
	same(place.Guard.Hit(ann, bob, rules), true)
	put(place, bob, Vector3.new(30, 3, 0))
	local ok, reason = place.Guard.Hit(ann, bob, rules)
	same(ok, false)
	same(reason, "They were too far apart.")
	same(place:count("Reach", ann), 1)
	same(place:count("Reach", bob), 0)
	same(place.Guard.Hit(ann, ann, rules), false)

	-- Bob runs away at 16 studs a second. On Ann's screen he was still 14 studs away, 0.75 seconds ago: the ping
	-- of 0.4 and what smoothing and a late sample add. His own ping has nothing to do with it.
	place.world:setPing(ann, 0.4)
	withHistory(place, {
		[ann] = function()
			return Vector3.new(0, 3, 0)
		end,
		[bob] = function(ago)
			return Vector3.new(14 + (0.75 - ago) * 16, 3, 0)
		end,
	})
	place.world:moveCharacter(bob, Vector3.new(14 + 0.75 * 16, 3, 0))
	same(place.Guard.Hit(ann, bob, rules), true, "at the edge with a ping of 0.4")
	same(place:count("Reach", ann), 1)

	-- A ping of five seconds is no better than one of 0.4.
	place.world:setPing(ann, 5)
	withHistory(place, {
		[ann] = function()
			return Vector3.new(0, 3, 0)
		end,
		[bob] = function(ago)
			return Vector3.new(if ago > 1 then 5 else 60, 3, 0)
		end,
	})
	place.world:moveCharacter(bob, Vector3.new(60, 3, 0))
	same(place.Guard.Hit(ann, bob, rules), false, "with a ping of 5")
end)

test("nobody gets more range by claiming to be fast", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(40, 3, 0))
	ann.Character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(1e6, 0, 0)
	same(place.Guard.Hit(ann, bob, { Range = 10 }), false)
	-- Nor by jumping around.
	withHistory(place, {
		[ann] = function(ago)
			return Vector3.new(-1000 * ago, 3, 0)
		end,
		[bob] = function()
			return Vector3.new(40, 3, 0)
		end,
	})
	same(place.Guard.Hit(ann, bob, { Range = 10 }), false)
	same(place:count("Reach", ann), 2)
end)

test("nobody hits or uses anything right after being somewhere else at once", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local rules = { Range = 10 }
	local Movement = place:module("AntiCheat.Movement")
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(5, 3, 0))
	local prompt, calls = newPrompt(place, Vector3.new(0, 3, 6))
	Movement.HasBlinked = function(player)
		return player == ann
	end
	local ok, reason = place.Guard.Hit(ann, bob, rules)
	same(ok, false)
	same(reason, "They were somewhere else a moment ago.")
	fire(place, prompt, "Triggered", ann)
	same(calls.count, 0)
	-- Finding that is up to the checks for movement, and being hit is nobody's fault.
	same(place:count("Reach"), 0)
	same(place.Guard.Hit(bob, ann, rules), true)
end)

test("a hit can need a free line, and has a cooldown for each victim", function()
	local place = newPlace()
	local ann, bob, cat = join(place, "Ann", "Bob", "Cat")
	put(place, ann, Vector3.new(0, 3, 0))
	put(place, bob, Vector3.new(8, 3, 0))
	put(place, cat, Vector3.new(0, 3, 8))
	local wall = newPart(place, Vector3.new(4, 5, 0), Vector3.new(1, 20, 6))
	local rules = { Range = 10, NeedsSight = true, Cooldown = 1 }
	local ok, reason = place.Guard.Hit(ann, bob, rules)
	same(ok, false)
	same(reason, "Something was in between.")
	wall:Destroy()
	same(place.Guard.Hit(ann, bob, rules), true)
	same(place.Guard.Hit(ann, bob, rules), false, "at once again")
	same(place.Guard.Hit(ann, cat, rules), true, "another one with the same swing")
	place.world:run(1)
	same(place.Guard.Hit(ann, bob, rules), true)
	same(#place.incidents, 0)

	bob.Character.Humanoid.Health = 0
	same(place.Guard.Hit(ann, bob, rules), false, "somebody dead")
end)

---------------------------------------------------------------------------------- hazard, own, once

test("a hazard hurts whoever stands on it, and nobody beside it", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local lava = newPart(place, Vector3.new(100, 0, 0), Vector3.new(20, 2, 20))
	put(place, ann, Vector3.new(100, 3, 0))
	put(place, bob, Vector3.new(120, 3, 0))
	local function health(player)
		return player.Character.Humanoid.Health
	end
	local before = health(ann)
	place.Guard.Hazard(lava, 20)
	place.world:run(2)
	local lost = before - health(ann)
	assert(lost > 30 and lost < 45, `lost {lost} in two seconds`)
	same(health(bob), 100)
	lava.CanTouch = false
	place.world:run(0.5)
	before = health(ann)
	place.world:run(1)
	assert(health(ann) >= before, "it hurt while it was off")
	lava:Destroy()
	place.world:run(1)
	assert(not pcall(place.Guard.Hazard, lava, 0 / 0))
	place.world:assertNoErrors()
end)

test("what is somebody's own is in their backpack or character", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local tool = make(place, "Tool", {}, ann.Backpack)
	local handle = make(place, "Part", { Name = "Handle" }, tool)
	same(place.Guard.Own(ann, tool), true)
	same(place.Guard.Own(ann, handle), true)
	same(place.Guard.Own(bob, tool), false)
	same(place.Guard.Own(ann, ann.Backpack), false)
	tool.Parent = ann.Character
	same(place.Guard.Own(ann, tool), true)
	tool.Parent = place.world.game:GetService("Workspace")
	same(place.Guard.Own(ann, tool), false)
	same(place.Guard.Own(ann, "tool"), false)
end)

test("once is once in so many seconds, also after rejoining", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local Once = place.Guard.Once
	same(Once(ann, "daily", 100), true)
	same(Once(ann, "daily", 100), false)
	same(Once(ann, "other", 100), true)
	same(Once(bob, "daily", 100), true)
	local userId = ann.UserId
	place.world:removePlayer(ann)
	place.world:run(70)
	ann = place:join("Ann", { UserId = userId })
	same(Once(ann, "daily", 100), false)
	place.world:run(31)
	same(Once(ann, "daily", 100), true)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ errors

test("an error in a handler is shown, and only blamed on odd values that nobody else sends", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	local function broken(isFunction)
		local remote = newRemote(place, if isFunction then "RemoteFunction" else "RemoteEvent")
		place.Guard.Remote(remote, { Args = { "string" } }, function()
			error("broken on purpose")
		end)
		return remote
	end

	local ordinary = broken()
	place.world:fireRemote(ann, ordinary, "apple")
	local said = place.world:clearErrors()
	same(#said, 1)
	assert(string.find(said[1].message, "broken on purpose", 1, true), said[1].message)
	place.world:fireRemote(ann, ordinary, "\0")
	same(place:count("ServerErrors"), 0, "after an ordinary value broke it too")

	local odd = broken()
	place.world:fireRemote(ann, odd, string.rep("x", 5000))
	same(place:count("ServerErrors", ann), 1)
	place.world:fireRemote(bob, odd, "a\0b")
	same(place:count("ServerErrors", bob), 0)
	place.world:fireRemote(ann, odd, "a\0b")
	same(place:count("ServerErrors", ann), 1)

	-- The player learns nothing about the error.
	same(place.world:invokeRemote(ann, broken(true), "apple"), nil)
	place.world:clearErrors()
end)

test("IDs and times aren't odd", function()
	local Rules = newPlace():module("AntiCheat.Guard.Rules")
	same(Rules.IsOdd(117023139832275), false)
	same(Rules.IsOdd(1.8e12), false)
	same(Rules.IsOdd("grüße"), false)
	same(Rules.IsOdd(1e300), true)
	same(Rules.IsOdd("\255\254"), true)
	same(Rules.IsOdd(Vector3.new(1e7, 0, 0)), true)
end)

----------------------------------------------------------------------------------------------- traffic

test("requests are counted by kind", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local Traffic = place:module("AntiCheat.Traffic")
	local request = Harness.remotes(place.world).Request
	for _ = 1, 3 do
		place.world:invokeRemote(bob, request, "run", ";ping")
	end
	place.world:invokeRemote(bob, request, "nonsense")
	Traffic.Count(bob, "own")
	same(Traffic.Expected(bob).run, 3)
	same(Traffic.Expected(bob)[""], 1)
	same(Traffic.Expected(bob).own, 1)
	place.world:removePlayer(bob)
	place.world:run(0.1)
	Traffic.Count(bob, "own")
	same(next(Traffic.Expected(bob)), nil, "after leaving")
end)

--- Sends so many requests in each second, for some seconds.
local function flood(place, player, perSecond, seconds, kind)
	local request, answers = Harness.remotes(place.world).Request, {}
	for _ = 1, seconds * 10 do
		for _ = 1, perSecond // 10 do
			place.world:startRemote(answers, player, request, kind or "nonsense")
		end
		place.world:run(0.1)
	end
end

test("a flood lasts five seconds, and less is none", function()
	local place = newPlace()
	local ann, bob = join(place, "Ann", "Bob")
	flood(place, ann, 90, 8)
	flood(place, ann, 300, 3)
	place.world:run(5)
	flood(place, ann, 10, 2)
	same(place:count("Flood"), 0)
	flood(place, bob, 150, 7)
	same(place:count("Flood", bob), 1)
	assert(math.abs(place.incidents[1].Numbers[1] - 150) < 15, tostring(place.incidents[1].Numbers[1]))
end)

test("asking for Dex is a flood unless it is open", function()
	local place = newPlace({ creatorId = 77 })
	local owner = place:join("Olga", { UserId = 77 })
	local bob = join(place, "Bob")
	flood(place, bob, 150, 7, "dex")
	same(place:count("Flood", bob), 1)
	assert(place.world:await(place:module("Dex").Open, owner))
	flood(place, owner, 150, 7, "dex")
	same(place:count("Flood", owner), 0)
end)

test("calling a remote that only sends is a sign, but not from someone with Dex", function()
	local place = newPlace({ creatorId = 77 })
	local owner = place:join("Olga", { UserId = 77 })
	local bob = join(place, "Bob")
	local push = Harness.remotes(place.world).Push
	place.world:fireRemote(owner, push, "toast")
	same(#place.incidents, 0)
	for _ = 1, 50 do
		place.world:fireRemote(bob, push, "toast")
	end
	same(place:count("Direction", bob), 1)
	place.world:run(11)
	place.world:fireRemote(bob, push)
	same(place:count("Direction", bob), 2)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ decoys

--- The remotes next to Keystone's own that nothing uses.
local function getDecoys(place)
	local remotes = Harness.remotes(place.world)
	local decoys = {}
	for _, child in remotes.Folder:GetChildren() do
		if child:IsA("RemoteEvent") and child ~= remotes.Push then
			table.insert(decoys, child)
		end
	end
	return decoys
end

test("one call to a decoy is a kick, some time later", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local decoys = getDecoys(place)
	same(#decoys, 2)
	place.world:run(15)
	local at = place.world.scheduler.now
	place.world:fireRemote(bob, decoys[1])
	place.world:fireRemote(bob, decoys[2], "anything")
	same(place:count("Decoy", bob), 1)
	place.world:run(19)
	same(#place.kicks, 0, "kicks before 20 seconds")
	place.world:run(42)
	same(#place.kicks, 1)
	same(place.kicks[1].Player, bob)
	same(place.kicks[1].Code, "K-11")
	assert(place.kicks[1].At - at >= 20 and place.kicks[1].At - at <= 61, tostring(place.kicks[1].At - at))
	place.world:assertNoErrors()
end)

test("a decoy in a player's own container works the same", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	local container = make(place, "ScreenGui", {}, bob.PlayerGui)
	local Decoys = place:module("AntiCheat.Decoys")
	Decoys.Give(bob, container)
	Decoys.Give(bob, container)
	same(#container:GetChildren(), 2)
	place.world:fireRemote(bob, container:GetChildren()[1])
	same(place:count("Decoy"), 0, "just received")
	same(#place.notes, 1)
	place.world:run(11)
	place.world:fireRemote(bob, container:GetChildren()[1])
	same(place:count("Decoy"), 1)
end)

test("a decoy only leaves a line in the log when it may not have been a cheat", function()
	local function expectNothing(excuse, options, prepare)
		local place = newPlace(options)
		local player = place:join("Bob", { UserId = 5 })
		place.world:run(15)
		if prepare then
			prepare(place, player)
		end
		for _ = 1, 3 do
			place.world:fireRemote(player, getDecoys(place)[1])
		end
		same(#place.notes, 1)
		assert(string.find(place.notes[1].Text, excuse, 1, true), place.notes[1].Text)
		place.world:run(70)
		same(place:count("Decoy"), 0)
		same(#place.kicks, 0)
	end
	expectNothing("in Studio", { isStudio = true })
	-- May open Dex.
	expectNothing("may use Dex", { creatorId = 5 })
	-- Had it open, and isn't allowed to any more.
	expectNothing("may use Dex", nil, function(place, player)
		local Permissions = place:module("Permissions")
		local has, allowed = Permissions.Has, true
		Permissions.Has = function(who, permission)
			return (allowed and who == player) or has(who, permission)
		end
		assert(place.world:await(place:module("Dex").Open, player))
		place.world:invokeRemote(player, Harness.remotes(place.world).Request, "dex", "changes")
		allowed = false
		place:module("Dex").Close(player)
		place.world:run(2)
		same(place:module("Dex").IsOpen(player), false)
	end)
end)

test("asking for Dex doesn't help somebody who can't open it", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	place.world:run(15)
	place.world:invokeRemote(bob, Harness.remotes(place.world).Request, "dex", "changes")
	place.world:fireRemote(bob, getDecoys(place)[1])
	same(place:count("Decoy", bob), 1)
end)

test("three players at a decoy are a script of the game, and nobody is kicked", function()
	local place = newPlace()
	local players = { join(place, "Ann", "Bob", "Cat") }
	place.world:run(15)
	for _, player in players do
		place.world:fireRemote(player, getDecoys(place)[1])
	end
	place.world:run(70)
	same(place:count("Decoy"), 2)
	same(#place.kicks, 0)
end)

test("leaving before the kick only puts it off", function()
	local place = newPlace()
	local bob = place:join("Bob", { UserId = 5 })
	place.world:run(15)
	place.world:fireRemote(bob, getDecoys(place)[1])
	place.world:run(5)
	place.world:removePlayer(bob)
	place.world:run(120)
	same(#place.kicks, 0)
	local again = place:join("Bob", { UserId = 5 })
	place.world:run(70)
	same(#place.kicks, 1)
	same(place.kicks[1].Player, again)
	-- Not for ever.
	place.world:fireRemote(again, getDecoys(place)[1])
	place.world:run(5)
	place.world:removePlayer(again)
	place.world:step(3700)
	place:join("Bob", { UserId = 5 })
	place.world:run(70)
	same(#place.kicks, 1)
end)

test("nobody excuses a cheater by calling a decoy early, or by having done so long ago", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	place.world:run(15)
	-- Friends who join and call it right away.
	for index = 1, 4 do
		local friend = place:join(`Friend{index}`)
		place.world:fireRemote(friend, getDecoys(place)[1])
	end
	same(place:count("Decoy"), 0)
	place.world:fireRemote(bob, getDecoys(place)[1])
	same(place:count("Decoy", bob), 1)
	place.world:run(70)
	same(#place.kicks, 1)

	-- Two who did it an hour ago aren't the beginning of a crowd.
	local other = newPlace()
	local first, second, third = join(other, "Ann", "Cat", "Dan")
	other.world:run(15)
	other.world:fireRemote(first, getDecoys(other)[1])
	other.world:fireRemote(second, getDecoys(other)[1])
	other.world:step(3700)
	other.world:run(1)
	other.world:fireRemote(third, getDecoys(other)[1])
	same(other:count("Decoy", third), 1)
end)

test("a decoy doesn't kick when the score or the mode says no", function()
	for _, how in { "declined", "mode", "exempt" } do
		local place = newPlace({
			configure = function(config)
				if how == "mode" then
					config.AntiCheat.Checks = { Decoy = "notice" }
				elseif how == "exempt" then
					config.AntiCheat.Exempt = { Users = { 5 } }
				end
			end,
		})
		place.declined.Decoy = how == "declined"
		local bob = place:join("Bob", { UserId = 5 })
		place.world:run(15)
		place.world:fireRemote(bob, getDecoys(place)[1])
		place.world:run(70)
		same(#place.kicks, 0, how)
	end
end)

------------------------------------------------------------------------------------------------- tools

local function hold(place, player, ...)
	for _, name in { ... } do
		make(place, "Tool", { Name = name }, player.Character)
	end
end

local function toolsOf(container)
	local names = {}
	for _, child in container:GetChildren() do
		if child:IsA("Tool") then
			table.insert(names, child.Name)
		end
	end
	table.sort(names)
	return table.concat(names, " ")
end

test("of several tools at once only the last one stays", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	hold(place, bob, "A", "B", "C")
	place.world:run(1.5)
	same(toolsOf(bob.Character), "C")
	same(toolsOf(bob.Backpack), "A B")
	same(place:count("Tools", bob), 1)
	same(place.incidents[1].Numbers[1], 3)
end)

test("nothing is put away where that is normal, or where the check only watches", function()
	for _, how in { "declined", "mode" } do
		local place = newPlace({
			configure = function(config)
				config.AntiCheat.Checks = if how == "mode" then { Tools = "notice" } else {}
			end,
		})
		place.declined.Tools = how == "declined"
		local bob = join(place, "Bob")
		hold(place, bob, "A", "B")
		place.world:run(10)
		same(toolsOf(bob.Character), "A B", how)
		same(place:count("Tools"), 1, how)
	end
end)

test("changing tools quickly is no incident", function()
	local place = newPlace()
	local bob = join(place, "Bob")
	-- Always two at the moment of the look, but never the same two.
	for index = 1, 30 do
		hold(place, bob, `Tool{index}`)
		local old = bob.Character:FindFirstChild(`Tool{index - 2}`)
		if old then
			old.Parent = bob.Backpack
		end
		place.world:run(0.5)
	end
	same(place:count("Tools"), 0)
end)

------------------------------------------------------------------------------------------------ doctor

test("the setup report names what has no guard, problems first, and changes nothing", function()
	local place = newPlace()
	local players = { join(place, "Ann", "Bob", "Cat") }
	local Doctor = place:module("AntiCheat.Doctor")
	local function report()
		local findings, lines = place.world:await(Doctor.Report), {}
		for index, finding in findings do
			lines[index] = `{finding.Kind}: {finding.Text}`
		end
		return table.concat(lines, "\n")
	end
	local function contains(text, part)
		assert(string.find(text, part, 1, true), `expected "{part}" in:\n{text}`)
	end
	contains(report(), "ok: Every remote, prompt and click detector")

	local buy, sell = newRemote(place), newRemote(place)
	buy.Name, sell.Name = "Buy", "Sell\nfake line"
	place.Guard.Remote(buy, { Args = { "string" } }, function() end)
	newPart(place, Vector3.zero).Name = "Door"
	make(place, "ProximityPrompt", {}, place.world.game:GetService("Workspace").Door)
	for _, player in players do
		place.world:fireRemote(player, buy, 1)
	end
	place.world:clearErrors()

	local text = report()
	contains(text, "Remotes without a guard: ReplicatedStorage.Sell fake line.")
	contains(text, "Prompts without a guard: Workspace.Door.ProximityPrompt.")
	contains(text, "Buy has a guard without a Rate")
	contains(text, "problem: Buy gets wrong kinds of values from several players")
	contains(text, "Server Authority is off")
	contains(text, "tried in Roblox with two devices: Teleport, Throwing others")
	assert(not string.find(text, ";acstatus", 1, true), "it sends people away from where it is shown")
	for line in string.gmatch(text, "[^\n]+") do
		assert(
			not string.find(line, "Teleport:", 1, true) and not string.find(line, "Throwing others:", 1, true),
			`told twice: {line}`
		)
	end
	assert(not string.find(text, "Large and loose", 1, true), "nothing here is loose")
	local raft = newPart(place, Vector3.new(0, 5, 60), Vector3.new(20, 1, 20), { Anchored = false })
	raft.Name = "Raft"
	newPart(place, Vector3.new(0, 5, 90), Vector3.new(2, 2, 2), { Anchored = false }).Name = "Crate"
	contains(report(), "Large and loose: Workspace.Raft. The device of whoever is near moves them")
	raft:SetNetworkOwner(nil)
	assert(not string.find(report(), "Large and loose", 1, true), "the server moves it now")

	-- Somebody can fly in a chair. Not in one that stands firmly, and vehicles have to be loose.
	local world = place.world.game:GetService("Workspace")
	local function newSeat(name, className, properties)
		local seat = make(place, className, properties, world)
		seat.Name = name
		return seat
	end
	newSeat("Bench", "Seat", { Anchored = true })
	newSeat("Taxi", "Seat", {}):SetNetworkOwner(nil)
	local car = newSeat("Car", "VehicleSeat", {})
	local wheel = newPart(place, Vector3.new(0, 5, 120), nil, { Anchored = false })
	local axle = make(place, "HingeConstraint", {}, car)
	axle.Attachment0, axle.Attachment1 =
		make(place, "Attachment", {}, car), make(place, "Attachment", {}, wheel)
	local loader = newSeat("Loader", "Seat", {})
	make(place, "BodyVelocity", {}, loader)
	assert(not string.find(report(), "Loose seats", 1, true), "none of these can be flown in unseen")
	local chair = newSeat("Chair", "Seat", {})
	local leg = newPart(place, Vector3.new(0, 5, 150), nil, { Anchored = false })
	make(place, "WeldConstraint", { Part0 = chair, Part1 = leg }, chair)
	contains(report(), "Loose seats: Workspace.Chair. Whoever sits in one")
	same(string.sub(text, 1, 8), "problem:")
	assert(not string.find(text, "Keystone.Push", 1, true), "it lists Keystone's own remotes")
	assert(not string.find(text, "Relay", 1, true), "it gives the decoys away")
	place.world:assertNoErrors()
end)

test("Guard refuses the same with the anti-cheat turned off", function()
	local place = newPlace({
		configure = function(config)
			config.AntiCheat.Enabled = false
		end,
	})
	local bob = join(place, "Bob")
	same(#getDecoys(place), 0)
	local remote, called = newRemote(place), 0
	place.Guard.Remote(remote, { Args = { "number" } }, function()
		called += 1
	end)
	place.world:fireRemote(bob, remote, 1)
	place.world:fireRemote(bob, remote, "1")
	same(called, 1)
	same(#place.incidents, 0)
	place.world:assertNoErrors()
end)

Harness.finish()
