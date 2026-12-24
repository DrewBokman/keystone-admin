--[[
	How the server judges what the scripts on players' devices send: the tags, what became of each script in a round,
	what it means when some don't answer, and which answers are wrong. Whole devices are in AntiCheatClient.spec.luau.
]]

local Harness = require("./Harness")
local Place = require("./Fixtures/anticheat/Place")
local test = Harness.test

local LINK, BODY, ENGINE, FACE = 1, 2, 3, 4
local ALL = { LINK, BODY, ENGINE, FACE }

--- One server for the modules that keep nothing between tests.
local place = Place.new()
local Hash = place:module("AntiCheat.Beat.Hash")
local Plan = place:module("AntiCheat.Beat.Plan")
local Verify = place:module("AntiCheat.Beat.Verify")
local Liveness = place:module("AntiCheat.Beat.Liveness")
local random = place.world:env().Random.new(7)

local function drawKeys(slots)
	local keys = {}
	for _, slot in slots do
		keys[slot] = Plan.DrawPair(random)
	end
	return keys
end

local function drawRound(beat, slots)
	local questions = {}
	for _, slot in slots do
		questions[slot] = { { Check = 1, Parameter = 0 }, { Check = 2, Parameter = 5 } }
	end
	return Plan.new(beat, slots, questions, random)
end

--- What scripts that work send for a round. Those in silent say nothing, and blind ones don't see who is before them.
local function answer(round, keys, silent, blind)
	local entries = {}
	local last = nil
	for position, slot in round.Order do
		if silent and silent[slot] then
			last = nil
			continue
		end
		local isSeen = last ~= nil and not (blind and blind[slot])
		local entry = {
			Slot = slot,
			Flags = if isSeen then 1 else 0,
			Previous = if isSeen then last.Slot else Hash.HOLE,
			Results = { slot * 10, 7 },
			Tag = 0,
		}
		entry.Tag = Hash.GetTag(
			keys[slot],
			round.Beat,
			round.Nonces[slot],
			position,
			if isSeen then last.Tag else 0,
			entry
		)
		entries[slot] = entry
		last = entry
	end
	return entries
end

local function judge(round, keys, sent)
	local entries = {}
	local list = {}
	for _, entry in sent do
		table.insert(list, entry)
	end
	Verify.Add(round, entries, list)
	return Verify.Judge(round, keys, entries)
end

--- Fails unless findings are the expected one for some slots and "ok" for the others.
local function expect(round, findings, expected)
	for _, slot in round.Order do
		local wanted = expected[slot] or "ok"
		assert(
			findings[slot] == wanted,
			`{slot} of {table.concat(round.Order, " ")} is {findings[slot]}, not {wanted}`
		)
	end
end

test("the hash is HalfSipHash-2-4", function()
	local message = buffer.create(8)
	for index = 0, 7 do
		buffer.writeu8(message, index, index)
	end
	-- From the vectors that its authors published for a result of 64 bits, of which this is the first half.
	assert(Hash.Get({ 0x03020100, 0x07060504 }, message, 0) == 0x591f8d21)
	local entry = { Slot = 3, Flags = 0, Previous = 1, Results = { 1, 2, 3 }, Tag = 0 }
	local tag = Hash.GetTag({ 0x03020100, 0x07060504 }, 7, { 0x11111111, 0x22222222 }, 2, 0xdeadbeef, entry)
	assert(tag == 0x0c50e080, string.format("%08x", tag))
end)

