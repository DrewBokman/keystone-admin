--!strict
--[[
	Every piece of code that is running in this server or on the devices of its players, and the last ones
	that ended.

	A run belongs to whoever started it. It is stopped when they leave or lose the permission, when the
	person whose device it is on leaves, when running code is turned off, and when the server shuts down. Others can see and stop it when
	their role is higher.

	Code on a device can send requests as the player there, like any script of a client. So while someone
	else's code runs on their device, they can't use a right about code that its starter doesn't have, and
	the command log notes that such code was there. Nobody can run code on the device of someone who may change
	the settings of the experience, since that could change them.
]]

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent.Parent.Parent.Parent
local Budget = require("./Budget")
local Code = require("../Code")
local CodeLimits = require("@Shared/CodeLimits")
local Creators = require("@Server/Creators")
local Devices = require("./Devices")
local Execution = require("@Features/Code/Server/Code/Package/Execution")
local Log = require("@Server/Log")
local LumenLuau = require("@Server/Lumen/LumenLuau") :: any
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Rights = require("./Rights")
local Settings = require("@Server/Settings")
local Text = require("@Features/Code/Server/Code/Package/Text")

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
	--- When its device first said that it had finished.
	Finished: number?,
	Execution: Execution.Execution?,
	--- What its starter hasn't been told yet, and when they were told something last.
	News: { Lines: { Text.Line }, Omitted: number }?,
	Told: number,
}

export type Request = {
	Source: string,
	Where: Rights.Where,
	--- On whose devices, for "client".
	Targets: { Player }?,
	Limits: Limits?,
	Script: string?,
	--- The command's entry in the log.
	Entry: Log.Entry?,
	--- Called once it is certain that the code can start.
	Before: (() -> ())?,
}

local Runs = {}

--- Measures time without a pause on the server instead of os.clock. For tests, see Execution.
Runs.Clock = nil :: (() -> number)?

--- Runs at the same time, of everyone and of one person. Ones that have finished don't count.
local MAX_RUNNING = 200
local MAX_PER_PERSON = 100
--- Ended ones that are remembered, and finished ones that are watched for something they left connected.
local MAX_ENDED = 40
local MAX_FINISHED = 100
--- Seconds between two looks at everything that runs.
local INTERVAL = 0.25
--- Seconds a device has to confirm a stop before the code there is taken away.
local STOP_TIME = 3
--- Seconds a device has to say anything about code it was sent.
local ANSWER_TIME = 30
--- Seconds after which code on a device that has finished, but isn't over, must have left something running.
local FINISHED_TIME = 60
--- Characters that one person can have compiled at once and per second. The server stands still while it
--- compiles, for some tenths of a second with the longest code.
local COMPILE_RATE = 10000

local lastId = 0
--- By ID. Ended ones are listed in `ended` too, oldest first.
local runs: { [number]: Run } = {}
local ended: { Run } = {}
--- What each person may have compiled.
local budgets: { [Player]: Budget.Budget } = {}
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

--- Whether it does something, or could. Code that has finished is only watched for something it left.
function Runs.GoesOn(run: Run): boolean
	return not run.Over and run.State ~= "finished"
end

--- Runs that go on, and how many of them someone started.
local function countRunning(starter: Player): (number, number)
	local all, own = 0, 0
	for _, run in runs do
		if Runs.GoesOn(run) then
			all += 1
			own += if run.Starter == starter then 1 else 0
		end
	end
	return all, own
end

--- Tells whoever started a run what is new about it, but not more often than every INTERVAL.
local function tell(run: Run)
	local news = run.News
	if not news or not (run.Over or os.clock() - run.Told >= INTERVAL) then
		return
	end
	run.News, run.Told = nil, os.clock()
	Network.Push(run.Starter, "code", {
		Id = run.Id,
		Target = if run.Target ~= run.Starter then run.TargetName else nil,
		State = run.State,
		Reason = run.Reason,
		Steps = run.Steps,
		Over = run.Over,
		Lines = news.Lines,
		Omitted = news.Omitted,
	})
end

