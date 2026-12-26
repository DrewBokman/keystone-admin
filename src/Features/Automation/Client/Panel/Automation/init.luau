--!strict
--[[
	The Automation page: what somebody keeps for themselves (pinned lines and keys), custom commands, and scheduled
	events. Each is a tab with a list, and what is selected opens next to it. Stores/Automation has what is written.
]]

local UserInputService = game:GetService("UserInputService")

local Automation = require("@Features/Automation/Client/Stores/Automation")
local Context = require("@Client/Apps/Panel/Context")
local Editor = require("@self/Editor")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local ShortcutDetails = require("@self/ShortcutDetails")
local Shortcuts = require("@Features/Shortcuts/Client/Stores/Shortcuts")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Steps = require("@Shared/Automation/Steps")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local VirtualList = require("@Client/Components/VirtualList")
local When = require("@Features/Automation/Shared/When")
local Words = require("@Client/Apps/Panel/Words")

type Kind = Automation.Kind

--- Seconds between two looks at what events did and what others saved.
local REFRESH = 5

local LABELS: { [string]: string } = { shortcuts = "Shortcuts", commands = "Commands", events = "Events" }

--- A row of the list with shortcuts.
type Row = {
	Key: string,
	--- A heading, a pinned line, a key, or what adds one.
	Kind: "heading" | "pin" | "key" | "new",
	Title: string,
	Detail: string,
	Aside: string?,
	Shortcut: Automation.Shortcut?,
}

--- Tells apart what is selected among shortcuts.
local function nameOf(shortcut: Automation.Shortcut?): string?
	return if shortcut then `{shortcut.Kind} {shortcut.Index or shortcut.Key or "new"}` else nil
end

local function readShortcuts(pins: { string }, keys: { Shortcuts.Key }): { Row }
	local rows: { Row } = {}
	local function add(row: Row)
		table.insert(rows, row)
	end
	-- Keys need a keyboard. Without them there is nothing to tell apart.
	local hasKeys = UserInputService.KeyboardEnabled
	if hasKeys then
		add({ Key = "pins", Kind = "heading", Title = "First in the command bar", Detail = "" })
	end
	for index, line in pins do
		local shortcut: Automation.Shortcut = { Kind = "pin", Index = index }
		add({
			Key = nameOf(shortcut) :: string,
			Kind = "pin",
			Title = line,
			Detail = Shortcuts.Read(line).Detail,
			Aside = if hasKeys then `Ctrl {index}` else nil,
			Shortcut = shortcut,
		})
	end
	add({
		Key = "pin new",
		Kind = "new",
		Title = "Pin a line",
		Detail = "First in the command bar, one press runs it",
		Shortcut = { Kind = "pin" },
	})
	if hasKeys then
		add({ Key = "keys", Kind = "heading", Title = "On a key", Detail = "" })
		for _, entry in keys do
			local shortcut: Automation.Shortcut = { Kind = "key", Key = entry.Key }
			add({
				Key = nameOf(shortcut) :: string,
				Kind = "key",
				Title = entry.Line,
				Detail = Shortcuts.Read(entry.Line).Detail,
				Aside = string.gsub(entry.Key, "%+", " "),
				Shortcut = shortcut,
			})
		end
		add({
			Key = "key new",
			Kind = "new",
			Title = "Give a key a line",
			Detail = "Such as K for heal me",
			Shortcut = { Kind = "key" },
		})
	end
	return rows
end

--- How far the list goes up into the gap below the tabs when it begins with a heading, which has its own space above.
local HEADING_LIFT = 14

local function fillShortcut(scope: Scope.Scope, row: VirtualList.Row<Row>)
	local item = row.Item
	local function read<T>(get: (current: Row) -> T): State.State<T>
		return State.computed(scope, { item }, get)
	end
	local isHeading = read(function(current)
		return current.Kind == "heading"
	end)
	Label(scope, {
		Text = read(function(current)
			return current.Title
		end),
		Font = "SemiBold",
		Size = "Small",
		Color = "Secondary",
		Props = {
			Name = "Heading",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 12, 1, -10),
			Visible = isHeading,
			Parent = row.Button,
		},
	})
	local isNew = read(function(current)
		return current.Kind == "new"
	end)
	local content: Frame = New(scope, "Frame", {
		Name = "Shortcut",
		Size = UDim2.fromScale(1, 1),
		Visible = State.computed(scope, { isHeading }, function(is)
			return not is
		end),
		Parent = row.Button,
	}, {
		New(scope, "Frame", {
			Name = "Mark",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 14, 0.5, 0),
			Size = UDim2.fromOffset(16, 16),
			Visible = isNew,
		}, { Icon(scope, { Name = "Plus", Color = Theme.color("Accent") }) :: Instance }),
	})
	local lines: Frame = New(scope, "Frame", {
		Name = "Text",
		Size = State.computed(scope, { item }, function(current: Row)
			return UDim2.new(1, if current.Aside then -90 else 0, 1, 0)
		end),
		Parent = content,
	})
	Parts.Lines(scope, {
		Title = read(function(current)
			return current.Title
		end),
		TitleFont = "Medium",
		Detail = read(function(current)
			return current.Detail
		end),
		Left = State.computed(scope, { isNew }, function(new): number
			return if new then 42 else 12
		end),
		Parent = lines,
	})
	local hint = KeyHint(scope, {
		Key = read(function(current)
			return current.Aside or ""
		end),
	})
	New(scope, "Frame", {
		Name = "Key",
		Size = UDim2.new(1, -12, 1, 0),
		Visible = read(function(current)
			return current.Aside ~= nil
		end),
		Parent = content,
	}, { Shape.row(scope, 0, { HorizontalAlignment = Enum.HorizontalAlignment.Right }), hint :: Instance })
