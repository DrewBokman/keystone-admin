--!strict
--[[
	A box with a check mark that draws itself. Pressing it is up to whatever it is in, such as a
	row of a list.

		Checkbox(scope, { Checked = isPicked, Props = { Parent = row.Button } })

	With Round it is a circle with a dot, for when only one of several can be picked.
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
	Round: boolean?,
	Props: New.Properties?,
}

local SIDE = 20
--- Of the dot in a round one, compared to the circle.
local DOT = 0.5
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
	local corner = if options.Round then "Round" else "Chip"
	local part = if options.Round then DOT else 1
	local children: { Instance } = {
		Shape.corner(scope, corner),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		New(scope, "Frame", {
			Name = "Fill",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = State.computed(scope, { fill }, function(value)
				local side = math.max(value, 0) * part
				return UDim2.fromScale(side, side)
			end),
			Visible = State.computed(scope, { fill }, function(value)
				return value > 0.01
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, corner) }),
	}
	if not options.Round then
		table.insert(
			children,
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
			}) :: Instance
		)
	end
	return New(scope, "Frame", {
		Name = "Checkbox",
		Size = UDim2.fromOffset(SIDE, SIDE),
	}, children, options.Props)
end)
