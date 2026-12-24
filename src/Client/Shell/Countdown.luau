--!strict
--[[
	The running countdown, as a pill in the middle of the top bar.

	The server puts the moment it ends in an attribute on Workspace, on the clock that every
	device shares. That way late joiners see it too, and it disappears when the attribute does.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Counter = require(Client.Components.Counter)
local Fade = require(Client.Components.Fade)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- Covers the free part of the top bar.
	Layer: ScreenGui,
}

local ATTRIBUTE = "Keystone_Countdown"
local HEIGHT = 36
--- The time changes colour, and jumps every second, for this many last seconds.
local URGENT_SECONDS = 10

--- Minutes and seconds, such as "1:05".
local function format(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

return Theme.component("Countdown", function(scope: Scope.Scope, options: Options): Frame
	--- Whole seconds left, or 0 once it is over.
	local left = State.value(0)
	local shown = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	local jump = Motion.spring(scope, 1, Motion.Pop)

	local color = State.computed(
		scope,
		{ left, Theme.color("Warning"), Theme.color("Text") },
		function(seconds, warning, text)
			return if seconds <= URGENT_SECONDS then warning else text
		end
	)
	local root: Frame = New(scope, "Frame", {
		Name = "Countdown",
		AnchorPoint = Vector2.new(0.5, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		-- In line with Roblox's top bar buttons, which are taller and sit low in the bar.
		Position = State.computed(scope, { shown.Value }, function(value)
			return UDim2.new(0.5, 0, 1, -7 - 16 * (1 - value))
		end),
		Size = UDim2.fromOffset(0, HEIGHT),
		BackgroundColor3 = Theme.color("Base"),
		BackgroundTransparency = Theme.token("Surface", "Solid"),
		Visible = State.computed(scope, { opacity.Value }, function(value)
			return value > 0
		end),
		Parent = options.Layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.stroke(scope),
		Shape.padding(scope, 0, 4),
		Shape.row(scope, 2),
		New(scope, "UIScale", { Scale = jump.Value }),
		Label(scope, {
			Text = State.computed(scope, { left }, function(seconds)
				return if seconds > 0 then "Countdown" else "Time is up"
			end),
			Color = "Secondary",
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Counter(scope, {
			Text = State.computed(scope, { left }, format),
			Size = "Title",
			Color = color,
			Font = "SemiBold",
			Props = {
				Name = "Time",
				LayoutOrder = 2,
				Visible = State.computed(scope, { left }, function(seconds)
					return seconds > 0
				end),
			},
		}) :: Instance,
	})
	Fade(scope, root, opacity.Value)

	--- Works out the time left. Returns the seconds until that has to change, or nil when it is over.
	local function draw(ends: number): number?
		local exact = ends - Workspace:GetServerTimeNow()
		local seconds = math.max(0, math.ceil(exact))
		if seconds ~= left:get() and seconds <= URGENT_SECONDS and opacity:Target() == 1 then
			jump:Push(1.6)
		end
		left:set(seconds)
		return if seconds > 0 then exact - (seconds - 1) else nil
	end

	local ticking = scope:Child()
	local function update()
		ticking:Clear()
		local ends = Workspace:GetAttribute(ATTRIBUTE)
		local isRunning = type(ends) == "number"
		if type(ends) == "number" then
			ticking:Add(task.spawn(function()
				local wait = draw(ends)
				while wait do
					task.wait(wait)
					wait = draw(ends)
				end
			end))
		end
		shown:To(if isRunning then 1 else 0, if isRunning then Motion.Open else Motion.Close)
		opacity:To(if isRunning then 1 else 0)
	end
	scope:Connect(Workspace:GetAttributeChangedSignal(ATTRIBUTE), update)
	update()
	return root
end)
