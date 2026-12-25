--!nocheck
-- Characters, humanoids, tools, seats and animation tracks.
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector3, CFrame = Datatypes.Vector3, Datatypes.CFrame
local throw = Context.throw
local read, store, fire = Instances.read, Instances.store, Instances.fire
local State = Enum.HumanoidStateType

------------------------------------------------------------------------------------------ building a rig

-- Name, size, offset from the root part, and the part it is jointed to.
local R15 = {
	{ "LowerTorso", Vector3.new(2, 0.4, 1), Vector3.new(0, -0.8, 0), "HumanoidRootPart", "Root" },
	{ "UpperTorso", Vector3.new(2, 1.6, 1), Vector3.new(0, 0.2, 0), "LowerTorso", "Waist" },
	{ "Head", Vector3.new(1.2, 1.2, 1.2), Vector3.new(0, 1.6, 0), "UpperTorso", "Neck" },
	{ "LeftUpperArm", Vector3.new(1, 1.2, 1), Vector3.new(-1.5, 0.4, 0), "UpperTorso", "LeftShoulder" },
	{ "LeftLowerArm", Vector3.new(1, 1.05, 1), Vector3.new(-1.5, -0.4, 0), "LeftUpperArm", "LeftElbow" },
	{ "LeftHand", Vector3.new(1, 0.3, 1), Vector3.new(-1.5, -1, 0), "LeftLowerArm", "LeftWrist" },
	{ "RightUpperArm", Vector3.new(1, 1.2, 1), Vector3.new(1.5, 0.4, 0), "UpperTorso", "RightShoulder" },
	{ "RightLowerArm", Vector3.new(1, 1.05, 1), Vector3.new(1.5, -0.4, 0), "RightUpperArm", "RightElbow" },
	{ "RightHand", Vector3.new(1, 0.3, 1), Vector3.new(1.5, -1, 0), "RightLowerArm", "RightWrist" },
	{ "LeftUpperLeg", Vector3.new(1, 1.2, 1), Vector3.new(-0.5, -1.4, 0), "LowerTorso", "LeftHip" },
	{ "LeftLowerLeg", Vector3.new(1, 1.2, 1), Vector3.new(-0.5, -2.3, 0), "LeftUpperLeg", "LeftKnee" },
	{ "LeftFoot", Vector3.new(1, 0.3, 1), Vector3.new(-0.5, -2.85, 0), "LeftLowerLeg", "LeftAnkle" },
	{ "RightUpperLeg", Vector3.new(1, 1.2, 1), Vector3.new(0.5, -1.4, 0), "LowerTorso", "RightHip" },
	{ "RightLowerLeg", Vector3.new(1, 1.2, 1), Vector3.new(0.5, -2.3, 0), "RightUpperLeg", "RightKnee" },
	{ "RightFoot", Vector3.new(1, 0.3, 1), Vector3.new(0.5, -2.85, 0), "RightLowerLeg", "RightAnkle" },
}

local SCALES = { "BodyDepthScale", "BodyHeightScale", "BodyWidthScale", "HeadScale" }

