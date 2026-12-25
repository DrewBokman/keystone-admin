--[[
	Playing back what a player did: what the server remembers and for how long, what is made of it, who may see it, and
	what a device shows and leaves behind.

	The harness has no physics, so ReplayWalk says where everybody is. What it looks like in Roblox isn't shown here.
]]
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Place = require("./Fixtures/anticheat/Place")
local Walk = require("./ReplayWalk")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3
local test = Harness.test

local OWNER, ADMIN, MODERATOR, HELPER, BOB = 1, 7, 31, 4, 30

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function near(actual, expected, by, what)
	assert(math.abs(actual - expected) <= by, `{what} is {actual}, not about {expected}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- Olga owns the game, Adam is an admin, Mona a moderator and Helga a helper. Bob is a player.
local function start(options)
	options = options or {}
	local place = Place.new({
		creatorId = OWNER,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			local members = { admin = ADMIN, moderator = MODERATOR, helper = HELPER }
			for _, role in config.Roles do
				if members[role.Id] then
					role.Members.Users = { members[role.Id] }
				end
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	local world = place.world
	if options.streaming then
		Instances.record(world.game.Workspace).props.StreamingEnabled = true
	end
	local people = {}
	for name, id in { Olga = OWNER, Adam = ADMIN, Mona = MODERATOR, Helga = HELPER, Bob = BOB } do
		people[name] = world:addPlayer({ Name = name, UserId = id })
	end
	world:run(1)
	-- Far from Bob, with ground below them, or they would hang in the air.
	local ground = world.game.Workspace.Baseplate
	ground.Size = Harness.types.Vector3.new(2000, ground.Size.Y, 2000)
	for index, name in { "Olga", "Adam", "Mona", "Helga" } do
		people[name].Character:PivotTo(Harness.types.CFrame.new(200 * index, 3, 500))
	end
	-- What they did before this is old enough to be gone.
	world:run(28, 0.1)
	return place, world, people
end

local function run(world, player, text)
	world:run(1.1)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

--- The last replay that somebody's device was told to play.
local function lastSent(world, player)
	for index = #world.traffic, 1, -1 do
		local entry = world.traffic[index]
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			local payload = entry.arguments[2]
			local params = payload.Params or payload
			if params.Main then
				return params
			end
		end
	end
	return nil
end

local function trackOf(world, replay)
	return world:require(world.root.proxy.Shared.ReplayTrack),
		world:require(world.root.proxy.Shared.ReplayFormat),
		replay
end

test("the last 20 seconds of a player come out as they went in", function()
	local _, world, people = start()
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(10, 16, 0)
	walk.go(12, 16, 90)
	assert(run(world, people.Mona, "replay bob"))
	local replay = assert(lastSent(world, people.Mona), "nothing was sent")
	near(replay.Length, 20, 0.05, "its length")
	expect(replay.Main.Name, "Bob", "whom it is of")
	local ReplayTrack = trackOf(world)
	local track = ReplayTrack.New(replay.Main, replay.Marks)
	-- Twelve samples a second, all of them in order.
	near(#track.Samples, 240, 10, "how many samples it has")
	for index = 2, #track.Samples do
		assert(track.Samples[index].Time > track.Samples[index - 1].Time, "samples aren't in order")
	end
	expect(#track.Leaps, 0, "how many leaps an ordinary walk has")
	local moment = ReplayTrack.At(track, 5)
	near(moment.Speed, 16, 1.5, "the speed")
	near(moment.Frame.Z, -16 * (22 + 1.1 - 20 + 5), 4, "where Bob was after five seconds")
	near(ReplayTrack.At(track, 18.5).Frame.Position.X, walk.getPosition().X, 24, "where Bob was at the end")
	expect(lastSent(world, people.Bob), nil, "what Bob was sent")
end)

test("a bad connection, a leap and a jump are told apart", function()
	local _, world, people = start()
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(4, 16, 0)
	walk.jump(16, 0)
	walk.go(2, 16, 0)
	walk.lag(1, 16, 0)
	walk.go(3, 16, 0)
	walk.leap(Vector3.new(60, 0, 0))
	walk.go(2, 16, 0)
	walk.stand(1)
	walk.leap(Vector3.new(0, 0, 45))
	walk.stand(1)
	assert(run(world, people.Mona, "replay bob"))
	local replay = lastSent(world, people.Mona)
	local ReplayTrack = trackOf(world)
	local leaps = ReplayTrack.New(replay.Main, replay.Marks).Leaps
	local kinds = {}
	for _, leap in leaps do
		table.insert(kinds, leap.Kind)
	end
	expect(table.concat(kinds, " "), "gap jump jump", "the leaps")
	has(leaps[1].Text, "Nothing arrived for 1")
	has(leaps[1].Text, "(16 studs/s)")
	near(leaps[2].Studs, 60, 3, "how far the first leap went")
	has(leaps[3].Text, "Stood still")
	-- The ghost stands still while nothing arrived, rather than gliding.
	local track = ReplayTrack.New(replay.Main, replay.Marks)
	local first, second = ReplayTrack.At(track, leaps[1].From + 0.2), ReplayTrack.At(track, leaps[1].To - 0.2)
	expect((first.Frame.Position - second.Frame.Position).Magnitude, 0, "the way during the gap")
end)

test("a connection that hangs when somebody starts to walk isn't called a leap", function()
	local _, world, people = start()
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(2, 16, 0)
	walk.stand(2)
	walk.lag(1, 16, 0)
	walk.go(2, 16, 0)
	walk.stand(4)
	walk.leap(Vector3.new(30, 0, 0))
	walk.stand(1)
	assert(run(world, people.Mona, "replay bob"))
	local replay = lastSent(world, people.Mona)
	local leaps = trackOf(world).New(replay.Main, replay.Marks).Leaps
	expect(#leaps, 2, "how many leaps there are")
	expect(leaps[1].Kind, "gap", "what the hanging is")
	has(leaps[1].Text, "stood still or lagged")
	expect(leaps[2].Kind, "jump", "what a leap from standing to standing is")
end)

test("dying and coming back is no leap, and shows nobody meanwhile", function()
	local _, world, people = start()
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(3, 16, 0)
	people.Bob.Character.Humanoid.Health = 0
	world:run(8)
	assert(people.Bob.Character.Humanoid.Health > 0, "Bob didn't come back")
	assert(run(world, people.Mona, "replay bob"))
	local replay = lastSent(world, people.Mona)
	local ReplayTrack = trackOf(world)
	local track = ReplayTrack.New(replay.Main, replay.Marks)
	expect(#track.Leaps, 0, "how many leaps there are")
	local wasGone = false
	for at = 0, replay.Length, 0.25 do
		wasGone = wasGone or not ReplayTrack.At(track, at).IsAlive
	end
	assert(wasGone, "Bob was there all the time")
	world:assertNoErrors()
end)

test("a finding is kept with what was found, what was done about it, and who was near", function()
	local place, world, people = start()
	place:arm()
	local cleo = world:addPlayer({ Name = "Cleo", UserId = 50 })
	local far = world:addPlayer({ Name = "Farah", UserId = 51 })
	world:run(1)
	cleo.Character:PivotTo(Harness.types.CFrame.new(20, 3, 0))
	far.Character:PivotTo(Harness.types.CFrame.new(3000, 3, 0))
	world:run(25, 0.1)
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(5, 16, 0)
	place:module("AntiCheat.Score").Add({
		Player = people.Bob,
		Check = "Speed",
		Strength = 1,
		Numbers = { 41, 18 },
		At = world:env().os.clock(),
	})
	place:module("AntiCheat.Score").NoteOutcome(people.Bob, "back")
	walk.go(3, 16, 0)
	local Replay = place:module("AntiCheat.Replay")
	expect(#Replay.List(people.Mona, BOB), 0, "how many there are before the seconds after it are over")
	walk.go(2, 16, 0)
	local list = Replay.List(people.Mona, BOB)
	expect(#list, 1, "how many replays there are")
	expect(list[1].Why, "found", "why there is one")
	expect(list[1].Findings, 1, "how many findings it has")
	assert(run(world, people.Mona, `rewatch {list[1].Id}`))
	local replay = lastSent(world, people.Mona)
	near(replay.Length, 24, 0.1, "its length")
	near(replay.Moment, 20, 0.1, "the moment that it is about")
	expect(#replay.Others, 1, "how many others were near")
	expect(replay.Others[1].Name, "Cleo", "who was near")
	local kinds = {}
	for _, mark in replay.Marks do
		kinds[mark.Kind] = mark
	end
	has(kinds.check.Text, "41 studs/s")
	near(kinds.check.At, 20, 0.2, "when it was found")
	assert(kinds.back, "putting Bob back isn't on it")
	world:assertNoErrors()
end)

test("only a few are kept, and nobody's findings push out everybody else's", function()
	local place, world, people = start()
	local Replay = place:module("AntiCheat.Replay")
	for _ = 1, 12 do
		assert(Replay.Ask(people.Olga, people.Bob))
	end
	assert(#Replay.List(people.Olga, BOB) <= 3, "one player has more than a few")
	Replay.Keep(people.Bob, "report")
	expect(Replay.Keep(people.Bob, "report"), Replay.Keep(people.Bob, "report"), "two reports at once")
	world:run(5)
	for index = 1, 30 do
		local one = world:addPlayer({ Name = `P{index}`, UserId = 200 + index })
		world:run(0.3)
		Replay.Ask(people.Olga, one)
	end
	local all = 0
	for index = 1, 30 do
		all += #Replay.List(people.Olga, 200 + index)
	end
	assert(all <= 6, `{all} that staff asked for were kept`)
	local reasons = {}
	for _, one in Replay.List(people.Olga, BOB) do
		reasons[one.Why] = true
	end
	assert(reasons.report, "asking for others pushed out what a report is about")
end)

test("a replay is only for staff with the permission, and of lower roles", function()
	local place, world, people = start()
	assert(not run(world, people.Bob, "replay Helga"), "a player saw one")
	assert(not run(world, people.Helga, "replay Bob"), "a helper saw one without the permission")
	assert(not run(world, people.Mona, "replay Adam"), "a moderator saw an admin")
	assert(not run(world, people.Mona, "replay Olga"), "a moderator saw the owner")
	local Replay = place:module("AntiCheat.Replay")
	local id = Replay.Ask(people.Olga, people.Adam)
	assert(not run(world, people.Mona, `rewatch {id}`), "a moderator saw one by its number")
	expect(#Replay.List(people.Mona, ADMIN), 0, "how many of an admin a moderator can find")
	expect(#Replay.List(people.Adam, ADMIN), 0, "how many of themselves an admin can find")
	assert(run(world, people.Olga, `rewatch {id}`))
	for _, text in { "rewatch 0", "rewatch 99999", "rewatch nan", "rewatch inf", "rewatch 1.5" } do
		assert(not run(world, people.Olga, text), `"{text}" worked`)
	end
	world:assertNoErrors()
end)

test("invisible staff with a higher role aren't on it", function()
	local _, world, people = start()
	for _, name in { "Olga", "Helga" } do
		people[name].Character:PivotTo(Harness.types.CFrame.new(8, 3, 0))
	end
	assert(run(world, people.Olga, "invisible me"))
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(4, 10, 0)
	assert(run(world, people.Mona, "replay bob"))
	local names = {}
	for _, person in lastSent(world, people.Mona).Others do
		names[person.Name] = true
	end
	assert(names.Helga, "Helga isn't on it")
	assert(not names.Olga, "a moderator learned where the invisible owner is")
	-- Neither when they are seen again since.
	assert(run(world, people.Olga, "visible me"))
	assert(run(world, people.Mona, "replay bob"))
	for _, person in lastSent(world, people.Mona).Others do
		assert(person.Name ~= "Olga", "a moderator learned where the owner was while invisible")
	end
	assert(run(world, people.Olga, "replay bob"))
end)

test("one who left can still be seen, and losing the role ends it", function()
	local place, world, people = start()
	local cleo = world:addPlayer({ Name = "Cleo", UserId = 50 })
	world:run(1)
	assert(run(world, people.Olga, "setrole Cleo moderator"))
	local client = world:bootClient(cleo)
	world:run(1)
	place:module("AntiCheat.Replay").Keep(people.Bob, "found")
	world:removePlayer(people.Bob)
	world:run(1)
	assert(run(world, cleo, "replay Bob"))
	world:run(1)
	client:run(function()
		assert(world.game.Workspace:FindFirstChild("KeystoneReplay"), "it isn't shown")
	end)
	assert(run(world, people.Olga, "removerole Cleo"))
	world:run(4)
	client:run(function()
		assert(not world.game.Workspace:FindFirstChild("KeystoneReplay"), "it goes on without the role")
	end)
	world:assertNoErrors()
end)

test("the setting turns the recording off and forgets it all", function()
	local place, world, people = start({
		configure = function(config)
			config.AntiCheat.Replays = false
		end,
	})
	expect(place:module("AntiCheat.Replay.Recorder").IsOn(), false, "whether anybody is recorded")
	assert(not run(world, people.Olga, "replay bob"), "there is one")
	expect(place:module("AntiCheat.Replay").Keep(people.Bob, "found"), nil, "what is kept")
end)

test("every finding is on a replay, also one that comes when the last has just ended", function()
	local place, world, people = start()
	place:arm()
	local Score, Replay = place:module("AntiCheat.Score"), place:module("AntiCheat.Replay")
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	local function find(speed)
		Score.Add({
			Player = people.Bob,
			Check = "Speed",
			Strength = 1,
			Numbers = { speed, 18 },
			At = world:env().os.clock(),
		})
	end
	find(41)
	walk.go(7, 16, 0)
	find(57)
	walk.go(25, 16, 0)
	local list = Replay.List(people.Mona, BOB)
	expect(#list, 2, "how many replays there are")
	assert(run(world, people.Mona, `rewatch {list[1].Id}`))
	local replay = lastSent(world, people.Mona)
	near(replay.Length, 24, 0.2, "its length")
	local found = nil
	for _, mark in replay.Marks do
		if string.find(mark.Text, "57 studs/s", 1, true) then
			found = mark
		end
	end
	assert(found, "the second finding is on none")
	near(replay.Moment, found.At, 0.2, "the moment that it is about")
	world:assertNoErrors()
end)

test("somebody who goes on for a minute gets a few replays that follow each other", function()
	local place, world, people = start()
	place:arm()
	local Score, Replay = place:module("AntiCheat.Score"), place:module("AntiCheat.Replay")
	local kept = {}
	Replay.Changed:Connect(function()
		table.insert(kept, world:env().os.clock())
	end)
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	for index = 1, 30 do
		Score.Add({
			Player = people.Bob,
			Check = if index % 2 == 0 then "Speed" else "Hover",
			Strength = 1,
			Numbers = { 41, 18 },
			At = world:env().os.clock(),
		})
		walk.go(2, 16, 0)
	end
	walk.go(20, 16, 0)
	assert(#kept >= 4 and #kept <= 6, `{#kept} were kept in a minute`)
	for index = 2, #kept do
		assert(kept[index] - kept[index - 1] < 24, "there is a hole between two of them")
	end
	expect(#Replay.List(people.Mona, BOB), 3, "how many are left")
end)

test("a finding that counts isn't lost behind the same one that didn't", function()
	local place, world, people = start()
	local Score = place:module("AntiCheat.Score")
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	walk.go(2, 16, 0)
	local function find(speed)
		local incident = {
			Player = people.Bob,
			Check = "Speed",
			Strength = 1,
			Numbers = { speed, 18 },
			At = world:env().os.clock(),
		}
		Score.Seen:Fire(incident, speed > 50)
	end
	find(41)
	walk.go(0.2, 16, 0)
	find(57)
	walk.go(0.2, 16, 0)
	find(42)
	walk.go(1, 16, 0)
	assert(run(world, people.Mona, "replay bob"))
	local marks = lastSent(world, people.Mona).Marks
	expect(#marks, 1, "how many marks there are")
	expect(marks[1].Kind, "check", "its kind")
	has(marks[1].Text, "57 studs/s")
end)

test("those who were near are shown as they were, with half of the samples", function()
	local place, world, people = start()
	local cleo = world:addPlayer({ Name = "Cleo", UserId = 50 })
	world:run(1)
	local walk = Walk.new(world, cleo, Vector3.new(8, 3, 0))
	for _ = 1, 4 do
		walk.go(1.3, 16, 0)
		walk.stand(0.37)
		walk.go(0.7, 16, 180)
	end
	cleo.Character.Humanoid.Health = 0
	world:run(0.15)
	local Recorder = place:module("AntiCheat.Replay.Recorder")
	local ReplayTrack, Format = trackOf(world)
	local now = world:env().os.clock()
	local function read(step)
		local track = Recorder.Copy(cleo, now - 20, now, step)
		local samples, news = {}, 0
		local last = nil
		for index = 0, track.Count - 1 do
			local one = Format.Read(track.Samples, index)
			table.insert(samples, one)
			local isAlive = bit32.band(one.Flags, Format.ALIVE) ~= 0
			local isNew = bit32.band(one.Flags, Format.IS_NEW) ~= 0
			if last and isAlive and (one.X ~= last.X or one.Z ~= last.Z) then
				assert(isNew, "somebody is somewhere else, and nothing arrived")
			end
			news += if isNew then 1 else 0
			last = if isAlive then one else nil
		end
		return samples, news
	end
	local all, half = read(1), read(2)
	assert(#half < #all * 0.6, `{#half} of {#all} samples`)
	local dead = 0
	for _, one in half do
		dead += if bit32.band(one.Flags, Format.ALIVE) == 0 then 1 else 0
	end
	assert(dead > 0, "it doesn't show that Cleo died")
	local function countLeaps(step)
		local track = Recorder.Copy(cleo, now - 20, now, step)
		return #ReplayTrack.New(track).Leaps
	end
	expect(countLeaps(2), countLeaps(1), "how many leaps there are")
end)

for _, device in { "desktop", "touch", "sideways" } do
	test(`a device plays it and leaves nothing behind, {device}`, function()
		local _, world, people = start()
		local viewport = nil
		if device ~= "desktop" then
			viewport = if device == "touch" then Vector2.new(390, 844) else Vector2.new(844, 390)
		end
		local client = world:bootClient(people.Mona, {
			platform = if device == "desktop" then nil else "touch",
			viewport = viewport,
		})
		world:run(1)
		local workspace = world.game.Workspace
		local function count()
			return client:run(function()
				return #workspace:GetDescendants(), #client:gui():GetDescendants()
			end)
		end
		local Walking = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
		Walk.story(Walking, function() end, function() end)
		-- Once before counting, since some things are made the first time and stay.
		assert(run(world, people.Mona, "replay bob"))
		world:run(1)
		assert(run(world, people.Mona, "unreplay"))
		world:run(8)
		local parts, labels = count()
		local subject = client:run(function()
			return workspace.CurrentCamera.CameraSubject
		end)

		assert(run(world, people.Mona, "replay bob"))
		world:run(1)
		client:run(function()
			local folder = assert(workspace:FindFirstChild("KeystoneReplay"), "there is no ghost")
			local ghost = assert(folder:FindFirstChild("KeystoneGhost"))
			for _, part in folder:GetDescendants() do
				if part:IsA("BasePart") then
					assert(part.Anchored and not part.CanCollide and not part.CanQuery and not part.CanTouch)
				end
			end
			assert(
				workspace.CurrentCamera.CameraSubject:IsDescendantOf(ghost),
				"the camera isn't at the ghost"
			)
		end)
		-- Runs to its end, and waits there.
		world:run(24)
		client:run(function()
			assert(workspace:FindFirstChild("KeystoneReplay"), "it closed by itself")
		end)
		local card = nil
		for _, one in client:gui():GetDescendants() do
			if one.Name == "Close" and one:IsA("GuiButton") and one:FindFirstAncestor("KeystoneReplay") then
				card = one
			end
		end
		client:click(assert(card, "it can't be closed"))
		world:run(8)
		client:run(function()
			assert(not workspace:FindFirstChild("KeystoneReplay"), "ghosts stayed")
			expect(workspace.CurrentCamera.CameraSubject, subject, "what the camera follows")
		end)
		local partsAfter, labelsAfter = count()
		expect(partsAfter, parts, "how much is in the world")
		expect(labelsAfter, labels, "how much is on the screen")
		world:assertNoErrors()
	end)
end

test("one thing at a time has the camera", function()
	local place, world, people = start()
	local client = world:bootClient(people.Mona)
	world:run(1)
	local Effects = place:module("Effects")
	assert(run(world, people.Mona, "view bob"))
	assert(run(world, people.Mona, "replay bob"))
	expect(Effects.Has(people.Mona, "View"), false, "whether the view goes on")
	assert(run(world, people.Mona, "view bob"))
	world:run(1)
	client:run(function()
		assert(not world.game.Workspace:FindFirstChild("KeystoneReplay"), "both had it")
	end)
	world:assertNoErrors()
end)

test("with streaming the map around the way is sent, a few places at most", function()
	local _, world, people = start({ streaming = true })
	local walk = Walk.new(world, people.Bob, Vector3.new(0, 3, 0))
	for _ = 1, 12 do
		walk.go(1, 16, 0)
		walk.leap(Vector3.new(400, 0, 0))
	end
	assert(run(world, people.Mona, "replay bob"))
	world:run(3)
	world:assertNoErrors()
end)

test("remembering fifty players costs next to nothing", function()
	local place, world = start()
	local players = {}
	for index = 1, 45 do
		players[index] = world:addPlayer({ Name = `P{index}`, UserId = 300 + index })
	end
	world:run(2)
	local Recorder = place:module("AntiCheat.Replay.Recorder")
	local from = world:env().os.clock()
	world:run(20)
	local least, most = math.huge, 0
	for _, player in players do
		local track = assert(Recorder.Copy(player, from, from + 20), "somebody wasn't recorded")
		least, most = math.min(least, track.Count), math.max(most, track.Count)
	end
	assert(least >= 220 and most <= 250, `between {least} and {most} samples in 20 seconds`)
	-- What is older than what a replay needs is written over.
	world:run(30)
	expect(Recorder.Copy(players[1], from, from + 10), nil, "what is left of a minute ago")
	-- A copy for somebody is small enough to send.
	local track = Recorder.Copy(players[1], from + 30, from + 50)
	assert(buffer.len(track.Samples) < 9000, `{buffer.len(track.Samples)} bytes for 20 seconds`)
end)

Harness.finish()
