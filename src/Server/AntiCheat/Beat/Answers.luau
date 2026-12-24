--!strict
--[[
	What the scripts on a device are asked, and what the right answer is.

	About half of the questions have an answer that the server knows or has just changed. For the others the answers of
	all players are compared, since a new version of Roblox may change them for everyone: until enough players have
	answered, or when most of them give the odd one, it says nothing about anybody.

	Nothing counts the first time. Something has to be wrong twice in a row, and what can't be told isn't wrong. An
	answer that came too late is still looked at, but only for what doesn't depend on when it was given.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Hash = require(script.Parent.Hash)
local Movement = require(script.Parent.Parent.Movement)
local Plan = require(script.Parent.Plan)
local Score = require(script.Parent.Parent.Score)
local Signatures = require(script.Parent.Parent.Signatures)
local Types = require(script.Parent.Parent.Types)

type Slot = Types.Slot
type Question = Plan.Question

--- One copy of a script that was sent to a device.
export type Copy = {
	Player: Player,
	Slot: Slot,
	Channel: RemoteEvent,
	--- The same without a promise that anything arrives. Nil in a container without one.
	Quick: UnreliableRemoteEvent?,
	--- Where the script finds attributes that the server sets, and by whose name the others on the device find it: its
	--- container, or its channel once it has left PlayerGui.
	Board: Instance,
	--- Whether it was allowed to leave PlayerGui, when it said that it does, and whether it started after that.
	MayLeave: boolean,
	LeavingAt: number?,
	IsAway: boolean?,
	--- Whether a value that the server set ever reached it out there, and how often it was asked and didn't have it.
	HasValue: boolean?,
	Valueless: number,
	Key: Hash.Pair,
	AddedAt: number,
	--- When it said that it runs. Nil until then.
	ReadyAt: number?,
	--- Messages that came from it, and when those to it were sent. Without what goes through the unreliable one.
	Received: number,
	Sent: { number },
}

--- What is known about the answers of one player.
export type Device = {
	Player: Player,
	--- How often each check was wrong in a row.
	Streaks: { [string]: number },
	--- What the server knew when it asked the questions of the current round.
	Known: Known?,
	--- Counts of messages that are compared once everything on the way must have arrived.
	Claims: { { Copy: Copy, Count: number, At: number } },
	--- The value for check 10, the one before it, and when it changed.
	Value: number,
	LastValue: number,
	ValueAt: number,
	--- Effects that ran when it was asked last.
	Effects: { [string]: boolean },
	--- What was seen in the console, by copy, and what isn't told yet since somebody else may report the same.
	Console: { [Copy]: number },
	Waiting: { { Signature: number, At: number } },
	--- Effects that the device has said to run, for as long as the server keeps them on.
	Shown: { [string]: boolean },
	--- Checks that compare players and were told about already.
	Told: { [string]: boolean },
	--- Results of checks that can nearly always tell, and how many of them said that they can't.
	Results: number,
	Unknown: number,
}

--- What the server knew when it asked the questions of a round.
export type Known = {
	At: number,
	--- Where the player has been since then, and the character they had.
	Trail: { Vector3 },
	Character: Model?,
	IsMoved: boolean,
	Sent: { [Copy]: number },
	Received: { [Copy]: number },
	--- Somebody else's root part and its size.
	Other: { Root: BasePart, Size: Vector3 }?,
	Effect: string?,
}

--- Hears of what is wrong with somebody's answers, with a check of Checks.All.
export type Report = (player: Player, check: Types.CheckId, numbers: { number }, points: number?) -> ()

local Answers = {}

local LINK, BODY, ENGINE, FACE = 1, 2, 3, 4
--- What each script can be asked. Check 15, the console, is always asked, and 6 of two scripts at once.
local CATALOGUE: { [Slot]: { number } } = {
	[LINK] = { 1, 2, 3, 8, 13 },
	[BODY] = { 4, 8, 9, 10, 11, 12 },
	[ENGINE] = { 1, 2, 5, 7, 14 },
	[FACE] = { 3, 4, 8 },
}
local BOTH_CHANCE = 1 / 3
--- What a script on the device can only have by looking at Roblox itself, so that players are compared.
local COMPARED: { [number]: boolean } = { [1] = true, [2] = true, [7] = true, [8] = true, [14] = true }
--- Players that must have answered, and the part of them that must agree.
local MIN_PLAYERS, MIN_SHARE = 20, 0.8
--- From so many players with the same odd answer on, it is a kind of device and says nothing about them.
local SAME_ANSWER = 2
--- How long the answers of somebody who left still show what is usual. Later there may be a new version of Roblox.
local REMEMBER_SECONDS = 3600
--- What can be judged when the answer came late: it is right or wrong whenever it was given.
local TIMELESS: { [number]: boolean } =
	{ [1] = true, [2] = true, [3] = true, [5] = true, [7] = true, [8] = true, [14] = true, [15] = true }
--- Checks that often have nothing to look at. All others can nearly always tell.
local MAY_BE_UNKNOWN: { [number]: boolean } =
	{ [9] = true, [10] = true, [11] = true, [12] = true, [13] = true }
--- Results that it takes to say that a device can never tell, and the part of them.
local BLIND_RESULTS, BLIND_SHARE = 40, 0.8
--- Whoever reports more messages than this is no reason to excuse others who have one of them.
local MAX_EXCUSES = 3

--- Seconds after which every message has arrived.
local ARRIVE_SECONDS = 10
local MAX_SILENT_PUSHES = 2
--- How often a script outside of PlayerGui may say that it doesn't have a value, until it has to stay there instead.
local MAX_VALUELESS = 3
local MAX_DISTANCE = 25
--- How far somebody else is at most when their size is asked for, so that the device has them.
local NEAR = 150
--- Steps that positions are sent in, and after how many they repeat.
local STEP, HEIGHT_STEP, SPAN, HEIGHT_SPAN = 2, 4, 2 ^ 11, 2 ^ 10
--- Seconds that a signature waits for somebody else to report it as well.
local CONSOLE_SECONDS = 60
--- How long ago movement must have been odd for the device's own numbers to say anything.
local MOVED_SECONDS = 60

--- By script and check: how many players gave each answer, and the last one of each player.
type Group = { Counts: { [number]: number }, Players: { [number]: number }, Total: number }
local groups: { [string]: Group } = {}
--- Who reported each signature in this server, by user ID.
local reporters: { [number]: { [number]: boolean } } = {}
--- The names of those who left lately, the newest last. An error about them can still be told of.
local GONE_SECONDS = 300
local gone: { { Name: string, DisplayName: string, At: number } } = {}

local random = Random.new()

function Answers.new(player: Player): Device
	return {
		Player = player,
		Streaks = {},
		Claims = {},
		Value = 0,
		LastValue = 0,
		ValueAt = -math.huge,
		Effects = {},
		Console = {},
		Waiting = {},
		Shown = {},
		Told = {},
		Results = 0,
		Unknown = 0,
	}
end

--- Forgets what somebody who left has answered, after a while.
function Answers.Forget(userId: number)
	task.delay(REMEMBER_SECONDS, function()
		if Players:GetPlayerByUserId(userId) then
			return
		end
		for _, group in groups do
			local value = group.Players[userId]
			if value then
				local left = group.Counts[value] - 1
				group.Players[userId] = nil
				group.Counts[value] = if left > 0 then left else nil :: any
				group.Total -= 1
			end
		end
	end)
end

--- Whether a device says of nearly everything that it can't tell.
function Answers.IsBlind(device: Device): boolean
	return device.Results >= BLIND_RESULTS and device.Unknown >= device.Results * BLIND_SHARE
end

--- How many messages to a script were sent before a time.
local function countSent(copy: Copy, before: number): number
	local count = #copy.Sent
	while count > 0 and copy.Sent[count] > before do
		count -= 1
	end
	return count
end

--- What the parameter for a check is, or nil when it can't be asked now. Notes what the server knows.
local function prepare(device: Device, copy: Copy, check: number, known: Known, now: number): number?
	local player = device.Player
	local parts = Characters.Get(player)
	if check == 5 then
		return random:NextInteger(0, Plan.UNKNOWN - 1)
	elseif check == 9 then
		return if parts then 0 else nil
	elseif check == 10 then
		if now - device.ValueAt >= ARRIVE_SECONDS then
			device.LastValue, device.Value, device.ValueAt =
				device.Value, random:NextInteger(1, Plan.UNKNOWN - 1), now
		end
		copy.Board:SetAttribute("Value", device.Value)
		return 0
	elseif check == 11 then
		local root = if parts then parts.Root else nil
		for _, other in if root then Players:GetPlayers() else {} do
			local theirs = if other ~= player then Characters.Get(other) else nil
			if theirs and (theirs.Root.Position - (root :: BasePart).Position).Magnitude <= NEAR then
				known.Other = { Root = theirs.Root, Size = theirs.Root.Size }
				return other.UserId % 2 ^ 32
			end
		end
		return nil
	elseif check == 12 then
		return if parts then random:NextInteger(0, 2) else nil
	elseif check == 13 then
		local list: { string } = {}
		for _, effect in Effects.GetClientEffects(player) do
			local name = Disguise.Get(`Keystone_{effect.Name}`)
			-- Without other names it is the server that sets the attribute, and not for those that nobody sees.
			if device.Effects[effect.Name] and (Disguise.IsOn() or player:GetAttribute(name)) then
				table.insert(list, name)
			end
		end
		if #list == 0 then
			return nil
		end
		known.Effect = list[random:NextInteger(1, #list)]
		return 0
	elseif check == 14 and RunService:IsStudio() then
		return nil
	end
	return 0
end

--- Draws questions for the scripts that are to answer. Returns them, the name that check 13 is about, and the messages
--- to send each script before, which it only counts.
function Answers.Ask(
	device: Device,
	copies: { [Slot]: Copy },
	slots: { Slot }
): ({ [Slot]: { Question } }, string?, { [Slot]: number })
	local now = os.clock()
	local parts = Characters.Get(device.Player)
	local known: Known = {
		At = now,
		Trail = if parts then { parts.Root.Position } else {},
		Character = if parts then parts.Character else nil,
		IsMoved = Movement.HasBlinked(device.Player),
		Sent = {},
		Received = {},
	}
	device.Known = known
	local questions: { [Slot]: { Question } } = {}
	local pushes: { [Slot]: number } = {}
	local isBoth = table.find(slots, LINK) ~= nil
		and table.find(slots, ENGINE) ~= nil
		and random:NextNumber() < BOTH_CHANCE
	local both = random:NextInteger(0, Plan.UNKNOWN - 1)
	for _, slot in slots do
		local copy = copies[slot]
		known.Sent[copy] = countSent(copy, now - ARRIVE_SECONDS)
		known.Received[copy] = copy.Received
		local list: { Question } = {}
		if slot == BODY then
			table.insert(list, { Check = 15, Parameter = 0 })
		elseif isBoth and slot ~= FACE then
			table.insert(list, { Check = 6, Parameter = both })
		end
		local checks = table.clone(CATALOGUE[slot])
		random:Shuffle(checks)
		for _, check in checks do
			local parameter = if #list < Plan.MAX_QUESTIONS
				then prepare(device, copy, check, known, now)
				else nil
			if parameter then
				table.insert(list, { Check = check, Parameter = parameter })
				pushes[slot] = if check == 4
					then random:NextInteger(0, MAX_SILENT_PUSHES)
					else pushes[slot] or 0
			end
		end
		random:Shuffle(list)
		questions[slot] = list
	end
	local before = device.Shown
	device.Effects, device.Shown = {}, {}
	for _, effect in Effects.GetClientEffects(device.Player) do
		local name = Disguise.Get(`Keystone_{effect.Name}`)
		device.Effects[effect.Name] = true
		device.Shown[name] = before[name]
	end
	return questions, known.Effect, pushes
end

--- Notes where the player is, for as long as an answer is awaited. Called several times a second.
function Answers.Follow(device: Device)
	local known = device.Known
	local parts = if known then Characters.Get(device.Player) else nil
	if known and parts then
		table.insert(known.Trail, parts.Root.Position)
		known.IsMoved = known.IsMoved
			or parts.Character ~= known.Character
			or Movement.HasBlinked(device.Player)
	end
end

--- Whether nearly everyone gives another answer than this one, and nobody else this one. Nil while there are too few
--- to tell, or when several share the odd answer: a version of Roblox that isn't everywhere yet looks like that.
local function isUnusual(key: string, userId: number, value: number): boolean?
	local group = groups[key] or { Counts = {}, Players = {}, Total = 0 }
	groups[key] = group
	local last = group.Players[userId]
	if last then
		local left = group.Counts[last] - 1
		-- Whoever sends another one each time would leave all of them behind.
		group.Counts[last] = if left > 0 then left else nil :: any
	else
		group.Total += 1
	end
	group.Players[userId] = value
	group.Counts[value] = (group.Counts[value] or 0) + 1
	if group.Total < MIN_PLAYERS then
		return nil
	end
	for other, count in group.Counts do
		if count >= group.Total * MIN_SHARE then
			if other == value then
				return false
			end
			return if group.Counts[value] >= SAME_ANSWER then nil else true
		end
	end
	return nil
end

--- How far a position that was sent is from the nearest place where the player has been.
local function getDistance(packed: number, trail: { Vector3 }): number
	local x, z, y = packed % SPAN, packed // SPAN % SPAN, packed // SPAN // SPAN
	local function gap(sent: number, value: number, step: number, span: number): number
		local difference = (sent - value / step) % span
		return math.min(difference, span - difference) * step
	end
	local nearest = math.huge
	for _, position in trail do
		nearest = math.min(
			nearest,
			Vector3.new(
				gap(x, position.X, STEP, SPAN),
				gap(y, position.Y, HEIGHT_STEP, HEIGHT_SPAN),
				gap(z, position.Z, STEP, SPAN)
			).Magnitude
		)
	end
	return nearest
end

--- The longest way between two of the places, since the player was in between as well.
local function getStride(trail: { Vector3 }): number
	local longest = 0
	for index = 2, #trail do
		longest = math.max(longest, (trail[index] - trail[index - 1]).Magnitude)
	end
	return longest
end

local function hasMovedOddly(player: Player): boolean
	local record = Score.Find(player.UserId)
	return record ~= nil
		and Score.CountRecent(record, MOVED_SECONDS, "Speed")
				+ Score.CountRecent(record, MOVED_SECONDS, "Rise")
			> 0
end

--- Whether an answer is wrong, or nil when that can't be told.
local function isWrong(device: Device, known: Known, copy: Copy, question: Question, value: number): boolean?
	local check, now = question.Check, os.clock()
	local player = device.Player
	if check == 3 then
		table.insert(device.Claims, { Copy = copy, Count = value, At = now })
		-- What came before the question was sent before the answer. The other way around is looked at later.
		return if value < known.Received[copy] then true else nil
	elseif check == 4 then
		return value < known.Sent[copy] or value > #copy.Sent
	elseif check == 5 then
		return value ~= bit32.byteswap(question.Parameter)
	elseif check == 9 then
		if known.IsMoved or #known.Trail == 0 then
			return nil
		end
		return getDistance(value, known.Trail) > MAX_DISTANCE + getStride(known.Trail)
	elseif check == 10 then
		if value == device.Value then
			return false
		end
		return if value == device.LastValue and known.At == device.ValueAt then nil else true
	elseif check == 11 then
		local other = known.Other
		if not other or not other.Root:IsDescendantOf(Workspace) or other.Root.Size ~= other.Size then
			return nil
		end
		local size = other.Size
		for index, length in { size.X, size.Y, size.Z } do
			local sent = value // 2 ^ (10 * (index - 1)) % 2 ^ 10
			if math.abs(sent - math.min(length * 10, 1022)) > 1 then
				return true
			end
		end
		return false
	elseif check == 12 then
		local parts = Characters.Get(player)
		if not parts or not hasMovedOddly(player) then
			return nil
		end
		local humanoid = parts.Humanoid
		local expected = if question.Parameter == 0
			then humanoid.WalkSpeed
			elseif question.Parameter == 1 then (if humanoid.UseJumpPower
				then humanoid.JumpPower
				else humanoid.JumpHeight)
			else Workspace.Gravity
		return math.abs(value / 100 - expected) > 0.05 * math.max(1, expected)
	elseif check == 13 then
		local name = known.Effect :: string
		if value == 1 then
			device.Shown[name] = true
			return false
		end
		-- One that never ran may still be on its way, or not work on this device. Only one that was stopped is odd.
		for _, effect in if device.Shown[name] then Effects.GetClientEffects(player) else {} do
			if Disguise.Get(`Keystone_{effect.Name}`) == name then
				return true
			end
		end
		return nil
	elseif COMPARED[check] then
		-- 0 is how it should be, so that is never held against anyone.
		local unusual = isUnusual(`{copy.Slot} {check}`, player.UserId, value)
		return if value == 0 then false else unusual
	end
	return nil
end

--- Counts how often in a row something was wrong. Reports it the second time, and what compares players only once.
local function note(device: Device, id: string, wrong: boolean?, report: Report)
	if wrong == nil then
		return
	end
	local count = if wrong then (device.Streaks[id] or 0) + 1 else 0
	device.Streaks[id] = count
	if count >= 2 then
		local check = string.match(id, "%u%d+") :: string
		device.Streaks[id] = 0
		if COMPARED[tonumber(string.sub(check, 2)) :: number] then
			if device.Told[check] then
				return
			end
			device.Told[check] = true
		end
		report(device.Player, check, {})
	end
end

local function hasName(player: { Name: string, DisplayName: string }, signature: string): boolean
	return string.find(string.lower(player.Name), signature, 1, true) ~= nil
		or string.find(string.lower(player.DisplayName), signature, 1, true) ~= nil
end

--- Whether a signature is in the name of somebody whom an error of Roblox itself can be about: they are here, or were
--- when it can have happened.
local function isInName(signature: string): boolean
	for _, player in Players:GetPlayers() do
		if hasName(player, signature) then
			return true
		end
	end
	while gone[1] and os.clock() - gone[1].At > GONE_SECONDS do
		table.remove(gone, 1)
	end
	for _, player in gone do
		if hasName(player, signature) then
			return true
		end
	end
	return false
end

--- Notes signatures that weren't seen before. Those that several players report come from the game, unless one of them
--- reports nearly all there are, which would excuse everyone.
local function readConsole(device: Device, copy: Copy, value: number)
	local before = device.Console[copy] or 0
	device.Console[copy] = value
	local list = Signatures.Get()
	for index = 1, 12 do
		local bit = 2 ^ (index - 1)
		local signature = list[index]
		if
			signature
			and bit32.btest(value, bit)
			and not bit32.btest(before, bit)
			and not isInName(signature)
		then
			reporters[index] = reporters[index] or {}
			reporters[index][device.Player.UserId] = true
			table.insert(device.Waiting, { Signature = index, At = os.clock() })
		end
	end
end

--- Judges the results of one script, whose tag was right. For an answer that came too late, late is what the server
--- knew when it asked.
function Answers.Judge(
	device: Device,
	copy: Copy,
	questions: { Question },
	results: { number },
	report: Report,
	late: Known?
)
	local known = late or device.Known
	if not known or #results ~= #questions then
		return
	end
	for index, question in questions do
		local value = results[index]
		if not MAY_BE_UNKNOWN[question.Check] then
			if device.Results >= 2 * BLIND_RESULTS then
				device.Results /= 2
				device.Unknown /= 2
			end
			device.Results += 1
			device.Unknown += if value == Plan.UNKNOWN then 1 else 0
		end
		if question.Check == 10 and copy.IsAway and not copy.HasValue and not late then
			-- Attributes may not get to what the device itself has moved, which is no sign of anything.
			-- The one before it got there as well, only later than the question.
			copy.HasValue = value == device.Value or value == device.LastValue
			copy.Valueless += if copy.HasValue then 0 else 1
		end
		if
			value == Plan.UNKNOWN
			or (late and not TIMELESS[question.Check])
			or (question.Check == 10 and copy.IsAway and not copy.HasValue)
		then
			continue
		elseif question.Check == 15 then
			readConsole(device, copy, value)
		elseif question.Check ~= 6 then
			local wrong = isWrong(device, known, copy, question, value)
			note(device, `{copy.Slot} C{question.Check}`, wrong, report)
		end
	end
end

--- Whether what the server sets doesn't get to a script since it has left PlayerGui.
function Answers.IsCutOff(copy: Copy): boolean
	return copy.IsAway == true and not copy.HasValue and copy.Valueless >= MAX_VALUELESS
end

--- Compares what two scripts in different Luau states said about the same thing.
function Answers.Compare(
	device: Device,
	questions: { [Slot]: { Question } },
	results: { [Slot]: { number } },
	report: Report
)
	local values = {}
	for slot, list in results do
		for index, question in questions[slot] do
			local value = list[index]
			if question.Check == 6 and value and value ~= Plan.UNKNOWN then
				table.insert(values, value)
			end
		end
	end
	if #values == 2 then
		note(device, "C6", values[1] ~= values[2], report)
	end
end

--- Judges what has waited long enough. Called now and then.
function Answers.Update(device: Device, isCurrent: (copy: Copy) -> boolean, report: Report)
	local now = os.clock()
	for index = #device.Claims, 1, -1 do
		local claim = device.Claims[index]
		if now - claim.At >= ARRIVE_SECONDS then
			table.remove(device.Claims, index)
			if isCurrent(claim.Copy) then
				note(device, `{claim.Copy.Slot} C3`, claim.Copy.Received < claim.Count, report)
			end
		end
	end
	for index = #device.Waiting, 1, -1 do
		local entry = device.Waiting[index]
		if now - entry.At >= CONSOLE_SECONDS then
			table.remove(device.Waiting, index)
			local others = 0
			for userId in reporters[entry.Signature] do
				local count = 0
				for _, list in reporters do
					count += if list[userId] then 1 else 0
				end
				others += if userId ~= device.Player.UserId and count <= MAX_EXCUSES then 1 else 0
			end
			if others == 0 then
				report(device.Player, "Console", { entry.Signature })
			end
		end
	end
	for copy in device.Console do
		if not isCurrent(copy) then
			device.Console[copy] = nil
		end
	end
end

Players.PlayerRemoving:Connect(function(player)
	local now = os.clock()
	while gone[1] and now - gone[1].At > GONE_SECONDS do
		table.remove(gone, 1)
	end
	table.insert(gone, { Name = player.Name, DisplayName = player.DisplayName, At = now })
end)

return Answers
