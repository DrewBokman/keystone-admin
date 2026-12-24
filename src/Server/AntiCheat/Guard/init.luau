--!strict
--[[
	Checks requests before the experience's own scripts act on them. For developers, as API.Guard.

		Guard.Remote(ReplicatedStorage.Buy, {
			Args = { { Type = "string", MaxLength = 30 }, { Type = "integer", Min = 1, Max = 99 } },
			Rate = 5,
			Near = workspace.Shop,
			Alive = true,
		}, function(player, item, amount)
			...
		end)

	It refuses what can't be right, whether or not anyone is cheating and whether or not the anti-cheat is on or a
	check may act yet: these are the rules of the experience. What looks like more than bad luck is also handed to
	the score.

	It only knows about what it was handed, and never listens to anything else. A remote keeps events until
	somebody listens, so listening to one that isn't ours could swallow them.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AntiCheat = script.Parent
local Characters = require(AntiCheat.Parent.Characters)
local Crowd = require(AntiCheat.Crowd)
local Hits = require(script.Hits)
local Pace = require(script.Pace)
local Rules = require(script.Rules)
local ServerErrors = require(AntiCheat.ServerErrors)
local Types = require(AntiCheat.Types)
local report = require(script.Report)

--- What one argument has to be: a name such as "string", "number", "integer", "boolean", "Vector3", "CFrame" or
--- "Instance", or a table with more conditions. NaN and infinity are never allowed.
export type ArgRule = Rules.ArgRule

export type RemoteRules = {
	--- One for each argument. More arguments than rules are refused.
	Args: { ArgRule },
	--- Calls per second for one player. Without it there is no limit.
	Rate: number?,
	--- How many of them at once, for what a bad connection held back. Twice the Rate when left out.
	Burst: number?,
	--- What the player has to be near to: an instance for its usual reach, or the instance among the arguments
	--- by its number. That is the distance of its prompt or click detector, or 20 studs. A player can name any
	--- instance that they are near to, so give the argument an Under or IsA as well.
	Near: (Instance | number)?,
	--- Whether the player has to be alive.
	Alive: boolean?,
	--- The last word, with the player and the arguments. An error in it refuses the call.
	Check: ((Player, ...any) -> boolean)?,
}

export type HitRules = {
	--- Studs between the middles of both. What a bad connection makes of it is added.
	Range: number,
	--- Seconds between two hits of the same victim by the same attacker.
	Cooldown: number?,
	--- Whether a wall in between stops it.
	NeedsSight: boolean?,
}

type Arguments = { n: number, [number]: any }
type Remote = RemoteEvent | UnreliableRemoteEvent | RemoteFunction

--- What is known about something that Guard was handed.
type Guarded = {
	HasRate: boolean,
	--- Who sent the wrong kinds of values, and who was too fast.
	Mistaken: Crowd.Crowd,
	Hasty: Crowd.Crowd,
}

local Guard = {}

local RULE_NAMES = { "Args", "Rate", "Burst", "Near", "Alive", "Check" }

--- Strength of an incident that may as well be how the experience works.
local MIN_STRENGTH = 0.25
--- Seconds in which wrong values by one player to one remote are one incident.
local MISTAKE_INTERVAL = 10
--- A prompt may be held shorter than it says by this many seconds and the player's ping, and by this share.
local HOLD_SLACK = 0.25
local HOLD_SHARE = 0.8
--- Seconds in which holding a prompt still counts after it ended, since the two can arrive in any order.
local HOLD_ENDED = 1
--- Seconds between two looks at who is in a hazard, and how far around it counts as touching it.
local HAZARD_INTERVAL = 0.25
local HAZARD_MARGIN = 0.2
--- Seconds between two times of forgetting what Once has kept for long enough.
local SWEEP_INTERVAL = 60

local guarded: { [Instance]: Guarded } = {}
--- Tables with something about each player, emptied when they leave. Weak, since remotes come and go.
local perPlayer: { [{ [any]: any }]: boolean } = setmetatable({}, { __mode = "k" }) :: any
--- What Once remembers: when each key is free again, by user ID, so that rejoining doesn't help.
local claims: { [number]: { [string]: number } } = {}
local lastSweep = 0
--- By part, damage per second.
local hazards: { [BasePart]: number } = {}
local hazardsRunning = false
--- Whether the server hears when somebody starts to hold a prompt. Until one was heard, nobody is refused for it.
local hearsHolds = false

local function newTable(): { [Player]: any }
	local new = {}
	perPlayer[new] = true
	return new
end

local function newPace(rate: number, burst: number): Pace.Pace
	local pace = Pace.new(rate, burst)
	perPlayer[pace.States] = true
	return pace
end

Players.PlayerRemoving:Connect(function(player)
	-- What they sent last still arrives.
	task.defer(function()
		for entries in perPlayer do
			entries[player] = nil
		end
	end)
end)

--- Notes that something has a guard now.
local function register(instance: Instance, hasRate: boolean): Guarded
	local known = guarded[instance]
	if known then
		known.HasRate = known.HasRate or hasRate
		return known
	end
	local entry = { HasRate = hasRate, Mistaken = Crowd.new(), Hasty = Crowd.new() }
	guarded[instance] = entry
	instance.Destroying:Once(function()
		guarded[instance] = nil
	end)
	return entry
end

--- Runs a handler of the experience. Its errors are shown like any other, and never reach the player.
local function run(
	player: Player,
	source: Instance,
	handler: (Player, ...any) -> ...any,
	arguments: Arguments
): ...any
	local results = table.pack(xpcall(handler, function(problem)
		return `{problem}\n{debug.traceback(nil, 2)}`
	end, player, table.unpack(arguments, 1, arguments.n)))
	if results[1] then
		return table.unpack(results, 2, results.n)
	end
	task.spawn(error, results[2], 0)
	ServerErrors.Note(player, source, arguments)
	return
end

local function isPositive(value: unknown): boolean
	return type(value) == "number" and value > 0 and value < math.huge
end

--- Raises for rules that a developer got wrong. A mistake here would otherwise let everything through.
local function checkRules(rules: RemoteRules)
	assert(type(rules) == "table" and type(rules.Args) == "table", "Guard.Remote: the rules need Args.")
	for name in rules :: any do
		assert(table.find(RULE_NAMES, name), `Guard.Remote: there is no rule "{tostring(name)}".`)
	end
	for index, rule in rules.Args do
		local mistake = Rules.FindMistake(rule)
		assert(not mistake, `Guard.Remote: argument {index} {mistake}.`)
	end
	assert(rules.Rate == nil or isPositive(rules.Rate), "Guard.Remote: Rate must be more than 0.")
	assert(
		rules.Burst == nil or (rules.Rate ~= nil and isPositive(rules.Burst) and rules.Burst :: number >= 1),
		"Guard.Remote: Burst must be 1 or more, and needs a Rate."
	)
	local near = rules.Near
	if type(near) == "number" then
		local rule: any = rules.Args[near]
		assert(
			rule == "Instance" or (type(rule) == "table" and rule.Type == "Instance"),
			`Guard.Remote: Near is {near}, but that argument isn't an Instance.`
		)
	else
		assert(
			near == nil or typeof(near) == "Instance",
			"Guard.Remote: Near must be an instance or a number."
		)
	end
end

--- Whether a player was near enough to something. Hands it in when they clearly weren't. That says little about them
--- when the request always is about the same thing: walking off with its window open does the same.
local function isNear(player: Player, instance: Instance, isFixed: boolean?): boolean
	local near, distance, allowed = Hits.IsNear(player, instance)
	if not near and distance and allowed then
		local strength = if isFixed then MIN_STRENGTH else Hits.GetStrength(distance, allowed)
		report(player, "Reach", strength, { distance, allowed })
	end
	return near
end

--- The first argument that breaks its rule and in which way, or nil.
local function findMistake(rules: { ArgRule }, arguments: Arguments): (number?, Rules.Mistake?)
	for index, rule in rules do
		local mistake = Rules.Check(rule, arguments[index])
		if mistake then
			return index, mistake
		end
	end
	for index = #rules + 1, arguments.n do
		if arguments[index] ~= nil then
			return index, "type"
		end
	end
	return nil, nil
end

--- Connects a handler to a remote. It only runs for calls that follow the rules. A refused call of a RemoteFunction
--- returns nothing, and so does one whose handler failed.
function Guard.Remote(remote: Remote, rules: RemoteRules, handler: (Player, ...any) -> ...any)
	assert(
		typeof(remote) == "Instance" and (remote:IsA("BaseRemoteEvent") or remote:IsA("RemoteFunction")),
		"Guard.Remote: the first argument must be a RemoteEvent or RemoteFunction."
	)
	assert(type(handler) == "function", "Guard.Remote: the last argument must be a function.")
	checkRules(rules)

	local rate = rules.Rate
	local pace = if rate then newPace(rate, rules.Burst or math.max(1, rate * 2)) else nil
	local entry = register(remote, rate ~= nil)
	--- When each player's last wrong value was noted.
	local noted = newTable()

	--- Someone whose device runs the experience's own scripts can't send a wrong kind of value, unless those
	--- scripts have a mistake. Then it happens to others too.
	local function noteMistake(player: Player, index: number)
		local wasFull = entry.Mistaken:IsFull()
		if entry.Mistaken:Add(player) then
			if not wasFull then
				warn(
					`[Keystone] {remote:GetFullName()} got a wrong kind of value as argument {index} from several `
						.. "players. One of the experience's own scripts probably sends it."
				)
			end
		elseif os.clock() - (noted[player] or -math.huge) >= MISTAKE_INTERVAL then
			noted[player] = os.clock()
			report(player, "Arguments", 1, { index })
		end
	end

	local function accepts(player: Player, arguments: Arguments): boolean
		if pace and rate then
			local allowed, excessive = pace:Take(player)
			-- When several are that fast, it is the experience that sends so much.
			if excessive and not entry.Hasty:Add(player) then
				report(player, "Rate", 1, { excessive, rate })
			end
			if not allowed then
				return false
			end
		end
		local index, mistake = findMistake(rules.Args, arguments)
		if index then
			if mistake == "type" then
				noteMistake(player, index)
			end
			return false
		end
		if rules.Alive and not Characters.Get(player) then
			return false
		end
		local near = rules.Near
		if near then
			local target = if type(near) == "number" then arguments[near] else near
			-- An optional one that was left out has nothing to be near to.
			if target and not isNear(player, target, type(near) ~= "number") then
				return false
			end
		end
		local check = rules.Check
		return check == nil or not not (run(player, remote, check, arguments))
	end

	local function onCall(player: Player, ...: any): ...any
		local arguments = table.pack(...) :: Arguments
		if accepts(player, arguments) then
			return run(player, remote, handler, arguments)
		end
		return
	end
	if remote:IsA("RemoteFunction") then
		remote.OnServerInvoke = onCall
	else
		(remote :: RemoteEvent).OnServerEvent:Connect(onCall)
	end
end

--- Whether a player held a prompt long enough. An honest connection can deliver the end of it early.
local function wasHeld(player: Player, prompt: ProximityPrompt, began: number?): boolean
	if prompt.HoldDuration <= 0 or not hearsHolds then
		return true
	end
	local needed = prompt.HoldDuration * HOLD_SHARE - HOLD_SLACK - Hits.GetPing(player)
	return began ~= nil and os.clock() - began >= needed
end

--- Runs a handler when a player triggers a prompt that they are near to, held long enough and, if the prompt
--- requires it, can see.
function Guard.Prompt(prompt: ProximityPrompt, handler: (Player) -> ())
	register(prompt, true)
	local holds = newTable()
	prompt.PromptButtonHoldBegan:Connect(function(player)
		hearsHolds = true
		-- From somewhere else it could be held on the way, or all the time.
		holds[player] = if Hits.IsNear(player, prompt) then os.clock() else nil
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player)
		local began = holds[player]
		task.delay(HOLD_ENDED, function()
			if holds[player] == began then
				holds[player] = nil
			end
		end)
	end)
	prompt.Triggered:Connect(function(player)
		local began = holds[player]
		holds[player] = nil
		if
			prompt.Enabled
			and Characters.Get(player)
			and isNear(player, prompt)
			and wasHeld(player, prompt, began)
			and (not prompt.RequiresLineOfSight or Hits.CanSee(player, prompt))
		then
			run(player, prompt, handler, { n = 0 })
		end
	end)
end

--- Runs a handler when a player clicks a detector within its distance.
function Guard.Click(detector: ClickDetector, handler: (Player) -> ())
	register(detector, true)
	detector.MouseClick:Connect(function(player)
		if isNear(player, detector) then
			run(player, detector, handler, { n = 0 })
		end
	end)
end

--- The player whose character an instance is part of, if any.
local function getOwner(instance: Instance): Player?
	local model = instance:FindFirstAncestorWhichIsA("Model")
	while model do
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			return player
		end
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return nil
end

--- Runs a handler when a player touches a part and really was there. That is once for each limb that touches it, so
--- combine it with Guard.Once.
function Guard.Touch(part: BasePart, handler: (Player) -> ())
	register(part, true)
	part.Touched:Connect(function(limb)
		local player = getOwner(limb)
		if not player then
			return
		end
		local could, distance, allowed = Hits.CouldTouch(player, part, limb)
		if could then
			run(player, part, handler, { n = 0 })
		elseif distance and allowed then
			report(player, "Reach", Hits.GetStrength(distance, allowed), { distance, allowed })
		end
	end)
end

--- By cooldown and attacker, then by victim.
local hitPaces: { [number]: { [Player]: Pace.Pace } } = {}

--- Counts a hit against the cooldown between two players.
local function takeHit(attacker: Player, victim: Player, cooldown: number): boolean
	local byAttacker = hitPaces[cooldown]
	if not byAttacker then
		byAttacker = newTable()
		hitPaces[cooldown] = byAttacker
	end
	local pace = byAttacker[attacker]
	if not pace then
		-- Two honest hits can arrive closer to each other than they were made, though not on average.
		pace = newPace(1 / cooldown, 1.5)
		byAttacker[attacker] = pace
	end
	local allowed, excessive = pace:Take(victim)
	if excessive then
		report(attacker, "Rate", 1, { excessive, 1 / cooldown })
	end
	return allowed
end

--- Whether a player could have hit another one just now, and the reason if not. Only ask once for each hit, since a
--- hit that is allowed starts the cooldown.
function Guard.Hit(attacker: Player, victim: Player, rules: HitRules): (boolean, string?)
	assert(isPositive(rules.Range), "Guard.Hit: Range must be more than 0.")
	local cooldown = rules.Cooldown or 0
	assert(cooldown == 0 or isPositive(cooldown), "Guard.Hit: Cooldown must be a number of seconds.")
	if attacker == victim then
		return false, "They can't hit themselves."
	end
	local could, reason, distance, allowed = Hits.Check(attacker, victim, rules.Range, rules.NeedsSight)
	if not could then
		if distance and allowed then
			report(attacker, "Reach", Hits.GetStrength(distance, allowed), { distance, allowed })
		end
		return false, reason
	end
	if cooldown > 0 and not takeHit(attacker, victim, cooldown) then
		return false, "Too soon after their last hit."
	end
	return true, nil
end

--- Hurts everyone who touches a hazard, for the time since the last look.
local function hurt(elapsed: number)
	local characters: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = characters

	for part, damage in hazards do
		if not part.CanTouch or not part:IsDescendantOf(Workspace) then
			continue
		end
		local found = if part:IsA("Part") and part.Shape == Enum.PartType.Block
			then Workspace:GetPartBoundsInBox(
				part.CFrame,
				part.Size + Vector3.one * HAZARD_MARGIN * 2,
				params
			)
			else Workspace:GetPartsInPart(part, params)
		local hurtNow: { [Player]: boolean } = {}
		for _, limb in found do
			local player = getOwner(limb)
			local parts = if player and not hurtNow[player] then Characters.Get(player) else nil
			if player and parts then
				hurtNow[player] = true
				parts.Humanoid:TakeDamage(damage * elapsed)
			end
		end
	end
end

--- Hurts whoever is inside a part or stands on it, in damage per second, whatever their device says about touching
--- it. A force field protects. While the part's CanTouch is off, it is harmless.
function Guard.Hazard(part: BasePart, damage: number)
	assert(
		typeof(part) == "Instance" and part:IsA("BasePart"),
		"Guard.Hazard: the first argument must be a part."
	)
	assert(isPositive(damage), "Guard.Hazard: the damage must be more than 0.")
	if not hazards[part] then
		register(part, true)
		part.Destroying:Once(function()
			hazards[part] = nil
		end)
	end
	hazards[part] = damage
	if hazardsRunning then
		return
	end
	hazardsRunning = true
	local elapsed = 0
	RunService.Heartbeat:Connect(function(delta)
		elapsed += delta
		if elapsed >= HAZARD_INTERVAL then
			-- A server that stood still for a moment doesn't make it up all at once.
			hurt(math.min(elapsed, HAZARD_INTERVAL * 2))
			elapsed = 0
		end
	end)
end

--- Whether an instance is in a player's backpack or character.
function Guard.Own(player: Player, instance: Instance): boolean
	if typeof(instance) ~= "Instance" then
		return false
	end
	local backpack, character = player:FindFirstChildOfClass("Backpack"), player.Character
	return (backpack ~= nil and instance:IsDescendantOf(backpack))
		or (character ~= nil and instance:IsDescendantOf(character))
end

--- True the first time in so many seconds, by player and key. Rejoining the same server doesn't start over.
function Guard.Once(player: Player, key: string, seconds: number): boolean
	assert(isPositive(seconds), "Guard.Once: the seconds must be more than 0.")
	local now = os.clock()
	if now - lastSweep >= SWEEP_INTERVAL then
		lastSweep = now
		for userId, keys in claims do
			for name, freeAt in keys do
				if freeAt <= now then
					keys[name] = nil
				end
			end
			if not next(keys) then
				claims[userId] = nil
			end
		end
	end

	local keys = claims[player.UserId]
	if not keys then
		keys = {}
		claims[player.UserId] = keys
	end
	if (keys[key] or 0) > now then
		return false
	end
	keys[key] = now + seconds
	return true
end

--- Whether something was handed to Guard. For the setup report.
function Guard.IsGuarded(instance: Instance): boolean
	return guarded[instance] ~= nil
end

--- What the setup report should say about what was handed to Guard.
function Guard.GetFindings(): { Types.Finding }
	local findings: { Types.Finding } = {}
	local function add(kind: "note" | "problem", text: string)
		table.insert(findings, { Kind = kind, Text = text })
	end
	for instance, entry in guarded do
		if entry.Mistaken:IsFull() then
			add(
				"problem",
				`{instance.Name} gets wrong kinds of values from several players. One of the experience's own `
					.. "scripts probably sends them."
			)
		end
		if entry.Hasty:IsFull() then
			add(
				"problem",
				`Several players call {instance.Name} much more often than its Rate allows. Either the Rate is `
					.. "too low or a script calls it too often."
			)
		elseif not entry.HasRate then
			add(
				"note",
				`{instance.Name} has a guard without a Rate, so players can call it any number of times.`
			)
		end
	end
	return findings
end

return Guard
