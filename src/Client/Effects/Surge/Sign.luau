--!strict
--[[
	A small sign over the tools at the lower edge of the screen, with a bar, for what somebody has to watch while something has
	them: the air that is left under water, or how much of the snow over them they have dug away.

		Sign(scope, { Name = "Breath", Usual = "Air", Icon = bubbles, Color = color, Share = share, Words = words, IsShown = isShown })
]]

local Players = game:GetService("Players")

local Device = require("@Client/Core/Device")
local Fade = require("@Client/Components/Fade")
local Label = require("@Client/Components/Label")
local Meter = require("@Client/Components/Meter")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local Signs = require("./Signs")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

export type Options = {
	Name: string,
	--- What it says while there is nothing to do, and else what Words says, unless that is empty.
	Usual: string,
	Words: State.State<string>,
	--- 16 pixels, left of the words.
	Icon: (scope: Scope.Scope) -> Instance,
	Color: State.State<Color3>,
	--- How full the bar is, from 0 to 1.
	Share: State.State<number>,
	IsShown: State.State<boolean>,
}

--- Pixels of the bar, and from the lower edge of the screen to the sign: over the tools that somebody carries, and on phones
--- over the jump button as well.
local BAR, HIGH, HIGH_ON_PHONES = Vector2.new(132, 6), 104, 98
local HEIGHT = 36

return function(scope: Scope.Scope, options: Options)
	local gui = (Players.LocalPlayer :: Player):FindFirstChildOfClass("PlayerGui")
	if not gui then
		return
	end
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = `Keystone{options.Name}`,
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = gui,
	})
	local opacity = Motion.fade(scope, 0)
	local shown = Motion.spring(scope, 0, Motion.Open)
	local isCounted = false
	local function count(is: boolean)
		if is ~= isCounted then
			isCounted = is
			Signs:set(Signs:get() + (if is then 1 else -1))
		end
	end
	scope:Add(function()
		count(false)
	end)
	scope:Add(options.IsShown:observe(function(is)
		count(is)
		opacity:To(if is then 1 else 0)
		shown:To(if is then 1 else 0, if is then Motion.Open else Motion.Close)
	end))
	local root: Frame = New(scope, "Frame", {
		Name = options.Name,
		AnchorPoint = Vector2.new(0.5, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		Position = State.computed(scope, { shown.Value, Device.Compact }, function(value, isCompact)
			return UDim2.new(0.5, 0, 1, -(if isCompact then HIGH_ON_PHONES else HIGH) + 14 * (1 - value))
		end),
		BackgroundColor3 = Theme.color("Base"),
		BackgroundTransparency = Theme.token("Surface", "Solid"),
		Visible = State.computed(scope, { opacity.Value }, function(value)
			return value > 0
		end),
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.stroke(scope),
		Shape.padding(scope, 0, 4),
		Shape.row(scope, 2.5),
		options.Icon(scope) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { options.Words }, function(text)
				return if text == "" then options.Usual else text
			end),
			Color = State.computed(
				scope,
				{ options.Words, Theme.color("Secondary"), Theme.color("Text") },
				function(text, calm, loud)
					return if text == "" then calm else loud
				end
			),
			Font = "Medium",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
		Meter(scope, {
			Content = State.computed(
				scope,
				{ options.Share, options.Color },
				function(left, tint): Meter.Content
					return { Id = "left", Max = 1, Parts = { { Key = "left", Value = left, Color = tint } } }
				end
			),
			Props = { Size = UDim2.fromOffset(BAR.X, BAR.Y), LayoutOrder = 3 },
		}) :: Instance,
	})
	Fade(scope, root, opacity.Value)
end
