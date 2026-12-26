--!nonstrict
-- Runs code through Keystone and writes what comes back into the console

local Dex = script:FindFirstAncestor("main_NewDex") :: any

local Server = require(Dex.Stores.Server)

local LIMIT = 50
-- Seconds that news is kept for a run which the server hasn't answered about yet
local KEEP = 10

local OUTPUT, WARNING, ERROR, INFO =
	Enum.MessageType.MessageOutput,
	Enum.MessageType.MessageWarning,
	Enum.MessageType.MessageError,
	Enum.MessageType.MessageInfo
local TYPES = { print = OUTPUT, result = OUTPUT, warn = WARNING, error = ERROR }

--- Hears why code failed, with the line of the code when it is known.
export type OnFailed = (reason: string, line: number?) -> ()

local Executor = {}
Executor.__index = Executor

--- write is Console.Write of an extension
function Executor.new(scope, write: (context: string, message: string, messageType: Enum.MessageType) -> ())
	local self = setmetatable({
		Confirmed = false,
		_write = write,
		_history = {},
		_position = 0,
		-- Runs that were started here, by ID: the console they write to, what they were doing last, and whom to
		-- tell when they fail
		_runs = {},
		-- News about runs that nobody has claimed, oldest first
		_early = {},
	}, Executor)
	Server.listen(scope, "code", function(update)
		if self._runs[update.Id] then
			self:_show(update)
			return
		end
		local now = os.clock()
		while self._early[1] and now - self._early[1].At > KEEP do
			table.remove(self._early, 1)
		end
		table.insert(self._early, { At = now, Update = update })
	end)
	return self
end

function Executor:_show(update)
	local run = self._runs[update.Id]
	local context = run.Context
	run.State = update.State
	if update.Omitted > 0 then
		self._write(context, `... {update.Omitted} earlier lines were left out`, INFO)
	end
	for _, line in update.Lines do
		self._write(
			context,
			if line.Line then `Line {line.Line}: {line.Text}` else line.Text,
			TYPES[line.Kind] or OUTPUT
		)
		if line.Kind == "error" and run.OnFailed then
			run.OnFailed(line.Text, line.Line)
		end
	end
	if update.Over then
		self._runs[update.Id] = nil
		if update.State == "stopped" then
			self._write(context, `Stopped #{update.Id}: {update.Reason or "it doesn't say why"}`, WARNING)
		end
	end
end

function Executor:_start(context: string, onFailed: OnFailed?, action: string, ...)
	local ok, result = Server.invoke(action, ...)
	local reason = nil
	if not ok or type(result) ~= "table" then
		reason = if ok then "It was refused." else tostring(result)
		self._write(context, `Running code failed: {reason}`, ERROR)
	elseif not result.Runs then
		reason = result.Message or "It was refused."
		self._write(context, reason, ERROR)
	end
	if reason then
		if onFailed then
			onFailed(reason, nil)
		end
		return
	end
	for _, id in result.Runs do
		self._runs[id] = { Context = context, State = "running", OnFailed = onFailed }
		local early = self._early
		self._early = {}
		for _, entry in early do
			if entry.Update.Id == id then
				self:_show(entry.Update)
			else
				table.insert(self._early, entry)
			end
		end
		local run = self._runs[id]
		if run and run.State ~= "finished" then
			self._write(context, `Still running as #{id}. The command stopcode {id} stops it.`, INFO)
		end
	end
end

--- Yields. Code with a label is logged by that, and stays out of the history. onFailed hears about each mistake,
--- also of code that goes on for a while.
function Executor:Run(code: string, context: string, label: string?, onFailed: OnFailed?)
	if label then
		self._write(context, `> Running {label} on the {string.lower(context)}`, INFO)
	else
		if self._history[#self._history] ~= code then
			table.insert(self._history, code)
			if #self._history > LIMIT then
				table.remove(self._history, 1)
			end
		end
		self._position = 0
		self._write(context, `> {code}`, INFO)
	end
	self:_start(context, onFailed, if context == "Server" then "Loadstring" else "LoadstringClient", code)
end

--- Yields. Runs a saved script as it was saved, with its own limits, if it still has this revision.
function Executor:RunSaved(name: string, context: string, revision: number, onFailed: OnFailed?)
	self._write(context, `> Running "{name}" on the {string.lower(context)}`, INFO)
	self:_start(context, onFailed, "RunSavedScript", name, context, revision)
end

function Executor:StopBrowsing()
	self._position = 0
end

--- step is 1 for older, -1 for newer. Returns nil at either end.
function Executor:Browse(step: number): string?
	local position = math.clamp(self._position + step, 0, #self._history)
	if position == self._position then
		return nil
	end
	self._position = position
	return self._history[#self._history - self._position + 1] or ""
end

return Executor
