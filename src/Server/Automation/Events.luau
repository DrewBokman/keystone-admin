--!strict
--[[
	Scheduled events: steps that run by themselves, such as fireworks every hour or a warning before a restart.

	They are saved for a place, and each of its servers runs them on its own. An event runs with the rights that the person
	who saved it last has at that moment, through a stand-in (see StandIn), whether they are here or not. When they may no
	longer schedule events, it pauses and says so.

	An event that fails several times in a row pauses in this server until somebody lets it go on. What was missed is never
	made up for: a server that stood still goes on with the next time that is still to come.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Keystone = Server.Parent
local Checks = require(script.Parent.Checks)
local CustomCommands = require(script.Parent.CustomCommands)
local Cut = require(Keystone.Shared.Cut)
local Dispatcher = require(Server.Dispatcher)
local Filter = require(Server.Filter)
local Names = require(Server.Names)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Sequence = require(script.Parent.Sequence)
local Shelf = require(script.Parent.Shelf)
local StandIn = require(Server.StandIn)
local Steps = require(Keystone.Shared.Automation.Steps)
local Undo = require(Server.Services.Undo)
local When = require(Keystone.Shared.Automation.When)

export type Event = {
	--- A number as text, which stays when the name changes.
	Id: string,
	Name: string,
	When: When.When,
	Steps: { string },
	--- The steps that the custom commands among them had when it was saved, by their names.
	Customs: { [string]: string },
	--- Whether whoever saved it allowed commands that ask first.
	Unasked: boolean,
	--- Paused in every server.
	IsPaused: boolean,
	--- Goes up each time somebody lets it go on.
	Turn: number,
	By: number,
	At: number,
	Revision: number,
}

--- What happened last, for people to read.
type Last = { At: number, Ok: boolean, Text: string }

--- What this server knows about an event.
type Here = {
	Event: Event,
	--- From when "every" counts.
	From: number,
	--- In Unix time. Nil when it doesn't run again in this server.
	Next: number?,
	--- Failures in a row.
	Fails: number,
	--- Why it is paused here only.
	Paused: string?,
	Last: Last?,
	--- What runs now.
	Running: Sequence.Sequence?,
	IsStarting: boolean,
}

local Events = {}

--- Permission to see and change them. By default only roles that may do everything have it.
Events.PERMISSION = "automation.events"
Events.MAX = 20
Events.MAX_NAME = 30

--- Failures in a row after which an event pauses.
local MAX_FAILS = 3
--- Seconds that an event may be late. After that the server stood still, and it waits for the next time.
local GRACE = 60
--- Characters of what happened last.
local MAX_LAST = 200

local shelf: Shelf.Shelf<Event>
local here: { [string]: Here } = {}
local startedAt = os.time()

local function read(entry: any, key: string): Event?
	local when = if type(entry.When) == "string" then When.Parse(entry.When) else nil
	local steps = CustomCommands.ReadSteps(entry.Steps)
	if not when or not steps or type(entry.Name) ~= "string" or not string.match(key, "^%d+$") then
		return nil
	end
	local customs: { [string]: string } = {}
	for name, text in if type(entry.Customs) == "table" then entry.Customs else {} do
		if type(name) == "string" and type(text) == "string" then
			customs[name] = text
		end
	end
	return {
		Id = key,
		Name = entry.Name,
		When = when,
		Steps = steps,
		Customs = customs,
		Unasked = entry.Unasked == true,
		IsPaused = entry.IsPaused == true,
		Turn = tonumber(entry.Turn) or 0,
		By = Names.ReadId(entry.By),
		At = tonumber(entry.At) or 0,
		Revision = tonumber(entry.Revision) or 1,
	}
end

local function plan(state: Here, now: number)
	state.Next = When.Next(state.Event.When, now, startedAt, state.From)
end

--- Takes over what is saved. Events that only changed otherwise keep their time.
local function apply(isFirst: boolean)
	local now = os.time()
	local fresh: { [string]: Here } = {}
	for id, event in shelf.Get() do
		local before = here[id]
		if not before or When.Format(before.Event.When) ~= When.Format(event.When) then
			local state: Here = {
				Event = event,
				-- One that was there when the server started counts from then on.
				From = if isFirst then startedAt else now,
				Fails = 0,
				IsStarting = false,
				Last = if before then before.Last else nil,
				Running = if before then before.Running else nil,
			}
			plan(state, now)
			fresh[id] = state
		else
			local isNew = before.Event.Revision ~= event.Revision or before.Event.Turn ~= event.Turn
			before.Event = event
			if isNew then
				before.Fails, before.Paused = 0, nil
				plan(before, now)
			end
			fresh[id] = before
		end
	end
	for id, state in here do
		if state.Running and (not fresh[id] or fresh[id].Event.IsPaused) then
			Sequence.Stop(state.Running, "It was paused or deleted.")
		end
	end
	here = fresh
end

local hasLoaded = false
shelf = Shelf.New({
	Name = "events",
	Read = read,
	OnChanged = function()
		apply(not hasLoaded)
		hasLoaded = true
	end,
	State = "Events",
	Noun = "that event",
}) :: any

local function note(state: Here, ok: boolean, text: string)
	state.Last = {
		At = os.time(),
		Ok = ok,
		Text = if #text > MAX_LAST then `{Cut(text, MAX_LAST)}...` else text,
	}
end

--- Pauses an event in this server and tells those who can do something about it.
local function pauseHere(state: Here, reason: string)
	state.Paused = reason
	for _, player in Players:GetPlayers() do
		if Permissions.Has(player, Events.PERMISSION) then
			Network.Toast(
				player,
				`{state.Event.Name} is paused in this server. {reason}`,
				"warning",
				"Scheduled event"
			)
		end
	end
end

local function fail(state: Here, reason: string, isFinal: boolean?)
	note(state, false, reason)
	state.Fails += 1
	if isFinal then
		pauseHere(state, reason)
	elseif state.Fails >= MAX_FAILS then
		pauseHere(state, `It failed {MAX_FAILS} times in a row: {reason}`)
	end
end

--- What the person who saved an event may do now. Returns nil and the reason when it can't run with that. The second
--- reason is final when nothing changes by itself. Yields.
local function findRole(userId: number): (Permissions.Role?, string?, boolean)
	if userId == 0 then
		return nil, "Whoever saved it was erased. Open it and save it to run it with your rights.", true
	end
	local role, _, isCertain = Permissions.ResolveUser(userId)
	if Permissions.RoleHas(role, Events.PERMISSION) then
		return role, nil, false
	elseif not isCertain then
		return nil, "The role of whoever saved it couldn't be checked just now.", false
	end
	local name = Names.Of({ userId })[userId]
	return nil, `{name} may no longer schedule events. Open it and save it to run it with your rights.`, true
end

--- The steps of the custom commands among some steps, by their names.
local function getCustoms(steps: { string }): { [string]: string }
	local customs: { [string]: string } = {}
	for _, name in Steps.GetNames(steps) do
		local own = CustomCommands.GetSteps(name)
		if own then
			customs[name] = Steps.Join(own)
		end
	end
	return customs
end

--- Looks whether somebody with fewer rights changed a custom command in an event since it was saved. They would do
--- things with the rights of whoever saved the event. Returns why it can't run, and whether that stays so. Yields.
local function findChanged(
	event: Event,
	customs: { [string]: string },
	role: Permissions.Role
): (string?, boolean)
	for name, text in customs do
		local custom = CustomCommands.Find(name)
		local by = if custom then custom.By else 0
		if text == event.Customs[name] or (by == event.By and by ~= 0) then
			continue
		end
		local other, _, isCertain = Permissions.ResolveUser(by)
		if by ~= 0 and other.Level >= role.Level and Permissions.RoleHas(other, Events.PERMISSION) then
			continue
		elseif by ~= 0 and not isCertain then
			return "The role of whoever changed one of its commands couldn't be checked just now.", false
		end
		return `{Names.Of({ by })[by]} changed {name} after this event was saved. Look at it, and save the event again if that is fine.`,
			true
	end
	return nil, false
end

--- Runs an event now. Yields until the first pause in it.
local function run(state: Here)
	local event = state.Event
	local role, reason, isFinal = findRole(event.By)
	if here[event.Id] ~= state or state.Event ~= event then
		return
	elseif not role then
		if isFinal then
			fail(state, reason :: string, true)
		else
			-- Nobody did anything wrong, so it only waits for the next time.
			note(state, false, reason :: string)
		end
		return
	end
	local standIn = StandIn.New(event.By, Names.Of({ event.By })[event.By], role)
	local customs = getCustoms(event.Steps)
	local steps = Checks.Unfold(event.Steps, CustomCommands.GetSteps)
	local changed, isLasting = findChanged(event, customs, role)
	if here[event.Id] ~= state or state.Event ~= event then
		return
	elseif changed and isLasting then
		fail(state, changed, true)
		return
	elseif changed then
		note(state, false, changed)
		return
	end
	for _, name in Steps.GetNames(steps) do
		if Dispatcher.WhyNot(standIn, name) then
			fail(state, `{standIn.Name} can't use {name} any more, or it is turned off.`, true)
			return
		end
	end
	local problem = Checks.WhyNotAlone(steps)
	local risk = Checks.FindRisk(steps)
	if problem then
		fail(state, problem, true)
		return
	elseif risk and not event.Unasked then
		fail(state, `{risk} asks first, and nobody is there to answer. Open it and allow that.`, true)
		return
	end

	local function finish(outcome: Sequence.Outcome)
		state.Running = nil
		if outcome.Ok then
			state.Fails = 0
			note(state, true, outcome.Message or `Ran {Steps.Describe(steps)}.`)
		elseif outcome.WasStopped then
			note(state, false, outcome.Message or "It was stopped.")
		else
			fail(state, outcome.Message or "It didn't work.")
		end
	end
	local step = Undo.Open(standIn, event.Name)
	local sequence, busy = Sequence.Start({
		Name = event.Name,
		Note = `Scheduled event: {event.Name}`,
		Executor = standIn,
		FromChat = false,
		Steps = steps,
		Undo = step,
		OnWake = function()
			local latest, why = findRole(event.By)
			if latest then
				StandIn.SetRole(standIn, latest)
			end
			return why
		end,
		OnEnd = finish,
	})
	Undo.Close(step, standIn)
	if not sequence then
		fail(state, busy :: string)
	elseif sequence.Outcome then
		finish(sequence.Outcome)
	else
		state.Running = sequence
		note(state, true, `Started. It takes about {Steps.GetSeconds(steps)} seconds.`)
	end
end

--- Starts an event unless it still runs. Returns false when it does.
local function begin(state: Here): boolean
	if state.IsStarting or state.Running then
		return false
	end
	state.IsStarting = true
	task.spawn(function()
		local ok, problem = pcall(run, state)
		state.IsStarting = false
		if not ok then
			warn(`[Keystone] The event {state.Event.Name} failed: {problem}`)
			fail(state, "Something went wrong while running it.")
		end
	end)
	return true
end

--- Looks which events are due.
local function look()
	local now = os.time()
	for _, state in here do
		local due = state.Next
		if state.Event.IsPaused or not due or now < due then
			continue
		end
		plan(state, now)
		if state.Paused or now - due > GRACE or #Players:GetPlayers() == 0 then
			continue
		elseif not begin(state) then
			note(state, false, "Left out once, because the last time wasn't over yet.")
		end
	end
end

local function gone(): string
	return "There is no such event any more."
end

--- Finds an event by its number or name, or returns nil and a sentence.
function Events.Find(text: string): (Event?, string?)
	local lowered = string.lower(text)
	local all = shelf.Get()
	if all[lowered] then
		return all[lowered], nil
	end
	local found: Event? = nil
	for _, event in all do
		if string.lower(event.Name) == lowered then
			if found then
				return nil, `Several events are called "{text}". Use the number of the one you mean.`
			end
			found = event
		end
	end
	if found then
		return found, nil
	elseif not shelf.IsLoaded() then
		return nil, "The events haven't loaded yet. Try again in a moment."
	end
	return nil, `There is no event called "{text}".`
end

--- Checks steps and whether they may run alone, for whoever saves an event. Returns what is wrong, or nil and the custom
--- commands that were looked at. Yields.
local function check(author: Player, steps: { string }, unasked: boolean): (string?, { [string]: string })
	local wrong, position = Checks.Steps(author, steps, true)
	if wrong then
		return if position then `Step {position}: {wrong}` else wrong, {}
	end
	local customs = getCustoms(steps)
	local all = Checks.Unfold(steps, CustomCommands.GetSteps)
	for _, name in Steps.GetNames(all) do
		if Dispatcher.WhyNot(author, name) then
			return `A custom command in it needs {name}, which you can't use.`, {}
		end
	end
	local problem = Checks.WhyNotAlone(all)
	if problem then
		return problem, {}
	end
	local risk = Checks.FindRisk(all)
	if risk and not unasked then
		return `{risk} asks first when somebody runs it. Allow it to run without asking, or take it out.`, {}
	end
	return nil, customs
end

--- Whether an event besides one of them has a name. Commands find events by it.
local function isTaken(list: Shelf.List, name: string, besides: string?): boolean
	for key, entry in list do
		if
			key ~= besides
			and type(entry) == "table"
			and string.lower(tostring(entry.Name)) == string.lower(name)
		then
			return true
		end
	end
	return false
end

--- Saves a new event, or a change of the one with this ID, if it still has the revision that the change is based on. From
--- then on it runs with the rights of the author. Yields.
function Events.Save(
	author: Player,
	id: string?,
	revision: number,
	name: string,
	whenText: string,
	unasked: boolean,
	steps: { string }
): (boolean, string?)
	name = string.match(name, "^%s*(.-)%s*$") :: string
	if name == "" then
		return false, "Give the event a name."
	elseif (utf8.len(name) or math.huge) > Events.MAX_NAME then
		return false, `A name can be at most {Events.MAX_NAME} characters long.`
	elseif string.match(name, "^%d+$") then
		return false, "A name needs at least one letter."
	end
	local when, problem = When.Parse(whenText)
	if not when then
		return false, problem
	end
	local wrong, customs = check(author, steps, unasked)
	wrong = wrong or Checks.WhyNotText(author, steps)
	if wrong then
		return false, wrong
	end
	local before = if id then shelf.Get()[id] else nil
	if not before or before.Name ~= name then
		-- Only those who may schedule events read it, and it is in the log.
		local shown, reason = Filter.ForBroadcast(author, name)
		if not shown then
			return false, reason
		elseif shown ~= name then
			return false, "Roblox's text filter doesn't allow this name. Choose another one."
		end
	end
	if author.Parent == nil or not Permissions.Has(author, Events.PERMISSION) then
		return false, "You can't change events."
	end

	return shelf.Change(function(list: Shelf.List): string?
		local entry = Shelf.Find(list, id)
		if id and not entry then
			return gone()
		elseif entry and (tonumber(entry.Revision) or 1) ~= revision then
			return `{entry.Name} was changed by someone else since you opened it. Open it again to see their version.`
		end
		if isTaken(list, name, id) then
			return `There already is an event called {name}. Choose another name.`
		end
		local key = id
		if not key then
			local count, highest = 0, 0
			for other in list do
				count += 1
				highest = math.max(highest, tonumber(other) or 0)
			end
			if count >= Events.MAX then
				return `There can be at most {Events.MAX} events. Delete one first.`
			end
			-- The number of one that was deleted stays free, so that it can come back.
			repeat
				highest += 1
			until not shelf.GetRemoved(tostring(highest))
			key = tostring(highest)
		end
		list[key :: string] = {
			Name = name,
			When = When.Format(when),
			Steps = steps,
			Customs = customs,
			Unasked = unasked,
			IsPaused = if entry then entry.IsPaused == true else false,
			Turn = if entry then tonumber(entry.Turn) or 0 else 0,
			By = author.UserId,
			At = os.time(),
			Revision = if entry then revision + 1 else os.time(),
		}
		return nil
	end)
end

--- Pauses an event in every server, or lets it go on. Doesn't change with whose rights it runs. Yields.
function Events.SetPaused(event: Event, isPaused: boolean): (boolean, string?)
	return shelf.Change(function(list: Shelf.List): string?
		local entry = Shelf.Find(list, event.Id)
		if not entry then
			return gone()
		end
		entry.IsPaused = isPaused
		if not isPaused then
			entry.Turn = (tonumber(entry.Turn) or 0) + 1
		end
		return nil
	end)
end

--- Yields.
function Events.Remove(event: Event): (boolean, string?)
	return shelf.Remove(event.Id, gone())
end

--- Brings back an event that was deleted in this server, by its number. It keeps running with the rights of whoever saved
--- it. Yields.
function Events.Restore(id: string): (boolean, string?, string?)
	local entry = shelf.GetRemoved(id)
	if not entry then
		return false, "That event wasn't deleted in this server, so it can't be brought back.", nil
	end
	local ok, problem = shelf.Change(function(list: Shelf.List): string?
		if list[id] then
			return "There already is a new event with this number."
		elseif isTaken(list, entry.Name) then
			return `There already is another event called {entry.Name}. Rename that one first.`
		end
		list[id] = entry
		return nil
	end)
	if ok then
		shelf.ForgetRemoved(id)
	end
	return ok, problem, entry.Name
end

--- Runs an event now for somebody who may use everything in it, with the rights of whoever saved it. Returns false and a
--- reason when that isn't possible. Yields.
function Events.RunNow(player: Player, event: Event): (boolean, string?)
	local state = here[event.Id]
	if not state then
		return false, gone()
	end
	for _, name in Steps.GetNames(Checks.Unfold(event.Steps, CustomCommands.GetSteps)) do
		if Dispatcher.WhyNot(player, name) then
			return false, `{event.Name} needs {name}, which you can't use here.`
		end
	end
	if not begin(state) then
		return false, `{event.Name} is running right now.`
	end
	while state.IsStarting do
		task.wait()
	end
	local last = state.Last
	if last and not last.Ok then
		return false, last.Text
	end
	return true, if last then last.Text else nil
end

--- Query "events": see Client/Stores/Automation for what is in it. Yields.
function Events.Describe(): any
	local ids: { number } = {}
	for _, state in here do
		table.insert(ids, state.Event.By)
	end
	local names = Names.Of(ids)
	local list = {}
	for id, state in here do
		local event = state.Event
		local all = Checks.Unfold(event.Steps, CustomCommands.GetSteps)
		table.insert(list, {
			Id = id,
			Name = event.Name,
			When = When.Format(event.When),
			Steps = event.Steps,
			Unasked = event.Unasked,
			IsPaused = event.IsPaused,
			PausedHere = state.Paused,
			Next = if event.IsPaused or state.Paused then nil else state.Next,
			Last = state.Last,
			IsRunning = state.Running ~= nil or state.IsStarting,
			ByName = names[event.By],
			At = event.At,
			Revision = event.Revision,
			Asks = (Checks.FindRisk(all)),
		})
	end
	table.sort(list, function(a: any, b: any)
		return string.lower(a.Name) < string.lower(b.Name)
	end)
	return list
end

Events.IsLoaded = shelf.IsLoaded
Events.Erase = shelf.Erase

--- Loads them and starts to look at the clock.
function Events.Start()
	startedAt = os.time() - math.floor(Workspace.DistributedGameTime)
	shelf.Start()
	task.spawn(function()
		while true do
			task.wait(1)
			look()
		end
	end)
end

return Events
