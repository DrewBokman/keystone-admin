--!strict
--[[
	Large words in the upper middle of the screen, such as "You're it!" and the last seconds before a game begins. They pop in,
	stay for a moment and make room for the next one.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Shows words. With nil the ones that are there go away.
export type Show = (call: GameTypes.Call?, seconds: number?) -> ()

local COLORS = { good = "Success", bad = "Danger", plain = "Text" }
--- Seconds that words stay, and in which they fade.
local STAYS, FADES = 2.4, 0.3
--- How much larger than the largest text of the theme they are, and how large they are when they come and go.
local SIZE, FROM = 1.55, 0.7
--- Pixels from the top to their middle, at least.
local TOP = 178

--- An outline that keeps words readable over anything.
local function outline(scope: Scope.Scope, clear: State.State<number>): Instance
	return New(scope, "UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
		BorderStrokePosition = Enum.BorderStrokePosition.Outer,
		LineJoinMode = Enum.LineJoinMode.Round,
		Thickness = 2,
		Color = Theme.color("Base"),
		Transparency = State.computed(scope, { clear }, function(value)
			return 0.25 + 0.75 * value
		end),
	})
end

return function(scope: Scope.Scope, layer: Instance): Show
	local current: Scope.Scope? = nil
	return function(call, seconds)
		if current then
			current:Destroy()
			current = nil
		end
		if not call then
			return
		end
		local own = scope:Child()
		current = own
		local opacity = Motion.fade(own, 0)
		local scale = Motion.spring(own, FROM, Motion.Pop)
		opacity:To(1)
		scale:To(1)
		local clear = State.computed(own, { opacity.Value }, function(value)
			return 1 - value
		end)
		local function line(
			name: string,
			text: string,
			size: string,
			color: string,
			font: string,
			y: number,
			height: number,
			grows: number,
			at: Enum.TextYAlignment?
		)
			local label = Label(own, {
				Text = text,
				Size = size,
				Color = color,
				Font = font,
				Props = {
					Name = name,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.new(0.5, 0, 0, y),
					Size = UDim2.new(1 / grows, -24, 0, height),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextYAlignment = at or Enum.TextYAlignment.Center,
					TextWrapped = true,
					TextTruncate = Enum.TextTruncate.None,
					TextTransparency = clear,
				},
			})
			outline(own, clear).Parent = label
			New(own, "UIScale", {
				Scale = State.computed(own, { scale.Value }, function(value)
					return math.max(value * grows, 0.01)
				end),
				Parent = label,
			})
			return label
		end
		New(own, "Frame", {
			Name = "Call",
			AnchorPoint = Vector2.new(0.5, 0.5),
			-- Below the time, the line under it and the pointer to a checkpoint, also on a phone that lies.
			Position = State.computed(own, { Device.Viewport }, function(size: Vector2)
				return UDim2.new(0.5, 0, 0, math.max(math.round(size.Y * 0.28), TOP))
			end),
			Size = UDim2.new(1, 0, 0, 90),
			Parent = layer,
		}, {
			line("Text", call.Text, "Display", COLORS[call.Tone] or "Text", "SemiBold", 30, 36, SIZE) :: Instance,
			-- Room for a second line, which an upright phone needs. The first one stays where it is.
			line("Detail", call.Detail or "", "Title", "Text", "Medium", 88, 56, 1, Enum.TextYAlignment.Top) :: Instance,
		})
		own:Delay(seconds or STAYS, function()
			opacity:To(0)
			scale:To(FROM, Motion.Close)
			own:Delay(FADES, function()
				own:Destroy()
			end)
		end)
	end
end
