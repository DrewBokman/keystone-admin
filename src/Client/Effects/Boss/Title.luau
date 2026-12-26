--!strict
--[[
	Its name in huge letters while it roars for the first time, between two lines that run apart, and what to do below that.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Seconds that it stays, and in which it goes.
local STAYS, GOES = 3.4, 0.35
--- How much larger than the largest text of the theme the name is, on a small screen too, and pixels of a line.
local SIZE, SMALL, LINE = 2.1, 1.35, 340
local ARRIVES: Motion.Preset = { Speed = 13, Bounce = 0.18 }

--- Pixels from the bottom to the end of it: over the health of this player with a mouse, and lower where that is at the top.
local OVER, SMALL_OVER = 150, 62

return function(scope: Scope.Scope, layer: Instance, name: string, detail: string)
	local own = scope:Child()
	local scale = Motion.spring(own, 1.7, ARRIVES)
	local wide = Motion.spring(own, 0, ARRIVES)
	local opacity = Motion.fade(own, 0)
	scale:To(1)
	wide:To(1)
	opacity:To(1)
	local isSmall = State.computed(own, { Device.Viewport }, function(size: Vector2)
		return size.X < 700 or size.Y < 480
	end)
	local clear = State.computed(own, { opacity.Value }, function(value)
		return 1 - value
	end)
	local frame = New(own, "Frame", {
		Name = "Title",
		-- In the lower part of the screen, since all of the giant has to be seen while it roars.
		AnchorPoint = Vector2.new(0.5, 1),
		Position = State.computed(own, { isSmall }, function(small)
			return UDim2.new(0.5, 0, 1, if small then -SMALL_OVER else -OVER)
		end),
		Size = UDim2.new(1, 0, 0, 130),
		Parent = layer,
	})
	New(own, "UIScale", {
		Scale = State.computed(own, { isSmall }, function(small)
			return if small then 0.72 else 1
		end),
		Parent = frame,
	})
	local function outline(label: Instance)
		New(own, "UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			BorderStrokePosition = Enum.BorderStrokePosition.Outer,
			LineJoinMode = Enum.LineJoinMode.Round,
			Thickness = 2,
			Color = Theme.color("Base"),
			Transparency = State.computed(own, { clear }, function(value)
				return 0.2 + 0.8 * value
			end),
			Parent = label,
		})
	end
	local big = Label(own, {
		Text = string.upper(name),
		Size = "Display",
		Font = "SemiBold",
		Props = {
			Name = "Name",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, 46),
			Size = UDim2.new(1 / SIZE, -24, 0, 40),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			TextTransparency = clear,
			Parent = frame,
		},
	})
	outline(big)
	New(own, "UIScale", {
		Scale = State.computed(own, { scale.Value, isSmall }, function(value, small)
			return math.max(value * (if small then SIZE * SMALL / SIZE * 1.2 else SIZE), 0.01)
		end),
		Parent = big,
	})
	for _, y in { 2, 88 } do
		New(own, "Frame", {
			Name = "Line",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, y),
			Size = State.computed(own, { wide.Value }, function(value)
				return UDim2.fromOffset(math.round(LINE * math.max(value, 0)), 3)
			end),
			BackgroundColor3 = Theme.color("Danger"),
			BackgroundTransparency = clear,
			Parent = frame,
		}, {
			New(own, "UIGradient", {
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.3, 0),
					NumberSequenceKeypoint.new(0.7, 0),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})
	end
	outline(Label(own, {
		Text = detail,
		Size = "Title",
		Font = "Medium",
		Props = {
			Name = "Detail",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 96),
			Size = UDim2.new(1, -24, 0, 30),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = clear,
			Parent = frame,
		},
	}))
	own:Delay(STAYS, function()
		opacity:To(0)
		wide:To(0, Motion.Close)
		own:Delay(GOES, function()
			own:Destroy()
		end)
	end)
end
