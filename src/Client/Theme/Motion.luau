--!strict
--[[
	Springs. Everything in the interface that moves or fades is one.

		-- A state that chases another one. Bind it like any state.
		local color = Motion.follow(scope, wanted, Motion.Hover)

		-- One that is sent somewhere by hand.
		local lift = Motion.spring(scope, 0, Motion.Open)
		New(scope, "Frame", { Position = State.computed(scope, { lift.Value }, toPosition) })
		lift:To(1)

	A spring can be sent somewhere else at any moment and carries on from where it is, at its
	current speed. Values can be numbers, Vector2, UDim, UDim2 or Color3.

	All springs share one RunService connection, which only exists while something moves. What
	they changed in a frame reaches observers together, so a position made from two springs is
	written once.

	With reduced motion, springs arrive at once and only fades are left: colours, and springs made
	with Motion.fade. It is on when the player asked Roblox or Keystone for it.
]]

local RunService = game:GetService("RunService")

local Core = script.Parent.Parent.Core
local Device = require(Core.Device)
local Scope = require(Core.Scope)
local State = require(Core.State)

export type Preset = {
	--- Higher is faster. Most of the way takes about 4.7 divided by this, in seconds.
	Speed: number,
	--- 0 glides into place. 0.3 goes a little too far and settles, 0.6 wobbles.
	Bounce: number,
	--- Seconds to wait first, for things that follow one another.
	Delay: number?,
}

export type Spring<T> = {
	Value: State.State<T>,
	--- Heads for a new target. The function is called on arrival, unless it is sent elsewhere first.
	To: (self: any, target: T, preset: Preset?, onArrive: (() -> ())?) -> (),
	--- Is there at once, without moving.
	Jump: (self: any, value: T) -> (),
	--- Adds speed, in units per second. A spring at rest swings out and comes back.
	Push: (self: any, velocity: T) -> (),
	--- Where it is heading.
	Target: (self: any) -> T,
}

type Internal = {
	Value: State.State<any>,
	Kind: string,
	--- Position, speed and target of each number in the value.
	At: { number },
	Speeds: { number },
	Goal: { number },
	--- How close to the target counts as there, for each number.
	Close: { number },
	Preset: Preset,
	Wait: number,
	Fades: boolean,
	OnArrive: (() -> ())?,
	Moving: boolean,
	--- Whether it is in the active list. It can stop before it is taken out.
	Listed: boolean,
}

local Motion = {}

-- Landing and leaving.
Motion.Open = { Speed = 24, Bounce = 0.26 } :: Preset
Motion.Close = { Speed = 34, Bounce = 0 } :: Preset
--- For small things that appear, such as chips.
Motion.Pop = { Speed = 30, Bounce = 0.4 } :: Preset
--- For what should feel heavy, such as a question about a dangerous command.
Motion.Heavy = { Speed = 17, Bounce = 0.3 } :: Preset
--- For following a selection.
Motion.Glide = { Speed = 32, Bounce = 0.14 } :: Preset
--- For sizes, scrolling and making room.
Motion.Size = { Speed = 28, Bounce = 0 } :: Preset
--- For a button being pressed and let go.
Motion.Press = { Speed = 46, Bounce = 0.45 } :: Preset
--- For colours that answer the pointer.
Motion.Hover = { Speed = 42, Bounce = 0 } :: Preset
--- For opacity.
Motion.Fade = { Speed = 32, Bounce = 0 } :: Preset
--- For the opacity of what makes room for something else, so that they are hardly readable over each other.
Motion.Vanish = { Speed = 80, Bounce = 0 } :: Preset
--- For errors: Push a spring that rests at 0 by SHAKE_SPEED.
Motion.Shake = { Speed = 46, Bounce = 0.76 } :: Preset
Motion.SHAKE_SPEED = 620

--- Seconds between rows that come in one after another.
Motion.STAGGER = 0.016

--- The active theme's character: multiplies every speed and bounce.
Motion.Character = { Speed = 1, Bounce = 1 }

