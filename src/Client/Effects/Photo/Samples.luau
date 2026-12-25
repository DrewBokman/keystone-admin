--!strict
--[[
	The looks to choose from, each as a small painted view: a sky with the sun, hills, and somebody in front of them. They
	are painted as strong as the look is set, so that one sees what one gets.
]]

local Client = script.Parent.Parent.Parent
local Filters = require(script.Parent.Filters)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local LensLook = require(script.Parent.Parent.Lens.Look)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

local WIDTH, HEIGHT, TEXT = 66, 44, 16
local SCENE = Filters.Scene

local function sample(
	scope: Scope.Scope,
	look: Filters.Look,
	order: number,
	selected: State.State<string>,
	strength: State.State<number>,
	height: number
): TextButton
	local isChosen = State.computed(scope, { selected }, function(id)
		return id == look.Id
	end)
	local function paint(color: Color3): State.State<Color3>
		return State.computed(scope, { strength }, function(much: number)
			return Filters.Paint(color, look, much)
		end)
	end
	local function spot(
		name: string,
		color: Color3,
		x: number,
		y: number,
		width: number,
		tall: number,
		isRound: boolean
	): Frame
		return New(scope, "Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromOffset(width, tall),
			BackgroundColor3 = paint(color),
			BackgroundTransparency = 0,
		}, if isRound then { Shape.corner(scope, "Round") } else nil)
	end
	local root: TextButton = New(scope, "TextButton", {
		Name = look.Id,
		LayoutOrder = order,
		Size = UDim2.fromOffset(WIDTH, height + TEXT + 6),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				selected:set(look.Id)
			end,
		},
	})
	local interaction = Interaction.watch(scope, root)
	local line = State.computed(
		scope,
		{ isChosen, Theme.color("Accent"), Theme.color("Line") },
		function(chosen, accent: Color3, rest: Color3): Color3
			return if chosen then accent else rest
		end
	)
	New(scope, "CanvasGroup", {
		Name = "View",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, height),
		BackgroundColor3 = LensLook.White,
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		New(scope, "UIGradient", {
			Rotation = 90,
			Color = State.computed(scope, { strength }, function(much: number)
				return Filters.Sky(look, much)
			end),
		}),
		New(scope, "UIScale", { Scale = interaction.Scale }),
		spot("Sun", SCENE.Sun, 0.78, 0.14, 9, 9, true),
		spot("Hill", SCENE.Hill, 0.2, 0.5, 52, 40, true),
		spot("Hill", SCENE.Hill, 0.86, 0.58, 46, 36, true),
		spot("Ground", SCENE.Ground, 0.5, 0.78, WIDTH, height, false),
		spot("Shirt", SCENE.Shirt, 0.45, 0.6, 12, height, false),
		spot("Head", SCENE.Skin, 0.45, 0.32, 10, 12, true),
	})
	New(scope, "Frame", {
		Name = "Line",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, height),
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		New(scope, "UIStroke", {
			Color = Motion.follow(scope, line, Motion.Hover),
			Thickness = State.computed(scope, { isChosen }, function(chosen)
				return if chosen then 2 else 1
			end),
		}),
	})
	Label(scope, {
		Text = look.Label,
		Size = "Tiny",
		Color = State.computed(
			scope,
			{ isChosen, Theme.color("Text"), Theme.color("Secondary") },
			function(chosen, lit: Color3, rest: Color3): Color3
				return if chosen then lit else rest
			end
		),
		Props = {
			Name = "Title",
			Position = UDim2.fromOffset(0, height + 6),
			Size = UDim2.new(1, 0, 0, TEXT),
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = root,
		},
	})
	return root
end

--- A row that scrolls sideways. IsLow is for a phone held sideways, which has less room.
return function(
	scope: Scope.Scope,
	selected: State.State<string>,
	strength: State.State<number>,
	isLow: boolean,
	props: New.Properties
): ScrollingFrame
	local height = if isLow then 34 else HEIGHT
	local items: { Instance } = { Shape.row(scope, 1) }
	for order, look in Filters.List do
		table.insert(items, sample(scope, look, order, selected, strength, height))
	end
	return New(scope, "ScrollingFrame", {
		Name = "Looks",
		Size = UDim2.new(1, 0, 0, height + TEXT + 6),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
	}, items, props)
end
