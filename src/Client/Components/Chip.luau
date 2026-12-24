--!strict
--[[
	A small label for a person, role or value.

		Chip(scope, { Label = "Bob", UserId = 2 })                -- with their headshot
		Chip(scope, { Label = "Moderator", Dot = roleColor })     -- with a role's colour

	Components/ChipRow.luau shows a changing number of them.
]]

local Client = script.Parent.Parent
local Avatar = require(script.Parent.Avatar)
local Label = require(script.Parent.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Label: State.Can<string>,
	UserId: State.Can<number>?,
	Dot: State.Can<Color3>?,
	--- Colour token of the label. Defaults to "Text".
	Color: string?,
	--- Longest the label can get before it is cut, in pixels. Defaults to 160.
	MaxWidth: number?,
	Props: New.Properties?,
}

local HEIGHT = 24
local AVATAR = 18

return Theme.component("Chip", function(scope: Scope.Scope, options: Options): Frame
	local label = Label(scope, {
		Text = options.Label,
		Size = "Small",
		Color = options.Color,
		Font = "Medium",
		Props = { LayoutOrder = 2 },
	})
	New(scope, "UISizeConstraint", {
		MaxSize = Vector2.new(options.MaxWidth or 160, math.huge),
		Parent = label,
	})
	local children: { Instance } = {
		Shape.corner(scope, "Chip"),
		Shape.padding(scope, 0, 2, 0, if options.UserId then 0.75 else 2),
		Shape.row(scope, 1.5),
		label,
	}
	if options.UserId then
		table.insert(
			children,
			Avatar(scope, {
				UserId = options.UserId,
				Name = options.Label,
				Side = AVATAR,
				Props = { LayoutOrder = 1 },
			})
		)
	elseif options.Dot then
		table.insert(
			children,
			New(scope, "Frame", {
				Name = "Dot",
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = options.Dot,
				BackgroundTransparency = 0,
				LayoutOrder = 1,
			}, { Shape.corner(scope, "Round") })
		)
	end
	return New(scope, "Frame", {
		Name = "Chip",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		BackgroundColor3 = Theme.color("Hover"),
		BackgroundTransparency = 0,
	}, children, options.Props)
end)
