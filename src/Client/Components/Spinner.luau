--!strict
--- A turning ring that shows something is loading. Turns until its scope ends.

local TweenService = game:GetService("TweenService")

local Client = script.Parent.Parent
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local Theme = require(Client.Theme)

export type Options = {
	--- Width and height in pixels. Defaults to 20.
	Side: number?,
	Props: New.Properties?,
}

local TURN = TweenInfo.new(0.9, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1)

--- A ring that is cut open, with one end fading out.
local TAIL = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.45, 0.35),
	NumberSequenceKeypoint.new(0.8, 1),
	NumberSequenceKeypoint.new(1, 1),
})

return Theme.component("Spinner", function(scope: Scope.Scope, options: Options): Frame
	local side = options.Side or 20
	local gradient: UIGradient = New(scope, "UIGradient", { Transparency = TAIL })
	local stroke = Shape.stroke(scope, Theme.color("Secondary"), "Focus")
	gradient.Parent = stroke
	local root: Frame = New(scope, "Frame", {
		Name = "Spinner",
		Size = UDim2.fromOffset(side, side),
	}, { Shape.corner(scope, "Round"), stroke }, options.Props)

	if not Motion.Reduced:get() then
		-- A tween, because Roblox then runs it without any script.
		local turning = scope:Add(TweenService:Create(gradient, TURN, { Rotation = 360 }))
		turning:Play()
	end
	return root
end)