--- Notes what is new about a run.
local function apply(run: Run, report: Devices.Report)
	if run.Over then
		return
	end
	if #report.Lines > 0 or run.State ~= report.State or report.Omitted > 0 or report.Over then
		local news = run.News or { Lines = {}, Omitted = 0 }
		run.News = news
		table.move(report.Lines, 1, #report.Lines, #news.Lines + 1, news.Lines)
		news.Omitted += report.Omitted + Text.Trim(news.Lines, Text.MAX_LINES)
	end
	table.move(report.Lines, 1, #report.Lines, #run.Lines + 1, run.Lines)
	run.Omitted += report.Omitted + Text.Trim(run.Lines, Text.MAX_LINES)
	run.State, run.Steps, run.Reason = report.State, report.Steps, report.Reason or run.Reason
	if report.Over then
		run.Over, run.EndedAt, run.Execution = true, os.time(), nil
		if run.Target then
			Devices.Remove(run.Id)
		end
		table.insert(ended, run)
		if #ended > MAX_ENDED then
			local oldest = table.remove(ended, 1) :: Run
			runs[oldest.Id] = nil
		end
	end
	tell(run)
end

--- Ends a run on a device without its help, with everything it runs there.
local function giveUp(run: Run, state: string, reason: string?, line: string?)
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

	if run.StopAsked and os.clock() - run.StopAsked > STOP_TIME then
		-- For example when it can't answer because the code keeps the device busy.
		giveUp(run, "stopped", `{run.Reason} Their device didn't confirm it.`)
	elseif not run.StopAsked and not run.Heard and os.time() - run.At > ANSWER_TIME then
		giveUp(run, "failed", "No answer", "Their device didn't answer.")
	else
		tell(run)
	end
end

--- Ends what has finished. It keeps its state, but nothing that it left connected goes on.
local function close(run: Run)
	if run.Execution then
		run.Execution:Stop("It has finished.")
		look(run)
	else
		giveUp(run, "finished", nil)
	end
end

local function watch()
	if isWatching then
		return
	end
	isWatching = true
	task.spawn(function()
		while true do
			local count = 0
			local finished: { Run } = {}
			for _, run in table.clone(runs) do
				if not run.Over then
					look(run)
				end
				if not run.Over then
					count += 1
					if run.State == "finished" then
						table.insert(finished, run)
					end
				end
			end
			if count == 0 then
				break
			end
			if #finished > MAX_FINISHED then
				table.sort(finished, function(a: Run, b: Run)
					return a.Id < b.Id
				end)
				for index = 1, #finished - MAX_FINISHED do
					close(finished[index])
				end
			end
			task.wait(INTERVAL)
		end
		isWatching = false
	end)
end

--- Modules of Keystone that code may require: only the one made for other scripts. A path would be read from this module
--- and not from the code, so "@Server/Permissions" would lead right to them.
local function requireFor(module: any): any
	if type(module) == "string" then
		error("Code can't require a path. Give it the ModuleScript", 2)
	elseif
		typeof(module) == "Instance"
		and module ~= (Keystone :: any).API
		and ((module :: any) == Keystone or (module :: any):IsDescendantOf(Keystone))
	then
		error("Code can't use Keystone's modules, except for its API", 2)
	end
	return (require :: any)(module)
end

--- Why someone can't use a right about code now, or nil: someone who doesn't have it runs code on their
--- device, and that could be what is asking.
function Runs.FindMisuse(player: Player, permission: string): string?
	for _, run in runs do
		if
			not run.Over
			and run.Target == player
			and run.Starter ~= player
			and not Permissions.Has(run.Starter, permission)
		then
			return `Code of {run.Starter.Name}, who may not do this, runs on your device. `
				.. "Wait until it has ended, or rejoin."
		end
	end
	return nil
end

--- "On the devices of Bob as #5, Cleo as #6", for the log.
local function describePlaces(first: number, targets: { Player }?): string
	if not targets then
		return `On the server as #{first}`
	end
	local parts = {}
	for index, target in targets do
		table.insert(parts, `{target.Name} as #{first + index - 1}`)
	end
	return `On the {if #parts == 1 then "device" else "devices"} of {table.concat(parts, ", ")}`
end

--- Whether code of someone may run on a device, as far as the settings of the experience are concerned.
local function mayRunOn(starter: Player, target: Player): boolean
	return starter == target or Creators.Get(target) == "no"
end

--- Starts code in one place or on several devices: on all of them, or nowhere. Returns nil, why it didn't
--- start, and the line of a mistake. Writes down what runs where before any of it does.
function Runs.Start(starter: Player, request: Request): ({ Run }?, string?, number?)
	local source, targets = request.Source, request.Targets
	local wanted = if targets then #targets else 1
	if starter.Parent ~= Players or not Rights.MayRun(starter, request.Where) then
		return nil, "You can't run code there.", nil
	elseif #source > Settings.CodeExecution.MaxCodeLength then
		return nil, `Code can't be longer than {Settings.CodeExecution.MaxCodeLength} characters.`, nil
	end
	for _, target in targets or {} do
		if not Permissions.CanManage(starter, target) then
			return nil, "You can only run code on devices of people with a lower role.", nil
		elseif not mayRunOn(starter, target) then
			return nil,
				`{target.Name}'s device can change the settings of this experience, so nobody else can run code on it.`,
				nil
		end
	end
	local misuse =
		Runs.FindMisuse(starter, if request.Where == "server" then Rights.RUN else Rights.RUN_CLIENT)
	if misuse then
		return nil, misuse, nil
	end
	local all, own = countRunning(starter)
	if own + wanted > MAX_PER_PERSON then
		return nil, `You can have {MAX_PER_PERSON} pieces of code running at once. Stop some first.`, nil
	elseif all + wanted > MAX_RUNNING then
		return nil, `Only {MAX_RUNNING} pieces of code can run at once. Some have to end first.`, nil
	end

	local budget = budgets[starter]
	if not budget then
		budget = Budget.new(Settings.CodeExecution.MaxCodeLength * 2, COMPILE_RATE)
		budgets[starter] = budget
	end
	local wait = budget:Take(#source)
	if wait > 0 then
		return nil, `That was a lot of code in a short time. Try again in {math.ceil(wait)} s.`, nil
	end
	local name = request.Script or "code"
	local bytecode, problem, line = Runs.Compile(source, name)
	if not bytecode then
		return nil, problem, line
	end

	if request.Before then
		request.Before()
	end
	local started: { Run } = {}
	local limits = CodeLimits.Clamp(request.Limits or Runs.GetDefaults(), Settings.CodeExecution.Maximum)
	for index = 1, wanted do
		local target = if targets then targets[index] else nil
		local run: Run = {
			Id = lastId + index,
			Name = name,
			Script = request.Script,
			Source = source,
			Where = request.Where,
			Target = target,
			TargetName = if target then target.Name else nil,
			Starter = starter,
			Level = Permissions.GetRole(starter).Level,
			At = os.time(),
			State = "running",
			Steps = 0,
			Limits = table.clone(limits),
			Lines = {},
			Omitted = 0,
			Over = false,
			Told = -math.huge,
		}
		runs[run.Id] = run
		started[index] = run
	end
	if request.Entry then
		Log.NoteRun(request.Entry, source, describePlaces(lastId + 1, targets))
	end
	lastId += wanted

	for _, run in started do
		if run.Target then
			local isSent = Devices.Run(run.Target, {
				Id = run.Id,
				Bytecode = buffer.fromstring(bytecode :: string),
				Name = name,
				Limits = run.Limits,
			})
			if not isSent then
				giveUp(run, "failed", "Not sent", "Their interface hasn't loaded yet.")
			end
			continue
		end
		local execution, reason = Execution.new({
			Lumen = LumenLuau,
			Bytecode = bytecode :: string,
			Name = name,
			Limits = run.Limits,
			Globals = { player = starter, character = starter.Character, require = requireFor },
			Clock = Runs.Clock,
		})
		if execution then
			run.Execution = execution
			execution:Start()
			look(run)
		else
			giveUp(run, "failed", "Not loaded", reason)
		end
	end
	watch()
	return started, nil, nil
end

--- Waits until there is something to say about a run: its end, or that it is still going after some
--- seconds. Yields.
function Runs.Await(run: Run, seconds: number)
	local finish = os.clock() + seconds :: number
	while Runs.GoesOn(run) and run.State ~= "connected" and os.clock() < finish do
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
	elseif run.State == "finished" then
		close(run)
		return
	elseif run.Execution then
		-- Within its own code, look can find that out only later.
		run.Execution:Stop(reason)
		look(run)
		return
	end
	run.Reason, run.StopAsked = reason, os.clock()
	if (run.Target :: Player).Parent ~= Players or Devices.Stop(run.Id, reason) then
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
		Devices.SetLimits(run.Id, new)
	end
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
	Devices.OnReport = function(id: number, report: Devices.Report)
		local run = runs[id]
		-- Nothing after its end.
		if not run or run.Over then
			return
		end
		run.Heard = os.clock()
		if run.StopAsked then
			report.Reason = run.Reason
		end
		if report.State == "finished" and not report.Over then
			run.Finished = run.Finished or os.clock()
			if os.clock() - run.Finished :: number > FINISHED_TIME then
				report.State = "connected"
			end
		end
		apply(run, report)
	end
	Log.NoteFor = function(player: Player): string?
		for _, run in runs do
			if not run.Over and run.Target == player and run.Starter ~= player then
				return `Code of {run.Starter.Name} ran on their device then (#{run.Id}), and could have sent this.`
			end
		end
		return nil
	end

	local function stopWhere(reason: string, matches: (run: Run) -> boolean)
		for _, run in table.clone(runs) do
			if not run.Over and matches(run) then
				Runs.Stop(run, reason)
			end
		end
	end
	Code.Changed:Connect(function()
		stopWhere("Running code was turned off.", function(run)
			local settings = Settings.CodeExecution
			return not Code.IsOn()
				or not (if run.Where == "server" then settings.Server else settings.Clients)
		end)
	end)
	Creators.Changed:Connect(function(player: Player)
		stopWhere("Their device can change the settings of this experience.", function(run)
			return run.Target == player and not mayRunOn(run.Starter, player)
		end)
	end)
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
		budgets[player] = nil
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
