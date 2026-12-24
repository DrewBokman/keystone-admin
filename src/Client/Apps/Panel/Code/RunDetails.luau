--!strict
--- One run: what it is doing, what it printed, its limits, and stopping it.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Code = require(Client.Stores.Code)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Context = require(script.Parent.Parent.Context)
local Cut = require(Client.Parent.Shared.Cut)
local EmptyState = require(Client.Components.EmptyState)
local Header = require(script.Parent.Parent.Header)
local Label = require(Client.Components.Label)
local LimitsForm = require(script.Parent.LimitsForm)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Output = require(script.Parent.Output)
local Parts = require(script.Parent.Parent.Parts)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Words = require(script.Parent.Parent.Words)

type Run = Code.Run
type Limits = CodeLimits.Limits

--- Seconds between two looks at a run that goes on.
local REFRESH = 1
--- Characters of the code that are shown here. The editor shows all of it.
local MAX_SHOWN = 1500

local function duration(seconds: number): string
	local whole = math.max(0, math.floor(seconds))
	if whole < 60 then
		return `{whole} s`
	elseif whole < 3600 then
		return `{whole // 60} min {whole % 60} s`
	end
	return `{whole // 3600} h {whole % 3600 // 60} min`
end

--- 1234567 as "1,234,567".
local function grouped(value: number): string
	local text = string.format("%.0f", value)
	local digits = string.reverse(string.gsub(string.reverse(text), "(%d%d%d)", "%1,") :: string)
	return (string.gsub(digits, "^,", ""))
end

local function whereOf(run: Run): string
	return if run.Where == "server" then "the server" else `{run.Target or "someone"}'s device`
end

local function describeState(run: Run): string
	if run.IsStopping then
		return "Asked to stop"
	elseif run.State == "stopped" and run.Reason then
		return Code.Explain(run.Reason)
	elseif run.State == "failed" and run.Reason then
		return `Failed: {run.Reason}`
	elseif run.State == "waiting" then
		return "Running, waiting right now"
	end
	return Code.Describe(run.State)
end

--- Changes the limits of a run that goes on.
local function limitsPart(scope: Scope.Scope, run: State.State<Run>, column: Instance)
	local overview = Code.Overview.Data:get()
	local maximum: Limits = if overview then overview.Maximum else CodeLimits.None
	local first = run:get()
	local section = Parts.Section(scope, column, 3, "Limits")
	local wanted = State.value(first.Limits)
	local isOpen = State.value(false)
	local summary = State.computed(scope, { run }, function(is: Run)
		local parts = {}
		for _, field in CodeLimits.Fields do
			local value = (is.Limits :: any)[field.Id]
			if value > 0 and field.Id ~= "CheckEvery" then
				table.insert(parts, CodeLimits.Describe(field, value))
			end
		end
		return table.concat(parts, "\n")
	end)
	Label(scope, {
		Text = summary,
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Summary", LayoutOrder = 1, Parent = section },
	})
	local isOver = State.computed(scope, { run }, function(is: Run)
		return not Code.GoesOn(is)
	end)
	New(scope, "Frame", {
		Name = "Change",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = State.computed(scope, { isOver }, function(over)
			return not over
		end),
		Parent = section,
	}, {
		Shape.row(scope, 2),
		Button(scope, {
			Label = State.computed(scope, { isOpen }, function(open)
				return if open then "Cancel" else "Change limits"
			end),
			OnActivated = function()
				wanted:set(run:get().Limits)
				isOpen:set(not isOpen:get())
			end,
		}) :: Instance,
	})
	Reveal(scope, {
		Open = State.computed(scope, { isOpen, isOver }, function(open, over)
			return open and not over
		end),
		Build = function(own, content)
			Shape.column(own, 3).Parent = content
			Shape.padding(own, 1, 0.25).Parent = content
			local isWrong = State.value(false)
			LimitsForm(own, {
				Limits = wanted,
				Maximum = State.value(maximum),
				OnChanged = function(limits)
					wanted:set(limits)
				end,
				Wrong = isWrong,
				Parent = content,
				Order = 1,
			})
			--- Whether only a new run can have what was chosen.
			local needsRestart = State.computed(own, { wanted, run }, function(limits: Limits, is: Run)
				return limits.CheckEvery ~= is.Limits.CheckEvery
			end)
			Label(own, {
				Text = State.computed(own, { needsRestart }, function(needs)
					return if needs
						then "How often it checks can't change while it runs. That takes a restart."
						else "Everything it has used so far still counts."
				end),
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Hint", LayoutOrder = 2, Parent = content },
			})
			local apply: TextButton
			apply = Button(own, {
				Label = "Apply now",
				Variant = "primary",
				Disabled = isWrong,
				OnActivated = function()
					local from = Measure.center(apply)
					task.spawn(function()
						local id = run:get().Id
						if Code.Do(`limitcode {id} {CodeLimits.Format(wanted:get())}`, from) then
							Code.Details.Load({ Id = id })
							isOpen:set(false)
						end
					end)
				end,
				Props = { LayoutOrder = 1 },
			}) :: TextButton
			local mayRestart = State.computed(own, { run, Code.Overview.Data }, function(is: Run)
				return Code.MayRestart(is)
			end)
			local restart: TextButton
			restart = Button(own, {
				Label = "Restart with these",
				Disabled = isWrong,
				OnActivated = function()
					local from = Measure.center(restart)
					task.spawn(Code.Restart, run:get(), wanted:get(), from)
				end,
				Props = { LayoutOrder = 2, Visible = mayRestart },
			}) :: TextButton
			New(own, "Frame", {
				Name = "Buttons",
				LayoutOrder = 3,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = content,
			}, { Shape.row(own, 2, { Wraps = true }), apply, restart })
		end,
		Props = { LayoutOrder = 3, Parent = section },
	})
