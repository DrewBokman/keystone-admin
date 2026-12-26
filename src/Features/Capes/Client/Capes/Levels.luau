--!strict
--[[
	How much work each cape is worth. Knows nothing about instances.

	Level 3, full: three columns. Level 2, reduced: one column. Level 1, low: one column, less often. Level 0: hangs
	still and costs nothing. The height on the screen says which a cape deserves, and the step of detail that
	Detail.luau chose how many can have it, how often each is moved and from what height on. The player's own cape
	comes first.
]]

export type Cape = {
	Level: number,
	--- Share of the screen's height that the cape takes up. 0 when it isn't on the screen.
	Height: number,
	IsOwn: boolean,
	--- Updates per second, once it has a level.
	Rate: number,
}

--- One step of detail.
export type Details = {
	--- The most capes that move at all, those of them with at least level 2, and those with level 3.
	Most: { number },
	--- Seconds that all capes together may take in a frame.
	Budget: number,
	--- Updates per second at levels 1, 2 and 3.
	Rates: { number },
	--- How many of those at level 3 get even more updates, and how many a second. Only the closest, because on a
	--- screen that fast everything has less time, and more capes that move look better than quicker ones.
	Quick: { Most: number, Rate: number },
	--- Least height for levels 1, 2 and 3.
	Heights: { number },
	--- Capes farther away than this hang still, in studs. Giants would otherwise move from anywhere.
	Range: number,
	--- The lowest level at which the legs count for the capes of others. 4 is none.
	Legs: number,
	--- The simple style: the most capes that sway, updates per second, and up to how many studs away.
	Sway: { Most: number, Rate: number, Range: number },
}

export type Load = {
	--- How much of the numbers in Most is in use, from 0 to 1.
	Share: number,
	--- Seconds that the capes took in a frame lately.
	Spent: number,
	FramesOver: number,
	SecondsUnder: number,
}

local Levels = {}

--- The steps for computers and consoles, from the least detail to the most.
Levels.Computer = {
	{
		Most = { 12, 4, 0 },
		Budget = 0.3e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.025, 0.05, 0.1 },
		Range = 80,
		Legs = 4,
		Sway = { Most = 4, Rate = 20, Range = 40 },
	},
	{
		Most = { 24, 12, 3 },
		Budget = 0.6e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.02, 0.045, 0.09 },
		Range = 110,
		Legs = 4,
		Sway = { Most = 8, Rate = 30, Range = 50 },
	},
	{
		Most = { 40, 32, 12 },
		Budget = 1e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.015, 0.035, 0.07 },
		Range = 150,
		Legs = 3,
		Sway = { Most = 12, Rate = 30, Range = 60 },
	},
	{
		Most = { 50, 40, 20 },
		Budget = 1.25e-3,
		Rates = { 20, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.012, 0.026, 0.05 },
		Range = 200,
		Legs = 3,
		Sway = { Most = 20, Rate = 30, Range = 90 },
	},
	{
		Most = { 60, 50, 30 },
		Budget = 1.5e-3,
		Rates = { 30, 60, 60 },
		Quick = { Most = 4, Rate = 120 },
		Heights = { 0.009, 0.018, 0.035 },
		Range = 250,
		Legs = 2,
		Sway = { Most = 30, Rate = 60, Range = 120 },
	},
} :: { Details }

--- The same for phones and tablets. They get warm and have small screens, so even the most is less.
Levels.Touch = {
	{
		Most = { 10, 3, 0 },
		Budget = 0.3e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.025, 0.05, 0.1 },
		Range = 80,
		Legs = 4,
		Sway = { Most = 4, Rate = 20, Range = 40 },
	},
	{
		Most = { 18, 7, 2 },
		Budget = 0.5e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.02, 0.045, 0.09 },
		Range = 110,
		Legs = 4,
		Sway = { Most = 8, Rate = 30, Range = 50 },
	},
	{
		Most = { 28, 12, 4 },
		Budget = 0.8e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.015, 0.035, 0.07 },
		Range = 150,
		Legs = 3,
		Sway = { Most = 12, Rate = 30, Range = 60 },
	},
	{
		Most = { 32, 16, 6 },
		Budget = 0.9e-3,
		Rates = { 15, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.0135, 0.03, 0.06 },
		Range = 170,
		Legs = 3,
		Sway = { Most = 14, Rate = 30, Range = 70 },
	},
	{
		Most = { 36, 20, 8 },
		Budget = 1e-3,
		Rates = { 20, 30, 60 },
		Quick = { Most = 0, Rate = 60 },
		Heights = { 0.012, 0.026, 0.05 },
		Range = 200,
		Legs = 3,
		Sway = { Most = 16, Rate = 30, Range = 80 },
	},
} :: { Details }

