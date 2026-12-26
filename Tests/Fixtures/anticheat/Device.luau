--!nocheck
--[[
	An honest player's device, for specs of the whole anti-cheat: it walks, jumps and falls, does what Keystone's
	effects make a character do, and tells the server late.

		local device = Device.new(place, bob, { delay = 0.06, jitter = 0.02, every = 40, length = 0.8 })
		device:step(1 / 30)        -- before every world:step(1 / 30)

	The delay is one way, in seconds. every and length are for pauses of the connection. What the server changes
	arrives that much later, and where the character is gets back that much later again. Meanwhile the server is told
	where the character was before, as it is after a teleport.

	This isn't Roblox's physics but the least that honest movement has to look like. Nothing that passes with it shows
	that it works in Roblox.
]]
local Harness = require("../../Harness")
local Instances = require("../../Harness/Instances")

local Vector3 = Harness.types.Vector3

--- Seconds between two positions that are sent.
local SEND = 1 / 20
--- Studs per second that a humanoid straightens its legs with, as a share of what is missing.
local STRAIGHTEN = 12
--- Studs from the middle at which walls stop someone.
local WIDTH = 1.5
--- Studs that someone walks up without jumping.
local STEP_UP = 2
local MOON = 1 / 6

local Device = {}
Device.__index = Device

--- What is solid in a place, as lowest and highest corners. Only parts that aren't turned. Looked up by the harness
--- it would take most of the time of a test.
local function getSolids(place)
	if not place.solids then
		local solids = {}
		local workspace = place.world.game.Workspace
		for _, part in workspace:GetDescendants() do
			if part:IsA("Part") and part.Anchored and part.CanCollide then
				local half = part.Size / 2
				local low, high = part.Position - half, part.Position + half
				table.insert(solids, { low.X, low.Y, low.Z, high.X, high.Y, high.Z })
			end
		end
		place.solids = solids
	end
	return place.solids
end

--- Looks up again what is solid whenever something was added or taken away.
local function watchSolids(place)
	if place.watchesSolids then
		return
	end
	place.watchesSolids = true
	local workspace = place.world.game.Workspace
	local function forget(instance)
		if instance:IsA("BasePart") then
			place.solids = nil
		end
	end
	workspace.DescendantAdded:Connect(forget)
	workspace.DescendantRemoving:Connect(function(instance)
		place.world:env().task.defer(forget, instance)
	end)
end

--- What the server has set, as the device will hear of it.
local function readServer(self, humanoid, root)
	local pusher = nil
	for _, name in { "KeystoneLaunch", "KeystoneBounce" } do
		local attachment = root:FindFirstChild(name)
		local force = attachment and attachment:FindFirstChildOfClass("LinearVelocity")
		if force and force.Enabled then
			pusher = force.LineVelocity
		end
	end
	-- One of them at a time, and the wind only pushes along the ground.
	local blow = nil
	for _, name in { "KeystoneBlast", "KeystoneWhirl" } do
		local blast = root:FindFirstChild(name)
		local force = blast and blast:FindFirstChildOfClass("LinearVelocity")
		blow = if force and force.Enabled then force else blow
	end
	local carry = root:FindFirstChild("KeystoneCarry")
	local wind = root:FindFirstChild("KeystoneWind") or root:FindFirstChild("KeystoneGale")
	local gust = wind and wind:FindFirstChildOfClass("LinearVelocity")
	local flightSpeed = nil
	for _, child in root:GetChildren() do
		flightSpeed = flightSpeed or child:GetAttribute("Speed")
	end
	local effects = {}
	for _, name in { "Fly", "Noclip", "InfiniteJump", "Float", "MoonGravity", "Trip" } do
		effects[name] = self.effects.Has(self.player, name)
	end
	return {
		walk = humanoid.WalkSpeed,
		jump = if humanoid.UseJumpPower
			then humanoid.JumpPower
			else math.sqrt(2 * self.world.game.Workspace.Gravity * humanoid.JumpHeight),
		gravity = self.world.game.Workspace.Gravity,
		standing = self.floors.GetStanding(self.player.Character, humanoid, root),
		isStill = humanoid.PlatformStand and not effects.Fly,
		isAnchored = root.Anchored,
		pusher = pusher,
		blast = if blow then blow.VectorVelocity else nil,
		carry = carry and carry:FindFirstChildOfClass("AlignPosition"),
		wind = if gust and gust.Enabled then wind:GetAttribute("Pull") else nil,
		flightSpeed = flightSpeed,
		effects = effects,
	}