--- Builds an R15-ish character model, not yet parented.
function World:buildCharacter(name, cframe, description)
	local model = Instances.build(self, "Model", { Name = name })
	local root = Instances.build(self, "Part", {
		Name = "HumanoidRootPart",
		Size = Vector3.new(2, 2, 1),
		Transparency = 1,
		CanCollide = false,
		CFrame = cframe,
	}, model)
	Instances.build(self, "Attachment", { Name = "RootAttachment" }, root)
	local parts = { HumanoidRootPart = root }
	for _, entry in R15 do
		local partName, size, offset, jointTo, joint = table.unpack(entry)
		local part = Instances.build(self, if partName == "Head" then "Part" else "MeshPart", {
			Name = partName,
			Size = size,
			CFrame = cframe * CFrame.new(offset),
			CanCollide = partName == "Head" or partName:find("Torso") ~= nil,
		}, model)
		parts[partName] = part
		if self.options.newJoints then
			-- What Roblox gives to avatars in new experiences. C0 can't be written there.
			local first =
				Instances.build(self, "Attachment", { Name = `{joint}RigAttachment` }, parts[jointTo])
			local second = Instances.build(self, "Attachment", { Name = `{joint}RigAttachment` }, part)
			Instances.build(self, "AnimationConstraint", {
				Name = joint,
				Attachment0 = first.proxy,
				Attachment1 = second.proxy,
			}, part)
		else
			Instances.build(self, "Motor6D", {
				Name = joint,
				Part0 = parts[jointTo].proxy,
				Part1 = part.proxy,
			}, part)
		end
	end
	Instances.build(self, "Decal", { Name = "face", Texture = "rbxasset://textures/face.png" }, parts.Head)
	Instances.build(self, "Attachment", { Name = "FaceCenterAttachment" }, parts.Head)
	Instances.build(self, "Attachment", { Name = "RightGripAttachment" }, parts.RightHand)
	model.props.PrimaryPart = parts.HumanoidRootPart.proxy

	local humanoid = Instances.build(self, "Humanoid", {
		RigType = Enum.HumanoidRigType.R15,
		DisplayName = "",
		HipHeight = 2,
	}, model)
	humanoid.state = State.Running
	Instances.build(self, "Animator", {}, humanoid)
	-- The engine sizes R15 bodies by these. Here they are only values.
	for _, scale in SCALES do
		Instances.build(self, "NumberValue", { Name = scale, Value = 1 }, humanoid)
	end
	local applied = Instances.create(self, "HumanoidDescription")
	if description then
		applied = Instances.clone(description, nil)
	end
	Instances.setParent(applied, humanoid)

	Instances.build(self, "BodyColors", { Name = "Body Colors" }, model)
	Instances.build(self, "Shirt", {}, model)
	Instances.build(self, "Pants", {}, model)
	local hat = Instances.build(self, "Accessory", { Name = "Hair" }, model)
	Instances.build(self, "Part", {
		Name = "Handle",
		Size = Vector3.new(1.2, 1, 1.2),
		CFrame = cframe * CFrame.new(0, 2.2, 0),
		CanCollide = false,
	}, hat)
	return model
end

local function humanoidOf(character)
	return character and Instances.childOfClass(character, "Humanoid")
end
local function rootOf(humanoid)
	return humanoid.parent and Instances.childNamed(humanoid.parent, "HumanoidRootPart")
end

------------------------------------------------------------------------------------------------ states

local function setState(record, state)
	local old = record.state or State.Running
	if old == State.Dead or old == state or (record.disabledStates or {})[state] then
		return
	end
	record.state = state
	fire(record, "StateChanged", nil, old, state)
end

local function die(record)
	if record.dead then
		return
	end
	record.dead = true
	setState(record, State.Dead)
	record.state = State.Dead
	Instances.set(record, "Health", 0)
	fire(record, "Died")
	if read(record, "BreakJointsOnDeath") and record.parent then
		local joints = {}
		Instances.descend(record.parent, function(child)
			if child.class.name == "Motor6D" then
				table.insert(joints, child)
			end
		end)
		for _, joint in joints do
			Instances.destroy(joint)
		end
	end
	record.world:characterDied(record.parent)
end

local function unseat(record)
	local seat = record.seat
	if not seat then
		return
	end
	record.seat = nil
	local weld = Instances.childNamed(seat, "SeatWeld")
	if weld then
		Instances.destroy(weld)
	end
	Instances.set(seat, "Occupant", nil)
	Instances.set(record, "SeatPart", nil)
	fire(record, "Seated", nil, false, nil)
end

