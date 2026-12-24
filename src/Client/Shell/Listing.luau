--!strict
--[[
	The window with rows of text that commands answer with, from Windows.Listing.

	The rows can be searched. Pressing one shows all of its text below, where it can be selected
	and copied. Another list takes the place of the one that is open.
]]

local Client = script.Parent.Parent
local Counter = require(Client.Components.Counter)
local Each = require(Client.Core.Each)
local EmptyState = require(Client.Components.EmptyState)
local Floating = require(script.Parent.Floating)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)
local VirtualList = require(Client.Components.VirtualList)
local Windows = require(Client.Stores.Windows)

export type Options = { Layer: ScreenGui }

type RowData = { Label: string, Detail: string? }

local WIDTH = 480
local MAX_HEIGHT = 560
--- Part of a row's width that labels take when there are details next to them.
local LABEL_SHARE = 0.4
--- A search field is only worth its space above this many rows.
local SEARCH_FROM = 8
local HEADER_HEIGHT = 56
local FOOTER_HEIGHT = 88
local EMPTY_HEIGHT = 140
--- Space around the rows, and from the edge of the window to other contents.
local LIST_PADDING = 8
local PADDING = 20

local function matches(row: RowData, words: { string }): boolean
	local text = string.lower(`{row.Label} {row.Detail or ""}`)
	for _, word in words do
		if not string.find(text, word, 1, true) then
			return false
		end
	end
	return true
end

--- Fills a row: the label on the left and the detail in a column of its own.
local function fillRow(scope: Scope.Scope, row: VirtualList.Row<any>, hasDetails: boolean)
	local item = row.Item :: State.State<RowData>
	Label(scope, {
		Text = State.computed(scope, { item }, function(data)
			return data.Label
		end),
		Props = {
			Size = UDim2.new(if hasDetails then LABEL_SHARE else 1, -12, 1, 0),
			Position = UDim2.fromOffset(12, 0),
			Parent = row.Button,
		},
	})
	Label(scope, {
		Text = State.computed(scope, { item }, function(data)
			return data.Detail or ""
		end),
		Color = "Secondary",
		Props = {
			Name = "Detail",
			Size = UDim2.new(1 - LABEL_SHARE, -24, 1, 0),
			Position = UDim2.new(LABEL_SHARE, 12, 0, 0),
			Visible = hasDetails,
			Parent = row.Button,
		},
	})
end

