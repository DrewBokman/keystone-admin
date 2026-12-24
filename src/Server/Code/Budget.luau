--!strict
--[[
	An amount that runs out when it is used and comes back over time, for things that cost the server
	something.

		local budget = Budget.new(100, 10)   -- 100 at once, and 10 more every second
		local wait = budget:Take(30)         -- 0, or the seconds until that much is there
]]

export type Budget = {
	--- Uses some of it. Returns 0, or how long to wait when there isn't enough, and then uses nothing.
	Take: (self: Budget, amount: number) -> number,
	--- What is there now.
	Left: (self: Budget) -> number,
}

local Budget = {}

function Budget.new(most: number, rate: number): Budget
	local left, updated = most, os.clock()
	local budget = {}
	function budget.Left(_self: Budget): number
		local now = os.clock()
		left = math.min(most, left + (now - updated) * rate)
		updated = now
		return left
	end
	function budget.Take(self: Budget, amount: number): number
		-- More than there ever is would wait forever.
		local needed = math.min(amount, most)
		if self:Left() < needed then
			return (needed - left) / rate
		end
		left -= needed
		return 0
	end
	return budget
end

return Budget
