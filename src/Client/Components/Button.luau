--!strict
--[[
	A button with a label.

		Button(scope, {
			Label = "Ban",
			Variant = "danger",
			Disabled = busy,
			OnActivated = function() ... end,
			Props = { LayoutOrder = 2, Parent = row },
		})

	Variants: "primary" for the one main action of a view, "danger" when that action is hard to
	undo, "secondary" (default) for the others, and "ghost" for quiet ones in a toolbar or row.

	As wide as its label unless Props gives it a Size.
]]

local Client = script.Parent.Parent
local Icon = require(script.Parent.Icon)
local Interaction = require(script.Parent.Interaction)
local Label = require(script.Parent.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Variant = "primary" | "secondary" | "ghost" | "danger"

export type Options = {
	Label: State.Can<string>,
	Variant: Variant?,
	Icon: Icon.Name?,
	--- Degrees that the icon is turned by.
	Turn: State.State<number>?,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	OnActivated: () -> (),
	Props: New.Properties?,
}

--- Colour tokens. Hovering mixes in some of the label's colour unless there is one for it.
type Look = { Text: string, Rest: string, Hover: string?, Pressed: string?, Outlined: boolean? }

local LOOKS: { [string]: Look } = {
	primary = { Text = "OnPrimary", Rest = "Primary" },
	danger = { Text = "OnDanger", Rest = "Danger" },
	secondary = { Text = "Text", Rest = "Raised", Hover = "Hover", Pressed = "Pressed", Outlined = true },
	ghost = { Text = "Secondary", Rest = "Base" },
}

--- What goes inside, drawn twice: once visibly, and once to give the button its width.
local function content(
	scope: Scope.Scope,
	options: Options,
	color: State.State<Color3>,
	properties: New.Properties
): Frame
	local children: { Instance } = {
		Shape.padding(scope, 0, 3.5),
		Shape.row(scope, 1.5, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		Label(scope, { Text = options.Label, Color = color, Font = "SemiBold", Props = { LayoutOrder = 2 } }),
	}
	if options.Icon then
		table.insert(
			children,
			Icon(scope, {
				Name = options.Icon,
				Color = color,
				Props = { LayoutOrder = 1, Rotation = options.Turn },
			}) :: Instance
		)
	end
	return New(scope, "Frame", nil, children, properties)
end

return Theme.component("Button", function(scope: Scope.Scope, options: Options): TextButton
	local look = LOOKS[options.Variant or "secondary"]
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local quiet = options.Variant == "ghost"
	local sized = options.Props ~= nil and options.Props.Size ~= nil

	local root: TextButton = New(scope, "TextButton", {
		Name = "Button",
		AutomaticSize = if sized then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(0, height)
		end),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = options.OnActivated },
	}, nil, options.Props)

	local interaction = Interaction.watch(scope, root)
	local textColor = State.computed(
		scope,
		{ disabled, interaction.State, Theme.color(look.Text), Theme.color("Text"), Theme.color("Faint") },
		function(off, state, normal, lit, faint)
			return if off then faint elseif quiet and state ~= "rest" then lit else normal
		end
	)
	local fill = State.computed(scope, {
		disabled,
		interaction.State,
		Theme.color(look.Rest),
		Theme.color(look.Hover or look.Text),
		Theme.color(look.Pressed or look.Text),
		Theme.color("Raised"),
		Theme.color("Hover"),
		Theme.color("Pressed"),
	}, function(off, state, rest, hover, pressed, raised, washHover, washPressed)
		if off then
			return if quiet then washHover else raised
		elseif quiet then
			return if state == "pressed" then washPressed else washHover
		elseif state == "hover" then
			return if look.Hover then hover else rest:Lerp(hover, 0.1)
		elseif state == "pressed" then
			return if look.Pressed then pressed else rest:Lerp(pressed, 0.2)
		end
		return rest
	end)
	--- Quiet buttons only have a background while something is happening to them.
	local opacity = Motion.fade(scope, if quiet then 0 else 1, Motion.Hover)
	if quiet then
		scope:Add(interaction.State:onChange(function(state)
			opacity:To(if state == "rest" then 0 else 1)
		end))
	end

	local face = content(scope, options, Motion.follow(scope, textColor, Motion.Hover), {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = State.computed(scope, { opacity.Value }, function(value)
			return 1 - value
		end),
		Parent = root,
	})
	Shape.corner(scope, "Control").Parent = face
	if look.Outlined then
		Shape.stroke(scope).Parent = face
	end
	New(scope, "UIScale", { Scale = interaction.Scale, Parent = face })

	if not sized then
		-- The face shrinks when pressed. This doesn't, so nothing next to the button moves.
		local size = content(scope, { Label = options.Label, OnActivated = options.OnActivated }, textColor, {
			Name = "Width",
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			Parent = root,
		})
		local label = size:FindFirstChildOfClass("TextLabel") :: TextLabel
		label.TextTransparency = 1
		if options.Icon then
			New(scope, "Frame", { Size = UDim2.fromOffset(16, 16), Parent = size })
		end
	end
	return root
end)
