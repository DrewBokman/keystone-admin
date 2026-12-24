--!nocheck
-- The curves behind TweenService:GetValue, and SmoothDamp.
local Easing = {}

local PI = math.pi

local function bounce(t)
	if t < 1 / 2.75 then
		return 7.5625 * t * t
	elseif t < 2 / 2.75 then
		t -= 1.5 / 2.75
		return 7.5625 * t * t + 0.75
	elseif t < 2.5 / 2.75 then
		t -= 2.25 / 2.75
		return 7.5625 * t * t + 0.9375
	end
	t -= 2.625 / 2.75
	return 7.5625 * t * t + 0.984375
end

-- Each curve as its "In" form; the other directions follow from it.
local CURVES = {
	Linear = function(t)
		return t
	end,
	Sine = function(t)
		return 1 - math.cos(t * PI / 2)
	end,
	Quad = function(t)
		return t * t
	end,
	Cubic = function(t)
		return t ^ 3
	end,
	Quart = function(t)
		return t ^ 4
	end,
	Quint = function(t)
		return t ^ 5
	end,
	Exponential = function(t)
		return if t <= 0 then 0 else 2 ^ (10 * t - 10)
	end,
	Circular = function(t)
		return 1 - math.sqrt(math.max(0, 1 - t * t))
	end,
	Back = function(t)
		local s = 1.70158
		return t * t * ((s + 1) * t - s)
	end,
	Elastic = function(t)
		if t <= 0 or t >= 1 then
			return t
		end
		return -(2 ^ (10 * t - 10)) * math.sin((t * 10 - 10.75) * (2 * PI / 3))
	end,
	Bounce = function(t)
		return 1 - bounce(1 - t)
	end,
}

function Easing.value(alpha: number, style: EnumItem, direction: EnumItem): number
	local curve = CURVES[style.Name]
	if not curve then
		error(`Harness: easing style {style.Name} not implemented`)
	end
	if style.Name == "Linear" then
		return alpha
	elseif direction.Name == "In" then
		return curve(alpha)
	elseif direction.Name == "Out" then
		return 1 - curve(1 - alpha)
	end
	return if alpha < 0.5 then curve(alpha * 2) / 2 else 1 - curve(2 - alpha * 2) / 2
end

--- Critically damped spring step. Works for numbers and for types with arithmetic.
function Easing.smoothDamp(current, target, velocity, smoothTime, maxSpeed, dt)
	smoothTime = math.max(0.0001, smoothTime)
	local omega = 2 / smoothTime
	local x = omega * dt
	local decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
	if type(current) ~= "number" and maxSpeed == nil then
		maxSpeed = math.huge
	end
	local change = current - target
	local limit = (maxSpeed or math.huge) * smoothTime
	if type(change) == "number" then
		change = math.clamp(change, -limit, limit)
	elseif change.Magnitude > limit then
		change = change.Unit * limit
	end
	local goal = current - change
	local temporary = (velocity + change * omega) * dt
	local newVelocity = (velocity - temporary * omega) * decay
	return goal + (change + temporary) * decay, newVelocity
end

return Easing
