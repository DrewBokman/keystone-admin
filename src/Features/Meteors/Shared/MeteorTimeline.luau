--!strict
--[[
	What a meteor shower does when, for the server and every device. Everything follows from t, the seconds since it
	began, a seed and the strength.

	Rocks of one shower all come from the same direction, on lines next to each other, which makes them seem to spread
	from one point of the sky. Most are dust and burn up far above within a second. The larger ones last longer, glow
	white in front and orange behind, leave a train of smoke, lose pieces, and hit the ground before anybody hears them.
	A shower begins with a few, gets denser, and ends with stragglers.
]]

export type Kind = {
	Words: string,
	--- Seconds in which rocks come.
	Seconds: number,
	--- How many burn up in the sky, and how many land.
	Streaks: number,
	Rocks: number,
	--- Studs across a rock.
	Size: NumberRange,
	--- Studs around the middle in which they land.
	Reach: number,
	--- Studs across the giant, if there is one.
	Giant: number?,
	--- 0 to 1: how dark and dusty the air gets.
	Gloom: number,
}
--- One that burns up in the sky. Offsets are from the middle of the shower.
export type Streak = {
	At: number,
	Seconds: number,
	From: Vector3,
	To: Vector3,
	--- Studs across the light, and 0 to 1 for how bright it is.
	Wide: number,
	Bright: number,
	--- Whether it is a fireball, which ends with a burst that is heard on the ground.
	IsBolide: boolean,
	Seed: number,
}
--- One that is going to land, at an offset from the middle. Direction is the way it flies.
export type Drop = {
	At: number,
	Offset: Vector3,
	Direction: Vector3,
	Size: number,
	Seed: number,
	IsGiant: boolean,
}
--- One that lands, as the server tells devices: where, and which way the ground faces there. On rough ground there is no
--- crater.
export type Rock = {
	At: number,
	Place: Vector3,
	Normal: Vector3,
	Direction: Vector3,
	Size: number,
	Seed: number,
	IsGiant: boolean?,
	IsRough: boolean?,
}

local Timeline = {}

Timeline.KINDS = {
	{
		Words = "shooting stars, and nothing lands",
		Seconds = 40,
		Streaks = 210,
		Rocks = 0,
		Size = NumberRange.new(0),
		Reach = 0,
		Gloom = 0,
	},
	{
		Words = "a few small rocks land",
		Seconds = 40,
		Streaks = 90,
		Rocks = 9,
		Size = NumberRange.new(1.4, 2.4),
		Reach = 120,
		Gloom = 0.15,
	},
	{
		Words = "a shower of rocks",
		Seconds = 42,
		Streaks = 66,
		Rocks = 24,
		Size = NumberRange.new(1.8, 3.8),
		Reach = 145,
		Gloom = 0.35,
	},
	{
		Words = "a bombardment",
		Seconds = 44,
		Streaks = 60,
		Rocks = 44,
		Size = NumberRange.new(2.2, 5.6),
		Reach = 175,
		Gloom = 0.65,
	},
	{
		Words = "a bombardment with one giant",
		Seconds = 50,
		Streaks = 60,
		Rocks = 46,
		Size = NumberRange.new(2.2, 6),
		Reach = 190,
		Giant = 27,
		Gloom = 1,
	},
} :: { Kind }

--- Seconds for which one that lands can be seen on its way, and a giant.
Timeline.FLIGHT, Timeline.GIANT_FLIGHT = 4.2, 11
--- Studs per second.
local SPEED, GIANT_SPEED = 250, 145
--- Seconds before it lands from which its light shows on the ground where it is going to.
Timeline.WARNING, Timeline.GIANT_WARNING = 3, 9
--- Seconds between two that land, at least. Each lights up the ground, and eyes stand three rises in a second.
local GAP = 0.42
--- Seconds after the beginning at which the first lands. Everyone has seen some in the sky by then.
local FIRST = 8
--- Seconds without rocks before the giant and after it, so that everyone looks at it.
local HUSH, STUNNED = 2.6, 4
--- Part of the time at which the giant lands.
local GIANT_AT = 0.66
--- Seconds in which a crater cools and then fades, and for a giant.
Timeline.COOLS, Timeline.FADES, Timeline.GIANT_COOLS = 9, 5, 22
--- How steeply they come down, in radians, and how much single ones differ from that.
local STEEP, APART = NumberRange.new(0.72, 0.95), 0.07
--- Height of those that burn up, in studs over the ground.
local SKY = NumberRange.new(420, 820)

--- Seconds in which everything fades when it is stopped.
Timeline.STOP = 1.5

local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- Radius of the crater of a rock.
function Timeline.crater(size: number, isGiant: boolean?): number
	return if isGiant then 1.35 * size else 1.3 + 1.75 * size
end

--- Studs from the middle of an impact in which people get hurt, and in which they are pushed.
function Timeline.danger(size: number, isGiant: boolean?): (number, number)
	local crater = Timeline.crater(size, isGiant)
	return if isGiant then 2.1 * crater else 5 + 1.7 * crater,
		if isGiant then 3.4 * crater else 10 + 2.6 * crater
end

--- Where a rock is so many seconds before it lands, from where it lands.
function Timeline.path(rock: { Direction: Vector3, IsGiant: boolean? }, left: number): Vector3
	return rock.Direction * -(left * if rock.IsGiant then GIANT_SPEED else SPEED)
end

--- The seconds that a rock can be seen on its way.
function Timeline.flight(rock: { IsGiant: boolean? }): number
	return if rock.IsGiant then Timeline.GIANT_FLIGHT else Timeline.FLIGHT
end

