--!strict
--[[
	A key and what it does, e.g. a "Tab" key cap followed by "Complete".

		KeyHint(scope, { Key = "Tab", Label = "Complete" })

	Hidden on touch screens, which have no keys.
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Label = require(script.Parent.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- As printed on the key. A state can name another one for gamepads.
	Key: State.Can<string>,
	Label: State.Can<string>?,
	Props: New.Properties?,
}

local HEIGHT = 20

return Theme.component("KeyHint", function(scope: Scope.Scope, options: Options): Frame
	local children: { Instance } = {
		Shape.row(scope, 1.5),
		New(scope, "TextLabel", {
			Name = "Key",
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			LayoutOrder = 1,
			BackgroundColor3 = Theme.color("Hover"),
			BackgroundTransparency = 0,
			Text = options.Key,
			TextSize = Theme.textSize("Tiny"),
			TextColor3 = Theme.color("Secondary"),
			FontFace = Theme.font("Medium"),
		}, { Shape.corner(scope, "Chip"), Shape.padding(scope, 0, 1.5) }),
	}
	if options.Label then
		table.insert(
			children,
			Label(scope, {
				Text = options.Label,
				Size = "Small",
				Color = "Secondary",
				Props = { LayoutOrder = 2 },
			})
		)
	end
	return New(scope, "Frame", {
		Name = "KeyHint",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		Visible = State.computed(scope, { Device.Input }, function(input)
			return input ~= "touch"
		end),
	}, children, options.Props)
end)
