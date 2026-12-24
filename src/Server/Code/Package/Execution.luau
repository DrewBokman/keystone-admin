--!strict
--[[
	One piece of code that is running, on the server or on someone's device. The same module does both.

		local execution = Execution.new({ Lumen = LumenVM, Bytecode = ..., Name = "code", ... })
		execution:Start()
		execution:Look()        -- what it is doing now
		execution:Stop("Stopped by Ada.")

	Lumen gives the code an environment of its own, with Roblox's globals but nothing of Keystone, and
	calls back through a limiter every so many steps. That is where the limits are compared, and the only
	place where code that never pauses can be stopped. What a limiter can't do:

	  * It can't interrupt a single call of a built-in function, such as string.rep with a huge number.
	  * After a stop, functions that the code connected to an event with :Connect stay connected. They do
	    nothing any more, but raise an error each time. Those made with connect() are disconnected. On a
	    device all of them go together with the runner, see Server/Code/Devices.
	  * What the code has already changed stays changed.
]]

local RunService = game:GetService("RunService")

local Text = require(script.Parent.Text)

--- Like Shared/CodeLimits, which this doesn't use because it also runs on its own on a device.
export type Limits = {
	Busy: number,
	Steps: number,
	Rate: number,
	Timeout: number,
	Memory: number,
	CheckEvery: number,
}

export type Line = Text.Line

--- "running": it has used steps since the last look. "waiting": it hasn't, but will go on.
--- "connected": it is done, but events or something else can still call its functions.
--- The others are final.
export type State = "running" | "waiting" | "connected" | "finished" | "failed" | "stopped"

export type Options = {
	--- LumenLuau or LumenVM.
	Lumen: any,
	Bytecode: string,
	--- Called this in error messages.
	Name: string,
	Limits: Limits,
	--- Added to the environment.
	Globals: { [string]: any },
	--- Read for Busy instead of os.clock. For tests, whose own clock stands still within a frame.
	Clock: (() -> number)?,
}

export type Execution = {
	Limits: Limits,
	--- Why it was stopped.
	Reason: string?,
	Started: number,
	Start: (self: Execution) -> (),
	Look: (self: Execution) -> State,
	Steps: (self: Execution) -> number,
	--- Lines of output since the last time, and how many before them were left out.
	Take: (self: Execution) -> ({ Line }, number),
	--- Changes the limits from now on. CheckEvery stays what it was at the start.
	SetLimits: (self: Execution, limits: Limits) -> (),
	--- Ends it. Code that had finished stays "finished", without what it left connected.
	Stop: (self: Execution, reason: string) -> (),
	--- Whether nothing of it can run any more. "finished" may still turn into "connected" until then.
	IsOver: (self: Execution) -> boolean,
}

local Execution = {}

--- Seconds of steps that code may save up. See CodeLimits.RATE_WINDOW.
local RATE_WINDOW = 5

--- Goes up with every frame, to tell whether code has paused.
local frame = 0
local running = 0
local heartbeat: RBXScriptConnection? = nil

local function countFrames(change: number)
	running += change
	if running > 0 and not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(function()
			frame += 1
		end)
	elseif running == 0 and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

local methods = {}
local metatable = { __index = methods }

--- A number of steps the way it is typed, like CodeLimits.Number.
local function amount(value: number): string
	for _, unit in { { 1e9, "b" }, { 1e6, "m" }, { 1e3, "k" } } do
		local size, suffix = unit[1] :: number, unit[2] :: string
		if value >= size and value % (size / 10) == 0 then
			return `{value / size}{suffix}`
		end
	end
	return string.format("%d", value)
end

--- What check says, as patterns.
local REASONS = {
	"^It went on for more than [%d%.]+ s without a pause%.$",
	"^It used more than [%d%.]+[kmb]? steps%.$",
	"^It took longer than [%d%.]+ s%.$",
	"^Memory grew by more than [%d%.]+ MB%.$",
	"^It used more than [%d%.]+[kmb]? steps per second%.$",
}

