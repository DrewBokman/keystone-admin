--!strict
--[[
	How see-through a caret is while nobody types. It fades away and comes back instead of switching off and on, and is solid
	for a moment after every move, so that it can be followed while typing.
]]

local Blink = {}

--- Seconds that it is solid, fades away, is gone and fades in again.
local SOLID, OUT, GONE, IN = 0.5, 0.22, 0.2, 0.18
local WHOLE = SOLID + OUT + GONE + IN

--- Starts and ends slowly.
local function ease(share: number): number
	return share * share * (3 - 2 * share)
end

--- The transparency of the caret so many seconds after it last moved.
function Blink.At(seconds: number): number
	local at = math.max(seconds, 0) % WHOLE
	if at < SOLID then
		return 0
	elseif at < SOLID + OUT then
		return ease((at - SOLID) / OUT)
	elseif at < SOLID + OUT + GONE then
		return 1
	end
	return 1 - ease((at - SOLID - OUT - GONE) / IN)
end

return Blink