end

local function shortcutList(scope: Scope.Scope, area: Frame)
	local rows = State.computed(
		scope,
		{ Shortcuts.Pins, Shortcuts.Keys, Theme.Control },
		function(pins, keys): { Row }
			return readShortcuts(pins, keys)
		end
	)
	local function keyOf(row: Row): string
		return row.Key
	end
	local view = VirtualList(scope, {
		Items = rows,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = keyOf,
		Selected = State.computed(scope, { rows, Automation.Shortcut }, function(items, shortcut)
			return ListPage.IndexOf(items, nameOf(shortcut), keyOf)
		end),
		CreateRow = fillShortcut,
		OnActivated = function(row: Row)
			if row.Shortcut then
				Automation.Shortcut:set(row.Shortcut)
			end
		end,
		Props = if UserInputService.KeyboardEnabled
			then {
				Position = UDim2.fromOffset(0, -HEADING_LIFT),
				Size = UDim2.new(1, 0, 1, HEADING_LIFT),
				Parent = area,
			}
			else { Parent = area },
	})
	view.Cascade()
end

--- "In 5 min" or what keeps an event from running, and the colour that goes with it.
local function describeState(event: Automation.Event, now: number): (string, string)
	if event.IsRunning then
		return "Running", "Accent"
	elseif event.IsPaused then
		return "Paused", "Warning"
	elseif event.PausedHere then
		return "Paused", "Danger"
	elseif event.Next then
		local isFine = not event.Last or event.Last.Ok
		return `In {Words.left(event.Next, now)}`, if isFine then "Success" else "Warning"
	end
	return "Done", "Secondary"
end

local EMPTY: { [string]: { Icon: Icon.Name, Title: string, Text: string } } = {
	commands = {
		Icon = "Prompt",
		Title = "Make your own command",
		Text = "Put a few commands together under one name, such as night, storm and music as bossfight.",
	},
	events = {
		Icon = "Clock",
		Title = "Let things happen by themselves",
		Text = "Such as fireworks every hour, or a warning before a restart.",
	},
}

