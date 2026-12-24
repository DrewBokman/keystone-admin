--!strict
--[[
	The look of one toast: a mark that draws itself, the words, and a line that shows the time
	left. Shell/Toasts.luau places it, moves it and takes it away. Actions are buttons under the words.
]]

local Client = script.Parent.Parent
local Button = require(script.Parent.Button)
local Icon = require(script.Parent.Icon)
local Label = require(script.Parent.Label)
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
	Props: New.Properties?,
}

export type Toast = {
	Root: GuiObject,
	--- The line for the time left. Its width is set from 1 to 0, in scale.
	Time: Frame,
	--- The buttons of the Actions.
	Buttons: { GuiObject },
}

local ICONS: { [string]: Icon.Name } =
	{ success = "Check", error = "Error", warning = "Warning", info = "Info" }

--- Height of the first line of text, which the icon is centred on.
local LINE = 20
--- The mark starts drawing once the toast has mostly landed.
local DRAW: Motion.Preset = { Speed = 13, Bounce = 0, Delay = 0.1 }

--- Width of the mark, and what is kept for the count, in steps of 4 pixels: the space around it and between the parts.
local MARK = 16
local COUNT = 28
local ABOVE, BESIDE, BETWEEN = 3, 3.5, 2.5

--- Fills the width of its parent, which has to be the Width given, and is as high as its text. Pressing it is up to
--- the caller.
return Theme.component("Toast", function(scope: Scope.Scope, options: Options): Toast
	local color = Theme.kind(options.Kind)
	local drawn = Motion.spring(scope, 0)
	drawn:To(1, DRAW)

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

	local wordsWidth = State.computed(
		scope,
		{ options.Width, options.Count, Theme.space(BESIDE), Theme.space(BETWEEN) },
		function(width: number, times: number, beside: UDim, between: UDim)
			local counted = if times > 1 then COUNT + between.Offset else 0
			return math.max(1, width - 2 * beside.Offset - MARK - between.Offset - counted)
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
		Text = options.Text,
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
	if #buttons > 0 then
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
	-- The least that everything in it needs, see TextHeight.
	scope:Add(
		State.computed(
			scope,
			{ titleHeight, textHeight, Theme.space(ABOVE), Theme.space(0.5), Theme.space(1.5), Theme.Control },
			function(title: number, body: number, above: UDim, gap: UDim, over: UDim, button: number)
				local least = body + 2 * above.Offset + 2 * gap.Offset
				if title > 0 then
					least += title + gap.Offset
				end
				if #buttons > 0 then
					least += gap.Offset + over.Offset + button
				end
				return least
			end
		):observe(function(least: number)
			surface.Root.Size = UDim2.new(1, 0, 0, least)
		end)
	)
	New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = surface.Root,
	}, {
		Shape.padding(scope, ABOVE, BESIDE),
		Shape.row(scope, BETWEEN, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Mark", LayoutOrder = 1, Size = UDim2.fromOffset(MARK, LINE) }, {
			Icon(scope, {
				Name = ICONS[options.Kind] or ICONS.info,
				Color = color,
				Drawn = drawn.Value,
				Props = { Position = UDim2.fromOffset(0, (LINE - MARK) / 2) },
			}) :: Instance,
		}),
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
	return { Root = surface.Root, Time = time, Buttons = buttons }
end, { "Root", "Time" })
