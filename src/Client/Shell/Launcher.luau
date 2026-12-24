--!strict
--[[
	Two small buttons in the top bar that open the command bar and the panel, for touch
	screens, gamepads and anyone who doesn't know the keys.

	Only staff see them. Everyone else can still use the key and chat. They lie above the shade of a
	window, so that the button that opened one also closes it.
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Fade = require(Client.Components.Fade)
local Icon = require(Client.Components.Icon)
local IconButton = require(Client.Components.IconButton)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Windows = require(Client.Stores.Windows)

export type Options = {
	--- Covers the free part of the top bar.
	Layer: ScreenGui,
	--- Set to the pixels that the buttons take at the right end of the layer.
	Width: State.State<number>,
}

local SIDE = Theme.TOUCH_TARGET
--- Space to the right edge of the screen.
local MARGIN = 12

--- Opens or closes the panel. On a phone the other windows would lie over it, so they close.
local function togglePanel(from: Vector2)
	if Device.Compact:get() then
		Windows.CloseBar()
		Windows.CloseListing()
	end
	Windows.TogglePanel(from)
end

--- A button that is marked while its window is open.
local function createButton(
	scope: Scope.Scope,
	icon: Icon.Name,
	label: string,
	order: number,
	isOpen: State.State<boolean>,
	toggle: (from: Vector2) -> ()
): TextButton
	local mark = Motion.follow(
		scope,
		State.computed(scope, { isOpen }, function(open)
			return if open then 1 else 0
		end),
		Motion.Pop
	)
	local button: TextButton
	button = IconButton(scope, {
		Icon = icon,
		Label = label,
		IconSize = 20,
		Color = "OnLauncher",
		LitColor = "OnLauncher",
		Radius = "Round",
		OnActivated = function()
			toggle(Measure.center(button))
		end,
		Props = { LayoutOrder = order, Size = UDim2.fromOffset(SIDE, SIDE) },
	})
	New(scope, "Frame", {
		Name = "OpenMark",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = State.computed(scope, { mark }, function(value)
			return UDim2.fromOffset(math.max(0, 14 * value), 2)
		end),
		BackgroundColor3 = Theme.color("Accent"),
		BackgroundTransparency = 0,
		Parent = button,
	}, { Shape.corner(scope, "Round") })
	return button
end

return Theme.component("Launcher", function(scope: Scope.Scope, options: Options): Frame
	local isStaff = State.computed(scope, { Session.Catalog }, function(catalog)
		return catalog.Role.Level > 0
	end)
	local shown = Motion.spring(scope, 0, Motion.Pop)
	local opacity = Motion.fade(scope, 0)

	local root: Frame = New(scope, "Frame", {
		Name = "Launcher",
		AnchorPoint = Vector2.new(1, 1),
		-- The height at which Roblox draws its own buttons, which these sit next to.
		Position = UDim2.new(1, -MARGIN, 1, -3),
		Size = UDim2.fromOffset(SIDE * 2, SIDE),
		BackgroundColor3 = Theme.color("Launcher"),
		BackgroundTransparency = 0.08,
		Visible = State.computed(scope, { opacity.Value }, function(value)
			return value > 0
		end),
		Parent = options.Layer,
	}, {
		Shape.corner(scope, "Launcher"),
		New(scope, "UIScale", {
			Scale = State.computed(scope, { shown.Value }, function(value)
				return math.max(0.05, 0.6 + 0.4 * value)
			end),
		}),
		Shape.row(scope, 0),
		createButton(scope, "Prompt", "Commands", 1, Windows.BarOpen, Windows.ToggleBar) :: Instance,
		createButton(scope, "Panel", "Panel", 2, Windows.PanelOpen, togglePanel) :: Instance,
	})
	Fade(scope, root, opacity.Value)
	scope:Add(isStaff:observe(function(staff)
		options.Width:set(if staff then SIDE * 2 + MARGIN else 0)
		shown:To(if staff then 1 else 0)
		opacity:To(if staff then 1 else 0)
	end))
	return root
end)
