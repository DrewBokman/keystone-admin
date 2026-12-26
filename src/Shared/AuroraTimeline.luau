--!strict
--[[
	When what happens in an aurora, for the server and every device. Everything is a function of t, in seconds since it began,
	and of how long it is seen.

	First it gets night, if it isn't. Then a pale arc comes up, unfolds, and the whole sky moves. It has quiet times and
	some in which it breaks out, and in the end it gets fainter until the night is empty again.
]]

local Timeline = {}

--- Seconds in which it gets night, in which the light comes, in which it goes, and in which it gets day again.
Timeline.DUSK, Timeline.COMES, Timeline.GOES, Timeline.DAWN = 6, 9, 9, 6
--- Seconds in which everything is back when somebody stops it.
Timeline.STOP = 4
--- For how long it can be seen, with coming and going.
Timeline.SHORTEST, Timeline.LONGEST, Timeline.USUAL = 20, 600, 120
--- Every kind of it, the usual one first. What each looks like is up to the client.
Timeline.STYLES = { "green", "violet", "red", "blue", "rainbow", "storm", "calm" }

--- Between these hours it is dark enough, and it gets the nearer of them if it isn't.
local EVENING, MORNING = 20.5, 3.5
--- Seconds from one time that it breaks out to the next, and for how long one lasts.
local EVERY, LASTS = 23, 10

local function smooth(from: number, to: number, x: number): number
	local share = math.clamp((x - from) / (to - from), 0, 1)
	return share * share * (3 - 2 * share)
end
Timeline.smooth = smooth

--- When nothing of it is left. The night comes and goes on top of the time it is seen.
function Timeline.over(seconds: number): number
	return Timeline.DUSK + seconds + Timeline.DAWN
end

--- How much of the night is there, from 0 to 1.
function Timeline.night(seconds: number, t: number): number
	local gone = Timeline.DUSK + seconds
	return smooth(0, Timeline.DUSK, t) * (1 - smooth(gone, gone + Timeline.DAWN, t))
end

--- How much of the light has unfolded, from 0 to 1.
function Timeline.level(seconds: number, t: number): number
	local from, to = Timeline.DUSK - 1.5, Timeline.DUSK + seconds
	return smooth(from, from + Timeline.COMES, t) * (1 - smooth(to - Timeline.GOES, to, t))
end

--- How strongly it breaks out, from 0 to 1.
function Timeline.surge(seed: number, t: number): number
	local since = t - Timeline.DUSK - 7
	if since < 0 then
		return 0
	end
	local turn = math.floor(since / EVERY)
	local random = Random.new(seed + turn)
	local from = turn * EVERY + random:NextNumber(0, EVERY - LASTS)
	local strength = random:NextNumber(0.55, 1)
	return strength
		* smooth(from, from + 0.4 * LASTS, since)
		* (1 - smooth(from + 0.5 * LASTS, from + LASTS, since))
end

--- The time of day at which it is seen, given the one that it is: the same at night.
function Timeline.clock(now: number): number
	if now >= EVENING or now <= MORNING then
		return now
	end
	return if now >= 12 then EVENING else MORNING
end

return Timeline
