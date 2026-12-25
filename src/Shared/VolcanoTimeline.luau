--!strict
--[[
	What a volcano does when, for the server and every device. Everything follows from t, the seconds since the ground
	began to shake, a seed and the strength, so whoever joins late sees the same moment as everyone else.

	The order is that of real ones. The ground shakes and cracks, and steam comes out. A cone of loose rock is heaped up,
	which takes a day or so in nature and GROW seconds here. A first blast clears its throat with dark ash. Then it
	erupts in bursts that come every few seconds but never evenly, with fountains, bombs and a column of ash, while lava runs
	over the rim and down, fast at first and then ever slower. In the end only steam is left, the lava turns black from
	below, and the mountain sinks back into the ground.
]]

local Shape = require(script.Parent.VolcanoShape)

export type Kind = Shape.Size & {
	Name: string,
	Words: string,
	--- Seconds between the first blast and the end of the eruption.
	Seconds: number,
	--- Studs above the rim that the ash gets to.
	Column: number,
	Streams: number,
	--- Studs across where a stream leaves the rim.
	Wide: number,
	--- Bombs that a burst throws at most, and how large they are.
	Bombs: number,
	Bomb: NumberRange,
	--- 0 to 1: how much of a storm there is in the ash, and how dark it gets around it.
	Storm: number,
	Gloom: number,
}
--- A stream of lava. Its way is a line down the slope that sways a little.
export type Stream = {
	Angle: number,
	Wide: number,
	--- When it begins to run, and how far it gets, in radii of the foot.
	From: number,
	Reach: number,
	Seed: number,
}
--- The moment of a burst, and how strong it is, up to 1.
export type Burst = { At: number, Power: number }
--- A piece of lava that is thrown out. It lands at a level offset from the middle.
export type Bomb = { At: number, Seconds: number, Offset: Vector3, Size: number, Seed: number }

local Timeline = {}

Timeline.KINDS = {
	{
		Name = "small",
		Words = "a small cone that spits lava",
		Height = 36,
		Radius = 62,
		Crater = 13,
		Seconds = 30,
		Column = 120,
		Streams = 2,
		Wide = 9,
		Bombs = 1,
		Bomb = NumberRange.new(0.9, 1.5),
		Storm = 0,
		Gloom = 0.4,
	},
	{
		Name = "large",
		Words = "a mountain with fountains and a tall column of ash",
		Height = 58,
		Radius = 98,
		Crater = 19,
		Seconds = 38,
		Column = 210,
		Streams = 4,
		Wide = 13,
		Bombs = 2,
		Bomb = NumberRange.new(1.1, 2.1),
		Storm = 0.6,
		Gloom = 0.7,
	},
	{
		Name = "huge",
		Words = "a giant that darkens the sky",
		Height = 84,
		Radius = 140,
		Crater = 27,
		Seconds = 46,
		Column = 320,
		Streams = 5,
		Wide = 18,
		Bombs = 3,
		Bomb = NumberRange.new(1.3, 3),
		Storm = 1,
		Gloom = 1,
	},
} :: { Kind }

--- Seconds: it begins to grow, is as high as it gets, and has its first blast.
Timeline.GROW, Timeline.GROWN, Timeline.ERUPT = 7, 19, 21
--- Seconds in which the eruption dies down, in which everything cools after that, and in which it sinks.
local WANE, COOL, SINK = 7, 8, 12
Timeline.WANE = WANE
--- Seconds in which it sinks when it is stopped.
Timeline.STOP = 2.5
--- Studs that its foot is deeper than the ground before it grows.
local HIDDEN = 3
--- Seconds between bursts.
local PAUSE = NumberRange.new(2.6, 5.4)
--- Studs per second squared for what is thrown. Slower than usual, which makes it look large.
Timeline.GRAVITY = 34
--- Seconds in which a stream has done two thirds of its way.
local RUN = 9
--- Seconds after which lava in the open has a crust, and part of the heat that is left under it.
local CRUST, UNDER = 5, 0.45

local function smooth(from: number, to: number, x: number): number
	local u = math.clamp((x - from) / (to - from), 0, 1)
	return u * u * (3 - 2 * u)
end
Timeline.smooth = smooth

--- Seconds at which the eruption begins to die down, at which it begins to sink, and at which it is gone.
function Timeline.times(kind: Kind): (number, number, number)
	local wane = Timeline.ERUPT + kind.Seconds
	local sink = wane + WANE + COOL
	return wane, sink, sink + SINK
