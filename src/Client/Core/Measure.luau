--!strict
--[[
	Sizes in the units that Size and Position use.

	AbsoluteSize includes every UIScale above an instance, so while a window is growing open it
	is smaller than what was asked for. These functions take that out again.
]]

local Measure = {}

--- How much larger the instance is drawn than its own units, because of UIScales.
function Measure.scale(instance: Instance): number
	local scale = 1
	local current: Instance? = instance
	while current and not current:IsA("LayerCollector") do
		local modifier = current:FindFirstChildOfClass("UIScale")
		if modifier then
			scale *= modifier.Scale
		end
		current = current.Parent
	end
	return math.max(scale, 0.001)
end

--- Size without any UIScale, to the nearest quarter pixel. Pass the scale if it is known already.
function Measure.size(object: GuiObject, scale: number?): Vector2
	local size = object.AbsoluteSize / (scale or Measure.scale(object))
	return Vector2.new(math.round(size.X * 4) / 4, math.round(size.Y * 4) / 4)
end

--- Middle of an object on the screen.
function Measure.center(object: GuiObject): Vector2
	return object.AbsolutePosition + object.AbsoluteSize / 2
end

return Measure
