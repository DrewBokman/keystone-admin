--!nocheck
--[[
	Virtual time, threads and deferred work for one world.

	Nothing here ever waits for real: World.step moves the clock and resumes whatever is due, so a test
	that covers an hour of game time finishes immediately and always in the same order.
]]
local Context = require("./Context")

local Scheduler = {}
Scheduler.__index = Scheduler

-- The engine stops chains of events and defers that keep triggering each other at this depth.
local MAX_DEPTH = 80

-- Errors of finished threads. coroutine.resume only gives a string for them.
local failures = setmetatable({}, { __mode = "k" })
Scheduler.failures = failures

-- How many scheduled threads are on the stack. Zero means plain spec code, which cannot yield.
local active = 0

function Scheduler.new(world)
	return setmetatable({
		world = world,
		now = 0,
		frame = 0,
		timers = {},
		deferred = {},
		polls = {},
		-- thread -> the timer or poll that will resume it
		waiting = setmetatable({}, { __mode = "k" }),
		sides = setmetatable({}, { __mode = "k" }),
		-- thread -> the script that started it
		owners = setmetatable({}, { __mode = "k" }),
		sequence = 0,
	}, Scheduler)
end

--- Creates a thread that remembers the value and traceback of an error that ends it.
function Scheduler.createThread(callback)
	local thread
	thread = coroutine.create(function(...)
		local results = table.pack(xpcall(callback, function(problem)
			failures[thread] = { value = problem, traceback = Context.traceback() }
			return problem
		end, ...))
		if not results[1] then
			error(tostring(results[2]), 0)
		end
		return table.unpack(results, 2, results.n)
	end)
	return thread
end

--- Whether a script has ended on a side, which ends its threads and handlers as well.
function Scheduler.hasEnded(script, side)
	return script ~= nil and script.ended ~= nil and script.ended[side] == true
end

--- Resumes a thread as the given side and reports its error, if any.
function Scheduler:resume(thread, side, depth, ...)
	if side and side.dead then
		return
	end
	local owner = self.owners[thread]
	if Scheduler.hasEnded(owner, side) then
		self.waiting[thread] = nil
		return
	end
	self.waiting[thread] = nil
	self.sides[thread] = side
	local previousSide, previousDepth, previousScript = Context.side, Context.depth, Context.script
	Context.side, Context.depth, Context.script = side, depth or 0, owner
	active += 1
	local ok, problem = coroutine.resume(thread, ...)
	active -= 1
	Context.side, Context.depth, Context.script = previousSide, previousDepth, previousScript
	if not ok then
		local failure = failures[thread]
		self.world:report(
			"error",
			tostring(if failure then failure.value else problem),
			if failure then failure.traceback else Context.traceback(thread),
			side
		)
	end
end

local function toThread(callback)
	if type(callback) == "function" then
		return Scheduler.createThread(callback)
	elseif type(callback) == "thread" then
		return callback
	end
	return Context.throw(`invalid argument #1 (function or thread expected, got {type(callback)})`)
end

--- Notes that a thread belongs to the script that is running, unless it has one already.
local function own(self, thread)
	self.owners[thread] = self.owners[thread] or Context.script
end

--- Resumes now, returns when the thread first yields.
function Scheduler:spawn(side, callback, ...)
	local thread = toThread(callback)
	if coroutine.status(thread) == "dead" then
		Context.throw("cannot spawn non-suspended coroutine with arguments")
	end
	self:cancelWait(thread)
	own(self, thread)
	self:resume(thread, side, Context.depth, ...)
	return thread
end

--- Calls a function that the engine does not let yield, such as the transform of UpdateAsync.
function Scheduler:callback(callback, ...)
	local thread = Scheduler.createThread(callback)
	local results = table.pack(coroutine.resume(thread, ...))
	if not results[1] then
		error(failures[thread].value, 0)
	elseif coroutine.status(thread) ~= "dead" then
		self:cancel(thread)
		Context.throw("Callbacks cannot yield")
	end
	return table.unpack(results, 2, results.n)
end

--- Queues work for the next resumption point.
function Scheduler:defer(side, callback, depth, what, ...)
	depth = depth or Context.depth + 1
	if depth > MAX_DEPTH then
		self.world:report(
			"error",
			`Maximum event re-entrancy depth ({MAX_DEPTH}) exceeded for {what or "task.defer"}`,
			Context.traceback(),
			side
		)
		return nil
	end
	local entry = { thread = toThread(callback), side = side, depth = depth, args = table.pack(...) }
	own(self, entry.thread)
	table.insert(self.deferred, entry)
	self.waiting[entry.thread] = entry
	return entry.thread
end

--- Queues an event handler. It is skipped when live() no longer holds by the time it would run. Returns the entry, whose
--- script is the one that the handler belongs to.
function Scheduler:enqueue(side, handler, live, what, ...)
	local depth = Context.depth + 1
	if depth > MAX_DEPTH then
		self.world:report(
			"error",
			`Maximum event re-entrancy depth ({MAX_DEPTH}) exceeded for {what}`,
			Context.traceback(),
			side
		)
		return nil
	end
	local entry = { handler = handler, live = live, side = side, depth = depth, args = table.pack(...) }
	table.insert(self.deferred, entry)
	return entry
