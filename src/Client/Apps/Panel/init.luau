--!strict
--[[
	The panel: players, the anti-cheat, reports, commands, code, bans, logs, staff, roles and settings, as far as the player may see
	them. Everything it does is a command, and everything it shows comes from the catalog, the
	server's read-only queries or the game itself.

	Stores/Panel.luau has where the player is in it. The window here only puts the navigation and
	the page in place: next to each other on a computer, with tabs at the bottom on a phone or once the
	player has made the window about as narrow as one.
]]

local UserInputService = game:GetService("UserInputService")

local AntiCheat = require("@Features/AntiCheat/Client/Panel/AntiCheat")
local Bans = require("@Features/Moderation/Client/Panel/Bans")
local Automation = require("@Features/Automation/Client/Panel/Automation")
local Code = require("@Features/Code/Client/Panel/Code")
local Commands = require("@self/Commands")
local Context = require("@self/Context")
local Device = require("@Client/Core/Device")
local EmptyState = require("@Client/Components/EmptyState")
local Fade = require("@Client/Components/Fade")
local Floating = require("@Client/Shell/Floating")
local GameSettings = require("@Features/Settings/Client/Panel/GameSettings")
local Header = require("@self/Header")
local IconButton = require("@Client/Components/IconButton")
local Logs = require("@Features/Logs/Client/Panel/Logs")
local More = require("@self/More")
local Motion = require("@Client/Theme/Motion")
local Nav = require("@self/Nav")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local Pages = require("@self/Pages")
local Panel = require("@Client/Stores/Panel")
local Players = require("@self/Players")
local Questions = require("@Client/Stores/Questions")
local Reports = require("@Features/Reports/Client/Panel/Reports")
local Roles = require("@Features/Roles/Client/Panel/Roles")
local Scope = require("@Client/Core/Scope")
local Selection = require("@Client/Shell/Selection")
local Staff = require("@Features/StaffStats/Client/Panel/Staff")
local Session = require("@Client/Stores/Session")
local Swap = require("@Client/Components/Swap")
local State = require("@Client/Core/State")
local Theme = require("../Theme")
local Windows = require("@Client/Stores/Windows")
local Words = require("@self/Words")

export type Options = { Layer: ScreenGui }

type Builder = (scope: Scope.Scope, context: Context.Context, parent: Frame) -> ()

local BUILDERS: { [string]: Builder } = {
	players = Players,
	anticheat = AntiCheat,
	reports = Reports,
	automation = Automation,
	commands = Commands,
	code = Code,
	bans = Bans,
	logs = Logs,
	staff = Staff,
	roles = Roles,
	settings = GameSettings,
	more = More,
}

--- Part of the screen that the window takes, and between how many pixels.
local PART = Vector2.new(0.58, 0.85)
local SMALLEST = Vector2.new(900, 560)
local LARGEST = Vector2.new(1080, 740)
--- The player can't make it smaller than this.
local LEAST = Vector2.new(340, 400)
--- Widest sheet that Floating makes.
local SHEET_WIDTH = 640
--- Windows narrower than this have a rail instead of a sidebar.
local SIDEBAR_FROM = 720
--- Windows narrower than this are laid out as on a phone held upright, with tabs at the bottom.
local RAIL_FROM = 520
--- A page with less room shows a list or its details instead of both.
local TWO_COLUMNS_FROM = 620
--- A screen this low has no room for headers above a keyboard, and a window this low has little for anything
--- above a page.
local LOW_SCREEN = 500
--- Seconds between updates of times such as "5 min ago".
local TICK = 20
--- Leaving a text field and closing the window with the same press of Escape would be too much.
local ESCAPE_PAUSE = 0.1

--- Escape closes the window unless it was meant for something else or the page has a step to go back, and Ctrl+F goes
--- to the search.
local function bindKeys(scope: Scope.Scope, context: Context.Context)
	-- The field may have lost the focus already when the key press is heard of, or not yet.
	local isTyping = UserInputService:GetFocusedTextBox() ~= nil
	local leftField = -math.huge
	scope:Connect(UserInputService.TextBoxFocused, function()
		isTyping = true
	end)
	scope:Connect(UserInputService.TextBoxFocusReleased, function()
		isTyping = false
		leftField = os.clock()
	end)
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if
			not context.Open:get()
			or Questions.Current:get()
			or Windows.BarOpen:get()
			or Windows.Capturing:get()
		then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			local wasTyping = isTyping or os.clock() - leftField < ESCAPE_PAUSE
			local escape = context.Escape:get()
			if wasTyping or Windows.Listing:get() then
				return
			elseif escape then
				escape()
			else
				Windows.ClosePanel()
			end
		elseif input.KeyCode == Enum.KeyCode.F then
			local control = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			local box = context.Search:get()
			if control and box then
				-- Focus given right now would have the key type itself into the field.
				scope:Delay(0, function()
					box:CaptureFocus()
				end)
			end
		end
	end)
