--!strict
--[[
	Adds up everything that shakes the camera to one movement. Only numbers, no camera: see View for that.

	However much shakes at once, the view never turns further than MOST_TURN, never faster than FASTEST, and a strong shake
	doesn't stay strong: whoever is shaken for longer gets less and less of it, until there was a break.
]]

local Kinds = require(script.Parent.Kinds)

--- Turn is in degrees: up, left, and tilted to the left. Shift is in studs. Both as the camera sees it.
export type Motion = { Turn: Vector3, Shift: Vector3 }

export type Blow = {
	Feel: Kinds.Feel,
	Strength: number,
	--- Which way it pushes, as the camera sees it, up to a length of 1.
	Push: Vector3,
	Age: number,
	Seed: number,
	--- Whether what it belongs to still goes on. Without it, it fades quickly.
	IsAlive: (() -> boolean)?,
	--- What is left of one whose show has ended.
	Left: number,
}

export type Hum = {
	Rumble: Kinds.Rumble,
	--- How strong it should be, and is. It only follows, so that it never starts or ends abruptly.
	Goal: number,
	Strength: number,
	Age: number,
	--- Seconds since the goal was set.
	Untold: number,
	Seed: number,
}

--- The furthest that the view turns, tilts and moves, in degrees and studs, and the most degrees per second.
local MOST_TURN, MOST_TILT, MOST_SHIFT = 2, 0.8, 0.4
local FASTEST = 45
--- Strength from which on a shake is a strong one, seconds that it can stay so, seconds of a break until it can again, and
--- the part that is left of it otherwise.
local STRONG, ENDURED, RESTED, TIRED = 0.35, 1.5, 6, 0.35
--- Seconds that a rumble takes to follow, up and down, and that something takes to fade when its show has ended.
local RISES, FALLS, FADES = 0.25, 0.35, 0.2
--- A rumble whose goal nobody has set for this many seconds is over, so none can be left behind.
local FORGOTTEN = 0.5
--- Weaker than that nobody sees it.
local LEAST = 0.004
--- At most so many blows at once. The weakest one makes room.
local BLOWS = 12
--- Seconds that the trembling of a blow takes to begin.
local BEGINS = 0.05
local TAU = 2 * math.pi

local STILL: Motion = { Turn = Vector3.zero, Shift = Vector3.zero }

local Mix = {
	MOST_TURN = MOST_TURN,
	MOST_TILT = MOST_TILT,
	MOST_SHIFT = MOST_SHIFT,
	FASTEST = FASTEST,
	STILL = STILL,
}
Mix.__index = Mix

export type Mix = typeof(setmetatable(
	{} :: {
		Blows: { Blow },
		Hums: { [Hum]: true },
		Last: Motion,
		Tired: number,
		Count: number,
	},
	Mix
))

function Mix.new(): Mix
	return setmetatable({ Blows = {}, Hums = {}, Last = STILL, Tired = 0, Count = 0 }, Mix)
end

local function smooth(from: number, to: number, value: number): number
	local share = math.clamp((value - from) / (to - from), 0, 1)
	return share * share * (3 - 2 * share)
end

--- About -1 to 1, without jumps. Seeds with a fraction, because the noise is 0 at whole numbers.
local function wander(seed: number, at: number): number
	return math.clamp(1.7 * math.noise(seed + 0.37, at, 0.61), -1, 1)
end

--- Makes something weaker the closer it gets to the most there may be, which it never reaches.
local function limit(value: Vector3, most: number): Vector3
	local size = value.Magnitude
	return if size < 1e-6 then value else value * (most * math.tanh(size / most) / size)
end

--- What is left of a blow's strength at its age.
local function envelope(blow: Blow): number
	return blow.Strength * blow.Left * (1 - math.clamp(blow.Age / blow.Feel.Length, 0, 1)) ^ 2
end

--- How much of a blow arrives that far away. Falls quickly at first and ends without an edge.
function Mix.falloff(away: number, full: number, reach: number): number
	return (1 - math.clamp((away - full) / math.max(reach - full, 1e-3), 0, 1)) ^ 2
end

--- Adds a blow, which may have begun some time ago. Push is which way it goes, as the camera sees it.
function Mix.Hit(
	self: Mix,
	feel: Kinds.Feel,
	strength: number,
	push: Vector3,
	age: number,
	isAlive: (() -> boolean)?
)
	if strength < LEAST or age >= feel.Length then
		return
	end
	self.Count += 1
	local blow: Blow = {
		Feel = feel,
		Strength = strength,
		Push = if push.Magnitude > 1 then push.Unit else push,
		Age = math.max(age, 0),
		Seed = self.Count % 97 * 3.17,
		IsAlive = isAlive,
		Left = 1,
	}
	if #self.Blows >= BLOWS then
		local weakest = 1
		for index, other in self.Blows do
			if envelope(other) < envelope(self.Blows[weakest]) then
				weakest = index
			end
		end
		if envelope(self.Blows[weakest]) >= strength then
			return
		end
		table.remove(self.Blows, weakest)
	end
	table.insert(self.Blows, blow)