end

--- How far it is out of the ground, 0 to 1. It comes in jolts, and goes down evenly.
function Timeline.risen(kind: Kind, t: number): number
	local _, sink, over = Timeline.times(kind)
	local up = math.clamp((t - Timeline.GROW) / (Timeline.GROWN - Timeline.GROW), 0, 1)
	-- Three jolts, each slower at its end, over an even rise.
	local jolts = up - math.sin(up * 3 * 2 * math.pi) / (3 * 2 * math.pi) * 0.75
	return smooth(0, 1, 0.12 + 0.88 * jolts) * smooth(0, 0.06, up) * (1 - smooth(sink, over, t))
end

--- Studs that everything of it is lower than when it is grown, for how far it is out.
function Timeline.sunk(kind: Kind, risen: number): number
	return -(1 - risen) * (kind.Height * 1.14 + HIDDEN)
end

--- All bursts, in order. The first clears the throat and is the strongest.
function Timeline.bursts(kind: Kind, seed: number): { Burst }
	local random = Random.new(seed + 101)
	local wane = Timeline.times(kind)
	local bursts: { Burst } = { { At = Timeline.ERUPT, Power = 1 } }
	local at = Timeline.ERUPT + 4
	while at < wane do
		table.insert(bursts, { At = at, Power = random:NextNumber(0.4, 0.95) })
		at += random:NextNumber(PAUSE.Min, PAUSE.Max)
	end
	return bursts
end

--- How strongly it erupts, 0 to about 1.2: a base that comes and goes slowly, and bursts on top.
function Timeline.power(kind: Kind, seed: number, bursts: { Burst }, t: number): number
	local wane = Timeline.times(kind)
	if t < Timeline.ERUPT or t > wane + WANE then
		return 0
	end
	local base = 0.5 + 0.28 * math.noise(seed, t * 0.21) + 0.14 * math.noise(seed + 9, t * 0.63)
	local most = 0
	for _, burst in bursts do
		local since = t - burst.At
		if since > 0 and since < 8 then
			most = math.max(most, burst.Power * smooth(0, 0.35, since) * math.exp(-since / 2.1))
		end
	end
	return (base * smooth(Timeline.ERUPT, Timeline.ERUPT + 2.5, t) + 0.75 * most)
		* (1 - smooth(wane, wane + WANE, t))
end

--- How strongly the ground shakes, 0 to 1. It swells before anything can be seen.
function Timeline.tremor(kind: Kind, t: number): number
	local wane, sink, over = Timeline.times(kind)
	local early = 0.2 * smooth(0, 3, t) + 0.5 * smooth(3, Timeline.GROW + 1, t)
	local growing = 0.7
		* smooth(Timeline.GROW, Timeline.GROW + 1.5, t)
		* (1 - smooth(Timeline.GROWN - 2, Timeline.ERUPT, t))
	local erupting = 0.32
		* smooth(Timeline.ERUPT - 0.5, Timeline.ERUPT, t)
		* (1 - smooth(wane, wane + WANE, t))
	local sinking = 0.45 * smooth(sink, sink + 2, t) * (1 - smooth(over - 4, over - 0.5, t))
	return math.max(early * (1 - smooth(Timeline.GROWN, Timeline.ERUPT, t)), growing, erupting, sinking)
end

--- The streams, spread around the mountain.
function Timeline.streams(kind: Kind, seed: number): { Stream }
	local random = Random.new(seed + 202)
	local turn = random:NextNumber(0, 2 * math.pi)
	local streams: { Stream } = {}
	for index = 1, kind.Streams do
		streams[index] = {
			Angle = turn + (index + random:NextNumber(-0.22, 0.22)) / kind.Streams * 2 * math.pi,
			Wide = kind.Wide * (if index == 1 then 1.25 else random:NextNumber(0.7, 1)),
			From = Timeline.ERUPT + 1.5 + 2.6 * (index - 1) + random:NextNumber(0, 1.5),
			-- The first gets out onto the plain.
			Reach = if index == 1 then 1.12 else random:NextNumber(0.62, 1.02),
			Seed = random:NextNumber(0, 900),
		}
	end
	return streams
end

