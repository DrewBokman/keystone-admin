--!strict
--- Reads presses and drags the same way for mouse and touch.

local UserInputService = game:GetService("UserInputService")

local Scope = require(script.Parent.Scope)

export type Drag = {
	--- Called with how far the pointer is from where it started.
	OnMove: (delta: Vector2) -> (),
	--- Let go. The velocity is in pixels per second, zero after holding still.
	OnEnd: (delta: Vector2, velocity: Vector2) -> (),
}

local Input = {}

--- Moving less than this is a click or tap rather than a drag.
Input.TAP_DISTANCE = 8

--- The speed at the end of a drag is measured over this many seconds.
local VELOCITY_SECONDS = 0.08

function Input.isPrimary(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

--- Follows the pointer from a press that just began until it is let go. The scope ending cancels
--- it without a call to OnEnd.
function Input.drag(scope: Scope.Scope, start: InputObject, options: Drag)
	local isTouch = start.UserInputType == Enum.UserInputType.Touch
	local origin = Vector2.new(start.Position.X, start.Position.Y)
	local delta = Vector2.zero
	local samples: { { Time: number, Delta: Vector2 } } = { { Time = os.clock(), Delta = delta } }
	local drag = scope:Child()

	local function measure(): Vector2
		local now = os.clock()
		local from: { Time: number, Delta: Vector2 }? = nil
		for _, sample in samples do
			if now - sample.Time <= VELOCITY_SECONDS then
				from = sample
				break
			end
		end
		if not from or now - from.Time < 0.001 then
			return Vector2.zero
		end
		return (delta - from.Delta) / (now - from.Time)
	end

	drag:Connect(UserInputService.InputChanged, function(input: InputObject)
		-- Other fingers don't move this one's drag.
		local follows = if isTouch
			then input == start
			else input.UserInputType == Enum.UserInputType.MouseMovement
		if follows then
			delta = Vector2.new(input.Position.X, input.Position.Y) - origin
			table.insert(samples, { Time = os.clock(), Delta = delta })
			if #samples > 12 then
				table.remove(samples, 1)
			end
			options.OnMove(delta)
		end
	end)
	drag:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input == start or (not isTouch and input.UserInputType == start.UserInputType) then
			local velocity = measure()
			drag:Destroy()
			options.OnEnd(delta, velocity)
		end
	end)
end

return Input
