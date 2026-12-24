--!strict
--[[
	A single line of text input, bound to a state both ways.

		local query = State.value("")
		local field = TextField(scope, { Text = query, Placeholder = "Search players", Icon = "Search" })
		field.Box:CaptureFocus()

	OnSubmit runs for Enter and OnCancel for Escape. Both leave the field unfocused. ComboField adds common
	values to choose from.
]]

local Client = script.Parent.Parent
local Icon = require(script.Parent.Icon)
local IconButton = require(script.Parent.IconButton)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Text: State.State<string>,
	Placeholder: string,
	Icon: Icon.Name?,
	--- Bytes allowed. Longer text is cut.
	MaxLength: number?,
	--- What was typed can't be used, which the outline shows.
	Invalid: State.State<boolean>?,
	--- A button that is always at the right end. The one that clears the text is then only there while someone
	--- types, so that a form full of fields stays calm.
	End: GuiObject?,
	OnSubmit: ((text: string) -> ())?,
	OnCancel: (() -> ())?,
	Props: New.Properties?,
}

export type TextField = {
	Root: GuiObject,
	--- For focus and the cursor position.
	Box: TextBox,
}

local ICON_SPACE = 28
--- How much lower than the field the button at its end is.
local END_MARGIN = 4
--- What the button at the end takes besides, up to the padding.
local END_SPACE = 14
--- Pressing the button that clears the text takes the focus first. It has to stay until it is let go.
local CLEAR_SECONDS = 0.4

--- Fills the width it is given unless Props has a Size.
return Theme.component("TextField", function(scope: Scope.Scope, options: Options): TextField
	local text = options.Text
	local focused = State.value(false)
	local inset = if options.Icon then ICON_SPACE else 0
	local ending = options.End
	--- Whether the text can be cleared, if there is any.
	local clearable = State.value(ending == nil)
	local leaving = scope:Child()
	if ending then
		scope:Add(focused:onChange(function(isFocused)
			leaving:Clear()
			if isFocused then
				clearable:set(true)
			else
				leaving:Delay(CLEAR_SECONDS, function()
					clearable:set(false)
				end)
			end
		end))
	end

	local box: TextBox
	box = New(scope, "TextBox", {
		Name = "Input",
		Size = UDim2.new(1, -inset, 1, 0),
		Position = UDim2.fromOffset(inset, 0),
		PlaceholderText = options.Placeholder,
		PlaceholderColor3 = Theme.color("Secondary"),
		Text = text,
		TextColor3 = Theme.color("Text"),
		TextSize = Theme.textSize("Body"),
		FontFace = Theme.font("Regular"),
		ClipsDescendants = true,
		SelectionImageObject = Shape.selection(scope, "Chip"),
		On = {
			Focused = function()
				focused:set(true)
			end,
			FocusLost = function(submitted: boolean, input: InputObject?)
				focused:set(false)
				if submitted and options.OnSubmit then
					options.OnSubmit(box.Text)
				elseif input and input.KeyCode == Enum.KeyCode.Escape and options.OnCancel then
					options.OnCancel()
				end
			end,
		},
		Changed = {
			Text = function()
				local longest = options.MaxLength
				if longest and #box.Text > longest then
					-- utf8.offset keeps a character that straddles the limit from being halved.
					local cut = utf8.offset(box.Text, 0, longest + 1) or longest + 1
					box.Text = string.sub(box.Text, 1, cut - 1)
				else
					text:set(box.Text)
				end
			end,
		},
	})

	local line = State.computed(scope, {
		focused,
		options.Invalid or State.value(false),
		Theme.color("Accent"),
		Theme.color("Danger"),
		Theme.color("Line"),
	}, function(active: boolean, invalid: boolean, accent: Color3, danger: Color3, rest: Color3)
		return if invalid then danger elseif active then accent else rest
	end)
	local canClear = State.computed(scope, { text, clearable }, function(value, allowed)
		return allowed and value ~= ""
	end)
	--- Pixels that the button at the end takes from the text.
	local ended = State.computed(scope, { Theme.Control }, function(height)
		return if ending then height - END_SPACE else 0
	end)
	local clearSide = State.computed(scope, { Theme.Control }, function(height)
		return height - 8
	end)

	local root: Frame = New(scope, "Frame", {
		Name = "TextField",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		Shape.padding(scope, 0, 3),
		New(scope, "Frame", {
			Name = "Content",
			Size = State.computed(scope, { clearSide, canClear, ended }, function(side, filled, taken)
				return UDim2.new(1, -taken - (if filled then side else 0), 1, 0)
			end),
		}, { box }),
		IconButton(scope, {
			Icon = "Close",
			Label = "Clear",
			OnActivated = function()
				text:set("")
				box:CaptureFocus()
			end,
			Props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = State.computed(scope, { ended }, function(taken)
					return UDim2.new(1, if ending then -taken else 8, 0.5, 0)
				end),
				Size = State.computed(scope, { clearSide }, function(side)
					return UDim2.fromOffset(side, side)
				end),
				Visible = canClear,
				-- The keys it would be reached with belong to the text.
				Selectable = false,
			},
		}) :: Instance,
	}, options.Props)
	if ending then
		ending.AnchorPoint = Vector2.new(1, 0.5)
		ending.Position = UDim2.new(1, END_SPACE - END_MARGIN, 0.5, 0)
		scope:Add(Theme.Control:observe(function(height)
			ending.Size = UDim2.fromOffset(height - END_MARGIN, height - END_MARGIN)
		end))
		ending.Parent = root
	end
	if options.Icon then
		Icon(scope, {
			Name = options.Icon,
			Props = {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Parent = root,
			},
		})
	end
	return { Root = root, Box = box }
end, { "Root", "Box" })
