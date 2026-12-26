--!strict
--[[
	The Code page: saved scripts and everything that is running, next to the editor, one run or the limits
	for new code. Stores/Code has what is shown and talks to the server.
]]

local Players = game:GetService("Players")

local Button = require("@Client/Components/Button")
local Code = require("@Features/Code/Client/Stores/Code")
local CodeLimits = require("@Shared/CodeLimits")
local Context = require("@Client/Apps/Panel/Context")
local Defaults = require("@self/Defaults")
local Editor = require("@self/Editor")
local Header = require("@Client/Apps/Panel/Header")
local IconButton = require("@Client/Components/IconButton")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local Questions = require("@Client/Stores/Questions")
local RunDetails = require("@self/RunDetails")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local VirtualList = require("@Client/Components/VirtualList")
local Words = require("@Client/Apps/Panel/Words")

type Script = Code.Script
type Run = Code.Run

--- Seconds between two looks at what is running, and at what others saved.
local REFRESH = 2
local REFRESH_SCRIPTS = 15
--- Room at the right of a row for its button.
local BUTTON_WIDTH = 60

local function scriptKey(entry: Script): string
	return entry.Name
end

local function runKey(run: Run): number
	return run.Id
end

--- Where something runs, for a row.
local function placeOf(run: Run): string
	return if run.Where == "server" then "Server" else `{run.Target or "Someone"}'s device`
end

--- Fills a row: two lines of text with a button next to them.
local function row(
	scope: Scope.Scope,
	button: TextButton,
	lines: Parts.Lines,
	action: { Label: string, Visible: State.State<boolean>, OnActivated: (from: Vector2) -> () }
)
	lines.Parent = New(scope, "Frame", {
		Name = "Text",
		Size = State.computed(scope, { action.Visible }, function(isVisible)
			return UDim2.new(1, if isVisible then -BUTTON_WIDTH else 0, 1, 0)
		end),
		Parent = button,
	})
	Parts.Lines(scope, lines)
	local press: TextButton
	press = Button(scope, {
		Label = action.Label,
		OnActivated = function()
			task.spawn(action.OnActivated, Measure.center(press))
		end,
		Props = {
			Name = action.Label,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.fromOffset(BUTTON_WIDTH - 4, height)
			end),
			Visible = action.Visible,
			ZIndex = 2,
			Parent = button,
		},
	}) :: TextButton
end

--- Whether the server lets this player run a script where it was saved for.
local function mayStart(entry: Script, overview: any?): boolean
	return overview ~= nil and (if entry.Where == "server" then overview.Server else overview.Clients)
end

local function scriptList(
	scope: Scope.Scope,
	context: Context.Context,
	area: Frame,
	scripts: State.State<{ Script }>
)
	local view = VirtualList(scope, {
		Items = scripts,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = scriptKey,
		Selected = State.computed(scope, { scripts, Code.Name, Code.Shown }, function(items, name, shown)
			return if shown == "editor" then ListPage.IndexOf(items, name, scriptKey) else nil
		end),
		CreateRow = function(own, line)
			local item = line.Item
			row(own, line.Button, {
				Title = State.computed(own, { item }, scriptKey),
				Detail = State.computed(own, { item }, function(entry: Script)
					return if entry.Description ~= "" then entry.Description else `By {entry.ByName}`
				end),
				Aside = State.computed(own, { item, context.Now }, function(entry: Script, now)
					return Words.ago(entry.At, now)
				end),
				Below = State.computed(own, { item }, function(entry: Script)
					return if entry.Where == "server" then "Server" else "Device"
				end),
				Parent = line.Button,
			}, {
				Label = "Run",
				Visible = State.computed(own, { item, Code.Overview.Data }, mayStart),
				OnActivated = function(from)
					Code.StartSaved(item:get().Name, from)
				end,
			})
		end,
		OnActivated = function(entry: Script)
			task.spawn(Code.Open, entry.Name, nil)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ Code.Scripts.Data, Code.Scripts.Problem, Code.Scripts.Loading, scripts, Panel.Search.code },
			function(data, problem, loading, found, search): Status.Info?
				local waiting = Status.ofQuery(
					Code.Scripts,
					"the saved scripts",
					data,
					if data then nil else problem,
					loading
				)
				if waiting or #found > 0 then
					return waiting
				elseif not data.IsLoaded then
					return {
						Icon = "Warning",
						Title = "The saved scripts can't be reached",
						Text = "Roblox doesn't answer about them right now. They are loaded when it does.",
					}
				elseif search ~= "" then
					return { Icon = "Search", Title = `No script matches "{search}"` }
				end
				return {
					Icon = "Code",
					Title = "Nothing is saved yet",
					Text = "Write some code and press Save. Everyone who may run code finds it here.",
				}
			end
		),
		Parent = area,
	})
