--!strict
-- Every module cache gets its own count.
local Counter = { Value = 0 }

function Counter.add(amount: number): number
	Counter.Value += amount
	return Counter.Value
end

return Counter
