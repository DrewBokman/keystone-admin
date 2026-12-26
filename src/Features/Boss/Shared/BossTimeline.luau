--!strict
--[[
	What the giant of ;boss does and when, for the server, which decides whom it hits, and for the devices, which draw it. The server
	only sends an act: what it does, from which server time on, and where. Everything else follows from that in here, so the marks that
	people see on the ground are the very ones that count.

		local stand = Timeline.Frame(act, now - act.At, size)       -- the ground between its feet
		for _, mark in Timeline.Marks(act, size) do ... end         -- where it hits, and when

	Size is how tall the giant is, compared with one of USUAL studs.
]]

local BossBody = require("./BossBody")
local BossPoses = require("./BossPoses")

export type Kind =
	"drop"
	| "climb"
	| "idle"
	| "walk"
	| "leap"
	| "stomp"
	| "sweep"
	| "slam"
	| "throw"
	| "charge"
	| "beam"
	| "call"
	| "roar"
	| "stagger"
	| "fall"
	| "leave"

export type Act = {
	--- Counts up, so that nobody takes an old one for a new one.
	Id: number,
	Kind: Kind,
	--- Server time at which it begins.
	At: number,
	--- Where it stands then, which way it looked before, and which way it looks in it, as angles around Y.
	Place: Vector3,
	From: number,
	Yaw: number,
	--- How fast it is, where 1 is the usual.
	Pace: number,
	--- The way of a walk or charge, where a leap lands, or where rocks do.
	Spots: { Vector3 }?,
	--- Studs per second of a walk or charge, and studs of one step.
	Speed: number?,
	Step: number?,
	--- -1 when the other arm or leg does it.
	Side: number?,
	--- Seconds that an idle takes.
	Seconds: number?,
	--- Whether a blow runs on through the ground.
	IsLong: boolean?,
	--- Where it was, seen from its place, when it was in the air or in the ground as its last act began. It comes down first.
	Off: Vector3?,
}

export type Mark = {
	--- A disc; a part of one that an arm mows from one side to the other; a lane that it runs down; or a ring that runs outwards.
	Shape: "disc" | "sector" | "lane" | "wave",
	--- Seconds after the start of the act at which it is shown, at which it hits, and until when.
	Shown: number,
	Hits: number,
	Until: number,
	Place: Vector3,
	Yaw: number,
	--- Studs: of a disc or sector, how far a ring gets, or how long a lane is.
	Radius: number,
	--- Half of the angle of a sector, in radians, and from which side it is mown.
	Half: number,
	Side: number,
	--- Half of how wide a lane is, or how far a ring reaches to both sides.
	Width: number,
	--- Studs per second of a lane or ring.
	Speed: number,
	--- What it is for the damage, see Server/Boss/Blows.
	Blow: string,
}

--- Where on a part something is, as shares of its size.
export type Weak = { Part: string, At: Vector3 }

local Timeline = {
	--- Studs that a giant is tall for which all other numbers are.
	USUAL = 30,
	PHASES = 3,
	--- How much of its health is left when the second and the last phase begin.
	TURNS = { 0.66, 0.33 },
	--- Seconds until it lands, stands and has roared, for both ways of coming, and at which its name is shown.
	LANDS = 3.05,
	BREAKS_OUT = 1,
	ROARS = 5.65,
	NAMED = 5.4,
	--- Seconds that its beam burns, that it stays down when a weak spot breaks, and that rocks fly at least and at most.
	BEAM = 5.5,
	--- Studs around the end of the beam that burn.
	BEAM_REACH = 5,
	--- How far to a side its head follows the beam, in radians.
	BEAM_TURNS = math.rad(105),
	--- After its last blow it falls slower at first. Seconds until it lies there, and until it bursts.
	FALLS = 5.4,
	BURSTS = 6.6,
	--- Seconds in which nothing is left after its end.
	AFTER = 5,
	--- Seconds of a jump out of the map, and until it is gone.
	LEAVES = 2.65,
	--- Seconds until it stands on the ground again when its end came in the middle of a leap.
	COMES_DOWN = 0.7,
	--- Where its weak spots are: on which part, and where on that, as shares of its size.
	WEAK = {
		{ Part = "UpperTorso", At = Vector3.new(0, 0.08, -0.52) },
		{ Part = "RightUpperArm", At = Vector3.new(0.35, 0.36, 0) },
		{ Part = "LeftLowerLeg", At = Vector3.new(0, 0.42, -0.52) },
		{ Part = "UpperTorso", At = Vector3.new(0, 0.1, 0.52) },
		{ Part = "LeftUpperArm", At = Vector3.new(-0.35, 0.36, 0) },
		{ Part = "RightLowerLeg", At = Vector3.new(0, 0.42, -0.52) },
	} :: { Weak },
	--- The same ones on a body with six parts. Its arms are wider, so theirs are on an edge that can be hit from the front and the side.
	OLD_WEAK = {
		{ Part = "Torso", At = Vector3.new(0, 0.15, -0.52) },
		{ Part = "Right Arm", At = Vector3.new(0.48, 0.2, -0.48) },
		{ Part = "Left Leg", At = Vector3.new(0, -0.05, -0.52) },
		{ Part = "Torso", At = Vector3.new(0, 0.15, 0.52) },
		{ Part = "Left Arm", At = Vector3.new(-0.48, 0.2, -0.48) },
		{ Part = "Right Leg", At = Vector3.new(0, -0.05, -0.52) },
	} :: { Weak },
	--- Studs around the middle of one that count as it.
	WEAK_REACH = 2.7,
}

