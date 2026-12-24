--!strict
--[[
	A single line of text input, bound to a state both ways.

		local query = State.value("")
		local field = TextField(scope, { Text = query, Placeholder = "Search players", Icon = "Search" })
		field.Box:CaptureFocus()

	OnSubmit runs for Enter and OnCancel for Escape. Both leave the field unfocused.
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

--- Fills the width it is given unless Props has a Size.
return Theme.component("TextField", function(scope: Scope.Scope, options: Options): TextField
	local text = options.Text
	local focused = State.value(false)
	local inset = if options.Icon then ICON_SPACE else 0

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

	local line = State.computed(
		scope,
		{ focused, Theme.color("Accent"), Theme.color("Line") },
		function(active: boolean, accent: Color3, rest: Color3)
			return if active then accent else rest
		end
	)
	local hasText = State.computed(scope, { text }, function(value)
		return value ~= ""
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
			Size = State.computed(scope, { clearSide, hasText }, function(side, filled)
				return UDim2.new(1, if filled then -side else 0, 1, 0)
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
				Position = UDim2.new(1, 8, 0.5, 0),
				Size = State.computed(scope, { clearSide }, function(side)
					return UDim2.fromOffset(side, side)
				end),
				Visible = hasText,
				-- The keys it would be reached with belong to the text.
				Selectable = false,
			},
		}) :: Instance,
	}, options.Props)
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
