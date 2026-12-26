--!strict
--[[
	What the giant of ;boss does next. It never does the same thing twice in a row, keeps some time between those that are the hardest
	to get away from, and only does what makes sense from where it stands: it mows down who is close, throws rocks at who is far, and
	walks, runs or leaps to them. Where it can't walk it leaps, and where it can't land it stays and throws. So no house and no tower
	stops it, and it never stands in one.

	It gets everything as numbers and returns an act, see Shared/BossTimeline. It doesn't know who anybody is.
]]

local Field = require(script.Parent.Field)
local Server = script.Parent.Parent.Parent
local Timeline = require(Server.Parent.Shared.BossTimeline)

type Act = Timeline.Act

--- Somebody whom it can go for: the middle of their body and the ground below it.
export type Target = { Place: Vector3, Feet: Vector3 }

export type View = {
	--- Where it stands, which way it looks, how large it is and how long its legs are.
	Place: Vector3,
	Yaw: number,
	Size: number,
	Leg: number,
	--- Where the fight began, and how far from there it goes.
	Home: Vector3,
	Reach: number,
	Targets: { Target },
	Difficulty: number,
	Phase: number,
	--- Studs per second that people usually go here, and whether most of them can jump over a ring.
	Walk: number,
	CanJump: boolean,
	--- How many small bots it can call now, or 0.
	Calls: number,
	Now: number,
}

export type Mind = {
	--- What it does next, without an Id or a time.
	Next: (self: Mind, view: View) -> Act,
	--- Something that isn't its own idea, such as a roar.
	Make: (self: Mind, view: View, kind: Timeline.Kind) -> Act,
}

--- By difficulty: how fast everything is, and seconds between two attacks.
local PACES, RESTS = { 0.72, 0.86, 1, 1.12, 1.24 }, { 2, 1.5, 1.1, 0.8, 0.55 }
--- How much faster it gets in the last phase.
local RAGES = 1.14
--- Seconds until it does something again, for what everybody would be tired of.
local WAITS: { [string]: number } = { beam = 16, call = 34, charge = 9, stomp = 6, leap = 5, throw = 5 }
--- Studs per second of a walk and a run, for the usual size and pace, and studs of a step in lengths of a leg.
local WALKS, RUNS, STEP, RUN_STEP = 12, 50, 0.85, 1.5
--- Seconds of one walk at most, and studs in front of somebody at which it stops.
local LONGEST, STOPS = 2.6, 13
--- Studs, for the usual size: how far its arms, its fists and a stomp reach, and how far it runs at least and at most.
local ARM, FIST, RING, RUN_LEAST, RUN_MOST = 27, 25, 80, 30, 95
--- By phase, the most rocks in one throw.
local ROCKS = { 2, 4, 6 }

local LEVEL = Vector3.new(1, 0, 1)

local Mind = {}

local function away(from: Vector3, to: Vector3): number
	return ((to - from) * LEVEL).Magnitude
end

