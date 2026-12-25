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
	--- Written in the colour for what is hard to undo.
	Danger: boolean?,
}

export type Options = {
	Items: State.Can<{ Item }>,
	--- Id of the chosen one. Anything else means that none is.
	Selected: State.State<string>?,
	--- The chosen ones, for a list of which several can be.
	Several: State.State<{ string }>?,
	--- From is the middle of what was pressed, on the screen.
	OnSelected: (id: string, from: Vector2) -> (),
	--- When they need more than one line, makes them equally wide with about as many on each, so that
	--- none is left alone on the last.
	Even: boolean?,
	Props: New.Properties?,
}

--- How wide to make buttons of these widths so that they fill their lines evenly, or 0 to leave them as
--- they are because one line is enough.
local function evenWidth(widths: { number }, available: number, gap: number): number
	local widest, together = 0, -gap
	for _, width in widths do
		widest = math.max(widest, width)
		together += width + gap
	end
	if together <= available or widest == 0 then
		return 0
	end
	local fitting = math.max(1, (available + gap) // (widest + gap))
	local lines = math.max(2, math.ceil(#widths / fitting))
	local columns = math.ceil(#widths / lines)
	return math.floor((available - gap * (columns - 1)) / columns)
end

--- Width is the least it takes. Measured hears how much it needs.
local function pill(
	scope: Scope.Scope,
	entry: Each.Entry<Item>,
	options: Options,
	width: State.State<number>,
	measured: (needed: number) -> ()
): TextButton
	local id = entry.Item:get().Id
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = id,
		LayoutOrder = entry.Index,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = State.computed(scope, { width, Theme.Control }, function(least, height)
			-- A finger needs as much sideways.
			return UDim2.fromOffset(math.max(least, height), height)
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
				Color = if entry.Item:get().Danger then "Danger" else nil,
				Font = "Medium",
				Size = "Small",
				Props = { LayoutOrder = 2, TextTransparency = transparency },
			}) :: Instance,
		}, properties)
	end
	-- Gives the button its width. The face over it squashes without moving the neighbours.
	local natural: Frame
	natural = content({
		Name = "Width",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Changed = {
			AbsoluteSize = function()
				measured(Measure.size(natural).X)
			end,
		},
		Parent = root,
	}, 1)
	measured(Measure.size(natural).X)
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
	local layout = Shape.row(scope, 1.5, { Wraps = true, VerticalAlignment = Enum.VerticalAlignment.Top })
	local width = State.value(0)
	--- What each one needs, by its ID.
	local needed: { [string]: number } = {}
	local root: Frame
	local function arrange()
		if options.Even then
			local widths = {}
			for _, item in State.read(options.Items) :: { Item } do
				table.insert(widths, needed[item.Id])
			end
			width:set(evenWidth(widths, Measure.size(root).X, layout.Padding.Offset))
		end
	end
	root = New(scope, "Frame", {
		Name = "Choices",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = { AbsoluteSize = arrange },
	}, { layout }, options.Props)
	Each(scope, State.from(options.Items) :: State.State<{ Item }>, function(item: Item)
		return item.Id
	end, function(entry)
		local id = entry.Item:get().Id
		local button = pill(entry.Scope, entry, options, width, function(least)
			needed[id] = least
			arrange()
		end)
		button.Parent = root
		return nil
	end)
	scope:Add((State.from(options.Items) :: State.State<{ Item }>):onChange(arrange))
	arrange()
	return root
end)
