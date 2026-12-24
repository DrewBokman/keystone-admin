--!strict
--[[
	Shows announcements near the top of the screen, one at a time. They drop in and leave when
	Stores/Announcements.luau says so, which the close button asks for.

	Reports how much of the top it covers, so that toasts can stay clear of it.
]]

local Client = script.Parent.Parent
local Announcements = require(Client.Stores.Announcements)
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local Floating = require(script.Parent.Floating)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)

export type Options = {
	Layer: ScreenGui,
	--- Set to the pixels at the top of the layer that are covered.
	Covered: State.State<number>,
}

local WIDTH = 560
--- Part of the screen's height that a long message may cover before it scrolls.
local MAX_HEIGHT = 0.5
--- The last one is on its way out before the next one comes.
local PAUSE = 0.16

local function show(
	scope: Scope.Scope,
	options: Options,
	announcement: Types.Announcement,
	present: State.State<boolean>,
	onClosed: () -> ()
)
	local layer = options.Layer
	local isOpen = State.value(false)
	local height = State.value(0)
	local compact = Device.Compact

	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				height:set(math.min(Measure.size(column).Y, layer.AbsoluteSize.Y * MAX_HEIGHT))
			end,
		},
	}, {
		Shape.padding(scope, 5, 6),
		Shape.column(scope, 2),
		Label(scope, {
			Text = announcement.Title,
			Size = if compact:get() then "Title" else "Display",
			Font = "SemiBold",
			Wrapped = true,
			-- Leaves room for the close button.
			Props = { Name = "Title", LayoutOrder = 1, Size = UDim2.new(1, -36, 0, 0) },
		}) :: Instance,
		Label(scope, {
			Text = announcement.Text,
			Size = if compact:get() then "Body" else "Title",
			Wrapped = true,
			Props = { Name = "Text", LayoutOrder = 2 },
		}) :: Instance,
	})
	if announcement.From then
		Label(scope, {
			Text = `From {announcement.From}`,
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "From", LayoutOrder = 3, Parent = column },
		})
	end

	local window = Floating(scope, {
		Layer = layer,
		Name = "Announcement",
		Open = isOpen,
		Width = WIDTH,
		Height = height,
		Sheet = false,
		Place = function(available, size)
			return Vector2.new((available.X - size.X) / 2, if compact:get() then 0 else available.Y * 0.06)
		end,
		Offset = Vector2.new(0, -48),
		Scale = 0.9,
		OnClosed = onClosed,
	})
	Scroller(scope, { Children = { column }, Props = { Parent = window.Body } })
	IconButton(scope, {
		Icon = "Close",
		Label = "Close",
		OnActivated = Announcements.Dismiss,
		Props = {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 12),
			ZIndex = 2,
			Parent = window.Body,
		},
	})

	scope:Add(State.computed(scope, { isOpen, window.Bottom }, function(open, bottom)
		return if open then bottom else 0
	end):observe(function(covered)
		options.Covered:set(covered)
	end))
	scope:Delay(if Motion.Reduced:get() then 0 else PAUSE, function()
		isOpen:set(present:get())
		if not present:get() then
			onClosed()
		end
	end)
	scope:Add(present:onChange(function(isPresent)
		isOpen:set(isPresent)
	end))
end

return Theme.component("Announcements", function(scope: Scope.Scope, options: Options)
	local list = State.computed(scope, { Announcements.Current }, function(current): { Types.Announcement }
		return if current then { current } else {}
	end)
	Each(scope, list, function(announcement)
		return announcement
	end, function(entry)
		show(entry.Scope, options, entry.Item:get(), entry.Present, entry.Remove)
		return true
	end)
	return options.Layer
end)