Instances.define("setters", "Humanoid", {
	Health = function(record, value)
		if record.dead then
			value = 0
		end
		if value ~= value then
			value = 0
		end
		store(record, "Health", math.clamp(value, 0, read(record, "MaxHealth")))
	end,
	MaxHealth = function(record, value)
		store(record, "MaxHealth", value)
		if read(record, "Health") > value then
			store(record, "Health", math.max(0, value))
		end
	end,
	Sit = function(record, value)
		store(record, "Sit", value)
		if value then
			setState(record, State.Seated)
		else
			unseat(record)
			setState(record, State.Running)
		end
	end,
	Jump = function(record, value)
		if value then
			unseat(record)
			store(record, "Sit", false)
			setState(record, State.Jumping)
			fire(record, "Jumping", nil, true)
		end
	end,
	PlatformStand = function(record, value)
		store(record, "PlatformStand", value)
		setState(record, if value then State.PlatformStanding else State.Running)
	end,
	RootPart = function() end,
})
Instances.define("changed", "Humanoid", {
	Health = function(record, value, _, world)
		-- A client that lowers its own view of the health does not kill anyone.
		local side = Context.side
		if record.overlays and side and record.overlays[side] and record.overlays[side].Health then
			return
		end
		fire(record, "HealthChanged", nil, value)
		if value <= 0 and record.parent then
			die(record)
		end
		assert(world)
	end,
})
--- The names of the older joints, for reading only.
Instances.define("getters", "AnimationConstraint", {
	C0 = function(record)
		local first = read(record, "Attachment0")
		return if first then first.CFrame else CFrame.identity
	end,
	C1 = function(record)
		local second = read(record, "Attachment1")
		return if second then second.CFrame else CFrame.identity
	end,
	Part0 = function(record)
		local first = read(record, "Attachment0")
		return if first then first.Parent else nil
	end,
	Part1 = function(record)
		local second = read(record, "Attachment1")
		return if second then second.Parent else nil
	end,
})

Instances.define("getters", "Humanoid", {
	RootPart = function(record)
		local root = rootOf(record)
		return if root then root.proxy else nil
	end,
	Jump = function(record)
		return record.jumpHeld == true
	end,
	MoveDirection = function(record)
		return record.moveDirection or Vector3.zero
	end,
	FloorMaterial = function(record, world)
		local root = rootOf(record)
		if not root or not record.parent then
			return Enum.Material.Air
		end
		local params = Datatypes.RaycastParams.new()
		params.FilterDescendantsInstances = { record.parent.proxy }
		local down = Vector3.new(0, -(root.proxy.Size.Y / 2 + record.proxy.HipHeight + 1.5), 0)
		local hit = world:service("Workspace"):Raycast(root.proxy.Position, down, params)
		return if hit then hit.Material else Enum.Material.Air
	end,
	SeatPart = function(record)
		return if record.seat then record.seat.proxy else nil
	end,
	Torso = function(record)
		local root = rootOf(record)
		return if root then root.proxy else nil
	end,
})

local function toolsIn(character)
	local tools = {}
	for _, child in if character then character.children else {} do
		if Api.isA(child.class, "BackpackItem") then
			table.insert(tools, child)
		end
	end
	return tools
end

local function unequip(record, world)
	local player = world:playerOfCharacter(record.parent)
	local backpack = player and Instances.childOfClass(Instances.record(player), "Backpack")
	for _, tool in toolsIn(record.parent) do
		Instances.setParent(tool, backpack or world:serviceRecord("Workspace"))
	end
end

local function applyDescription(record, _, description)
	if description == nil then
		throw("Argument 1 missing or nil")
	elseif not record.world:inGame(record) then
		throw("Humanoid::ApplyDescription() can only be called when the Humanoid is in the DataModel")
	end
	record.world:async("Humanoid.ApplyDescriptionAsync")
	local old = Instances.childOfClass(record, "HumanoidDescription")
	if old then
		Instances.destroy(old)
	end
	local copy = Instances.clone(Instances.record(description), nil)
	copy.props.Name = "HumanoidDescription"
	Instances.setParent(copy, record)
	fire(record, "ApplyDescriptionFinished", nil, copy.proxy)
end

