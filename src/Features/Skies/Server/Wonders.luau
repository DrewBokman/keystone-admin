--!strict
--[[
	What there is to see in the sky, for those that look up by themselves, such as the bots of ;bot.

		Wonders.Show("Eclipse", direction, 30, 1)   -- for so many seconds, for all of them
		Wonders.Find(0.4)                           -- where to somebody looks who has this number from 0 to 1

	Only says where. Nothing here is sent to anybody.
]]

type Wonder = {
	Direction: Vector3,
	--- On os.clock().
	Since: number,
	Until: number,
	--- The part of them that stops for it.
	Share: number,
}

--- Seconds in which one after the other notices it.
local NOTICED = 4

local Wonders = {}

local wonders: { [string]: Wonder } = {}

--- Notes something in the sky, instead of what was noted with the same key.
function Wonders.Show(key: string, direction: Vector3, seconds: number, share: number)
	local now = os.clock()
	local before = wonders[key]
	wonders[key] = {
		Direction = direction,
		Since = if before and before.Until > now then before.Since else now,
		Until = now + seconds,
		Share = share,
	}
end

function Wonders.Forget(key: string)
	wonders[key] = nil
end

--- The direction of what somebody has noticed, or nil. Who is always the same number from 0 to 1 for one of them.
function Wonders.Find(who: number): Vector3?
	local now = os.clock()
	for key, wonder in wonders do
		if wonder.Until <= now then
			wonders[key] = nil
		elseif who <= wonder.Share and now - wonder.Since >= NOTICED * who then
			return wonder.Direction
		end
	end
	return nil
end

return Wonders