local function savedList(scope: Scope.Scope, context: Context.Context, kind: Kind, area: Frame)
	local query = Automation.GetQuery(kind)
	local draft = if kind == "commands" then Automation.Drafts.commands else Automation.Drafts.events
	local entries = State.computed(scope, { query.Data }, function(data): { any }
		return if not data then {} elseif kind == "commands" then data.Commands else data.Events
	end)
	local function keyOf(entry: any): string
		return if kind == "commands" then entry.Name else entry.Id
	end
	local colors: { any } = {}
	for _, name in { "Success", "Danger", "Warning", "Accent", "Secondary" } do
		table.insert(colors, Theme.color(name))
	end
	local view = VirtualList(scope, {
		Items = entries,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = keyOf,
		Selected = State.computed(scope, { entries, draft }, function(items, open)
			return ListPage.IndexOf(items, if open then open.Id else nil, keyOf)
		end),
		CreateRow = function(own, line)
			local item = line.Item
			Parts.Lines(own, {
				Title = State.computed(own, { item }, function(entry: any)
					return entry.Name
				end),
				TitleFont = if kind == "commands" then "MonoMedium" else nil,
				Detail = State.computed(own, { item }, function(entry: any): string
					if kind == "commands" then
						return if entry.Description ~= ""
							then entry.Description
							else Steps.Describe(entry.Steps)
					end
					local when = Automation.ReadWhen(entry.When)
					return if when then When.Describe(when) else ""
				end),
				Below = State.computed(own, { item, context.Now }, function(entry: any, now): string
					if kind == "commands" then
						return if entry.Off then "Can't run" else ""
					end
					return (describeState(entry, now))
				end),
				Dot = State.computed(
					own,
					{ item, context.Now, table.unpack(colors) },
					function(entry: any, now): Color3?
						if kind == "commands" then
							return if entry.Off then Theme.color("Warning"):get() else nil
						end
						local _, color = describeState(entry, now)
						return Theme.color(color):get()
					end
				),
				Parent = line.Button,
			})
		end,
		OnActivated = function(entry: any)
			task.spawn(Automation.Open, kind, entry, nil)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading },
			function(data, problem, loading): Status.Info?
				local what = if kind == "commands" then "your commands" else "the events"
				local waiting = Status.ofQuery(query, what, data, if data then nil else problem, loading)
				if waiting or #(if kind == "commands" then data.Commands else data.Events) > 0 then
					return waiting
				elseif not data.IsLoaded then
					return {
						Icon = "Warning",
						Title = "They can't be reached",
						Text = "Roblox doesn't answer about them right now. They are loaded when it does.",
					}
				end
				local empty = EMPTY[kind]
				return {
					Icon = empty.Icon,
					Title = empty.Title,
					Text = empty.Text,
					Action = {
						Label = if kind == "commands" then "New command" else "New event",
						OnActivated = function()
							task.spawn(Automation.New, kind, nil, nil)
						end,
					},
				}
			end
		),
		Parent = area,
	})
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	--- The chosen tab, or the first when the player can't use that.
	local tab = State.computed(
		scope,
		{ Automation.Tab, Automation.Tabs },
		function(chosen, tabs): Automation.Tab
			return if table.find(tabs, chosen) then chosen else tabs[1] or "shortcuts"
		end
	)

	local refreshing = scope:Child()
	local function refresh()
		local current = tab:get()
		if current ~= "shortcuts" then
			Automation.GetQuery(current :: Kind).Load()
			refreshing:Delay(REFRESH, refresh)
		elseif not Shortcuts.IsLoaded:get() then
			task.spawn(Shortcuts.Load)
			refreshing:Delay(REFRESH, refresh)
		end
	end
	local function start()
		refreshing:Clear()
		if context.Open:get() then
			refresh()
		end
	end
	scope:Add(context.Open:observe(start))
	scope:Add(tab:onChange(start))

	--- Each thing that is opened has its own table, so what is written in it stays while the list changes.
	local shown = State.computed(
		scope,
		{ tab, Automation.Shortcut, Automation.Drafts.commands, Automation.Drafts.events },
		function(current, shortcut, command, event): any?
			return if current == "shortcuts" then shortcut elseif current == "commands" then command else event
		end
	)
	local list = Split(scope, context, {
		Key = shown,
		Build = function(own, key: any, content)
			if key.Steps then
				Editor(own, context, key, content)
			else
				ShortcutDetails(own, context, key, content)
			end
		end,
		Placeholder = {
			Icon = "Bolt",
			Title = "Less to type",
			Text = "Keep the lines you use a lot, make commands of your own, and let things happen by themselves.",
		},
		Direction = function(from: any, to: any)
			if from.Index and to.Index then
				return if to.Index < from.Index then -1 else 1
			end
			return 1
		end,
		OnBack = function()
			local current = tab:get()
			if current == "shortcuts" then
				Automation.Shortcut:set(nil)
			else
				task.spawn(Automation.Close, current :: Kind, nil)
			end
		end,
		Parent = parent,
	})

	local add: TextButton
	add = IconButton(scope, {
		Icon = "Plus",
		Label = "New",
		OnActivated = function()
			task.spawn(Automation.New, tab:get() :: Kind, Measure.center(add), nil)
		end,
		Props = {
			Visible = State.computed(scope, { tab }, function(current)
				return current ~= "shortcuts"
			end),
		},
	}) :: TextButton
	Header(scope, context, {
		Title = "Automation",
		UnderClose = context.Narrow,
		Tools = { add },
		Props = { Parent = list },
	})

	-- The tabs change with the role, and somebody with only one has no use for them.
	local bars, lists = scope:Child(), scope:Child()
	local hasTabs = State.computed(scope, { Automation.Tabs }, function(tabs)
		return #tabs > 1
	end)
	local bar = State.computed(scope, { Automation.Tabs, context.Narrow }, function(tabs, narrow)
		return { Tabs = tabs, Stretch = narrow }
	end)
	scope:Add(bar:observe(function(layout)
		local tabs = layout.Tabs
		bars:Clear()
		if #tabs > 1 then
			local items: { Tabs.Item } = {}
			for index, id in tabs do
				items[index] = { Id = id, Label = LABELS[id] }
			end
			Tabs(bars, {
				Items = items,
				Selected = tab :: any,
				OnSelected = function(id)
					Automation.Tab:set(id :: any)
				end,
				-- Next to the details there is no room for even shares.
				Stretch = layout.Stretch,
				Props = ListPage.Field(bars, context, list),
			})
		end
	end))
	local above = State.computed(
		scope,
		{ hasTabs, Theme.Control, context.Top },
		function(has, height, top): number
			return top + (if has then height + 8 else 0)
		end
	)
	local area: Frame = New(scope, "Frame", {
		Name = "Area",
		Position = State.computed(scope, { above }, function(top)
			return UDim2.fromOffset(0, top)
		end),
		Size = State.computed(scope, { above }, function(top)
			return UDim2.new(1, 0, 1, -top)
		end),
		Parent = list,
	})
	scope:Add(tab:observe(function(current)
		lists:Clear()
		if current == "shortcuts" then
			shortcutList(lists, area)
		else
			savedList(lists, context, current :: Kind, area)
		end
	end))
end