Instances.define("methods", "Humanoid", {
	TakeDamage = function(record, _, amount)
		if record.parent and Instances.childOfClass(record.parent, "ForceField") then
			return
		end
		Instances.setters.Humanoid.Health(record, read(record, "Health") - amount)
	end,
	ChangeState = function(record, _, state)
		if state == nil or state == State.None then
			return
		elseif state == State.Dead then
			die(record)
		else
			setState(record, state)
			record.state = if record.dead then State.Dead else state
		end
	end,
	GetState = function(record)
		return record.state or State.Running
	end,
	SetStateEnabled = function(record, _, state, enabled)
		record.disabledStates = record.disabledStates or {}
		record.disabledStates[state] = if enabled then nil else true
		fire(record, "StateEnabledChanged", nil, state, enabled)
	end,
	GetStateEnabled = function(record, _, state)
		return not (record.disabledStates or {})[state]
	end,
	EquipTool = function(record, world, tool)
		local target = Instances.record(tool)
		if not target or not Api.isA(target.class, "Tool") then
			throw("EquipTool: the argument is not a Tool")
		end
		unequip(record, world)
		Instances.setParent(target, record.parent)
	end,
	UnequipTools = unequip,
	Move = function(record, _, direction)
		record.moveDirection = if direction.Magnitude > 1 then direction.Unit else direction
	end,
	MoveTo = function(record, world, position, part)
		store(record, "WalkToPoint", position)
		store(record, "WalkToPart", part)
		record.moveTarget = { position = position, part = part, deadline = world.scheduler.now + 8 }
	end,
	LoadAnimation = function(record, world, animation)
		local animator = Instances.childOfClass(record, "Animator")
			or Instances.build(world, "Animator", {}, record)
		return animator.proxy:LoadAnimation(animation)
	end,
	GetPlayingAnimationTracks = function(record)
		local animator = Instances.childOfClass(record, "Animator")
		return if animator then animator.proxy:GetPlayingAnimationTracks() else {}
	end,
	ApplyDescription = applyDescription,
	ApplyDescriptionAsync = applyDescription,
	ApplyDescriptionReset = applyDescription,
	ApplyDescriptionResetAsync = applyDescription,
	GetAppliedDescription = function(record)
		local applied = Instances.childOfClass(record, "HumanoidDescription")
		return if applied
			then Instances.clone(applied, Context.side).proxy
			else Instances.create(record.world, "HumanoidDescription").proxy
	end,
	AddAccessory = function(record, _, accessory)
		Instances.setParent(Instances.record(accessory), record.parent)
	end,
	GetAccessories = function(record)
		local list = {}
		for _, child in record.parent.children do
			if Api.isA(child.class, "Accoutrement") then
				table.insert(list, child.proxy)
			end
		end
		return list
	end,
	RemoveAccessories = function(record)
		for _, child in table.clone(record.parent.children) do
			if Api.isA(child.class, "Accoutrement") then
				Instances.destroy(child)
			end
		end
	end,
	BuildRigFromAttachments = function() end,
	PlayEmote = function(record)
		record.world:async("Humanoid.PlayEmoteAsync")
		return true
	end,
	PlayEmoteAsync = function(record)
		record.world:async("Humanoid.PlayEmoteAsync")
		return true
	end,
	GetMoveVelocity = function(record)
		return Instances.get(record, "MoveDirection") * read(record, "WalkSpeed")
	end,
})
Instances.methods.Humanoid.takeDamage = Instances.methods.Humanoid.TakeDamage
Instances.methods.Humanoid.loadAnimation = Instances.methods.Humanoid.LoadAnimation
Instances.fires([[
	Humanoid.Died Humanoid.HealthChanged Humanoid.StateChanged Humanoid.StateEnabledChanged
	Humanoid.Seated Humanoid.Jumping Humanoid.MoveToFinished Humanoid.ApplyDescriptionFinished
	Humanoid.AnimationPlayed
]])