end

--- Everything in the window. Made when it first opens.
local function fill(
	scope: Scope.Scope,
	window: Floating.Floating,
	width: State.State<number>,
	context: Context.Context
)
	local style = State.computed(
		scope,
		{ window.Sheet, Device.Viewport, width },
		function(isSheet, viewport, wide): Nav.Style
			if if isSheet then viewport.Y >= viewport.X else wide < RAIL_FROM then
				return "bottom"
			end
			return if isSheet or wide < SIDEBAR_FROM then "rail" else "side"
		end
	)
	--- Space the navigation takes at the left and at the bottom. A keyboard leaves none for tabs.
	local taken = State.computed(scope, { style, Device.KeyboardHeight }, function(is, keyboard)
		if is ~= "bottom" then
			return Vector2.new(Nav.Size[is], 0)
		end
		return Vector2.new(0, if keyboard > 0 then 0 else Nav.Size.bottom)
	end)
	scope:Add(taken:observe(function(space)
		Windows.PanelTabs:set(space.Y)
	end))
	scope:Add(
		State.computed(
			scope,
			{ window.Bottom, Device.KeyboardHeight, Device.Viewport },
			function(bottom, keyboard): number
				local layer = context.Layer
				return layer.AbsoluteSize.Y - Device.coveredBy(keyboard, layer) - bottom
			end
		)
			:observe(function(below)
				Windows.PanelBelow:set(below)
			end)
	)
	scope:Add(State.computed(scope, { width, taken }, function(wide, space)
		return wide - space.X < TWO_COLUMNS_FROM
	end):observe(function(isNarrow)
		context.Narrow:set(isNarrow)
	end))

	Swap(scope, {
		Key = Panel.Page,
		Direction = Pages.Direction,
		Axis = State.computed(scope, { style }, function(is): "X" | "Y"
			return if is == "bottom" then "X" else "Y"
		end),
		Build = function(own, id, parent)
			local builder = BUILDERS[id]
			local isAllowed = State.computed(own, { Session.Catalog }, function(catalog)
				return builder ~= nil and Pages.IsAllowed(id, catalog)
			end)
			-- Losing the permission while looking at it takes the contents away.
			local contents = own:Child()
			own:Add(isAllowed:observe(function(allowed)
				contents:Clear()
				if allowed then
					builder(contents, context, parent)
					return
				end
				local page = Pages.Find(id)
				Header(contents, context, {
					Title = if page then page.Label else "Page",
					Props = { Parent = parent },
				})
				EmptyState(contents, {
					Icon = "Key",
					Title = "Your role can't open this page",
					Text = "Ask someone who manages roles here if you need it.",
					Props = { Parent = parent },
				})
			end))
		end,
		Props = {
			Name = "Page",
			Position = State.computed(scope, { taken }, function(space)
				return UDim2.fromOffset(space.X, 0)
			end),
			Size = State.computed(scope, { taken }, function(space)
				return UDim2.new(1, -space.X, 1, -space.Y)
			end),
			Parent = window.Body,
		},
	})

	-- The body gets lower with a keyboard, which is no reason to move the pages around.
	local function count()
		if Device.KeyboardHeight:get() == 0 then
			context.Tabs:set(Nav.Fits(style:get(), Measure.size(window.Body).Y))
		end
	end
	count()
	scope:Connect(window.Body:GetPropertyChangedSignal("AbsoluteSize"), count)
	scope:Add(style:onChange(count))

	local pages = State.computed(scope, { Session.Catalog }, Pages.Allowed)
	local navScope = scope:Child()
	local navOpacity = Motion.fade(scope, 1)
	local function buildNav()
		navScope:Clear()
		local is = style:get()
		local isBottom = is == "bottom"
		local size = Nav.Size[is]
		local bar: Frame = New(navScope, "Frame", {
			Name = "Navigation",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = if isBottom then UDim2.new(1, 0, 0, size) else UDim2.new(0, size, 1, 0),
			Visible = State.computed(navScope, { taken }, function(space)
				return space.X + space.Y > 0
			end),
			Parent = window.Body,
		}, {
			New(navScope, "Frame", {
				Name = "Divider",
				AnchorPoint = Vector2.new(if isBottom then 0 else 1, 0),
				Position = UDim2.fromScale(if isBottom then 0 else 1, 0),
				Size = if isBottom then UDim2.new(1, 0, 0, 1) else UDim2.new(0, 1, 1, 0),
				BackgroundColor3 = Theme.color("Line"),
				BackgroundTransparency = 0,
			}),
		})
		Nav.Create(navScope, {
			Pages = pages:get(),
			Current = Panel.Page,
			Style = is,
			OnSelected = Panel.Go,
			Context = context,
			Parent = bar,
		})
		Fade(navScope, bar, navOpacity.Value)
	end
	buildNav()
	scope:Add(style:onChange(function()
		navOpacity:Jump(0)
		buildNav()
		navOpacity:To(1)
	end))
	scope:Add(context.Tabs:onChange(buildNav))
	--- The catalog is sent again for reasons that don't change the pages.
	local shown = pages:get()
	scope:Add(pages:onChange(function(new)
		local isSame = #new == #shown
		for index, page in new do
			isSame = isSame and shown[index] == page
		end
		shown = new
		if not isSame then
			buildNav()
		end
	end))

	IconButton(scope, {
		Icon = "Close",
		Label = "Close",
		OnActivated = Windows.ClosePanel,
		Props = {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0, Context.HEADER / 2),
			ZIndex = 5,
			Visible = State.computed(scope, { context.Top }, function(top)
				return top > 0
			end),
			Parent = window.Body,
		},
	})
	bindKeys(scope, context)