end

--- The height of the ground below a point, for someone's middle when they stand on it.
local function findFloor(self, x, y, z, standing)
	local highest = -math.huge
	-- Longer legs reach the ground from where the body was, which then goes up.
	local soles = y + math.max(-1, STEP_UP - standing)
	for _, box in getSolids(self.place) do
		if
			box[5] > highest
			and box[5] <= soles
			and x >= box[1]
			and x <= box[4]
			and z >= box[3]
			and z <= box[6]
		then
			highest = box[5]
		end
	end
	return if highest > -math.huge then highest + standing else nil
end

--- How deep someone's middle would be inside of something solid, or 0.
local function getDepth(self, x, y, z, standing)
	local deepest = 0
	for _, box in getSolids(self.place) do
		if y + 1 > box[2] and y - standing + STEP_UP < box[5] then
			local depth = math.min(x - box[1], box[4] - x, z - box[3], box[6] - z) + WIDTH
			deepest = math.max(deepest, depth)
		end
	end
	return deepest
end

--- Moves on by a frame, from what the device knows.
local function move(self, known, dt)
	local position, effects = self.position, known.effects
	if known.isAnchored then
		self.rise, self.push = 0, Vector3.zero
		return
	end
	if known.carry then
		-- As fast as a gravity gun pulls them at most, and slower the closer they are.
		local offset = known.carry.Position - position
		local speed = math.min(offset.Magnitude * 8, known.carry.MaxVelocity)
		local velocity = if offset.Magnitude > 0.01 then offset.Unit * speed else Vector3.zero
		self.position += velocity * dt
		self.push, self.rise = velocity * Vector3.new(1, 0, 1), velocity.Y
		return
	end
	if self.isBusy and math.random() < dt / 2 then
		local angle = math.random() * 2 * math.pi
		self.way = if math.random() < 0.25
			then Vector3.zero
			else Vector3.new(math.cos(angle), 0, math.sin(angle))
		self.climb = math.random(-1, 1)
	end
	local way = self.way
	if self.goal then
		local offset = (self.goal - position) * Vector3.new(1, 0, 1)
		way = if offset.Magnitude > 1 then offset.Unit else Vector3.zero
	end
	-- Nobody walks off the edge of the world for long.
	if position.Magnitude > 700 and not self.goal then
		way = -(position * Vector3.new(1, 0, 1)).Unit
		self.way = way
	end

	if effects.Fly and known.flightSpeed then
		local climb = self.climb or 0
		if position.Y > 200 then
			climb = -1
		elseif position.Y < known.standing + 2 then
			climb = 1
		end
		local direction = way + Vector3.new(0, climb, 0)
		if direction.Magnitude > 1 then
			direction = direction.Unit
		end
		self.pace = math.min((self.pace or 0) + known.flightSpeed * dt * 2.4, known.flightSpeed)
		self.position += direction * self.pace * dt
		-- It goes on in the same direction for a moment when the flight ends.
		self.push, self.rise = direction * Vector3.new(1, 0, 1) * self.pace, direction.Y * self.pace
		return
	end
	self.pace = 0

	if known.isStill or effects.Trip then
		way = Vector3.zero
		if effects.Trip and not self.hasTripped then
			self.push = Vector3.new(12, 0, 0)
		end
	end
	self.hasTripped = effects.Trip
	if known.blast then
		self.push = known.blast * Vector3.new(1, 0, 1)
	end
	local walked = way * known.walk
	if known.wind then
		-- As Features/Tornado/Client/Effects/Wind does.
		walked = 0.9 * walked + known.wind
	end
	local step = (walked + self.push) * dt
	-- Nothing slows them down in the air.
	self.push *= math.max(0, 1 - (if self.rise ~= 0 then 0.5 else 4) * dt)
	if self.push.Magnitude < 1 then
		self.push = Vector3.zero
	end
	if step.Magnitude > 0 and not effects.Noclip then
		local to = position + step
		-- Those who are inside of something already can get out.
		local depth = getDepth(self, to.X, to.Y, to.Z, known.standing)
		if depth > 0 and depth > getDepth(self, position.X, position.Y, position.Z, known.standing) then
			step = Vector3.zero
			self.way = -way
		end
	end
	position += step

	local floor = findFloor(self, position.X, position.Y, position.Z, known.standing)
	if effects.Float then
		self.platform = self.platform or position.Y
		if self.isBusy then
			self.platform += (self.climb or 0) * 20 * dt
			self.platform = math.max(math.min(self.platform, 80), floor or -math.huge)
		end
		floor = math.max(floor or -math.huge, self.platform)
	else
		self.platform = nil
	end
	local isOnFloor = floor ~= nil and position.Y <= floor + 0.05
	local wantsJump = self.wantsJump or (self.isBusy and math.random() < dt / 2.5)
	self.wantsJump = nil
	if wantsJump and not known.isStill and (isOnFloor or effects.InfiniteJump) then
		self.rise = known.jump
		isOnFloor = false
	end
	local pull = known.gravity * if effects.MoonGravity then MOON else 1
	if known.pusher then
		self.rise = known.pusher
	elseif known.blast then
		self.rise = known.blast.Y
	elseif isOnFloor and self.rise <= 0 then
		self.rise = 0
		-- Legs that got longer push them up.
		position += Vector3.new(0, math.max(0, floor - position.Y) * math.min(1, STRAIGHTEN * dt), 0)
		self.position = position
		return
	else
		self.rise -= pull * dt
	end
	local y = position.Y + self.rise * dt
	if floor and y < floor and self.rise <= 0 then
		y = math.max(position.Y, math.min(floor, position.Y))
		y = if position.Y >= floor then floor else y
		self.rise = 0
	end
	self.position = Vector3.new(position.X, y, position.Z)
