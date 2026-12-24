--!strict
--[[
	The card at the top of the page with the headline, and a button beside it that always opens the overview. What
	pressing the card opens is up to the caller: whoever needs a look comes first.
]]

local Client = script.Parent.Parent.Parent.Parent
local Headline = require(script.Parent.Headline)
local Icon = require(Client.Components.Icon)
local IconButton = require(Client.Components.IconButton)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Skeleton = require(Client.Components.Skeleton)
local State = require(Client.Core.State)
local Swap = require(Client.Components.Swap)
local Theme = require(Client.Theme)

export type Options = {
	--- Nil while it loads.
	Headline: State.State<Headline.Headline?>,
	--- Whether the overview is beside it.
	Selected: State.State<boolean>,
	OnActivated: () -> (),
	OnOverview: () -> (),
	--- Those of both together.
	Props: New.Properties,
}

local Summary = {}

--- How much of the warning colour the card has while somebody should do something.
local TINT = 0.14

--- The button for the overview, as high as the card.
local function overviewButton(scope: Scope.Scope, options: Options): TextButton
	local button = IconButton(scope, {
		Icon = "Gear",
		Label = "Overview",
		OnActivated = options.OnOverview,
		Props = {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = State.computed(scope, { Theme.Control }, function(side)
				return UDim2.new(0, side, 1, 0)
			end),
		},
	})
	local mark: Frame = New(scope, "Frame", {
		Name = "Selected",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		BackgroundColor3 = Theme.color("Selected"),
		BackgroundTransparency = State.computed(scope, { options.Selected }, function(isSelected)
			return if isSelected then 0 else 1
		end),
		Parent = button,
	}, { Shape.corner(scope, "Control") })
	mark.Interactable = false
	return button
end

function Summary.Create(scope: Scope.Scope, options: Options): Frame
	local holder: Frame = New(scope, "Frame", { Name = "Top" }, nil, options.Props)
	overviewButton(scope, options).Parent = holder
	local root: TextButton = New(scope, "TextButton", {
		Name = "Summary",
		Size = State.computed(scope, { Theme.Control }, function(side)
			return UDim2.new(1, -side - 6, 1, 0)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = options.OnActivated },
		Parent = holder,
	})
	local interaction = Interaction.watch(scope, root)
	local urgent = State.computed(scope, { options.Headline }, function(headline: Headline.Headline?)
		return headline ~= nil and headline.IsUrgent
	end)
	local fill = State.computed(scope, {
		urgent,
		interaction.State,
		Theme.color("Warning"),
		Theme.color("Raised"),
		Theme.color("Hover"),
	}, function(isUrgent, state, warning, rest, hover): Color3
		local color = if state == "rest" then rest else hover
		return if isUrgent then color:Lerp(warning, TINT) else color
	end)
	local line = State.computed(
		scope,
		{ urgent, Theme.color("Warning"), Theme.color("Line") },
		function(isUrgent, warning, rest): Color3
			return if isUrgent then warning else rest
		end
	)
	local face: Frame = New(scope, "Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		ClipsDescendants = true,
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		New(scope, "UIScale", { Scale = interaction.Scale }),
	})
	Swap(scope, {
		-- A number that goes up doesn't make it another headline.
		Key = State.computed(scope, { options.Headline }, function(headline: Headline.Headline?)
			return if headline then headline.Icon .. headline.Color else ""
		end),
		Distance = 6,
		Build = function(own, key, parent)
			local shown = options.Headline:get()
			if not shown then
				New(own, "Frame", { Name = "Loading", Size = UDim2.fromScale(1, 1), Parent = parent }, {
					Shape.padding(own, 0, 3.5),
					Shape.column(own, 2, { VerticalAlignment = Enum.VerticalAlignment.Center }),
					Skeleton(own, { Props = { Size = UDim2.new(0.5, 0, 0, 12) } }) :: Instance,
					Skeleton(own, { Props = { Size = UDim2.new(0.8, 0, 0, 10) } }) :: Instance,
				})
				return
			end
			--- Stays readable while it leaves for another one.
			local last = shown
			local current = State.computed(own, { options.Headline }, function(headline: Headline.Headline?)
				if headline and headline.Icon .. headline.Color == key then
					last = headline
				end
				return last
			end)
			New(own, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = parent }, {
				Shape.padding(own, 0, 3.5),
				Shape.row(own, 3),
				Icon(own, {
					Name = shown.Icon,
					Size = 20,
					Color = Theme.color(shown.Color),
					Props = { LayoutOrder = 1 },
				}) :: Instance,
				New(own, "Frame", { Name = "Words", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) }, {
					Shape.fill(own),
					Shape.column(own, 0, { VerticalAlignment = Enum.VerticalAlignment.Center }),
					Label(own, {
						Text = State.computed(own, { current }, function(headline)
							return headline.Title
						end),
						Font = "SemiBold",
						Props = {
							Name = "Title",
							LayoutOrder = 1,
							AutomaticSize = Enum.AutomaticSize.Y,
							Size = UDim2.fromScale(1, 0),
						},
					}) :: Instance,
					Label(own, {
						Text = State.computed(own, { current }, function(headline)
							return headline.Text
						end),
						Size = "Small",
						Color = "Secondary",
						Props = {
							Name = "Text",
							LayoutOrder = 2,
							AutomaticSize = Enum.AutomaticSize.Y,
							Size = UDim2.fromScale(1, 0),
						},
					}) :: Instance,
				}),
				Icon(own, { Name = "ChevronRight", Size = 12, Props = { LayoutOrder = 3 } }) :: Instance,
			})
		end,
		Props = { Parent = face },
	})
	return holder
end

return Summary
