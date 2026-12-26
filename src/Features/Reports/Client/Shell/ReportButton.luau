--!strict
--[[
	The small button in the top bar that opens the form for reporting a player. It sits at the right end, across from
	Roblox's own buttons, and next to the launcher for those who have one.

	Staff who look at reports see how many are open on it.
]]

local Fade = require("@Client/Components/Fade")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local ReportStore = require("@Features/Reports/Client/Stores/Report")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

export type Options = {
	--- Covers the free part of the top bar.
	Layer: ScreenGui,
	--- Pixels that the launcher takes at the right end of it, or 0 without one.
	Beside: State.State<number>,
	--- Set to the pixels that this button takes in addition.
	Width: State.State<number>,
}

local SIDE = Theme.TOUCH_TARGET
--- Space to the right edge of the screen, and to the launcher.
local MARGIN = 12
local GAP = 8
--- Height of the number of open reports.
local BADGE = 16
--- More than this is shown as "9+".
local MOST = 9

return Theme.component("ReportButton", function(scope: Scope.Scope, options: Options): Frame
	local shown = Motion.spring(scope, 0, Motion.Pop)
	local opacity = Motion.fade(scope, 0)
	local away = State.computed(scope, { options.Beside }, function(launcher: number)
		return if launcher > 0 then launcher + GAP else MARGIN
	end)
	local count = State.computed(scope, { ReportStore.Shortcut }, function(shortcut: ReportStore.Shortcut?)
		return if shortcut then shortcut.Open else 0
	end)
	local mark = Motion.follow(
		scope,
		State.computed(scope, { ReportStore.IsOpen }, function(isOpen)
			return if isOpen then 1 else 0
		end),
		Motion.Pop
	)
	local badge = Motion.spring(scope, 0, Motion.Pop)
	--- Stays readable while the last one goes.
	local last = 0
	local text = State.computed(scope, { count }, function(value: number)
		last = if value > 0 then value else last
		return if last > MOST then `{MOST}+` else tostring(last)
	end)
	scope:Add(count:observe(function(value)
		badge:To(if value > 0 then 1 else 0)
	end))

	local button: TextButton
	button = IconButton(scope, {
		Icon = "Flag",
		Label = "Report a player",
		IconSize = 20,
		Color = "OnLauncher",
		LitColor = "OnLauncher",
		Radius = "Round",
		OnActivated = function()
			ReportStore.Toggle(Measure.center(button))
		end,
		Props = { Size = UDim2.fromOffset(SIDE, SIDE) },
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
	New(scope, "Frame", {
		Name = "Count",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -9, 0, 10),
		Size = State.computed(scope, { text }, function(value: string)
			return UDim2.fromOffset(if #value > 1 then BADGE + 6 else BADGE, BADGE)
		end),
		BackgroundColor3 = Theme.color("Danger"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { badge.Value }, function(value)
			return value > 0.02
		end),
		ZIndex = 3,
		Parent = button,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIScale", {
			Scale = State.computed(scope, { badge.Value }, function(value)
				return math.max(0.05, value)
			end),
		}),
		Label(scope, {
			Text = text,
			Size = "Tiny",
			Font = "SemiBold",
			Color = "OnDanger",
			Props = {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
			},
		}) :: Instance,
	})

	local root: Frame = New(scope, "Frame", {
		Name = "ReportButton",
		AnchorPoint = Vector2.new(1, 1),
		-- The height at which Roblox draws its own buttons.
		Position = State.computed(scope, { Motion.follow(scope, away, Motion.Size) }, function(pixels)
			return UDim2.new(1, -pixels, 1, -3)
		end),
		Size = UDim2.fromOffset(SIDE, SIDE),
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
		button :: Instance,
	})
	Fade(scope, root, opacity.Value)
	scope:Add(options.Beside:observe(function(launcher)
		options.Width:set(SIDE + (if launcher > 0 then GAP else MARGIN))
	end))
	shown:To(1)
	opacity:To(1)
	return root
end)
