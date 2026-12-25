--!strict
--[[
	One line at the bottom of a picture that says what can be done, and fades away by itself.

		Hint(scope, layer, "Tap to skip", 4)
]]

local Client = script.Parent.Parent.Parent
local Label = require(Client.Components.Label)
local Look = require(script.Parent.Look)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)

return function(scope: Scope.Scope, layer: ScreenGui, text: string, seconds: number)
	local shown = Motion.fade(scope, 0)
	New(scope, "Frame", {
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -28),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = Look.Black,
		BackgroundTransparency = State.computed(scope, { shown.Value }, function(value: number)
			return 1 - 0.55 * value
		end),
		ZIndex = 5,
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.padding(scope, 2, 4),
		Label(scope, {
			Text = text,
			Font = "Medium",
			Color = State.value(Look.White) :: any,
			Props = {
				TextTransparency = State.computed(scope, { shown.Value }, function(value: number)
					return 1 - value
				end),
			},
		}) :: Instance,
	})
	shown:To(1)
	scope:Delay(seconds, function()
		shown:To(0)
	end)
end
