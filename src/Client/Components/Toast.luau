--!strict
--[[
	The look of one toast: a mark that draws itself, the words, and a line that shows the time
	left. Shell/Toasts.luau places it, moves it and takes it away. Actions are buttons under the words.

	An answer that can be undone has a button next to the words. Once that worked the toast says so: the button goes, the
	time starts again, and the mark turns into an arrow that swings back.
]]

local Client = script.Parent.Parent
local Button = require(script.Parent.Button)
local Each = require(Client.Core.Each)
local Icon = require(script.Parent.Icon)
local Label = require(script.Parent.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Surface = require(script.Parent.Surface)
local TextHeight = require(Client.Core.TextHeight)
local Theme = require(Client.Theme)

export type Options = {
	--- In pixels, so that the height of the text can be told.
	Width: State.State<number>,
	--- "success", "error", "warning" or "info".
	Kind: string,
	Title: string?,
	Text: string,
	--- How many times the message came.
	Count: State.State<number>,
	Actions: { { Label: string, OnActivated: () -> () } }?,
	Undo: Undo?,
	Props: New.Properties?,
}

--- For what can be undone: how far that is, "ready", "running" or "done", what the button does, and what takes the place
--- of the Kind and the Text once it is done.
export type Undo = {
	Phase: State.State<string>,
	Kind: State.State<string>,
	Text: State.State<string>,
	OnActivated: () -> (),
}

export type Toast = {
	Root: GuiObject,
	--- The line for the time left. Its width is set from 1 to 0, in scale.
	Time: Frame,
	--- The buttons of the Actions, and the one for undoing.
	Buttons: { GuiObject },
}

local ICONS: { [string]: Icon.Name } =
	{ success = "Check", error = "Error", warning = "Warning", info = "Info" }

--- Height of the first line of text, which the icon is centred on.
local LINE = 20
--- The mark starts drawing once the toast has mostly landed.
local DRAW: Motion.Preset = { Speed = 13, Bounce = 0, Delay = 0.1 }
--- One that takes the place of another draws right away.
local REDRAW: Motion.Preset = { Speed = 16, Bounce = 0 }

--- Width of the mark, and what is kept for the count, in steps of 4 pixels: the space around it and between the parts.
local MARK = 16
local COUNT = 28
local ABOVE, BESIDE, BETWEEN = 3, 3.5, 2.5
--- Pixels around the button for undoing, which is nearer to the edge than the words are.
local UNDO_MARGIN = 6
--- Its arrow goes round once while it is undone, and the mark swings back by this much afterwards.
local ROUND, SWING = -360, 200
local TURN: Motion.Preset = { Speed = 13, Bounce = 0.1 }
local SWING_BACK: Motion.Preset = { Speed = 13, Bounce = 0.38 }

--- What stands in front of the words.
type Look = { Icon: Icon.Name, Kind: string, IsUndone: boolean }

--- Fills the width of its parent, which has to be the Width given, and is as high as its text. Pressing it is up to
--- the caller.
return Theme.component("Toast", function(scope: Scope.Scope, options: Options): Toast
	local undo = options.Undo
	local kind: State.State<string> = if undo then undo.Kind else State.value(options.Kind)
	local phase: State.State<string> = if undo then undo.Phase else State.value("")
	local color = State.value(Theme.kind(kind:get()):get())
	local mark: Frame = New(scope, "Frame", {
		Name = "Mark",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(MARK, LINE),
	})
	Each(
		scope,
		State.computed(scope, { kind, phase }, function(name, now): { Look }
			local isUndone = now == "done" and name == "success"
			return {
				{
					Icon = if isUndone then "Undo" else ICONS[name] or ICONS.info,
					Kind = name,
					IsUndone = isUndone,
				},
			}
		end),
		function(look: Look)
			return `{look.Kind} {look.Icon}`
		end,
		function(entry)
			local look: Look = entry.Item:get()
			local tint = Theme.kind(look.Kind)
			entry.Scope:Add(tint:observe(function(value)
				color:set(value)
			end))
			local drawn = Motion.spring(entry.Scope, 0)
			drawn:To(1, if look.IsUndone then REDRAW else DRAW)
			local turn = Motion.spring(entry.Scope, if look.IsUndone then SWING else 0)
			turn:To(0, SWING_BACK)
			Icon(entry.Scope, {
				Name = look.Icon,
				Color = tint,
				Drawn = drawn.Value,
				Props = {
					Position = UDim2.fromOffset(0, (LINE - MARK) / 2),
					Rotation = turn.Value,
					Parent = mark,
				},
			})
			return nil
		end
	)

	local time: Frame = New(scope, "Frame", {
		Name = "Time",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.45,
	})
	local pop = Motion.spring(scope, 1, Motion.Pop)
	local count = Label(scope, {
		Text = State.computed(scope, { options.Count }, function(times)
			return `×{times}`
		end),
		Size = "Small",
		Color = "Secondary",
		Font = "SemiBold",
		Props = {
			Name = "Count",
			LayoutOrder = 3,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, LINE),
			Visible = State.computed(scope, { options.Count }, function(times)
				return times > 1
			end),
		},
	})
	New(scope, "UIScale", { Scale = pop.Value, Parent = count })
	scope:Add(options.Count:onChange(function()
		pop:Push(9)
	end))

	--- What the button for undoing takes from the words, with the space around it.
	local undoWidth = State.value(0)
	local wordsWidth = State.computed(
		scope,
		{ options.Width, options.Count, Theme.space(BESIDE), Theme.space(BETWEEN), undoWidth },
		function(width: number, times: number, beside: UDim, between: UDim, button: number)
			local counted = if times > 1 then COUNT + between.Offset else 0
			local right = if button > 0 then button + UNDO_MARGIN + between.Offset else beside.Offset
			return math.max(1, width - beside.Offset - right - MARK - between.Offset - counted)
		end
	)
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = State.computed(scope, { wordsWidth }, function(width)
			return UDim2.fromOffset(width, 0)
		end),
	}, { Shape.column(scope, 0.5), Shape.padding(scope, 0.5, 0) })
	local titleHeight: State.State<number> = State.value(0)
	if options.Title then
		local title = Label(scope, {
			Text = options.Title,
			Font = "SemiBold",
			Wrapped = true,
			Props = { Name = "Title", LayoutOrder = 1, Parent = words },
		})
		titleHeight = TextHeight(scope, title, wordsWidth)
	end
	local text = Label(scope, {
		Text = if undo then undo.Text else options.Text,
		Color = if options.Title then "Secondary" else "Text",
		Wrapped = true,
		Props = { Name = "Text", LayoutOrder = 2, Parent = words },
	})
	local textHeight = TextHeight(scope, text, wordsWidth)

	local buttons: { GuiObject } = {}
	for index, action in options.Actions or {} do
		table.insert(
			buttons,
			Button(scope, {
				Label = action.Label,
				OnActivated = action.OnActivated,
				-- Messages must not take the selection of a gamepad.
				Props = { Name = action.Label, LayoutOrder = index, Selectable = false },
			}) :: GuiObject
		)
	end
	local hasBelow = #buttons > 0
	if hasBelow then
		local below: Frame = New(scope, "Frame", {
			Name = "Below",
			LayoutOrder = 3,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = words,
		}, { Shape.padding(scope, 1.5, 0, 0, 0), Shape.row(scope, 2, { Wraps = true }) })
		for _, button in buttons do
			button.Parent = below
		end
	end

	local surface = Surface(scope, {
		Class = "TextButton",
		-- Windows are looked at for longer, so they keep their blur when there is too much.
		BlurRank = 0,
		Props = options.Props,
	})
	surface.Root.AutomaticSize = Enum.AutomaticSize.Y
	--- Pixels that the words are moved down by.
	local lower = State.value(0)
	-- The least that everything in it needs, see TextHeight.
	scope:Add(State.computed(scope, {
		titleHeight,
		textHeight,
		Theme.space(ABOVE),
		Theme.space(0.5),
		Theme.space(1.5),
		Theme.Control,
	}, function(title: number, body: number, above: UDim, gap: UDim, over: UDim, button: number)
		local least = body + 2 * above.Offset + 2 * gap.Offset
		if title > 0 then
			least += title + gap.Offset
		end
		if hasBelow then
			least += gap.Offset + over.Offset + button
		end
		-- In the middle when the button for undoing is higher than the words.
		-- It stays as high once the button has gone, so that nothing jumps.
		local tall = if undo then math.max(least, button + 2 * UNDO_MARGIN) else least
		lower:set((tall - least) / 2)
		return tall
	end):observe(function(least: number)
		surface.Root.Size = UDim2.new(1, 0, 0, least)
	end))
	New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = State.computed(scope, { lower }, function(pixels)
			return UDim2.fromOffset(0, pixels)
		end),
		Size = UDim2.fromScale(1, 0),
		Parent = surface.Root,
	}, {
		Shape.padding(scope, ABOVE, BESIDE),
		Shape.row(scope, BETWEEN, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		mark,
		words,
		count :: Instance,
	})
	New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = State.computed(scope, { Theme.radius("Surface") }, function(radius: UDim)
			return UDim2.new(1, -radius.Offset * 2, 0, 2)
		end),
		Parent = surface.Body,
	}, { time })
	if undo then
		local own = scope:Child()
		local turn = Motion.spring(own, 0, TURN)
		local shown = Motion.spring(own, 1)
		local button: TextButton
		button = Button(own, {
			Label = "Undo",
			Icon = "Undo",
			Turn = turn.Value,
			Disabled = State.computed(own, { phase }, function(now)
				return now ~= "ready"
			end),
			OnActivated = undo.OnActivated,
			Props = {
				Name = "Undo",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -UNDO_MARGIN, 0.5, 0),
				Selectable = false,
				Parent = surface.Root,
			},
		}) :: TextButton
		New(own, "UIScale", {
			Scale = State.computed(own, { shown.Value }, function(value)
				return math.max(0.05, value)
			end),
			Parent = button,
		})
		table.insert(buttons, button)
		local function measure()
			undoWidth:set(if phase:get() == "done" then 0 else math.ceil(Measure.size(button).X))
		end
		own:Connect(button:GetPropertyChangedSignal("AbsoluteSize"), measure)
		own:Add(phase:observe(function(now)
			if now == "running" then
				turn:To(ROUND)
			elseif now == "done" then
				undoWidth:set(0)
				shown:To(0, Motion.Close, function()
					own:Destroy()
				end)
			end
		end))
		measure()
	end
	return { Root = surface.Root, Time = time, Buttons = buttons }
end, { "Root", "Time" })
