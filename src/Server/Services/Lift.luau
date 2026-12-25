--!strict
--[[
	Pushes and carries characters upwards, for launch, rocket, bounce and moongravity.

	Every force that Keystone puts on someone's character for fun comes from here, and lasts as
	long as an effect: "Launch", "Bounce" or "MoonGravity". What each of them allows is known to
	Keystone's anti-cheat, and another one only needs to know those three. The forces are constraints.
	They replicate, so the player's own device, which simulates the character, follows them, and the
	player can still steer.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Readings = require(script.Parent.Readings)

type Parts = Characters.Parts

export type Launch = {
	--- Studs above where they are now, and studs per second on the way there.
	Height: number,
	Speed: number,
	--- Adds something to look at. What it returns is destroyed at the end.
	Dress: ((parts: Parts) -> Instance)?,
	--- Called at the top.
	OnTop: ((dress: Instance?) -> ())?,
	--- Called when it is over, however it ends.
	OnEnd: ((player: Player) -> ())?,
}

--- Effects that hold or move someone in a way that a push would break or be useless against.
local HOLDING = { "Jail", "Freeze", "Ice", "Stun", "Fly", "Launch", "Carry", "GameHold", "Refuge" }

--- Seconds between looks at where someone is.
local TICK = 0.1
--- Way down in studs per second. A usual jump lands at 50.
local FALL_SPEED = 40
--- Studs over the ground at which they are let go.
local LANDED = 1.5
--- Someone whose height changes by less than this many studs per tick rests on something.
local RESTING = 0.2
local RESTING_TICKS = 8
--- Studs kept free below a ceiling, and the least height that is worth it.
local CEILING_GAP = 6
local MIN_HEIGHT = 6
--- Someone who gets this far in one tick was taken elsewhere.
local TAKEN_AWAY = 40
--- So was someone who is this much lower after a tick on the way up.
local DROPPED = 8
--- Studs below the start at which someone with nothing under them is put back.
local LOST = 10
--- Seconds that the protection lasts longer than the way down.
local PROTECTION = 1
--- How hard they are pushed up, and slowed down on the way down, in studs per second squared.
local PUSH = 1500
local MIN_BRAKE = 400

--- Height of a bounce in studs, a little more than a usual jump, and seconds of pushing.
local BOUNCE_HEIGHT = 8
local BOUNCE_PUSH = 0.12
--- Seconds after a bounce before the next can start, so that nobody is pushed twice.
local BOUNCE_PAUSE = 0.25

--- The moon's gravity compared to the earth's.
local MOON = 1 / 6
--- Seconds between adjustments to a new weight, such as that of a tool.
local WEIGH_INTERVAL = 0.5
--- For the anti-cheat: studs per second over ground that someone can get from bouncing into something.
local BOUNCE_SPEED = 40
--- Seconds until someone who was pushed moves as usual again.
local CALM = 5

local Lift = {}

--- Whether nothing holds or carries a player already, apart from one effect if that is given.
function Lift.IsFree(player: Player, except: string?): boolean
	for _, effect in HOLDING do
		if effect ~= except and Effects.Has(player, effect) then
			return false
		end
	end
	return true
end

--- Gravity as a player feels it.
function Lift.GravityOf(player: Player): number
	return Workspace.Gravity * if Effects.Has(player, "MoonGravity") then MOON else 1
end

--- What moves a character up or down at a speed and leaves every other direction alone. Off until
--- it is enabled.
local function createPusher(parts: Parts, name: string): (Attachment, LinearVelocity)
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get(`Keystone{name}`)
	local pusher = Instance.new("LinearVelocity")
	pusher.Enabled = false
	pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
	pusher.RelativeTo = Enum.ActuatorRelativeTo.World
	pusher.LineDirection = Vector3.yAxis
	pusher.ForceLimitsEnabled = true
	pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
	pusher.MaxForce = parts.Root.AssemblyMass * PUSH
	pusher.Attachment0 = attachment
	pusher.Parent = attachment
	attachment.Parent = parts.Root
	return attachment, pusher
end

--- Studs that someone can go up, at most as many as asked for.
local function roomAbove(parts: Parts, height: number): number
	local up = Vector3.new(0, height + CEILING_GAP, 0)
	local hit = Workspace:Raycast(parts.Root.Position, up, Readings.SolidParams())
	return if hit then hit.Distance - CEILING_GAP else height
end

--- Waits until someone is back on the ground. Returns false when they never will be.
local function awaitLanding(parts: Parts, start: CFrame, isRunning: () -> boolean, push: () -> ()): boolean
	local last = parts.Root.Position
	local resting = 0
	while isRunning() do
		push()
		local position = parts.Root.Position
		local height = Readings.HeightOverGround(parts, Readings.SolidParams())
		if (height and height <= LANDED) or (position - last).Magnitude > TAKEN_AWAY then
			return true
		elseif not height and position.Y < start.Y - LOST then
			return false
		end
		if parts.Root.Anchored or math.abs(position.Y - last.Y) > RESTING then
			resting = 0
		else
			-- Something that a ray misses, such as the edge of a roof.
			resting += 1
			if resting >= RESTING_TICKS then
				return true
			end
		end
		last = position
		task.wait(TICK)
	end
	return true
end

--- Takes a player up and gently down again. Nothing hurts them meanwhile. Returns false when there
--- is a ceiling right above them. Check Lift.IsFree first.
function Lift.Launch(player: Player, launch: Launch): boolean
	local current = Characters.Get(player)
	if not current then
		return false
	end
	local height = roomAbove(current, launch.Height)
	if height < MIN_HEIGHT then
		return false
	end

	Effects.Start(player, "Launch", function(parts)
		Characters.LeaveSeat(parts)
		local start = parts.Root.CFrame
		local attachment, pusher = createPusher(parts, "Launch")
		local shield = Instance.new("ForceField")
		shield.Name = Disguise.Get("KeystoneLaunch")
		shield.Visible = false
		shield.Parent = parts.Character
		local dress = if launch.Dress then launch.Dress(parts) else nil

		local running = true
		local function isRunning(): boolean
			return running and Characters.Get(player) ~= nil and not Effects.Has(player, "Jail")
		end
		-- Set again and again, because a change of size changes the weight and the speed as well.
		local function pushUp()
			pusher.MaxForce = parts.Root.AssemblyMass * PUSH
			pusher.LineVelocity = launch.Speed
		end
		local function pushDown()
			pusher.MaxForce = parts.Root.AssemblyMass * math.max(Lift.GravityOf(player) * 2, MIN_BRAKE)
			pusher.LineVelocity = -FALL_SPEED
		end
		pushUp()
		pusher.Enabled = true

		task.spawn(function()
			-- Long enough for a slow start, but not for being stuck under something.
			local deadline = os.clock() + height / launch.Speed + 1
			local last, wasTaken = parts.Root.Position, false
			while
				isRunning()
				and not wasTaken
				and parts.Root.Position.Y < start.Y + height
				and os.clock() < deadline
			do
				pushUp()
				task.wait(TICK)
				local moved = parts.Root.Position - last
				wasTaken = Vector2.new(moved.X, moved.Z).Magnitude > TAKEN_AWAY or moved.Y < -DROPPED
				last = parts.Root.Position
			end
			if isRunning() and not wasTaken then
				if launch.OnTop then
					launch.OnTop(dress)
				end
				if not awaitLanding(parts, start, isRunning, pushDown) then
					Characters.Teleport(player, start)
				end
			end
			if running then
				Effects.Stop(player, "Launch")
			end
		end)

		return function()
			running = false
			attachment:Destroy()
			if dress then
				dress:Destroy()
			end
			if launch.OnEnd then
				launch.OnEnd(player)
			end
			task.delay(PROTECTION, shield.Destroy, shield)
		end
	end, false, { Limits = { Speed = launch.Speed, FreeAir = true }, Tail = CALM })
	return true
end

--- Makes a player bounce whenever they touch the ground, until the effect "Bounce" is stopped.
function Lift.Bounce(player: Player)
	Effects.Start(player, "Bounce", function(parts)
		local attachment, pusher = createPusher(parts, "Bounce")
		local running = true

		local function canBounce(): boolean
			if parts.Humanoid.SeatPart or not Lift.IsFree(player) or not Characters.Get(player) then
				return false
			end
			local height = Readings.HeightOverGround(parts, Readings.SolidParams())
			return height ~= nil and height <= LANDED and parts.Root.AssemblyLinearVelocity.Y < LANDED
		end

		task.spawn(function()
			while running do
				task.wait(TICK)
				if running and canBounce() then
					pusher.MaxForce = parts.Root.AssemblyMass * PUSH
					-- What it takes to get that high once the push is over.
					pusher.LineVelocity = math.sqrt(2 * Lift.GravityOf(player) * BOUNCE_HEIGHT)
					pusher.Enabled = true
					task.wait(BOUNCE_PUSH)
					pusher.Enabled = false
					task.wait(BOUNCE_PAUSE)
				end
			end
		end)
		return function()
			running = false
			attachment:Destroy()
		end
	end, nil, { Limits = { Speed = BOUNCE_SPEED, FreeAir = true }, Tail = CALM })
end

--- The mass of a character with what it holds, but without the vehicle it may sit in.
local function weigh(character: Model): number
	local mass = 0
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") and not part.Massless then
			mass += part:GetMass()
		end
	end
	return mass
end

--- Gives a player the gravity of the moon, until the effect "MoonGravity" is stopped.
function Lift.MoonGravity(player: Player)
	Effects.Start(player, "MoonGravity", function(parts)
		local attachment = Instance.new("Attachment")
		attachment.Name = Disguise.Get("KeystoneMoonGravity")
		local force = Instance.new("VectorForce")
		force.ApplyAtCenterOfMass = true
		force.RelativeTo = Enum.ActuatorRelativeTo.World
		force.Attachment0 = attachment
		force.Parent = attachment

		local function update()
			local lift = Vector3.new(0, weigh(parts.Character) * Workspace.Gravity * (1 - MOON), 0)
			if force.Force ~= lift then
				force.Force = lift
			end
		end
		update()
		attachment.Parent = parts.Root

		local changed = Workspace:GetPropertyChangedSignal("Gravity"):Connect(update)
		local weighing = task.spawn(function()
			while true do
				task.wait(WEIGH_INTERVAL)
				update()
			end
		end)
		return function()
			changed:Disconnect()
			task.cancel(weighing)
			attachment:Destroy()
		end
	end, nil, { Limits = { FreeAir = true } })
end

return Lift