--- How dense it is at a part of the time, 0 to 1.
local function density(part: number): number
	return smooth(-0.15, 0.55, part) * (1 - 0.85 * smooth(0.78, 1, part))
end

--- Moments that are as dense as the shower is, at least so far apart, in order.
local function moments(random: Random, count: number, from: number, to: number, gap: number): { number }
	local list: { number } = {}
	for _ = 1, 40 * count do
		if #list >= count then
			break
		end
		local part = random:NextNumber()
		if random:NextNumber() < density(part) then
			local at = from + part * (to - from)
			local isFree = true
			for _, other in list do
				isFree = isFree and math.abs(other - at) >= gap
			end
			if isFree then
				table.insert(list, at)
			end
		end
	end
	table.sort(list)
	return list
end

--- Seconds after which nothing is left of it.
function Timeline.over(strength: number): number
	local kind = Timeline.KINDS[strength]
	return if kind.Rocks == 0
		then kind.Seconds + 4
		elseif kind.Giant then math.max(
			kind.Seconds + Timeline.COOLS + Timeline.FADES,
			kind.Seconds * GIANT_AT + Timeline.GIANT_COOLS + Timeline.FADES
		) + 1
		else kind.Seconds + Timeline.COOLS + Timeline.FADES + 1
end

--- The way that everything of a shower flies.
function Timeline.direction(seed: number): Vector3
	local random = Random.new(seed)
	local heading = random:NextNumber(0, 2 * math.pi)
	local steep = random:NextNumber(STEEP.Min, STEEP.Max)
	return Vector3.new(
		math.cos(heading) * math.cos(steep),
		-math.sin(steep),
		math.sin(heading) * math.cos(steep)
	)
end

local function astray(random: Random, direction: Vector3, much: number): Vector3
	return (direction + random:NextUnitVector() * random:NextNumber(0, much)).Unit
end

--- Those that burn up in the sky, in order.
function Timeline.streaks(strength: number, seed: number): { Streak }
	local kind = Timeline.KINDS[strength]
	local random = Random.new(seed + 11)
	local direction = Timeline.direction(seed)
	local streaks: { Streak } = {}
	--- Four fireballs without rocks, one with few, none when rocks are enough of a show.
	local bolides = if kind.Rocks == 0
		then { 0.2, 0.43, 0.67, 0.86 }
		elseif kind.Rocks < 20 then { 0.9 }
		else {}
	for _, at in moments(random, kind.Streaks, 0.4, kind.Seconds, 0.05) do
		-- Most are faint. A few stand out.
		local bright = 0.45 + 0.55 * random:NextNumber() ^ 1.8
		local angle, far = random:NextNumber(0, 2 * math.pi), 1150 * math.sqrt(random:NextNumber(0.02, 1))
		local height = random:NextNumber(SKY.Min, SKY.Max)
		local middle = Vector3.new(math.cos(angle) * far, height, math.sin(angle) * far)
		local along = astray(random, direction, APART) * random:NextNumber(260, 540) * (0.6 + bright)
		table.insert(streaks, {
			At = at,
			Seconds = random:NextNumber(0.45, 0.95) + 0.35 * bright,
			From = middle - along / 2,
			To = middle + along / 2,
			Wide = 4 + 12 * bright,
			Bright = bright,
			IsBolide = false,
			Seed = random:NextInteger(1, 2 ^ 30),
		})
	end
	for _, part in bolides do
		local angle = random:NextNumber(0, 2 * math.pi)
		local over = Vector3.new(math.cos(angle) * 260, 330, math.sin(angle) * 260)
		local along = astray(random, direction * Vector3.new(1, 0.45, 1), APART) * 900
		table.insert(streaks, {
			At = part * kind.Seconds,
			Seconds = 3.4,
			From = over - along * 0.75,
			To = over + along * 0.25,
			Wide = 15,
			Bright = 1,
			IsBolide = true,
			Seed = random:NextInteger(1, 2 ^ 30),
		})
	end
	table.sort(streaks, function(a: Streak, b: Streak)
		return a.At < b.At
	end)
	return streaks
end

--- Those that land, in order of when they do.
function Timeline.drops(strength: number, seed: number): { Drop }
	local kind = Timeline.KINDS[strength]
	local random = Random.new(seed + 22)
	local direction = Timeline.direction(seed)
	local drops: { Drop } = {}
	local giantAt = GIANT_AT * kind.Seconds
	for _, at in moments(random, kind.Rocks, FIRST, kind.Seconds, GAP) do
		local angle, far = random:NextNumber(0, 2 * math.pi), kind.Reach * math.sqrt(random:NextNumber())
		-- Small ones are many, large ones few.
		local size = kind.Size.Min + (kind.Size.Max - kind.Size.Min) * random:NextNumber() ^ 1.9
		local drop = {
			At = at,
			Offset = Vector3.new(math.cos(angle) * far, 0, math.sin(angle) * far),
			Direction = astray(random, direction, APART),
			Size = size,
			Seed = random:NextInteger(1, 2 ^ 30),
			IsGiant = false,
		}
		if not kind.Giant or at < giantAt - HUSH or at > giantAt + STUNNED then
			table.insert(drops, drop)
		end
	end
	if kind.Giant then
		local angle = random:NextNumber(0, 2 * math.pi)
		table.insert(drops, {
			At = giantAt,
			Offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * 0.72 * kind.Reach,
			Direction = direction,
			Size = kind.Giant,
			Seed = random:NextInteger(1, 2 ^ 30),
			IsGiant = true,
		})
		table.sort(drops, function(a: Drop, b: Drop)
			return a.At < b.At
		end)
	end
	return drops
end

return Timeline