--- Whether a text is a reason that a limit gives. The server only believes devices those.
function Execution.IsLimitReason(text: string): boolean
	for _, pattern in REASONS do
		if string.match(text, pattern) then
			return true
		end
	end
	return false
end

--- What the limiter calls. Returns why the code has to stop, or nil.
local function check(self: any, limiter: any): string?
	if self.Reason or self._ended then
		return self.Reason or "It has ended."
	end
	local limits: Limits = self.Limits
	local now, busyNow = os.clock(), self._clock()
	local steps = limiter:stepsUsed()

	if frame ~= self._frame then
		self._frame = frame
		self._busySince = busyNow
	end
	local reason: string? = nil
	if busyNow - self._busySince > limits.Busy then
		reason = `It went on for more than {limits.Busy} s without a pause.`
	elseif limits.Steps > 0 and steps > limits.Steps then
		reason = `It used more than {amount(limits.Steps)} steps.`
	elseif limits.Timeout > 0 and now - self.Started > limits.Timeout then
		reason = `It took longer than {limits.Timeout} s.`
	elseif limits.Memory > 0 and gcinfo() - self._memory > limits.Memory * 1024 then
		reason = `Memory grew by more than {limits.Memory} MB.`
	elseif limits.Rate > 0 then
		self._saved = math.min(
			limits.Rate * RATE_WINDOW,
			self._saved + (now - self._savedAt) * limits.Rate - (steps - self._savedSteps)
		)
		self._savedAt, self._savedSteps = now, steps
		if self._saved < 0 then
			reason = `It used more than {amount(limits.Rate)} steps per second.`
		end
	end
	if reason then
		self:_end(reason)
	end
	return reason
end

--- Adds a line of output.
function methods._write(self: any, kind: Text.Kind, text: string, line: number?)
	table.insert(self._lines, { Kind = kind, Text = Text.Clean(text), Line = line })
	-- Many at a time, so that a loop with a print doesn't move all lines at each one.
	if #self._lines >= Text.MAX_LINES * 2 then
		self._omitted += Text.Trim(self._lines, Text.MAX_LINES)
	end
end

--- Reports an error, unless it is only the stop itself.
function methods._report(self: any, problem: any)
	if not self.Reason and not self._ended then
		local text, line = Text.ReadError(problem, self._name)
		self:_write("error", text, line)
	end
end

--- Runs a function of the code so that its errors go to whoever ran the code.
function methods._guard(self: any, callback: any): any
	if type(callback) ~= "function" then
		return callback -- A thread, or a mistake that the real function explains
	end
	return function(...): ...any
		local results = table.pack(pcall(callback, ...))
		if not results[1] then
			self:_report(results[2])
			return nil
		end
		return table.unpack(results, 2, results.n)
	end
end

--- Stops everything of it that can be reached.
function methods._cleanUp(self: any)
	local current = coroutine.running()
	for thread in self._threads do
		if thread ~= current and coroutine.status(thread) ~= "dead" then
			pcall(task.cancel, thread)
		end
	end
	for _, connection in self._connections do
		pcall(connection.Disconnect, connection)
	end
	for _, instance in self._owned do
		pcall(instance.Destroy, instance)
	end
	self._connections, self._owned = {}, {}
	self._limiter:cancel(self.Reason or "It has ended.")
end

function methods._end(self: any, reason: string)
	if self.Reason or self._ended then
		return
	end
	self.Reason = reason
	-- The thread that runs right now can't be cancelled from within. Lumen stops it.
	task.defer(self._cleanUp, self)
	self:_leave()
end

function methods._leave(self: any)
	if not self._ended then
		self._ended = true
		if self._main then
			self._main = nil -- It never started
		else
			countFrames(-1)
		end
	end
end

