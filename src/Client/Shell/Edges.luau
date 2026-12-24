--!strict
--[[
	The sides and corners of a window that can be pulled to change its size. They reach a little out of the window, so
	that they are easy to get hold of without covering what is in it, and light up under the pointer.

		Edges(scope, { Root = window, Visible = isResizable, OnPress = function(side, input) ... end })
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Input = require(Client.Core.Input)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Root: GuiObject,
	Visible: State.State<boolean>,
	--- The side is -1, 0 or 1 in each direction: (-1, 0) is the left one and (1, 1) the corner at the bottom right.
	OnPress: (side: Vector2, input: InputObject) -> (),
}

export type Edges = {
	--- Keeps a side lit while it is being pulled, wherever the pointer is. Nil when that is over.
	Hold: (side: Vector2?) -> (),
}

--- How far they reach out of the window and into it, for a mouse and for fingers.
local OUT, OUT_ON_TOUCH = 7, 16
local IN = 3
--- Corners go further along both sides.
local CORNER = 14
local LINE = 2

return function(scope: Scope.Scope, options: Options): Edges
	local held = State.value(nil :: Vector2?)
	local out = State.computed(scope, { Device.Input }, function(input): number
		return if input == "touch" then OUT_ON_TOUCH else OUT
	end)

	--- Which sides are lit: by corners both of theirs.
	local hovered = State.value(nil :: Vector2?)
	local lit = State.computed(scope, { held, hovered }, function(pulled, under): Vector2
		return pulled or under or Vector2.zero
	end)

	for _, side in { Vector2.new(-1, 0), Vector2.new(1, 0), Vector2.new(0, -1), Vector2.new(0, 1) } do
		local isLit = State.computed(scope, { lit }, function(is: Vector2)
			return (side.X ~= 0 and is.X == side.X) or (side.Y ~= 0 and is.Y == side.Y)
		end)
		local strength = Motion.fade(scope, 0)
		scope:Add(isLit:onChange(function(is)
			strength:To(if is then 1 else 0)
		end))
		New(scope, "Frame", {
			Name = "Edge",
			AnchorPoint = (side + Vector2.one) / 2,
			Position = UDim2.fromScale((side.X + 1) / 2, (side.Y + 1) / 2),
			-- Stops where the round corners begin.
			Size = State.computed(scope, { Theme.radius("Surface") }, function(radius: UDim)
				local less = -2 * radius.Offset
				return if side.X ~= 0 then UDim2.new(0, LINE, 1, less) else UDim2.new(1, less, 0, LINE)
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = State.computed(scope, { strength.Value }, function(value)
				return 1 - value
			end),
			ZIndex = 9,
			Parent = options.Root,
		}, { Shape.corner(scope, "Round") })
	end

	local function handle(side: Vector2)
		local isCorner = side.X ~= 0 and side.Y ~= 0
		local object: Frame
		object = New(scope, "Frame", {
			Name = `Resize{side.X} {side.Y}`,
			AnchorPoint = (side + Vector2.one) / 2,
			Position = State.computed(scope, { out }, function(reach: number)
				return UDim2.new((side.X + 1) / 2, side.X * reach, (side.Y + 1) / 2, side.Y * reach)
			end),
			Size = State.computed(scope, { out }, function(reach: number)
				if isCorner then
					return UDim2.fromOffset(reach + CORNER, reach + CORNER)
				end
				local thick = reach + IN
				return if side.X ~= 0 then UDim2.new(0, thick, 1, 0) else UDim2.new(1, 0, 0, thick)
			end),
			-- Above the contents, and corners above sides.
			ZIndex = if isCorner then 11 else 10,
			Active = true,
			Visible = options.Visible,
			Parent = options.Root,
		})
		scope:Connect(object.MouseEnter, function()
			-- Touches enter too, but don't always leave.
			if Device.Input:get() ~= "touch" then
				hovered:set(side)
			end
		end)
		scope:Connect(object.MouseLeave, function()
			if hovered:get() == side then
				hovered:set(nil)
			end
		end)
		scope:Connect(object.InputBegan, function(input: InputObject)
			if Input.isPrimary(input) then
				options.OnPress(side, input)
			end
		end)
	end
	for x = -1, 1 do
		for y = -1, 1 do
			if x ~= 0 or y ~= 0 then
				handle(Vector2.new(x, y))
			end
		end
	end
	scope:Add(options.Visible:onChange(function(isVisible)
		if not isVisible then
			hovered:set(nil)
		end
	end))

	return {
		Hold = function(side)
			held:set(side)
		end,
	}
end