--- The angle at which a stream is, so far from the middle, and how wide it is there. It widens where the slope gets flat.
function Timeline.course(kind: Kind, stream: Stream, out: number): (number, number)
	local along = out / kind.Radius
	return stream.Angle + 0.34 * math.noise(stream.Seed, 2.6 * along) + 0.1 * math.noise(
		stream.Seed + 30,
		7 * along
	),
		stream.Wide * (0.62 + 0.55 * along + 0.3 * math.noise(stream.Seed + 60, 6 * along))
end

--- How far from the middle the front of a stream has got.
function Timeline.front(kind: Kind, stream: Stream, t: number): number
	local since = math.max(t - stream.From, 0)
	return kind.Crater * 0.9
		+ (stream.Reach * kind.Radius - kind.Crater * 0.9)
			* (1 - math.exp(-since / RUN))
			/ (1 - math.exp(-kind.Seconds / RUN))
end

--- How hot the lava of a stream is so far from the middle, 1 at the rim to 0 when it is black.
function Timeline.heat(kind: Kind, stream: Stream, out: number, t: number): number
	local wane = Timeline.times(kind)
	local front = Timeline.front(kind, stream, t)
	if t < stream.From or out > front then
		return 0
	end
	local along = math.clamp((out - kind.Crater) / (stream.Reach * kind.Radius - kind.Crater), 0, 1)
	-- What has run far has had time to cool. The front is broken open all the time, so it glows.
	local fresh = 1 - (1 - UNDER) * smooth(0, 1, along * (t - stream.From) / CRUST * 0.6)
	local head = 0.8 * math.exp(-(front - out) / (0.07 * kind.Radius))
	-- When no more comes the channel runs empty from above, and the thick end stays hot the longest.
	local cooled = smooth(wane + 1 + 3 * along, wane + WANE + 2 + 6 * along, t)
	return math.max(fresh, math.min(head, 1)) * (1 - cooled)
end

--- How hot the lake in the crater is.
function Timeline.lake(kind: Kind, t: number): number
	local wane, sink = Timeline.times(kind)
	return smooth(Timeline.GROW + 4, Timeline.GROWN, t) * (1 - smooth(wane + 4, sink + 2, t))
end

--- Everything that is thrown out, in the order in which it lands. Several of a burst land one after the other.
function Timeline.bombs(kind: Kind, seed: number): { Bomb }
	local random = Random.new(seed + 303)
	local bombs: { Bomb } = {}
	for index, burst in Timeline.bursts(kind, seed) do
		local count = math.max(1, math.round(kind.Bombs * (if index == 1 then 2 else 1.4) * burst.Power))
		for _ = 1, count do
			local angle = random:NextNumber(0, 2 * math.pi)
			-- Most fall back onto the cone, and some beyond it.
			local far = kind.Radius * (0.38 + 0.95 * random:NextNumber() ^ 1.3)
			local seconds = random:NextNumber(3.4, 5)
			table.insert(bombs, {
				At = burst.At + random:NextNumber(0.05, 0.7) + seconds,
				Seconds = seconds,
				Offset = Vector3.new(math.cos(angle) * far, 0, math.sin(angle) * far),
				Size = random:NextNumber(kind.Bomb.Min, kind.Bomb.Max),
				Seed = random:NextInteger(1, 2 ^ 30),
			})
		end
	end
	table.sort(bombs, function(a: Bomb, b: Bomb)
		return a.At < b.At
	end)
	return bombs
end

--- Where a bomb is that flies from one place to another, so many seconds before it lands.
function Timeline.flight(from: Vector3, to: Vector3, seconds: number, left: number): Vector3
	local since = seconds - left
	local up = (to.Y - from.Y) / seconds + 0.5 * Timeline.GRAVITY * seconds
	local share = since / seconds
	return Vector3.new(
		from.X + (to.X - from.X) * share,
		from.Y + up * since - 0.5 * Timeline.GRAVITY * since * since,
		from.Z + (to.Z - from.Z) * share
	)
end

--- When lightning flashes in the ash: at bursts and in between, never close together. Each has one or two strokes, for
--- which the device asks how much it may flash.
function Timeline.flashes(kind: Kind, seed: number): { number }
	local flashes: { number } = {}
	if kind.Storm == 0 then
		return flashes
	end
	local random = Random.new(seed + 404)
	local wane = Timeline.times(kind)
	local at = Timeline.ERUPT + 1.6
	while at < wane do
		table.insert(flashes, at)
		at += random:NextNumber(1.9, 5.5) / kind.Storm
	end
	return flashes
end

return Timeline
