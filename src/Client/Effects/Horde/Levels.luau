--!strict
--!native
--[[
	How each bot is drawn, and how many can be drawn like that. Knows nothing about instances.

		5  full    the avatar with its animations, shadow and tag
		4  near    the whole avatar, whose joints a script moves
		3  far     the same without tiny things that it wears, and its joints move less often
		2  doll    without small ones, elbows and knees, and made of fewer parts where that looks the same
		1  figure  a part for each limb, see Figure. For everybody who gets nothing better, however many that are
		0  nothing, only for those that fell apart

	All of them are the avatar itself, see Rig. The largest ones on the screen get the most. What the camera doesn't see counts as
	farther away. The tables below say from which size on and for how many. Which of their steps counts follows the graphics
	quality and how smoothly the game runs. When scripts take more time for the bots in a frame than they may, a share of that is
	left at once, and all others are figures.
]]

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Rig = require(script.Parent.Rig)
local Wire = require(Client.Parent.Shared.HordeWire)

type Entry = Book.Entry

local BROKEN = Wire.Pose.Broken
local FIGURE, DOLL, NEAR, FULL = Rig.FIGURE, Rig.DOLL, Rig.NEAR, Rig.FULL

--- What is there for a level.
export type Kind = {
	--- Up to how many.
	Most: number,
	--- How many pixels high a body has to be on the screen for it, from head to foot.
	Least: number,
	--- How often one that looks large goes on in a second, and how often its joints move.
	Rate: number,
	Limbs: number,
}

export type Step = {
	--- Figures, dolls, far, near and full ones.
	Kinds: { Kind },
	--- Seconds that a script may take for all of them in a frame.
	Budget: number,
}

export type Load = {
	--- How much of the numbers for all but figures is in use, from 0 to 1.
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
	--- How many pixels high something is that is one stud high and one stud away.
	Tall: number,
}

--- What stays from one time to the next.
export type State = { AreFew: boolean, Counts: { number }, Order: { number } }

local function kind(most: number, least: number, rate: number, limbs: number): Kind
	return { Most = most, Least = least, Rate = rate, Limbs = limbs }
end

--- What figures get: how often they go on, and how often their joints move. There is one for everybody.
local function rest(rate: number, limbs: number): Kind
	return kind(math.huge, 0, rate, limbs)
end

local function step(budget: number, full: Kind, near: Kind, far: Kind, doll: Kind, figure: Kind): Step
	return { Kinds = { figure, doll, far, near, full }, Budget = budget / 1000 }
end

--[[
	THE NUMBERS TO CHANGE. All of them are guesses until somebody has measured on real devices, for which there is nothing better than
	`;bot me 1000`, the MicroProfiler (Ctrl+F6, look for KeystoneBots and updateInvalidatedFastClusters) and Shift+F2 for draw calls.

	Each row is a step of detail, from the least to the most. Each kind has four numbers: how many there can be at most, how many
	pixels high a body has to be for it, how often it goes on in a second at most, and how often its joints move.

	On a screen that is 1080 pixels high, a body is 4240 pixels high divided by the studs to it: 85 at 50 studs, 42 at 100 and 14 at
	300. On a phone that is 390 high it is 1530: 31 at 50 studs and 15 at 100. So one table would do for both, but phones have less
	to give.

	Everybody else is a figure, however slow a device is. Somebody who isn't drawn is seen to be missing, and appears and vanishes
	whenever the camera turns. So a step takes away how smoothly the far ones move, never how many there are.

	Full ones cost the most: an Animator and shadows. Near and far ones are one draw call or more each, because of their clothes, and
	what counts is how many triangles their hair, hats and bodies have. Dolls have the fewest if they are blocks, and as many as far
	ones if not. Figures have few parts and no joints, and those without a shirt or pants also share their draw calls.
]]
local Levels = {
	--         budget in ms, full                 near                  far                    doll                   figure
	-- stylua: ignore
	Computer = {
		step(1.0, kind(8, 100, 60, 60), kind(16, 50, 30, 20), kind(60, 26, 20, 12), kind(200, 20, 15, 8), rest(10, 5)),
		step(1.5, kind(16, 80, 60, 60), kind(40, 40, 30, 24), kind(140, 18, 20, 12), kind(350, 17, 15, 8), rest(12, 6)),
		step(2.0, kind(30, 62, 60, 60), kind(80, 30, 60, 30), kind(280, 13, 30, 15), kind(500, 12, 30, 10), rest(20, 8)),
		step(2.5, kind(45, 50, 60, 60), kind(130, 24, 60, 30), kind(500, 10, 30, 15), kind(700, 9, 30, 10), rest(30, 10)),
		step(3.0, kind(60, 38, 60, 60), kind(200, 18, 60, 30), kind(800, 8, 30, 15), kind(900, 7, 30, 10), rest(30, 10)),
	},
	--- Phones and tablets get warm and have small screens.
	-- stylua: ignore
	Touch = {
		step(1.0, kind(4, 60, 60, 60), kind(8, 40, 30, 20), kind(24, 22, 20, 10), kind(100, 18, 15, 6), rest(10, 4)),
		step(1.2, kind(8, 50, 60, 60), kind(16, 32, 30, 20), kind(50, 18, 20, 10), kind(160, 16, 15, 6), rest(10, 5)),
		step(1.6, kind(14, 44, 60, 60), kind(30, 28, 30, 20), kind(90, 15, 20, 12), kind(240, 14, 15, 8), rest(12, 6)),
		step(2.0, kind(20, 38, 60, 60), kind(45, 24, 30, 24), kind(140, 13, 20, 12), kind(340, 12, 15, 8), rest(15, 8)),
		step(2.4, kind(26, 32, 60, 60), kind(60, 20, 30, 30), kind(200, 11, 20, 15), kind(450, 10, 20, 10), rest(20, 8)),
	},
	--- How many studs high a body is.
	BODY = 5.5,
}