--- What removing a part of a living character does to it.
local function onRemoved(world, record)
	local class, name = record.class.name, record.props.Name
	if class == "Motor6D" and name == "Neck" or name == "Head" or name == "HumanoidRootPart" then
		local character = if class == "Motor6D" then record.parent and record.parent.parent else record.parent
		local humanoid = humanoidOf(character)
		if
			humanoid
			and not humanoid.dead
			and character.parent
			and (read(humanoid, "RequiresNeck") or name == "HumanoidRootPart")
		then
			die(humanoid)
		end
	end
	assert(world)
end

local function move(world, humanoid, dt)
	local target = humanoid.moveTarget
	local root = rootOf(humanoid)
	if not target or humanoid.dead or not root then
		return
	end
	local goal = target.position
	if target.part then
		goal = read(Instances.record(target.part), "CFrame"):PointToWorldSpace(goal)
	end
	local cframe = read(root, "CFrame")
	local offset = (goal - cframe.Position) * Vector3.new(1, 0, 1)
	local reach = read(humanoid, "WalkSpeed") * dt
	if offset.Magnitude <= math.max(reach, 0.5) then
		humanoid.moveTarget = nil
		root.proxy.CFrame = cframe + offset
		fire(humanoid, "MoveToFinished", nil, true)
	elseif world.scheduler.now >= target.deadline then
		humanoid.moveTarget = nil
		fire(humanoid, "MoveToFinished", nil, false)
	else
		root.proxy.CFrame = CFrame.lookAlong(cframe.Position + offset.Unit * reach, offset)
	end
end

------------------------------------------------------------------------------------------------ seats

local function sit(record, _, humanoid)
	local target = Instances.record(humanoid)
	if not target or read(record, "Occupant") or read(record, "Disabled") or target.dead then
		return
	end
	unseat(target)
	target.seat = record
	local root = rootOf(target)
	Instances.build(record.world, "Weld", {
		Name = "SeatWeld",
		Part0 = record.proxy,
		Part1 = if root then root.proxy else nil,
	}, record)
	if root then
		root.proxy.CFrame = read(record, "CFrame") * CFrame.new(0, 2, 0)
	end
	Instances.set(record, "Occupant", humanoid)
	Instances.set(target, "Sit", true)
	target.state = State.Seated
	fire(target, "Seated", nil, true, record.proxy)
end
Instances.define("methods", "Seat", { Sit = sit })
Instances.define("methods", "VehicleSeat", { Sit = sit })
Instances.define("getters", "Seat|VehicleSeat", {
	Occupant = function(record)
		return read(record, "Occupant")
	end,
})

------------------------------------------------------------------------------------------------- tools

Instances.define("parented", "Tool", function(record, world, parent, old)
	local isHeld, wasHeld = humanoidOf(parent), humanoidOf(old)
	if isHeld and not wasHeld then
		for _, other in toolsIn(parent) do
			if other ~= record and Api.isA(other.class, "Tool") then
				unequip(isHeld, world)
				Instances.setParent(record, parent)
				break
			end
		end
		local player = world:playerOfCharacter(parent)
		local side = player and world:clientOf(Instances.record(player))
		-- Only the wielder's client gets a mouse.
		fire(record, "Equipped", function(listener)
			return listener.kind == "server" or listener == side
		end, if side then world:mouseOf(side) else nil)
	elseif wasHeld and not isHeld then
		fire(record, "Unequipped")
	end
end)
Instances.define("methods", "Tool", {
	Activate = function(record)
		if humanoidOf(record.parent) and read(record, "Enabled") then
			fire(record, "Activated")
		end
	end,
	Deactivate = function(record)
		fire(record, "Deactivated")
	end,
})
Instances.fires("Tool.Equipped Tool.Unequipped Tool.Activated Tool.Deactivated")

-------------------------------------------------------------------------------------------- animation

local TRACK_LENGTH = 1