--- What the environment has besides Roblox's globals.
local function makeGlobals(self: any, given: { [string]: any }): { [string]: any }
	local globals = table.clone(given)

	local function write(kind: Text.Kind)
		return function(...)
			self:_write(kind, Text.Join(...))
		end
	end
	globals.print = write("print")
	globals.warn = write("warn")

	local library = table.clone(task)
	local function track(thread: thread): thread
		self._threads[thread] = true
		return thread
	end
	-- Mistakes in calls are raised at the line of the code, not in here.
	local function needRunnable(name: string, callback: any)
		if type(callback) ~= "function" and type(callback) ~= "thread" then
			error(`{name} needs a function or a thread, not {typeof(callback)}`, 3)
		end
	end
	function library.spawn(callback: any, ...)
		needRunnable("task.spawn", callback)
		return track(task.spawn(self:_guard(callback), ...))
	end
	function library.defer(callback: any, ...)
		needRunnable("task.defer", callback)
		return track(task.defer(self:_guard(callback), ...))
	end
	function library.delay(seconds: any, callback: any, ...)
		if type(seconds) ~= "number" and seconds ~= nil then
			error(`task.delay needs a number of seconds, not {typeof(seconds)}`, 2)
		end
		needRunnable("task.delay", callback)
		return track(task.delay(seconds, self:_guard(callback), ...))
	end
	globals.task = table.freeze(library)

	--- connect(signal, callback): like signal:Connect(callback), but undone when the code is stopped.
	function globals.connect(signal: any, callback: any)
		local isSignal = typeof(signal) == "RBXScriptSignal"
			or (type(signal) == "table" and type(signal.Connect) == "function")
		if not isSignal then
			error(`connect needs an event, not {typeof(signal)}`, 2)
		elseif type(callback) ~= "function" then
			error(`connect needs a function to call, not {typeof(callback)}`, 2)
		end
		local connection = signal:Connect(self:_guard(callback))
		table.insert(self._connections, connection)
		return connection
	end
	--- own(instance): returns the instance, which is destroyed when the code is stopped.
	function globals.own(instance: any)
		if typeof(instance) ~= "Instance" then
			error(`own needs an instance, not {typeof(instance)}`, 2)
		end
		table.insert(self._owned, instance)
		return instance
	end
	return globals
end

function methods.Steps(self: any): number
	return self._limiter:stepsUsed()
end

function methods.Take(self: any): ({ Line }, number)
	self._omitted += Text.Trim(self._lines, Text.MAX_LINES)
	local lines, omitted = self._lines, self._omitted
	self._lines, self._omitted = {}, 0
	return lines, omitted
end

function methods.SetLimits(self: any, limits: Limits)
	local new = table.clone(limits)
	new.CheckEvery = self.Limits.CheckEvery
	if new.Rate > 0 and new.Rate ~= self.Limits.Rate then
		self._saved, self._savedAt, self._savedSteps = new.Rate * RATE_WINDOW, os.clock(), self:Steps()
	end
	self.Limits = new
end

function methods.Stop(self: any, reason: string)
	if self.Reason or self._ended then
		return
	end
	if self:_look() ~= "finished" then
		self.Reason = reason
	end
	self._limiter:cancel(reason)
	self:_cleanUp()
	self:_leave()
end

function methods.Look(self: any): State
	-- A thread that waits uses no steps, so its limits have to be looked at from outside too.
	local limits: Limits = self.Limits
	if not self._ended and limits.Timeout > 0 and os.clock() - self.Started > limits.Timeout then
		self:Stop(`It took longer than {limits.Timeout} s.`)
	end
	return self:_look()
end

--- Whether something still uses the environment of code that is done. That can only be told after a
--- garbage collection, so two objects that nothing uses are watched as well. When both of them are gone,
--- one after the other, all of one collection has happened since, and what is left is in use.
function methods._isHeld(self: any): boolean
	if self._collected < 2 and self._canary[1] == nil then
		self._collected += 1
		self._canary = setmetatable({ {} }, { __mode = "v" })
	end
	return self._collected >= 2
