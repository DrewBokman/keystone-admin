--!strict
--[[
	What lies around a picture: black bars above and below it, or a frame as of a printed photo.

		Bars(scope, layer, kind)        -- a state: "none", "wide", "square", "print"

	Wide is 2.39 to 1, as in the cinema. The layer has to cover the whole screen.
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

export type Kind = "none" | "wide" | "square" | "print"

--- Width divided by height.
local WIDE = 2.39
--- The least that a bar takes of the height on a screen that is as wide as the cinema already.
local LEAST = 0.06
--- The edges of a print as a part of the shorter side, and how much more there is below it.
local EDGE, BELOW = 0.045, 2.6

--- Pixels of the bars: above, below, and at each side.
local function measure(kind: Kind, screen: Vector2): (number, number, number)
	if kind == "wide" then
		local bar = math.max((screen.Y - screen.X / WIDE) / 2, screen.Y * LEAST)
		-- On a phone held upright that would leave a slit.
		bar = math.min(bar, screen.Y * 0.2)
		return bar, bar, 0
	elseif kind == "square" then
		local side = math.min(screen.X, screen.Y)
		return (screen.Y - side) / 2, (screen.Y - side) / 2, (screen.X - side) / 2
	elseif kind == "print" then
		local edge = math.min(screen.X, screen.Y) * EDGE
		return edge, edge * BELOW, edge
	end
	return 0, 0, 0
end

return function(scope: Scope.Scope, layer: ScreenGui, kind: State.State<any>)
	local screen = State.value(layer.AbsoluteSize)
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		screen:set(layer.AbsoluteSize)
	end)
	--- The pixels of one of them, which it slides to.
	local function follow(which: number): State.State<number>
		return Motion.follow(
			scope,
			State.computed(scope, { kind, screen }, function(now: Kind, size: Vector2)
				return math.max(0, (select(which, measure(now, size))))
			end),
			Motion.Size
		)
	end
	local above, below, side = follow(1), follow(2), follow(3)
	-- Stays white while a print goes away.
	local isPrint = false
	local color = State.computed(scope, { kind }, function(which: Kind)
		if which ~= "none" then
			isPrint = which == "print"
		end
		return if isPrint then Look.Paper else Look.Black
	end)
	local function bar(
		name: string,
		anchor: Vector2,
		place: UDim2,
		pixels: State.State<number>,
		size: (pixels: number) -> UDim2
	)
		New(scope, "Frame", {
			Name = name,
			AnchorPoint = anchor,
			Position = place,
			Size = State.computed(scope, { pixels }, size),
			BackgroundColor3 = color,
			BackgroundTransparency = 0,
			ZIndex = 2,
			Parent = layer,
		})
	end
	bar("Above", Vector2.zero, UDim2.new(), above, function(value)
		return UDim2.new(1, 0, 0, math.max(value, 0))
	end)
	bar("Below", Vector2.yAxis, UDim2.fromScale(0, 1), below, function(value)
		return UDim2.new(1, 0, 0, math.max(value, 0))
	end)
	bar("Left", Vector2.zero, UDim2.new(), side, function(value)
		return UDim2.new(0, math.max(value, 0), 1, 0)
	end)
	bar("Right", Vector2.xAxis, UDim2.fromScale(1, 0), side, function(value)
		return UDim2.new(0, math.max(value, 0), 1, 0)
	end)
end
