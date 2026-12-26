--!strict
--[[
	What an earthquake does when, for the server and every device. Everything follows from t, the seconds since it began,
	a seed and the strength.

	It is like a real one. Two kinds of waves leave the same place together. The fast ones come first: a thud and a fine
	trembling. The slow ones do the damage and come a few seconds later as single, uneven jolts. What is left at the end is
	long and rolls slowly. The farther away, the longer between the two, and the weaker both. After a pause come aftershocks,
	each weaker than the one before, though never evenly.

	  Shock   the main one, or an aftershock
	  Jolt    one blow of a shock. It runs over the ground as a ring, and whatever it gets to is shaken then
]]

export type Kind = {
	Words: string,
	--- 0 to 1: how strongly it shakes, compared with the strongest.
	Power: number,
	--- Seconds between the first trembling and the first jolt, and seconds of strong shaking.
	Lead: number,
	Seconds: number,
	Aftershocks: number,
	--- Studs of the crack that tears open, how wide it gets, and how many smaller ones there are around each player.
	Length: number,
	Wide: number,
	Small: number,
	--- 0 to 1: how likely it is that a full jolt throws somebody over.
	Falls: number,
}

export type Jolt = {
	--- When it leaves the middle.
	At: number,
	Power: number,
	--- Level and one long: which way it throws things.
	Way: Vector3,
}

export type Shock = {
	--- When its first jolt leaves the middle, and seconds before that in which it only trembles.
	At: number,
	Lead: number,
	Seconds: number,
	Power: number,
	Jolts: { Jolt },
}

local Timeline = {}

Timeline.KINDS = {
	{
		Words = "hardly anybody notices",
		Power = 0.08,
		Lead = 1.6,
		Seconds = 2.5,
		Aftershocks = 0,
		Length = 0,
		Wide = 0,
		Small = 0,
		Falls = 0,
	},
	{
		Words = "a faint trembling",
		Power = 0.14,
		Lead = 1.8,
		Seconds = 3.5,
		Aftershocks = 0,
		Length = 0,
		Wide = 0,
		Small = 0,
		Falls = 0,
	},
	{
		Words = "loose things rattle",
		Power = 0.22,
		Lead = 2,
		Seconds = 5,
		Aftershocks = 1,
		Length = 0,
		Wide = 0,
		Small = 0,
		Falls = 0,
	},
	{
		Words = "a jolt, and dust comes down",
		Power = 0.34,
		Lead = 2.4,
		Seconds = 6,
		Aftershocks = 1,
		Length = 0,
		Wide = 0,
		Small = 2,
		Falls = 0,
	},
	{
		Words = "the ground cracks",
		Power = 0.47,
		Lead = 2.8,
		Seconds = 8,
		Aftershocks = 2,
		Length = 90,
		Wide = 1.6,
		Small = 4,
		Falls = 0,
	},
	{
		Words = "people stumble",
		Power = 0.6,
		Lead = 3.2,
		Seconds = 11,
		Aftershocks = 2,
		Length = 150,
		Wide = 3.4,
		Small = 6,
		Falls = 0.2,
	},
	{
		Words = "the ground tears open, and people fall",
		Power = 0.76,
		Lead = 3.5,
		Seconds = 14,
		Aftershocks = 3,
		Length = 230,
		Wide = 6,
		Small = 8,
		Falls = 0.5,
	},
	{
		Words = "hardly anybody stays on their feet",
		Power = 0.89,
		Lead = 3.8,
		Seconds = 18,
		Aftershocks = 3,
		Length = 320,
		Wide = 8.5,
		Small = 10,
		Falls = 0.75,
	},
	{
		Words = "the big one",
		Power = 1,
		Lead = 4.2,
		Seconds = 24,
		Aftershocks = 4,
		Length = 420,
		Wide = 12,
		Small = 12,
		Falls = 0.92,
	},
} :: { Kind }

--- Seconds of stillness at first, in which the message and its effect get everywhere.
local STILL = 0.8
--- Studs per second of the fast waves and the slow ones. Real ones are far faster, but over a map nobody could see that.
local FAST, SLOW = 900, 260
--- Studs from which on it takes no longer, or players far away would have to wait for it.
local FARTHEST = 700
--- Studs around the middle in which it is strongest, and beyond which it isn't any weaker. Then the part that is left of the
--- weakest and of the strongest.
local NEAR, FAR = 90, 1600
local LEAST, MOST = 0.25, 0.6
--- Seconds that a shock takes to die away after its last jolt.
local DIES = 4.5
--- Seconds without anything after the main shock, and between aftershocks.
local HUSH, BETWEEN = NumberRange.new(3.5, 5.5), NumberRange.new(3, 6.5)
--- Seconds after everything in which dust settles, and in which the cracks close after that.
local SETTLES = 5
Timeline.CLOSES = 5.5
--- Seconds in which everything fades when it is stopped.
Timeline.STOP = 1.5
--- Seconds after its first jolt at which the ground begins to tear, and studs per second at which that runs on.
Timeline.TEARS, Timeline.TEARING = 0.15, 95

local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- How strong a shock still is at a part of its strong shaking, from 0 to 1: at once there, then fading.
local function wane(part: number): number
	return smooth(-0.02, 0.05, part) * (1 - 0.72 * smooth(0.3, 1, part))
end

