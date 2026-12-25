--!strict
--[[
	The way of a front that comes over the map, gets slower, and stops: where it is after so many seconds, and when it was
	where. A tsunami does that on land, and an avalanche where the slope ends. Everything is told along one line, in studs and in
	seconds since the beginning of the show.

		local run = FrontRun.new({ Warn = 7, From = -900, Slows = -120, To = 300, Speed = 56, Gathers = 0 })
		run.At(12)        -- -620
		run.When(-620)    -- 12
]]

export type Options = {
	--- When it sets off, and seconds in which it gets as fast as it is.
	Warn: number,
	Gathers: number,
	--- Where it begins, where it begins to get slower, and where it stops.
	From: number,
	Slows: number,
	To: number,
	Speed: number,
}
export type Run = {
	At: (t: number) -> number,
	Speed: (t: number) -> number,
	--- When it gets to a place, math.huge for what it never gets to, and when it sets off for all that is behind it.
	When: (x: number) -> number,
	--- When it has stopped.
	Stops: number,
}

local FrontRun = {}

function FrontRun.new(options: Options): Run
	local speed, warn, from = options.Speed, options.Warn, options.From
	-- It needs half of its speed for the time in which it gathers it.
	local gathers = math.min(options.Gathers, 2 * (options.Slows - from) / speed)
	local gathered = speed * gathers / 2
	local slows = gathers + (options.Slows - from - gathered) / speed
	local way = options.To - options.Slows
	--- Seconds in which it comes to a stop, as evenly as everything that only rubs against the ground.
	local brakes = 2 * way / speed
	return {
		Stops = warn + slows + brakes,
		At = function(t)
			local gone = t - warn
			if gone <= 0 then
				return from
			elseif gone < gathers then
				return from + speed * gone * gone / (2 * gathers)
			elseif gone < slows then
				return from + gathered + speed * (gone - gathers)
			end
			local late = math.min(gone - slows, brakes)
			return options.Slows + speed * late * (1 - late / (2 * brakes))
		end,
		Speed = function(t)
			local gone = t - warn
			if gone <= 0 then
				return 0
			elseif gone < gathers then
				return speed * gone / gathers
			end
			return speed * math.clamp(1 - (gone - slows) / brakes, 0, 1)
		end,
		When = function(x)
			if x <= from then
				return warn
			elseif x < from + gathered then
				return warn + math.sqrt(2 * gathers * (x - from) / speed)
			elseif x <= options.Slows then
				return warn + gathers + (x - from - gathered) / speed
			elseif x >= options.To then
				return math.huge
			end
			return warn + slows + brakes * (1 - math.sqrt(1 - (x - options.Slows) / way))
		end,
	}
end

return FrontRun