test("each thing that can be wrong with a round is named, in every order", function()
	for beat = 1, 300 do
		local keys = drawKeys(ALL)
		local round = drawRound(beat, ALL)
		local order = round.Order
		local healthy = answer(round, keys)
		expect(round, judge(round, keys, healthy), {})

		-- One, the last and two say nothing. Those after them know that there is a hole.
		for _, missing in
			{ { order[1] }, { order[3] }, { order[4] }, { order[2], order[4] }, { order[1], order[2] } }
		do
			local silent, expected = {}, {}
			for _, slot in missing do
				silent[slot], expected[slot] = true, "missing"
			end
			expect(round, judge(round, keys, answer(round, keys, silent)), expected)
		end

		-- One doesn't see the one before it, which did answer.
		expect(
			round,
			judge(round, keys, answer(round, keys, nil, { [order[2]] = true })),
			{ [order[2]] = "cut" }
		)

		-- Somebody makes the entry of the second without its key.
		local forged = table.clone(keys)
		forged[order[2]] = Plan.DrawPair(random)
		expect(round, judge(round, keys, answer(round, forged)), { [order[2]] = "wrongTag" })

		-- A result or a flag is changed on the way.
		for _, field in { "Results", "Flags" } do
			local edited = answer(round, keys)
			local entry = table.clone(edited[order[3]])
			entry[field] = if field == "Flags" then entry.Flags + 2 else { entry.Results[1] + 1, 7 }
			edited[order[3]] = entry
			expect(round, judge(round, keys, edited), { [order[3]] = "wrongTag" })
		end

		-- The answer to an earlier round is sent again.
		local earlier = answer(drawRound(beat - 1, ALL), keys)
		for slot, finding in judge(round, keys, earlier) do
			assert(finding ~= "ok" and finding ~= "missing" and finding ~= "cut", `{slot} took an old answer`)
		end

		-- One left out by whoever sends all of it: what follows can't be checked, which is nobody's fault.
		local short = answer(round, keys)
		short[order[2]] = nil
		expect(round, judge(round, keys, short), { [order[2]] = "missing", [order[3]] = "unlinked" })

		-- Two answers of one script, both made with its key.
		local entries = {}
		Verify.Add(round, entries, { healthy[order[1]] })
		local other = table.clone(healthy[order[1]])
		other.Results = { 1, 1 }
		other.Tag = Hash.GetTag(keys[order[1]], round.Beat, round.Nonces[order[1]], 1, 0, other)
		Verify.Add(round, entries, { other })
		assert(Verify.Judge(round, keys, entries)[order[1]] == "twice")
	end
end)

test("the same answer twice is one, and a round with fewer scripts is as good", function()
	for _, slots in { { LINK }, { LINK, BODY }, { BODY, ENGINE, FACE } } do
		local keys, round = drawKeys(slots), drawRound(3, slots)
		local sent, entries = answer(round, keys), {}
		for _ = 1, 3 do
			for _, entry in sent do
				Verify.Add(round, entries, { entry })
			end
		end
		assert(Verify.IsComplete(round, entries))
		expect(round, Verify.Judge(round, keys, entries), {})
	end
end)