end

return Theme.component("Panel", function(scope: Scope.Scope, options: Options)
	local open = Windows.PanelOpen
	local context: Context.Context
	local window: Floating.Floating

	local wantedWidth = State.computed(scope, { Device.Viewport }, function(viewport: Vector2)
		return math.clamp(viewport.X * PART.X, SMALLEST.X, LARGEST.X)
	end)
	window = Floating(scope, {
		Layer = options.Layer,
		Name = "Panel",
		Open = open,
		Width = wantedWidth,
		Height = State.computed(
			scope,
			{ Device.Viewport, Device.Compact },
			function(viewport: Vector2, compact)
				-- A phone gives it everything, and Floating keeps it on the screen.
				return if compact then viewport.Y else math.clamp(viewport.Y * PART.Y, SMALLEST.Y, LARGEST.Y)
			end
		),
		Moved = Panel.Moved,
		Resize = { Size = Panel.Size, Least = LEAST },
		From = Windows.PanelFrom,
		Focus = function()
			local navigation = window.Body:FindFirstChild("Navigation")
			return if navigation then navigation:FindFirstChild(Panel.Page:get(), true) :: GuiObject? else nil
		end,
		-- B on a gamepad goes one step back first: from the details to the list when only one of them is in view, and
		-- from pages that lie below another one.
		OnDismiss = function()
			local back = context.Back:get() or context.Escape:get()
			if back and Device.Input:get() == "gamepad" then
				back()
			else
				Windows.ClosePanel()
			end
		end,
	})
	Selection.Keep(scope, window.Root, open)
	context = {
		Narrow = State.value(false),
		Top = State.computed(
			scope,
			{ Device.Viewport, Device.KeyboardHeight },
			function(viewport: Vector2, keyboard)
				return if keyboard > 0 and viewport.Y < LOW_SCREEN then 0 else Context.HEADER
			end
		),
		Low = State.computed(
			scope,
			{ Device.Viewport, window.Sheet, Panel.Size },
			function(viewport: Vector2, isSheet, chosen: Vector2?)
				if viewport.Y < LOW_SCREEN then
					return true
				end
				-- What saves height puts things next to each other, for which a narrow window has no room.
				return not isSheet and chosen ~= nil and chosen.Y < LOW_SCREEN and chosen.X >= RAIL_FROM
			end
		),
		Tabs = State.value(math.huge),
		Open = open,
		Now = State.value(Words.now()),
		Search = State.value(nil :: TextBox?),
		Back = State.value(nil :: (() -> ())?),
		Escape = State.value(nil :: (() -> ())?),
		DragFrom = window.DragFrom,
		Layer = options.Layer,
	}
	--- What it gets, which is less on a small screen.
	local width = State.computed(
		scope,
		{ wantedWidth, Device.Viewport, window.Sheet, Panel.Size },
		function(wanted, viewport, isSheet, chosen: Vector2?)
			local wide = if chosen then chosen.X else wanted
			return math.min(if isSheet then SHEET_WIDTH else wide, viewport.X)
		end
	)

	local clock = scope:Child()
	local function tick()
		context.Now:set(Words.now())
		clock:Delay(TICK, tick)
	end
	local isFilled = false
	scope:Add(open:observe(function(isOpen)
		clock:Clear()
		if not isOpen then
			-- A field that waits for a key isn't there any more.
			Windows.Capturing:set(false)
			return
		end
		tick()
		if Panel.Page:get() == "" then
			Panel.Page:set(Pages.Allowed(Session.Catalog:get())[1].Id)
		end
		if not isFilled then
			isFilled = true
			fill(scope, window, width, context)
		end
	end))
	return window.Root
end)
