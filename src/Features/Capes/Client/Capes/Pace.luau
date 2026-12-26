--!strict
--[[
	Finds out how much detail a device can take from how smoothly the game runs. Knows nothing about instances.

	It looks at whole seconds, so a hitch spoils one of them at most. A second is slow when frames are few and uneven.
	Few but even ones are what a limit looks like, such as 30 a second to save the battery, unless there are fewer
	than any limit would leave. Some slow seconds take a step of detail away, and only many good ones give one back.
	When a step soon turns out to be too much again after that, the next try has to wait twice as long. One that was fine
	for a while wasn't the reason, such as when a game loads its next map, and makes the wait shorter again.
]]

export type Pace = {
	--- The step of detail, from 1.
	Step: number,
	--- The current second: how long it is so far, how many frames it had, and by how much their lengths differed from
	--- one to the next. Last is the length of the last frame.
	Time: number,
	Frames: number,
	Changes: number,
	Last: number,
	--- Slow and good seconds, each less when the other kind comes.
	Slow: number,
	Good: number,
	--- Good seconds before there is more detail, whether the last change was one to more, and seconds since then.
	Patience: number,
	Rose: boolean,
	Held: number,
}

--- Fewer frames than this in a second are too few when they are uneven, or in any case.
local FEW, FEWEST = 45, 27
--- Frames are even when their lengths change by less than this share from one to the next.
local EVEN = 0.12
--- Frames in a second from which on a device can take more than what it started with.
local PLENTY = 50
--- Slow seconds before there is less detail, and good ones before there is more.
local SLOW_ENOUGH = 4
local PATIENCE, MOST_PATIENCE = 20, 640
--- Seconds after which a step that was given back has proven not to be too much.
local PROVEN = 40
--- Good seconds that a slow one takes back.
local SPOILS = 5

local Pace = {}

function Pace.New(start: number): Pace
	return {
		Step = start,
		Time = 0,
		Frames = 0,
		Changes = 0,
		Last = 0,
		Slow = 0,
		Good = 0,
		Patience = PATIENCE,
		Rose = false,
		Held = 0,
	}
end

--- Forgets the frames of the current second, for when they don't say anything.
function Pace.Skip(pace: Pace)
	pace.Time, pace.Frames, pace.Changes = 0, 0, 0
end

--- Notes the length of a frame. Usual is the step that a device gets with even frames, most with plenty of them. Least is for
--- whoever knows that so many frames in a second should be possible: fewer are too few, even or not.
function Pace.Note(pace: Pace, delta: number, usual: number, most: number, least: number?)
	pace.Time += delta
	pace.Frames += 1
	pace.Changes += math.abs(delta - pace.Last)
	pace.Last = delta
	if pace.Time < 1 then
		return
	end
	local rate, isEven = pace.Frames / pace.Time, pace.Changes / pace.Time < EVEN
	Pace.Skip(pace)
	pace.Held += 1
	if rate < math.max(least or 0, FEWEST) or rate < FEW and not isEven then
		pace.Slow += 1
		pace.Good = math.max(pace.Good - SPOILS, 0)
		if pace.Slow >= SLOW_ENOUGH then
			pace.Slow, pace.Good = 0, 0
			if pace.Rose then
				pace.Patience = if pace.Held < PROVEN
					then math.min(pace.Patience * 2, MOST_PATIENCE)
					else math.max(pace.Patience / 2, PATIENCE)
			end
			pace.Rose = false
			pace.Step = math.max(pace.Step - 1, 1)
		end
		return
	end
	pace.Slow = math.max(pace.Slow - 1, 0)
	if pace.Step >= if rate >= PLENTY then most else usual then
		pace.Good = 0
		return
	end
	pace.Good += 1
	if pace.Good >= pace.Patience then
		pace.Good, pace.Rose, pace.Held = 0, true, 0
		pace.Step += 1
	end
end

return Pace
