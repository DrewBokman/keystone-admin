--!strict
--- A line with a box to tick, a title, and something at the right. For lists of what a role can use, and of who can
--- use a command.

local Client = script.Parent.Parent.Parent.Parent
local Checkbox = require(Client.Components.Checkbox)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Name: string,
	Title: State.Can<string>,
	--- In a second line below the title.
	Detail: State.Can<string>?,
	Checked: State.State<boolean>,
	Disabled: State.Can<boolean>?,
	Aside: State.State<string>?,
	--- Whether what is at the right is something that isn't saved yet.
	IsNew: State.State<boolean>?,
	Dot: State.State<Color3>?,
	OnActivated: () -> (),
	Order: State.Can<number>?,
	Parent: Instance,
}

return function(scope: Scope.Scope, options: Options): TextButton
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local root: TextButton = New(scope, "TextButton", {
		Name = options.Name,
		LayoutOrder = options.Order,
		Size = State.computed(
			scope,
			{ Theme.Control, Theme.textSize("Body"), Theme.textSize("Small") },
			function(height, body, small)
				return UDim2.new(1, 0, 0, if options.Detail then body + small + 20 else height)
			end
		),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = options.OnActivated },
		Parent = options.Parent,
	}, { Shape.corner(scope, "Control") })
	Interaction.wash(scope, root)
	local color = State.computed(
		scope,
		{ disabled, Theme.color("Text"), Theme.color("Secondary") },
		function(off, normal, quiet): Color3
			return if off then quiet else normal
		end
	)
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 3,
		Size = UDim2.fromScale(0, 1),
	}, {
		Shape.fill(scope),
		Shape.column(scope, 0.25, { VerticalAlignment = Enum.VerticalAlignment.Center }),
		Label(scope, {
			Text = options.Title,
			Color = color,
			Font = "Medium",
			Props = {
				Name = "Title",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
			},
		}) :: Instance,
	})
	if options.Detail then
		Label(scope, {
			Text = options.Detail,
			Size = "Small",
			Color = "Secondary",
			Props = {
				Name = "Detail",
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = words,
			},
		})
	end
	local row: Frame = New(scope, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = root }, {
		Shape.padding(scope, 0, 2),
		Shape.row(scope, 2.5),
		Checkbox(scope, {
			Checked = options.Checked,
			Disabled = disabled,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		words,
	})
	if options.Dot then
		New(scope, "Frame", {
			Name = "Dot",
			LayoutOrder = 2,
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = options.Dot,
			BackgroundTransparency = 0,
			Parent = row,
		}, { Shape.corner(scope, "Round") })
	end
	if options.Aside then
		Label(scope, {
			Text = options.Aside,
			Size = "Small",
			Color = State.computed(
				scope,
				{ options.IsNew or State.value(false), Theme.color("Accent"), Theme.color("Secondary") },
				function(isNew, accent, rest): Color3
					return if isNew then accent else rest
				end
			),
			Props = { Name = "Aside", LayoutOrder = 4, Parent = row },
		})
	end
	return root
end
