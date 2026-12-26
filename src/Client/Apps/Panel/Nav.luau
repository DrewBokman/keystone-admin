--!strict
--[[
	Switches between the pages. It is a sidebar next to the page, a narrow rail in a smaller window and on a phone
	held sideways, and a row of tabs in a narrow window and on a phone held upright, within reach of the thumb.

	The mark behind the current page glides to the next one. Pages that have no room among the tabs are behind the last
	one, which stays marked while one of them is open.
]]

local Avatar = require("@Client/Components/Avatar")
local Context = require("./Context")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Icon = require("@Client/Components/Icon")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local Marker = require("@Client/Components/Marker")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Pages = require("./Pages")
local People = require("@Client/Stores/People")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

export type Style = "side" | "rail" | "bottom"

export type Options = {
	Pages: { Pages.Page },
	--- ID of the current page.
	Current: State.State<string>,
	Style: Style,
	OnSelected: (id: string) -> (),
	Context: Context.Context,
	--- Fills this.
	Parent: Instance,
}

local Nav = {}

--- How much of the window each style takes: its width, or height for tabs at the bottom.
Nav.Size = { side = 176, rail = 76, bottom = 60 } :: { [string]: number }

--- Most a tab at the bottom takes when there are only a few.
local MAX_TAB = 120
--- Most tabs that fit next to each other at the bottom without cutting a label.
local MAX_TABS = 5
local RAIL_ITEM = 48
--- Space above the first page of the rail.
local RAIL_TOP = 4
--- The mark behind the icon of a tab at the bottom.
local PILL = Vector2.new(52, 28)

--- Shows that settings were changed and not saved yet.
local function unsavedDot(scope: Scope.Scope, parent: Instance, stacked: boolean)
	New(scope, "Frame", {
		Name = "Unsaved",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = if stacked then UDim2.new(0.5, 13, 0, 9) else UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = Theme.color("Accent"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { GameSettings.Drafts }, function(drafts)
			return next(drafts) ~= nil
		end),
		ZIndex = 3,
		Parent = parent,
	}, { Shape.corner(scope, "Round") })
end