test("messages that no script would send are left alone", function()
	local function read(...)
		local bytes = { ... }
		local message = buffer.create(#bytes)
		for index, byte in bytes do
			buffer.writeu8(message, index - 1, byte)
		end
		return Verify.Read(message)
	end
	assert(read() == nil and read(2) == nil and read(2, 1, 0, 0) == nil)
	assert(read(2, 9, 0, 0, 0, 0) == nil, "another version")
	assert(read(2, 1, 1, 0, 0, 0, 1, 0, 0) == nil, "cut off")
	assert(read(2, 1, 1, 0, 0, 0, 1, 0, 255, 200, 0, 0, 0, 0) == nil, "more results than there are")
	local beat, entries = read(2, 1, 1, 0, 0, 0)
	assert(beat == 1 and #entries == 0)
	for _ = 1, 2000 do
		local size = random:NextInteger(0, 128)
		local message = buffer.create(size)
		for offset = 0, size - 1 do
			buffer.writeu8(message, offset, random:NextInteger(0, if offset < 2 then 2 else 255))
		end
		Verify.Read(message)
	end
end)

test("a challenge has everything a script needs", function()
	local round = drawRound(9, ALL)
	for position, slot in round.Order do
		local message = Plan.Encode(round, slot)
		assert(buffer.readu8(message, 0) == Plan.CHALLENGE and buffer.readu32(message, 1) == 9)
		assert(buffer.readu8(message, 5) == position and buffer.readu8(message, 6) == 4)
		assert(round.Order[buffer.readu8(message, 7)] == round.Deliverer)
		for index, other in round.Order do
			assert(buffer.readu8(message, 7 + index) == other)
		end
		assert(buffer.readu32(message, 12) == round.Nonces[slot][1])
		assert(buffer.len(message) < 48, "it is long")
	end
end)

-- What it means when some don't answer. A round takes 20 seconds here.

--- Plays rounds: answers(slot, round, copy) says what became of a script. Returns the outcomes and the state.
local function play(rounds, answers, options)
	options = options or {}
	local state = Liveness.new()
	local copies, sentAt, outcomes, silentAt, evadingAt = {}, {}, {}, nil, nil
	for _, slot in ALL do
		copies[slot], sentAt[slot] = 1, 0
	end
	for round = 1, rounds do
		local now = round * 20
		local activeFrom = state.Seconds
		for _, slot in ALL do
			local part = Liveness.GetPart(state, slot)
			if not sentAt[slot] and not part.LeftOut and now - 20 >= part.SendAt then
				copies[slot] += 1
				sentAt[slot] = now - 20
			end
		end
		if not options.active or options.active(round) then
			for second = 1, 5 do
				Liveness.NoteActive(state, now - 20 + second)
			end
		end
		local findings = {}
		for _, slot in ALL do
			if sentAt[slot] then
				findings[slot] = answers(slot, round, copies[slot])
			end
		end
		local spawnedAt = if options.spawn then options.spawn(round) else 0
		local outcome = Liveness.NoteRound(state, findings, sentAt, spawnedAt, activeFrom, now)
		outcome.Round = round
		table.insert(outcomes, outcome)
		for _, list in { outcome.Replace, outcome.Remove } do
			for _, slot in list do
				sentAt[slot] = nil
			end
		end
		if Liveness.IsSilent(state, now) then
			silentAt = silentAt or now
		end
		if Liveness.IsEvading(state, now) then
			evadingAt = evadingAt or now
		end
	end
	return { State = state, Outcomes = outcomes, SilentAt = silentAt, EvadingAt = evadingAt, Copies = copies }
end

local function sum(played, field)
	local total = 0
	for _, outcome in played.Outcomes do
		total += outcome[field]
	end
	return total
end

test("one script that stops each time it is sent is blocked, and an answer now and then is not", function()
	local played = play(12, function(slot, round)
		return if slot == LINK and round > 1 then "missing" else "ok"
	end)
	assert(sum(played, "Blocked") > 0 and played.SilentAt == nil, "it wasn't noticed")
	-- The one that was there, and two new ones that never answered.
	for index = 1, 7 do
		assert(played.Outcomes[index].Blocked == 0, `it was blamed after {index} rounds`)
	end
	assert(played.Outcomes[8].Blocked == 1 and played.Outcomes[8].Points == 6)
	assert(played.Copies[LINK] >= 3, "it wasn't sent again")

	local spotty = play(60, function(slot, round)
		return if (slot + round) % 5 == 0 then "missing" else "ok"
	end)
	assert(sum(spotty, "Blocked") == 0 and sum(spotty, "Points") == 0 and spotty.Copies[LINK] == 1)
end)

test("several that are blocked weigh more, Engine alone nothing, and Face once", function()
	local both = play(12, function(slot, round)
		return if slot <= BODY and round > 1 then "missing" else "ok"
	end)
	local most = 0
	for _, outcome in both.Outcomes do
		most = math.max(most, outcome.Points)
	end
	assert(most == 10, `{most} points`)
	for dead, points in { [ENGINE] = 0, [FACE] = 6 } do
		local played = play(40, function(slot, round)
			return if slot == dead and round > 1 then "missing" else "ok"
		end)
		assert(sum(played, "Points") == points, `{dead} counted {sum(played, "Points")}`)
		assert(Liveness.GetPart(played.State, dead).LeftOut, `{dead} is sent forever`)
	end
end)

test("somebody who doesn't move isn't silent, and a respawn explains what stopped", function()
	local away = play(120, function()
		return "missing"
	end, {
		active = function()
			return false
		end,
	})
	assert(away.SilentAt == nil and away.EvadingAt == nil and sum(away, "Points") == 0)
	-- The game clears PlayerGui on every spawn, which is every other round.
	local cleared = play(60, function(_, round)
		return if round % 2 == 0 then "missing" else "ok"
	end, {
		spawn = function(round)
			return if round % 2 == 0 then round * 20 - 5 else (round - 1) * 20 - 5
		end,
	})
	assert(cleared.SilentAt == nil and cleared.EvadingAt == nil and sum(cleared, "Points") == 0)
end)

test("a game that removes the scripts every minute or two blames nobody, however long it goes on", function()
	for _, period in { 3, 4, 6 } do
		local ages = {}
		-- Each copy answers for some rounds until it is removed, all at once.
		local played = play(120, function(slot, _, copy)
			local id = `{slot} {copy}`
			ages[id] = (ages[id] or 0) + 1
			return if ages[id] < period then "ok" else "missing"
		end)
		assert(played.SilentAt == nil, `every {period} rounds: silent after {played.SilentAt}`)
		assert(sum(played, "Points") == 0, `every {period} rounds: {sum(played, "Points")} points`)
	end
end)

test("a question that arrives while somebody stands still stays open", function()
	-- They only move after a round is over, which is when a device that keeps quiet has nothing to fear.
	local state = Liveness.new()
	Liveness.NoteAnswer(state, LINK, 1)
	local misses = 0
	for round = 1, 30 do
		local now = round * 20
		local activeFrom = state.Seconds
		local outcome = Liveness.NoteRound(state, { [LINK] = "missing" }, { [LINK] = 0 }, 0, activeFrom, now)
		misses += #outcome.Replace
		for second = 1, 8 do
			Liveness.NoteActive(state, now + second)
		end
	end
	assert(misses > 0, "it never counted")
	assert(Liveness.IsSilent(state, 620), "it isn't silence")
end)

test("a device that never answered isn't silent, and garbage is no answer", function()
	for _, finding in { "missing", "wrongTag", "badLink" } do
		local never = play(60, function()
			return finding
		end)
		assert(never.SilentAt == nil and sum(never, "Points") == 0, `{finding}: it may not be able to`)
		local later = play(60, function(_, round)
			return if round < 3 then "ok" else finding
		end)
		assert(later.SilentAt, `{finding} after it had worked is taken for an answer`)
	end
end)

test("whoever respawns for every copy is forgiven a few times only", function()
	local played = play(60, function(_, round)
		return if round < 3 then "ok" else "missing"
	end, {
		spawn = function(round)
			return round * 20 - 1
		end,
	})
	assert(played.SilentAt, "respawning explains it for ever")
end)

test("silence takes 5 minutes, movement and two new copies of everything", function()
	local silent = play(40, function(_, round)
		return if round <= 2 then "ok" else "missing"
	end)
	assert(silent.SilentAt and silent.SilentAt - 60 >= 300, `after {silent.SilentAt}`)
	assert(silent.SilentAt - 60 <= 420, `only after {silent.SilentAt}`)
	assert(sum(silent, "Points") == 0, "it counts twice")
	-- One late answer, and it starts over.
	local late = play(16, function(slot, round)
		return if round <= 2
				or (round == 14 and slot == FACE)
				or (round == 14 and slot == LINK)
			then "ok"
			else "missing"
	end)
	assert(late.SilentAt == nil, "an answer changed nothing")
end)

test("answering once in a while isn't a way out", function()
	local played = play(70, function(_, round)
		return if round % 6 == 0 then "ok" else "missing"
	end)
	assert(played.EvadingAt or played.SilentAt, "nobody noticed")
	local bad = play(70, function(slot, round)
		return if (slot * 7 + round * 3) % 10 < 3 then "missing" else "ok"
	end)
	assert(not bad.EvadingAt and not bad.SilentAt, "a connection that loses 3 of 10 is no way out")
end)

test("scripts that don't see each other are only odd when it stays that way", function()
	local once = play(20, function(slot, round)
		return if round % 3 == 0 and slot <= BODY then "cut" else "ok"
	end)
	assert(sum(once, "Points") == 0)
	local always = play(9, function(slot)
		return if slot <= BODY then "cut" else "ok"
	end)
	assert(sum(always, "Points") == 18, sum(always, "Points"))
end)

test("a panic is silence after the same time, whatever still answers", function()
	local state = Liveness.new()
	state.PanicAt, state.SilentSince = 0, 0
	for second = 1, 299 do
		Liveness.NoteActive(state, second)
		Liveness.NoteAnswer(state, LINK, second)
		assert(not Liveness.IsSilent(state, second))
	end
	assert(Liveness.IsSilent(state, 301))
end)

-- Answers

local function newAnswers(count)
	local own = Place.new()
	local Answers = own:module("AntiCheat.Beat.Answers")
	local devices, copies = {}, {}
	local env = own.world:env()
	for index = 1, count do
		local player = own:join(`P{index}`)
		local container = env.Instance.new("ScreenGui")
		container.Parent = player.PlayerGui
		copies[index] = {}
		for _, slot in ALL do
			copies[index][slot] = {
				Player = player,
				Slot = slot,
				Container = container,
				Received = 1,
				Sent = {},
				AddedAt = 0,
				ReadyAt = 0,
			}
		end
		devices[index] = Answers.new(player)
	end
	local reports = {}
	local function report(player, check)
		table.insert(reports, `{player.Name} {check}`)
	end
	--- What a script of somebody says to one check.
	local function say(index, slot, check, value, parameter)
		Answers.Ask(devices[index], copies[index], { slot })
		Answers.Judge(
			devices[index],
			copies[index][slot],
			{ { Check = check, Parameter = parameter or 0 } },
			{ value },
			report
		)
	end
	return own, say, reports, Answers, devices, copies, report
end

test("what the players' devices have in common is held against nobody", function()
	local _, say, reports = newAnswers(24)
	-- Too few to tell.
	for _ = 1, 3 do
		say(1, LINK, 1, 4)
	end
	assert(#reports == 0, "one was compared with nobody")
	for index = 2, 24 do
		say(index, LINK, 1, 0)
	end
	say(1, LINK, 1, 4)
	assert(#reports == 0, "the first time counted")
	say(1, LINK, 1, 4)
	assert(#reports == 1 and reports[1] == "P1 C1", table.concat(reports, ", "))
	-- A new version of Roblox changes it for everyone.
	for _ = 1, 4 do
		for index = 1, 24 do
			say(index, ENGINE, 7, 3)
		end
	end
	assert(#reports == 1, table.concat(reports, ", "))
	-- For half of them, such as one kind of device.
	for _ = 1, 4 do
		for index = 1, 24 do
			say(index, ENGINE, 2, index % 2)
		end
	end
	assert(#reports == 1, table.concat(reports, ", "))
end)

test("one wrong answer is an accident, two in a row are not", function()
	local _, say, reports = newAnswers(1)
	local swap = bit32.byteswap(77)
	for _ = 1, 5 do
		say(1, ENGINE, 5, 1, 77)
		say(1, ENGINE, 5, swap, 77)
		say(1, ENGINE, 5, Plan.UNKNOWN, 77)
	end
	assert(#reports == 0, table.concat(reports, ", "))
	say(1, ENGINE, 5, 1, 77)
	say(1, ENGINE, 5, Plan.UNKNOWN, 77)
	say(1, ENGINE, 5, 1, 77)
	assert(#reports == 1 and reports[1] == "P1 C5")
end)

test("a position is compared with everywhere the player was, and with nothing after a teleport", function()
	local own, _, reports, Answers, devices, copies, report = newAnswers(1)
	local Vector3 = Harness.types.Vector3
	local function pack(position)
		return math.round(position.X / 2) % 2 ^ 11
			+ math.round(position.Z / 2) % 2 ^ 11 * 2 ^ 11
			+ math.round(position.Y / 4) % 2 ^ 10 * 2 ^ 22
	end
	local player = copies[1][BODY].Player
	local root = player.Character.HumanoidRootPart
	local function round(offset, move)
		own.world:run(3)
		Answers.Ask(devices[1], copies[1], { BODY })
		local start = root.Position
		if move then
			for _ = 1, 10 do
				own.world:moveCharacter(player, root.Position + move):run(0.25)
				Answers.Follow(devices[1])
			end
		end
		Answers.Judge(
			devices[1],
			copies[1][BODY],
			{ { Check = 9, Parameter = 0 } },
			{ pack(start + offset) },
			report
		)
	end
	for _ = 1, 3 do
		round(Vector3.new(0, 0, 0))
		round(Vector3.new(0, 0, 0), Vector3.new(4, 0, 2))
		round(Vector3.new(15, 0, 9))
		-- Below zero and far away, where the number starts again.
		own.world:moveCharacter(player, Vector3.new(-2047, 5, -4095))
	end
	assert(#reports == 0, table.concat(reports, ", "))
	round(Vector3.new(60, 0, 0))
	round(Vector3.new(60, 0, 0))
	assert(#reports == 1 and reports[1] == "P1 C9", table.concat(reports, ", "))
end)

test("a signature that two players have comes from the game", function()
	local own, say, reports, Answers, devices, _, report = newAnswers(3)
	local function wait()
		own.world:run(61)
		for _, device in devices do
			Answers.Update(device, function()
				return true
			end, report)
		end
	end
	say(1, BODY, 15, 1)
	say(2, BODY, 15, 1)
	wait()
	assert(#reports == 0, table.concat(reports, ", "))
	say(3, BODY, 15, 2)
	wait()
	say(3, BODY, 15, 2)
	wait()
	assert(#reports == 1 and reports[1] == "P3 Console", table.concat(reports, ", "))
end)

Harness.finish()
