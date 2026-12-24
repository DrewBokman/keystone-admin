--!strict
--[[
	What can come next, best first, as rows that are pressed to accept them.

	Below the line they start at the top. Above it, on touch screens, they are upside down, so
	that the best one is always right next to the line and the thumbs.

	The key that accepts a row is shown on it: Enter on the one that is marked, or else Tab on
	the best one. Lines that the player pinned have a number of their own.
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Avatar = require(Client.Components.Avatar)
local Device = require(Client.Core.Device)
local Icon = require(Client.Components.Icon)
local KeyHint = require(Client.Components.KeyHint)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Rich = require(script.Parent.Rich)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local VirtualList = require(Client.Components.VirtualList)

type Suggestion = Autocomplete.Suggestion

--- A suggestion and its place in the order of Autocomplete.
type Entry = {
	Suggestion: Suggestion,
	Index: number,
	--- Said on the first row of each group.
	Heading: string?,
	--- Not the first row of all, so the group needs a line above it.
	Divided: boolean,
}

export type Options = {
	--- Without hints, which can't be accepted.
	Suggestions: State.State<{ Suggestion }>,
	--- By position in Suggestions.
	Selected: State.State<number?>,
	--- Whether Tab would do something.
	CanComplete: State.State<boolean>,
	--- The best one is at the bottom.
	Upwards: State.State<boolean>,
	RowHeight: State.State<number>,
	OnAccept: (index: number) -> (),
	Props: New.Properties?,
}

local LEAD = 20
local PADDING = 6
--- Names of commands share a column, so that the descriptions line up.
local NAME_WIDTH = 116
local NAME_WIDTH_ON_PHONE = 76
local MAX_NAME_WIDTH = 300
local MAX_NAME_WIDTH_ON_PHONE = 210

local function fillRow(scope: Scope.Scope, row: VirtualList.Row<Entry>, options: Options)
	local suggestion = State.computed(scope, { row.Item }, function(entry: Entry)
		return entry.Suggestion
	end)
	local function follow<T>(read: (suggestion: Suggestion) -> T): State.State<T>
		return State.computed(scope, { suggestion }, read)
	end
	local isCommand = follow(function(item)
		return item.Kind == "command" or item.Kind == "pin"
	end)
	local isPerson = follow(function(item)
		return item.UserId ~= nil
	end)
	local color = follow(function(item)
		return if item.Color then Theme.hex(item.Color) else nil
	end)

	local name = Label(scope, {
		Text = State.computed(
			scope,
			{ suggestion, Theme.color("Secondary") },
			function(item: Suggestion, secondary)
				return Rich.emphasise(
					item.Label,
					item.Matches,
					if item.Kind == "player" then secondary else nil
				)
			end
		),
		Props = {
			Name = "Name",
			LayoutOrder = 2,
			RichText = true,
			FontFace = State.computed(
				scope,
				{ isCommand, Theme.font("Mono"), Theme.font("Medium") },
				function(command, mono, medium)
					return if command then mono else medium
				end
			),
		},
	})
	New(scope, "UISizeConstraint", {
		MinSize = State.computed(scope, { isCommand, Device.Compact }, function(command, compact)
			local width = if compact then NAME_WIDTH_ON_PHONE else NAME_WIDTH
			return Vector2.new(if command then width else 0, 0)
		end),
		MaxSize = State.computed(scope, { Device.Compact }, function(compact)
			return Vector2.new(if compact then MAX_NAME_WIDTH_ON_PHONE else MAX_NAME_WIDTH, math.huge)
		end),
		Parent = name,
	})
	local detail = Label(scope, {
		Text = follow(function(item)
			return item.Detail or ""
		end),
		Size = "Small",
		Color = "Secondary",
		Props = { Name = "Detail", LayoutOrder = 3, Size = UDim2.fromScale(0, 1) },
	})
	Shape.fill(scope).Parent = detail

	--- A headshot, the colour of a team or value, or a picture of some people.
	New(scope, "Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 1),
		Parent = row.Button,
	}, {
		Shape.padding(scope, 0, 3),
		Shape.row(scope, 2.5),
		New(scope, "Frame", {
			Name = "Lead",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(LEAD, LEAD),
			Visible = follow(function(item)
				return item.UserId ~= nil or item.Color ~= nil or item.Kind == "selector"
			end),
		}, {
			Avatar(scope, {
				UserId = follow(function(item)
					return item.UserId or 0
				end),
				Name = follow(function(item)
					return item.Label
				end),
				Side = LEAD,
				Props = { Visible = isPerson },
			}) :: Instance,
			Icon(scope, {
				Name = "People",
				Props = {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Visible = follow(function(item)
						return item.UserId == nil and item.Color == nil and item.Kind == "selector"
					end),
				},
			}) :: Instance,
			New(scope, "Frame", {
				Name = "Swatch",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(12, 12),
				BackgroundColor3 = State.computed(
					scope,
					{ color, Theme.color("Role") },
					function(own: Color3?, fallback)
						return own or fallback
					end
				),
				BackgroundTransparency = 0,
				Visible = follow(function(item)
					return item.UserId == nil and item.Color ~= nil
				end),
			}, { Shape.corner(scope, "Round") }),
		}),
		name :: Instance,
		detail :: Instance,
		Icon(scope, {
			Name = "Alert",
			Size = 16,
			Color = Theme.color("Danger"),
			Props = {
				Name = "Dangerous",
				LayoutOrder = 4,
				Visible = follow(function(item)
					return item.Dangerous == true
				end),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { row.Item }, function(entry: Entry)
				return entry.Heading or ""
			end),
			Size = "Small",
			Color = "Secondary",
			Font = "Medium",
			Props = {
				Name = "Heading",
				LayoutOrder = 5,
				Visible = State.computed(scope, { row.Item }, function(entry: Entry)
					return entry.Heading ~= nil
				end),
			},
		}) :: Instance,
		KeyHint(scope, {
			Key = State.computed(scope, { row.Item, row.Selected }, function(entry: Entry, selected)
				if entry.Suggestion.Kind == "pin" and not selected then
					return `Ctrl {entry.Index}`
				end
				return if selected then "Enter" else "Tab"
			end),
			Props = {
				LayoutOrder = 6,
				Visible = State.computed(
					scope,
					{ row.Item, row.Selected, options.Selected, options.CanComplete, Device.Input },
					function(entry: Entry, selected, any: number?, canComplete, input)
						local isBest = entry.Index == 1 and not any and canComplete
						return input == "mouse" and (selected or isBest or entry.Suggestion.Kind == "pin")
					end
				),
			},
		}) :: Instance,
	})
	New(scope, "Frame", {
		Name = "Divider",
		Size = UDim2.new(1, -24, 0, 1),
		Position = UDim2.fromOffset(12, 0),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { row.Item }, function(entry: Entry)
			return entry.Divided
		end),
		Parent = row.Button,
	})