--- Studs of a ring. Those in the same one count as equally far.
local RING = 8
local RINGS = 100
--- As far as a figure counts at most, since a small one counts as farther away than it is.
local FARTHEST = RING * RINGS - 1
--- How much farther away one counts that isn't on the screen, and how much nearer one that has a level already. In its first
--- seconds it holds on to that even more, since each change costs something and can be seen near by.
local UNSEEN, HOLDS, HOLDS_FIRST = 1.25, 1.2, 1.5
--- The same for dolls and far ones, which look alike from where they change, so that few have to.
local HOLDS_AFAR = 1.4
local FIRST = 4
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

--- Studs up to which bodies of a level are drawn.
function Levels.RangeOf(one: Kind, tall: number): number
	return math.min(Levels.BODY * tall / math.max(one.Least, 1e-3), RING * RINGS)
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
		-- A large one looks as near as a small one that is closer.
		entry.Ring = if entry.Pose == BROKEN
			then math.huge
			else away / entry.Scale * if isSeen then 1 else UNSEEN
		entry.Want = 0
	end

	for level = FULL, FIGURE, -1 do
		local most, range = details.Kinds[level].Most, Levels.RangeOf(details.Kinds[level], view.Tall)
		if level == FULL then
			-- A few can all be full, also those that are a bit farther away.
			local inReach, reach = 0, Levels.RangeOf(details.Kinds[NEAR], view.Tall)
			for _, entry in list do
				if entry.Ring < reach then
					inReach += 1
				end
			end
			state.AreFew = inReach <= most * share * if state.AreFew then 1 else FEW
			range = if state.AreFew then reach else range
		end
		if level > FIGURE then
			most = math.ceil(most * share)
		end
		local holdsLater = if level < NEAR then HOLDS_AFAR else HOLDS
		-- How many there are in each ring, of those that have no better level.
		local last = math.min(math.ceil(range / RING), RINGS)
		for ring = 0, last do
			counts[ring + 1] = 0
		end
		for _, entry in list do
			if entry.Want == 0 then
				local away = entry.Ring
				if entry.Level >= level then
					away /= if now - entry.LevelSince < FIRST then HOLDS_FIRST else holdsLater
				end
				if level == FIGURE and entry.Pose ~= BROKEN then
					away = math.min(away, FARTHEST)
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
					away /= if now - entry.LevelSince < FIRST then HOLDS_FIRST else holdsLater
				end
				if level == FIGURE and entry.Pose ~= BROKEN then
					away = math.min(away, FARTHEST)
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
		if entry.IsWhole and entry.Want == FIGURE then
			entry.Want = DOLL
		end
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
