--!strict
--[[
	Every piece of code that is running in this server or on the devices of its players, and the last ones
	that ended.

	A run belongs to whoever started it. It is stopped when they leave or lose the permission, when the
	person whose device it is on leaves, and when the server shuts down. Others can see and stop it when
	their role is higher.
]]

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent.Parent
local CodeLimits = require(Keystone.Shared.CodeLimits)
local Devices = require(script.Parent.Devices)
local Execution = require(script.Parent.Package.Execution)
local Lumen = (Keystone.Server :: any).Lumen
local LumenLuau = require(Lumen.LumenLuau) :: any
local Network = require(Keystone.Server.Network)
local Permissions = require(Keystone.Server.Permissions)
local Rights = require(script.Parent.Rights)
local Settings = require(Keystone.Server.Settings)
local Signal = require(Keystone.Shared.Signal)
local Text = require(script.Parent.Package.Text)

type Limits = CodeLimits.Limits

export type Run = {
	Id: number,
	--- What it is called in errors.
	Name: string,
	--- Name of the saved script, if it is one.
	Script: string?,
	Source: string,
	Where: Rights.Where,
	Target: Player?,
	TargetName: string?,
	Starter: Player,
	--- The level of their role when they started it, for when they have left.
	Level: number,
	At: number,
	EndedAt: number?,
	State: string,
	Reason: string?,
	Steps: number,
	Limits: Limits,
	Lines: { Text.Line },
	--- Lines that aren't in Lines any more, or never were.
	Omitted: number,
	--- Nothing of it can run any more.
	Over: boolean,
	--- When its device was asked to stop it.
	StopAsked: number?,
	--- When its device last said something about it.
	Heard: number?,
	Execution: any?,
}

export type Request = {
	Source: string,
	Where: Rights.Where,
	Target: Player?,
	Limits: Limits?,
	Script: string?,
}

local Runs = {}

--- Fires with a run that was started, or whose state changed.
Runs.Changed = Signal.new() :: Signal.Signal<Run>

--- Runs at the same time, and ended ones that are remembered.
local MAX_RUNNING = 100
local MAX_ENDED = 40
--- Lines of output that are kept for each.
local MAX_LINES = 300
--- Seconds between two looks at everything that runs.
local INTERVAL = 0.25
--- Seconds a device has to confirm a stop before the code there is taken away.
local STOP_TIME = 3
--- Seconds a device has to say anything about code it was sent.
local ANSWER_TIME = 30

local lastId = 0
--- By ID. Ended ones are listed in `ended` too, oldest first.
local runs: { [number]: Run } = {}
local ended: { Run } = {}
local runningCount = 0
local isWatching = false

--- What code starts with when it can't be an expression, so "return" isn't tried in front of it.
local STATEMENT: { [string]: boolean } = {}
for _, word in string.split("local for while repeat do return break function", " ") do
	STATEMENT[word] = true
end

--- Compiles code. An expression gets a "return", so that it answers with its value.
--- Returns nil, the problem and its line when there is a mistake.
function Runs.Compile(source: string, name: string): (string?, string?, number?)
	if not STATEMENT[string.match(source, "^%s*([%w_]*)") :: string] then
		local bytecode = LumenLuau.compile(`return {source}`, `={name}`)
		if bytecode then
			return bytecode, nil, nil
		end
	end
	local bytecode, problem = LumenLuau.compile(source, `={name}`)
	if bytecode then
		return bytecode, nil, nil
	end
	local text, line = Text.ReadError(problem, name)
	return nil, Text.Clean(text), line
end

local function isLower(viewer: Player, run: Run): boolean
	if run.Starter.Parent == Players then
		return Permissions.CanManage(viewer, run.Starter)
	end
	return run.Starter.UserId == viewer.UserId or Permissions.GetRole(viewer).Level > run.Level
end

--- Whether someone may see a run and stop it: their own, and those of people below them.
function Runs.MaySee(viewer: Player, run: Run): boolean
	return run.Starter == viewer or (Permissions.Has(viewer, Rights.SEE) and isLower(viewer, run))
end

function Runs.Find(id: number): Run?
	return runs[id]
end

--- Everything someone may see, the newest first, and how many more are running.
function Runs.GetFor(viewer: Player): ({ Run }, number)
	local list: { Run } = {}
	local hidden = 0
	for _, run in runs do
		if Runs.MaySee(viewer, run) then
			table.insert(list, run)
		elseif not run.Over then
			hidden += 1
		end
	end
	table.sort(list, function(a: Run, b: Run)
		return a.Id > b.Id
	end)
	return list, hidden
end

