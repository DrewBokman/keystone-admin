--!strict
--[[
	Flight, as simulated on the player's device and, with server authority, on the server too.

	Based on the flight of Adonis: MIT licence, Copyright (c) 2016-2026 Sceleratis
	(https://github.com/Sceleratis), Epix Incorporated, and the Adonis Community. Keystone/Licences has the
	full text.

	The character is pulled towards a target that runs ahead of it. An AlignPosition with limited force does
	the pulling, so loose things get pushed instead of thrown, and an AlignOrientation turns the character
	where the camera looks. Without noclip the target is moved by casting spheres and slides along whatever
	is in the way, so it never ends up behind a wall.

	Who runs it:
	- Without server authority the player's device simulates its own character, so only the client flies.
	- With server authority (Workspace.AuthorityMode) both run Step in the simulation. Everything Step
	  remembers is in attributes of the root part and everything it is told comes from InputActions, because
	  those are what Roblox rolls back and replays when a prediction was wrong. Input comes from the client
	  and can be anything, so Step checks it. Speed and noclip are attributes of the rig, which only the
	  server can change for everyone.

	Step may only use what has simulation access. Apply does the rest, outside of the simulation.

	Based on the flight of Adonis. See NOTICE.md.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Disguise = require(script.Parent.Disguise)

--- Frames per second that speeds are counted in: the ones below are in studs per frame.
local FRAMES = 60
--- Gap kept from walls and floors, and how close casts may get to one.
local GAP = 0.5
local SKIN = 0.05
--- How far the target can go into a loose part, which is how hard it gets pushed.
local PUSH = 2
--- Loose parts skipped per sweep.
local MAX_SKIPS = 8
--- Spherecasts end at 1024 studs and need a radius of at most 256.
local MAX_CAST = 1000
local MAX_RADIUS = 256
--- Casts joined together for one long path.
local MAX_PIECES = 4
--- Frames that one step makes up for at most when the device is slow.
local MAX_FRAMES = 6
--- Frames until full speed.
local ACCELERATION_FRAMES = 25
--- How far the target runs ahead, in frames at full speed, plus a few studs.
local LEAD_FRAMES = 30
local LEAD = 4
--- Leaning into the movement, in degrees per stud per frame.
local LEAN = 7.5
local MAX_LEAN = 45
--- Seconds after touching down in which a tipping character is put upright.
local LANDING_SECONDS = 0.5
--- Seconds after a teleport by the server in which a client goes with the character instead of pulling it.
--- The new position and the notice of it may arrive in any order.
local SETTLE_SECONDS = 0.5
--- Studs beyond the usual distance to the target from which another script must have moved the character.
local JUMP = 10

local CONTEXT_NAME = Disguise.Get("KeystoneFlightInput")
local RIG_NAME = Disguise.Get("KeystoneFlight")
--- Seconds a client waits for each part of the rig.
local WAIT_SECONDS = 10

-- Attributes of the rig
local SPEED = "Speed"
local NOCLIP = "Noclip"

-- Attributes of the root part. MOVED counts teleports and stays when flight ends.
local MOVED = Disguise.Get("Keystone_Moved")
local ON = Disguise.Get("Keystone_FlightOn")
local ACTIVE = Disguise.Get("Keystone_FlightActive")
local PACE = Disguise.Get("Keystone_FlightPace")
local TARGET = Disguise.Get("Keystone_FlightTarget")
local TOGGLE_HELD = Disguise.Get("Keystone_FlightToggleHeld")
local TOUCH_HELD = Disguise.Get("Keystone_FlightTouchHeld")
local LANDING = Disguise.Get("Keystone_FlightLanding")
local SEEN = Disguise.Get("Keystone_FlightSeenMove")
local SETTLING = Disguise.Get("Keystone_FlightSettling")
local STATE = { ON, ACTIVE, PACE, TARGET, TOGGLE_HELD, TOUCH_HELD, LANDING, SEEN, SETTLING }

--- Marks body parts whose collisions flight has turned off.
local NOCLIPPED = Disguise.Get("Keystone_FlightNoclipped")

-- Effects that matter to flight, as attributes of the player
local STUNNED = Disguise.Get("Keystone_Stun")
local TRIPPED = Disguise.Get("Keystone_Trip")
local WALKS_THROUGH = Disguise.Get("Keystone_Noclip")

type Binding = { [string]: any }

--- The actions and their bindings. The client fires those of type Scriptable. They have actions of their
--- own, because Roblox doesn't say what comes out when one binding is let go of while another of the same
--- action is held. While IgnoreVertical or IgnoreToggle is on, what those keys say doesn't count.
local ACTIONS: { [string]: { Type: Enum.InputActionType, Bindings: { [string]: Binding } } } = {
	Move = {
		Type = Enum.InputActionType.Direction2D,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
	Look = {
		Type = Enum.InputActionType.Direction3D,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
	Vertical = {
		Type = Enum.InputActionType.Direction1D,
		Bindings = {
			Keyboard = { Up = Enum.KeyCode.Space, Down = Enum.KeyCode.Q },
			Gamepad = { Up = Enum.KeyCode.ButtonA, Down = Enum.KeyCode.ButtonB },
			DPad = { Up = Enum.KeyCode.DPadUp, Down = Enum.KeyCode.DPadDown },
		},
	},
	TouchVertical = {
		Type = Enum.InputActionType.Direction1D,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
	Toggle = {
		Type = Enum.InputActionType.Bool,
		Bindings = {
			-- SetupContext fills in the key.
			Keyboard = {},
			Gamepad = { KeyCode = Enum.KeyCode.ButtonL3 },
		},
	},
	TouchToggle = {
		Type = Enum.InputActionType.Bool,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
	IgnoreVertical = {
		Type = Enum.InputActionType.Bool,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
	IgnoreToggle = {
		Type = Enum.InputActionType.Bool,
		Bindings = { Client = { Type = Enum.InputBindingType.Scriptable } },
	},
}

export type Data = {
	Player: Player,
	Character: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Rig: Attachment,
	Position: AlignPosition,
	Gyro: AlignOrientation,
	Context: InputContext,
	--- With server authority: whether this is the client, which only predicts.
	Predicted: boolean,
	--- Whether the character goes where this device says.
	ClientDriven: boolean,
	--- Height of the lower edge of the root part above the floor when standing.
	Standing: number,
	--- Body parts, for noclip.
	Parts: { [BasePart]: boolean },
	RayParams: RaycastParams,
	--- Loose parts added to the filter of RayParams.
	Skips: number,
	Connections: { RBXScriptConnection },
	--- Whether the player has flight switched on, as of the last Apply. Stays readable afterwards, so that
	--- the flight on their next character can begin the same way.
	On: boolean,
	--- What Apply went by last.
	Flying: boolean,
	Stunned: boolean,
	--- Whether seats worked before this flight.
	CouldSit: boolean,
	--- Called once when the flight ends for any reason.
	OnDestroy: (() -> ())?,
	Destroyed: boolean,
}

local Flight = {}
Flight.__index = Flight

export type Flight = typeof(setmetatable({} :: Data, Flight))

--- Speeds that commands accept, in studs per second. Step accepts nothing faster. At the maximum, a step is
--- 50 studs and the target is up to 1500 studs ahead, which a sweep can still cover in its few casts.
Flight.MIN_SPEED = 5
Flight.MAX_SPEED = 3000
--- Keys and buttons that already do something in flight, so nothing else can be put on them.
Flight.RESERVED_KEYS = {
	Enum.KeyCode.W,
	Enum.KeyCode.A,
	Enum.KeyCode.S,
	Enum.KeyCode.D,
	Enum.KeyCode.Up,
	Enum.KeyCode.Down,
	Enum.KeyCode.Thumbstick1,
	Enum.KeyCode.Thumbstick2,
}
for _, action in ACTIONS do
	for _, properties in action.Bindings do
		for _, value in properties do
			if typeof(value) == "EnumItem" and value.EnumType == Enum.KeyCode then
				table.insert(Flight.RESERVED_KEYS, value)
			end
		end
	end
end

--- Contexts that are about to be removed. Setting one up again takes it out.
local removing: { [InputContext]: {} } = {}

local function isFinite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

--- The height of a character's legs: R6 has a HipHeight of 0 and stands on its legs.
local function getStanding(character: Model, humanoid: Humanoid): number
	local height = humanoid.HipHeight
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		local leg = character:FindFirstChild("Left Leg")
		if leg and leg:IsA("BasePart") then
			height += leg.Size.Y
		end
	end
	return height
end

--- Lets a body part collide again if flight is what stopped it.
local function restore(part: BasePart)
	if part:GetAttribute(NOCLIPPED) then
		part.CanCollide = true
		part:SetAttribute(NOCLIPPED, nil)
	end
end

local function clearState(root: BasePart)
	for _, attribute in STATE do
		root:SetAttribute(attribute, nil)
	end
end

local function getAction(context: Instance, name: string): InputAction
	return context:FindFirstChild(name) :: InputAction
end

--- Whether all actions and bindings are still there. Other scripts can reach them.
local function isComplete(context: Instance): boolean
	for actionName, definition in ACTIONS do
		local action = context:FindFirstChild(actionName)
		for bindingName in definition.Bindings do
			if not action or not action:FindFirstChild(bindingName) then
				return false
			end
		end
	end
	return true
end

--- Whether the server simulates characters and clients only predict.
function Flight.IsServerAuthority(): boolean
	return Workspace.AuthorityMode == Enum.AuthorityMode.Server
end

--- Tells flight that the server has just put a character somewhere else. Without it, flight would pull the
--- character back.
function Flight.NoteMoved(root: BasePart)
	local moves: any = root:GetAttribute(MOVED)
	root:SetAttribute(MOVED, (if type(moves) == "number" then moves else 0) + 1)
end

--- Creates what the server controls a flight with, on the root part of a character. It does nothing until a
--- flight runs. The id keeps apart the flights that follow each other on one character.
function Flight.CreateRig(root: BasePart, id: number, speed: number, noclip: boolean): Attachment
	local rig = Instance.new("Attachment")
	rig.Name = `{RIG_NAME}{id}`
	Flight.Configure(rig, speed, noclip)

	local position = Instance.new("AlignPosition")
	position.Name = "AlignPosition"
	position.Mode = Enum.PositionAlignmentMode.OneAttachment
	position.Attachment0 = rig
	position.MaxForce = 0
	position.Position = root.Position
	position.Parent = rig

	local gyro = Instance.new("AlignOrientation")
	gyro.Name = "AlignOrientation"
	gyro.Mode = Enum.OrientationAlignmentMode.OneAttachment
	gyro.Attachment0 = rig
	gyro.MaxTorque = 0
	gyro.CFrame = root.CFrame.Rotation
	gyro.Parent = rig

	rig.Parent = root
	return rig
end

--- Changes the speed, in studs per second, and noclip of a flight, whether it is running or not.
function Flight.Configure(rig: Attachment, speed: number, noclip: boolean)
	rig:SetAttribute(SPEED, speed)
	rig:SetAttribute(NOCLIP, noclip)
end

--- Gives a player the input for flight. One that is waiting to be removed is used again.
function Flight.SetupContext(player: Player, toggleKey: Enum.KeyCode): InputContext
	local existing = player:FindFirstChild(CONTEXT_NAME)
	if existing and not isComplete(existing) then
		existing:Destroy()
		existing = nil
	end
	if existing and existing:IsA("InputContext") then
		removing[existing] = nil
		local binding = getAction(existing, "Toggle"):FindFirstChild("Keyboard") :: InputBinding
		binding.KeyCode = toggleKey
		existing.Enabled = true
		return existing
	end

	local context = Instance.new("InputContext")
	context.Name = CONTEXT_NAME
	context.Priority = 1000
	context.Sink = false
	for actionName, definition in ACTIONS do
		local action = Instance.new("InputAction")
		action.Name = actionName
		action.Type = definition.Type
		for bindingName, properties in definition.Bindings do
			local binding = Instance.new("InputBinding")
			binding.Name = bindingName
			for property, value in properties do
				(binding :: any)[property] = value
			end
			if actionName == "Toggle" and bindingName == "Keyboard" then
				binding.KeyCode = toggleKey
			end
			binding.Parent = action
		end
		action.Parent = context
	end
	context.Parent = player
	return context
end

--- Takes the input away again, unless another flight starts meanwhile. Roblox warns when a context that is
--- in use disappears, so the client gets a second to let go and is then made to.
function Flight.RemoveContext(player: Player)
	local context = player:FindFirstChild(CONTEXT_NAME)
	if not context or not context:IsA("InputContext") then
		return
	end
	local token = {}
	removing[context] = token
	task.delay(1, function()
		if removing[context] ~= token then
			return
		end
		context.Enabled = false
		task.wait(1)
		if removing[context] == token then
			removing[context] = nil
			context:Destroy()
		end
	end)
end

--- Waits for the rig and the input that the server has made to arrive completely. Returns nil when they
--- don't. Yields.
function Flight.Await(player: Player, root: BasePart, id: number): (Attachment?, InputContext?)
	local context = player:WaitForChild(CONTEXT_NAME, WAIT_SECONDS)
	for actionName, definition in ACTIONS do
		local action = context and context:WaitForChild(actionName, WAIT_SECONDS)
		for bindingName in definition.Bindings do
			if not action or not action:WaitForChild(bindingName, WAIT_SECONDS) then
				return nil, nil
			end
		end
	end
	local rig = root:WaitForChild(`{RIG_NAME}{id}`, WAIT_SECONDS)
	if
		not rig
		or not rig:WaitForChild("AlignPosition", WAIT_SECONDS)
		or not rig:WaitForChild("AlignOrientation", WAIT_SECONDS)
	then
		return nil, nil
	end
	return rig :: Attachment, context :: InputContext
end

--- The rotation to look along something, or the fallback's when that isn't a direction.
local function getFacing(look: any, fallback: CFrame): CFrame
	-- The length of enormous vectors isn't finite even if they are.
	if typeof(look) ~= "Vector3" or not isFinite(look.Magnitude) or look.Magnitude < 1e-3 then
		return fallback.Rotation
	end
	local unit: Vector3 = look.Unit
	for _, up in { Vector3.yAxis, fallback.UpVector, fallback.LookVector } do
		if math.abs(unit:Dot(up)) < 0.99 then
			return CFrame.lookAt(Vector3.zero, unit, up)
		end
	end
	return fallback.Rotation
end

--- A stick position that is at most 1 long, whatever the client says.
local function getMove(state: any): Vector2
	if typeof(state) ~= "Vector2" or not isFinite(state.Magnitude) or state.Magnitude < 0.2 then
		return Vector2.zero
	end
	return if state.Magnitude > 1 then state.Unit else state
end

local function getAxis(state: any): number
	return if type(state) == "number" and isFinite(state) then math.clamp(state, -1, 1) else 0
end

--- An attribute that should be a number, or 0.
local function getNumber(instance: Instance, attribute: string): number
	local value: any = instance:GetAttribute(attribute)
	return if type(value) == "number" and isFinite(value) then value else 0
end

function Flight.RestoreCollisions(self: Flight)
	for part in self.Parts do
		restore(part)
	end
end

--- Casts a sphere that goes through loose parts. They stay ignored until ClearSkips.
function Flight.Cast(self: Flight, origin: Vector3, direction: Vector3, radius: number): RaycastResult?
	while true do
		local hit = Workspace:Spherecast(origin, radius, direction, self.RayParams)
		if not hit or self.Skips >= MAX_SKIPS or (hit.Instance :: BasePart):IsGrounded() then
			return hit
		end
		self.RayParams:AddToFilter(hit.Instance)
		self.Skips += 1
	end
end

function Flight.ClearSkips(self: Flight)
	if self.Skips > 0 then
		self.Skips = 0
		self.RayParams.FilterDescendantsInstances = { self.Character }
	end
end

--- How far a sphere gets along a path that one cast can cover, and what it hit.
type Piece = (self: Flight, from: Vector3, path: Vector3, radius: number) -> (number, RaycastResult?)

--- Follows a path piece by piece. Returns the distance, the hit, and whether it was too long to follow.
local function castAlong(
	self: Flight,
	from: Vector3,
	path: Vector3,
	radius: number,
	piece: Piece
): (number, RaycastResult?, boolean)
	local length = path.Magnitude
	if length <= 0 then
		return 0, nil, false
	end
	local unit = path.Unit
	local limit = MAX_CAST - radius - SKIN
	local done = 0
	for _ = 1, MAX_PIECES do
		local segment = math.min(limit, length - done)
		local travelled, hit = piece(self, from + unit * done, unit * segment, radius)
		if hit then
			return math.max(done + travelled, 0), hit, false
		end
		done += segment
		if done >= length then
			return length, nil, false
		end
	end
	return done, nil, true
end

--- For what can't be pushed. Spherecasts ignore what they touch at first, so this one starts further back.
local function solidPiece(
	self: Flight,
	from: Vector3,
	path: Vector3,
	radius: number
): (number, RaycastResult?)
	local unit = path.Unit
	local back = unit * radius
	local hit = self:Cast(from - back, path + back + unit * SKIN, radius)
	-- Something behind the start doesn't count.
	if hit and hit.Distance < radius and (hit.Position - from).Magnitude > radius + SKIN then
		hit = self:Cast(from, path + unit * SKIN, radius)
		return if hit then hit.Distance else 0, hit
	end
	return if hit then hit.Distance - radius else 0, hit
end

--- For everything, loose parts included.
local function anyPiece(self: Flight, from: Vector3, path: Vector3, radius: number): (number, RaycastResult?)
	local back = path.Unit * radius
	local hit = Workspace:Spherecast(from - back, radius, path + back, self.RayParams)
	return if hit then hit.Distance - radius else 0, hit
end

--- The part of a path that is clear, and what ends it.
function Flight.Clearance(
	self: Flight,
	from: Vector3,
	path: Vector3,
	radius: number
): (Vector3, RaycastResult?)
	local travelled, hit, isShort = castAlong(self, from, path, radius, solidPiece)
	if hit or isShort then
		return path.Unit * math.max(travelled - SKIN, 0), hit
	end
	return path, nil
end

--- Where a sphere ends up that moves along a path and slides along what it hits.
function Flight.Slide(self: Flight, from: Vector3, path: Vector3, radius: number): Vector3
	if path.Magnitude <= 1e-3 then
		return from + path
	end
	local moved, hit = self:Clearance(from, path, radius)
	local to = from + moved
	if hit then
		local slide = path - moved
		slide -= hit.Normal * slide:Dot(hit.Normal)
		if slide.Magnitude > 1e-3 then
			to += (self:Clearance(to, slide, radius))
		end
	end
	return to
end

--- Moves the target by a step without letting it pass through anything.
function Flight.Sweep(self: Flight, target: Vector3, step: Vector3): Vector3
	local root = self.Root
	local position = root.Position
	-- The width of the torso. Arms and legs may touch things.
	local radius = root.Size.X / 2
	local size = math.min(radius + GAP, MAX_RADIUS)
	self.RayParams.CollisionGroup = root.CollisionGroup

	target = self:Slide(target, step, size)
	-- The way there from the character has to be clear too, or it would cut corners.
	target = self:Slide(position, target - position, size)
	self:ClearSkips()

	-- The target may only go a little way into a loose part. From there it slides along it.
	local reach = target - position
	if reach.Magnitude > 1e-3 then
		-- Thinner than the torso, to not catch the edges of what is beside it
		local distance, hit, isShort =
			castAlong(self, position, reach, math.min(radius * 0.9, MAX_RADIUS), anyPiece)
		if isShort then
			target = position + reach.Unit * distance
		elseif hit and not (hit.Instance :: BasePart):IsGrounded() and reach.Magnitude > distance + PUSH then
			local into = reach.Unit * (distance + PUSH)
			local slide = reach - into
			slide -= hit.Normal * slide:Dot(hit.Normal)
			target = self:Slide(position + into, slide, size)
			self:ClearSkips()
		end
	end

	-- The casts only know about the torso, so leave room for the legs, unless the ceiling is too low.
	local height = self.Standing + root.Size.Y / 2 + GAP
	local floor = Workspace:Raycast(target, Vector3.new(0, -height, 0), self.RayParams)
	if floor then
		local y = floor.Position.Y + height
		local ceiling = Workspace:Raycast(target, Vector3.new(0, y - target.Y + size, 0), self.RayParams)
		if ceiling then
			y = math.max(target.Y, ceiling.Position.Y - size)
		end
		target = Vector3.new(target.X, y, target.Z)
	end
	return target
end

--- Lets go of the character. Puts it upright for a moment if it has just landed.
local function rest(self: Flight, delta: number, wasActive: boolean, landing: number)
	local root, position, gyro = self.Root, self.Position, self.Gyro
	root:SetAttribute(LANDING, if landing > delta then landing - delta else nil)
	if wasActive then
		root:SetAttribute(PACE, nil)
		root:SetAttribute(TARGET, nil)
		self:RestoreCollisions()
	end

	position.MaxForce = 0
	-- Rigid ones ignore MaxTorque.
	gyro.RigidityEnabled = false
	if landing > 0 and root.CFrame.UpVector.Y < 0.95 then
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		gyro.CFrame = if look.Magnitude > 1e-3 then CFrame.lookAt(Vector3.zero, look) else CFrame.identity
		gyro.MaxTorque = 9e9
	else
		gyro.MaxTorque = 0
	end
end

--- Keeps track of teleports by the server, also while flight is switched off. Returns whether one is still
--- going on. A flight can't tell how long ago the last one before it was, so it begins as if just now.
local function isBeingMoved(self: Flight, delta: number): boolean
	local root = self.Root
	local moves = getNumber(root, MOVED)
	local wasMoved = moves ~= getNumber(root, SEEN)
	root:SetAttribute(SEEN, moves)

	local settling = getNumber(root, SETTLING)
	if wasMoved then
		settling = if self.ClientDriven then SETTLE_SECONDS else 0
	end
	root:SetAttribute(SETTLING, if settling > delta then settling - delta else nil)
	return wasMoved or settling > 0
end

--- The target of the last step, or where the character is if something else has put it there.
local function getTarget(self: Flight, topSpeed: number): Vector3
	local root = self.Root
	local position = root.Position
	local target: any = root:GetAttribute(TARGET)
	if typeof(target) ~= "Vector3" or root:IsGrounded() then
		return position
	end

	local offset: Vector3 = target - position
	-- The speed may have just been lowered.
	local fastest = math.max(topSpeed, getNumber(root, PACE))
	if not (offset.Magnitude <= fastest * (LEAD_FRAMES + MAX_FRAMES) + LEAD + JUMP) then
		return position
	end
	local lead = topSpeed * LEAD_FRAMES + LEAD
	return if offset.Magnitude > lead then position + offset.Unit * lead else target
end

--- Whether a button went down in this step. One that is already down when the flight begins doesn't count.
--- The attribute remembers it.
local function isNewPress(self: Flight, action: string, held: string): boolean
	local isPressed = getAction(self.Context, action):GetState() == true
	local isNew = isPressed and self.Root:GetAttribute(held) == false
	self.Root:SetAttribute(held, isPressed)
	return isNew
end

--- Advances the flight by some seconds. With server authority this runs in the simulation, on both sides
--- and possibly again for frames that were predicted wrongly.
function Flight.Step(self: Flight, delta: number)
	local root, position, gyro, context = self.Root, self.Position, self.Gyro, self.Context

	local on = root:GetAttribute(ON) ~= false
	local isTyped = isNewPress(self, "Toggle", TOGGLE_HELD)
	local isTapped = isNewPress(self, "TouchToggle", TOUCH_HELD)
	if isTapped or (isTyped and getAction(context, "IgnoreToggle"):GetState() ~= true) then
		on = not on
	end
	root:SetAttribute(ON, on)
	local isMoved = isBeingMoved(self, delta)

	local before: any = root:GetAttribute(ACTIVE)
	local isTripped = self.Player:GetAttribute(TRIPPED) == true
	local active = on and not isTripped
	root:SetAttribute(ACTIVE, active)
	if not active then
		local landing = if isTripped
			then 0
			elseif before ~= false then LANDING_SECONDS
			else getNumber(root, LANDING)
		rest(self, delta, before ~= false, landing)
		return
	end

	local topSpeed = math.clamp(getNumber(self.Rig, SPEED), 0, Flight.MAX_SPEED) / FRAMES
	local target = if isMoved or before ~= true then root.Position else getTarget(self, topSpeed)

	-- Enough to beat gravity but not to throw heavy things around, also where there is no gravity
	position.MaxForce = root.AssemblyMass * math.max(Workspace.Gravity, 196.2) * 30
	position.Responsiveness = 40
	gyro.MaxTorque = 9e9
	-- Keeps the character from spinning when it hits something.
	gyro.RigidityEnabled = true

	local facing = getFacing(getAction(context, "Look"):GetState(), root.CFrame)
	local move = getMove(getAction(context, "Move"):GetState())
	local climb = getAxis(getAction(context, "TouchVertical"):GetState())
	if getAction(context, "IgnoreVertical"):GetState() ~= true then
		climb = math.clamp(climb + getAxis(getAction(context, "Vertical"):GetState()), -1, 1)
	end
	local direction = facing.RightVector * move.X + facing.UpVector * climb + facing.LookVector * move.Y
	if direction.Magnitude > 1 then
		direction = direction.Unit
	end
	-- Frozen characters don't move, so there is nothing to run ahead of.
	if root:IsGrounded() then
		direction = Vector3.zero
	end

	local frames = math.min(delta * FRAMES, MAX_FRAMES)
	local pace = 1
	if direction.Magnitude > 0 then
		local last = math.max(getNumber(root, PACE), 1)
		pace = math.min(last + topSpeed / ACCELERATION_FRAMES * frames, topSpeed)
	end
	root:SetAttribute(PACE, pace)

	local step = direction * pace * frames
	if self.Rig:GetAttribute(NOCLIP) == true or self.Player:GetAttribute(WALKS_THROUGH) == true then
		target += step
		for part in self.Parts do
			if part.CanCollide then
				part.CanCollide = false
				part:SetAttribute(NOCLIPPED, true)
			end
		end
	else
		target = self:Sweep(target, step)
		self:RestoreCollisions()
	end

	root:SetAttribute(TARGET, target)
	position.Position = target
	gyro.CFrame = facing * CFrame.Angles(-move.Y * math.rad(math.min(pace * LEAN, MAX_LEAN)), 0, 0)
end

--- Makes the humanoid go along with the flight, every frame and outside of the simulation.
function Flight.Apply(self: Flight)
	local humanoid = self.Humanoid
	self.Standing = getStanding(self.Character, humanoid)
	self.On = self.Root:GetAttribute(ON) ~= false

	local flying = self.Root:GetAttribute(ACTIVE) ~= false
	local stunned = self.Player:GetAttribute(STUNNED) == true
	if flying ~= self.Flying then
		-- A seat would take the character along.
		if flying then
			humanoid.Sit = false
		end
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, not flying and self.CouldSit)
	elseif stunned == self.Stunned and (not flying or humanoid.PlatformStand) then
		return
	end
	self.Flying, self.Stunned = flying, stunned
	-- Someone who trips lets go by themselves and is falling already. Writing the same value could end that.
	if humanoid.PlatformStand ~= (flying or stunned) then
		humanoid.PlatformStand = flying or stunned
	end
end

--- Ends the flight on this side and leaves the character as if there had been none. A stun stays.
function Flight.Destroy(self: Flight)
	if self.Destroyed then
		return
	end
	self.Destroyed = true
	for _, connection in self.Connections do
		connection:Disconnect()
	end
	table.clear(self.Connections)

	self:RestoreCollisions()
	-- Without flight, PlatformStand is not for flight to end.
	if self.Flying then
		self.Humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, self.CouldSit)
		self.Humanoid.PlatformStand = self.Player:GetAttribute(STUNNED) == true
	end
	-- The server clears what is shared.
	if not self.Predicted then
		self.Position.MaxForce = 0
		self.Gyro.MaxTorque = 0
		self.Gyro.RigidityEnabled = false
		clearState(self.Root)
	end
	if self.OnDestroy then
		self.OnDestroy()
	end
end

--- Prepares a flight without running it. Run does both.
function Flight.new(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	rig: Attachment,
	context: InputContext
): Flight
	local rayParams = RaycastParams.new()
	rayParams.FilterDescendantsInstances = { character }
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = true

	local isShared = Flight.IsServerAuthority()
	local data: Data = {
		Player = player,
		Character = character,
		Humanoid = humanoid,
		Root = root,
		Rig = rig,
		Position = rig:FindFirstChild("AlignPosition") :: AlignPosition,
		Gyro = rig:FindFirstChild("AlignOrientation") :: AlignOrientation,
		Context = context,
		Predicted = isShared and RunService:IsClient(),
		ClientDriven = not isShared,
		Standing = getStanding(character, humanoid),
		Parts = {},
		RayParams = rayParams,
		Skips = 0,
		Connections = {},
		On = true,
		Flying = false,
		Stunned = player:GetAttribute(STUNNED) == true,
		CouldSit = humanoid:GetStateEnabled(Enum.HumanoidStateType.Seated),
		OnDestroy = nil,
		Destroyed = false,
	}
	local self = setmetatable(data, Flight)
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			self.Parts[part] = true
		end
	end
	return self
end

--- Starts a flight, with the character in the air or, if it isn't on, on foot until the player switches it
--- on. It ends by itself when the character dies or anything it needs is removed.
function Flight.Run(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	rig: Attachment,
	context: InputContext,
	isOn: boolean
): Flight
	local self = Flight.new(player, character, humanoid, root, rig, context)
	self.On = isOn
	local connections, parts = self.Connections, self.Parts
	table.insert(
		connections,
		character.DescendantAdded:Connect(function(part)
			if part:IsA("BasePart") then
				parts[part] = true
			end
		end)
	)
	table.insert(
		connections,
		character.DescendantRemoving:Connect(function(part)
			if part:IsA("BasePart") then
				parts[part] = nil
				restore(part)
			end
		end)
	)

	-- What a flight that is still being cleaned up has left
	self:RestoreCollisions()
	if not self.Predicted then
		clearState(root)
		if not isOn then
			root:SetAttribute(ON, false)
			root:SetAttribute(ACTIVE, false)
		end
	end

	if self.ClientDriven then
		table.insert(
			connections,
			RunService.PreRender:Connect(function(delta)
				self:Step(delta)
				self:Apply()
			end)
		)
	else
		table.insert(
			connections,
			RunService:BindToSimulation(function(delta)
				self:Step(delta)
			end, Enum.StepFrequency.Hz60)
		)
		-- Neither of these is repeated along with the simulation.
		local after: RBXScriptSignal<number> = if self.Predicted
			then RunService.PreRender
			else RunService.PostSimulation
		table.insert(
			connections,
			after:Connect(function()
				self:Apply()
			end)
		)
	end

	local needed: { Instance } = { root, rig, self.Position, self.Gyro, context }
	for name in ACTIONS do
		table.insert(needed, getAction(context, name))
	end
	for _, instance in needed do
		local parent = instance.Parent
		table.insert(
			connections,
			instance.AncestryChanged:Connect(function()
				if instance.Parent ~= parent or not instance:IsDescendantOf(game) then
					self:Destroy()
				end
			end)
		)
	end
	table.insert(
		connections,
		humanoid.Died:Connect(function()
			self:Destroy()
		end)
	)
	return self
end

return Flight
