--!strict
--[[
	A row of choices of which one is selected, for switching views or filters.

		Tabs(scope, {
			Items = { { Id = "all", Label = "All" }, { Id = "staff", Label = "Staff" } },
			Selected = filter,      -- a state of the caller, which decides
			OnSelected = function(id) filter:set(id) end,
		})

	Scrolls sideways when the choices don't fit. With Stretch they share the full width.
]]

local Client = script.Parent.Parent
local Interaction = require(script.Parent.Interaction)
local Marker = require(script.Parent.Marker)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Item = { Id: string, Label: string }

export type Options = {
	Items: { Item },
	--- Id of the selected one.
	Selected: State.State<string>,
	--- The player chose another.
	OnSelected: (id: string) -> (),
	Stretch: boolean?,
	Props: New.Properties?,
}

return Theme.component("Tabs", function(scope: Scope.Scope, options: Options): ScrollingFrame
	local stretch = options.Stretch == true
	local buttons: { [string]: TextButton } = {}
	local range: State.State<Marker.Range?> = State.value(nil :: Marker.Range?)

	local row: Frame = New(scope, "Frame", {
		Name = "Items",
		AutomaticSize = if stretch then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
		Size = UDim2.fromScale(if stretch then 1 else 0, 1),
		ZIndex = 2,
	}, { Shape.row(scope, 0) })
	local root: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Tabs",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		ScrollBarThickness = 0,
		AutomaticCanvasSize = if stretch then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, {
		Marker(scope, {
			Range = range,
			Axis = "X",
			Props = { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(0, 0, 1, -4) },
		}) :: Instance,
		row,
	}, options.Props)

	local function mark(instantly: boolean?)
		local button = buttons[options.Selected:get()]
		if button then
			local scale = Measure.scale(row)
			local x = (button.AbsolutePosition.X - row.AbsolutePosition.X) / scale
			range:set({ Start = x, Size = Measure.size(button).X, Instantly = instantly })
			local view = root.AbsoluteWindowSize.X / scale
			local left = root.CanvasPosition.X
			if x < left or x + Measure.size(button).X > left + view then
				root.CanvasPosition = Vector2.new(math.max(0, x - view / 4), 0)
			end
		else
			range:set(nil)
		end
	end

	for index, item in options.Items do
		local button: TextButton = New(scope, "TextButton", {
			Name = item.Id,
			LayoutOrder = index,
			AutomaticSize = if stretch then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
			Size = UDim2.fromScale(if stretch then 1 / #options.Items else 0, 1),
			Text = item.Label,
			FontFace = Theme.font("Medium"),
			TextSize = Theme.textSize("Body"),
			TextTruncate = if stretch then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None,
			TextXAlignment = Enum.TextXAlignment.Center,
			SelectionImageObject = Shape.selection(scope, "Control"),
			On = {
				Activated = function()
					if item.Id ~= options.Selected:get() then
						options.OnSelected(item.Id)
					end
				end,
			},
			Changed = {
				-- The text's width is only known once it has been laid out.
				AbsoluteSize = function()
					mark(true)
				end,
			},
			Parent = row,
		}, { Shape.padding(scope, 0, 3) })
		buttons[item.Id] = button

		local interaction = Interaction.watch(scope, button)
		local color = State.computed(
			scope,
			{ interaction.State, options.Selected, Theme.color("Text"), Theme.color("Secondary") },
			function(state, selected, lit, rest)
				return if state ~= "rest" or selected == item.Id then lit else rest
			end
		)
		scope:Add(Motion.follow(scope, color, Motion.Hover):observe(function(current)
			button.TextColor3 = current
		end))
	end
	mark(true)
	scope:Add(options.Selected:onChange(function()
		mark()
	end))
	return root
end)