local function loadAnimation(record, world, animation)
	local source = Instances.record(animation)
	if not source or source.class.name ~= "Animation" then
		throw("Argument 1 missing or nil")
	elseif read(source, "AnimationId") == "" then
		throw("LoadAnimation requires an Animation with an AnimationId")
	elseif not world:inGame(record) then
		throw("Cannot load the AnimationClipProvider Service.")
	end
	local track =
		Instances.create(world, "AnimationTrack", if Context.side.kind == "client" then Context.side else nil)
	track.props.Name = read(source, "Name")
	track.props.Animation = animation
	track.animator = record
	track.speed = 1
	record.tracks = record.tracks or {}
	return track.proxy
end
Instances.define("methods", "Animator", {
	LoadAnimation = loadAnimation,
	GetPlayingAnimationTracks = function(record)
		local list = {}
		for _, track in record.tracks or {} do
			table.insert(list, track.proxy)
		end
		return list
	end,
})
local function stopTrack(record)
	local index = table.find(record.animator.tracks, record)
	if index then
		table.remove(record.animator.tracks, index)
		record.playId = nil
		fire(record, "Stopped")
		fire(record, "Ended")
	end
end
Instances.define("methods", "AnimationTrack", {
	Play = function(record, world, _, _, speed)
		if not table.find(record.animator.tracks, record) then
			table.insert(record.animator.tracks, record)
		end
		record.speed = speed or 1
		local id = {}
		record.playId = id
		fire(record.animator, "AnimationPlayed", nil, record.proxy)
		if not read(record, "Looped") and record.speed > 0 then
			world.scheduler:delay(Context.side, TRACK_LENGTH / record.speed, function()
				if record.playId == id and not read(record, "Looped") then
					stopTrack(record)
				end
			end)
		end
	end,
	Stop = function(record)
		stopTrack(record)
	end,
	AdjustSpeed = function(record, _, speed)
		record.speed = speed or 1
	end,
	AdjustWeight = function() end,
	GetMarkerReachedSignal = function(record, world)
		return Instances.unsupported(world, `{record.class.name}:GetMarkerReachedSignal`)
	end,
})
Instances.define("getters", "AnimationTrack", {
	IsPlaying = function(record)
		return record.playId ~= nil
	end,
	Length = function()
		return TRACK_LENGTH
	end,
	Speed = function(record)
		return record.speed
	end,
	WeightCurrent = function(record)
		return if record.playId then 1 else 0
	end,
	WeightTarget = function(record)
		return if record.playId then 1 else 0
	end,
})
Instances.fires("AnimationTrack.Stopped AnimationTrack.Ended Animator.AnimationPlayed")

--- What an Animator may do to joints and bones that no animation moves: it puts them back in every frame,
--- between PreAnimation and PreSimulation, on each device. Whether Roblox always does is not documented, so this
--- is the worst case, for options.resetsPoses. Client:getDrawn tells what the last picture showed.
function World:resetPoses()
	if not self.options.resetsPoses then
		return
	end
	self.scheduler:flush()
	for _, side in self.clients do
		local drawn = {}
		self.drawn[side] = drawn
		Context.with(side, function()
			for _, player in self.players do
				local character = Instances.record(read(player, "Character"))
				if not character then
					continue
				end
				Instances.descend(character, function(record)
					local isBone = record.class.name == "Bone"
					if isBone or record.class.name == "Motor6D" then
						if isBone then
							drawn[record] = record.proxy.Transform
						end
						record.proxy.Transform = CFrame.identity
					end
				end, side)
			end
		end)
	end
end

World.extend({
	setup = function(world)
		world.drawn = {}
	end,
	beforeRemoved = onRemoved,
	step = {
		simulate = function(world, dt)
			for _, player in world.players do
				local character = Instances.record(read(player, "Character"))
				local humanoid = character and humanoidOf(character)
				if humanoid then
					Context.with(world.server, move, world, humanoid, dt)
					local root = rootOf(humanoid)
					local floor = read(world:serviceRecord("Workspace"), "FallenPartsDestroyHeight")
					if root and read(root, "CFrame").Y < floor then
						Instances.destroy(root)
					end
				end
			end
		end,
	},
})

return nil