end

local function details(scope: Scope.Scope, context: Context.Context, run: State.State<Run>, parent: Frame)
	local first = run:get()
	local isOver = State.computed(scope, { run }, function(is: Run)
		return not Code.GoesOn(is)
	end)
	--- Seconds from its start until it ended, or until the last look at it.
	local took = State.computed(scope, { run }, function(is: Run)
		return duration((is.EndedAt or Words.now()) - is.At)
	end)
	local stop: TextButton
	stop = Button(scope, {
		Label = State.computed(scope, { run }, function(is: Run)
			return if is.IsStopping then "Stopping" else "Stop"
		end),
		Variant = "danger",
		Icon = "Stop",
		OnActivated = function()
			local from = Measure.center(stop)
			task.spawn(function()
				Code.Do(`stopcode {first.Id}`, from)
				Code.Details.Load({ Id = first.Id })
			end)
		end,
		Props = {
			Name = "Stop",
			Visible = State.computed(scope, { isOver }, function(over)
				return not over
			end),
		},
	}) :: TextButton
	Header(scope, context, {
		Title = first.Title,
		Subtitle = `On {whereOf(first)}, started by {first.By}`,
		Tools = { stop },
		OnBack = function()
			Code.Shown:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	local main = Parts.Section(scope, column, 1)
	if first.Where == "client" then
		Parts.Note(
			scope,
			main,
			0,
			"Info",
			"What is shown here comes from the device. Someone who changed the game there can make it say "
				.. "anything, and can keep the code when it is stopped."
		)
	end
	Parts.Fact(scope, main, 1, "State", State.computed(scope, { run }, describeState))
	Parts.Fact(scope, main, 2, "Started", Words.exact(first.At))
	Parts.Fact(scope, main, 3, "Time", took)
	Parts.Fact(
		scope,
		main,
		4,
		"Steps used",
		State.computed(scope, { run }, function(is: Run)
			local most = is.Limits.Steps
			return if most > 0 then `{grouped(is.Steps)} of {CodeLimits.Number(most)}` else grouped(is.Steps)
		end)
	)
	Parts.Fact(scope, main, 5, "Number", `#{first.Id}`)

	local output = Parts.Section(scope, column, 2, "Output")
	Output(scope, {
		Lines = State.computed(scope, { run }, function(is: Run): { Code.Line }
			local lines: { Code.Line } = {}
			if is.Omitted > 0 then
				table.insert(lines, {
					Id = -1 - is.Omitted,
					Kind = "note",
					Text = `{is.Omitted} earlier {if is.Omitted == 1 then "line was" else "lines were"} left out`,
				})
			end
			for index, entry in is.Lines do
				-- Numbered from the first one it ever wrote, so that lines keep their place.
				local id = is.Omitted + index
				table.insert(lines, { Id = id, Kind = entry.Kind, Text = entry.Text, Line = entry.Line })
			end
			if #lines == 0 then
				table.insert(lines, { Id = -1, Kind = "note", Text = "It hasn't printed anything." })
			end
			return lines
		end),
		Fit = true,
		Props = { LayoutOrder = 1, Parent = output },
	})

	limitsPart(scope, run, column)

	local code = Parts.Section(scope, column, 4, "Code")
	Parts.CopyBox(
		scope,
		code,
		1,
		if #first.Source > MAX_SHOWN then `{Cut(first.Source, MAX_SHOWN)}...` else first.Source,
		"Mono"
	)
	local edit: TextButton
	edit = Button(scope, {
		Label = "Open in the editor",
		OnActivated = function()
			task.spawn(Code.FromRun, run:get(), Measure.center(edit))
		end,
		Props = { LayoutOrder = 1 },
	}) :: TextButton
	New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = code,
	}, { Shape.row(scope, 2), edit })
end

return function(scope: Scope.Scope, context: Context.Context, id: number, parent: Frame)
	local query = Code.Details
	--- The last answer about this run. Stays when the server forgets it.
	local run = State.value(nil :: Run?)
	--- "loading", "run" or "gone".
	local phase = State.value("loading")
	scope:Add(query.Data:observe(function(data)
		if data and data.Run and data.Run.Id == id then
			State.batch(function()
				run:set(data.Run)
				phase:set("run")
			end)
		elseif data and not data.Run and not run:get() and Code.RunId:get() == id then
			phase:set("gone")
		end
	end))
	local function refresh()
		scope:Delay(REFRESH, function()
			local current = run:get()
			if current and current.Over then
				return
			end
			if context.Open:get() and Code.RunId:get() == id then
				query.Load({ Id = id })
			end
			refresh()
		end)
	end
	refresh()

	local contents = scope:Child()
	scope:Add(phase:observe(function(is)
		contents:Clear()
		if is == "run" then
			details(contents, context, run :: any, parent)
			return
		end
		Header(contents, context, {
			Title = `Run #{id}`,
			OnBack = function()
				Code.Shown:set(nil)
			end,
			Props = { Parent = parent },
		})
		if is == "gone" then
			EmptyState(contents, {
				Icon = "Clock",
				Title = "This run isn't kept any more",
				Text = "Only the last ones that ended are. The command log still has its code.",
				Props = { Parent = parent },
			})
		end
	end))
end