end

return function(scope: Scope.Scope, options: Options): VirtualList.VirtualList
	local entries = State.computed(
		scope,
		{ options.Suggestions, options.Upwards },
		function(suggestions: { Suggestion }, upwards): { Entry }
			local count = #suggestions
			local list: { Entry } = {}
			local group: string? = nil
			for position = 1, count do
				local index = if upwards then count + 1 - position else position
				local suggestion = suggestions[index]
				local starts = suggestion.Group ~= nil and suggestion.Group ~= group
				group = suggestion.Group
				list[position] = {
					Suggestion = suggestion,
					Index = index,
					Heading = if starts then suggestion.Group else nil,
					Divided = starts and position > 1,
				}
			end
			return list
		end
	)
	local list = VirtualList(scope, {
		Items = entries,
		RowHeight = options.RowHeight,
		Padding = PADDING,
		FromEnd = options.Upwards,
		Selected = State.computed(
			scope,
			{ entries, options.Selected, options.Upwards },
			function(all: { Entry }, index: number?, upwards): number?
				return if index and upwards then #all + 1 - index else index
			end
		),
		CreateRow = function(rowScope: Scope.Scope, row: VirtualList.Row<Entry>)
			fillRow(rowScope, row, options)
		end,
		OnActivated = function(entry: Entry)
			options.OnAccept(entry.Index)
		end,
		Props = options.Props,
	})
	scope:Add(options.Suggestions:onChange(function()
		list.ScrollToTop()
	end))
	return list
end
