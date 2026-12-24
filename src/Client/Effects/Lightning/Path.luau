--!strict
--[[
	The way a bolt takes: a main channel from one place to another, and branches that leave it. The same seed gives the
	same shape on every device, however much of it is drawn there.

	A real channel looks as jagged from afar as from near, with an average of 16 degrees between one short piece and
	the next: many small bends and few sharp ones. So every half of the way is displaced by the same share of its own
	length, over and over, and now and then by a lot more.

	Branches fork from the way down, mostly within half a right angle of it, are shorter than what is left to the
	ground and have a few of their own. None gets there: the first that would is the main channel.

	A crawler spreads to several sides at once, so it is made of a few arms that begin in the same place.
]]

local Path = {}

export type Channel = {
	--- From where it begins. One more than there are pieces.
	Points: { Vector3 },
	--- When the leader is at the beginning and at the end, as a part of the time that it takes for the main channel.
	From: number,
	To: number,
	--- How bright it is and how thick, 1 for the main channel.
	Level: number,
	--- 0 for the main channel, 1 for its branches and 2 for theirs.
	Order: number,
	--- What it branches from.
	Parent: Channel?,
}

--- Those points of a channel that are drawn, and which part of it is before each of them, 0 to 1.
export type Way = { Points: { Vector3 }, Parts: { number } }

--- Pieces of the main channel.
Path.PIECES = 42
--- Branches at most, with their own.
Path.BRANCHES = 12

--- How much of its light a branch loses up to its end.
Path.DIMS = 0.75
--- Sideways displacement in the middle of a stretch, as a part of its length: of a long one, of one with so few
--- pieces, what one in ten has instead, and the most.
local BEND, SMALL_BEND, SMALL, SHARP, MOST_BEND = 0.075, 0.115, 6, 0.2, 0.27
--- A crawler wanders more.
local WANDER = 1.7
--- Its arms: how many, and the degrees between one and the next. The first is the longest, or it would look like a star.
Path.ARMS = 3
local ARM_ANGLE = NumberRange.new(85, 145)
local LONG_ARM = { Pieces = 18, Length = NumberRange.new(170, 260) }
local SHORT_ARM = { Pieces = 12, Length = NumberRange.new(70, 160) }
--- Branches of each.
local ARM_FORKS = NumberRange.new(2, 3)
--- Branches along the main channel, how long they are at most as a part of what is left of it, and how far from its
--- direction they go, in degrees.
local FORKS = NumberRange.new(6, 8)
local FORK_LENGTH = NumberRange.new(0.2, 0.72)
local FORK_ANGLE = NumberRange.new(20, 56)
--- A crawler spreads out more.
local CRAWL_ANGLE = NumberRange.new(20, 78)
--- How much of its displacement is left upwards and downwards, below the clouds.
local CRAWL_FLAT = 0.35
--- Pieces of a branch, for the longest.
local FORK_PIECES = 14
--- Studs above the end of the main channel that branches stay.
local ABOVE_GROUND = 9

--- Normally distributed, around 0.
local function gauss(random: Random): number
	return math.sqrt(-2 * math.log(1 - random:NextNumber())) * math.cos(2 * math.pi * random:NextNumber())
end

