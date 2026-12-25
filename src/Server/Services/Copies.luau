--!strict
--[[
	The dancing copies of ;clone and the bots of ;bot, for everything that hits, holds or throws people: tools find them here,
	and can do to them what they do to somebody. The NPCs of the experience are never in here, however much they look like one.

		local copy, along = Copies.Find(from, direction, 100, 2)
		Copies.Hurt(copy, 50, Vector3.new(0, 30, 40))
		local release = Copies.Hold(copy, false, function() ... end)

	While it stands it is anchored and costs nothing. It never collides with anything, wherever it is, and rays don't hit it. So it
	can't lock anybody in, push them or stop a shot of the experience, and Find works out where it is instead. When it flies,
	the server moves it along a way that it checks for walls and ground, with constraints, so that devices see it move
	smoothly. Only what is left of one that fell apart lies in the map as loose parts, for a moment.

	Whoever was copied doesn't notice any of it. When one ends is up to whoever made it, see Services/Clones and Services/Bots,
	and it can end in whatever state it is. Bots are also moved by theirs, with Walk, while nothing else does.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Blast = require(script.Parent.Blast)
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Readings = require(script.Parent.Readings)

--- What it does: it dances or walks, somebody holds it, it flies or slides, it lies there, it gets up, or it fell apart.
type State = "stands" | "held" | "flies" | "lies" | "rises" | "broken"

--- Somebody's copy. Only Parts, Name and Level are for others.
export type Copy = {
	Parts: Characters.Parts,
	--- Such as "Bob's clone".
	Name: string,
	--- Level of whoever made it, at that time.
	Level: number,
	Track: AnimationTrack,
	Scale: number,
	--- Studs from its middle to the ground while it stands.
	Foot: number,
	State: State,
	--- When that began.
	Since: number,
	--- Everything of it that could collide.
	Pieces: { BasePart },
	--- What tells its holder that it is gone or free.
	OnFree: (() -> ())?,
	--- What moves it while it flies, and what both are in. The experience may destroy any of it.
	Holder: Attachment?,
	Pull: AlignPosition?,
	Turn: AlignOrientation?,
	--- Where its middle is, which way it faces, as the angle around Y, and how far it leans back, in radians.
	Place: Vector3,
	Facing: number,
	Lean: number,
	Speed: Vector3,
	Spin: number,
	--- How far it leans once it lies, which is decided when it comes down, and how far it did when it began to get up.
	Lying: number?,
	Leant: number,
	--- The way that it turns to, and until when nothing pulls it down, as with people who are pushed.
	Towards: number,
	RisesUntil: number,
	--- Takes it away for good.
	OnEnd: () -> (),
	IsGone: boolean,
}

local Copies = {
	--- Studs around the middle of a body, from head to foot, that count as a hit.
	BODY = 1.3,
}

--- Half of how long that middle is.
local HALF = 1.8
--- Studs that it needs in front of a wall, and from its middle to the ground while it lies.
local ROOM, LYING = 1.2, 0.6
--- Something steeper is a wall.
local STEEP = 0.5
--- What is left of its speed after a wall and after the ground.
local OFF_WALL, OFF_GROUND = 0.35, 0.28
--- Studs per second at which it bounces off the ground, falls over although it came down upright, is thrown at least to turn
--- over, and has stopped.
local BOUNCES, HARD, TURNS_OVER, STOPPED = 32, 60, 18, 2
--- Studs per second that it loses while it slides, in a second.
local FRICTION = 55
--- Radians per second that it turns over, and that it leans to where it should be, and how fast it turns to its way.
local SPIN, LEANS, TURNS = 5.5, 9, 10
--- Seconds that it lies, and that getting up takes.
local LIES, RISES = 0.5, 0.55
--- The least gravity for it, seconds after which it doesn't come down any more, and studs over the depth in which Roblox
--- destroys everything.
local LEAST_GRAVITY, LONGEST, DEPTH = 25, 12, 25
--- The fastest that it is let go of.
local LOOSE = 40
--- Studs over the ground from which it is put down on it when it is frozen, as with people.
local JUMP = 9
--- Seconds that its parts lie around, and in which they fade after that.
local PARTS, FADES, FADE_STEPS = 2.4, 0.7, 7
--- How fast the parts fly off to the sides and up.
local SCATTER, SCATTER_UP = 14, 16
--- What they are made of then: as light as something can be.
local LIGHT = PhysicalProperties.new(0.01, 0.5, 0.2)
--- Studs below it in which there is ground, unless it was carried through that.
local DEEP = 2000
--- How fast it dances while it flies, which looks like it flails.
local FLAILS = 1.7

local LEVEL = Vector3.new(1, 0, 1)

local all: { Copy } = {}
local stepping: RBXScriptConnection? = nil
local random = Random.new()

------------------------------------------------------------------------------------- how it stands

local function below(place: Vector3, studs: number): RaycastResult?
	return Workspace:Raycast(place, Vector3.new(0, -studs, 0), Readings.SolidParams())
end

local function setState(copy: Copy, state: State)
	copy.State, copy.Since = state, os.clock()
end

--- Studs from its middle to the ground, however far it leans.
local function footOf(copy: Copy): number
	local lying = LYING * copy.Scale
	return lying + (copy.Foot - lying) * math.abs(math.cos(copy.Lean))
end

--- Which way its root faces, without up and down.
local function facingOf(root: BasePart): Vector3
	-- While it lies its face looks up or down, and its head shows the way.
	local look = root.CFrame.LookVector * LEVEL
	if look.Magnitude < 0.3 then
		look = root.CFrame.UpVector * LEVEL * -math.sign(root.CFrame.LookVector.Y)
	end
	return if look.Magnitude > 0.01 then look.Unit else -Vector3.zAxis
end

--- The angle around Y at which something looks that way.
local function angleOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

local function dropConstraints(copy: Copy)
	if copy.Holder then
		copy.Holder:Destroy()
	end
	copy.Holder, copy.Pull, copy.Turn = nil, nil, nil
end

--- Anchors it upright with its middle at a place.
local function plant(copy: Copy, place: Vector3)
	local root = copy.Parts.Root
	dropConstraints(copy)
	root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
	root.Anchored = true
	local model = copy.Parts.Character
	model:PivotTo(
		CFrame.new(place) * CFrame.Angles(0, copy.Facing, 0) * root.CFrame:ToObjectSpace(model:GetPivot())
	)
end

--- Gives it what moves it, from where it is now.
local function attach(copy: Copy)
	local root = copy.Parts.Root
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneCopy")
	local pull = Instance.new("AlignPosition")
	pull.Mode = Enum.PositionAlignmentMode.OneAttachment
	pull.Attachment0 = attachment
	pull.RigidityEnabled = true
	pull.Position = root.Position
	pull.Parent = attachment
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.RigidityEnabled = true
	turn.CFrame = root.CFrame.Rotation
	turn.Parent = attachment
	attachment.Parent = root
	copy.Holder, copy.Pull, copy.Turn = attachment, pull, turn
end

--- Roblox lets characters collide by itself, before every step of the physics.
local function touchNothing(copy: Copy)
	for _, piece in copy.Pieces do
		if piece.CanCollide then
			piece.CanCollide = false
		end
	end
end

--- Lets something move it. It goes on not touching anything.
local function loosen(copy: Copy)
	local root = copy.Parts.Root
	if root.Anchored then
		root.Anchored = false
		-- No device may move it another way.
		if root:CanSetNetworkOwnership() then
			root:SetNetworkOwner(nil)
		end
	end
end

------------------------------------------------------------------------------------- how it flies

--- Moves it one step along its way, in front of walls and over the ground.
local function fly(copy: Copy, now: number, delta: number)
	local params = Readings.SolidParams()
	local isPushed = now < copy.RisesUntil
	if not isPushed then
		copy.Speed -= Vector3.new(0, math.max(Workspace.Gravity, LEAST_GRAVITY) * delta, 0)
	end
	if copy.Lying then
		copy.Lean += math.clamp(copy.Lying - copy.Lean, -LEANS * delta, LEANS * delta)
	else
		copy.Lean += copy.Spin * delta
	end
	local left = (copy.Towards - copy.Facing + math.pi) % (2 * math.pi) - math.pi
	copy.Facing += left * math.min(delta * TURNS, 1)
	local room = ROOM * copy.Scale

	local aside = copy.Speed * LEVEL * delta
	--- Where its middle would get into a slope.
	local slope: Vector3? = nil
	if aside.Magnitude > 1e-4 then
		local wall = Workspace:Raycast(copy.Place, aside + aside.Unit * room, params)
		if wall and wall.Normal.Y < STEEP then
			local normal = wall.Normal * LEVEL
			normal = if normal.Magnitude > 0.01 then normal.Unit else -aside.Unit
			local into = math.min(copy.Speed:Dot(normal), 0)
			copy.Speed -= normal * into * (1 + OFF_WALL)
			aside = Vector3.zero
		elseif wall and wall.Distance <= aside.Magnitude then
			slope, aside = wall.Position, aside.Unit * wall.Distance
		end
	end
	local rise = copy.Speed.Y * delta
	if rise > 0 and Workspace:Raycast(copy.Place, Vector3.new(0, rise + room, 0), params) then
		copy.Speed, rise = copy.Speed * LEVEL, 0
	end
	local place, foot = copy.Place + aside, footOf(copy)
	local hit = if rise <= 0 and not slope then below(place, foot - rise) else nil
	local ground = slope or if hit then hit.Position else nil
	copy.Place = place + Vector3.new(0, rise, 0)
	if not ground then
		if
			now - copy.Since > LONGEST
			or copy.Place.Y < Workspace.FallenPartsDestroyHeight + DEPTH
			or not copy.Parts.Root:IsDescendantOf(Workspace)
		then
			copy.OnEnd()
		end
		return
	end

	-- It came down.
	copy.Place = Vector3.new(place.X, ground.Y + foot, place.Z)
	local impact, slide = -copy.Speed.Y, copy.Speed * LEVEL
	if not copy.Lying and copy.Spin == 0 and impact < HARD then
		plant(copy, copy.Place)
		copy.Track:AdjustSpeed(1)
		setState(copy, "stands")
		return
	end
	-- Onto its back or its face, whichever is nearer.
	local lying = copy.Lying or math.pi / 2 + math.round((copy.Lean - math.pi / 2) / math.pi) * math.pi
	copy.Lying = lying
	if impact > BOUNCES then
		copy.Speed = slide * 0.7 + Vector3.new(0, impact * OFF_GROUND, 0)
		return
	end
	local speed = math.max(slide.Magnitude - FRICTION * delta, 0)
	copy.Speed = if speed > 0 then slide.Unit * speed else Vector3.zero
	if speed < STOPPED and math.abs(lying - copy.Lean) < 0.05 then
		copy.Track:AdjustSpeed(0)
		setState(copy, "lies")
	end
end

--- Gets it up, from its back or its face.
local function rise(copy: Copy, now: number)
	local ground = copy.Place.Y - footOf(copy)
	-- The nearest way to stand upright, slowly at first and in the end.
	local upright = math.round(copy.Leant / (2 * math.pi)) * 2 * math.pi
	local share = math.clamp((now - copy.Since) / RISES, 0, 1)
	copy.Lean = copy.Leant + (upright - copy.Leant) * share * share * (3 - 2 * share)
	copy.Place = Vector3.new(copy.Place.X, ground + footOf(copy), copy.Place.Z)
	if share == 1 then
		plant(copy, copy.Place)
		copy.Track:AdjustSpeed(1)
		setState(copy, "stands")
	end
end

local function step(delta: number)
	local now = os.clock()
	local isBusy = false
	for _, copy in table.clone(all) do
		if copy.IsGone or copy.State == "stands" or copy.State == "broken" or copy.Parts.Root.Anchored then
			continue
		end
		isBusy = true
		touchNothing(copy)
		if copy.State == "flies" then
			fly(copy, now, delta)
		elseif copy.State == "lies" and now - copy.Since > LIES then
			copy.Leant = copy.Lean
			setState(copy, "rises")
		elseif copy.State == "rises" then
			rise(copy, now)
		end
		local pull, turn = copy.Pull, copy.Turn
		if pull and turn and not copy.IsGone then
			pull.Position = copy.Place
			turn.CFrame = CFrame.Angles(0, copy.Facing, 0) * CFrame.Angles(copy.Lean, 0, 0)
		end
	end
	if not isBusy and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end
local function run()
	stepping = stepping or RunService.PreSimulation:Connect(step)
end

--- Sends it off from where it is, or from another place if it has to be put there first.
local function launch(copy: Copy, speed: Vector3, spin: number, pushedFor: number, from: Vector3?)
	local root = copy.Parts.Root
	loosen(copy)
	if not copy.Pull then
		attach(copy)
		copy.Place, copy.Facing, copy.Lean = from or root.Position, angleOf(facingOf(root)), 0
	end
	copy.Speed, copy.Spin, copy.Lying = speed, spin, nil
	copy.Towards = copy.Facing
	copy.RisesUntil = os.clock() + pushedFor
	copy.Track:AdjustSpeed(FLAILS)
	setState(copy, "flies")
	run()
end

------------------------------------------------------------------------------------- how it ends

--- Whoever holds it doesn't any more.
local function free(copy: Copy)
	local onFree = copy.OnFree
	copy.OnFree = nil
	if onFree then
		onFree()
	end
end

--- Lets it fall into its parts, which fade a moment later. They weigh next to nothing, so they push nobody.
local function fallApart(copy: Copy, speed: Vector3)
	setState(copy, "broken")
	free(copy)
	dropConstraints(copy)
	copy.Track:Stop(0)
	local model, root = copy.Parts.Character, copy.Parts.Root
	root.Anchored = true
	for _, joint in model:GetDescendants() do
		if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") or joint:IsA("BallSocketConstraint") then
			joint:Destroy()
		end
	end
	for _, piece in copy.Pieces do
		piece.CustomPhysicalProperties = LIGHT
	end
	for _, part in model:GetChildren() do
		if not part:IsA("BasePart") or part == root then
			continue
		end
		part.CanCollide = true
		if part:CanSetNetworkOwnership() then
			part:SetNetworkOwner(nil)
		end
		local way = random:NextUnitVector()
		part.AssemblyLinearVelocity = speed
			+ way * LEVEL * SCATTER
			+ Vector3.new(0, random:NextNumber(0.4, 1) * SCATTER_UP, 0)
		part.AssemblyAngularVelocity = random:NextUnitVector() * random:NextNumber(4, 14)
	end
	task.delay(PARTS, function()
		for index = 1, FADE_STEPS do
			if copy.IsGone then
				return
			end
			for _, instance in model:GetDescendants() do
				if (instance:IsA("BasePart") or instance:IsA("Decal")) and instance.Transparency < 1 then
					-- The same share of what is left of it each time, and all of it in the end.
					instance.Transparency += (1 - instance.Transparency) / (FADE_STEPS + 1 - index)
				end
			end
			task.wait(FADES / FADE_STEPS)
		end
		if not copy.IsGone then
			copy.OnEnd()
		end
	end)
end

------------------------------------------------------------------------------------- for others

--- Makes a body that looks like somebody and that nothing of the experience can touch or mistake for them. It isn't in the
--- world yet, and its root is anchored. Read gets every script of it before that is destroyed, for what is in there. Yields.
function Copies.Build(parts: Characters.Parts, read: ((container: Instance) -> ())?): Characters.Parts?
	local scale = parts.Character:GetScale()
	local ok, result = pcall(function()
		local description = parts.Humanoid:GetAppliedDescription()
		return Players:CreateHumanoidModelFromDescriptionAsync(description, parts.Humanoid.RigType)
	end)
	if not ok then
		warn(`[Keystone] Could not copy an avatar: {result}`)
		return nil
	end
	local model: Model = result
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end

	model.Name = Disguise.Get("KeystoneCopy")
	for _, instance in model:GetDescendants() do
		if instance:IsA("LuaSourceContainer") then
			if read then
				read(instance)
			end
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
		end
	end
	root.Anchored = true
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	-- It never walks by itself, and must not try to stand up while something of Keystone moves it.
	humanoid.EvaluateStateMachine = false
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
	return { Character = model, Humanoid = humanoid, Root = root }
end

--- Takes on a copy that stands in the world, whose root is anchored. OnEnd is called when it has fallen apart or off the map,
--- and has to end up in what this returns first, which destroys it. The second is the copy.
function Copies.Add(
	parts: Characters.Parts,
	name: string,
	level: number,
	track: AnimationTrack,
	onEnd: () -> ()
): (() -> (), Copy)
	local pieces: { BasePart } = {}
	for _, instance in parts.Character:GetDescendants() do
		if instance:IsA("BasePart") then
			table.insert(pieces, instance)
		end
	end
	local copy: Copy = {
		Parts = parts,
		Name = name,
		Level = level,
		Track = track,
		Scale = parts.Character:GetScale(),
		Foot = Readings.StandingHeight(parts),
		State = "stands",
		Since = os.clock(),
		Pieces = pieces,
		Place = parts.Root.Position,
		Facing = 0,
		Lean = 0,
		Speed = Vector3.zero,
		Spin = 0,
		Leant = 0,
		Towards = 0,
		RisesUntil = 0,
		OnEnd = onEnd,
		IsGone = false,
	}
	table.insert(all, copy)
	return function()
		if copy.IsGone then
			return
		end
		copy.IsGone = true
		table.remove(all, table.find(all, copy))
		free(copy)
		parts.Character:Destroy()
	end,
		copy
end

--- Whether it is there and in one piece.
function Copies.IsThere(copy: Copy): boolean
	return not copy.IsGone and copy.State ~= "broken" and copy.Parts.Root:IsDescendantOf(Workspace)
end

--- Whether somebody holds it, such as a gravity gun or the ice of a freeze ray.
function Copies.IsHeld(copy: Copy): boolean
	return copy.State == "held"
end

--- Whether it stands there and dances, or walks.
function Copies.Stands(copy: Copy): boolean
	return copy.State == "stands"
end

--- All of them that are there and in one piece.
function Copies.GetAll(): { Copy }
	local there = {}
	for _, copy in all do
		if Copies.IsThere(copy) then
			table.insert(there, copy)
		end
	end
	return there
end

--- The first one on a way of so many studs, within some studs next to it, and how far along it is. With Copies.BODY it is
--- one that is really hit. Without one it returns the length.
function Copies.Find(from: Vector3, direction: Vector3, length: number, reach: number): (Copy?, number)
	local found: Copy? = nil
	local first = length
	for _, copy in Copies.GetAll() do
		-- Where the way comes closest to the middle of the body, from head to foot.
		local frame, half = copy.Parts.Root.CFrame, HALF * copy.Scale
		local up, offset = frame.UpVector, from - frame.Position
		local tilt, ahead = direction:Dot(up), direction:Dot(offset)
		local flat = 1 - tilt * tilt
		local at = if flat > 1e-4 then (up:Dot(offset) - tilt * ahead) / flat else 0
		at = math.clamp(at, -half, half)
		local along = at * tilt - ahead
		local aside = (offset + direction * along - up * at).Magnitude
		if along > 0 and along <= first and aside <= reach * math.max(copy.Scale, 1) then
			found, first = copy, along
		end
	end
	return found, first
end

--- A place for its middle that doesn't put its feet into the ground.
function Copies.OverGround(copy: Copy, place: Vector3): Vector3
	local ground = below(place, copy.Foot)
	return if ground then Vector3.new(place.X, ground.Position.Y + copy.Foot, place.Z) else place
end

--- Moves one that stands a small step on: where its middle is and which way it faces then, as the angle around Y. For whoever
--- lets it walk, before every step of the physics and with a way that they have checked. Returns false when something else
--- has it, such as a gravity gun or a push.
function Copies.Walk(copy: Copy, place: Vector3, facing: number): boolean
	if not Copies.IsThere(copy) or copy.State ~= "stands" then
		return false
	end
	if not copy.Pull then
		loosen(copy)
		attach(copy)
	end
	touchNothing(copy)
	copy.Place, copy.Facing, copy.Lean = place, facing, 0
	(copy.Pull :: AlignPosition).Position = place;
	(copy.Turn :: AlignOrientation).CFrame = CFrame.Angles(0, facing, 0)
	return true
end

--- Anchors one that walked where it is, so that it costs nothing until it walks on.
function Copies.Rest(copy: Copy)
	if copy.Pull and copy.State == "stands" and Copies.IsThere(copy) then
		plant(copy, copy.Place)
	end
end

--- Throws it at so many studs per second. It turns over, lands, and gets up again. Returns false when somebody holds it.
function Copies.Push(copy: Copy, speed: Vector3): boolean
	if not Copies.IsThere(copy) or copy.State == "held" then
		return false
	end
	-- Backwards when it is pushed from ahead, and over its face from behind.
	local back = facingOf(copy.Parts.Root):Dot(speed) <= 0
	local spin = if speed.Magnitude < TURNS_OVER then 0 elseif back then SPIN else -SPIN
	launch(copy, speed, spin, Blast.SECONDS)
	-- It turns to the side that it flies to, so that it doesn't roll sideways.
	local flat = speed * LEVEL
	if flat.Magnitude > 1 then
		copy.Towards = angleOf(if back then -flat else flat)
	end
	return true
end

--- Takes some of its health, and throws it at a speed if there is one. Without any left it falls apart.
function Copies.Hurt(copy: Copy, damage: number, speed: Vector3?)
	if not Copies.IsThere(copy) then
		return
	end
	local humanoid = copy.Parts.Humanoid
	humanoid.Health = math.max(humanoid.Health - damage, 0)
	if humanoid.Health <= 0 then
		fallApart(copy, speed or Vector3.zero)
	elseif speed then
		Copies.Push(copy, speed)
	end
end

--- Where it can be let go of, for somebody who sees it from a place. Nothing stopped it on the way there, so it may be in the
--- ground or below it. Then it is put back in front of what is between them.
local function clearPlace(copy: Copy, eyes: Vector3): Vector3
	local place = copy.Parts.Root.Position
	if below(place, DEEP) then
		return place
	end
	local way = place - eyes
	local hit = Workspace:Raycast(eyes, way, Readings.SolidParams())
	if not hit then
		return place
	end
	return Copies.OverGround(copy, hit.Position - way.Unit * math.min(ROOM * copy.Scale, hit.Distance))
end

--- Holds it: in one place on the ground, or loose for something that moves it. Nothing else can until it is released with what
--- this returns, which gets the eyes of whoever moved it. OnFree is called then, or when it is gone.
function Copies.Hold(copy: Copy, isLoose: boolean, onFree: () -> ()): (eyes: Vector3?) -> ()
	local root = copy.Parts.Root
	copy.Facing = angleOf(facingOf(root))
	copy.Lean = 0
	copy.OnFree = onFree
	if isLoose then
		dropConstraints(copy)
		loosen(copy)
		copy.Track:AdjustSpeed(FLAILS)
		run()
	else
		local ground = below(root.Position, copy.Foot + JUMP)
		plant(
			copy,
			if ground
				then Vector3.new(root.Position.X, ground.Position.Y + copy.Foot, root.Position.Z)
				else root.Position
		)
		copy.Track:AdjustSpeed(0)
	end
	setState(copy, "held")
	return function(eyes)
		if copy.OnFree ~= onFree then
			return
		end
		if isLoose or not below(root.Position, copy.Foot + 0.5) then
			local speed = root.AssemblyLinearVelocity
			local from = if eyes then clearPlace(copy, eyes) else nil
			launch(copy, if speed.Magnitude > LOOSE then speed.Unit * LOOSE else speed, 0, 0, from)
		else
			copy.Track:AdjustSpeed(1)
			setState(copy, "stands")
		end
		free(copy)
	end
end

return Copies