--- Seconds for which every blow is announced at least.
local LEAST = 0.95
--- By act, studs that somebody has to run at most to get away from it, for the usual size.
local ESCAPES: { [string]: number } = { leap = 17, stomp = 10, sweep = 12.5, slam = 13.2, charge = 8.5 }
--- Seconds that people have besides that, to see it and to turn around. When it is as fast as this or slower, and when it is faster.
local USUAL_PACE, CALM, HASTY = 1, 0.62, 0.42

--- By act, the moments at the usual pace: when it hits, and when it is over.
local HITS: { [string]: number } = {
	leap = 2.05,
	stomp = 1.28,
	sweep = 1.15,
	slam = 1.33,
	charge = 1.4,
	beam = 1.6,
	throw = 1.88,
	stagger = 0.35,
}
local ENDS: { [string]: number } = {
	drop = 8.2,
	climb = 8.2,
	leap = 3.2,
	stomp = 2.4,
	sweep = 2.7,
	slam = 2.8,
	throw = 3,
	charge = 1.4,
	beam = 1.6,
	call = 3.1,
	roar = 3.2,
	stagger = 5.5,
	fall = 11.6,
	leave = 4.2,
}
--- When it leaves the ground for a leap.
local OFF = 1
--- Seconds that it takes to turn around, at the usual pace, and to stop after a charge.
local TURN, HALT = 0.55, 1.1
--- Seconds between two rocks, and that they fly.
local ROCKS_APART, ROCK_FLIES = 0.22, 1.35
--- How long an arm takes from one side to the other.
local MOWS = 0.45
--- Studs per second of the ring of a stomp, and how far it gets.
local RING_SPEED, RING_REACH = 36, 105
--- Studs over the ground from which it falls, and at which a jump out of the map ends.
local SKY = 520
--- Seconds after its last blow in which everything is slow, and how slow.
local SLOW, SLOWS = 1.7, 0.4

local function smooth(share: number): number
	local x = math.clamp(share, 0, 1)
	return x * x * (3 - 2 * x)
end
Timeline.Smooth = smooth

--- The turn from one angle to another that is shorter.
function Timeline.Between(from: number, to: number): number
	return (to - from + math.pi) % (2 * math.pi) - math.pi
end

--- The angle around Y from one place to another.
function Timeline.Toward(from: Vector3, to: Vector3): number
	return math.atan2(from.X - to.X, from.Z - to.Z)
end

