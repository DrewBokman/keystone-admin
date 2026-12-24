--!strict
--[[
	A box with a check mark that draws itself. Pressing it is up to whatever it is in, such as a
	row of a list.

		Checkbox(scope, { Checked = isPicked, Props = { Parent = row.Button } })
]]

local Client = script.Parent.Parent
local Icon = require(script.Parent.Icon)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Checked: State.State<boolean>,
	--- It can't be checked.
	Disabled: State.Can<boolean>?,
	Props: New.Properties?,
}

local SIDE = 20
local DRAW: Motion.Preset = { Speed = 26, Bounce = 0 }

return Theme.component("Checkbox", function(scope: Scope.Scope, options: Options): Frame
	local filled = State.computed(scope, { options.Checked }, function(checked)
		return if checked then 1 else 0
	end)
	local fill = Motion.follow(scope, filled, Motion.Pop)
	local line = State.computed(scope, {
		options.Checked,
		State.from(options.Disabled or false),
		Theme.color("Accent"),
		Theme.color("Secondary"),
		Theme.color("Line"),
	}, function(checked, disabled, accent, rest, faint): Color3
		return if checked then accent elseif disabled then faint else rest
	end)
	return New(scope, "Frame", {
		Name = "Checkbox",
		Size = UDim2.fromOffset(SIDE, SIDE),
	}, {
		Shape.corner(scope, "Chip"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		New(scope, "Frame", {
			Name = "Fill",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = State.computed(scope, { fill }, function(value)
				return UDim2.fromScale(math.max(value, 0), math.max(value, 0))
			end),
			Visible = State.computed(scope, { fill }, function(value)
				return value > 0.01
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Chip") }),
		Icon(scope, {
			Name = "Check",
			Size = 14,
			Color = Theme.color("Base"),
			Drawn = Motion.follow(scope, filled, DRAW),
			Props = {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				ZIndex = 2,
			},
		}) :: Instance,
	}, options.Props)
end)