end

--- Adds something that goes on. Set its Goal to change how strong it is. It is gone once that is 0 and it has calmed down,
--- so it has to be added again then.
function Mix.Hum(self: Mix, rumble: Kinds.Rumble, goal: number): Hum
	self.Count += 1
	local hum: Hum =
		{ Rumble = rumble, Goal = goal, Strength = 0, Age = 0, Untold = 0, Seed = self.Count % 97 * 5.31 }
	self.Hums[hum] = true
	return hum
end

--- Whether anything is left that moves the view.
function Mix.IsStill(self: Mix): boolean
	return #self.Blows == 0
		and next(self.Hums) == nil
		and self.Last.Turn == Vector3.zero
		and self.Last.Shift == Vector3.zero
end

--- Forgets everything at once.
function Mix.Clear(self: Mix)
	table.clear(self.Blows)
	table.clear(self.Hums)
	self.Last = STILL
end

--- The movement after some more seconds.
function Mix.Step(self: Mix, dt: number): Motion
	local turn, shift, force = Vector3.zero, Vector3.zero, 0
	for index = #self.Blows, 1, -1 do
		local blow = self.Blows[index]
		local feel = blow.Feel
		blow.Age += dt
		if blow.IsAlive and not blow.IsAlive() then
			blow.Left -= dt / FADES
		end
		if blow.Age >= feel.Length or blow.Left <= 0 then
			table.remove(self.Blows, index)
			continue
		end
		local age, push, much = blow.Age, blow.Push, envelope(blow)
		-- Starts at rest, so there is no jump, and its first swing is the furthest.
		local swing = much * math.sin(TAU * feel.Swings * age) * math.exp(-feel.Calms * age)
		local tremble = much * feel.Rattle * smooth(0, BEGINS, age)
		-- Pushed back it looks up, pushed to the right it turns there and leans over.
		turn += Vector3.new(push.Z + 0.6 * push.Y, -0.8 * push.X, -0.35 * push.X) * feel.Turn * swing + Vector3.new(
			wander(blow.Seed, age * feel.Beats),
			0.7 * wander(blow.Seed + 11, age * feel.Beats),
			0.5 * wander(blow.Seed + 23, age * feel.Beats)
		) * tremble
		shift += push * feel.Shift * swing
		force += much
	end
	for hum in self.Hums do
		local rumble = hum.Rumble
		hum.Age += dt
		hum.Untold += dt
		if hum.Untold > FORGOTTEN then
			hum.Goal = 0
		end
		local step = dt / if hum.Goal > hum.Strength then RISES else FALLS
		hum.Strength += math.clamp(hum.Goal - hum.Strength, -step, step)
		if hum.Goal <= 0 and hum.Strength <= LEAST then
			self.Hums[hum] = nil
			continue
		end
		local age, seed = hum.Age, hum.Seed
		local gust = 1 + rumble.Gusts * wander(seed + 41, age * rumble.Changes)
		local much = hum.Strength * gust
		local slow, fast = age * rumble.Slow, age * rumble.Beats
		turn += Vector3.new(wander(seed, slow), 0.7 * wander(seed + 11, slow), 0.45 * wander(seed + 23, slow)) * rumble.Heave * much + Vector3.new(
			wander(seed + 5, fast),
			0.6 * wander(seed + 17, fast),
			0.4 * wander(seed + 29, fast)
		) * rumble.Rattle * much
		shift += Vector3.new(0.7 * wander(seed + 31, slow), wander(seed + 37, slow), 0) * rumble.Shift * much
		force += much
	end

	force = math.min(force, 1)
	self.Tired = math.clamp(self.Tired + if force > STRONG then dt * force / ENDURED else -dt / RESTED, 0, 2)
	local left = 1 - (1 - TIRED) * smooth(0.6, 2, self.Tired)
	turn = limit(turn, MOST_TURN) * left
	turn = Vector3.new(turn.X, turn.Y, math.clamp(turn.Z, -MOST_TILT, MOST_TILT))
	shift = limit(shift, MOST_SHIFT) * left

	-- Never faster than that, also when everything ends at once.
	local last = self.Last
	local change = turn - last.Turn
	if change.Magnitude > FASTEST * dt then
		turn = last.Turn + change.Unit * FASTEST * dt
	end
	local isOver = #self.Blows == 0 and next(self.Hums) == nil
	if isOver and turn.Magnitude < LEAST and shift.Magnitude < LEAST then
		self.Last = STILL
	else
		self.Last = { Turn = turn, Shift = shift }
	end
	return self.Last
end

return Mix
