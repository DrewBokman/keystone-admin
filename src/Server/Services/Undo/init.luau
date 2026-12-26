--!strict
--[[
	Puts back what a command did: ;undo, the button in its answer and the one in the log.

	Every command says in its definition, as Undo, what it changes:

		Undo = { "Effects" }                      states that it changes, see States and whoever defines them
		Undo = { States = { "Nuke", "Body" }, ForEveryone = true }
		                                          "Body" is where people are and whether they live. ForEveryone is for those
		                                          that can reach people whom nobody named
		Undo = { States = { "Ban" }, But = "They have to join again by themselves." }
		                                          what stays, for whoever undoes it
		Undo = { Never = "They can join again." } nothing can be put back, and why
		Undo = "nothing"                          it only shows something, or there is nothing to put back
		Undo = "steps"                            it runs other commands, which say it themselves

	Dispatcher calls Open before a line, Begin before and End after every command in it, and Close in the end. All that one
	line did is one Step, also the later steps of a custom command. The states are read before and after a command, which
	costs little, and only what is different is remembered. So no command has any code for undoing, and what is put back is
	what was there before and not a default.

	Only whoever did something can undo it, and only with the right to every command of the step at that moment. Whoever ranks
	as high as them by now is left alone, and so is what somebody else has changed since: that is theirs. Steps are forgotten
	after some minutes, with the person who did them, and when there are too many. What was remembered about somebody goes when
	they leave.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Answer = require(script.Answer)
local Body = require(script.Body)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)
local StandIn = require(Server.StandIn)
local States = require(script.States)
local Visibility = require(Server.Services.Visibility)

require(script.OfPlayers)

--- Seconds after which a step is forgotten.
local KEEP = 300
--- Steps that are kept for one person and for all together.
local MOST_EACH, MOST = 10, 60
--- Changes that are kept for all steps together. One command with an effect for sixty people makes sixty.
local MOST_CHANGES = 6000
--- The command that somebody has to be able to use to undo anything.
local COMMAND = "undo"

type Change = {
	State: States.State,
	Key: any,
	Part: any,
	Before: any,
	After: any,
	--- The command that did it last, and the one that did something with it first.
	Command: string,
}

export type Step = {
	Id: number,
	--- User ID of whoever did it.
	OwnerId: number,
	--- Of a scheduled event. Its owner finds it in the log only, since they didn't just do it.
	IsEvent: boolean,
	--- Time of os.clock of the latest command in it.
	At: number,
	--- The names of its commands that changed something, in order. All of them have to be allowed.
	Commands: { string },
	--- What the step is called for people: the commands that were typed, such as ";bring", or the event.
	Shown: { string },
	--- Commands that can't be put back, with why.
	Never: { { Name: string, Reason: string } },
	--- What stays, from the definitions.
	But: { string },
	Changes: { Change },
	--- The same by state, key and part, so that a thousand of them are found quickly.
	Known: { [States.State]: { [any]: { [any]: Change } } },
	--- How many people have left whom it was for.
	Left: number,
	Watches: { Body.Watch },
	--- Entries of the command log about it, by ID.
	Entries: { [number]: boolean },
	--- What still does something for it, such as its later commands.
	Runners: { Runner },
	--- "open" while its line runs, "ready" when it can be undone, "undone" and "forgotten".
	Phase: "open" | "ready" | "undone" | "forgotten",
}

--- Does something for a step later on, such as the commands of a custom command after a pause, or a bolt that hasn't
--- landed. Stop calls that off.
export type Runner = {
	IsRunning: () -> boolean,
	Stop: () -> (),
}

--- One command while it runs.
export type Record = {
	Step: Step,
	Command: Registry.Command,
	Rule: any,
	Keys: { { State: States.State, Key: any, Before: States.Values } },
	Watch: Body.Watch?,
	--- Whether it runs as part of a custom command or an event, so nobody typed it.
	IsPart: boolean,
}

local Undo = {}

--- All that are kept, the oldest first.
local steps: { Step } = {}
--- Commands that run right now. Several can, since some wait for something.
local running: { Record } = {}
local lastId = 0

------------------------------------------------------------------------------------- what is kept

--- Whether two values of a state are the same.
local function isSame(state: States.State, first: any, second: any): boolean
	if first == second then
		return true
	elseif first == nil or second == nil or not state.Same then
		return false
	end
	return (state :: any).Same(first, second)
end

--- Lets go of a change that is out of reach.
local function drop(change: Change)
	if change.State.Name == "Body" then
		Body.Forget(change.Before)
	elseif change.State.Drop and change.Before ~= nil then
		change.State.Drop(change.Before)
	end
end

local function forget(step: Step)
	step.Phase = "forgotten"
	for _, watch in step.Watches do
		Body.Close(watch)
	end
	for _, change in step.Changes do
		drop(change)
	end
	step.Changes, step.Known, step.Watches, step.Runners = {}, {}, {}, {}
	local index = table.find(steps, step)
	if index then
		table.remove(steps, index)
	end
end

local function isRunning(step: Step): boolean
	for _, runner in step.Runners do
		if runner.IsRunning() then
			return true
		end
	end
	return false
end

--- Keeps within the limits, by forgetting the oldest. The events that somebody saved don't push out what they did
--- themselves.
local function trim(latest: Step)
	local own, all, changes = 0, 0, 0
	for index = #steps, 1, -1 do
		local step = steps[index]
		local isOwn = step.OwnerId == latest.OwnerId and step.IsEvent == latest.IsEvent
		all += 1
		own += if isOwn then 1 else 0
		changes += #step.Changes
		if step ~= latest and ((isOwn and own > MOST_EACH) or all > MOST or changes > MOST_CHANGES) then
			forget(step)
		end
	end
end

--- Forgets a step some minutes after its last command.
local function expire(step: Step)
	task.delay(math.max(step.At + KEEP - os.clock(), 1), function()
		if step.Phase == "forgotten" then
			return
		elseif os.clock() < step.At + KEEP or isRunning(step) then
			expire(step)
		else
			forget(step)
		end
	end)
end

--- Adds a change to a step. When it already changed the same thing, only the first and the last value count.
local function note(
	step: Step,
	command: string,
	state: States.State,
	key: any,
	part: any,
	before: any,
	after: any
)
	if step.Phase == "forgotten" then
		return
	end
	step.Known[state] = step.Known[state] or {}
	local known = step.Known[state]
	known[key] = known[key] or {}
	local change = known[key][part]
	if change then
		change.After, change.Command = after, command
		if isSame(state, change.Before, after) then
			known[key][part] = nil
			table.remove(step.Changes, table.find(step.Changes, change))
		end
		return
	end
	local new: Change = {
		State = state,
		Key = key,
		Part = part,
		Before = before,
		After = after,
		Command = command,
	}
	known[key][part] = new
	table.insert(step.Changes, new)
	if not table.find(step.Commands, command) then
		table.insert(step.Commands, command)
	end
end

--- What a step knows about one thing, or nil.
local function find(step: Step, state: States.State, key: any, part: any): Change?
	local known = step.Known[state]
	return if known and known[key] then known[key][part] else nil
end

--- Lets another value stand for one that had to be made anew, in every step that knows the old one.
local function rename(state: States.State, key: any, part: any, old: any, new: any)
	for _, step in steps do
		local change = find(step, state, key, part)
		if change then
			change.Before = if change.Before == old then new else change.Before
			change.After = if change.After == old then new else change.After
		end
	end
end

--- Notes that something else than a command changed something while that one ran, such as another command while it waited
--- for a sound to load. It counts as what was there before it, so that undoing it doesn't undo the other as well.
local function noteMeanwhile(own: Record?, state: States.State, key: any, part: any, now: any)
	for _, record in running do
		if record == own then
			continue
		end
		for _, read in record.Keys do
			if read.State == state and read.Key == key then
				read.Before[part] = now
			end
		end
	end
end

-- Whoever undoes giving somebody a tool means the copy too that they got back after they had died.
Body.Returned:Connect(function(player, lost, copy)
	local state = assert(States.Find("Tools"))
	for _, step in steps do
		local change = find(step, state, player, lost)
		if change then
			step.Known[state][player][lost] = nil
			step.Known[state][player][copy] = change
			change.Part = copy
			change.Before = if change.Before == lost then copy else change.Before
			change.After = if change.After == lost then copy else change.After
		end
	end
end)

------------------------------------------------------------------------------------- noticing

--- Where people are. Everything about it is in Body. A change of it has the Touch as its value.
local BODY: States.State = {
	Name = "Body",
	Of = "player",
	Loose = true,
	Order = 10,
	Read = function()
		return {}
	end,
	Put = function(_, _, before)
		return Body.PutBack(before)
	end,
}

--- Whom a command does something to, and the IDs of those who may not be here: the people it is given, or whoever runs it
--- when it is given none. An argument that can be anybody, whatever their rank, is only looked at, such as whom goto leads
--- to.
local function findPeople(
	command: Registry.Command,
	executor: Player,
	values: { any }
): ({ Player }, { number })
	local people: { Player } = {}
	local userIds: { number } = {}
	local function addId(userId: any)
		if type(userId) == "number" and not table.find(userIds, userId) then
			table.insert(userIds, userId)
		end
	end
	local function add(value: any)
		local player = if typeof(value) == "Instance" and (value :: Instance):IsA("Player")
			then value :: Player
			else nil
		if player and not table.find(people, player) then
			table.insert(people, player)
			addId(player.UserId)
		end
	end
	for index, argument in command.Args do
		local value = values[index]
		if argument.Scope == "any" then
			continue
		end
		add(value)
		if type(value) == "table" then
			addId(value.UserId)
			for _, player in value do
				add(player)
			end
		end
	end
	if #userIds == 0 then
		addId(executor.UserId)
		if not StandIn.Is(executor) then
			table.insert(people, executor)
		end
	end
	return people, userIds
end

--- Begins to remember what a line does. Everything it runs belongs to the same step.
--- EventName is for scheduled events.
function Undo.Open(owner: Player, eventName: string?): Step
	lastId += 1
	return {
		Id = lastId,
		OwnerId = owner.UserId,
		IsEvent = StandIn.Is(owner),
		At = os.clock(),
		Commands = {},
		Shown = if eventName then { `the event {eventName}` } else {},
		Never = {},
		But = {},
		Changes = {},
		Known = {},
		Left = 0,
		Watches = {},
		Runners = {},
		Entries = {},
		Phase = "open",
	}
end

--- Adds a command to what a step is called.
local function nameStep(step: Step, name: string)
	local shown = Settings.Interface.Prefix .. name
	if not table.find(step.Shown, shown) then
		table.insert(step.Shown, shown)
	end
end

local function isTracked(rule: any): boolean
	return type(rule) == "table" and not rule.Never
end

--- Reads what a command is about to change. It may not yield, since nothing was checked again after it.
local function begin(
	step: Step,
	command: Registry.Command,
	executor: Player,
	values: { any },
	isPart: boolean
): Record?
	local rule: any = command.Definition.Undo
		or { Never = "It comes from this game, and doesn't say what it changes." }
	if step.Phase == "forgotten" then
		return nil
	elseif type(rule) == "string" then
		if rule == "steps" then
			nameStep(step, command.Name)
		end
		return nil
	end
	local record: Record = { Step = step, Command = command, Rule = rule, Keys = {}, IsPart = isPart }
	if not isTracked(rule) then
		return record
	end
	local people, userIds = findPeople(command, executor, values)
	for _, name in (rule.States or rule) :: { string } do
		if name == "Body" then
			local shows: { { State: States.State, Before: any } } = {}
			for _, key in record.Keys do
				if key.State.Of == "server" then
					table.insert(shows, { State = key.State, Before = key.Before[key.State.Name] })
				end
			end
			local own: { [States.State]: any } = {}
			record.Watch = Body.Watch(
				if rule.ForEveryone then nil else people,
				rule.IsReplaced == true,
				function()
					-- Its show is the one that is on after the command, and not one that comes later.
					for _, show in shows do
						local now = (show.State.Read(0) or {})[show.State.Name]
						own[show.State] = own[show.State] or now
						if now ~= nil and now ~= show.Before and now == own[show.State] then
							return true
						end
					end
					return false
				end,
				function(touch)
					note(step, command.Name, BODY, touch.Player, "Body", touch, touch)
				end
			)
			table.insert(step.Watches, record.Watch :: Body.Watch)
			continue
		end
		local state = assert(States.Find(name), `{command.Name}: there is no state "{name}"`)
		local keys: { any } = if state.Of == "player"
			then people
			elseif state.Of == "user" then userIds
			elseif state.Of == "self" then { executor.UserId }
			else { 0 }
		for _, key in keys do
			local before = state.Read(key)
			if before then
				table.insert(record.Keys, { State = state, Key = key, Before = before })
			end
		end
	end
	return record
end

--- Reads what a command is about to change, right before it runs. Nothing about undoing may ever keep a command from
--- running. IsPart is for the steps of custom commands and events.
function Undo.Begin(
	step: Step,
	command: Registry.Command,
	executor: Player,
	values: { any },
	isPart: boolean
): Record?
	local ok, record = pcall(begin, step, command, executor, values, isPart)
	if not ok then
		warn(`[Keystone] {command.Name} can't be undone: {record}`)
		return nil
	elseif record then
		table.insert(running, record)
	end
	return record
end

local undoStep: (step: Step, by: Player) -> Answer.Report

--- Compares with what it is after a command, and remembers what is different.
local function finish(record: Record, ok: boolean)
	local step, name = record.Step, record.Command.Name
	step.At = os.clock()
	if record.Watch then
		Body.Finish(record.Watch)
	end
	if step.Phase == "forgotten" then
		return
	end
	for _, key in record.Keys do
		local state = key.State
		local after = state.Read(key.Key)
		-- A key that is a player who has left has nothing any more.
		if not after or (state.Of == "player" and (key.Key :: Player).Parent ~= Players) then
			continue
		end
		local function compare(part: any, value: any, now: any)
			if not isSame(state, value, now) then
				note(step, name, state, key.Key, part, value, now)
				noteMeanwhile(record, state, key.Key, part, now)
			end
		end
		for part, value in key.Before do
			compare(part, value, after[part])
		end
		for part, value in after do
			if key.Before[part] == nil then
				compare(part, nil, value)
			end
		end
	end
	local hasChanged = table.find(step.Commands, name) ~= nil
	if ok and record.Watch and not hasChanged then
		-- What only happens later still belongs to it, such as a bolt of lightning.
		table.insert(step.Commands, name)
		hasChanged = true
	end
	if hasChanged and not record.IsPart then
		nameStep(step, name)
	end
	if not ok then
		return
	elseif record.Rule.Never then
		table.insert(step.Never, { Name = name, Reason = record.Rule.Never })
	elseif record.Rule.But and hasChanged then
		table.insert(step.But, record.Rule.But)
	end
end

--- Finds out what a command changed, right after it ran, also when it failed.
function Undo.End(record: Record?, ok: boolean)
	if not record then
		return
	end
	local index = table.find(running, record)
	if index then
		table.remove(running, index)
	end
	local worked, problem = pcall(finish, record, ok)
	if not worked then
		warn(`[Keystone] {record.Command.Name} can't be undone: {problem}`)
	end
	local step = record.Step
	if step.Phase == "undone" and #step.Changes > 0 then
		-- Undone while it still ran.
		local owner = Players:GetPlayerByUserId(step.OwnerId)
		if owner then
			task.spawn(undoStep, step, owner)
		end
	end
end

--[[
	Adds a change that a command knows better than any reading before and after, such as something that is only saved. The
	same as if the state had been read. Undo in a definition has to name the state as well.
]]
function Undo.Note(
	step: Step?,
	command: string,
	stateName: string,
	key: any,
	part: any,
	before: any,
	after: any
)
	if step then
		note(step, command, assert(States.Find(stateName)), key, part, before, after)
	end
end

--- Adds what doesn't come back, as a sentence for whoever undoes it, when that depends on what a command did.
function Undo.Remark(step: Step?, text: string)
	if step and not table.find(step.But, text) then
		table.insert(step.But, text)
	end
end

--- Whether there is or can still be something to put back.
local function hasMore(step: Step): boolean
	if #step.Changes > 0 or isRunning(step) then
		return true
	end
	for _, watch in step.Watches do
		if Body.IsWatching(watch) then
			return true
		end
	end
	return false
end

local function mayUndo(player: Player): boolean
	local command = Registry.Find(COMMAND)
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Ends a line. Returns the ID of its step if whoever ran it can undo something of it now.
function Undo.Close(step: Step, owner: Player): number?
	if step.Phase ~= "open" then
		return nil
	end
	step.Phase = "ready"
	local canUndo = hasMore(step)
	-- Players without a role have some commands too, and theirs mustn't push out what staff did.
	local mayEver = step.IsEvent or (owner.Parent == Players and mayUndo(owner))
	if (not canUndo and #step.Never == 0) or not mayEver then
		forget(step)
		return nil
	end
	table.insert(steps, step)
	trim(step)
	expire(step)
	return if canUndo and step.Phase == "ready" and not step.IsEvent then step.Id else nil
end

--- Says that something of a step is still on its way. It is called off when the step is undone.
function Undo.AddRunner(step: Step?, runner: Runner)
	if step and step.Phase ~= "forgotten" then
		table.insert(step.Runners, runner)
	end
end

------------------------------------------------------------------------------------- putting back

--- Whom something was for.
local function playerOf(change: Change): Player?
	if change.State.Of == "player" then
		return change.Key
	end
	return if change.State.Of == "user" then Players:GetPlayerByUserId(change.Key) else nil
end

--- Whoever changed the same thing after us keeps their change. If they undo it later, that shouldn't bring back what we
--- wanted to undo. The ID is that of our step.
local function passOn(id: number, change: Change)
	for _, step in steps do
		local other = if step.Id > id then find(step, change.State, change.Key, change.Part) else nil
		if other and isSame(change.State, other.Before, change.After) then
			other.Before = change.Before
			return
		end
	end
end

--- Puts one change back and adds what came of it to a report. May yield.
local function putBack(id: number, change: Change, by: Player, report: Answer.Report)
	local state = change.State
	local player = playerOf(change)
	if player and player.Parent ~= Players then
		Answer.Fail(report, "left", player)
		drop(change)
		return
	elseif player and player ~= by and not Permissions.CanManage(by, player) then
		-- A show can have reached somebody whom they may not know to be there.
		if Visibility.CanFind(by, player) then
			Answer.Fail(report, "rank", player)
		end
		drop(change)
		return
	elseif state.Of == "user" and not player then
		local isBelow, why = Permissions.CanManageUser(by, change.Key)
		if not isBelow then
			Answer.Fail(report, why or "You can't change anything about them.")
			drop(change)
			return
		end
	end
	local needed = if state.Needs then Registry.Find(state.Needs) else nil
	if state.Needs and not (needed and Permissions.Has(by, needed.Permission)) then
		Answer.Fail(report, `That needs the right to use {state.Needs}, which you don't have.`)
		drop(change)
		return
	end
	if not state.Loose then
		local values = state.Read(change.Key)
		local now = if values then values[change.Part] else nil
		if isSame(state, now, change.Before) then
			-- It is over by itself, or somebody has put it back.
			return
		elseif not isSame(state, now, change.After) then
			passOn(id, change)
			drop(change)
			Answer.Fail(
				report,
				if player
					then "changed"
					else `Somebody has changed {state.Noun or "it"} since, so that stays.`,
				player
			)
			return
		end
	end
	local ran, ok, reason, new = pcall(state.Put, change.Key, change.Part, change.Before, change.After, by)
	if not ran then
		warn(`[Keystone] Undoing {change.Command} failed: {ok}`)
		Answer.Fail(report, "Something went wrong with some of it.")
		drop(change)
	elseif ok then
		if new ~= nil then
			rename(state, change.Key, change.Part, change.Before, new)
		end
		if not state.Loose then
			noteMeanwhile(nil, state, change.Key, change.Part, if new ~= nil then new else change.Before)
		end
		Answer.Succeed(report, player, change.Key)
		if reason then
			table.insert(report.But, reason)
		end
	else
		drop(change)
		if reason then
			Answer.Fail(report, reason, player)
		end
	end
end

undoStep = function(step: Step, by: Player): Answer.Report
	step.Phase = "undone"
	local runners = step.Runners
	step.Runners = {}
	for _, watch in step.Watches do
		Body.Close(watch)
	end
	step.Watches = {}
	local report = Answer.New(step.Shown, step.Never, table.clone(step.But), step.Left, by)
	for _, runner in runners do
		if runner.IsRunning() then
			runner.Stop()
			report.WasStopped = true
		end
	end
	local changes = step.Changes
	step.Changes, step.Known = {}, {}
	-- The latest first, and all of one kind before the next: a show ends before the people it threw are put back.
	local order: { [Change]: number } = {}
	for index, change in changes do
		order[change] = index
	end
	table.sort(changes, function(first: Change, second: Change)
		local one, other = first.State.Order or 0, second.State.Order or 0
		return if one == other then order[first] > order[second] else one < other
	end)
	local index = 1
	while index <= #changes do
		local now = changes[index].State.Order or 0
		local waiting = 0
		-- At the same time, because some have to be given a new character first.
		while changes[index] and (changes[index].State.Order or 0) == now do
			local change = changes[index]
			index += 1
			waiting += 1
			task.spawn(function()
				putBack(step.Id, change, by, report)
				waiting -= 1
			end)
		end
		while waiting > 0 do
			task.wait()
		end
	end
	local flushed: { [States.State]: boolean } = {}
	for _, change in changes do
		local flush = change.State.Flush
		if flush and not flushed[change.State] then
			flushed[change.State] = true
			flush()
		end
	end
	return report
end

--- Why somebody can't undo a step, or nil. For its commands the same rights count as for using them.
local function whyNot(step: Step, by: Player): string?
	for _, name in step.Commands do
		local command = Registry.Find(name)
		if not command or not Permissions.Has(by, command.Permission) then
			return `You can't undo {name}, because you can't use it any more.`
		end
	end
	return nil
end

--- The step with an ID that somebody did, or nil and why it isn't there.
local function findOwn(owner: Player, id: number): (Step?, string?)
	for _, step in steps do
		if step.Id == id and step.OwnerId == owner.UserId and step.Phase ~= "open" then
			if step.Phase == "undone" then
				return nil, "That was undone already."
			end
			return step, nil
		end
	end
	return nil,
		`That can't be undone any more. It is kept for {KEEP // 60} minutes, and only your last {MOST_EACH} commands.`
end

--- The latest step that somebody did and that isn't undone, or nil. Events aren't among them.
local function findLatest(owner: Player): Step?
	for index = #steps, 1, -1 do
		local step = steps[index]
		if step.OwnerId == owner.UserId and step.Phase == "ready" and not step.IsEvent then
			return step
		end
	end
	return nil
end

--- What came of undoing something: what to tell whoever asked, what the log says, and whether anything was put back or
--- there was just nothing left to do.
export type Result = {
	Ok: boolean,
	IsNothing: boolean,
	Message: string,
	Commands: { string },
	--- The steps that can't be undone any more now.
	Ids: { number }?,
}

--- Undoes one step by its ID. Yields.
function Undo.Run(by: Player, id: number): Result
	local step, problem = findOwn(by, id)
	local reason = problem or whyNot(step :: Step, by)
	if reason then
		return { Ok = false, IsNothing = false, Message = reason, Commands = {} }
	end
	local result: Result = Answer.Describe({ undoStep(step :: Step, by) }) :: any
	result.Ids = { id }
	return result
end

--- Undoes the latest steps of somebody, as many as they say. The latest command may be one that can't be put back. Then
--- they are told, once, instead of losing something that they did before it. Yields.
function Undo.RunLatest(by: Player, count: number): Result
	local reports: { Answer.Report } = {}
	local ids: { number } = {}
	local problem: string? = nil
	while #reports < count do
		local step = findLatest(by)
		if not step then
			break
		end
		-- When everybody has left whom it was for, that is the answer, and nothing before it is undone instead.
		if not hasMore(step) and step.Left == 0 then
			local never = step.Never[#step.Never]
			forget(step)
			if never and #reports == 0 and count == 1 then
				local before = findLatest(by)
				local rest = if before and #before.Shown > 0
					then ` Undo again for {Answer.Name(before.Shown)} before it.`
					else ""
				return {
					Ok = false,
					IsNothing = false,
					Message = `{Answer.Never(never)}{rest}`,
					Commands = {},
				}
			end
			continue
		end
		problem = whyNot(step, by)
		if problem then
			break
		end
		table.insert(ids, step.Id)
		table.insert(reports, undoStep(step, by))
	end
	if #reports == 0 then
		return {
			Ok = false,
			IsNothing = problem == nil,
			Message = problem or `You have done nothing in the last {KEEP // 60} minutes that can be undone.`,
			Commands = {},
		}
	end
	local result: Result = Answer.Describe(reports) :: any
	result.Ids = ids
	if problem then
		result.Message ..= ` {problem}`
	end
	return result
end

------------------------------------------------------------------------------------- the log

--- Notes that an entry of the command log is about a step.
function Undo.NoteEntry(step: Step?, entryId: number)
	if step then
		step.Entries[entryId] = true
	end
end

--- For the log: the ID of the step of an entry that a reader can undo, or true when they have. Nil for all others.
function Undo.FindEntry(reader: Player, entryId: number): (number | boolean)?
	for _, step in steps do
		if step.OwnerId == reader.UserId and step.Entries[entryId] then
			if step.Phase == "undone" then
				return true
			elseif
				step.Phase == "ready"
				and hasMore(step)
				and mayUndo(reader)
				and not whyNot(step, reader)
			then
				return step.Id
			end
		end
	end
	return nil
end

--- Forgets what is kept about the saved data of somebody, because that is deleted. Undoing would bring it back.
function Undo.Forget(userId: number)
	for _, step in steps do
		for index = #step.Changes, 1, -1 do
			local change = step.Changes[index]
			local isSaved = change.State.Of == "user" or change.State.Of == "self"
			if isSaved and change.Key == userId then
				table.remove(step.Changes, index)
				step.Known[change.State][userId] = nil
				drop(change)
			end
		end
	end
end

--- How many steps and changes are kept, for tests.
function Undo.Count(): (number, number)
	local changes = 0
	for _, step in steps do
		changes += #step.Changes
	end
	return #steps, changes
end

--- Forgets those who leave. Called once at startup.
function Undo.Start()
	Body.Start()
	Players.PlayerRemoving:Connect(function(player)
		for _, step in table.clone(steps) do
			if step.OwnerId == player.UserId and not step.IsEvent then
				forget(step)
				continue
			end
			local kept: { Change } = {}
			local hadPart = false
			for _, change in step.Changes do
				if change.Key == player then
					hadPart = true
					drop(change)
				else
					table.insert(kept, change)
				end
			end
			step.Changes = kept
			for _, known in step.Known do
				known[player] = nil
			end
			step.Left += if hadPart then 1 else 0
		end
	end)
end

return Undo