end

local STATE_COLORS: { [string]: string } = { finished = "Success", failed = "Danger", stopped = "Warning" }
local STATE_WORDS: { [string]: string } =
	{ connected = "Connected", finished = "Finished", failed = "Failed", stopped = "Stopped" }

local function runList(scope: Scope.Scope, context: Context.Context, area: Frame, runs: State.State<{ Run }>)
	local colors = {}
	for _, name in { "Success", "Danger", "Warning", "Accent" } do
		table.insert(colors, Theme.color(name))
	end
	local view = VirtualList(scope, {
		Items = runs,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = runKey,
		Selected = State.computed(scope, { runs, Code.RunId, Code.Shown }, function(items, id, shown)
			return if shown == "run" then ListPage.IndexOf(items, id, runKey) else nil
		end),
		CreateRow = function(own, line)
			local item = line.Item
			row(own, line.Button, {
				Title = State.computed(own, { item }, function(run: Run)
					return run.Title
				end),
				Detail = State.computed(own, { item }, function(run: Run)
					-- Short, because there is little room and most people look for their own.
					local isMine = run.ById == (Players.LocalPlayer :: Player).UserId
					return if isMine then placeOf(run) else `{placeOf(run)}, by {run.By}`
				end),
				Aside = State.computed(own, { item, context.Now }, function(run: Run, now)
					return Words.ago(run.At, now)
				end),
				Below = State.computed(own, { item }, function(run: Run)
					return if run.IsStopping then "Stopping" else STATE_WORDS[run.State] or "Running"
				end),
				Dot = State.computed(own, { item, table.unpack(colors) }, function(run: Run): Color3?
					return Theme.color(STATE_COLORS[run.State] or "Accent"):get()
				end),
				Parent = line.Button,
			}, {
				Label = "Stop",
				Visible = State.computed(own, { item }, Code.GoesOn),
				OnActivated = function(from)
					Code.Do(`stopcode {item:get().Id}`, from)
					Code.Overview.Load()
				end,
			})
		end,
		OnActivated = function(run: Run)
			Code.ShowRun(run.Id)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	local query = Code.Overview
	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading, runs, Panel.Search.code },
			function(data, problem, loading, found, search): Status.Info?
				local waiting =
					Status.ofQuery(query, "what is running", data, if data then nil else problem, loading)
				if waiting or #found > 0 then
					return waiting
				elseif search ~= "" then
					return { Icon = "Search", Title = `Nothing here matches "{search}"` }
				end
				return {
					Icon = "Check",
					Title = "Nothing is running",
					Text = "Code that runs shows up here, and stays for a while after it has ended.",
				}
			end
		),
		Parent = area,
	})
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local search = Panel.Search.code
	local scripts = State.computed(scope, { Code.Scripts.Data, search }, function(data, text): { Script }
		local found = {}
		for _, entry in if data then data.Scripts else {} do
			if Parts.Matches(`{entry.Name} {entry.Description} {entry.ByName}`, text) then
				table.insert(found, entry)
			end
		end
		return found
	end)
	--- What goes on comes first, then what has ended, each with the newest at the top.
	local runs = State.computed(scope, { Code.Overview.Data, search }, function(data, text): { Run }
		local active, over = {}, {}
		for _, run in if data then data.Runs else {} do
			if Parts.Matches(`{run.Title} {run.By} {placeOf(run)} #{run.Id}`, text) then
				table.insert(if Code.GoesOn(run) then active else over, run)
			end
		end
		return table.move(over, 1, #over, #active + 1, active)
	end)
	local activeCount = State.computed(scope, { Code.Overview.Data }, function(data)
		local count = 0
		for _, run in if data then data.Runs else {} do
			count += if Code.GoesOn(run) then 1 else 0
		end
		return count
	end)

	local refreshing = scope:Child()
	local function refreshRuns()
		Code.Overview.Load()
		refreshing:Delay(REFRESH, refreshRuns)
	end
	local function refreshScripts()
		Code.Scripts.Load()
		refreshing:Delay(REFRESH_SCRIPTS, refreshScripts)
	end
	scope:Add(context.Open:observe(function(isOpen)
		refreshing:Clear()
		if isOpen then
			refreshRuns()
			refreshScripts()
		end
	end))

	--- With room for both, the editor is there whenever nothing else is.
	local function fillDetails()
		if not context.Narrow:get() and Code.Shown:get() == nil then
			Code.Shown:set("editor")
		end
	end
	scope:Add(context.Narrow:observe(fillDetails))
	scope:Add(Code.Shown:onChange(fillDetails))

	local list = Split(scope, context, {
		Key = State.computed(scope, { Code.Shown, Code.RunId }, function(shown, id): string?
			return if shown == "run" then `run {id}` else shown
		end),
		Build = function(own, key: string, content)
			local id = string.match(key, "^run (%d+)$")
			if id then
				RunDetails(own, context, tonumber(id) :: number, content)
			elseif key == "limits" then
				Defaults(own, context, content)
			else
				Editor(own, context, content)
			end
		end,
		Placeholder = { Icon = "Code", Title = "Code" },
		Direction = function(from, to)
			local before, after = string.match(from, "^run (%d+)$"), string.match(to, "^run (%d+)$")
			local fromIndex = ListPage.IndexOf(runs:get(), tonumber(before), runKey) or 0
			local toIndex = ListPage.IndexOf(runs:get(), tonumber(after), runKey) or 0
			return if toIndex < fromIndex then -1 else 1
		end,
		-- Long lines of code are scrolled sideways.
		KeepsSwipe = function(at)
			local editor = parent:FindFirstChild("CodeEditor", true)
			if not editor or not editor:IsA("GuiObject") then
				return false
			end
			local corner, size = at - editor.AbsolutePosition, editor.AbsoluteSize
			return corner.X >= 0 and corner.Y >= 0 and corner.X <= size.X and corner.Y <= size.Y
		end,
		OnBack = function()
			Code.Shown:set(nil)
		end,
		Parent = parent,
	})

	local new: TextButton
	new = IconButton(scope, {
		Icon = "Plus",
		Label = "New code",
		OnActivated = function()
			local from = Measure.center(new)
			task.spawn(Code.New, nil, from)
		end,
		Props = { LayoutOrder = 2 },
	}) :: TextButton
	local stopAll: TextButton
	stopAll = Button(scope, {
		Label = "Stop all",
		Variant = "ghost",
		OnActivated = function()
			local from = Measure.center(stopAll)
			task.spawn(function()
				local agreed = Questions.Ask({
					Title = "Stop everything?",
					Text = "This ends all code that you can see here, also what others started.",
					Command = "stopcode all",
					ConfirmLabel = "Stop all",
					Danger = true,
					From = from,
				})
				if agreed then
					Code.Do("stopcode all", from)
					Code.Overview.Load()
				end
			end)
		end,
		Props = {
			LayoutOrder = 1,
			Visible = State.computed(scope, { Code.Tab, activeCount }, function(tab, count)
				return tab == "runs" and count > 0
			end),
		},
	}) :: TextButton
	Header(scope, context, {
		Title = "Code",
		Subtitle = State.computed(scope, { Code.Overview.Data, activeCount }, function(data, count)
			if not data then
				return ""
			end
			local text = if count == 0 then "Nothing is running" else `{count} running`
			return if data.Hidden > 0 then `{text}, {data.Hidden} by higher roles` else text
		end),
		UnderClose = context.Narrow,
		Tools = { stopAll, new },
		Props = { Parent = list },
	})
	Tabs(scope, {
		Items = { { Id = "scripts", Label = "Saved" }, { Id = "runs", Label = "Running" } },
		Selected = Code.Tab,
		OnSelected = function(id)
			Code.Tab:set(id)
		end,
		Stretch = true,
		Props = ListPage.Field(scope, context, list),
	})
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search by name or person",
		OnMove = function(step)
			-- With one column it would cover the field that is being typed in.
			if context.Narrow:get() then
				return
			elseif Code.Tab:get() == "runs" then
				local current = if Code.Shown:get() == "run" then Code.RunId:get() else nil
				local run = ListPage.Neighbour(runs:get(), current, runKey, step)
				if run then
					Code.ShowRun(run.Id)
				end
			elseif not Code.IsDirty:get() then
				local entry = ListPage.Neighbour(scripts:get(), Code.Name:get(), scriptKey, step)
				if entry then
					task.spawn(Code.Open, entry.Name, nil)
				end
			end
		end,
		Props = ListPage.Field(scope, context, list, 1),
	})
	local area = ListPage.Area(scope, context, list, { Fields = 2, Footer = State.value(true) })
	local lists = scope:Child()
	scope:Add(Code.Tab:observe(function(tab)
		lists:Clear()
		if tab == "runs" then
			runList(lists, context, area, runs)
		else
			scriptList(lists, context, area, scripts)
		end
	end))

	New(scope, "Frame", {
		Name = "Footer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height + 16)
		end),
		Parent = list,
	}, {
		Shape.padding(scope, 2, 3),
		Button(scope, {
			Label = State.computed(scope, { Code.Overview.Data }, function(data)
				if not data then
					return "Limits for new code"
				end
				local preset = CodeLimits.PresetOf(data.Defaults, data.Maximum)
				return `Limits for new code: {if preset then preset.Label else "your own"}`
			end),
			OnActivated = function()
				Code.Shown:set("limits")
			end,
			Props = { Name = "Limits", Size = UDim2.fromScale(1, 1) },
		}) :: Instance,
	})
end
