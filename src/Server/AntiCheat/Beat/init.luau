--!strict
--[[
	Asks the scripts on players' devices whether they still run, and draws conclusions when they don't.

	There are four, in src/Fragments. Each is sent on its own, has a channel and a key of its own, and works without the
	others. Every 12 to 28 seconds the server asks all of them at once. They answer one after the other in an order that
	it draws, each building on the answer of the one before, and one of them sends all of it. So the round is only
	complete when each did its part, and what is missing or changed can be named.

	  Plan      the questions of a round, and how they are sent
	  Verify    whether each script did its part
	  Answers   whether what they said is right
	  Liveness  what it means when some of them don't answer
	  Hiding    whether they leave PlayerGui on the device
	  Outline   what a message is, without its secrets, for who watches with Dex

	A device can be made to say anything, so nothing from here counts for a kick by score. Only silence for minutes while
	somebody is playing can lead to one, with K-12, and only when nothing speaks for a mistake of ours: see mayRemove.
	Otherwise staff are told and decide. In Studio everything runs, but nothing is held against anyone.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Actions = require(script.Parent.Actions)
local Answers = require(script.Answers)
local Calibration = require(script.Parent.Calibration)
local Characters = require(Server.Characters)
local Checks = require(script.Parent.Checks)
local Delivery = require(Server.Delivery)
local Hash = require(script.Hash)
local Hiding = require(script.Hiding)
local Liveness = require(script.Liveness)
local Movement = require(script.Parent.Movement)
local Network = require(Server.Network)
local Notices = require(script.Parent.Notices)
local Plan = require(script.Plan)
local Score = require(script.Parent.Score)
local Settings = require(Server.Settings)
local Signatures = require(script.Parent.Signatures)
local Tap = require(Server.Tap)
local Traffic = require(script.Parent.Traffic)
local Types = require(script.Parent.Types)
local Verify = require(script.Verify)

type Slot = Types.Slot
type Copy = Answers.Copy

--- A round that was sent, for as long as answers to it are taken.
type Round = {
	Plan: Plan.Round,
	Copies: { [Slot]: Copy },
	Keys: { [Slot]: Hash.Pair },
	Entries: Verify.Entries,
	At: number,
	--- When each script is asked for its own entry, and when what is still missing is missing.
	AskAt: number,
	EndAt: number,
	HasAsked: boolean,
	IsOver: boolean,
	--- Seconds of activity that the player had when an answer became late, see Liveness.
	ActiveFrom: number?,
	--- What the server knew when it asked, and the scripts whose results were looked at.
	Known: Answers.Known?,
	Judged: { [Slot]: boolean },
}

type Watch = {
	Player: Player,
	JoinedAt: number,
	SpawnedAt: number,
	State: Liveness.State,
	Device: Answers.Device,
	Copies: { [Slot]: Copy },
	--- The newest last.
	Rounds: { Round },
	Beat: number,
	NextAt: number,
	--- When containers were cleared by a script of the server, and slots whose copy has to be sent again.
	ClearedAt: { number },
	--- Active seconds of a copy that hasn't started yet.
	Waited: { [Slot]: number },
	--- Whether what everybody has of Keystone is missing on the device, by the last round that was answered.
	IsIncomplete: boolean,
	--- What staff were told already, and what is only on the player's page.
	Told: { [string]: boolean },
	Noted: { [string]: boolean },
	--- When a script last stopped answering on this device.
	StoppedAt: number?,
	--- Whether the device was ever silent, or evasive, while its player was active.
	WasSilent: boolean,
	WasEvading: boolean,
	--- Kinds of checks that found something as soon as a copy started, but didn't in the first one.
	NewOdd: number,
	SilentToldAt: number,
	--- Requests that were counted, and seconds in which they used something, since the last answer.
	Requests: number,
	Used: number,
	SecondAt: number,
	--- What they sat in a second ago, and where that was.
	Seat: { Part: BasePart, Position: Vector3 }?,
}

local Beat = {}

local FACE = 4
local SLOTS: { Slot } = { 1, 2, 3, 4 }
local MIN_SECONDS, MAX_SECONDS = 12, 28
--- How often everyone is looked at.
local TICK_SECONDS = 0.25
--- Seconds after joining until Face is sent.
local FACE_SECONDS = 60
--- Seconds in which the player was active until a copy should have started.
local START_SECONDS = 60
--- The same since it said that it leaves PlayerGui, which takes it a moment. Then the next one stays there.
local LEAVING_SECONDS = 15
--- Seconds to wait for an answer, before each script is asked and until it is missing, without the time for the way.
local ASK_SECONDS, END_SECONDS = 4, 8
--- How long a late answer still helps.
local KEEP_SECONDS = 300
--- Seconds of movement in which a new copy should have started.
local ACTIVE_SECONDS = 2
--- How old the last answer of a script may be until it doesn't count as answering any more. Longer than any round takes.
local ANSWERS_SECONDS = 75
--- What a device may send: characters in a message, and messages in 10 seconds through one channel.
local MAX_LENGTH, MAX_MESSAGES = 128, 20
--- Containers that a script of the server cleared are sent again at once so many times within a minute, then later.
local MAX_CLEARED, CLEARED_SECONDS = 6, 60
--- Silence of somebody else this close in time makes it more likely that it is about the server.
local TOGETHER_SECONDS = 300
--- Other devices that have to answer right now for a kick. Without them it may be the game that keeps ours from running.
local MIN_OTHERS = 3
--- Seconds until staff are told that nothing ever started, or that nothing answers although things are used.
local UNSTARTED_SECONDS = 600
local USED_SECONDS = 20
--- Studs per second from which on a seat is on its way.
local DRIVING_SPEED = 5
--- Seconds after joining from which on a device that never answered is like another one that didn't, and the part of
--- questions that a device answers in time where nothing keeps it from that.
local LATE_SECONDS, GOOD_SHARE = 120, 0.8
--- Questions after which another device may count as one that only answers now and then as well.
local ALIKE_ASKED = 20
--- Until staff are told of silence again.
local AGAIN_SECONDS = 1800
--- How often a script may say that it starts again. Moving its container could make Roblox do that.
local MAX_RESTARTS = 2
--- Scripts that stopped on other devices within this time may have done so for the same reason.
local SHARED_SECONDS = 180
--- How long a script that was blocked shows.
local SUSPECT_SECONDS = 600
--- The shortest stay that says something about how often devices are silent here.
local SESSION_SECONDS = 600

--- Mistakes in here until it leaves a player alone.
local MAX_PROBLEMS = 3

local watches: { [Player]: Watch } = {}
--- How often something in here failed for a player.
local problems: { [Player]: number } = {}
--- When a device was silent last, by user ID.
local silent: { [number]: number } = {}
--- Everyone whose device was silent since the server started, by user ID.
local everSilent: { [number]: boolean } = {}
--- When staff were told of several silent devices last, and of several with the same problem, by what that is.
local togetherAt = -math.huge
local sharedAt: { [string]: number } = {}
--- Whether anyone's device ever answered in this server.
local hasAnswered = false
local random = Random.new()
local isStudio = RunService:IsStudio()
local isRunning = false

--- Hands something to the score, unless it is Studio. There everything is different and somebody works on the game.
local function report(player: Player, check: Types.CheckId, numbers: { number }, points: number?)
	if not isStudio then
		Score.Add({
			Player = player,
			Check = check,
			Strength = 1,
			Numbers = numbers,
			At = os.clock(),
			Points = points,
		})
	end
end

--- Tells staff something about a player, once for each visit.
local function tell(watch: Watch, id: string, text: string)
	if isStudio or watch.Told[id] or Score.IsExempt(watch.Player) then
		return
	end
	watch.Told[id] = true
	Notices.TellNow(watch.Player, text)
end

--- Something odd about a device that a script of the experience can cause as well. When it does, others here have the same,
--- so staff only hear a name when nobody else has it and enough others don't. Otherwise they are told about the server,
--- and it is on the player's page. Never points.
type Oddity = {
	Id: string,
	--- What follows the player's name, and the same about several players.
	Text: string,
	Shared: string,
	--- Others whose devices have to be fine.
	Needed: number,
	--- Whether another device has the same. Nil when that can't be told.
	Has: (other: Watch) -> boolean?,
}

local function tellOdd(watch: Watch, oddity: Oddity)
	local id, player, now = oddity.Id, watch.Player, os.clock()
	if isStudio or watch.Told[id] or Score.IsExempt(player) then
		return
	end
	local same, fine = 0, 0
	for _, other in watches do
		local has = if other ~= watch then oddity.Has(other) else nil
		same += if has == true then 1 else 0
		fine += if has == false then 1 else 0
	end
	if same == 0 and fine >= oddity.Needed then
		tell(watch, id, oddity.Text)
		return
	end
	if not watch.Noted[id] then
		watch.Noted[id] = true
		Notices.Note(player, "Silence", `{oddity.Text}.`)
	end
	if same > 0 and now - (sharedAt[id] or -math.huge) >= AGAIN_SECONDS then
		sharedAt[id] = now
		Notices.TellAll(
			`{same + 1} {oddity.Shared}. That is more likely the game than the players: a script that empties PlayerGui `
				.. "does it. Their pages show which."
		)
	end
end

local function send(copy: Copy, message: buffer, ...: any)
	table.insert(copy.Sent, os.clock())
	copy.Channel:FireClient(copy.Player, message, ...)
	local tap = Tap.Beat
	if tap then
		tap(copy.Player, copy.Slot, false, true, message)
	end
end

--- Two numbers that nobody can guess. The usual random numbers could be worked out from others.
local function drawKey(): Hash.Pair
	local id = HttpService:GenerateGUID(false)
	return { tonumber(string.sub(id, 1, 8), 16) or 0, tonumber(string.sub(id, -8), 16) or 0 }
end

--- Whether a copy is the one that its player's device should have now.
local function isCurrent(copy: Copy): boolean
	local watch = watches[copy.Player]
	return watch ~= nil and watch.Copies[copy.Slot] == copy
end

--- Whether the fragments run for anyone in this server.
local function isOn(): boolean
	return isRunning and Settings.AntiCheat.Client and Calibration.IsClientOn()
end

--- Expects nothing of a copy any more and ends it on the device, where it may not go with its container.
local function forget(watch: Watch, slot: Slot)
	local copy = watch.Copies[slot]
	watch.Copies[slot] = nil
	if copy and copy.MayLeave then
		send(copy, Plan.EncodeWords(Plan.STOP, {}))
	end
end

--- Sends a new copy of a script. The last one is destroyed.
local function give(watch: Watch, slot: Slot)
	-- Before it is destroyed, which would otherwise look as if the game had done it.
	forget(watch, slot)
	watch.Waited[slot] = 0
	local part = Liveness.GetPart(watch.State, slot)
	part.SendAt, part.HealthySince, part.IsAway = nil, nil, nil
	local stays = part.Stays or not Hiding.May(watch.Player.UserId, slot)
	local channel = Delivery.Replace(watch.Player, slot, stays)
	if channel then
		Beat.Attach(watch.Player, slot, channel)
	end
end

--- The scripts of a device said that somebody tampers with them. From now on they answer no more, and what follows is
--- the same as when they had just stopped: 5 minutes, one code, one text.
local function onPanic(watch: Watch)
	local state, now = watch.State, os.clock()
	if state.PanicAt then
		return
	end
	state.PanicAt = now
	Liveness.NoteSilent(state, now)
	report(watch.Player, "Panic", {})
	if not isStudio and Checks.LiveTested.Panic and not Score.IsExempt(watch.Player) then
		Network.Block(watch.Player, "Rejoin to use commands.")
	end
end

--- Whether scripts stop on so many devices here that the game is the likely reason, such as one that empties PlayerGui
--- every minute. That happens to everyone alike, while a cheat only does it on its own device.
local function isShared(watch: Watch, now: number): boolean
	local same, others = 0, 0
	for _, other in watches do
		if other ~= watch and other.State.AnsweredAt then
			others += 1
			same += if other.StoppedAt and now - other.StoppedAt < SHARED_SECONDS then 1 else 0
		end
	end
	return same > 0 and same * 2 >= others
end

--- Does what a round led to. A copy that is forgotten here is sent anew by deliver, once Part.SendAt has come.
local function follow(watch: Watch, outcome: Liveness.Outcome)
	for _, list in { outcome.Replace, outcome.Stay } do
		for _, slot in list do
			forget(watch, slot)
		end
	end
	for _, slot in outcome.Remove do
		forget(watch, slot)
		Delivery.Withdraw(watch.Player, slot)
	end
	local now = os.clock()
	if #outcome.Replace > 0 then
		watch.StoppedAt = now
	end
	if outcome.Blocked == 0 then
		return
	elseif isShared(watch, now) then
		if not watch.Noted.Blocked then
			watch.Noted.Blocked = true
			Notices.Note(
				watch.Player,
				"Blocked",
				"Scripts on their device stop again and again, as they do on others here. It counts for nothing."
			)
		end
	else
		watch.State.SuspectAt = now
		report(watch.Player, "Blocked", { outcome.Blocked }, outcome.Points)
	end
end

local function reportForged(watch: Watch)
	watch.State.SuspectAt = os.clock()
	report(watch.Player, "Forged", {})
end

--- Judges a round once everything came or the time for it is over.
local function finish(watch: Watch, round: Round)
	round.IsOver = true
	local player, now = watch.Player, os.clock()
	local findings = Verify.Judge(round.Plan, round.Keys, round.Entries)
	local sentAt: { [Slot]: number } = {}
	local results: { [Slot]: { number } } = {}
	local isPanic, isIncomplete = false, false
	for slot, finding in findings do
		local copy = round.Copies[slot]
		if not isCurrent(copy) then
			-- It was replaced in the meantime, so nobody can expect an answer.
			findings[slot] = nil
			continue
		end
		sentAt[slot] = copy.AddedAt
		if finding == "ok" or finding == "cut" then
			local entry = round.Entries[slot][1]
			local questions = round.Plan.Questions[slot]
			round.Judged[slot] = true
			hasAnswered = true
			isPanic = isPanic or entry.Flags >= Verify.STOPPED
			isIncomplete = isIncomplete or bit32.btest(entry.Flags, Verify.KEYSTONE_GONE)
			results[slot] = entry.Results
			if copy.IsAway then
				Hiding.NoteFine(player.UserId, slot)
			end
			if #entry.Results == #questions then
				Answers.Judge(watch.Device, copy, questions, entry.Results, report)
				if Answers.IsCutOff(copy) then
					Liveness.NoteStay(watch.State, slot, now)
					forget(watch, slot)
				end
			else
				-- A script answers every question, if only with that it can't tell.
				reportForged(watch)
			end
		elseif finding == "twice" then
			watch.State.SuspectAt = now
			report(player, "Twice", {})
		elseif finding == "badLink" or finding == "wrongTag" then
			reportForged(watch)
		end
	end
	Answers.Compare(watch.Device, round.Plan.Questions, results, report)
	local state = watch.State
	follow(
		watch,
		Liveness.NoteRound(state, findings, sentAt, watch.SpawnedAt, round.ActiveFrom or state.Seconds, now)
	)
	-- How it went is only for staff to know. A script can say that about another one, but that proves nothing.
	for position, slot in round.Plan.Order do
		local before = round.Plan.Order[position - 1]
		if before and results[slot] and findings[before] == "missing" then
			local entry = round.Entries[slot][1]
			Liveness.GetPart(state, before).IsGone = bit32.btest(entry.Flags, Verify.PREVIOUS_GONE)
		end
	end
	if next(results) then
		watch.IsIncomplete = isIncomplete
		watch.Requests, watch.Used = 0, 0
	end
	if isPanic then
		onPanic(watch)
	end
end

local function onEntries(watch: Watch, beat: number, entries: { Hash.Entry })
	for _, round in watch.Rounds do
		if round.Plan.Beat ~= beat then
			continue
		end
		Verify.Add(round.Plan, round.Entries, entries)
		if not round.IsOver then
			if Verify.IsComplete(round.Plan, round.Entries) then
				finish(watch, round)
			end
			return
		end
		-- Too late, but the script is there. Each part of a round shows that once: whoever sends the same again, or
		-- nothing, shows nothing.
		local isNew = false
		for slot in round.Entries do
			isNew = isNew or not round.Judged[slot]
		end
		for slot, finding in if isNew then Verify.Judge(round.Plan, round.Keys, round.Entries) else {} do
			local copy = round.Copies[slot]
			if (finding ~= "ok" and finding ~= "cut") or round.Judged[slot] or not isCurrent(copy) then
				continue
			end
			round.Judged[slot] = true
			Liveness.NoteAnswer(watch.State, slot, os.clock())
			hasAnswered = true
			local entry, questions = round.Entries[slot][1], round.Plan.Questions[slot]
			if #entry.Results == #questions and round.Known then
				Answers.Judge(watch.Device, copy, questions, entry.Results, report, round.Known)
			end
			if entry.Flags >= Verify.STOPPED then
				onPanic(watch)
			end
		end
	end
end

local function countBits(number: number): number
	local count = 0
	while number > 0 do
		count += number % 2
		number //= 2
	end
	return count
end

--- Notes what a copy found odd before it answered anything. It takes that for how the device is, so that a new version of
--- Roblox is no reason for a panic. But when the first copy in this visit didn't find it, it came later, and a new copy
--- must not forget what the one before it stopped for.
local function noteOdd(watch: Watch, slot: Slot, odd: number)
	local part = Liveness.GetPart(watch.State, slot)
	local first = part.FirstOdd or odd
	part.FirstOdd = first
	watch.NewOdd = bit32.bor(watch.NewOdd, bit32.band(odd, bit32.bnot(first)))
	-- Two kinds of checks that don't depend on each other, as in the script itself.
	if countBits(watch.NewOdd) >= 2 then
		onPanic(watch)
	end
end

--- A script says that it runs. It gets its key once. Who asks again isn't the script, or it was started again, so
--- there is a new copy for it. That happens a few times at most.
local function onReady(watch: Watch, copy: Copy, odd: number)
	if copy.ReadyAt then
		local part = Liveness.GetPart(watch.State, copy.Slot)
		part.Restarts += 1
		if part.Restarts <= MAX_RESTARTS then
			give(watch, copy.Slot)
		else
			watch.State.SuspectAt = os.clock()
			report(watch.Player, "Twice", {})
		end
		return
	end
	copy.ReadyAt = os.clock()
	local part = Liveness.GetPart(watch.State, copy.Slot)
	if copy.MayLeave and odd >= Plan.IS_AWAY then
		copy.IsAway, part.IsAway = true, true
		copy.Board = copy.Channel
	elseif part.Stays then
		Hiding.NoteFailed(watch.Player.UserId, copy.Slot)
	end
	noteOdd(watch, copy.Slot, odd % Plan.IS_AWAY)
	send(
		copy,
		Plan.EncodeWords(Plan.SECRET, copy.Key),
		if copy.Slot == 2 and Calibration.GetMode("Console") ~= "off" then Signatures.Get() else {}
	)
end

--- Uses a channel for one script of a player from now on, instead of the earlier one for that slot. Its container has
--- to be its parent.
function Beat.Attach(player: Player, slot: Slot, channel: RemoteEvent)
	local watch = watches[player]
	local container = channel.Parent
	if not watch or not container then
		return
	end
	local copy: Copy = {
		Player = player,
		Slot = slot,
		Channel = channel,
		Quick = container:FindFirstChildOfClass("UnreliableRemoteEvent"),
		Board = container,
		MayLeave = container:GetAttribute("Stay") ~= true,
		Valueless = 0,
		Key = drawKey(),
		AddedAt = os.clock(),
		Received = 0,
		Sent = {},
	}
	watch.Copies[slot] = copy

	local windowAt, inWindow = 0, 0
	local function onMessage(sender: Player, message: unknown, isReliable: boolean)
		if sender ~= player or not isCurrent(copy) then
			return
		end
		local now = os.clock()
		local tap = Tap.Beat
		if tap then
			tap(player, slot, true, isReliable, message)
		end
		copy.Received += if isReliable then 1 else 0
		if now - windowAt >= 10 then
			windowAt, inWindow = now, 0
		end
		inWindow += 1
		if inWindow > MAX_MESSAGES or typeof(message) ~= "buffer" then
			return
		end
		local bytes = message :: buffer
		local length = buffer.len(bytes)
		if length == 0 or length > MAX_LENGTH then
			return
		end
		local kind = buffer.readu8(bytes, 0)
		if kind == Plan.PANIC then
			onPanic(watch)
		elseif not isReliable then
			return
		elseif kind == Plan.LEAVING and copy.MayLeave then
			copy.LeavingAt = copy.LeavingAt or now
			-- The script doesn't count it either.
			copy.Received -= 1
		elseif kind == Plan.READY and length == 4 and buffer.readu8(bytes, 1) == Plan.VERSION then
			onReady(watch, copy, buffer.readu8(bytes, 3))
		elseif kind == Plan.ANSWER and copy.ReadyAt then
			local beat, entries = Verify.Read(bytes)
			if beat and entries then
				onEntries(watch, beat, entries)
			end
		end
	end
	channel.OnServerEvent:Connect(function(sender: Player, message: unknown)
		onMessage(sender, message, true)
	end)
	if copy.Quick then
		copy.Quick.OnServerEvent:Connect(function(sender: Player, message: unknown)
			onMessage(sender, message, false)
		end)
	end
	container.Destroying:Connect(function()
		-- A script of the server cleared PlayerGui, which says nothing about the player.
		if isCurrent(copy) and player.Parent == Players then
			local now = os.clock()
			watch.Copies[slot] = nil
			table.insert(watch.ClearedAt, now)
			local recent = 0
			for index = #watch.ClearedAt, 1, -1 do
				if now - watch.ClearedAt[index] <= CLEARED_SECONDS then
					recent += 1
				else
					table.remove(watch.ClearedAt, index)
				end
			end
			Liveness.GetPart(watch.State, slot).SendAt = if recent > MAX_CLEARED
				then now + CLEARED_SECONDS
				else now
		end
	end)
end

--- Asks all scripts that run.
local function ask(watch: Watch)
	local now = os.clock()
	local slots: { Slot } = {}
	local copies: { [Slot]: Copy } = {}
	local keys: { [Slot]: Hash.Pair } = {}
	for slot, copy in watch.Copies do
		if copy.ReadyAt then
			table.insert(slots, slot)
			copies[slot], keys[slot] = copy, copy.Key
		end
	end
	if #slots == 0 then
		return
	end
	table.sort(slots)
	watch.Beat += 1
	local questions, subject, pushes = Answers.Ask(watch.Device, copies, slots)
	local plan = Plan.new(watch.Beat, slots, questions, random)
	local ping = watch.Player:GetNetworkPing()
	local round: Round = {
		Plan = plan,
		Copies = copies,
		Keys = keys,
		Entries = {},
		At = now,
		AskAt = now + ASK_SECONDS + math.min(2 * ping, 1.5),
		EndAt = now + END_SECONDS + math.min(4 * ping, 3),
		HasAsked = false,
		IsOver = false,
		Known = watch.Device.Known,
		Judged = {},
	}
	table.insert(watch.Rounds, round)
	local names: { string } = {}
	for index, slot in plan.Order do
		names[index] = copies[slot].Board.Name
	end
	for _, slot in slots do
		local copy = copies[slot]
		for index = 1, pushes[slot] or 0 do
			send(copy, Plan.EncodeWords(Plan.COUNTED, { index }))
		end
		local message = Plan.Encode(plan, slot)
		local about = if slot == 1 then subject else nil
		send(copy, message, names, about)
		-- Again on a way of its own, which a full queue doesn't hold up.
		if copy.Quick then
			copy.Quick:FireClient(copy.Player, message, names, about)
			local tap = Tap.Beat
			if tap then
				tap(copy.Player, slot, false, false, message)
			end
		end
	end
end

--- Whether anyone else's device was silent at about the same time.
local function isAlone(player: Player, now: number): boolean
	for userId, at in silent do
		if userId ~= player.UserId and now - at < TOGETHER_SECONDS then
			return false
		end
	end
	return true
end

--- How many other devices answer right now.
local function countAnswering(player: Player, now: number): number
	local count = 0
	for _, other in watches do
		local at = other.State.AnsweredAt
		if other.Player ~= player and at and now - at <= ANSWERS_SECONDS then
			count += 1
		end
	end
	return count
end

--- Whether a silent device may cost its player their place. Everything has to speak against a mistake of ours: it was
--- tried in Roblox, it almost never happens in this version of the place, other devices answer at the same time, and
--- nobody else's was ever silent in this server.
local function mayRemove(watch: Watch, now: number): boolean
	for userId in everSilent do
		if userId ~= watch.Player.UserId then
			return false
		end
	end
	return Calibration.Allows("Silence", "kick")
		and Calibration.IsSilenceRare()
		and (watch.State.PanicAt == nil or Checks.LiveTested.Panic)
		and Movement.HearsScripts()
		and countAnswering(watch.Player, now) >= MIN_OTHERS
end

--- Does what follows when a device doesn't answer although somebody is playing.
local function concludeSilence(watch: Watch, now: number)
	local player, state = watch.Player, watch.State
	watch.WasSilent = true
	silent[player.UserId] = now
	everSilent[player.UserId] = true
	if isStudio or Score.IsExempt(player) or now - watch.SilentToldAt < AGAIN_SECONDS then
		return
	end
	if not isAlone(player, now) then
		if not watch.Told.Together then
			watch.Told.Together = true
			Notices.Note(
				player,
				"Silence",
				"has a device that stopped answering for minutes, at the same time as others."
			)
		end
		-- About the server and not about anyone in it.
		if now - togetherAt >= AGAIN_SECONDS then
			togetherAt = now
			local count = 0
			for _, at in silent do
				count += if now - at < TOGETHER_SECONDS then 1 else 0
			end
			Notices.TellAll(
				`{count} players' devices stopped answering at about the same time. That is more likely the game than `
					.. "the players: a script that empties PlayerGui does it. Their pages show which."
			)
		end
		return
	end
	watch.SilentToldAt = now
	report(player, "Silence", { math.floor((now - (state.SilentSince or now)) / 60) })
	if mayRemove(watch, now) then
		task.spawn(Actions.Kick, player, "K-12" :: Types.Code)
	end
end

--- Sends what is missing on a device: at the start, after something was cleared, and after a copy failed.
local function deliver(watch: Watch, now: number, isActive: boolean, delta: number)
	for _, slot in SLOTS do
		local part = Liveness.GetPart(watch.State, slot)
		local copy = watch.Copies[slot]
		if copy and not copy.ReadyAt then
			watch.Waited[slot] += if isActive then delta else 0
			local isLate = if copy.LeavingAt
				then now - copy.LeavingAt >= LEAVING_SECONDS
				else now - copy.AddedAt >= START_SECONDS
			if not isLate or watch.Waited[slot] < ACTIVE_SECONDS then
				continue
			elseif copy.MayLeave then
				Liveness.NoteUnmoved(watch.State, slot, copy.LeavingAt ~= nil, now)
				forget(watch, slot)
			else
				Liveness.NoteUnstarted(watch.State, slot, now)
				forget(watch, slot)
				if part.LeftOut then
					Delivery.Withdraw(watch.Player, slot)
				end
			end
		elseif not copy and not part.LeftOut then
			local at = part.SendAt or (watch.JoinedAt + if slot == FACE then FACE_SECONDS else 0)
			if now >= at then
				give(watch, slot)
			end
		end
	end
end

--- Whether somebody uses the game in a way other than on foot: they sit in something that got further in the last second,
--- and it is made for driving or their own device moves it. By where it is, since what a device that sleeps has said about
--- its speed stays.
local function isDriving(watch: Watch): boolean
	local parts = Characters.Get(watch.Player)
	local seat: BasePart? = if parts then parts.Humanoid.SeatPart else nil
	local before = watch.Seat
	watch.Seat = if seat then { Part = seat, Position = seat.Position } else nil
	if
		not seat
		or not before
		or before.Part ~= seat
		or not ((seat.Position - before.Position).Magnitude > DRIVING_SPEED)
	then
		return false
	elseif seat:IsA("VehicleSeat") then
		return true
	end
	-- Raises for what is welded to something anchored.
	local ok, owner = pcall(seat.GetNetworkOwner, seat)
	return ok and owner == watch.Player
end

--- The oddities. Each asks the same about others as about the one that it is told of.
local UNSTARTED: Oddity = {
	Id = "Unstarted",
	Text = "has a device on which Keystone's scripts never answered",
	Shared = "players have devices on which Keystone's scripts never answered",
	Needed = 0,
	Has = function(other)
		local state = other.State
		if state.AnsweredAt then
			return false
		end
		local isLate = os.clock() - other.JoinedAt >= LATE_SECONDS and state.Seconds >= USED_SECONDS
		return if isLate then true else nil
	end,
}
local PARTIAL: Oddity = {
	Id = "Partial",
	Text = "has a device on which some of Keystone's scripts never answered, although others did",
	Shared = "players have devices on which only some of Keystone's scripts ever answered",
	Needed = MIN_OTHERS,
	Has = function(other)
		if #Liveness.GetNeverRan(other.State) > 0 then
			return true
		end
		for _, slot in { 1, 2 } do
			if not Liveness.GetPart(other.State, slot).AnsweredAt then
				return nil
			end
		end
		return false
	end,
}
local EVADING: Oddity = {
	Id = "Evading",
	Text = "has a device that only answers now and then, or too late",
	Shared = "players have devices that only answer now and then, or too late",
	-- A game that causes it does so to everyone, and then there isn't even one like that.
	Needed = 1,
	Has = function(other)
		local now = os.clock()
		-- Others were asked a little less by the time that the first one is known. A game that does it to all of them
		-- would otherwise get that one named.
		if Liveness.IsEvading(other.State, now, ALIKE_ASKED) then
			return true
		end
		local share = Liveness.GetShare(other.State, now)
		return if share and share >= GOOD_SHARE then false else nil
	end,
}

--- Things that staff are told, but that don't count: scripts that never started, and a device that doesn't answer while
--- its player only does what isn't on foot.
local function tellRest(watch: Watch, now: number)
	local requests = 0
	for _, count in Traffic.Expected(watch.Player) do
		requests += count
	end
	local drives = isDriving(watch)
	if requests > watch.Requests or drives then
		watch.Used += 1
	end
	watch.Requests = requests
	local state = watch.State
	if not state.AnsweredAt then
		-- Only when it works for others here, and for somebody who plays.
		if
			now - watch.JoinedAt >= UNSTARTED_SECONDS
			and state.Seconds >= USED_SECONDS
			and (hasAnswered or Calibration.HasSessions())
		then
			tellOdd(watch, UNSTARTED)
		end
	elseif not state.SilentSince and Liveness.IsEvading(state, now) then
		watch.WasEvading = true
		tellOdd(watch, EVADING)
	elseif #Liveness.GetNeverRan(state) > 0 and not watch.Told.Partial then
		tellOdd(watch, PARTIAL)
	elseif
		now - state.AnsweredAt >= UNSTARTED_SECONDS
		and watch.Used >= USED_SECONDS
		and not Liveness.IsSilent(state, now)
		and isAlone(watch.Player, now)
	then
		tell(
			watch,
			"Used",
			"has a device that hasn't answered for 10 minutes, although things are used from it"
		)
	end
end

local function update(watch: Watch, now: number, delta: number)
	local state = watch.State
	local isActive = Movement.IsActive(watch.Player)
	if isActive then
		Liveness.NoteActive(state, now)
	end
	if now - watch.SecondAt >= 1 then
		watch.SecondAt = now
		tellRest(watch, now)
		Answers.Update(watch.Device, isCurrent, report)
		if isActive and Liveness.IsSilent(state, now) then
			concludeSilence(watch, now)
		elseif isActive and state.SilentSince and state.SilentFails > 0 then
			-- Not for sure yet, but enough to make somebody else's silence doubtful.
			silent[watch.Player.UserId] = now
		end
	end
	if not state.PanicAt then
		deliver(watch, now, isActive, delta)
	end

	local round: Round? = nil
	for index = #watch.Rounds, 1, -1 do
		local other = watch.Rounds[index]
		if not other.IsOver then
			round = other
		elseif now - other.At > KEEP_SECONDS then
			table.remove(watch.Rounds, index)
		end
	end
	if round then
		if not round.ActiveFrom and now >= round.At + ASK_SECONDS / 2 then
			round.ActiveFrom = state.Seconds
		end
		Answers.Follow(watch.Device)
		if now >= round.EndAt then
			finish(watch, round)
		elseif now >= round.AskAt and not round.HasAsked then
			round.HasAsked = true
			for slot, copy in round.Copies do
				if not round.Entries[slot] and isCurrent(copy) then
					send(copy, Plan.EncodeWords(Plan.AGAIN, { round.Plan.Beat }))
				end
			end
		end
	elseif now >= watch.NextAt and not state.PanicAt then
		watch.NextAt = now + random:NextNumber(MIN_SECONDS, MAX_SECONDS)
		ask(watch)
	end
end

local function stop(watch: Watch)
	watches[watch.Player] = nil
	-- Also those that nothing is expected of any more, since they stay until the next one comes.
	for _, slot in SLOTS do
		forget(watch, slot)
		Delivery.Withdraw(watch.Player, slot)
	end
end

local function onPlayer(player: Player)
	if watches[player] or player.Parent ~= Players then
		return
	end
	local now = os.clock()
	watches[player] = {
		Player = player,
		JoinedAt = now,
		SpawnedAt = now,
		State = Liveness.new(),
		Device = Answers.new(player),
		Copies = {},
		Rounds = {},
		Beat = 0,
		-- So that not everyone is asked in the same moment.
		NextAt = now + random:NextNumber(MIN_SECONDS, MAX_SECONDS),
		ClearedAt = {},
		Waited = {},
		IsIncomplete = false,
		Told = {},
		Noted = {},
		WasSilent = false,
		WasEvading = false,
		SilentToldAt = -math.huge,
		NewOdd = 0,
		Requests = 0,
		Used = 0,
		SecondAt = now + random:NextNumber(),
	}
end

--- Looks at somebody. A mistake in here must not reach other players, and never becomes silence of this one.
local function tryUpdate(watch: Watch, now: number, delta: number)
	local ok, problem = pcall(update, watch, now, delta)
	if ok then
		return
	end
	local count = (problems[watch.Player] or 0) + 1
	problems[watch.Player] = count
	-- What came of this round may be nonsense.
	table.clear(watch.Rounds)
	if count == 1 then
		warn(`[Keystone] Could not look at the device of {watch.Player.Name}: {problem}`)
	elseif count >= MAX_PROBLEMS then
		stop(watch)
	end
end

--- Starts sending the scripts and asking them, unless Config.AntiCheat.Client or ;acmode turned that off.
function Beat.Start()
	isRunning = true
	Players.PlayerRemoving:Connect(function(player)
		local watch = watches[player]
		watches[player], problems[player] = nil, nil
		if not watch then
			return
		end
		Answers.Forget(player.UserId)
		if watch.State.AnsweredAt and os.clock() - watch.JoinedAt >= SESSION_SECONDS and not isStudio then
			-- When nobody else had it, it says nothing about how devices do here, and one player can't turn K-12 off.
			Calibration.NoteSession(watch.WasSilent or (watch.WasEvading and not watch.Told.Evading))
		end
	end)
	local spawned: { [Player]: boolean } = {}
	local function listen(player: Player)
		if not spawned[player] then
			spawned[player] = true
			player.CharacterAdded:Connect(function()
				local watch = watches[player]
				if watch then
					watch.SpawnedAt = os.clock()
				end
			end)
			player.Destroying:Once(function()
				spawned[player] = nil
			end)
		end
	end

	local last = os.clock()
	local elapsed = 0
	RunService.Heartbeat:Connect(function(frame: number)
		elapsed += frame
		if elapsed < TICK_SECONDS then
			return
		end
		elapsed = 0
		local now = os.clock()
		local delta = math.min(now - last, 1)
		last = now
		local isWanted = isOn()
		for _, player in Players:GetPlayers() do
			local watch = watches[player]
			if (problems[player] or 0) >= MAX_PROBLEMS then
				continue
			elseif isWanted and not watch then
				listen(player)
				onPlayer(player)
			elseif watch and not isWanted then
				stop(watch)
			elseif watch then
				tryUpdate(watch, now, delta)
			end
		end
	end)
end

--- What one script does, in words for staff.
local function describe(watch: Watch, slot: Slot, now: number): string
	local part = Liveness.GetPart(watch.State, slot)
	local copy = watch.Copies[slot]
	local at = part.AnsweredAt
	if part.LeftOut then
		return part.LeftOut
	elseif part.IsGone then
		return "Was removed or turned off on their device"
	elseif part.Stopped > 0 and part.HealthySince == nil then
		return `Was sent again, and stopped without an answer {if part.Stopped == 1
			then "once"
			else `{part.Stopped} times`}`
	elseif part.Failed > 0 and part.HealthySince == nil then
		return "Stopped answering, so it was sent again"
	elseif part.Stays and part.HealthySince == nil then
		return "Didn't work outside of PlayerGui, so it was sent again to stay there"
	elseif at and now - at > ANSWERS_SECONDS then
		local minutes = math.round((now - at) / 60)
		return `Last answered {if minutes == 1 then "a minute" else `{minutes} minutes`} ago`
	elseif part.Misses > 0 then
		return "Didn't answer the last time"
	elseif at then
		return "Answers"
	elseif copy and copy.ReadyAt then
		return "Started"
	elseif slot == FACE and not copy and now - watch.JoinedAt < FACE_SECONDS then
		return "Is sent a minute after joining"
	end
	return "Hasn't started yet"
end

--- What else staff should know about a device, or nil.
local function describeRest(watch: Watch, now: number): string?
	local notes: { string } = {}
	if watch.IsIncomplete then
		table.insert(
			notes,
			"What everyone has of Keystone was removed there, so messages and effects can't work."
		)
	end
	if Liveness.IsEvading(watch.State, now) then
		local share = Liveness.GetShare(watch.State, now) or 0
		table.insert(
			notes,
			`Only {math.round(share * 100)} of 100 questions in the last 20 minutes were answered in time.`
		)
	end
	if #Liveness.GetNeverRan(watch.State) > 0 then
		table.insert(
			notes,
			"Some of them never ran there, although others did. So the device can run them, and something in the game or on "
				.. "the device keeps it from that."
		)
	end
	if
		watch.State.AnsweredAt
		and now - watch.State.AnsweredAt > ANSWERS_SECONDS
		and watch.Used >= USED_SECONDS
	then
		table.insert(notes, "Meanwhile things are used from it, or it drives something.")
	end
	if Answers.IsBlind(watch.Device) then
		table.insert(notes, "It says of nearly every check that it can't tell, so its answers mean little.")
	end
	return if #notes > 0 then table.concat(notes, " ") else nil
end

--- What is known about a player's device. "off" while there is nothing to ask.
function Beat.GetState(player: Player): Types.BeatState
	local watch = watches[player]
	local slots: { [Slot]: string } = {}
	if not watch or not isOn() then
		return { Status = "off", Slots = slots }
	end
	local now, state = os.clock(), watch.State
	local isDegraded = #Liveness.GetNeverRan(state) > 0
	for _, slot in SLOTS do
		slots[slot] = describe(watch, slot, now)
		local part = Liveness.GetPart(state, slot)
		isDegraded = isDegraded or (part.Failed > 0 and part.HealthySince == nil and not part.LeftOut)
	end
	local status: Types.BeatStatus = if state.PanicAt
		then "panic"
		elseif Liveness.IsSilent(state, now) then "silent"
		elseif state.SuspectAt and now - state.SuspectAt < SUSPECT_SECONDS then "suspicious"
		elseif not state.AnsweredAt then (if now - watch.JoinedAt >= UNSTARTED_SECONDS
			then "unstarted"
			else "starting")
		elseif isDegraded or state.SilentSince or Liveness.IsEvading(state, now) then "degraded"
		elseif now - state.AnsweredAt > ANSWERS_SECONDS then "quiet"
		else "healthy"
	return { Status = status, Slots = slots, Note = describeRest(watch, now) }
end

--- For each script, on how many devices it answers from outside of PlayerGui, and on how many it had to stay there because
--- it didn't work out there.
function Beat.CountAway(): { [Slot]: { Away: number, Staying: number } }
	local counts: { [Slot]: { Away: number, Staying: number } } = {}
	for _, slot in SLOTS do
		local count = { Away = 0, Staying = 0 }
		for _, watch in watches do
			local part = Liveness.GetPart(watch.State, slot)
			if part.HealthySince then
				count.Away += if part.IsAway then 1 else 0
				count.Staying += if part.IsAway or not Hiding.IsOn then 0 else 1
			end
		end
		counts[slot] = count
	end
	return counts
end

--- False once the scripts of a player's session said that they are being tampered with, unless that wasn't tried in
--- Roblox yet or it is Studio.
function Beat.Trusted(player: Player): boolean
	local watch = watches[player]
	return isStudio or not Checks.LiveTested.Panic or watch == nil or watch.State.PanicAt == nil
end

return Beat