--- The player looks at their own cape all the time, so it deserves a level as early as with the most detail.
local OWN_HEIGHTS = Levels.Computer[#Levels.Computer].Heights

--- How much more or less height it takes to change from the current level.
local MARGIN = 0.2

--- Frames over the budget before fewer capes move, and seconds well below it before more do.
local FRAMES_OVER, SECONDS_UNDER = 30, 5
--- Frames that don't count after that, because those that stop still have to sink down.
local GRACE = 45
--- What the share is multiplied by then. It gets less the more time was missing, down to LEAST_FEWER.
local LEAST_FEWER, FEWER, MORE = 0.5, 0.75, 1.25
local LEAST_SHARE = 0.05
--- How much the last frame counts in what they took lately.
local SMOOTHING = 0.1
--- The most of a frame that capes may take, so that they don't slow a fast screen down either.
local MOST_OF_FRAME = 0.1

--- The level that a height deserves, for a cape that has a level now.
function Levels.Wanted(height: number, level: number, heights: { number }): number
	for candidate = #heights, 1, -1 do
		local least = heights[candidate] * if candidate <= level then 1 - MARGIN else 1 + MARGIN
		if height >= least then
			return candidate
		end
	end
	return 0
end

--- How much larger a cape counts for each level that it has, so that two alike don't take turns at one place.
local HOLD = 0.05

local function comesFirst(a: Cape, b: Cape): boolean
	if a.IsOwn ~= b.IsOwn then
		return a.IsOwn
	end
	return a.Height * (1 + HOLD * a.Level) > b.Height * (1 + HOLD * b.Level)
end

--- Sorts the capes by importance and hands out levels and rates. Share is that of the load, see Measure.
function Levels.Assign(capes: { Cape }, details: Details, share: number)
	table.sort(capes, comesFirst)
	local left: { number } = {}
	for level, most in details.Most do
		left[level] = math.floor(most * share)
	end
	local quick = math.ceil(details.Quick.Most * share)
	for _, cape in capes do
		local level =
			Levels.Wanted(cape.Height, cape.Level, if cape.IsOwn then OWN_HEIGHTS else details.Heights)
		for candidate = 1, level do
			-- One cape can always be afforded, so the player's own never gets less because time is short.
			local isFull = if cape.IsOwn then details.Most[candidate] == 0 else left[candidate] <= 0
			if isFull then
				level = candidate - 1
				break
			end
		end
		for taken = 1, level do
			left[taken] -= 1
		end
		cape.Level = level
		cape.Rate = details.Rates[level] or 0
		if level == 3 and quick > 0 then
			quick -= 1
			cape.Rate = details.Quick.Rate
		end
	end
end

function Levels.NewLoad(): Load
	return { Share = 1, Spent = 0, FramesOver = 0, SecondsUnder = 0 }
end

--- Notes how long the capes took in a frame and changes how many may move when that stays too much.
function Levels.Measure(load: Load, details: Details, spent: number, delta: number)
	local budget = math.min(details.Budget, delta * MOST_OF_FRAME)
	-- Not every cape is moved in every frame, so a single one says little.
	load.Spent += (spent - load.Spent) * SMOOTHING
	load.FramesOver = if load.Spent > budget then load.FramesOver + 1 else math.max(load.FramesOver - 1, 0)
	load.SecondsUnder = if load.Spent < budget / 2 then load.SecondsUnder + delta else 0
	if load.FramesOver >= FRAMES_OVER then
		load.Share = math.max(load.Share * math.clamp(budget / load.Spent, LEAST_FEWER, FEWER), LEAST_SHARE)
		load.FramesOver = -GRACE
	elseif load.SecondsUnder >= SECONDS_UNDER and load.Share < 1 then
		load.Share = math.min(load.Share * MORE, 1)
		load.SecondsUnder = 0
	end
end

--- Goes from one step of detail to another. When time was short, about as many capes as before may move, as far as
--- the new step allows that many.
function Levels.Change(load: Load, from: Details, to: Details)
	if load.Share < 1 then
		load.Share = math.clamp(load.Share * from.Most[1] / to.Most[1], LEAST_SHARE, 1)
	end
	load.FramesOver, load.SecondsUnder = 0, 0
end

return Levels
