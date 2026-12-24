--!strict
--[[
	The Code page: the code that is being written, what came of running it, and which run or saved script
	is shown. Kept for the session, so nothing is lost when the panel closes.

		Code.Start(from)          -- runs what is in the editor
		Code.Open("Round timer")  -- puts a saved script in it

	Everything is a command that Runner sends, and what comes back is only shown, never run.
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent
local Assist = require(Client.Parent.Shared.Luau.Assist)
local Classes = require(Client.Parent.Shared.Luau.Classes)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Cut = require(Client.Parent.Shared.Cut)
local Highlighter = require(Client.Parent.Shared.Luau.Highlighter)
local Net = require(script.Parent.Net)
local Parser = require(Client.Parent.Shared.Parser)
local Query = require(script.Parent.Query)
local Questions = require(script.Parent.Questions)
local Runner = require(script.Parent.Runner)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Toasts = require(script.Parent.Toasts)

type Limits = CodeLimits.Limits

--- A saved script, as the query "codescripts" gives it.
export type Script = {
	Name: string,
	Description: string,
	Where: "server" | "client",
	Limits: Limits?,
	By: number,
	ByName: string,
	At: number,
	Revision: number,
	Length: number,
}

--- One run, as the queries "code" and "coderun" give it. The latter adds the last three.
export type Run = {
	Id: number,
	Script: string?,
	Title: string,
	Where: "server" | "client",
	Target: string?,
	By: string,
	ById: number,
	At: number,
	EndedAt: number?,
	State: string,
	Reason: string?,
	IsStopping: boolean,
	Steps: number,
	Limits: Limits,
	Over: boolean,
	Source: string,
	Lines: { { Kind: string, Text: string, Line: number? } },
	Omitted: number,
}

--- A line of output. From is the player whose device it came from, if it wasn't the server or their own.
export type Line = { Id: number, Kind: string, Text: string, Line: number?, From: string? }

type Update = {
	Id: number,
	--- Whose device it is on, if it isn't the server or one's own.
	Target: string?,
	State: string,
	Reason: string?,
	Over: boolean,
	Lines: { { Kind: string, Text: string, Line: number? } },
	Omitted: number,
}

--- Lines of output that are kept.
local MAX_LINES = 300
--- Runs that one command to stop them names. A line can only be so long.
local MAX_STOPPED = 40
--- Seconds that news is kept for a run which the server hasn't answered about yet.
local KEEP = 10

local Code = {}

local always = Scope.new()

--- Described in Server/Code/Queries.
Code.Overview = Query.new("code")
Code.Scripts = Query.new("codescripts")
Code.Details = Query.new("coderun")

--- "scripts" or "runs": the list that is open.
Code.Tab = State.value("scripts")
--- "editor", "run", "limits", or nil for the list only.
Code.Shown = State.value(nil :: string?)
--- The run that is shown.
Code.RunId = State.value(nil :: number?)

--- What is in the editor.
Code.Text = State.value("")
--- Another table for each script that is put in the editor, which keeps its undo history there. See
--- Shared/CodeEditor.
Code.Document = State.value({} :: { [string]: any })
--- What the editor does by itself. See Shared/CodeEditor. Replace the table to change one.
Code.Editing = State.value({
	SuggestWhileTyping = true,
	InlineSuggestions = true,
	AutoEnd = true,
	AutoCloseBrackets = true,
	AutoCloseQuotes = true,
	IndentGuides = true,
} :: { [string]: boolean })
--- "code" or "details".
Code.View = State.value("code")
--- Name of the saved script it came from, or "".
Code.Name = State.value("")
--- That script as it was when it was opened or saved from here.
Code.Saved = State.value("")
Code.Revision = State.value(0)
--- Whether someone renamed or deleted that script since.
Code.IsGone = State.value(false)
--- Who else wrote what is in the editor, when it was taken from a run of theirs. Asked about once.
Code.Author = State.value(nil :: string?)
--- "server", "me" or "players", and which ones.
Code.Where = State.value("server")
Code.Players = State.value("")
--- Limits for the next run, or nil for the defaults.
Code.Limits = State.value(nil :: Limits?)

--- Output of what was run from the editor last, oldest first.
Code.Output = State.value({} :: { Line })
--- What it is doing, in a few words.
Code.Status = State.value("")
--- IDs of the runs that were started with the last press of Run and still go on.
Code.Active = State.value({} :: { number })
--- Whether the server hasn't answered yet.
Code.Starting = State.value(false)

Code.IsDirty = State.computed(always, { Code.Text, Code.Saved, Code.IsGone }, function(text, saved, gone)
	return gone or text ~= saved
end)

--- What the runs of the last press of Run are doing, by ID.
local mine: { [number]: string } = {}
--- Lines of output that aren't kept, here or on the server.
local omitted = 0
local early: { { At: number, Update: Update } } = {}
local lastLine = 0

--- Adds lines of output. How many were left out is always the first, wherever that happened.
local function write(lines: { Line }, missing: number?)
	local output = table.clone(Code.Output:get())
	if output[1] and output[1].Kind == "note" then
		table.remove(output, 1)
	end
	table.move(lines, 1, #lines, #output + 1, output)
	local excess = math.max(0, #output - MAX_LINES)
	if excess > 0 then
		output = table.move(output, excess + 1, #output, 1, {})
	end
	omitted += (missing or 0) + excess
	if omitted > 0 then
		-- The ID has the number, so that the row is made again when it changes.
		table.insert(output, 1, {
			Id = -omitted,
			Kind = "note",
			Text = `{omitted} earlier {if omitted == 1 then "line was" else "lines were"} left out`,
		})
	end
	Code.Output:set(output)
end

local function clearOutput()
	omitted = 0
	Code.Output:set({})
	Code.Status:set("")
end

local function line(kind: string, text: string, number: number?, from: string?): Line
	lastLine += 1
	return { Id = lastLine, Kind = kind, Text = text, Line = number, From = from }
end

--- Takes the output away.
function Code.CloseOutput()
	State.batch(clearOutput)
end

local STATUS: { [string]: string } = {
	running = "Running",
	waiting = "Running",
	connected = "Still connected to events",
	finished = "Finished",
	failed = "Failed",
	stopped = "Stopped",
}

--- What a run is doing, in words.
function Code.Describe(state: string): string
	return STATUS[state] or "Running"
end

--- Why a run ended, as a sentence.
function Code.Explain(reason: string): string
	return if string.match(reason, "^Stopped") then reason else `Stopped: {reason}`
end

--- Whether there is something left to stop. The server keeps an eye on code that has finished for some
--- more seconds, and says "connected" if an event still calls it.
function Code.GoesOn(run: { State: string, Over: boolean }): boolean
	return not run.Over and run.State ~= "finished"
end

--- What all runs of the last press are doing, such as "2 running, 8 finished, 1 failed".
local function summarize(): string
	local counts: { [string]: number } = {}
	local total, last = 0, ""
	for _, state in mine do
		local word = if state == "waiting" then "running" else state
		counts[word] = (counts[word] or 0) + 1
		total += 1
		last = state
	end
	if total <= 1 then
		return if total == 0 then "" else Code.Describe(last)
	end
	local parts = {}
	for _, state in { "running", "connected", "finished", "failed", "stopped" } do
		if counts[state] then
			table.insert(parts, `{counts[state]} {if state == "connected" then "still connected" else state}`)
		end
	end
	return table.concat(parts, ", ")
end

local function show(update: Update)
	local from = update.Target
	local lines: { Line } = {}
	for _, entry in update.Lines do
		table.insert(lines, line(entry.Kind, entry.Text, entry.Line, from))
	end
	if update.Over and update.State == "stopped" and update.Reason then
		table.insert(lines, line("warn", Code.Explain(update.Reason), nil, from))
	end
	mine[update.Id] = update.State
	State.batch(function()
		write(lines, update.Omitted)
		local active = table.clone(Code.Active:get())
		local index = table.find(active, update.Id)
		local goesOn = Code.GoesOn(update)
		if index and not goesOn then
			table.remove(active, index)
		elseif goesOn and not index then
			table.insert(active, update.Id)
		end
		Code.Active:set(active)
		Code.Status:set(summarize())
	end)
end

--- Takes in what the server says about a run that this player started.
function Code.Receive(update: Update)
	if mine[update.Id] then
		show(update)
		return
	end
	-- Perhaps the answer to the command is still on its way.
	local now = os.clock()
	while early[1] and now - early[1].At > KEEP do
		table.remove(early, 1)
	end
	table.insert(early, { At = now, Update = update })
end

--- The limits that the next run gets, and the most that is allowed. Nil before the server answered.
function Code.GetLimits(limits: Limits?): (Limits?, Limits?)
	local overview = Code.Overview.Data:get()
	if not overview then
		return nil, nil
	end
	return limits or overview.Defaults, overview.Maximum
end

local function takeEarly(id: number)
	local left = {}
	for _, entry in early do
		if entry.Update.Id == id then
			show(entry.Update)
		else
			table.insert(left, entry)
		end
	end
	early = left
end

--- Sends a command that starts code, and shows its output below the editor. Yields.
local function start(input: string, from: Vector2?)
	State.batch(function()
		clearOutput()
		Code.Active:set({})
		Code.Status:set("Starting")
		Code.Starting:set(true)
	end)
	-- What still goes on from before is on the list of runs. Its output doesn't belong here any more.
	table.clear(mine)
	local results = Runner.Send(input, from)
	local result: any = if results then results[#results] else nil
	State.batch(function()
		Code.Starting:set(false)
		local runs: { number } = if result and result.Runs then result.Runs else {}
		if #runs == 0 then
			Code.Status:set(if result then "Didn't start" else "")
			if result then
				local number, text = string.match(result.Message or "", "^Line (%d+): (.*)$")
				write({ line("error", text or result.Message or "It was refused.", tonumber(number)) })
			end
			return
		end
		for _, id in runs do
			mine[id] = "running"
		end
		Code.Active:set(table.clone(runs))
		Code.Status:set(summarize())
	end)
	if result and result.Runs then
		for _, id in result.Runs do
			takeEarly(id)
		end
	end
	Code.Overview.Load()
end

--- What the server is told about where to run: "server", "me" or the players that were typed.
local function place(): string
	local where = Code.Where:get()
	return if where == "players" then Parser.Quote(Code.Players:get()) else where
end

--- Runs what is in the editor. Yields.
function Code.Start(from: Vector2?)
	local source = Code.Text:get()
	if Code.Starting:get() or string.match(source, "^%s*$") then
		return
	elseif Code.Where:get() == "players" and string.match(Code.Players:get(), "^%s*$") then
		Toasts.Show({ Kind = "error", Text = "Say on whose devices it should run." }, from)
		return
	end
	local author = Code.Author:get()
	if author then
		local agreed = Questions.Ask({
			Title = `Run code of {author}?`,
			Text = "It runs as you now, with everything that you may do. Read it first.",
			ConfirmLabel = "Run",
			Danger = true,
			From = from,
		})
		if not agreed or Code.Text:get() ~= source then
			return
		end
		Code.Author:set(nil)
	end
	local limits = Code.Limits:get()
	local text = if limits then CodeLimits.Format(limits) else nil
	local entry = Code.Find(Code.Name:get())
	local saved = if entry and entry.Limits then CodeLimits.Format(entry.Limits) else nil
	if entry and not Code.IsDirty:get() and text == saved then
		-- By its name, so that lists and the log have that. The revision keeps it to what is shown here.
		start(
			`runscript {Parser.Quote(entry.Name)} {place()} {string.format("%d", Code.Revision:get())}`,
			from
		)
	elseif Code.Where:get() == "server" then
		start(if text then `runwith {text} {source}` else `run {source}`, from)
	else
		local target = place()
		start(if text then `runclientwith {text} {target} {source}` else `runclient {target} {source}`, from)
	end
end

--- Runs a saved script the way it was saved, if it still is as the list has it. Yields.
function Code.StartSaved(name: string, from: Vector2?)
	local entry = Code.Find(name)
	if not entry then
		return
	end
	local target = if entry.Where == "server" then "server" else "me"
	local results =
		Runner.Run(`runscript {Parser.Quote(name)} {target} {string.format("%d", entry.Revision)}`, from)
	local last = if results then results[#results] else nil
	if last and not last.Ok then
		Code.Scripts.Load()
	end
	if results then
		Code.Overview.Load()
	end
end

--- Stops what was started from the editor. Yields.
function Code.StopActive(from: Vector2?)
	local active = table.clone(Code.Active:get())
	for first = 1, #active, MAX_STOPPED do
		local ids = table.concat(active, ",", first, math.min(#active, first + MAX_STOPPED - 1))
		for _, result in Runner.Send(`stopcode {ids}`, from) or {} do
			if not result.Ok then
				Runner.Report({ result }, from)
			end
		end
	end
	Code.Overview.Load()
end

--- Sends one command and says what came of it. Returns whether it worked. Yields.
function Code.Do(input: string, from: Vector2?, question: Runner.Question?): boolean
	local results = Runner.Run(input, from, question)
	local last = if results then results[#results] else nil
	return last ~= nil and last.Ok
end

--- The same for one that changes saved scripts. Yields.
function Code.Change(input: string, from: Vector2?): boolean
	local ok = Code.Do(input, from)
	if ok then
		Code.Scripts.Load()
	end
	return ok
end

--- A saved script by its name, as far as it was loaded.
function Code.Find(name: string): Script?
	local data = Code.Scripts.Data:get()
	for _, entry in if data then data.Scripts else {} do
		if entry.Name == name then
			return entry
		end
	end
	return nil
end

--- Asks whether what is in the editor may go, if it isn't saved. Yields.
local function mayReplace(from: Vector2?): boolean
	if not Code.IsDirty:get() or string.match(Code.Text:get(), "^%s*$") then
		return true
	end
	local name = Code.Name:get()
	return Questions.Ask({
		Title = "Discard your changes?",
		Text = if name == ""
			then "The code in the editor hasn't been saved."
			else `The changes to {name} haven't been saved.`,
		ConfirmLabel = "Discard",
		Danger = true,
		From = from,
	})
end

local function put(name: string, source: string, revision: number)
	State.batch(function()
		Code.Document:set({})
		Code.Text:set(source)
		Code.Saved:set(source)
		Code.Name:set(name)
		Code.Revision:set(revision)
		Code.IsGone:set(false)
		Code.Author:set(nil)
		clearOutput()
		Code.Active:set({})
		Code.View:set("code")
		Code.Shown:set("editor")
	end)
	table.clear(mine)
end

--- Puts some code in the editor that isn't saved. Yields.
function Code.New(source: string?, from: Vector2?): boolean
	if not mayReplace(from) then
		return false
	end
	State.batch(function()
		put("", "", 0)
		Code.Text:set(Highlighter.normalize(source or ""))
		Code.Limits:set(nil)
	end)
	return true
end

--- Puts the code of a run in the editor, aimed at where it ran and with its limits. Yields.
function Code.FromRun(run: Run, from: Vector2?)
	if not Code.New(run.Source, from) then
		return
	end
	local me = Players.LocalPlayer :: Player
	State.batch(function()
		if run.Where == "server" then
			Code.Where:set("server")
		elseif run.Target == me.Name then
			Code.Where:set("me")
		else
			Code.Where:set("players")
			Code.Players:set(`@{run.Target}`)
		end
		local overview = Code.Overview.Data:get()
		local isDefault = overview and CodeLimits.Format(overview.Defaults) == CodeLimits.Format(run.Limits)
		Code.Limits:set(if isDefault then nil else run.Limits)
		Code.Author:set(if run.ById ~= me.UserId then run.By else nil)
	end)
end

--- Loads a saved script into the editor, over what is there. Yields.
local function load(name: string, from: Vector2?)
	local ok, answer = Net.Query("codescript", { Name = name })
	local found = if ok then answer.Script else nil
	if not found then
		Toasts.Show(
			{ Kind = "error", Text = if ok then `{name} isn't saved any more.` else answer :: any },
			from
		)
		Code.Scripts.Load()
		return
	end
	local entry = Code.Find(name)
	State.batch(function()
		put(found.Name, Highlighter.normalize(found.Source), found.Revision)
		Code.Limits:set(if entry then entry.Limits else nil)
		if entry then
			-- Someone who chose players keeps them for the next script of that kind.
			local isClient = Code.Where:get() ~= "server"
			if isClient ~= (entry.Where == "client") then
				Code.Where:set(if entry.Where == "client" then "me" else "server")
			end
		end
	end)
end

--- Puts a saved script in the editor. What was changed in it before is still there. Yields.
function Code.Open(name: string, from: Vector2?)
	if Code.Name:get() == name and Code.IsDirty:get() then
		Code.Shown:set("editor")
	elseif mayReplace(from) then
		load(name, from)
	end
end

--- Puts it in the editor again as it is saved now. Yields.
function Code.Reload(from: Vector2?)
	if mayReplace(from) then
		load(Code.Name:get(), from)
	end
end

--- Saves what is in the editor: under a new name, or over the script it came from. Yields.
function Code.Save(name: string?, from: Vector2?): boolean
	local source = Code.Text:get()
	local current = Code.Name:get()
	local target = name or current
	local input = if name
		then `savescript {Parser.Quote(name)} {source}`
		else `updatescript {Parser.Quote(current)} {Code.Revision:get()} {source}`
	if not Code.Change(input, from) then
		-- Often because someone else changed it, which the page then shows.
		Code.Scripts.Load()
		return false
	end
	-- The revision is only needed for the next save, and only this server's answer has it.
	local ok, answer = Net.Query("codescript", { Name = target })
	local found = if ok then answer.Script else nil
	if found and Highlighter.normalize(found.Source) == source then
		State.batch(function()
			Code.Name:set(found.Name)
			Code.IsGone:set(false)
			Code.Saved:set(source)
			Code.Revision:set(found.Revision)
		end)
		if name then
			-- It is new, so where it runs and its limits are still the defaults.
			local limits = Code.Limits:get()
			local more = {}
			if Code.Where:get() ~= "server" then
				table.insert(more, `placescript {Parser.Quote(found.Name)} client`)
			end
			if limits then
				table.insert(more, `limitscript {Parser.Quote(found.Name)} {CodeLimits.Format(limits)}`)
			end
			if #more > 0 then
				Runner.Send(table.concat(more, " && "), from)
				Code.Scripts.Load()
			end
		end
	end
	return true
end

--- A script got another name.
function Code.Renamed(old: string, new: string)
	if Code.Name:get() == old then
		Code.Name:set(new)
	end
	Code.Scripts.Load()
end

--- A script is gone. Its code stays in the editor, where nothing is saved any more.
function Code.Deleted(name: string)
	if Code.Name:get() == name then
		State.batch(function()
			Code.Name:set("")
			Code.Saved:set("")
			Code.Revision:set(0)
			Code.View:set("code")
		end)
	end
	Code.Scripts.Load()
end

--- A name for a copy of a script that isn't taken.
function Code.FreeName(name: string): string
	local number = 2
	while true do
		local suffix = ` {number}`
		local candidate = Cut(name, CodeLimits.MAX_NAME - #suffix) .. suffix
		if not Code.Find(candidate) then
			return candidate
		end
		number += 1
	end
end

--- Whether the server would let this player start the code of a run again.
function Code.MayRestart(run: Run): boolean
	local overview = Code.Overview.Data:get()
	return overview ~= nil and (if run.Where == "server" then overview.Server else overview.Clients)
end

--- Stops a run and starts its code again with other limits. Yields.
function Code.Restart(run: Run, limits: Limits, from: Vector2?)
	local isMine = run.ById == (Players.LocalPlayer :: Player).UserId
	local results = Runner.Run(
		`restartcode {run.Id} {CodeLimits.Format(limits)}`,
		from,
		if isMine
			then nil
			else {
				Title = `Restart code of {run.By}?`,
				Text = "It then runs as you, with everything that you may do. Read it first.",
				ConfirmLabel = "Restart",
			}
	)
	local result: any = if results then results[#results] else nil
	Code.Overview.Load()
	if result and result.Runs and result.Runs[1] then
		Code.ShowRun(result.Runs[1])
	end
end

--- The script that is open is only missed once it was on the list: a new one isn't there right away.
local seen = ""
always:Add(State.computed(always, { Code.Scripts.Data, Code.Name }, function(data, name)
	return { Data = data, Name = name }
end):onChange(function(now)
	local data, name = now.Data, now.Name
	if name == "" or not data or not data.IsLoaded then
		return
	elseif Code.Find(name) then
		seen = name
		Code.IsGone:set(false)
	elseif seen == name then
		Code.IsGone:set(true)
	end
end))

--- Suggestions and problems for the editor. Its server part is the query "codecheck".
local assistant: any = nil
function Code.Assistant(): any
	if not assistant then
		assistant = Assist.new(function(source: string)
			local ok, answer = Net.Query("codecheck", { Source = source })
			return if ok then answer.Mistake else { Throttled = true }
		end, Classes())
	end
	return assistant
end

--- Shows a run.
function Code.ShowRun(id: number)
	State.batch(function()
		if Code.RunId:get() ~= id then
			Code.Details.Clear()
			Code.RunId:set(id)
		end
		Code.Shown:set("run")
	end)
	Code.Details.Load({ Id = id })
end

return Code