--- What the player chose in Keystone. Lasts for the session.
Motion.Animations = State.value("full" :: "full" | "reduced")

--- Longest step simulated at once, so a frame drop doesn't skip an animation.
local MAX_STEP = 1 / 20
--- Fades take at most this long with reduced motion.
local REDUCED = { Speed = 60, Bounce = 0 } :: Preset

--- Lives as long as the client.
local always = Scope.new()

--- Whether to leave out movement.
Motion.Reduced = State.computed(always, { Device.ReducedMotion, Motion.Animations }, function(asked, chosen)
	return asked or chosen == "reduced"
end)

local function unpackValue(value: any): (string, { number })
	local kind = typeof(value)
	if kind == "number" then
		return kind, { value }
	elseif kind == "Vector2" then
		return kind, { value.X, value.Y }
	elseif kind == "UDim" then
		return kind, { value.Scale, value.Offset }
	elseif kind == "UDim2" then
		return kind, { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
	elseif kind == "Color3" then
		return kind, { value.R, value.G, value.B }
	end
	error(`Motion can't animate a {kind}`)
end

local function packValue(kind: string, n: { number }): any
	if kind == "number" then
		return n[1]
	elseif kind == "Vector2" then
		return Vector2.new(n[1], n[2])
	elseif kind == "UDim" then
		return UDim.new(n[1], n[2])
	elseif kind == "UDim2" then
		return UDim2.new(n[1], n[2], n[3], n[4])
	end
	return Color3.new(math.clamp(n[1], 0, 1), math.clamp(n[2], 0, 1), math.clamp(n[3], 0, 1))
end

local active: { Internal } = {}
local connection: RBXScriptConnection? = nil

--- Moves one number on by some seconds. This is the exact solution, so any frame rate gives the
--- same movement. Damping 1 doesn't overshoot, less does.
local function solve(
	offset: number,
	speed: number,
	rate: number,
	damping: number,
	elapsed: number
): (number, number)
	local decay = math.exp(-damping * rate * elapsed)
	if damping >= 1 then
		local change = speed + rate * offset
		return (offset + change * elapsed) * decay, (speed - rate * change * elapsed) * decay
	end
	local frequency = rate * math.sqrt(1 - damping * damping)
	local sine, cosine = math.sin(frequency * elapsed), math.cos(frequency * elapsed)
	local swing = (speed + damping * rate * offset) / frequency
	local position = (offset * cosine + swing * sine) * decay
	local velocity = (swing * frequency * cosine - offset * frequency * sine) * decay
		- damping * rate * position
	return position, velocity
end

--- Moves a spring on. Returns whether it arrived.
local function advance(spring: Internal, elapsed: number): boolean
	if spring.Wait > 0 then
		spring.Wait -= elapsed
		return false
	end
	local preset = if spring.Fades and Motion.Reduced:get() then REDUCED else spring.Preset
	local rate = preset.Speed * Motion.Character.Speed
	local damping = 1 - math.clamp(preset.Bounce * Motion.Character.Bounce, 0, 0.9)
	local arrived = true
	for index, goal in spring.Goal do
		local offset, speed = solve(spring.At[index] - goal, spring.Speeds[index], rate, damping, elapsed)
		spring.At[index], spring.Speeds[index] = goal + offset, speed
		local close = spring.Close[index]
		if math.abs(offset) > close or math.abs(speed) > close * rate then
			arrived = false
		end
	end
	if arrived then
		spring.At = table.clone(spring.Goal)
		spring.Speeds = table.create(#spring.Goal, 0)
		spring.Moving = false
	end
	spring.Value:set(packValue(spring.Kind, spring.At))
	return arrived
end

local function update(elapsed: number)
	elapsed = math.min(elapsed, MAX_STEP)
	local arrived: { () -> () } = {}
	State.batch(function()
		-- Backwards, because springs leave the list here and observers can add more.
		for index = #active, 1, -1 do
			local spring = active[index]
			if spring.Moving and advance(spring, elapsed) and spring.OnArrive then
				table.insert(arrived, spring.OnArrive)
				spring.OnArrive = nil
			end
			if not spring.Moving then
				spring.Listed = false
				table.remove(active, index)
			end
		end
	end)
	for _, callback in arrived do
		task.spawn(callback)
	end
	if #active == 0 and connection then
		connection:Disconnect()
		connection = nil
	end
end

local function start(spring: Internal)
	spring.Moving = true
	if not spring.Listed then
		spring.Listed = true
		table.insert(active, spring)
	end
	if not connection then
		connection = RunService.PreRender:Connect(update)
	end
end

local methods = {}
local metatable = { __index = methods }

function methods.To(self: Internal, target: any, preset: Preset?, onArrive: (() -> ())?)
	self.Preset = preset or self.Preset
	self.OnArrive = onArrive
	local _, goals = unpackValue(target)
	self.Goal = goals

	local still = true
	for index, goal in self.Goal do
		local distance = math.abs(self.At[index] - goal)
		-- A five hundredth of the way can't be seen, whatever the unit is.
		self.Close[index] = math.max(distance / 500, 0.001)
		still = still and distance == 0 and self.Speeds[index] == 0
	end
	if still or (Motion.Reduced:get() and not self.Fades) then
		self.OnArrive = nil
		methods.Jump(self, target)
		if onArrive then
			onArrive()
		end
		return
	end
	self.Wait = if Motion.Reduced:get() then 0 else self.Preset.Delay or 0
	start(self)
end

function methods.Jump(self: Internal, value: any)
	local _, numbers = unpackValue(value)
	self.At, self.Goal = numbers, table.clone(numbers)
	self.Speeds = table.create(#numbers, 0)
	self.Wait = 0
	self.Moving = false
	self.OnArrive = nil
	self.Value:set(value)
end

function methods.Push(self: Internal, velocity: any)
	if Motion.Reduced:get() then
		return
	end
	local _, speeds = unpackValue(velocity)
	for index, speed in speeds do
		self.Speeds[index] += speed
		self.Close[index] = math.max(math.abs(speed) / self.Preset.Speed / 500, 0.001)
	end
	start(self)
end

function methods.Target(self: Internal): any
	return packValue(self.Kind, self.Goal)
end

--- Stops where it is. The scope it was made in does this.
function methods.Destroy(self: Internal)
	self.Moving = false
	self.OnArrive = nil
end

local function create(scope: Scope.Scope, initial: any, preset: Preset?, fades: boolean): any
	local kind, numbers = unpackValue(initial)
	local spring: Internal = {
		Value = State.value(initial),
		Kind = kind,
		At = numbers,
		Speeds = table.create(#numbers, 0),
		Goal = table.clone(numbers),
		Close = table.create(#numbers, 0.001),
		Preset = preset or Motion.Size,
		Wait = 0,
		Fades = fades or kind == "Color3",
		OnArrive = nil,
		Moving = false,
		Listed = false,
	}
	return scope:Add(setmetatable(spring :: any, metatable))
end

--- Makes a spring that rests at a value.
function Motion.spring<T>(scope: Scope.Scope, initial: T, preset: Preset?): Spring<T>
	return create(scope, initial, preset, false)
end

--- Makes a spring for opacity, which keeps working with reduced motion.
function Motion.fade(scope: Scope.Scope, initial: number, preset: Preset?): Spring<number>
	return create(scope, initial, preset or Motion.Fade, true)
end

--- An animated version of a state: it starts at its value and springs after it.
function Motion.follow<T>(scope: Scope.Scope, goal: State.State<T>, preset: Preset?): State.State<T>
	local spring = Motion.spring(scope, goal:get(), preset)
	scope:Add(goal:onChange(function(value)
		spring:To(value)
	end))
	return spring.Value
end

--- The same preset, starting later.
function Motion.after(seconds: number, preset: Preset): Preset
	return { Speed = preset.Speed, Bounce = preset.Bounce, Delay = seconds }
end

--- How many springs are moving. 0 means that nothing runs per frame.
function Motion.activeCount(): number
	return if connection then #active else 0
end

return Motion
