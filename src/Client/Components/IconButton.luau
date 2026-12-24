--!strict
--[[
	A square button with only an icon. The label says what it does and names the instance.

		IconButton(scope, { Icon = "Close", Label = "Close", OnActivated = close })
]]

local Client = script.Parent.Parent
local Icon = require(script.Parent.Icon)
local Interaction = require(script.Parent.Interaction)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Icon: Icon.Name,
	--- What pressing it does, e.g. "Close".
	Label: string,
	--- Width and height of the icon. Defaults to 16.
	IconSize: number?,
	--- Degrees that the icon is turned by.
	Turn: State.State<number>?,
	--- Colour tokens at rest, and while hovered or pressed.
	Color: string?,
	LitColor: string?,
	--- Radius token. Defaults to "Control".
	Radius: string?,
	OnActivated: () -> (),
	Props: New.Properties?,
}

return Theme.component("IconButton", function(scope: Scope.Scope, options: Options): TextButton
	local radius = options.Radius or "Control"
	local root: TextButton = New(scope, "TextButton", {
		Name = options.Label,
		Size = State.computed(scope, { Theme.Control }, function(side)
			return UDim2.fromOffset(side, side)
		end),
		SelectionImageObject = Shape.selection(scope, radius),
		On = { Activated = options.OnActivated },
	}, { Shape.corner(scope, radius) }, options.Props)

	local interaction = Interaction.watch(scope, root)
	local color = State.computed(scope, {
		interaction.State,
		Theme.color(options.Color or "Secondary"),
		Theme.color(options.LitColor or "Text"),
	}, function(state, rest, lit)
		return if state == "rest" then rest else lit
	end)
	local opacity = Motion.fade(scope, 0, Motion.Hover)
	scope:Add(interaction.State:onChange(function(state)
		opacity:To(if state == "rest" then 0 elseif state == "hover" then 0.08 else 0.16)
	end))

	New(scope, "Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.color(options.LitColor or "Text"),
		BackgroundTransparency = State.computed(scope, { opacity.Value }, function(value)
			return 1 - value
		end),
		Parent = root,
	}, {
		Shape.corner(scope, radius),
		New(scope, "UIScale", { Scale = interaction.Scale }),
		Icon(scope, {
			Name = options.Icon,
			Size = options.IconSize,
			Color = Motion.follow(scope, color, Motion.Hover),
			Props = {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Rotation = options.Turn,
			},
		}) :: Instance,
	})
	return root
end)
