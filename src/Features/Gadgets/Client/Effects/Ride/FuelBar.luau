--!strict
--- How much fuel is left in the player's jetpack, over the lower edge of the screen. Until they have flown for the first time it
--- says how that is done.

local Dock = require("./Dock")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local Meter = require("@Client/Components/Meter")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

export type Options = {
	--- From 0 to 1.
	Left: State.State<number>,
	IsUsed: State.State<boolean>,
	IsFlown: State.State<boolean>,
	IsEndless: boolean,
}

--- What is left when it turns to a warning, and to the last of it.
local LOW, LAST = 0.45, 0.2
--- Seconds that the hint stays if they never fly.
local HINT = 12
local WIDE = 150

return function(scope: Scope.Scope, options: Options)
	local isOver = State.value(false)
	scope:Delay(HINT, function()
		isOver:set(true)
	end)
	local isHinting = State.computed(scope, { options.IsFlown, isOver }, function(isFlown, over)
		return not isFlown and not over
	end)
	local isTouch = Dock.Touch(scope)
	Dock.Bar(scope, {
		Name = "Fuel",
		Order = 1,
		IsShown = State.computed(scope, { options.IsUsed, isHinting }, function(isUsed, hints)
			return hints or (isUsed and not options.IsEndless)
		end),
		Content = {
			Label(scope, {
				Text = State.computed(scope, { isHinting, isTouch }, function(hints, touch)
					return if not hints
						then "Fuel"
						elseif touch then "Hold jump in the air to fly"
						else "Jetpack"
				end),
				Font = "Medium",
				Props = {
					LayoutOrder = 1,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 20),
				},
			}) :: Instance,
			New(scope, "Frame", {
				Name = "Hint",
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 20),
				Visible = State.computed(scope, { isHinting, isTouch }, function(hints, touch)
					return hints and not touch
				end),
			}, {
				KeyHint(scope, {
					Key = Dock.Key(scope, "Space", "A"),
					Label = "Hold in the air to fly",
				}) :: Instance,
			}),
			Meter(scope, {
				Content = State.computed(scope, {
					options.Left,
					Theme.color("Accent"),
					Theme.color("Warning"),
					Theme.color("Danger"),
				}, function(left, full, low, last): Meter.Content
					return {
						Max = 1,
						Parts = {
							{
								Key = "fuel",
								Value = left,
								Color = if left > LOW then full elseif left > LAST then low else last,
							},
						},
					}
				end),
				Props = {
					LayoutOrder = 3,
					Size = UDim2.fromOffset(WIDE, 8),
					Visible = State.computed(scope, { isHinting }, function(hints)
						return not hints
					end),
				},
			}) :: Instance,
		},
	})
end
