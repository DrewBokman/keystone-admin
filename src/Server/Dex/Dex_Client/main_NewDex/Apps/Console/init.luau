--!nonstrict
local IconButton = require(script.Parent.Parent.Components.IconButton)
local Label = require(script.Parent.Parent.Components.Label)
local New = require(script.Parent.Parent.Core.New)
local Row = require(script.Row)
local SegmentedControl = require(script.Parent.Parent.Components.SegmentedControl)
local State = require(script.Parent.Parent.Core.State)
local TextField = require(script.Parent.Parent.Components.TextField)
local Theme = require(script.Parent.Parent.Theme)
local Toolbar = require(script.Toolbar)
local VirtualList = require(script.Parent.Parent.Components.VirtualList)

local FOOTER = 8
local DETAIL = 96
local FILTERS = {
	{ Text = "Output", Short = "Out", Types = { Enum.MessageType.MessageOutput } },
	{ Text = "Info", Short = "Info", Types = { Enum.MessageType.MessageInfo } },
	{ Text = "Warn", Short = "Warn", Types = { Enum.MessageType.MessageWarning } },
	{ Text = "Error", Short = "Err", Types = { Enum.MessageType.MessageError } },
}

--- Returns what extensions can use
return function(scope, content: Frame, context)
	local logs = context.Logs
	local view, query, footer = State.value("Client"), State.value(""), State.value(FOOTER)
	local textSize = State.value(14)
	local selected = State.value(nil)
	local shown = State.value({})
	local top = State.value(Toolbar.ROW_HEIGHT + 10) -- Where the list starts, below the toolbar
	local filters = {}
	for _, filter in FILTERS do
		filters[filter.Types[1]] = State.value(true)
	end

	local function update()
		local needle, result = string.lower(query:get()), {}
		for _, entry in logs[view:get()]:get() do
			local isShown = not filters[entry.Type] or filters[entry.Type]:get()
			if isShown and (needle == "" or string.find(string.lower(entry.Text), needle, 1, true)) then
				table.insert(result, entry)
			end
		end
		shown:set(result)
	end
	for _, name in { "Client", "Server" } do
		scope:Add(logs[name]:onChange(function()
			if view:get() == name and context.Open:get() then
				update()
			end
		end))
	end
	scope:Add(context.Open:onChange(function(open)
		if open then
			update()
		end
	end))
	scope:Add(query:onChange(update))
	scope:Add(view:onChange(function()
		selected:set(nil)
		update()
	end))
	for _, filter in filters do
		scope:Add(filter:onChange(update))
	end
	update()

	local bar = New(scope, "Frame", {
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, Toolbar.ROW_HEIGHT),
		Parent = content,
	})
	local switch = SegmentedControl(scope, {
		Choices = { "Client", "Server" },
		Value = view,
		OnSelected = function(name)
			view:set(name)
		end,
		Props = { Size = UDim2.fromOffset(Toolbar.SWITCH_WIDTH, Toolbar.ROW_HEIGHT), Parent = bar },
	})
	local filterGroup = New(scope, "Frame", { Parent = bar })
	local filterButtons = {}
	for index, filter in FILTERS do
		local state = filters[filter.Types[1]]
		filterButtons[index] = IconButton(scope, {
			Active = state,
			OnActivated = function()
				state:set(not state:get())
			end,
			Props = { Text = filter.Text, Parent = filterGroup },
		})
	end
	local filterField = TextField(scope, {
		Clearable = true,
		Placeholder = "Filter",
		Text = query,
		Props = { Parent = bar },
	})
	local buttonGroup = New(scope, "Frame", { Parent = bar })
	local buttonsWidth = 104

	--- Places everything in the toolbar, on more rows when the window is narrow.
	local function layout()
		local parts, rows, compact = Toolbar.arrange(bar.AbsoluteSize.X, buttonsWidth)
		local function place(object: GuiObject, part, y: number, height: number)
			object.Position = UDim2.fromOffset(part.X, part.Row * Toolbar.ROW_PITCH + y)
			object.Size = UDim2.fromOffset(part.Width, height)
		end
		place(switch, parts.Switch, 0, Toolbar.ROW_HEIGHT)
		place(filterGroup, parts.Filters, 2, 24)
		local filterWidth = if compact then Toolbar.COMPACT_FILTER_WIDTH else Toolbar.FILTER_WIDTH
		for index, button in filterButtons do
			button.Position = UDim2.fromOffset((index - 1) * filterWidth, 0)
			button.Size = UDim2.fromOffset(filterWidth, 24)
			button.Text = if compact then FILTERS[index].Short else FILTERS[index].Text
		end
		place(filterField, parts.Field, 2, Theme.Control)
		place(buttonGroup, parts.Buttons, 2, 24)
		local height = rows * Toolbar.ROW_PITCH - (Toolbar.ROW_PITCH - Toolbar.ROW_HEIGHT)
		bar.Size = UDim2.new(1, -16, 0, height)
		top:set(height + 10)
	end
	scope:Connect(bar:GetPropertyChangedSignal("AbsoluteSize"), layout)
	layout()

	local function corner(text, offset, width, onActivated)
		return IconButton(scope, {
			OnActivated = onActivated,
			Props = {
				Position = UDim2.new(1, offset, 0, 0),
				Size = UDim2.fromOffset(width, 24),
				Text = text,
				Parent = buttonGroup,
			},
		})
	end
	corner("A-", -104, 26, function()
		textSize:set(math.max(10, textSize:get() - 1))
	end)
	corner("A+", -78, 26, function()
		textSize:set(math.min(28, textSize:get() + 1))
	end)
	corner("Clear", -50, 50, function()
		selected:set(nil)
		logs:Clear(view:get())
	end)
	local listArea = New(scope, "Frame", {
		BackgroundColor3 = Theme.color("Field"),
		BackgroundTransparency = 0,
		Parent = content,
	})
	scope:Add(State.computed(scope, { selected, footer, top }, function(entry, height, start)
		return { Start = start, Bottom = height + (if entry then DETAIL else 0) }
	end):observe(function(room)
		listArea.Position = UDim2.fromOffset(8, room.Start)
		listArea.Size = UDim2.new(1, -16, 1, -room.Start - room.Bottom)
	end))
	-- Row height depends on text size, so the list has to be rebuilt
	local listScope = scope:Child()
	scope:Add(textSize:observe(function(size)
		listScope:Clear()
		VirtualList(listScope, {
			Items = shown,
			RowHeight = size + 4,
			Follow = true,
			CreateRow = function(rowScope, item, container)
				Row(rowScope, item, container, {
					TextSize = size,
					Selected = selected,
					OnSelected = function(entry)
						selected:set(if selected:get() == entry then nil else entry)
					end,
				})
			end,
			Props = { Size = UDim2.fromScale(1, 1), Parent = listArea },
		})
	end))
	Label(scope, {
		Position = UDim2.fromOffset(0, 20),
		Size = UDim2.new(1, 0, 0, 20),
		Text = "Nothing to show",
		TextColor3 = Theme.color("TextDisabled"),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = State.computed(scope, { shown }, function(entries)
			return #entries == 0
		end),
		Parent = listArea,
	})

	-- Full message of the selected line, so it can be copied
	local detail = New(scope, "ScrollingFrame", {
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Position = State.computed(scope, { footer }, function(height)
			return UDim2.new(0, 8, 1, -height - DETAIL)
		end),
		ScrollBarImageColor3 = Theme.color("Border"),
		ScrollBarThickness = 6,
		Size = UDim2.new(1, -16, 0, DETAIL),
		Visible = State.computed(scope, { selected }, function(entry)
			return entry ~= nil
		end),
		Parent = content,
	})
	New(scope, "TextBox", {
		AutomaticSize = Enum.AutomaticSize.Y,
		Font = Enum.Font.Code,
		MultiLine = true,
		Position = UDim2.fromOffset(4, 6),
		Size = UDim2.new(1, -16, 0, 0),
		Text = State.computed(scope, { selected }, function(entry)
			return if entry then string.sub(entry.Message, 1, 16000) else ""
		end),
		TextColor3 = Theme.color("Text"),
		TextEditable = false,
		TextSize = Theme.Text.Body,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = detail,
	})

	return {
		Content = content,
		View = view,
		Footer = footer,
		--- Adds a button to the toolbar, left of the others.
		AddButton = function(text: string, width: number, onActivated: () -> ()): TextButton
			buttonsWidth += width + 4
			layout()
			return corner(text, -buttonsWidth, width, onActivated)
		end,
	}
end
