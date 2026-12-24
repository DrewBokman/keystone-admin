--!strict
--[[
	The small pieces that go in the children of almost everything: rounded corners, outlines,
	padding and layouts. Sizes and colours are named after theme tokens, distances are in steps
	of 4 pixels.

		New(scope, "Frame", { ... }, {
			Shape.corner(scope, "Control"),
			Shape.stroke(scope),
			Shape.padding(scope, 2, 3),
			Shape.row(scope, 2),
		})
]]

local Client = script.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Scope = Scope.Scope

local Shape = {}

--- Rounds corners by a radius token, or fully with "Round".
function Shape.corner(scope: Scope, radius: string): UICorner
	return New(scope, "UICorner", { CornerRadius = Theme.radius(radius) })
end

--- An outline inside the edge. Thickness names a stroke token.
function Shape.stroke(scope: Scope, color: State.Can<Color3>?, thickness: string?): UIStroke
	return New(scope, "UIStroke", {
		Color = color or Theme.color("Line"),
		Thickness = Theme.token("Strokes", thickness or "Line"),
	})
end

--- Space inside the edges: vertical and horizontal, or top, right, bottom and left.
function Shape.padding(scope: Scope, top: number, right: number, bottom: number?, left: number?): UIPadding
	return New(scope, "UIPadding", {
		PaddingTop = Theme.space(top),
		PaddingRight = Theme.space(right),
		PaddingBottom = Theme.space(bottom or top),
		PaddingLeft = Theme.space(left or right),
	})
end

--- Children side by side, centred vertically.
function Shape.row(scope: Scope, gap: number, properties: New.Properties?): UIListLayout
	return New(scope, "UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = Theme.space(gap),
	}, nil, properties)
end

--- Children below one another.
function Shape.column(scope: Scope, gap: number, properties: New.Properties?): UIListLayout
	return New(scope, "UIListLayout", { Padding = Theme.space(gap) }, nil, properties)
end

--- Makes a child of a row or column take the space that is left.
function Shape.fill(scope: Scope): UIFlexItem
	return New(scope, "UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill })
end

--- What marks an object as selected with a gamepad. For SelectionImageObject.
function Shape.selection(scope: Scope, radius: string): Frame
	return New(scope, "Frame", { Size = UDim2.fromScale(1, 1) }, {
		Shape.corner(scope, radius),
		New(scope, "UIStroke", {
			Color = Theme.color("Accent"),
			Thickness = Theme.token("Strokes", "Focus"),
			BorderStrokePosition = Enum.BorderStrokePosition.Outer,
		}),
	})
end

return Shape
