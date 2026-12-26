--!strict
--- Where a character was during the last moments, for checks that have to judge what its player saw then.

--- Seconds that are kept.
local KEPT = 1.5
--- Studs between two samples that nobody walks. They were at one end or the other, and never in between.
local JUMP = 20

export type History = { At: { number }, Position: { Vector3 } }

local History = {}

function History.new(): History
	return { At = {}, Position = {} }
end

--- Adds where the character is now.
function History.Add(self: History, at: number, position: Vector3)
	table.insert(self.At, at)
	table.insert(self.Position, position)
	-- The last one before the end stays, so that there is something to go from.
	while self.At[2] and self.At[2] < at - KEPT do
		table.remove(self.At, 1)
		table.remove(self.Position, 1)
	end
end

--- Where the character was at a time, or nil when it wasn't there yet. Older times than are kept give the oldest
--- place.
function History.Get(self: History, at: number): Vector3?
	local times, positions = self.At, self.Position
	for index = #times, 1, -1 do
		if times[index] > at then
			continue
		end
		local from, to = positions[index], positions[index + 1]
		if not to then
			return from
		end
		local share = (at - times[index]) / (times[index + 1] - times[index])
		if (to - from).Magnitude > JUMP then
			return if share < 0.5 then from else to
		end
		return from:Lerp(to, share)
	end
	return nil
end

return History
