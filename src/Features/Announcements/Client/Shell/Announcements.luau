--!strict
--[[
	Shows announcements near the top of the screen, or at the bottom while a window needs the top, one at
	a time. They leave when Stores/Announcements.luau says so, which the close button asks for.

	Reports how much of the screen it covers, so that toasts and polls can stay clear of it.
]]

local Announcements = require("@Features/Announcements/Client/Stores/Announcements")
local Device = require("@Client/Core/Device")
local Each = require("@Client/Core/Each")
local Floating = require("@Client/Shell/Floating")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Room = require("@Client/Shell/Room")
local Scope = require("@Client/Core/Scope")
local Scroller = require("@Client/Components/Scroller")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextHeight = require("@Client/Core/TextHeight")
local Theme = require("@Client/Theme")
local Toasts = require("@Client/Stores/Toasts")
local Types = require("@Shared/Types")

export type Options = {
	Layer: ScreenGui,
	Room: Room.Room,
	--- Set to the pixels that are covered at the top of the layer, as X, and at its bottom, as Y.
	Covered: State.State<Vector2>,
}

local WIDTH = 560
--- It is wider than this on every screen.
local LEAST_WIDTH = 200
--- Space to the edges of a small screen, and to the buttons in the top bar.
local MARGIN = 8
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
	local room = options.Room

	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				-- Until the window has its width every word is on a line of its own, and toasts would have to go.
				local size = Measure.size(column)
				if size.X >= LEAST_WIDTH then
					height:set(math.min(size.Y, layer.AbsoluteSize.Y * MAX_HEIGHT))
				end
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

	for _, label in column:GetChildren() do
		if label:IsA("TextLabel") then
			TextHeight(scope, label)
		end
	end

	--- Makes room for toasts where there is only enough for one of them.
	local isShown = State.computed(
		scope,
		{ isOpen, room.IsTight, Toasts.List },
		function(open, tight, toasts: { any })
			return open and not (tight and #toasts > 0)
		end
	)
	local window = Floating(scope, {
		Layer = layer,
		Name = "Announcement",
		Open = isShown,
		Width = State.computed(
			scope,
			{ room.AtTop, room.Top, room.Between, room.Right, Device.Viewport },
			function(atTop, top, between, right): number
				if atTop and top < 0 then
					return math.min(WIDTH, between - MARGIN * 2)
				end
				return math.min(WIDTH, layer.AbsoluteSize.X - right - MARGIN * 2)
			end
		),
		Height = height,
		Sheet = false,
		Place = State.computed(
			scope,
			{ room.AtTop, room.Top, room.Left, room.Bottom, compact, room.Right },
			function(atTop, top, left, bottom, isCompact, right): Floating.Place
				return function(available, size)
					local x = if right > 0 then MARGIN else (available.X - size.X) / 2
					if not atTop then
						return Vector2.new(x, available.Y - size.Y - bottom - MARGIN)
					elseif top < 0 then
						return Vector2.new(left + MARGIN, top + MARGIN)
					end
					return Vector2.new(x, if isCompact then MARGIN else available.Y * 0.06)
				end
			end
		),
		Offset = Vector2.new(0, if room.AtTop:get() then -48 else 48),
		Scale = 0.9,
		OnClosed = function()
			if not present:get() then
				onClosed()
			end
		end,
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

	scope:Add(
		State.computed(
			scope,
			{ isShown, window.Bottom, height, room.AtTop },
			function(open, bottom, tall, atTop): Vector2
				if not open then
					return Vector2.zero
				end
				return if atTop
					then Vector2.new(bottom, 0)
					else Vector2.new(0, layer.AbsoluteSize.Y - bottom + tall)
			end
		)
			:observe(function(covered)
				options.Covered:set(covered)
			end)
	)
	scope:Delay(if Motion.Reduced:get() then 0 else PAUSE, function()
		isOpen:set(present:get())
		if not present:get() then
			onClosed()
		end
	end)
	scope:Add(present:onChange(function(isPresent)
		local wasShown = isShown:get()
		isOpen:set(isPresent)
		if not isPresent and not wasShown then
			onClosed()
		end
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
