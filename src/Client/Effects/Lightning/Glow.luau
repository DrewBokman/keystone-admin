--!strict
--- Lights the ribbons of a flash at each moment: the leader on its way, each stroke, and what glows on after the last.

local Pool = require(script.Parent.Pool)
local Timeline = require(script.Parent.Parent.Parent.Parent.Shared.LightningTimeline)

local Glow = {
	--- Seconds that the return stroke takes from the ground to the clouds. In truth it can't be seen.
	BACK = 0.05,
}

local BACK = Glow.BACK
--- Brightness of the leader and of its tip, which are so close that a piece doesn't blink when the tip passes. The same of
--- a crawler while it spreads, and seconds until the tip has gone on. A crawler is much brighter and has many arms, so its
--- tips fade slowly: each piece that lights up and goes dark again would be a flash of its own.
local LEADER, TIP = 0.14, 0.23
local CRAWL, CRAWL_TIP = 0.5, 0.6
local TIP_SECONDS, CRAWL_SECONDS = 0.05, 0.4
--- Brightness of what is left of the channel after the last stroke.
local EMBERS = 0.2
--- The largest change of a ribbon's brightness that is left out, to do less in a frame.
local SMALLEST = 0.008
--- How bright it is with reduced motion.
local CALM = 0.42

--- Returns what lights everything in a pool at a moment, in seconds since the flash began, times dim. Strokes that are
--- still to come may be taken out of the flash meanwhile, but not all of them.
function Glow.new(
	pool: Pool.Pool,
	flash: Timeline.Flash,
	isCalm: boolean,
	isCrawler: boolean
): (t: number, dim: number) -> ()
	local trail, tip = if isCrawler then CRAWL else LEADER, if isCrawler then CRAWL_TIP else TIP
	local fading = if isCrawler then CRAWL_SECONDS else TIP_SECONDS
	local leader = flash.Strokes[1].At

	--- How bright a ribbon is.
	local function level(ribbon: Pool.Ribbon, t: number): number
		if isCalm then
			return CALM * Timeline.calm(t)
		end
		local lit = t - ribbon.Lag
		if ribbon.Follows == "area" then
			return Timeline.area(flash, lit)
		end
		local isBranch = ribbon.Follows == "branch"
		local now = Timeline.channel(flash, lit, if isBranch then 1 else nil)
		local passed = t - ribbon.Passed
		if passed > 0 and t < leader + BACK + Timeline.RISE then
			now = math.max(now, tip + (trail - tip) * Timeline.smooth(0, fading, passed))
		end
		-- What is left of a branch is from the first stroke.
		local since = lit - flash.Strokes[if isBranch then 1 else #flash.Strokes].At
		if since > 0 then
			now = math.max(
				now * (1 - Timeline.smooth(0.3, Timeline.GLOW - 0.1, since)),
				EMBERS * (1 - Timeline.smooth(0.5 * ribbon.Out, ribbon.Out, since)) * math.min(since / 0.1, 1)
			)
		end
		return now
	end

	return function(t, dim)
		for _, ribbon in pool.Used do
			local now = level(ribbon, t) * dim
			local isOn = now * math.min(ribbon.Peak, 1) > SMALLEST
			if isOn ~= ribbon.Beam.Enabled then
				ribbon.Beam.Enabled = isOn
			end
			if isOn and math.abs(now - ribbon.Now) > math.max(SMALLEST, 0.02 * ribbon.Now) then
				ribbon.Now = now
				ribbon.Beam.Brightness = ribbon.Peak * now
			end
		end
	end
end

return Glow