end

function Device.new(place, player, net)
	net = net or {}
	watchSolids(place)
	return setmetatable({
		place = place,
		world = place.world,
		player = player,
		effects = place:module("Effects"),
		floors = place:module("AntiCheat.Movement.Floors"),
		delay = net.delay or 0.04,
		jitter = net.jitter or 0,
		every = net.every,
		length = net.length or 0,
		-- What it does by itself: nothing, or walk about.
		isBusy = net.isBusy ~= false,
		pausedUntil = 0,
		nextPause = if net.every then -net.every * math.log(1 - math.random()) else math.huge,
		incoming = {},
		outgoing = {},
		sentAt = 0,
		way = Vector3.zero,
		rise = 0,
		push = Vector3.zero,
	}, Device)
end

--- Lives through one frame. Call world:step with the same time after it.
function Device:step(dt)
	local now = self.world.scheduler.now
	local character = self.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	if self.character ~= character then
		-- A new character begins where the server has put it.
		self.character = character
		self.position, self.shown = root.Position, root.Position
		self.rise, self.push, self.goal = 0, Vector3.zero, nil
		self.known = readServer(self, humanoid, root)
		table.clear(self.incoming)
		table.clear(self.outgoing)
	end
	if humanoid.Health <= 0 then
		return
	end
	if now >= self.nextPause then
		self.pausedUntil = now + math.random() * self.length
		self.nextPause = self.pausedUntil - self.every * math.log(1 - math.random())
	end

	-- The harness would walk there by itself.
	local record = Instances.record(humanoid)
	if record.moveTarget then
		self.goal, record.moveTarget = record.moveTarget.position, nil
	elseif self.goal and not self.effects.Has(self.player, "Conga") then
		self.goal = nil
	end

	-- What the server does, once the news of it has arrived. A pause holds both directions.
	local state = readServer(self, humanoid, root)
	if (root.Position - self.shown).Magnitude > 0.01 then
		state.teleport = root.Position
		self.shown = root.Position
	end
	local delay = self.delay + math.random() * self.jitter
	table.insert(self.incoming, { at = now + delay, state = state })
	if now >= self.pausedUntil then
		while self.incoming[1] and self.incoming[1].at <= now do
			local news = table.remove(self.incoming, 1)
			self.known = news.state
			if news.state.teleport then
				self.position, self.rise, self.push = news.state.teleport, 0, Vector3.zero
				self.platform = nil
			end
		end
	end

	move(self, self.known, dt)
	if now - self.sentAt >= SEND - 1e-6 then
		self.sentAt = now
		table.insert(self.outgoing, { at = now + delay, position = self.position })
	end
	local latest = nil
	while now >= self.pausedUntil and self.outgoing[1] and self.outgoing[1].at <= now do
		latest = table.remove(self.outgoing, 1).position
	end
	-- What is anchored is moved by the server only.
	if latest and not root.Anchored then
		self.world:moveCharacter(self.player, latest)
		self.shown = latest
	end
end

return Device
