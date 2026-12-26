--!strict
--[[
	How a number went over the last while: a row of thin columns, the latest at the right. They rise and fall to a new
	value, and the highest a full column stands for never is below Max.

		Sparkline(scope, { Values = history, Steps = 30, Max = 40, Props = { Size = UDim2.fromOffset(120, 28) } })
]]

local Client = script.Parent.Parent
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- Oldest first. Fewer than there are columns leave the left ones low.
	Values: State.State<{ number }>,
	--- How many columns there are.
	Steps: number,
	Max: number,
	--- Give it a Size.
	Props: New.Properties?,
}

--- Part of its room that a column takes.
local WIDTH = 0.6
--- The widest that one gets, in pixels. A few in a wide row would only be blobs.
local WIDEST = 14
--- Height of a column without a value, in pixels.
local LEAST = 2
local GLIDE: Motion.Preset = { Speed = 12, Bounce = 0 }

return Theme.component("Sparkline", function(scope: Scope.Scope, options: Options): Frame
	local steps = options.Steps
	local highest = State.computed(scope, { options.Values }, function(values: { number })
		local most = options.Max
		for _, value in values do
			most = math.max(most, value)
		end
		return most
	end)
	local root: Frame = New(scope, "Frame", { Name = "Sparkline" }, nil, options.Props)
	for step = 1, steps do
		local value = State.computed(scope, { options.Values }, function(values: { number })
			return values[#values - (steps - step)] or 0
		end)
		local share = State.computed(scope, { value, highest }, function(own: number, most: number)
			return own / most
		end)
		New(scope, "Frame", {
			Name = "Column",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale((step - 0.5) / steps, 1),
			Size = State.computed(scope, { Motion.follow(scope, share, GLIDE) }, function(height)
				return UDim2.new(WIDTH / steps, 0, height, LEAST)
			end),
			BackgroundColor3 = State.computed(
				scope,
				{ value, Theme.color("Secondary"), Theme.color("Line") },
				function(own, lit, rest)
					return if own > 0 then lit else rest
				end
			),
			BackgroundTransparency = 0,
			Parent = root,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UISizeConstraint", { MaxSize = Vector2.new(WIDEST, math.huge) }),
		})
	end
	return root
end)