end

function methods._look(self: any): State
	if self.Reason then
		return "stopped"
	elseif self._ended then
		return if self._failed then "failed" else "finished"
	end

	local steps = self:Steps()
	local isActive = steps ~= self._seen
	self._seen = steps
	local isAlive = not self._done
	for thread in self._threads do
		if coroutine.status(thread) == "dead" then
			self._threads[thread] = nil
		else
			isAlive = true
		end
	end
	if isAlive then
		return if isActive then "running" else "waiting"
	end
	for index = #self._connections, 1, -1 do
		if not self._connections[index].Connected then
			table.remove(self._connections, index)
		end
	end
	if #self._connections > 0 then
		return "connected"
	end

	-- Something that called :Connect itself, or gave a function away, keeps the environment in use.
	if self._held[1] == nil then
		self:_leave()
		return "finished"
	elseif steps > self._doneSteps or self:_isHeld() then
		return "connected"
	end
	return "finished"
end

function methods.IsOver(self: any): boolean
	return self._ended
end

--- Runs the code until it ends or pauses for the first time.
function methods.Start(self: any)
	local main = self._main
	self._main = nil
	if self.Reason or not main then
		return
	end
	countFrames(1)
	self._frame, self._busySince = frame, self._clock()
	self.Started, self._savedAt = os.clock(), os.clock()
	local function run()
		local results = table.pack(pcall(main))
		main = nil
		if self.Reason or self._ended then
			return
		end
		if results[1] then
			for index = 2, results.n do
				local result = results[index]
				self:_write("result", Text.Describe(result))
				if typeof(result) == "RBXScriptConnection" then
					table.insert(self._connections, result)
				end
			end
			-- After describing them, since a __tostring of the code uses steps too.
			self._done, self._doneSteps = true, self:Steps()
			self._canary = setmetatable({ {} }, { __mode = "v" })
			return
		end
		self._done = true
		self:_report(results[2])
		-- What a failed start left behind would only be confusing.
		self._failed = true
		self:_cleanUp()
		self:_leave()
	end
	self._threads[task.spawn(run)] = true
end

--- Prepares code, for Start. Returns nil and the reason when Lumen can't load it.
function Execution.new(options: Options): (Execution?, string?)
	local clock = options.Clock or os.clock
	local self: any = setmetatable({
		Limits = table.clone(options.Limits),
		Reason = nil,
		Started = os.clock(),
		_name = options.Name,
		_lines = {},
		_omitted = 0,
		_threads = setmetatable({}, { __mode = "k" }),
		_connections = {},
		_owned = {},
		_frame = frame,
		_busySince = clock(),
		_clock = clock,
		_memory = gcinfo(),
		_saved = options.Limits.Rate * RATE_WINDOW,
		_savedAt = os.clock(),
		_savedSteps = 0,
		_seen = 0,
		_done = false,
		_doneSteps = 0,
		_collected = 0,
		_failed = false,
		_ended = false,
	}, metatable)
	self._limiter = options.Lumen.newLimiter({
		checkEvery = options.Limits.CheckEvery,
		onCheck = function(limiter)
			return check(self, limiter)
		end,
	})
	local main, problem =
		options.Lumen.load(options.Bytecode, nil, `={options.Name}`, { limiter = self._limiter })
	if not main then
		return nil, problem
	end
	local environment = options.Lumen.getfenv(main)
	for name, value in makeGlobals(self, options.Globals) do
		environment[name] = value
	end
	-- Weak, to see when nothing uses the environment any more.
	self._held = setmetatable({ environment }, { __mode = "v" })
	environment = nil
	self._main = main
	return self, nil
end

-- Code on a device can get hold of this module.
return table.freeze(Execution)