end

local function earlier(a, b)
	if a.time == b.time then
		return a.sequence < b.sequence
	end
	return a.time < b.time
end

--- Resumes a thread or function once the given time has passed, on a later frame.
function Scheduler:delay(side, seconds, callback, ...)
	self.sequence += 1
	local entry = {
		time = self.now + math.max(seconds, 0),
		frame = self.frame,
		sequence = self.sequence,
		thread = toThread(callback),
		side = side,
		args = table.pack(...),
		started = self.now,
	}
	local timers = self.timers
	local low, high = 1, #timers + 1
	while low < high do
		local middle = (low + high) // 2
		if earlier(entry, timers[middle]) then
			high = middle
		else
			low = middle + 1
		end
	end
	table.insert(timers, low, entry)
	own(self, entry.thread)
	self.waiting[entry.thread] = entry
	return entry.thread
end

local function yieldable(what)
	if active == 0 or not coroutine.isyieldable() then
		error(`Harness: {what} yields, so call it inside world:await(function() ... end)`, 0)
	end
end

--- task.wait
function Scheduler:wait(seconds)
	yieldable("task.wait")
	local started = self.now
	self:delay(Context.side, seconds or 0, coroutine.running())
	coroutine.yield()
	return math.max(self.now - started, seconds or 0)
end

--- Yields until the predicate returns something, or the timeout passes (then returns nothing).
--- The predicate is evaluated whenever the engine resumes threads.
function Scheduler:waitUntil(what, predicate, timeout)
	local results = table.pack(predicate())
	if results[1] ~= nil and results[1] ~= false then
		return table.unpack(results, 1, results.n)
	end
	yieldable(what)
	local thread = coroutine.running()
	local entry = {
		predicate = predicate,
		thread = thread,
		side = Context.side,
		deadline = if timeout then self.now + timeout else math.huge,
	}
	table.insert(self.polls, entry)
	self.waiting[thread] = entry
	return coroutine.yield()
end

function Scheduler:cancelWait(thread)
	local entry = self.waiting[thread]
	if entry then
		entry.cancelled = true
		self.waiting[thread] = nil
	end
end

--- task.cancel
function Scheduler:cancel(thread)
	if type(thread) ~= "thread" then
		Context.throw(`invalid argument #1 to 'cancel' (thread expected, got {type(thread)})`)
	end
	self:cancelWait(thread)
	local status = coroutine.status(thread)
	if status == "suspended" then
		coroutine.close(thread)
	elseif status ~= "dead" then
		Context.throw("cannot cancel thread")
	end
end

--- A resumption point: runs deferred events and threads until none are left.
function Scheduler:flush()
	if self.flushing then
		return
	end
	self.flushing = true
	repeat
		local queue = self.deferred
		self.deferred = {}
		for _, entry in queue do
			if entry.cancelled or entry.live and not entry.live() then
				continue
			end
			local thread = entry.thread or Scheduler.createThread(entry.handler)
			self.owners[thread] = self.owners[thread] or entry.script
			if coroutine.status(thread) == "suspended" then
				self:resume(thread, entry.side, entry.depth, table.unpack(entry.args, 1, entry.args.n))
			end
		end
		self:poll()
	until #self.deferred == 0
	self.flushing = false
end

function Scheduler:poll()
	local polls = self.polls
	if #polls == 0 then
		return
	end
	self.polls = {}
	for _, entry in polls do
		if entry.cancelled or entry.side and entry.side.dead then
			continue
		end
		local previous = Context.side
		Context.side = entry.side
		local results = table.pack(entry.predicate())
		Context.side = previous
		if results[1] ~= nil and results[1] ~= false then
			self:resume(entry.thread, entry.side, 0, table.unpack(results, 1, results.n))
		elseif self.now >= entry.deadline then
			self:resume(entry.thread, entry.side, 0)
		else
			table.insert(self.polls, entry)
		end
	end
end

--- Resumes every timer that is due. Timers set while this runs wait for the next frame.
function Scheduler:runTimers()
	local due, index = {}, 1
	local timers = self.timers
	while timers[index] and timers[index].time <= self.now + 1e-9 do
		local side = timers[index].side
		if timers[index].frame < self.frame and not (side and side.held) then
			table.insert(due, table.remove(timers, index))
		else
			index += 1
		end
	end
	-- Many frames added up may miss the time by a rounding error, but "now" is never before it for scripts.
	if #due > 0 then
		self.now = math.max(self.now, due[#due].time)
	end
	for _, entry in due do
		if not entry.cancelled and coroutine.status(entry.thread) == "suspended" then
			self:resume(entry.thread, entry.side, 0, table.unpack(entry.args, 1, entry.args.n))
		end
	end
end

return Scheduler
