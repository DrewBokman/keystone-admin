--!strict
--[[
	Runs steps one after another, with the pauses between them.

	Every step goes through the Dispatcher for whoever it runs for, which checks and logs it like a command they typed.
	The first step that fails ends the rest, as && does. One that has nothing to do doesn't, so clearing up goes on when
	there is no rain to end. A sequence also ends when the person leaves.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Dispatcher = require(Server.Dispatcher)
local StandIn = require(Server.StandIn)
local Steps = require(Server.Parent.Shared.Automation.Steps)
local Undo = require(Server.Services.Undo)

--- Sequences that can wait at the same time: for one person, and in the whole server.
local MAX_EACH, MAX_ALL = 5, 30

export type Request = {
	--- What it is called for people, such as the name of a custom command.
	Name: string,
	--- What the log says about each step.
	Note: string,
	--- Whom it runs for: a player or a stand-in.
	Executor: Player,
	FromChat: boolean,
	Steps: { string },
	--- What all of them are undone with, see Services/Undo.
	Undo: Undo.Step,
	--- Makes a step ready to run, right before it does. Returns nil and a reason when that isn't possible any more.
	Prepare: ((step: string) -> (string?, string?))?,
	--- Called after a pause, before the next step. Returns a reason to stop. May yield.
	OnWake: (() -> string?)?,
	--- Called when a sequence that had to wait has ended.
	OnEnd: ((outcome: Outcome) -> ())?,
}

export type Outcome = {
	Ok: boolean,
	--- What the only step answered, or why it ended early. Nil when there is nothing to say.
	Message: string?,
	--- Whether somebody stopped it, or whoever ran it left.
	WasStopped: boolean?,
}

export type Sequence = {
	Request: Request,
	--- Nil while it runs.
	Outcome: Outcome?,
	--- When it is over at the earliest, in seconds of os.clock.
	EndsAt: number,
	Index: number,
	--- Steps that ran, and those among them that had nothing to do.
	Done: number,
	Idle: number,
	LastMessage: string?,
	--- Whether whoever started it has stopped waiting for the end.
	HasWaited: boolean,
	--- A pause is just over.
	IsWaking: boolean,
	Thread: thread?,
}

local Sequence = {}

--- Those that wait or run now.
local active: { Sequence } = {}

local function finish(sequence: Sequence, outcome: Outcome)
	if sequence.Outcome then
		return
	end
	sequence.Outcome = outcome
	local index = table.find(active, sequence)
	if index then
		table.remove(active, index)
	end
	local thread = sequence.Thread
	sequence.Thread = nil
	if thread and thread ~= coroutine.running() then
		task.cancel(thread)
	end
	local onEnd = sequence.Request.OnEnd
	if sequence.HasWaited and onEnd then
		onEnd(outcome)
	end
end

--- What a failed step means for people who only know the whole.
local function describeFailure(sequence: Sequence, step: string, reason: string): string
	local left = 0
	local steps = sequence.Request.Steps
	for index = sequence.Index + 1, #steps do
		left += if Steps.GetWait(steps[index]) then 0 else 1
	end
	local rest = if left == 0
		then ""
		elseif left == 1 then " The step after it didn't run."
		else ` The {left} steps after it didn't run.`
	return `{Steps.GetName(step)}: {reason}{rest}`
end

local advance: (sequence: Sequence) -> ()

--- Runs until the next pause or the end.
local function proceed(sequence: Sequence)
	local request = sequence.Request
	if sequence.IsWaking then
		sequence.IsWaking = false
		local reason = if request.OnWake then request.OnWake() else nil
		if reason then
			finish(sequence, { Ok = false, Message = reason })
		end
	end
	while not sequence.Outcome do
		sequence.Index += 1
		local step = request.Steps[sequence.Index]
		if not step then
			local message = if sequence.Done == 1
				then sequence.LastMessage
				elseif sequence.Idle == sequence.Done then "There was nothing to do."
				else nil
			finish(sequence, { Ok = true, Message = message })
			break
		end
		local wait = Steps.GetWait(step)
		if wait then
			sequence.HasWaited = true
			sequence.Thread = task.delay(wait, function()
				sequence.Thread = nil
				sequence.IsWaking = true
				advance(sequence)
			end)
			return
		end
		local line: string?, problem: string? = step, nil
		if request.Prepare then
			line, problem = request.Prepare(step)
		end
		if not line then
			finish(
				sequence,
				{ Ok = false, Message = describeFailure(sequence, step, problem or "It can't run.") }
			)
			break
		end
		local result, isNothing =
			Dispatcher.RunStep(request.Executor, line, request.FromChat, request.Note, request.Undo)
		if not result.Ok and not isNothing then
			finish(sequence, {
				Ok = false,
				Message = describeFailure(sequence, step, result.Message or "It didn't work."),
			})
			break
		end
		sequence.Done += 1
		sequence.Idle += if isNothing then 1 else 0
		sequence.LastMessage = result.Message
	end
end

--- The same, and ends the sequence when that raises an error. Otherwise it would count as running forever.
advance = function(sequence)
	local ok, problem = pcall(proceed, sequence)
	if not ok then
		warn(`[Keystone] {sequence.Request.Name} failed: {problem}`)
		finish(sequence, { Ok = false, Message = "Something went wrong while running it." })
	end
end

--- A sequence with this name that somebody still has, or nil.
function Sequence.Find(executor: Player, name: string): Sequence?
	for _, sequence in active do
		if sequence.Request.Executor == executor and sequence.Request.Name == name then
			return sequence
		end
	end
	return nil
end

--- Every sequence of a player that hasn't ended. Those of events belong to nobody.
function Sequence.GetFor(executor: Player): { Sequence }
	local found: { Sequence } = {}
	for _, sequence in active do
		if sequence.Request.Executor == executor then
			table.insert(found, sequence)
		end
	end
	return found
end

--- Runs steps up to the first pause, and the others later. Returns the sequence, whose Outcome is there when it is over
--- already, or nil and why it can't start. Yields.
function Sequence.Start(request: Request): (Sequence?, string?)
	local seconds = Steps.GetSeconds(request.Steps)
	if seconds > 0 and (#active >= MAX_ALL or #Sequence.GetFor(request.Executor) >= MAX_EACH) then
		return nil, "Too many of these are running already. Wait until one is over, or use stopcustom."
	end
	local sequence: Sequence = {
		Request = request,
		EndsAt = os.clock() + seconds,
		Index = 0,
		Done = 0,
		Idle = 0,
		HasWaited = false,
		IsWaking = false,
	}
	table.insert(active, sequence)
	if seconds > 0 then
		Undo.AddRunner(request.Undo, {
			IsRunning = function()
				return sequence.Outcome == nil
			end,
			Stop = function()
				Sequence.Stop(sequence, "It was undone.")
			end,
		})
	end
	advance(sequence)
	return sequence, nil
end

--- Ends a sequence before its next step, unless it is over. What its steps did stays.
function Sequence.Stop(sequence: Sequence, reason: string)
	finish(sequence, { Ok = false, Message = reason, WasStopped = true })
end

Players.PlayerRemoving:Connect(function(player)
	for _, sequence in Sequence.GetFor(player) do
		finish(sequence, { Ok = false, WasStopped = true })
	end
end)

--- Whether whoever a sequence runs for can still be told something.
function Sequence.CanTell(request: Request): boolean
	return not StandIn.Is(request.Executor) and request.Executor.Parent == Players
end

return Sequence