local function show(
	scope: Scope.Scope,
	layer: ScreenGui,
	listing: Types.Listing,
	present: State.State<boolean>,
	onClosed: () -> ()
)
	local rows = listing.Rows
	local hasDetails = false
	for _, row in rows do
		hasDetails = hasDetails or row.Detail ~= nil
	end
	local searchable = #rows >= SEARCH_FROM

	local search = State.value("")
	local selected = State.value(nil :: RowData?)
	local found = State.computed(scope, { search }, function(text: string): { RowData }
		local words = string.split(string.lower(text), " ")
		local list = {}
		for _, row in rows do
			if matches(row, words) then
				table.insert(list, row)
			end
		end
		return list
	end)
	local listTop = State.computed(scope, { Theme.Control }, function(rowHeight): number
		return HEADER_HEIGHT + if searchable then rowHeight else -LIST_PADDING
	end)
	--- How much of the footer is out.
	local reading = State.computed(scope, { selected }, function(row)
		return if row then 1 else 0
	end)
	local footer = Motion.follow(scope, reading, Motion.Size)

	local wanted = State.computed(
		scope,
		{ listTop, Theme.Control, reading },
		function(top, rowHeight, isReading): number
			local content = if #rows == 0 then EMPTY_HEIGHT else #rows * rowHeight + LIST_PADDING * 2
			return math.min(top + content + isReading * FOOTER_HEIGHT, MAX_HEIGHT)
		end
	)
	scope:Add(wanted:observe(function(pixels)
		if present:get() then
			Windows.ListingHeight:set(pixels)
		end
	end))

	local list: VirtualList.VirtualList
	local window = Floating(scope, {
		Layer = layer,
		Name = "Listing",
		Open = present,
		Width = WIDTH,
		Height = wanted,
		From = Windows.ListingFrom,
		BlurRank = 2,
		Focus = function(): GuiObject?
			return list.Root:FindFirstChildWhichIsA("TextButton")
		end,
		OnDismiss = Windows.CloseListing,
		OnClosed = onClosed,
	})
	local body = window.Body

	local header: Frame = New(scope, "Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
		Parent = body,
	}, {
		Shape.padding(scope, 0, 3, 0, 5),
		Shape.row(scope, 2),
		Label(scope, {
			Text = listing.Title,
			Size = "Title",
			Font = "SemiBold",
			Props = { Name = "Title", LayoutOrder = 1, Size = UDim2.fromScale(0, 1) },
		}) :: Instance,
		IconButton(scope, {
			Icon = "Close",
			Label = "Close",
			OnActivated = Windows.CloseListing,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})
	Shape.fill(scope).Parent = header:FindFirstChild("Title")
	if searchable then
		Counter(scope, {
			Text = State.computed(scope, { found }, function(items: { RowData })
				return tostring(#items)
			end),
			Color = "Secondary",
			Props = { LayoutOrder = 2, Parent = header },
		})
		TextField(scope, {
			Text = search,
			Placeholder = `Search {#rows} rows`,
			Icon = "Search",
			OnCancel = Windows.CloseListing,
			Props = {
				Position = UDim2.fromOffset(PADDING, HEADER_HEIGHT - 4),
				Size = State.computed(scope, { Theme.Control }, function(height)
					return UDim2.new(1, -PADDING * 2, 0, height)
				end),
				Parent = body,
			},
		})
	end
	window.DragFrom(header)

	local area: Frame = New(scope, "Frame", {
		Name = "Rows",
		Position = State.computed(scope, { listTop }, function(top)
			return UDim2.fromOffset(0, top)
		end),
		Size = State.computed(scope, { listTop, footer }, function(top, out)
			return UDim2.new(1, 0, 1, -top - math.round(FOOTER_HEIGHT * out))
		end),
		ClipsDescendants = true,
		Parent = body,
	})
	list = VirtualList(scope, {
		Items = found,
		RowHeight = Theme.Control,
		Padding = LIST_PADDING,
		-- Every row is a table of its own.
		Key = function(row)
			return row
		end,
		Selected = State.computed(scope, { found, selected }, function(items: { RowData }, row: RowData?)
			return if row then table.find(items, row) else nil
		end),
		CreateRow = function(rowScope, row)
			fillRow(rowScope, row, hasDetails)
		end,
		OnActivated = function(row)
			selected:set(row)
		end,
		Props = { Parent = area },
	})
	scope:Add(search:onChange(function()
		list.ScrollToTop()
	end))

	EmptyState(scope, {
		Title = if #rows == 0 then listing.Empty or "Nothing to show" else "No matches",
		Text = if #rows == 0 then nil else "Try fewer or different words.",
		Icon = if #rows == 0 then "List" else "Search",
		Props = {
			Visible = State.computed(scope, { found }, function(items: { RowData })
				return #items == 0
			end),
			Parent = area,
		},
	})

	-- The strip at the bottom with all of one row's text, which can be selected and copied.
	New(scope, "Frame", {
		Name = "Footer",
		Position = State.computed(scope, { footer }, function(out)
			return UDim2.new(0, 0, 1, -math.round(FOOTER_HEIGHT * out))
		end),
		Size = UDim2.new(1, 0, 0, FOOTER_HEIGHT),
		Visible = State.computed(scope, { footer }, function(out)
			return out > 0
		end),
		Parent = body,
	}, {
		New(scope, "Frame", {
			Name = "Divider",
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Theme.color("Line"),
			BackgroundTransparency = 0,
		}),
		Scroller(scope, {
			Padding = 4,
			Children = {
				New(scope, "TextBox", {
					Name = "Text",
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
					MultiLine = true,
					TextEditable = false,
					TextWrapped = true,
					TextYAlignment = Enum.TextYAlignment.Top,
					TextColor3 = Theme.color("Text"),
					TextSize = Theme.textSize("Body"),
					FontFace = Theme.font("Regular"),
					Text = State.computed(scope, { selected }, function(row: RowData?)
						if not row then
							return ""
						end
						return if row.Detail then `{row.Label}\n{row.Detail}` else row.Label
					end),
				}),
			},
		}) :: Instance,
	})
end

return Theme.component("Listing", function(scope: Scope.Scope, options: Options)
	local open = State.computed(scope, { Windows.Listing }, function(listing): { Types.Listing }
		return if listing then { listing } else {}
	end)
	Each(scope, open, function(listing)
		return listing
	end, function(entry)
		show(entry.Scope, options.Layer, entry.Item:get(), entry.Present, entry.Remove)
		return true
	end)
	return options.Layer
end)
