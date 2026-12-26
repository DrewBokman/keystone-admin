--!strict
--[[
	Notices when the same thing happens to several players. Then it comes from one of the experience's own
	scripts, and says nothing about them.
]]

local Crowd = {}
Crowd.__index = Crowd

--- This many different players are a crowd.
local SIZE = 3

--- When each user was added last, and for how many seconds that counts.
type Data = { Users: { [number]: number }, Seconds: number }

export type Crowd = typeof(setmetatable({} :: Data, Crowd))

--- With seconds, players only count for so long, for when a few who do it on purpose could pass for a crowd.
function Crowd.new(seconds: number?): Crowd
	return setmetatable({ Users = {}, Seconds = seconds or math.huge } :: Data, Crowd)
end

--- Adds a player, who counts once however often they are added. Returns whether it is a crowd now.
function Crowd.Add(self: Crowd, player: Player): boolean
	self.Users[player.UserId] = os.clock()
	return self:IsFull()
end

--- Whether it was that many players already. Without seconds it stays that way until the server closes.
function Crowd.IsFull(self: Crowd): boolean
	local count = 0
	for _, at in self.Users do
		count += if os.clock() - at <= self.Seconds then 1 else 0
	end
	return count >= SIZE
end

return Crowd