--- Draws one shock. Its largest jolt is never the first one, so nobody knows when the worst is over.
local function draw(random: Random, at: number, lead: number, seconds: number, power: number): Shock
	local jolts: { Jolt } = {}
	local heading = random:NextNumber(0, 2 * math.pi)
	local moment, index = 0, 0
	while moment < seconds do
		index += 1
		local size = if index == 1
			then 0.72
			elseif index == 2 then 1
			else wane(moment / seconds) * random:NextNumber(0.45, 0.95)
		-- To and fro, and never quite along the same line.
		heading += math.pi + random:NextNumber(-0.8, 0.8)
		table.insert(jolts, {
			At = at + moment,
			Power = power * size,
			Way = Vector3.new(math.cos(heading), 0, math.sin(heading)),
		})
		moment += if index == 1 then random:NextNumber(0.9, 1.3) else random:NextNumber(0.75, 2.3)
	end
	return { At = at, Lead = lead, Seconds = seconds, Power = power, Jolts = jolts }
end

--- All shocks of one, in order. The first is the main one.
function Timeline.shocks(strength: number, seed: number): { Shock }
	local kind = Timeline.KINDS[strength]
	local random = Random.new(seed + 11)
	local shocks = { draw(random, STILL + kind.Lead, kind.Lead, kind.Seconds, kind.Power) }
	local ends = shocks[1].At + kind.Seconds + DIES
	local power = kind.Power
	for index = 1, kind.Aftershocks do
		local pause = if index == 1 then HUSH else BETWEEN
		local lead = random:NextNumber(0.6, 1.1)
		power *= if index == 1 then random:NextNumber(0.55, 0.68) else random:NextNumber(0.6, 0.85)
		local at = ends + random:NextNumber(pause.Min, pause.Max) + lead
		local seconds = 1.2 + 3 * power * random:NextNumber(0.8, 1.3)
		table.insert(shocks, draw(random, at, lead, seconds, power))
		ends = at + seconds + 0.4 * DIES
	end
	return shocks
end

--- Every jolt of all shocks, in order.
function Timeline.jolts(shocks: { Shock }): { Jolt }
	local all: { Jolt } = {}
	for _, shock in shocks do
		table.move(shock.Jolts, 1, #shock.Jolts, #all + 1, all)
	end
	return all
end

--- When the ground is still for good, when cracks begin to close, and when nothing is left. A weak one has nothing that has to
--- settle.
function Timeline.times(strength: number, shocks: { Shock }): (number, number, number)
	local last = shocks[#shocks]
	local still = last.At + last.Seconds + DIES + FARTHEST / SLOW
	local closes = still + if strength < 4 then 0 else SETTLES
	return still, closes, closes + if strength < 4 then 1 else Timeline.CLOSES + 1
end

--- Seconds that the slow waves need over so many studs.
function Timeline.delay(distance: number): number
	return math.min(distance, FARTHEST) / SLOW
end

--- What arrives of it that many studs from the middle, from 0 to 1.
function Timeline.felt(kind: Kind, distance: number): number
	local least = LEAST + (MOST - LEAST) * kind.Power
	local part = 1 - math.clamp((distance - NEAR) / (FAR - NEAR), 0, 1)
	return least + (1 - least) * part * part
end

--- How strongly the ground trembles and rolls that far from the middle, each from 0 to 1. Trembling comes first, rolling
--- with the jolts, and rolling is what stays at the end.
function Timeline.shaking(kind: Kind, shocks: { Shock }, t: number, distance: number): (number, number)
	local tremble, roll = 0, 0
	local far = math.min(distance, FARTHEST)
	for _, shock in shocks do
		local first = shock.At - shock.Lead + far / FAST
		local main = shock.At + far / SLOW
		if t <= first or t > main + shock.Seconds + DIES then
			continue
		end
		local since, seconds = t - main, shock.Seconds
		local fades = 1 - smooth(seconds, seconds + DIES, since)
		-- It grows before the jolts come, slowly at first.
		local before = (0.25 + 0.75 * math.clamp((t - first) / math.max(main - first, 0.1), 0, 1) ^ 2)
			* smooth(0, 0.25, t - first)
		tremble += shock.Power * if since < 0
			then 0.55 * before
			else (0.55 + 0.45 * wane(since / seconds))
				* (1 - 0.6 * smooth(0.4 * seconds, seconds, since))
				* fades
		if since > 0 then
			roll += shock.Power * math.max(wane(since / seconds), 0.3 * smooth(0, 1, since)) * fades
		end
	end
	local felt = Timeline.felt(kind, distance)
	return math.min(tremble, 1) * felt, math.min(roll, 1) * felt
end

--- How far a crack is open at a part of its length, from 0 to 1, that is torn at a time: about halfway at once, and every
--- later jolt of the same shock pulls it open further.
function Timeline.open(t: number, tears: number, jolts: { Jolt }): number
	if t <= tears then
		return 0
	end
	local all, sofar = 0, 0
	for _, jolt in jolts do
		if jolt.At > tears + 0.3 then
			all += jolt.Power
			sofar += jolt.Power * smooth(jolt.At, jolt.At + 0.5, t)
		end
	end
	local torn = smooth(0, 0.45, t - tears)
	return if all == 0 then torn else 0.55 * torn + 0.45 * sofar / all
end

--- How much the ground is thrown up right now by the jolts, from 0 to about 1. T is without the seconds
--- that they need to get to that place.
function Timeline.heave(t: number, jolts: { Jolt }): number
	local much = 0
	for _, jolt in jolts do
		local since = t - jolt.At
		if since > 0 and since < 0.6 then
			much = math.max(much, jolt.Power * smooth(0, 0.08, since) * (1 - smooth(0.1, 0.6, since)))
		end
	end
	return much
end

return Timeline
