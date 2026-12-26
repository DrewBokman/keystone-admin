--!strict
--!native
--[[
	How far the head of a bot turns, and how far its waist helps. The head goes first. Only what is more than a neck can do goes
	to the waist, for a little more, and then the server turns the whole bot. Knows nothing about instances.
]]

local Turn = {
	--- How far a neck and a waist turn to a side, in radians.
	NECK = 1.1,
	WAIST = 0.55,
	--- How far a neck bends up and down.
	PITCH = 0.4,
	--- How far all of them lean forward now, in radians. For a wind that is hard to stand in.
	Lean = 0,
}

--- How fast it turns: the share of what is left in a second, and the most radians in one.
local EASE, MOST = 7, 3.5

--- One step from an angle toward another one. The angle is that of both joints together.
function Turn.Step(yaw: number, goal: number, delta: number): number
	local step = MOST * delta
	return yaw + math.clamp((goal - yaw) * math.min(EASE * delta, 1), -step, step)
end

--- What the neck and the waist have of an angle.
function Turn.Split(yaw: number, hasWaist: boolean): (number, number)
	local neck = math.clamp(yaw, -Turn.NECK, Turn.NECK)
	return neck, if hasWaist then math.clamp(yaw - neck, -Turn.WAIST, Turn.WAIST) else 0
end

return Turn
