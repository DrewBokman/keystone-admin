--!strict
--!native
--[[
	How each bot is drawn, and how many can be drawn like that. Knows nothing about instances.

		3  full     the avatar with its animations
		2  figure   six simple parts in the same clothes, whose limbs a script swings
		1  speck    three blocks
		0  nothing

	The nearest ones get the most. What the camera doesn't see counts as farther away. How many there can be is one step of the
	tables below, which follows the graphics quality and how smoothly the game runs. When the bots take more time in a frame
	than they may, a share of that is left at once.

	The numbers were chosen and not measured: only a real device can say what it can draw.
]]

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Wire = require(Client.Parent.Shared.HordeWire)

type Entry = Book.Entry

local BROKEN = Wire.Pose.Broken

--- Up to how many, and up to how many studs away.
export type Kind = { Most: number, Range: number }

export type Step = {
	--- Specks, figures and full ones.
	Kinds: { Kind },
	--- How often a figure moves in a second.
	Rate: number,
	--- Seconds that a script may take for all of them in a frame.
	Budget: number,
}

export type Load = {
	--- How much of the numbers for figures and full ones is in use, from 0 to 1.
	Share: number,
	--- Seconds that the bots took in a frame lately.
	Spent: number,
	FramesOver: number,
	SecondsUnder: number,
}

--- Where somebody looks from, for telling what they see.
export type View = {
	X: number,
	Y: number,
	Z: number,
	--- Which way they look.
	LookX: number,
	LookY: number,
	LookZ: number,
	--- The cosine of the angle from there to a corner of the screen.
	Edge: number,
	--- How much nearer everything looks because the camera is zoomed in: 1 if it isn't, 0.5 for twice as large.
	Zoom: number,
}

--- What stays from one time to the next.
export type State = { AreFew: boolean, Counts: { number }, Order: { number } }

local function step(full: Kind, figures: Kind, specks: Kind, rate: number, budget: number): Step
	return { Kinds = { specks, figures, full }, Rate = rate, Budget = budget / 1000 }
end

local function kind(most: number, range: number): Kind
	return { Most = most, Range = range }
end

local Levels = {
	--- From the least detail to the most.
	Computer = {
		step(kind(8, 40), kind(40, 90), kind(400, 250), 15, 0.8),
		step(kind(16, 50), kind(80, 130), kind(700, 350), 20, 1.2),
		step(kind(30, 65), kind(130, 180), kind(1000, 500), 30, 1.6),
		step(kind(45, 80), kind(200, 240), kind(1000, 500), 30, 2),
		step(kind(60, 110), kind(280, 320), kind(1000, 500), 30, 2.5),
	},
	--- Phones and tablets get warm and have small screens.
	Touch = {
		step(kind(4, 35), kind(20, 70), kind(200, 180), 12, 0.8),
		step(kind(8, 45), kind(40, 100), kind(350, 250), 15, 1),
		step(kind(14, 55), kind(60, 130), kind(500, 350), 20, 1.4),
		step(kind(20, 65), kind(80, 160), kind(700, 450), 20, 1.7),
		step(kind(26, 80), kind(110, 200), kind(1000, 500), 30, 2),
	},
}

--- Studs of a ring. Those in the same one count as equally far.
local RING = 8
local RINGS = 100
--- How much farther away one counts that isn't on the screen, and how much nearer one that has a level already. In its first
--- moments it holds on to that even more.
local UNSEEN, HOLDS, HOLDS_FIRST = 1.5, 1.2, 1.5
local FIRST = 1
--- Studs around the camera in which everything counts as seen, because a body is wider than its middle.
local BESIDE = 12
--- Below this share of the most full ones there are few again, so that one that comes and goes changes nothing.
local FEW = 0.8

--- Frames over the budget before there is less, and seconds well below it before there is more.
local FRAMES_OVER, SECONDS_UNDER = 20, 5
--- Frames that don't count after that, and what the share is multiplied by.
local GRACE, LEAST_FEWER, FEWER, MORE = 40, 0.5, 0.75, 1.25
local LEAST_SHARE = 0.05
--- How much the last frame counts in what they took lately.
local SMOOTHING = 0.1

function Levels.NewState(): State
	return { AreFew = true, Counts = table.create(RINGS + 1, 0), Order = {} }
end

function Levels.NewLoad(): Load
	return { Share = 1, Spent = 0, FramesOver = 0, SecondsUnder = 0 }
end