--- Notes what is new about a run, and tells whoever started it.
local function apply(run: Run, report: Devices.Report)
	if run.Over then
		return
	end
	local hasNews = #report.Lines > 0 or run.State ~= report.State or report.Omitted > 0 or report.Over
	table.move(report.Lines, 1, #report.Lines, #run.Lines + 1, run.Lines)
	run.Omitted += report.Omitted
	local excess = #run.Lines - MAX_LINES
	if excess > 0 then
		run.Lines = table.move(run.Lines, excess + 1, #run.Lines, 1, {})
		run.Omitted += excess
	end
	run.State, run.Steps, run.Reason = report.State, report.Steps, report.Reason or run.Reason
	if report.Over then
		run.Over, run.EndedAt, run.Execution = true, os.time(), nil
		runningCount -= 1
		table.insert(ended, run)
		if #ended > MAX_ENDED then
			local oldest = table.remove(ended, 1) :: Run
			runs[oldest.Id] = nil
		end
	end
	if hasNews then
		Network.Push(run.Starter, "code", {
			Id = run.Id,
			State = run.State,
			Reason = run.Reason,
			Steps = run.Steps,
			Over = run.Over,
			Lines = report.Lines,
			Omitted = report.Omitted,
		})
		Runs.Changed:Fire(run)
	end
end

--- Ends a run on a device without its help.
local function giveUp(run: Run, state: string, reason: string, line: string?)
	apply(run, {
		State = state,
		Reason = reason,
		Steps = run.Steps,
		Lines = if line then { { Kind = "error", Text = line } :: Text.Line } else {},
		Omitted = 0,
		Over = true,
	})
end

--- Looks at a run, on the server or as far as its device lets us know.
local function look(run: Run)
	local execution = run.Execution
	if execution then
		local state = execution:Look()
		local lines, omitted = execution:Take()
		apply(run, {
			State = state,
			Reason = execution.Reason,
			Steps = execution:Steps(),
			Lines = lines,
			Omitted = omitted,
			Over = execution:IsOver(),
		})
		return
	end

	local target = run.Target :: Player
	if run.StopAsked and os.clock() - run.StopAsked > STOP_TIME then
		-- The runner is taken away with everything it runs, for example when it can't answer
		-- because the code keeps the device busy.
		Devices.Remove(target)
		for _, other in runs do
			if other.Target == target and not other.Over then
				local reason = if other == run then run.Reason :: string else `Taken away to stop #{run.Id}.`
				giveUp(other, "stopped", `{reason} Their device didn't confirm it.`)
			end
		end
	elseif not run.StopAsked and not run.Heard and os.time() - run.At > ANSWER_TIME then
		Devices.Stop(target, run.Id, "It took too long to arrive.")
		giveUp(run, "failed", "No answer", "Their device didn't answer.")
	end
end

local function watch()
	if isWatching then
		return
	end
	isWatching = true
	task.spawn(function()
		while runningCount > 0 do
			for _, run in table.clone(runs) do
				if not run.Over then
					look(run)
				end
			end
			task.wait(INTERVAL)
		end
		isWatching = false
	end)
end

--- Modules of Keystone that code may require: only the one made for other scripts.
local function requireFor(module: any): any
	if
		typeof(module) == "Instance"
		and module ~= (Keystone :: any).API
		and ((module :: any) == Keystone or (module :: any):IsDescendantOf(Keystone))
	then
		error("Code can't use Keystone's modules, except for its API", 2)
	end
	return (require :: any)(module)
end

--- Starts code. The caller must have checked what the target may be. Returns nil, why it didn't start,
--- and the line of a mistake.
function Runs.Start(starter: Player, request: Request, compiled: string?): (Run?, string?, number?)
	if starter.Parent ~= Players or not Rights.MayRun(starter, request.Where) then
		return nil, "You can't run code there.", nil
	elseif request.Target and not Permissions.CanManage(starter, request.Target) then
		return nil, "You can only run code on devices of people with a lower role.", nil
	elseif #request.Source > Settings.CodeExecution.MaxCodeLength then
		return nil, `Code can't be longer than {Settings.CodeExecution.MaxCodeLength} characters.`, nil
	elseif runningCount >= MAX_RUNNING then
		return nil, `Only {MAX_RUNNING} pieces of code can run at once. Stop some first.`, nil
	end

	local name = request.Script or "code"
	local bytecode, problem, line = compiled, nil :: string?, nil :: number?
	if not bytecode then
		bytecode, problem, line = Runs.Compile(request.Source, name)
		if not bytecode then
			return nil, problem, line
		end
	end

	lastId += 1
	local run: Run = {
		Id = lastId,
		Name = name,
		Script = request.Script,
		Source = request.Source,
		Where = request.Where,
		Target = request.Target,
		TargetName = if request.Target then request.Target.Name else nil,
		Starter = starter,
		Level = Permissions.GetRole(starter).Level,
		At = os.time(),
		State = "running",
		Steps = 0,
		Limits = CodeLimits.Clamp(request.Limits or Runs.GetDefaults(), Settings.CodeExecution.Maximum),
		Lines = {},
		Omitted = 0,
		Over = false,
	}
	runs[run.Id] = run
	runningCount += 1

	if request.Target then
		local isSent = Devices.Run(request.Target, {
			Id = run.Id,
			Bytecode = buffer.fromstring(bytecode :: string),
			Name = name,
			Limits = run.Limits,
		})
		if not isSent then
			giveUp(run, "failed", "Not sent", "Their interface hasn't loaded yet.")
		end
	else
		local execution, reason = Execution.new({
			Lumen = LumenLuau,
			Bytecode = bytecode :: string,
			Name = name,
			Limits = run.Limits,
			Globals = { player = starter, character = starter.Character, require = requireFor },
		})
		if execution then
			run.Execution = execution
			execution:Start()
			look(run)
		else
			giveUp(run, "failed", "Not loaded", reason)
		end
	end
	Runs.Changed:Fire(run)
	watch()
	return run, nil, nil
end

--- Waits until there is something to say about a run: its end, or that it is still going after some
--- seconds. Yields.
function Runs.Await(run: Run, seconds: number)
	local finish = os.clock() + seconds :: number
	while not run.Over and run.State ~= "finished" and run.State ~= "connected" and os.clock() < finish do
		task.wait()
		if run.Execution then
			look(run)
		end
	end
end

--- Stops a run. The code of a device is asked to stop, and taken away when it doesn't.
function Runs.Stop(run: Run, reason: string)
	if run.Over or run.StopAsked then
		return
	end
	if run.Execution then
		-- Within its own code, look can find that out only later.
		run.Execution:Stop(reason)
		look(run)
		return
	end
	run.Reason, run.StopAsked = reason, os.clock()
	local target = run.Target :: Player
	if target.Parent ~= Players or Devices.Stop(target, run.Id, reason) then
		giveUp(run, "stopped", reason)
	end
end

--- Changes the limits of a run from now on, within the maximum. Returns nil, or why something of it
--- couldn't change.
function Runs.SetLimits(run: Run, limits: Limits): string?
	local new = CodeLimits.Clamp(limits, Settings.CodeExecution.Maximum)
	local problem = if new.CheckEvery ~= run.Limits.CheckEvery
		then `How often it is checked is fixed once code runs. Restart #{run.Id} to change that.`
		else nil
	new.CheckEvery = run.Limits.CheckEvery
	run.Limits = new
	if run.Execution then
		run.Execution:SetLimits(new)
	else
		Devices.SetLimits(run.Target :: Player, run.Id, new)
	end
	Runs.Changed:Fire(run)
	return problem
end

local defaults: Limits = (CodeLimits.FindPreset("normal") :: CodeLimits.Preset).Limits

--- The limits of code that was started without any.
function Runs.GetDefaults(): Limits
	return CodeLimits.Clamp(defaults, Settings.CodeExecution.Maximum)
end

function Runs.SetDefaults(limits: Limits)
	defaults = limits
end

function Runs.Watch()
	Devices.OnReport = function(player: Player, id: number, report: Devices.Report)
		local run = runs[id]
		-- Only about code that was sent to them, and nothing after its end.
		if run and run.Target == player and not run.Over then
			run.Heard = os.clock()
			if run.StopAsked then
				report.Reason = run.Reason
			end
			apply(run, report)
		end
	end

	local function stopWhere(reason: string, matches: (run: Run) -> boolean)
		for _, run in table.clone(runs) do
			if not run.Over and matches(run) then
				Runs.Stop(run, reason)
			end
		end
	end
	Permissions.RoleChanged:Connect(function(player: Player)
		stopWhere("Their role can't run it any more.", function(run)
			if run.Starter ~= player and run.Target ~= player then
				return false
			end
			return not Rights.MayRun(run.Starter, run.Where)
				or (run.Target ~= nil and not Permissions.CanManage(run.Starter, run.Target))
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		stopWhere(`{player.Name} left.`, function(run)
			return run.Starter == player or run.Target == player
		end)
		-- What was on their device went with them.
		for _, run in table.clone(runs) do
			if run.Target == player and not run.Over then
				giveUp(run, "stopped", `{player.Name} left.`)
			end
		end
	end)
	game:BindToClose(function()
		stopWhere("The server shut down.", function()
			return true
		end)
	end)
end

return Runs
