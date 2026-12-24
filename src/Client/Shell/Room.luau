--!strict
--[[
	Where there is room for what comes up by itself, so that toasts and announcements leave free what is
	in use:

		local room = Room(scope, launcherWidth)
		if room.AtTop:get() then ... end

	That is the top of the screen. While the panel or a listing is open it is the bottom, because their
	titles, searches and close buttons are at the top. Only a listing with a few rows is low on a phone.
	The command bar is at the top on computers, and above the on-screen keyboard with touch.
]]

local GuiService = game:GetService("GuiService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local PollStore = require(Client.Stores.Poll)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Windows = require(Client.Stores.Windows)

export type Room = {
	--- Whether to be at the top rather than at the bottom.
	AtTop: State.State<boolean>,
	--- Pixels below the top of the layer to start at, without a margin. Negative when it is best to reach
	--- into the top bar, between the buttons there.
	Top: State.State<number>,
	--- Pixels between those buttons, from Left on.
	Between: State.State<number>,
	Left: State.State<number>,
	--- Whether there is only room for one thing, because a window and perhaps a keyboard fill the screen,
	--- or a listing on a phone takes any part of it.
	IsTight: State.State<boolean>,
	--- Pixels at the right that a poll takes on a phone held sideways, or 0.
	Right: State.State<number>,
	--- Pixels at the bottom up to the top of the panel's tabs and buttons there, or 0 without any.
	Bottom: State.State<number>,
}

--- Next to a window there is only room for one thing when less than this isn't under a keyboard.
local LOW = 440
--- A phone held sideways is lower than this. Its top bar has free space in the middle.
local LOW_SCREEN = 500
--- Tabs and buttons of a window that ends this many pixels above the bottom of the screen need no room.
local FAR = 120

--- LauncherWidth is what the launcher takes at the right end of the top bar.
return function(scope: Scope.Scope, launcherWidth: State.State<number>): Room
	--- Whether a listing leaves the upper half of a phone's screen free, or nil when none lies at the bottom.
	local isLow = State.computed(
		scope,
		{ Windows.Listing, Windows.ListingHeight, Device.Compact, Device.Viewport },
		function(listing, height: number, isCompact, viewport: Vector2): boolean?
			return if listing and isCompact then height < viewport.Y / 2 else nil
		end
	)
	local isTight = State.computed(scope, {
		Windows.BarOpen,
		Windows.PanelOpen,
		isLow,
		Device.Input,
		Device.Viewport,
		Device.KeyboardHeight,
	}, function(bar: boolean, panel, low: boolean?, input, viewport: Vector2, keyboard: number): boolean
		if input ~= "touch" then
			return false
		end
		return low ~= nil or (bar or panel) and viewport.Y - keyboard < LOW
	end)
	--- Whether a window lies over what is at the edges of the screen.
	local isOpen = State.computed(
		scope,
		{ Windows.BarOpen, Windows.PanelOpen, Windows.Listing },
		function(bar: boolean, panel: boolean, listing): boolean
			return bar or panel or listing ~= nil
		end
	)
	local topbar = State.value(GuiService.TopbarInset)
	scope:Connect(GuiService:GetPropertyChangedSignal("TopbarInset"), function()
		topbar:set(GuiService.TopbarInset)
	end)
	return {
		IsTight = isTight,
		AtTop = State.computed(
			scope,
			{ Windows.BarOpen, Windows.PanelOpen, Windows.Listing, isLow, Device.Input },
			function(bar, panel, listing, low, input): boolean
				if bar then
					return input == "touch"
				elseif low ~= nil then
					return low
				end
				return not panel and listing == nil
			end
		),
		Top = State.computed(
			scope,
			{ Windows.BarOpen, Device.Input, Device.Viewport, isOpen, Windows.Card },
			function(bar, input, viewport: Vector2, open: boolean, card: Vector2)
				local isSideways = input == "touch" and viewport.Y < LOW_SCREEN
				if bar and isSideways then
					return -GuiService:GetGuiInset().Y
				end
				return if input == "touch" and not open then card.Y else 0
			end
		),
		Between = State.computed(scope, { topbar, launcherWidth }, function(free: Rect, launcher)
			return free.Width - launcher
		end),
		Left = State.computed(scope, { topbar }, function(free: Rect)
			return free.Min.X
		end),
		Right = State.computed(
			scope,
			{ PollStore.Current, isOpen, Device.Compact, Device.Viewport },
			function(poll, open, isCompact, viewport: Vector2)
				local isShown = poll ~= nil and not open
				return if isShown
						and isCompact
						and viewport.X > viewport.Y
					then PollStore.NARROW_WIDTH + PollStore.MARGIN_ON_TOUCH
					else 0
			end
		),
		Bottom = State.computed(
			scope,
			{ Windows.PanelOpen, Windows.PanelTabs, Windows.PanelButtons, Windows.PanelBelow },
			function(panel, tabs: number, buttons: number, below: number)
				-- A window that ends far above has them out of the way already.
				return if panel and tabs + buttons > 0 and below < FAR then below + tabs + buttons else 0
			end
		),
	}
end