--- Gives everybody in a list a Want, by who is nearest, and puts those that need another body into queue, the nearest ones
--- first. The rest of queue isn't cleared: this returns how many there are. Those that fell apart get nothing any more.
function Levels.Assign(
	state: State,
	list: { Entry },
	view: View,
	details: Step,
	share: number,
	now: number,
	queue: { Entry }
): number
	local counts = state.Counts
	-- How far everybody is, which is also needed for the order in the end.
	for _, entry in list do
		local x, y, z = entry.X - view.X, entry.Y + 3 - view.Y, entry.Z - view.Z
		local away = math.sqrt(x * x + y * y + z * z)
		local isSeen = away < BESIDE or x * view.LookX + y * view.LookY + z * view.LookZ > away * view.Edge
		entry.ComesIntoView = isSeen and not entry.IsSeen
		entry.IsSeen = isSeen
		entry.Ring = if entry.Pose == BROKEN
			then math.huge
			elseif isSeen then away * view.Zoom
			else away * view.Zoom * UNSEEN
		entry.Want = 0
	end

	for level = 3, 1, -1 do
		local most, range = details.Kinds[level].Most, details.Kinds[level].Range
		if level == 3 then
			-- A few can all be full, also those that are a bit farther away.
			local inReach, reach = 0, details.Kinds[2].Range
			for _, entry in list do
				if entry.Ring < reach then
					inReach += 1
				end
			end
			state.AreFew = inReach <= most * share * if state.AreFew then 1 else FEW
			range = if state.AreFew then reach else range
		end
		if level > 1 then
			most = math.ceil(most * share)
		end
		-- How many there are in each ring, of those that have no better level.
		local last = math.min(math.ceil(range / RING), RINGS)
		for ring = 0, last do
			counts[ring + 1] = 0
		end
		for _, entry in list do
			if entry.Want == 0 then
				local away = entry.Ring
				if entry.Level >= level then
					away /= if now - entry.LevelSince < FIRST then HOLDS_FIRST else HOLDS
				end
				if away < range then
					counts[away // RING + 1] += 1
				end
			end
		end
		-- The first ring in which there isn't room for everybody.
		local left, edge = most, last + 1
		for ring = 0, last do
			if counts[ring + 1] > left then
				edge = ring
				break
			end
			left -= counts[ring + 1]
		end
		for turn = 1, if edge <= last and left > 0 then 2 else 1 do
			for _, entry in list do
				if entry.Want ~= 0 then
					continue
				end
				local away, holds = entry.Ring, entry.Level >= level
				if holds then
					away /= if now - entry.LevelSince < FIRST then HOLDS_FIRST else HOLDS
				end
				if away >= range then
					continue
				end
				local ring = away // RING
				if turn == 1 and ring < edge then
					entry.Want = level
				elseif ring == edge and left > 0 and (turn == 2 or holds) then
					-- In that one those come first that have it.
					entry.Want = level
					left -= 1
				end
			end
		end
	end

	-- Those that change, in the order of their distance.
	local order = state.Order
	for ring = 1, RINGS + 1 do
		counts[ring] = 0
	end
	local total = 0
	for index, entry in list do
		if entry.Want ~= entry.Level or entry.IsStale then
			local ring = math.min(entry.Ring // RING, RINGS) + 1
			counts[ring] += 1
			total += 1
			order[total] = index
		end
	end
	local before = 1
	for ring = 1, RINGS + 1 do
		local count = counts[ring]
		counts[ring] = before
		before += count
	end
	for index = 1, total do
		local entry = list[order[index]]
		local ring = math.min(entry.Ring // RING, RINGS) + 1
		queue[counts[ring]] = entry
		counts[ring] += 1
	end
	return total
end

--- Notes how long the bots took in a frame, and changes the share when that stays too much.
function Levels.Measure(load: Load, details: Step, spent: number, delta: number)
	load.Spent += (spent - load.Spent) * SMOOTHING
	load.FramesOver = if load.Spent > details.Budget
		then load.FramesOver + 1
		else math.max(load.FramesOver - 1, 0)
	load.SecondsUnder = if load.Spent < details.Budget / 2 then load.SecondsUnder + delta else 0
	if load.FramesOver >= FRAMES_OVER then
		local share = load.Share * math.clamp(details.Budget / load.Spent, LEAST_FEWER, FEWER)
		load.Share = math.max(share, LEAST_SHARE)
		load.FramesOver = -GRACE
	elseif load.SecondsUnder >= SECONDS_UNDER and load.Share < 1 then
		load.Share = math.min(load.Share * MORE, 1)
		load.SecondsUnder = 0
	end
end

return Levels
