--!strict
--[[
	A dim block in the place of something that is still loading, with a light passing over it.

		Skeleton(scope, { Props = { Size = UDim2.new(0.6, 0, 0, 12), Parent = row } })
]]

local TweenService = game:GetService("TweenService")

local Client = script.Parent.Parent
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local Theme = require(Client.Theme)

export type Options = { Props: New.Properties? }

local PASS = TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1)

--- See-through except for a band in the middle.
local BAND = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 1),
})

return Theme.component("Skeleton", function(scope: Scope.Scope, options: Options): Frame
	local light: UIGradient = New(scope, "UIGradient", { Transparency = BAND, Offset = Vector2.new(-1, 0) })
	local root: Frame = New(scope, "Frame", {
		Name = "Skeleton",
		BackgroundColor3 = Theme.color("Hover"),
		BackgroundTransparency = 0.3,
	}, {
		Shape.corner(scope, "Chip"),
		New(scope, "Frame", {
			Name = "Light",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Theme.color("Line"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Chip"), light }),
	}, options.Props)

	if not Motion.Reduced:get() then
		local passing = scope:Add(TweenService:Create(light, PASS, { Offset = Vector2.new(1, 0) }))
		passing:Play()
	end
	return root
end)