--- Any direction at a right angle to another, at random.
local function sideways(random: Random, along: Vector3): Vector3
	local across = along:Cross(if math.abs(along.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis).Unit
	local other = along.Unit:Cross(across)
	local angle = random:NextNumber(0, 2 * math.pi)
	return across * math.cos(angle) + other * math.sin(angle)
end

--- A jagged way. Flat is how much of the displacement is left upwards and downwards.
local function jagged(random: Random, from: Vector3, to: Vector3, pieces: number, flat: number): { Vector3 }
	local points: { Vector3 } = table.create(pieces + 1, from)
	points[pieces + 1] = to
	local function split(low: number, high: number)
		if high - low < 2 then
			return
		end
		local middle = (low + high) // 2
		local way = points[high] - points[low]
		local usual = if high - low <= SMALL then SMALL_BEND else BEND
		local share = if random:NextNumber() < 0.1 then SHARP else usual
		local bend = math.clamp(
			gauss(random) * share * (if flat < 1 then WANDER else 1),
			-MOST_BEND,
			MOST_BEND
		) * way.Magnitude
		points[middle] = points[low]
			+ way * ((middle - low) / (high - low))
			+ sideways(random, way) * bend * Vector3.new(1, flat, 1)
		split(low, middle)
		split(middle, high)
	end
	split(1, pieces + 1)
	return points
end

--- A branch of a channel that begins after so many of its pieces.
local function fork(
	random: Random,
	parent: Channel,
	after: number,
	reach: number,
	isCrawler: boolean,
	lowest: number
): Channel
	local points = parent.Points
	local start = (points[after] + points[after + 1]) / 2
	local way = points[#points] - start
	-- Follows the direction of the whole more than that of the piece it leaves.
	local along = (way.Unit * 1.6 + (points[after + 1] - points[after]).Unit).Unit
	local range = if isCrawler then CRAWL_ANGLE else FORK_ANGLE
	local angle = math.rad(random:NextNumber(range.Min, range.Max))
	local aside = sideways(random, along)
	if isCrawler then
		aside = (aside * Vector3.new(1, 0.15, 1)).Unit
	end
	local length = way.Magnitude * reach
	local goal = start + (along * math.cos(angle) + aside * math.sin(angle)) * length
	if not isCrawler then
		goal = Vector3.new(goal.X, math.max(math.min(goal.Y, start.Y - 0.12 * length), lowest), goal.Z)
	end
	local pieces = math.clamp(math.round(FORK_PIECES * reach / FORK_LENGTH.Max), 5, FORK_PIECES)
	-- Branches get dimmer on their way, and what forks from them isn't brighter than they are there.
	local left = if parent.Order == 0 then 1 else 1 - Path.DIMS * (after - 0.5) / (#points - 1)
	local begin = parent.From + (parent.To - parent.From) * (after - 0.5) / (#points - 1)
	return {
		Points = jagged(random, start, goal, pieces, if isCrawler then CRAWL_FLAT else 1),
		From = begin,
		To = math.min(begin + (parent.To - begin) * reach * 1.25, 1),
		Level = parent.Level * left * random:NextNumber(0.45, 0.75),
		Order = parent.Order + 1,
		Parent = parent,
	}
end

--- Adds some branches to a main channel, with their own.
local function addForks(
	random: Random,
	branches: { Channel },
	main: Channel,
	count: number,
	isCrawler: boolean,
	lowest: number
)
	local pieces = #main.Points - 1
	for _ = 1, count do
		-- More of them near the beginning, which is up in the air, than near the end.
		local after = math.max(math.floor(pieces * (0.08 + 0.72 * random:NextNumber() ^ 1.2)), 1)
		local reach = FORK_LENGTH.Min + (FORK_LENGTH.Max - FORK_LENGTH.Min) * random:NextNumber() ^ 1.3
		local branch = fork(random, main, after, reach, isCrawler, lowest)
		table.insert(branches, branch)
		if #branch.Points > 8 then
			local place = random:NextInteger(3, #branch.Points - 3)
			local own = fork(random, branch, place, random:NextNumber(0.4, 0.8), isCrawler, lowest)
			table.insert(branches, own)
		end
	end
end

--- The main channels first, then their branches, the brightest first.
local function collect(channels: { Channel }, branches: { Channel }): { Channel }
	table.sort(branches, function(a: Channel, b: Channel)
		return a.Level * (a.To - a.From) > b.Level * (b.To - b.From)
	end)
	table.move(branches, 1, math.min(#branches, Path.BRANCHES), #channels + 1, channels)
	return channels
end

--- A bolt: one main channel from the clouds to where it ends.
function Path.bolt(seed: number, from: Vector3, to: Vector3): { Channel }
	local random = Random.new(seed)
	local main: Channel = {
		Points = jagged(random, from, to, Path.PIECES, 1),
		From = 0,
		To = 1,
		Level = 1,
		Order = 0,
	}
	local branches: { Channel } = {}
	addForks(random, branches, main, random:NextInteger(FORKS.Min, FORKS.Max), false, to.Y + ABOVE_GROUND)
	return collect({ main }, branches)
end

--- A crawler: ARMS main channels away from one place.
function Path.crawler(seed: number, from: Vector3): { Channel }
	local random = Random.new(seed)
	local angle = random:NextNumber(0, 2 * math.pi)
	local arms: { Channel }, branches: { Channel } = {}, {}
	for index = 1, Path.ARMS do
		local kind = if index == 1 then LONG_ARM else SHORT_ARM
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			* random:NextNumber(kind.Length.Min, kind.Length.Max)
		local arm: Channel = {
			Points = jagged(random, from, from + out, kind.Pieces, CRAWL_FLAT),
			From = 0,
			To = 1,
			Level = 1,
			Order = 0,
		}
		arms[index] = arm
		addForks(random, branches, arm, random:NextInteger(ARM_FORKS.Min, ARM_FORKS.Max), true, 0)
		angle += math.rad(random:NextNumber(ARM_ANGLE.Min, ARM_ANGLE.Max))
	end
	return collect(arms, branches)
end

--- What comes down to where a bolt begins, for those who are so high up that their clouds are far above it.
function Path.above(seed: number, from: Vector3, begin: Vector3, pieces: number): { Vector3 }
	return jagged(Random.new(seed + 1), from, begin, pieces, 1)
end

--- The place on a line that is nearest to a point.
local function onLine(from: Vector3, to: Vector3, point: Vector3): Vector3
	local along = to - from
	return from + along * math.clamp((point - from):Dot(along) / math.max(along:Dot(along), 1e-6), 0, 1)
end

--- The same for a way.
function Path.nearest(points: { Vector3 }, point: Vector3): Vector3
	local best, least = points[1], math.huge
	for index = 2, #points do
		local place = onLine(points[index - 1], points[index], point)
		local away = (place - point).Magnitude
		if away < least then
			best, least = place, away
		end
	end
	return best
end

--- One of every so many points, always with the first and the last. Those are kept that are farthest from a way without
--- them, so sharp bends stay and it never goes far from the channel.
function Path.thin(points: { Vector3 }, step: number): Way
	local count = math.max(math.round((#points - 1) / step), 2) + 1
	local kept = { 1, #points }
	while #kept < math.min(count, #points) do
		local farthest, before, most = 2, 1, -1
		for index = 2, #kept do
			local from, to = kept[index - 1], kept[index]
			for middle = from + 1, to - 1 do
				local away = (onLine(points[from], points[to], points[middle]) - points[middle]).Magnitude
				if away > most then
					farthest, before, most = middle, index, away
				end
			end
		end
		table.insert(kept, before, farthest)
	end
	local way: Way = { Points = {}, Parts = {} }
	for index, point in kept do
		way.Points[index] = points[point]
		way.Parts[index] = (point - 1) / (#points - 1)
	end
	return way
end

--- The same way without its small bends, for wide glows, which would fold over themselves there. Each point is the middle
--- of those around it, so it stays where the channel is.
function Path.smooth(points: { Vector3 }, step: number): Way
	local soft: { Vector3 } = table.clone(points)
	for index = 2, #points - 1 do
		local reach = math.min(step // 2, index - 1, #points - index)
		local sum = Vector3.zero
		for near = index - reach, index + reach do
			sum += points[near]
		end
		soft[index] = sum / (2 * reach + 1)
	end
	local count = math.max(math.round((#points - 1) / step), 2)
	local way: Way = { Points = {}, Parts = {} }
	for index = 0, count do
		way.Points[index + 1] = soft[1 + math.round(index * (#points - 1) / count)]
		way.Parts[index + 1] = index / count
	end
	return way
end

return Path