--- Which way an angle around Y looks.
function Timeline.Look(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

local function flat(way: Vector3): number
	return Vector3.new(way.X, 0, way.Z).Magnitude
end

--- Studs of a way, seen from above.
function Timeline.Way(spots: { Vector3 }): number
	local length = 0
	for index = 2, #spots do
		length += flat(spots[index] - spots[index - 1])
	end
	return length
end

--- Where it is so many studs down a way.
local function along(spots: { Vector3 }, studs: number): Vector3
	for index = 2, #spots do
		local from, to = spots[index - 1], spots[index]
		local length = flat(to - from)
		if studs <= length or index == #spots then
			return from:Lerp(to, if length > 0 then math.clamp(studs / length, 0, 1) else 1)
		end
		studs -= length
	end
	return spots[1]
end

--- Seconds of the run of a charge or walk.
local function runs(act: Act): number
	return if act.Spots and act.Speed then Timeline.Way(act.Spots) / act.Speed else 0
end

--- Seconds that an act takes.
function Timeline.Length(act: Act): number
	local kind = act.Kind
	if kind == "idle" then
		return act.Seconds or 1
	elseif kind == "walk" then
		return runs(act)
	elseif kind == "charge" then
		return HITS.charge / act.Pace + runs(act) + HALT
	elseif kind == "beam" then
		return HITS.beam / act.Pace + Timeline.BEAM + 0.4
	end
	return ENDS[kind] / act.Pace
end

--- The pace that an act may have so that everybody can still walk away from it, whatever the difficulty is. Walk is how many studs per
--- second people go.
function Timeline.FairPace(kind: string, pace: number, size: number, walk: number): number
	if kind == "stagger" then
		-- What it does when it is hurt is no blow.
		return pace
	end
	local needs = if ESCAPES[kind]
		then ESCAPES[kind] * size / walk + (if pace <= USUAL_PACE then CALM else HASTY)
		else 0
	return math.min(pace, (HITS[kind] or math.huge) / math.max(needs, LEAST))
end

--- Seconds after the start of an act at which it hits, or its run or beam begins.
function Timeline.HitAt(act: Act): number
	return (HITS[act.Kind] or 0) / act.Pace
end

--- Whether what an act does to the ground still comes when something else begins so many seconds after its start. Rocks that have
--- left its hands come down and a ring runs on, but a blow that hasn't landed never does, nor does an arm that stops on its way.
function Timeline.GoesOn(act: Act, t: number): boolean
	return t >= Timeline.Length(act) or act.Kind ~= "sweep" and t >= Timeline.HitAt(act)
end

--- When a rock lands, by which one it is.
function Timeline.RockLands(act: Act, index: number): number
	return HITS.throw / act.Pace + ROCK_FLIES + (index - 1) * ROCKS_APART
end

--- How many seconds a rock flies.
function Timeline.RockFlies(index: number): number
	return ROCK_FLIES + (index - 1) * ROCKS_APART
end

--- Where a rock is that was thrown from one place to another, by its share of the way.
function Timeline.Rock(from: Vector3, to: Vector3, share: number): Vector3
	return from:Lerp(to, share)
		+ Vector3.new(0, 4 * share * (1 - share) * (14 + (to - from).Magnitude * 0.16), 0)
end

--- The seconds of its last act, which goes slowly at first.
local function fallTime(t: number): number
	return if t < SLOW then t * SLOWS else SLOW * SLOWS + (t - SLOW)
end

--- Where the ground between its feet is and which way it stands, so many seconds after an act began. It can be in the air or in
--- the ground.
function Timeline.Frame(act: Act, t: number, size: number): CFrame
	local kind = act.Kind
	local place, spots = act.Place, act.Spots
	t = math.max(t, 0)
	if act.Off and t < Timeline.COMES_DOWN then
		-- It goes on to the side, and falls faster and faster.
		local share = t / Timeline.COMES_DOWN
		place += act.Off * Vector3.new(1 - share, 1 - share * share, 1 - share)
	end
	local yaw = act.From + Timeline.Between(act.From, act.Yaw) * smooth(t * act.Pace / TURN)
	if kind == "drop" then
		local share = math.min(t / Timeline.LANDS, 1)
		place += Vector3.new(0, SKY * (1 - share * (0.35 + 0.65 * share)), 0)
	elseif kind == "climb" then
		local share = smooth((t - Timeline.BREAKS_OUT) / 3)
		place -= Vector3.new(0, Timeline.USUAL * size * 1.05 * (1 - share), 0)
	elseif kind == "walk" and spots and act.Speed then
		place = along(spots, act.Speed * t)
	elseif kind == "charge" and spots and act.Speed then
		place = along(spots, act.Speed * math.max(t - HITS.charge / act.Pace, 0))
	elseif kind == "leap" and spots then
		local share = math.clamp((t * act.Pace - OFF) / (HITS.leap - OFF), 0, 1)
		local up = 26 * size + flat(spots[1] - place) * 0.18
		place = place:Lerp(spots[1], share) + Vector3.new(0, 4 * share * (1 - share) * up, 0)
	elseif kind == "leave" then
		local share = math.clamp((t - Timeline.LEAVES) / (ENDS.leave - Timeline.LEAVES), 0, 1)
		place += Vector3.new(0, SKY * share, 0)
	elseif kind == "fall" then
		-- Over its knees and onto its face.
		local over = smooth((fallTime(t) - 3.5) / 0.95) ^ 2
		return CFrame.new(place + Vector3.new(0, 2 * size * over, 0))
			* CFrame.Angles(0, yaw, 0)
			* CFrame.Angles(-math.rad(86) * over, 0, 0)
	end
	return CFrame.new(place) * CFrame.Angles(0, yaw, 0)
end

--- How many steps it has made in a walk or charge.
function Timeline.Steps(act: Act, t: number): number
	local since = if act.Kind == "charge" then t - HITS.charge / act.Pace else t
	return math.clamp(since, 0, runs(act)) * (act.Speed or 0) / (act.Step or 1)
end

--- Turns its chest and head to a place that it looks at.
local function lookTo(pose: BossBody.Pose, act: Act, spot: Vector3, size: number, much: number)
	local yaw = Timeline.Between(act.Yaw, Timeline.Toward(act.Place, spot))
	yaw = math.deg(math.clamp(yaw, -Timeline.BEAM_TURNS, Timeline.BEAM_TURNS)) * much
	pose.Twist += yaw * 0.45
	pose.Look += yaw * 0.5
	local down = math.deg(math.atan2(Timeline.USUAL * size * 0.9, math.max(flat(spot - act.Place), 1)))
	pose.Nod += (down - 26) * much
end

--- How it holds itself so many seconds after an act began. Clock is any time that goes on, leg the length of its legs in studs,
--- and spot what it looks at with its beam.
function Timeline.Pose(
	act: Act,
	t: number,
	clock: number,
	leg: number,
	size: number,
	spot: Vector3?,
	into: BossBody.Pose
)
	local kind, isMirrored = act.Kind, act.Side == -1
	local paced = math.max(t, 0) * act.Pace
	if kind == "walk" then
		BossPoses.Walk(Timeline.Steps(act, t), (act.Step or 1) / leg, 0, into)
	elseif kind == "charge" and paced > HITS.charge then
		local over = t - HITS.charge / act.Pace - runs(act)
		if over < 0 then
			BossPoses.Walk(Timeline.Steps(act, t), (act.Step or 1) / leg, 1, into)
		else
			BossPoses.At("halt", over, clock, isMirrored, into)
		end
	elseif kind == "fall" then
		BossPoses.At("fall", fallTime(math.max(t, 0)), clock, isMirrored, into)
	else
		BossPoses.At(kind, paced, clock, isMirrored, into)
	end
	if kind == "beam" and spot then
		lookTo(into, act, spot, size, smooth((paced - 1.3) / 0.4))
	end
end

--- Everything that an act does to the ground, with the moments in seconds after its start.
function Timeline.Marks(act: Act, size: number): { Mark }
	local kind, hits = act.Kind, Timeline.HitAt(act)
	local marks: { Mark } = {}
	local function add(shape: any, blow: string, place: Vector3, radius: number, more: { [string]: any }?)
		local mark: { [string]: any } = {
			Shape = shape,
			Shown = 0,
			Hits = hits,
			Until = hits,
			Place = place,
			Yaw = act.Yaw,
			Radius = radius,
			Half = 0,
			Side = act.Side or 1,
			Width = 0,
			Speed = 0,
			Blow = blow,
		}
		for field, value in more or {} do
			mark[field] = value
		end
		table.insert(marks, mark :: any)
	end
	local spots = act.Spots
	local look = Timeline.Look(act.Yaw)
	if kind == "drop" then
		add("disc", "land", act.Place, 17 * size, { Hits = Timeline.LANDS, Until = Timeline.LANDS })
	elseif kind == "climb" then
		add(
			"disc",
			"land",
			act.Place,
			15 * size,
			{ Hits = Timeline.BREAKS_OUT + 0.6, Until = Timeline.BREAKS_OUT + 0.6 }
		)
	elseif kind == "leap" and spots then
		add("disc", "leap", spots[1], 17 * size)
	elseif kind == "stomp" then
		-- Where that foot comes down.
		local right = look:Cross(Vector3.yAxis)
		local foot = act.Place + (look * 5.4 + right * 3 * (act.Side or 1)) * size
		add("disc", "stomp", foot, 10 * size)
		local reach = RING_REACH * math.max(size, 0.7)
		add("wave", "ring", foot, reach, {
			Until = hits + (reach - 6 * size) / RING_SPEED,
			Width = 1.6,
			Speed = RING_SPEED,
		})
	elseif kind == "sweep" then
		add("sector", "sweep", act.Place, 29 * size, { Until = hits + MOWS / act.Pace, Half = math.rad(100) })
	elseif kind == "slam" then
		local reach = { 17, 35, 53 }
		for index = 1, if act.IsLong then 3 else 1 do
			local later = hits + (index - 1) * 0.36
			add(
				"disc",
				"slam",
				act.Place + look * reach[index] * size,
				(14 - index) * size,
				{ Hits = later, Until = later }
			)
		end
	elseif kind == "throw" and spots then
		for index, spot in spots do
			local lands = Timeline.RockLands(act, index)
			add("disc", "rock", spot, 9 * size, {
				Shown = math.min(1 / act.Pace, lands - ROCK_FLIES),
				Hits = lands,
				Until = lands,
			})
		end
	elseif kind == "charge" and spots and act.Speed then
		add("lane", "charge", act.Place, Timeline.Way(spots), {
			Until = hits + runs(act),
			Width = 8.5 * size,
			Speed = act.Speed,
		})
	end
	return marks
end

--- How far the ring of a mark is from its middle, so many seconds after the act began.
function Timeline.Ring(mark: Mark, t: number): number
	local first = mark.Radius - (mark.Until - mark.Hits) * mark.Speed
	return first + (t - mark.Hits) * mark.Speed
end

--[[
	Whether a mark hits somebody at a place between two moments, by where they are seen from above. For a ring it is up to the
	caller whether they are in the air. Moments are seconds after the act began, and the second one counts.
]]
function Timeline.IsHit(mark: Mark, place: Vector3, from: number, to: number): boolean
	if
		to < mark.Hits
		or from >= mark.Until and mark.Until > mark.Hits
		or from >= mark.Hits and mark.Until == mark.Hits
	then
		return false
	end
	local offset = Vector3.new(place.X - mark.Place.X, 0, place.Z - mark.Place.Z)
	local away = offset.Magnitude
	if mark.Shape == "disc" then
		return away <= mark.Radius
	elseif mark.Shape == "wave" then
		local before, after =
			Timeline.Ring(mark, math.max(from, mark.Hits)), Timeline.Ring(mark, math.min(to, mark.Until))
		return away >= before - mark.Width and away <= after + mark.Width
	elseif mark.Shape == "sector" then
		if away > mark.Radius then
			return false
		end
		-- From one side of it to the other, as the arm goes. The right one comes from the right.
		local angle = -Timeline.Between(mark.Yaw, math.atan2(-offset.X, -offset.Z)) * mark.Side
		local function edge(t: number): number
			local share = math.clamp((t - mark.Hits) / (mark.Until - mark.Hits), 0, 1)
			return mark.Half * (1 - 2 * share)
		end
		return away < 4
			or angle <= edge(from) + 0.12 and angle >= edge(to) - 0.12 and math.abs(angle) <= mark.Half
	end
	local look = Timeline.Look(mark.Yaw)
	local ahead = offset:Dot(look)
	local aside = math.abs(offset:Dot(Vector3.new(-look.Z, 0, look.X)))
	local before = (math.max(from, mark.Hits) - mark.Hits) * mark.Speed
	local after = (math.min(to, mark.Until) - mark.Hits) * mark.Speed
	-- Its body is as deep as it is wide.
	return aside <= mark.Width and ahead >= before - mark.Width * 0.6 and ahead <= after + mark.Width * 0.6
end

--- Where a weak spot is, from the ground between its feet.
function Timeline.Weak(index: number, skeleton: BossBody.Skeleton, places: { [string]: CFrame }): Vector3
	local list = if skeleton.Old then Timeline.OLD_WEAK else Timeline.WEAK
	local weak = list[index]
	if not weak or not skeleton.Sizes[weak.Part] then
		-- An avatar can lack an arm or a leg.
		weak = list[1]
	end
	local size = skeleton.Sizes[weak.Part]
	return (places[weak.Part] * CFrame.new(weak.At * size)).Position
end

--- Where its eyes are between, from the ground between its feet.
function Timeline.Eyes(skeleton: BossBody.Skeleton, places: { [string]: CFrame }): Vector3
	local size = skeleton.Sizes.Head
	return (places.Head * CFrame.new(0, size.Y * 0.1, -size.Z * 0.5)).Position
end

return Timeline
