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
local Theme = require(Client.Theme)

export type Options = {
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

--- As wide as Props says and as high as its text. Pressing it is up to the caller.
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

	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, { Shape.column(scope, 0.5), Shape.fill(scope), Shape.padding(scope, 0.5, 0) })
	if options.Title then
		Label(scope, {
			Text = options.Title,
			Font = "SemiBold",
			Wrapped = true,
			Props = { Name = "Title", LayoutOrder = 1, Parent = words },
		})
	end
	Label(scope, {
		Text = options.Text,
		Color = if options.Title then "Secondary" else "Text",
		Wrapped = true,
		Props = { Name = "Text", LayoutOrder = 2, Parent = words },
	})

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
	New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = surface.Root,
	}, {
		Shape.padding(scope, 3, 3.5),
		Shape.row(scope, 2.5, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Mark", LayoutOrder = 1, Size = UDim2.fromOffset(16, LINE) }, {
			Icon(scope, {
				Name = ICONS[options.Kind] or ICONS.info,
				Color = color,
				Drawn = drawn.Value,
				Props = { Position = UDim2.fromOffset(0, (LINE - 16) / 2) },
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