local function item(
	scope: Scope.Scope,
	page: Pages.Page,
	options: Options,
	size: any,
	stacked: boolean
): TextButton
	local root: TextButton = New(scope, "TextButton", {
		Name = page.Id,
		Size = size,
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				options.OnSelected(page.Id)
			end,
		},
	})
	local interaction = Interaction.watch(scope, root)
	local color = Motion.follow(
		scope,
		State.computed(
			scope,
			{ options.Current, interaction.State, Theme.color("Text"), Theme.color("Secondary") },
			function(current, state, lit, rest)
				return if current == page.Id or state ~= "rest" then lit else rest
			end
		),
		Motion.Hover
	)
	New(scope, "Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	}, {
		if stacked then Shape.padding(scope, 1.5, 0, 0, 0) else Shape.padding(scope, 0, 3),
		if stacked
			then Shape.column(scope, 1, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
			else Shape.row(scope, 3),
		New(scope, "UIScale", { Scale = interaction.Scale }),
		Icon(scope, {
			Name = page.Icon,
			Size = if stacked then 20 else 16,
			Color = color,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = page.Label,
			Size = if stacked then "Tiny" else "Body",
			Font = "Medium",
			Color = color,
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
	local isSettings = page.Id == "settings"
	if page.Id == Pages.More.Id then
		-- Unless they have a tab of their own.
		isSettings = true
		for _, other in options.Pages do
			isSettings = isSettings and other.Id ~= "settings"
		end
	end
	if isSettings then
		unsavedDot(scope, root, stacked)
	end
	return root
end

--- Who is using the panel and what they are.
local function identity(scope: Scope.Scope): Frame
	local me = State.computed(scope, { People.World }, function(world)
		return world.Me
	end)
	return New(scope, "Frame", {
		Name = "Me",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, Context.HEADER),
	}, {
		Shape.padding(scope, 0, 3, 0, 4),
		Shape.row(scope, 2.5),
		Avatar(scope, {
			UserId = me:get().UserId,
			Name = me:get().DisplayName,
			Side = 32,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		New(scope, "Frame", { LayoutOrder = 2, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Shape.column(scope, 0, { VerticalAlignment = Enum.VerticalAlignment.Center }),
			Label(scope, {
				Text = State.computed(scope, { me }, function(person)
					return person.DisplayName
				end),
				Font = "Medium",
				Props = {
					LayoutOrder = 1,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
			Label(scope, {
				Text = State.computed(scope, { Session.Catalog }, function(catalog)
					return catalog.Role.Name
				end),
				Size = "Small",
				Color = "Secondary",
				Props = {
					LayoutOrder = 2,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
		}),
	})
end

local function column(scope: Scope.Scope, options: Options)
	local isRail = options.Style == "rail"
	local gap = if isRail then 0 else 4
	local top = if isRail then RAIL_TOP else Context.HEADER
	local inset = if isRail then 6 else 8
	local height: State.State<number> = if isRail then State.value(RAIL_ITEM) else Theme.Control
	local list: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Items",
		Position = UDim2.fromOffset(inset, top),
		Size = UDim2.new(1, -inset * 2, 1, -top - (if isRail then 0 else Context.HEADER)),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 0,
		Parent = options.Parent,
	})
	Marker(scope, {
		Axis = "Y",
		Range = State.computed(scope, { options.Current, height }, function(current, tall): Marker.Range?
			for index, page in options.Pages do
				if page.Id == current then
					return { Start = (index - 1) * (tall + gap), Size = tall }
				end
			end
			return nil
		end),
		Props = { Parent = list, Size = UDim2.fromScale(1, 0) },
	})
	for index, page in options.Pages do
		New(scope, "Frame", {
			Name = "Place",
			Position = State.computed(scope, { height }, function(tall)
				return UDim2.fromOffset(0, (index - 1) * (tall + gap))
			end),
			Size = State.computed(scope, { height }, function(tall)
				return UDim2.new(1, 0, 0, tall)
			end),
			ZIndex = 2,
			Parent = list,
		}, { item(scope, page, options, UDim2.fromScale(1, 1), isRail) })
	end
	if not isRail then
		local head: Frame = New(scope, "Frame", {
			Name = "Head",
			Size = UDim2.new(1, 0, 0, Context.HEADER),
			Parent = options.Parent,
		}, {
			Shape.padding(scope, 0, 5),
			Label(scope, {
				Text = "Keystone",
				Font = "SemiBold",
				Color = "Secondary",
				Props = { Size = UDim2.fromScale(1, 1) },
			}) :: Instance,
		})
		options.Context.DragFrom(head)
		identity(scope).Parent = options.Parent
	end
end

local function row(scope: Scope.Scope, options: Options)
	local width = State.value(0)
	local bar: Frame
	bar = New(scope, "Frame", {
		Name = "Items",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(1, -8, 1, 0),
		Changed = {
			AbsoluteSize = function()
				width:set(Measure.size(bar).X)
			end,
		},
		Parent = options.Parent,
	}, {
		New(scope, "UISizeConstraint", { MaxSize = Vector2.new(MAX_TAB * #options.Pages, math.huge) }),
	})
	width:set(Measure.size(bar).X)
	Marker(scope, {
		Axis = "X",
		Radius = "Round",
		Range = State.computed(scope, { options.Current, width }, function(current, wide): Marker.Range?
			local each = wide / #options.Pages
			for index, page in options.Pages do
				if page.Id == current then
					return { Start = (index - 0.5) * each - PILL.X / 2, Size = PILL.X }
				end
			end
			return nil
		end),
		Props = {
			Position = UDim2.fromOffset(0, 2),
			Size = UDim2.fromOffset(0, PILL.Y),
			Parent = bar,
		},
	})
	for index, page in options.Pages do
		local tab = item(scope, page, options, UDim2.fromScale(1 / #options.Pages, 1), true)
		tab.Position = UDim2.fromScale((index - 1) / #options.Pages, 0)
		tab.ZIndex = 2
		tab.Parent = bar
	end
end

--- How many pages a style has room for in a window of a height, so that no label is cut and none is out of sight.
function Nav.Fits(style: Style, height: number): number
	if style == "bottom" then
		return MAX_TABS
	elseif style == "rail" then
		return math.max(2, math.floor((height - RAIL_TOP) / RAIL_ITEM))
	end
	return math.huge
end

function Nav.Create(scope: Scope.Scope, given: Options)
	local tabs, rest = Pages.ToTabs(given.Pages, given.Context.Tabs:get())
	local options = table.clone(given)
	options.Pages = tabs
	options.Current = State.computed(scope, { given.Current }, function(current)
		for _, page in rest do
			if page.Id == current then
				return Pages.More.Id
			end
		end
		return current
	end)
	if options.Style == "bottom" then
		row(scope, options)
	else
		column(scope, options)
	end
end

return Nav
