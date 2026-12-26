--!strict
--[[
	Watches how characters move, puts back those who can't have moved that way, and holds those who go on.

	Characters are simulated by their own player's device, so all the server knows is where they were and when. It
	compares that with what an honest device could have done, also on a bad connection.

	  Model       decides about speed and height from one sample after the other, without any instances
	  Launch      tells a throw from flying
	  Floors      what holds a character up, and where that takes it
	  Walls       what a character went through
	  Contacts    what pushed a character, and who did it
	  Movers      what the experience's own scripts move a character with
	  Allowances  what Keystone lets a player do
	  Setback     puts players back and holds them
	  History     where characters were a moment ago

	With server authority Roblox does all of this better, so then only positions that can't exist are looked at.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Allowances = require("@self/Allowances")
local Calibration = require("./Calibration")
local Characters = require("@Server/Characters")
local Contacts = require("@self/Contacts")
local Flight = require("@Shared/Flight")
local Floors = require("@self/Floors")
local History = require("@self/History")
local Model = require("@self/Model")
local Movers = require("@self/Movers")
local Notices = require("./Notices")
local Score = require("./Score")
local Setback = require("@self/Setback")
local Walls = require("@self/Walls")

--- Seconds between two samples of a player, and between them when the server has no time for that.
local INTERVAL = 0.15
local SLOW_INTERVAL = 0.3
--- Seconds that all of this may take per frame on average, and after how many seconds that is looked at.
local BUDGET = 0.0004
local BUDGET_WINDOW = 2

--- Seconds between two looks for what a character nearly never gets or loses while it lives.
local RARE_INTERVAL = 1

--- A frame that takes this many times as long as usual, and at least so many seconds, is the server's fault.
--- So is what arrives shortly after it.
local SLOW_FRAME = 3
local SLOW_FRAME_SECONDS = 0.15
local SLOW_FRAME_TAIL = 0.5
local FRAMES = 60
--- Seconds that a player can be left alone for pauses, and in how many seconds that is given back. A pause that the
--- device says it has costs this much at least, or many short ones would be free.
local MAX_EXCUSED = 30
local MIN_PAUSE = 1
local EXCUSED_BACK = 600

--- Incidents within so many seconds before someone is put back.
local INCIDENTS = 2
local INCIDENT_SECONDS = 30
--- Seconds that a device needs to follow when it is put somewhere, in addition to two pings.
local ARRIVE_SECONDS = 0.75
--- How fast somebody can go on from there before the server first sees them, and how many studs they can have jumped or
--- fallen by then.
local MAX_ARRIVING_SPEED = 150
local ARRIVING_DROP = 25

--- With less gravity than this nobody comes down, so staying in the air says nothing.
local WEIGHTLESS = 1

--- Studs that somebody has to have moved, within so many seconds, to be active. And how often that is passed on.
local ACTIVE_STEP = 0.1
local ACTIVE_SECONDS = 1.5
local ACTIVE_REPORT = 10
--- Seconds over which the speed of a vehicle is measured.
local VEHICLE_SECONDS = 1

--- Studs that a script on the server has to move someone to show that it was heard.
local HEARD_STUDS = 5
--- Samples in a row in which the server heard of ordinary walking. Then what it hears means nothing.
local HEARD_WALKING = 20

--- Seconds after a jump that nobody can walk in which it isn't known where somebody really is.
local BLINK = 1

--- Checks that say nothing when Roblox simulates the characters itself.
local SIMULATED = { "Speed", "Rise", "Hover", "Step", "Teleport", "Walls", "Fling" }

type Watch = {
	Player: Player,
	Next: number,
	Setback: Setback.Record,
	Joined: RBXScriptConnection?,
	--- Of the current character, all nil without one.
	Body: Body?,
	--- Incidents that count and that could lead to being put back: when they began.
	Incidents: { number },
	--- What a pause may still cost, and whether they had one at the last sample.
	Excused: number,
	IsPaused: boolean,
	Active: number,
	ActiveAt: number,
	--- When they moved in the last sample. It counts once the next one doesn't show that a script did it.
	MovedAt: number?,
}

type Body = {
	Character: Model,
	Root: BasePart,
	Parts: Characters.Parts,
	Changed: RBXScriptConnection?,
	State: Model.State,
	Feet: Floors.Feet,
	Walls: Walls.Track,
	History: History.History,
	Movers: Movers.Track,
	--- What moves them instead of the humanoid, and when that was looked for last.
	Controller: ControllerManager?,
	ControllerAt: number,
	--- When they last were somewhere else at once, without a reason that the server knows.
	JumpedAt: number,
	Position: Vector3,
	--- Where a script on the server has put them since the last sample.
	Written: Vector3?,
	--- Samples in a row in which the server heard of walking.
	HeardWalking: number,
	Vehicle: { Way: number, Seconds: number },
}

--- What is the same for everyone. It is read once in every frame in which somebody is looked at.
type Shared = {
	Gravity: number,
	Factor: number,
	NormalSpeed: number,
	NormalJump: number,
	HasPads: boolean,
	ChecksWalls: boolean,
	--- Only worked out once somebody drives.
	VehicleSpeed: number?,
}

local Movement = {}

--- Call these BEFORE the change. Modules that Movement needs itself, such as Characters, use Allowances directly.
Movement.Moved = Allowances.Moved
Movement.Allow = Allowances.Allow
Movement.Revoke = Allowances.Revoke

local watches: { [Player]: Watch } = {}
--- The same in the order in which they have their turn, and whose turn was last.
local order: { Watch } = {}
local turn = 0
local bodies: { [Player]: Contacts.Body } = {}
local interval = INTERVAL
--- Until when every position is taken as it is, because the server itself was slow.
local slowUntil = -math.huge
--- Whether the server hears of teleports by its own scripts: nil until one was seen, false when it also hears of
--- what players do, so that it means nothing.
local hearsTeleports: boolean? = nil
local isSimulated = false
local shared: Shared =
	{ Gravity = 0, Factor = 1, NormalSpeed = 0, NormalJump = 0, HasPads = false, ChecksWalls = false }

--- Filled anew for every sample, since nobody keeps them.
local sample: Model.Sample = {
	At = 0,
	X = 0,
	Y = 0,
	Z = 0,
	CarriedX = 0,
	CarriedY = 0,
	CarriedZ = 0,
	FloorSpeed = 0,
	WalkSpeed = 0,
	JumpSpeed = 0,
	JumpHeight = 0,
	Gravity = 0,
	Factor = 1,
	NormalSpeed = 0,
	Ping = 0,
	Limits = { Speed = 0, Rise = 0, FreeAir = false, Walls = false, Any = false },
	Skip = false,
	HasPads = false,
	KnowsTeleports = false,
	IsLoose = false,
}
local wayGone: Walls.Way =
	{ From = Vector3.zero, To = Vector3.zero, Reach = 0, JumpHeight = 0, IsUnsure = false, At = 0 }

--- Seconds for a device to follow when the server has put it somewhere.
local function followSeconds(player: Player): number
	return 2 * math.min(player:GetNetworkPing(), 0.4) + ARRIVE_SECONDS
end

----------------------------------------------------------------------------------------- acting

--- Puts a player back to their last good spot, or holds them there when that didn't help. gross is for clear cases:
--- flying, walls and more than twice the speed. Returns whether it did something. Never touches anyone who is
--- jailed, frozen, dead or being teleported. mustEnd is for what nobody may go on with, however often they were put back
--- already.
function Movement.Correct(player: Player, gross: boolean, mustEnd: boolean?): boolean
	local watch = watches[player]
	local body = watch and watch.Body
	if not watch or not body then
		return false
	end
	if body.State.Arrival then
		return false
	end
	local before = watch.Incidents[#watch.Incidents] or os.clock()
	local result, place = Setback.Apply(watch.Setback, gross, before, mustEnd)
	if not result then
		return false
	end
	body.Position = place
	table.clear(watch.Incidents)
	Walls.Drop(body.Walls)
	Model.Arrive(body.State, place.X, place.Y, place.Z, followSeconds(player), true)
	return true
end

--- Lets go of a player who is held. For ;acclear and ;allow.
function Movement.Release(player: Player)
	local watch = watches[player]
	if watch then
		Setback.Release(watch.Setback)
		table.clear(watch.Incidents)
	end
end

--- Hands something that was found to the score, and undoes it when that is allowed and it wasn't the first time.
local function report(player: Player, found: Model.Found)
	local check = found.Check
	local counts = Score.Add({
		Player = player,
		Check = check,
		Strength = found.Strength,
		Numbers = found.Numbers,
		At = found.At,
		Band = found.Band,
	})
	local watch = watches[player]
	if not counts or not watch then
		return
	end
	if check == "Teleport" and watch.Body then
		-- The same jump would count again for its speed.
		Model.DropCase(watch.Body.State)
	end
	if found.IsSoft or not Calibration.Allows(check, "correct") then
		return
	end
	local now = os.clock()
	local incidents = watch.Incidents
	while incidents[1] and now - incidents[1] > INCIDENT_SECONDS do
		table.remove(incidents, 1)
	end
	table.insert(incidents, found.At)
	if #incidents >= INCIDENTS or check == "Invalid" then
		if Movement.Correct(player, found.Gross, check == "Invalid") then
			local isHeld = watch.Setback.Hold ~= nil
			Score.NoteOutcome(player, if isHeld then "held" else "back")
			Notices.Note(player, check, if isHeld then "put back and held" else "put back")
		elseif found.Gross and Setback.IsSpent(watch.Setback, now) then
			Notices.TellSpent(player)
		end
	end
end

----------------------------------------------------------------------------------------- looking

--- What the player's character may need to be excused with. Made once per character.
local function createLook(player: Player, feet: Floors.Feet): Model.Look
	return {
		GetHold = function()
			local parts = Characters.Get(player)
			return if parts then Floors.GetHold(feet, parts.Humanoid, parts.Root, os.clock()) else nil
		end,
		GetPush = function()
			local push = Contacts.Find(bodies, player, os.clock())
			if push and push.By then
				report(push.By, {
					Check = "Fling",
					Strength = 1,
					Numbers = { push.Spin },
					At = os.clock(),
					Gross = true,
				})
			end
			if not push then
				return nil, nil
			end
			return push.Kind, push.IsThrown
		end,
	}
end

local function forgetBody(watch: Watch)
	local body = watch.Body
	if body then
		if body.Changed then
			body.Changed:Disconnect()
		end
		Movers.Stop(body.Movers)
		watch.Body = nil
		bodies[watch.Player] = nil
	end
	Setback.Release(watch.Setback)
	Setback.Reset(watch.Setback)
	table.clear(watch.Incidents)
end

local looks: { [Player]: Model.Look } = {}

local function createBody(watch: Watch, parts: Characters.Parts, now: number): Body
	local player, root = watch.Player, parts.Root
	local position = root.Position
	local feet = Floors.new(player, parts.Character, root, now)
	local body: Body = {
		Character = parts.Character,
		Root = root,
		Parts = parts,
		State = Model.new(now, position.X, position.Y, position.Z, true),
		Feet = feet,
		Walls = Walls.new(parts.Character, root),
		History = History.new(),
		Position = position,
		HeardWalking = 0,
		Written = nil :: Vector3?,
		Movers = Movers.new(parts.Character, root),
		Controller = nil :: ControllerManager?,
		ControllerAt = -math.huge,
		JumpedAt = -math.huge,
		Vehicle = { Way = 0, Seconds = 0 },
	}
	-- Said to fire for what scripts on the server do, and not for what the player's device does.
	body.Changed = root:GetPropertyChangedSignal("CFrame"):Connect(function()
		body.Written = root.Position
	end)
	looks[player] = createLook(player, feet)
	bodies[player] = Contacts.new(parts.Character, position)
	watch.Body = body
	return body
end

--- Whether what was heard is the teleport that is known already. When it is, the server does hear of them.
local function isKnownTeleport(state: Model.State, written: Vector3): boolean
	local arrival = state.Arrival
	if not arrival then
		return false
	end
	local to = Vector3.new(arrival.ToX, arrival.ToY, arrival.ToZ)
	if not ((written - to).Magnitude <= Model.ARRIVED) then
		return false
	end
	local from = Vector3.new(arrival.FromX, arrival.FromY, arrival.FromZ)
	if hearsTeleports == nil and (to - from).Magnitude > HEARD_STUDS then
		hearsTeleports = true
	end
	return true
end

--- Deals with where scripts on the server have put someone, as announced or as heard.
local function noteTeleports(watch: Watch, body: Body, position: Vector3, now: number)
	local player, state = watch.Player, body.State
	local jump = (position - body.Position).Magnitude
	local written = body.Written
	body.Written = nil

	-- The first position that is seen there can be a while after they arrived, and they went on meanwhile.
	local gone = math.min(state.Limit, MAX_ARRIVING_SPEED) * (now - state.At)
	local to = Allowances.TakeMove(player, position, Model.ARRIVED + gone, now, ARRIVING_DROP, body.Position)
	if to then
		Walls.Drop(body.Walls)
		Model.Arrive(state, to.X, to.Y, to.Z, followSeconds(player), false)
		if written then
			isKnownTeleport(state, written)
		end
		return
	end
	if not written or hearsTeleports == false or isKnownTeleport(state, written) then
		body.HeardWalking = 0
		return
	end
	local isWalking = jump <= math.max(1, 1.5 * state.Limit * (now - state.At))
	if isWalking and jump > 0.05 and state.Limit < math.huge then
		body.HeardWalking += 1
		if body.HeardWalking >= HEARD_WALKING then
			-- It fires for someone whom nobody moved.
			hearsTeleports = false
			Calibration.KeepOnWatch("Teleport", "The server can't tell teleports by scripts from others here")
		end
	else
		body.HeardWalking = 0
	end
	if not isWalking and (position - written).Magnitude <= Model.ARRIVED then
		Walls.Drop(body.Walls)
		Model.Arrive(state, position.X, position.Y, position.Z, followSeconds(player), false)
	end
end

--- How fast a seat may go, for someone who sits, or whom something else carries around. There is no limit for those whom
--- another player's device or the server drives around, since it isn't their doing.
local function getSeatSpeed(player: Player, body: Body, parts: Characters.Parts): number?
	local carrier: BasePart? = parts.Humanoid.SeatPart
	if not carrier then
		local root = parts.Root.AssemblyRootPart
		carrier = if root
				and root ~= parts.Root
				and not root:IsDescendantOf(body.Character)
			then root
			else nil
	end
	if not carrier then
		return nil
	end
	-- Raises for what is welded to something anchored.
	local ok, owner = pcall(carrier.GetNetworkOwner, carrier)
	if not ok or owner ~= player then
		return math.huge
	end
	local speed = shared.VehicleSpeed or Calibration.GetVehicleSpeed()
	shared.VehicleSpeed = speed
	return speed
end

--- What someone may do now: what Keystone lets them, and what the experience's scripts push them to.
local function getLimits(player: Player, push: Movers.Reading, now: number): Allowances.Merged
	local limits = Allowances.Get(player, now)
	local isFloating = push.FreeAir or shared.Gravity < WEIGHTLESS
	if push.Speed <= limits.Speed and (limits.FreeAir or not isFloating) then
		return limits
	end
	local merged = table.clone(limits)
	merged.Speed = math.max(limits.Speed, push.Speed)
	merged.FreeAir = limits.FreeAir or isFloating
	if isFloating then
		merged.Climb = nil
	end
	return merged
end

local function noteVehicle(watch: Watch, body: Body, way: number, dt: number)
	local vehicle = body.Vehicle
	vehicle.Way += way
	vehicle.Seconds += dt
	if vehicle.Seconds >= VEHICLE_SECONDS then
		Calibration.NoteVehicle(watch.Player, vehicle.Way / vehicle.Seconds)
		vehicle.Way, vehicle.Seconds = 0, 0
	end
end

--- Whether this sample is excused by a pause that isn't the player's doing. Nobody gets that for long, since
--- some of it might be.
local function isExcused(watch: Watch, now: number, dt: number): boolean
	watch.Excused = math.min(MAX_EXCUSED, watch.Excused + dt * MAX_EXCUSED / EXCUSED_BACK)
	local isPaused = watch.Player.GameplayPaused
	local cost = if isPaused and not watch.IsPaused then math.max(dt, MIN_PAUSE) else dt
	watch.IsPaused = isPaused
	if (now >= slowUntil and not isPaused) or watch.Excused < cost then
		return false
	end
	watch.Excused -= cost
	return true
end

local function readShared()
	local normal = Calibration.GetNormal()
	shared.Gravity = Workspace.Gravity
	shared.Factor = Calibration.GetFactor()
	shared.NormalSpeed, shared.NormalJump = normal.Speed or 0, normal.JumpHeight or 0
	shared.HasPads = Calibration.IsNormal("Rise")
	shared.ChecksWalls = Calibration.GetMode("Walls") ~= "off"
	shared.VehicleSpeed = nil
end

--- The parts of a player's character, as from Characters.Get. Those from last time are only looked up again when they
--- aren't in their place any more.
local function getParts(player: Player, body: Body?): Characters.Parts?
	if body then
		local parts, character = body.Parts, body.Character
		if
			player.Character == character
			and character.Parent
			and parts.Root.Parent == character
			and parts.Humanoid.Parent == character
		then
			return if parts.Humanoid.Health > 0 then parts else nil
		end
	end
	return Characters.Get(player)
end

--- What moves a character instead of its humanoid, if anything does.
local function getController(body: Body, now: number): ControllerManager?
	local controller = body.Controller
	if controller and controller.Parent == body.Character then
		return controller
	elseif controller or now - body.ControllerAt >= RARE_INTERVAL then
		body.ControllerAt = now
		body.Controller = body.Character:FindFirstChildOfClass("ControllerManager")
		return body.Controller
	end
	return nil
end

local function isWallTeacher(player: Player): boolean
	return Calibration.IsTeacher(player, "Walls")
end

--- Takes one sample of a player and judges it. After readShared.
local function look(watch: Watch, now: number)
	local player = watch.Player
	local old = watch.Body
	local parts = getParts(player, old)
	if not parts or (old and (old.Character ~= parts.Character or old.Root ~= parts.Root)) then
		forgetBody(watch)
		old = nil
	end
	if not parts then
		return
	end
	local root, humanoid = parts.Root, parts.Humanoid
	local position = root.Position
	local isValid = Model.IsValid(position.X, position.Y, position.Z)
	if not old and not isValid then
		return
	end
	local body = old or createBody(watch, parts, now)
	body.Parts = parts
	local state = body.State
	local dt = now - state.At
	Contacts.Read(bodies[player], root, position, now, state.Limit)
	if isValid then
		History.Add(body.History, now, position)
	end
	if dt <= 0 then
		return
	end

	-- Held, or in a scene that the experience plays.
	local isFixed = Setback.IsHeld(watch.Setback) or root.Anchored
	local excused = isExcused(watch, now, dt)
	-- By a script of the server or a command, which also happens to somebody whose device is asleep. The signal for it can
	-- come after the sample that shows it.
	local isMoved = (body.Written ~= nil and hearsTeleports ~= false) or Allowances.IsMoving(player, now)
	if watch.MovedAt and not isMoved then
		watch.ActiveAt = watch.MovedAt
	end
	watch.MovedAt = nil
	if isValid then
		noteTeleports(watch, body, position, now)
	end
	local controller = getController(body, now)
	local walkSpeed = math.max(humanoid.WalkSpeed, if controller then controller.BaseMoveSpeed else 0)
	local seatSpeed = getSeatSpeed(player, body, parts)
	local group = root.CollisionGroup
	Walls.SetGroup(body.Walls, group, now)
	Floors.SetGroup(body.Feet, group)
	local push = Movers.Read(body.Movers, now, shared.Gravity)
	local limits = getLimits(player, push, now)
	local floor: number?, carried, floorSpeed, isLoose = nil, Vector3.zero, 0, false
	if seatSpeed then
		-- Only their speed is looked at.
		Floors.Leave(body.Feet, position, now)
	else
		floor, carried, floorSpeed, isLoose =
			Floors.Read(body.Feet, humanoid, root, position, now, walkSpeed, limits.FreeAir)
	end

	local offset = position - body.Position
	local way = Vector3.new(offset.X, 0, offset.Z).Magnitude
	if isValid and seatSpeed then
		noteVehicle(watch, body, way, dt)
	elseif
		isValid
		and not isFixed
		-- Not what a floor did. It carries those who only stand on it, and it moves away below the character of a device
		-- that sleeps, which stays where it is.
		and way >= ACTIVE_STEP
		and Vector3.new(offset.X - carried.X, 0, offset.Z - carried.Z).Magnitude >= ACTIVE_STEP
	then
		watch.MovedAt = if isMoved then nil else now
		watch.Active += dt
		if watch.Active >= ACTIVE_REPORT then
			Calibration.NoteActive(player, watch.Active)
			watch.Active = 0
		end
	end

	local gravity = math.max(1, shared.Gravity - push.Lift)
	local jumpSpeed = if humanoid.UseJumpPower
		then humanoid.JumpPower
		else math.sqrt(2 * gravity * math.max(0, humanoid.JumpHeight))
	local still = state.Still
	sample.At = now
	sample.X, sample.Y, sample.Z = position.X, position.Y, position.Z
	sample.Floor, sample.FloorSpeed, sample.IsLoose = floor, floorSpeed, isLoose
	sample.CarriedX, sample.CarriedY, sample.CarriedZ = carried.X, carried.Y, carried.Z
	sample.WalkSpeed = walkSpeed
	sample.JumpSpeed = jumpSpeed
	sample.JumpHeight = math.max(jumpSpeed * jumpSpeed / (2 * gravity), shared.NormalJump)
	sample.Gravity = gravity
	sample.Factor, sample.NormalSpeed, sample.HasPads = shared.Factor, shared.NormalSpeed, shared.HasPads
	sample.Ping = player:GetNetworkPing()
	sample.Limits = limits
	sample.SeatSpeed = seatSpeed
	sample.Skip = excused or isFixed or isSimulated
	sample.KnowsTeleports = hearsTeleports == true
	-- What is done about a finding may not change these.
	local isSkipped, jumpHeight = sample.Skip, sample.JumpHeight
	local from = body.Position
	if isValid then
		body.Position = position
	end
	local wasArriving = state.Arrival ~= nil
	local found = Model.Step(state, sample, looks[player])
	if state.HasJumped then
		body.JumpedAt = now
	end

	-- A list of its own, since what is done about one can start over with the state.
	for _, entry in found do
		report(player, entry)
	end
	if watch.Body ~= body or not isValid or isSimulated then
		return
	end

	local pass = Walls.Settle(body.Walls, now)
	if pass and now >= state.StruckUntil then
		-- Nobody who was thrown through one chose the way.
		local isSoft = pass.IsAgain or now < state.ThrownUntil
		report(player, {
			Check = "Walls",
			Strength = if isSoft then Model.SOFT elseif pass.IsUnsure then 0.5 else 1,
			Numbers = { pass.Thickness },
			At = pass.At,
			Gross = true,
			IsSoft = isSoft,
		})
	end
	if
		shared.ChecksWalls
		and not isSkipped
		and not seatSpeed
		and not limits.Walls
		and not wasArriving
		and not state.Arrival
		and not state.IsExcused
		and state.Limit < math.huge
		and now >= state.SpawnUntil
		and now >= state.StruckUntil
	then
		local seconds = dt + still
		wayGone.From, wayGone.To, wayGone.At = from, position, now
		wayGone.Reach = state.Limit * (seconds + state.Burst) + 2
		wayGone.JumpHeight = jumpHeight
		-- What was held back by a pause arrives at once, and what comes later is as usual.
		wayGone.IsUnsure = now - state.PausedAt <= state.Burst
		Walls.Check(body.Walls, player, wayGone, isWallTeacher)
	end

	if not isSkipped and not seatSpeed and not limits.Any and Model.IsCalm(state) then
		Setback.Note(watch.Setback, parts, Floors.GetPart(body.Feet), now)
	end
end

----------------------------------------------------------------------------------------- for others

local function countTimes(count: number): string
	return if count == 1 then "once" else `{count} times`
end

--- Where the player's root was, up to 1.5 seconds ago. Nil when they had no character then.
function Movement.PositionAt(player: Player, ago: number): Vector3?
	local parts = Characters.Get(player)
	local watch = watches[player]
	local body = watch and watch.Body
	if ago <= 0 or not body or (parts and parts.Character ~= body.Character) then
		return if parts then parts.Root.Position else nil
	end
	return History.Get(body.History, os.clock() - ago)
end

--- Whether a player was somewhere else at once a moment ago, or is right now, without a script on the server having done
--- it. Where they are says nothing then. Only known where the server hears of teleports.
function Movement.HasBlinked(player: Player): boolean
	local watch = watches[player]
	local body = watch and watch.Body
	if not body or hearsTeleports ~= true or isSimulated then
		return false
	end
	local now = os.clock()
	if now - body.JumpedAt <= BLINK then
		return true
	end
	-- What the next sample will find.
	local state = body.State
	local span = now - state.At + state.Burst
	return not body.Written
		and state.Arrival == nil
		and state.At >= state.SpawnUntil
		and not body.Root.Anchored
		and not Allowances.IsMoving(player, now)
		and (body.Root.Position - body.Position).Magnitude > Model.GetJump(state, span)
		and not Allowances.FindStep(
			player,
			body.Position,
			body.Root.Position,
			Model.ARRIVED + math.min(state.Limit, MAX_ARRIVING_SPEED) * span,
			now,
			ARRIVING_DROP
		)
end

--- Whether the server can tell what its scripts do to somebody's character from what their device does.
function Movement.HearsScripts(): boolean
	return hearsTeleports ~= false
end

--- Whether a player is on foot and changing position by themselves, so that somebody is playing.
function Movement.IsActive(player: Player): boolean
	local watch = watches[player]
	return watch ~= nil and watch.Body ~= nil and os.clock() - watch.ActiveAt <= ACTIVE_SECONDS
end

--- Lines for ;why, in Keystone's words: what the player may do right now and why, and what was dismissed.
function Movement.Describe(player: Player): { string }
	local now = os.clock()
	local lines = {}
	if isSimulated then
		table.insert(lines, "Roblox simulates movement on the server here, so it isn't checked.")
	end
	for _, line in Allowances.Describe(player, now) do
		table.insert(lines, line)
	end
	local watch = watches[player]
	if not watch then
		return lines
	end
	local body = watch.Body
	if body then
		local dismissed = body.State.Dismissed
		if dismissed.Thrown > 0 then
			table.insert(lines, `Thrown or launched {countTimes(dismissed.Thrown)}, which doesn't count.`)
		end
		if dismissed.Struck > 0 then
			table.insert(
				lines,
				`Pushed by something else {countTimes(dismissed.Struck)}, which doesn't count.`
			)
		end
	end
	local backs, holds = Setback.Count(watch.Setback, now)
	if backs + holds > 0 then
		table.insert(lines, `In the last 5 minutes: put back {countTimes(backs)}, held {countTimes(holds)}.`)
	end
	if watch.Setback.Hold then
		table.insert(lines, "Held in place right now.")
	end
	return lines
end

--- Starts taking samples.
function Movement.Start()
	isSimulated = Flight.IsServerAuthority()
	if isSimulated then
		for _, check in SIMULATED do
			Calibration.KeepOnWatch(check, "Roblox simulates movement on the server here")
		end
	end

	local random = Random.new()
	local function onPlayer(player: Player)
		if watches[player] then
			return
		end
		local now = os.clock()
		local watch: Watch = {
			Player = player,
			-- So that not everyone is looked at in the same frame.
			Next = now + random:NextNumber() * INTERVAL,
			Setback = Setback.new(player),
			Incidents = {},
			Excused = MAX_EXCUSED,
			IsPaused = false,
			Active = 0,
			ActiveAt = -math.huge,
		}
		watches[player] = watch
		table.insert(order, watch)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local watch = watches[player]
		if watch then
			forgetBody(watch)
			watches[player] = nil
			table.remove(order, table.find(order, watch))
		end
		looks[player] = nil
	end)

	local frames: { number } = {}
	local usual = 1 / 60
	local previous = 0
	local spent, windowFrames, windowStart = 0, 0, os.clock()
	RunService.Heartbeat:Connect(function(delta: number)
		local now = os.clock()
		if delta > math.max(SLOW_FRAME * usual, SLOW_FRAME_SECONDS) then
			slowUntil = now + SLOW_FRAME_TAIL
		end
		table.insert(frames, delta)
		if #frames >= FRAMES then
			table.sort(frames)
			usual = frames[#frames // 2]
			table.clear(frames)
		end

		-- No more than so many at once. After a pause everyone is due in the same frame, and without this they would be from
		-- then on. Whoever has to wait is the first in the next frame. When several frames in a row are long the server
		-- is slow, and everyone needs their turn as often as before.
		local left = math.ceil(#order * math.min(delta, math.max(2 * usual, previous)) / interval) + 1
		previous = delta
		local isRead = false
		for _ = 1, #order do
			-- Somebody may have left since the last step.
			turn = if turn < #order then turn + 1 else 1
			local watch = order[turn]
			if watch and now >= watch.Next then
				if not isRead then
					isRead = true
					readShared()
				end
				-- First, so that an error with one player doesn't keep the others from their turn.
				watch.Next = math.max(watch.Next + interval, now + interval / 2)
				look(watch, now)
				left -= 1
				if left <= 0 then
					break
				end
			end
		end

		spent += os.clock() - now
		windowFrames += 1
		if now - windowStart >= BUDGET_WINDOW then
			local average = spent / windowFrames
			if average > BUDGET then
				interval = SLOW_INTERVAL
			elseif average < BUDGET / 3 then
				interval = INTERVAL
			end
			spent, windowFrames, windowStart = 0, 0, now
		end
	end)
end

return Movement
