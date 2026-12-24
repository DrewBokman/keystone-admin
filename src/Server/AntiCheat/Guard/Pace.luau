--!strict
--[[
	How often a player may do something, and whether they try far more often than a person would.

	The two are apart on purpose. Mashing a button is refused, and says nothing about anyone. Neither does what
	arrives at once after the connection stood still for a moment.
]]

local Pace = {}
Pace.__index = Pace

--- Seconds over which attempts are counted.
local WINDOW = 10
--- An attempt counts as more than a person makes above this many a second, and above this many times what is
--- allowed. The second leaves room for what a connection held back for 5 seconds.
local PERSON = 20
local MARGIN = 1.5

type State = { Tokens: number, Updated: number, Since: number, Attempts: number }
export type Pace = typeof(setmetatable({} :: { Rate: number, Burst: number, States: { [any]: State } }, Pace))

--- Rate is per second. Burst is how many may come at once.
function Pace.new(rate: number, burst: number): Pace
	return setmetatable({ Rate = rate, Burst = burst, States = {} :: { [any]: State } }, Pace)
end

--- Counts an attempt. Returns whether it is allowed, and the attempts per second when those were too many for a
--- person over a whole window.
function Pace.Take(self: Pace, key: any): (boolean, number?)
	local now = os.clock()
	local state = self.States[key]
	if not state then
		state = { Tokens = self.Burst, Updated = now, Since = now, Attempts = 0 }
		self.States[key] = state
	end

	state.Tokens = math.min(self.Burst, state.Tokens + (now - state.Updated) * self.Rate)
	state.Updated = now
	-- A little less than one, or rounding would refuse what comes exactly on time.
	local allowed = state.Tokens >= 1 - 1e-6
	if allowed then
		state.Tokens -= 1
	end

	local excessive: number? = nil
	local elapsed = now - state.Since
	if elapsed >= WINDOW then
		local rate = state.Attempts / elapsed
		if rate > math.max(PERSON, self.Rate * MARGIN) then
			excessive = rate
		end
		state.Since = now
		state.Attempts = 0
	end
	state.Attempts += 1
	return allowed, excessive
end

--- Forgets what is known about a key.
function Pace.Forget(self: Pace, key: any)
	self.States[key] = nil
end

return Pace