function Mind.New(seed: number): Mind
	local random = Random.new(seed)
	local last: string? = nil
	local doneAt: { [string]: number } = {}
	local rests = false

	local function newAct(view: View, kind: Timeline.Kind, yaw: number, more: { [string]: any }?): Act
		local pace = Timeline.FairPace(
			kind,
			PACES[view.Difficulty] * (if view.Phase >= Timeline.PHASES then RAGES else 1),
			view.Size,
			view.Walk
		)
		local act: { [string]: any } = {
			Id = 0,
			Kind = kind,
			At = 0,
			Place = view.Place,
			From = view.Yaw,
			Yaw = yaw,
			Pace = pace,
		}
		for field, value in more or {} do
			act[field] = value
		end
		return act :: any
	end

	--- The rocks of a throw: on people, one each, and more next to them.
	local function rocksFor(view: View): { Vector3 }
		local spots: { Vector3 } = {}
		local count = math.min(ROCKS[view.Phase] + (if view.Difficulty >= 4 then 1 else 0), #view.Targets + 3)
		for index = 1, count do
			local target = view.Targets[(index - 1) % #view.Targets + 1]
			local spot = target.Feet
			if index > #view.Targets then
				local angle = random:NextNumber(0, 2 * math.pi)
				local ground = Field.Ground(
					spot + Vector3.new(math.cos(angle), 0, math.sin(angle)) * random:NextNumber(11, 20),
					view.Size
				)
				spot = ground or spot
			end
			table.insert(spots, spot)
		end
		return spots
	end

	--- Its ideas, from what it sees of one of them.
	local function think(view: View, target: Target): Act
		local size = view.Size
		local far = away(view.Place, target.Feet)
		local yaw = if far > 1 then Timeline.Toward(view.Place, target.Feet) else view.Yaw
		local ideas: { { Weight: number, Make: () -> Act? } } = {}
		local function add(kind: string, weight: number, make: () -> Act?)
			if kind ~= last and view.Now - (doneAt[kind] or -math.huge) >= (WAITS[kind] or 0) then
				table.insert(ideas, { Weight = weight, Make = make })
			end
		end
		local function side(): number
			return if random:NextNumber() < 0.5 then -1 else 1
		end
		if far <= ARM * size then
			add("sweep", 3, function()
				return newAct(view, "sweep", yaw, { Side = side() })
			end)
		end
		if far <= FIST * size or view.Phase >= 2 and far <= 58 * size then
			add("slam", 3, function()
				return newAct(view, "slam", yaw, { IsLong = view.Phase >= 2 })
			end)
		end
		if far <= RING * size and view.CanJump then
			add("stomp", if far < 40 * size then 3 else 1.5, function()
				return newAct(view, "stomp", yaw, { Side = side() })
			end)
		end
		add("throw", if far > 40 * size then 3.5 else 1.4, function()
			return newAct(view, "throw", yaw, { Spots = rocksFor(view) })
		end)
		if far > 18 * size then
			add("beam", 2.2, function()
				return newAct(view, "beam", yaw)
			end)
		end
		if far > RUN_LEAST * size then
			add("charge", 2.6, function()
				local look = Timeline.Look(yaw)
				-- Past them, but not out of the field.
				local goal = view.Place + look * math.min(far + 22 * size, RUN_MOST)
				local spots = Field.Walk(view.Place, goal, size)
				while #spots > 1 and away(view.Home, spots[#spots]) > view.Reach do
					table.remove(spots)
				end
				if Timeline.Way(spots) < RUN_LEAST * 0.7 * size then
					return nil
				end
				local quick = 0.9 + 0.1 * view.Difficulty / 3
				return newAct(view, "charge", yaw, {
					Spots = spots,
					Speed = RUNS * quick * math.sqrt(size),
					Step = RUN_STEP * view.Leg,
				})
			end)
			add("leap", 2.4, function()
				local spot = Field.Near(target.Feet, size, view.Home, view.Reach)
				if not spot or away(view.Place, spot) < 12 * size then
					return nil
				end
				return newAct(view, "leap", Timeline.Toward(view.Place, spot), { Spots = { spot } })
			end)
		end
		if view.Calls > 0 and (view.Phase >= 2 or view.Difficulty >= 3) then
			add("call", 2.4, function()
				return newAct(view, "call", yaw)
			end)
		end
		while #ideas > 0 do
			local all = 0
			for _, idea in ideas do
				all += idea.Weight
			end
			local pick = random:NextNumber(0, all)
			local chosen = #ideas
			for index, idea in ideas do
				pick -= idea.Weight
				if pick <= 0 then
					chosen = index
					break
				end
			end
			local act = ideas[chosen].Make()
			if act then
				return act
			end
			table.remove(ideas, chosen)
		end
		return newAct(view, "throw", yaw, { Spots = rocksFor(view) })
	end

	--- A few steps towards somebody, or nil when they are close or it can't walk there.
	local function approach(view: View, target: Target, seconds: number): Act?
		local far = away(view.Place, target.Feet)
		local speed = WALKS * math.sqrt(view.Size) * (0.8 + 0.2 * PACES[view.Difficulty])
		local goes = math.min(far - STOPS * view.Size, speed * seconds)
		if goes < 5 then
			return nil
		end
		local yaw = Timeline.Toward(view.Place, target.Feet)
		local spots = Field.Walk(view.Place, view.Place + Timeline.Look(yaw) * goes, view.Size)
		while #spots > 1 and away(view.Home, spots[#spots]) > view.Reach do
			table.remove(spots)
		end
		if Timeline.Way(spots) < 5 then
			return nil
		end
		return newAct(view, "walk", yaw, { Spots = spots, Speed = speed, Step = STEP * view.Leg })
	end

	return {
		Next = function(_: Mind, view: View): Act
			if #view.Targets == 0 then
				return newAct(view, "idle", view.Yaw, { Seconds = 1 })
			end
			-- Mostly whoever is nearest, or nobody would dare to go close.
			local target = view.Targets[random:NextInteger(1, #view.Targets)]
			for _ = 1, 2 do
				local other = view.Targets[random:NextInteger(1, #view.Targets)]
				if away(view.Place, other.Feet) < away(view.Place, target.Feet) then
					target = other
				end
			end
			if rests then
				-- A moment for everybody after each attack, on its way to somebody or not.
				rests = false
				local seconds = RESTS[view.Difficulty] * if view.Phase >= Timeline.PHASES then 0.7 else 1
				return approach(view, target, math.min(seconds * 1.6 + 0.4, LONGEST))
					or newAct(view, "idle", Timeline.Toward(view.Place, target.Feet), { Seconds = seconds })
			end
			local act = think(view, target)
			rests = true
			last = act.Kind
			doneAt[act.Kind] = view.Now
			return act
		end,
		Make = function(_: Mind, view: View, kind: Timeline.Kind): Act
			rests = true
			return newAct(view, kind, view.Yaw)
		end,
	}
end

return Mind
