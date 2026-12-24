--!strict
--[[
	A few values of which one is chosen, as pills that wrap onto more lines when they don't fit.

		Choices(scope, {
			Items = { { Id = "1h", Label = "1 hour" }, { Id = "perm", Label = "Forever" } },
			Selected = duration,
			OnSelected = function(id) duration:set(id) end,
		})

	Items can be a state, for values that are searched. For switching views use Tabs.
]]

local Client = script.Parent.Parent
local Each = require(Client.Core.Each)
local Interaction = require(script.Parent.Interaction)
local Label = require(script.Parent.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Item = {
	Id: string,
	Label: string,
	--- A role's or team's colour.
	Dot: Color3?,
}

export type Options = {
	Items: State.Can<{ Item }>,
	--- Id of the chosen one. Anything else means that none is.
	Selected: State.State<string>?,
	--- The chosen ones, for a list of which several can be.
	Several: State.State<{ string }>?,
	--- From is the middle of what was pressed, on the screen.
	OnSelected: (id: string, from: Vector2) -> (),
	Props: New.Properties?,
}

local function pill(scope: Scope.Scope, entry: Each.Entry<Item>, options: Options): TextButton
	local id = entry.Item:get().Id
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = id,
		LayoutOrder = entry.Index,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(0, height)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				options.OnSelected(id, Measure.center(root))
			end,
		},
	})
	local interaction = Interaction.watch(scope, root)
	local source: State.State<any> = options.Several or options.Selected :: any
	local chosen = State.computed(scope, { source }, function(selected): boolean
		return if type(selected) == "table" then table.find(selected, id) ~= nil else selected == id
	end)
	local fill = State.computed(scope, {
		chosen,
		interaction.State,
		Theme.color("Selected"),
		Theme.color("Raised"),
		Theme.color("Hover"),
	}, function(isChosen, state, selected, rest, hover): Color3
		return if isChosen then selected elseif state == "rest" then rest else hover
	end)
	local line = State.computed(
		scope,
		{ chosen, Theme.color("Accent"), Theme.color("Line") },
		function(isChosen, accent, rest): Color3
			return if isChosen then accent else rest
		end
	)
	local pop = Motion.spring(scope, 1, Motion.Pop)
	scope:Add(chosen:onChange(function(isChosen)
		if isChosen then
			pop:Push(1.6)
		end
	end))

	local dot = entry.Item:get().Dot
	local label = State.computed(scope, { entry.Item }, function(item: Item)
		return item.Label
	end)
	local function content(properties: New.Properties, transparency: number): Frame
		return New(scope, "Frame", nil, {
			Shape.padding(scope, 0, 3),
			Shape.row(scope, 1.5, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
			New(scope, "Frame", {
				Name = "Dot",
				LayoutOrder = 1,
				Size = UDim2.fromOffset(8, 8),
				Visible = dot ~= nil,
				BackgroundColor3 = dot,
				BackgroundTransparency = transparency,
			}, { Shape.corner(scope, "Round") }),
			Label(scope, {
				Text = label,
				Font = "Medium",
				Size = "Small",
				Props = { LayoutOrder = 2, TextTransparency = transparency },
			}) :: Instance,
		}, properties)
	end
	-- Gives the button its width. The face over it squashes without moving the neighbours.
	content({
		Name = "Width",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Parent = root,
	}, 1)
	local face = content({
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = root,
	}, 0)
	Shape.corner(scope, "Control").Parent = face
	Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)).Parent = face
	New(scope, "UIScale", {
		Scale = State.computed(scope, { interaction.Scale, pop.Value }, function(pressed, popped)
			return pressed * popped
		end),
		Parent = face,
	})
	return root
end

--- As high as its lines, and as wide as its parent unless Props has a Size.
return Theme.component("Choices", function(scope: Scope.Scope, options: Options): Frame
	local root: Frame = New(scope, "Frame", {
		Name = "Choices",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.row(scope, 1.5, { Wraps = true, VerticalAlignment = Enum.VerticalAlignment.Top }),
	}, options.Props)
	Each(scope, State.from(options.Items) :: State.State<{ Item }>, function(item: Item)
		return item.Id
	end, function(entry)
		pill(entry.Scope, entry, options).Parent = root
		return nil
	end)
	return root
end)
