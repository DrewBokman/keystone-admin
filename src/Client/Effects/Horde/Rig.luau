--!strict
--[[
	What an avatar is made of, and the bodies that bots are copied from. All of them are the avatar itself: its own parts, clothes,
	hair and hats, at the same places, without anything that costs something and can't be seen, such as scripts, sounds, particles and
	the hundreds of values and attachments of a model.

		near  all of it, and every joint moves
		far   without tiny things that it wears, and without moving hands and feet
		doll  without small ones, elbows and knees. If the avatar is made of blocks, each arm, each leg and the trunk is one

	Figures are even simpler and have a module of their own, which finds out here what an avatar is made of.

	One block for a limb is only right for somebody who has Roblox's own body and wears shirts and pants, which can be drawn on it.
	Whoever has another shape, layered clothes or a picture on the body itself keeps all parts. So nobody gets wider in the distance,
	looks naked or has made-up colours.

	Joints are always Motor6Ds here, whatever the avatar has. That is one instance for each instead of four, and Transform means the
	same. Roblox draws everything with a Humanoid as one thing of its own, so there is only one where clothes need it. Without it
	all that have the same mesh are drawn at once.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Wire = require(Client.Parent.Shared.HordeWire)

--- A joint that is moved, by what it moves.
export type Bone = {
	--- Its place in Rig.KEYS, and so in the frames of Clips.
	Key: number,
	--- The part that it moves, and the one that this hangs on.
	Part: string,
	To: string,
	--- Studs from the ground to the middle of the limb when that lies flat.
	Thick: number,
}

--- What bodies of one kind are copied from.
export type Template = {
	Model: Model,
	--- Parents first.
	Bones: { Bone },
	--- By part, where it is from the root while nothing is moved.
	Rests: { [string]: CFrame },
	--- Whether arms and legs don't bend, and go where the whole limb would.
	IsStiff: boolean,
}

local Rig = {
	--- Every joint that can move, parents first. Frames of Clips have one place for each.
	KEYS = {
		"Root",
		"Waist",
		"Neck",
		"LeftShoulder",
		"LeftElbow",
		"LeftWrist",
		"RightShoulder",
		"RightElbow",
		"RightWrist",
		"LeftHip",
		"LeftKnee",
		"LeftAnkle",
		"RightHip",
		"RightKnee",
		"RightAnkle",
	},
	--- The levels, see Levels.
	FULL = 5,
	NEAR = 4,
	FAR = 3,
	DOLL = 2,
	FIGURE = 1,
}

--- By name, the place in KEYS.
local KEY: { [string]: number } = {}
for index, name in Rig.KEYS do
	KEY[name] = index
end
Rig.Key = KEY

--- By part, the joint that moves it.
local MOVED_BY: { [string]: number } = {
	LowerTorso = KEY.Root,
	UpperTorso = KEY.Waist,
	Head = KEY.Neck,
	LeftUpperArm = KEY.LeftShoulder,
	LeftLowerArm = KEY.LeftElbow,
	LeftHand = KEY.LeftWrist,
	RightUpperArm = KEY.RightShoulder,
	RightLowerArm = KEY.RightElbow,
	RightHand = KEY.RightWrist,
	LeftUpperLeg = KEY.LeftHip,
	LeftLowerLeg = KEY.LeftKnee,
	LeftFoot = KEY.LeftAnkle,
	RightUpperLeg = KEY.RightHip,
	RightLowerLeg = KEY.RightKnee,
	RightFoot = KEY.RightAnkle,
	Torso = KEY.Root,
	["Left Arm"] = KEY.LeftShoulder,
	["Right Arm"] = KEY.RightShoulder,
	["Left Leg"] = KEY.LeftHip,
	["Right Leg"] = KEY.RightHip,
}
--- By joint, the best level in which it doesn't move any more.
local STIFF: { [number]: number } = {
	[KEY.LeftWrist] = Rig.FAR,
	[KEY.RightWrist] = Rig.FAR,
	[KEY.LeftAnkle] = Rig.FAR,
	[KEY.RightAnkle] = Rig.FAR,
	[KEY.LeftElbow] = Rig.DOLL,
	[KEY.RightElbow] = Rig.DOLL,
	[KEY.LeftKnee] = Rig.DOLL,
	[KEY.RightKnee] = Rig.DOLL,
}

--- A limb: what an older body calls it, and what a newer one has for it. The first one is on the joint.
export type Limb = { Block: string, Parts: { string } }
local LIMBS: { Limb } = {
	{ Block = "Torso", Parts = { "LowerTorso", "UpperTorso" } },
	{ Block = "Head", Parts = { "Head" } },
	{ Block = "Left Arm", Parts = { "LeftUpperArm", "LeftLowerArm", "LeftHand" } },
	{ Block = "Right Arm", Parts = { "RightUpperArm", "RightLowerArm", "RightHand" } },
	{ Block = "Left Leg", Parts = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" } },
	{ Block = "Right Leg", Parts = { "RightUpperLeg", "RightLowerLeg", "RightFoot" } },
}

--- What a HumanoidDescription calls the shape of each limb. 0 is Roblox's own body, whose limbs are blocks.
local SHAPES = { "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" }

--- What is worn that everybody sees from afar, whatever its size. In a crowd that can be somebody quite near.
local ALWAYS: { [Enum.AccessoryType]: boolean } = {
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Hat] = true,
	[Enum.AccessoryType.Face] = true,
}
--- What is worn that nobody sees from there, although it may be made like clothes.
local NEVER: { [Enum.AccessoryType]: boolean } = {
	[Enum.AccessoryType.Eyebrow] = true,
	[Enum.AccessoryType.Eyelash] = true,
}
--- By level, studs of the longest side from which on anything else can be seen, on a body of the usual size. A figure and a doll still
--- have wings, capes and swords, a far one also what sits on a shoulder.
local LEAST_SIZES: { [number]: number } = { [Rig.FIGURE] = 2, [Rig.DOLL] = 1.6, [Rig.FAR] = 0.5 }

--- A part before it is joined: what it hangs on, where it turns, and the place of that joint in KEYS.
type Joined = { Part: BasePart, To: string, Pivot: CFrame, Key: number }

--- One that hangs on something: that part, and where it is from there.
export type Held = { To: string, At: CFrame }

--- What is known of a model.
export type Read = {
	Bones: { [string]: { To: string, C0: CFrame } },
	Rests: { [string]: CFrame },
	--- By part, what joins it to another one that isn't a joint of the body.
	Welds: { [BasePart]: { Instance } },
}

--- Both parts of a joint or constraint, and where the joint is from each of them.
local function endsOf(joint: any): (BasePart?, BasePart?, CFrame, CFrame)
	if joint:IsA("JointInstance") then
		return joint.Part0, joint.Part1, joint.C0, joint.C1
	elseif joint:IsA("WeldConstraint") then
		local first, second = joint.Part0, joint.Part1
		return first,
			second,
			if first and second then first.CFrame:ToObjectSpace(second.CFrame) else CFrame.identity,
			CFrame.identity
	end
	local first, second = joint.Attachment0, joint.Attachment1
	if not first or not second then
		return nil, nil, CFrame.identity, CFrame.identity
	end
	-- Those of a joint are right under their part.
	return first:FindFirstAncestorWhichIsA("BasePart"),
		second:FindFirstAncestorWhichIsA("BasePart"),
		first.CFrame,
		second.CFrame
end

local function isWeld(instance: Instance): boolean
	return instance:IsA("Weld")
		or instance:IsA("ManualWeld")
		or instance:IsA("WeldConstraint")
		or instance:IsA("RigidConstraint")
end

--- Finds the joints of a body, and where they hold its parts.
local function read(model: Model): Read
	local bones: { [string]: { To: string, C0: CFrame, C1: CFrame } } = {}
	local welds: { [BasePart]: { Instance } } = {}
	for _, instance in model:GetDescendants() do
		local isJoint = instance:IsA("Motor6D") or instance:IsA("AnimationConstraint")
		if not isJoint and not isWeld(instance) then
			continue
		end
		local first, second, from, to = endsOf(instance)
		if not first or not second then
			continue
		elseif isJoint then
			if second.Parent == model and first.Parent == model and MOVED_BY[second.Name] then
				bones[second.Name] = { To = first.Name, C0 = from, C1 = to }
			end
			continue
		end
		for _, part in { first, second } do
			welds[part] = welds[part] or {}
			table.insert(welds[part], instance)
		end
	end
	local rests: { [string]: CFrame } = { HumanoidRootPart = CFrame.identity }
	local function restOf(name: string, depth: number): CFrame?
		local bone = bones[name]
		if rests[name] or not bone or depth > #Rig.KEYS then
			return rests[name]
		end
		local to = restOf(bone.To, depth + 1)
		if to then
			rests[name] = to * bone.C0 * bone.C1:Inverse()
		end
		return rests[name]
	end
	for name in bones do
		if not restOf(name, 0) then
			bones[name] = nil
		end
	end
	return { Bones = bones :: any, Rests = rests, Welds = welds }
end

--- What something hangs on that is worn, and where: by what joins it, by an attachment of the same name, or by where it lies.
local function heldBy(model: Model, body: Read, handle: BasePart): Held?
	for _, weld in body.Welds[handle] or {} do
		local first, second, from, to = endsOf(weld)
		local other = if first == handle then second else first
		if other and body.Rests[other.Name] and other.Parent == model then
			local at = if first == handle then to * from:Inverse() else from * to:Inverse()
			return { To = other.Name, At = at }
		end
	end
	for _, own in handle:GetChildren() do
		if not own:IsA("Attachment") or own:IsA("Bone") then
			continue
		end
		for name in body.Rests do
			local part = model:FindFirstChild(name)
			local other = part and part:FindFirstChild(own.Name)
			if other and other:IsA("Attachment") then
				return { To = name, At = other.CFrame * own.CFrame:Inverse() }
			end
		end
	end
	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") and body.Rests.Head then
		return { To = "Head", At = head.CFrame:ToObjectSpace(handle.CFrame) }
	end
	return nil
end

--- Whether a part shows anything.
local function isVisible(part: BasePart): boolean
	return part.Transparency < 1 or part:FindFirstChildOfClass("Decal") ~= nil
end

--- Whether something worn can be seen on a body of a level. Scale is that of the avatar.
local function isWornAt(
	level: number,
	handle: BasePart,
	kind: Enum.AccessoryType,
	to: string,
	scale: number
): boolean
	local least = LEAST_SIZES[level]
	if not least then
		return true
	elseif NEVER[kind] then
		return false
	elseif
		ALWAYS[kind]
		-- Clothes of any kind, also shoes. The body would be bare there.
		or handle:FindFirstChildOfClass("WrapLayer")
		-- What was made before there were kinds is hair or a hat when it sits there.
		or kind == Enum.AccessoryType.Unknown and to == "Head"
	then
		return true
	end
	local mesh = handle:FindFirstChildOfClass("SpecialMesh")
	if mesh and mesh.MeshType == Enum.MeshType.FileMesh then
		-- An older thing, whose part doesn't say how large its mesh is. It may be wings.
		return true
	end
	local size = handle.Size
	return math.max(size.X, size.Y, size.Z) >= least * scale
end

--- Whether a child of a part is something of how it looks.
local function isLook(instance: Instance): boolean
	return instance:IsA("DataModelMesh")
		or instance:IsA("Decal")
		or instance:IsA("SurfaceAppearance")
		or instance:IsA("BaseWrap")
		-- What tells that a head moves its face, which is one with bones then.
		or instance:IsA("FaceControls")
		-- The mesh of some parts bends around these.
		or instance:IsA("Bone")
end

--- Copies a part with nothing but what it looks like.
local function copyPart(part: BasePart): BasePart
	local copy = part:Clone()
	for _, child in copy:GetChildren() do
		if not isLook(child) then
			child:Destroy()
		end
	end
	Kit.Quiet(copy)
	copy.Anchored = false
	copy.Massless = true
	copy.CastShadow = false
	return copy
end

--- Whether anything on a model is only drawn with a Humanoid next to it. A mesh with bones is drawn without one, but Roblox
--- advises against moving that. It only says so of a mesh once that is loaded, so a head that can move its face counts at once.
local function needsHumanoid(copy: Model): boolean
	for _, instance in copy:GetDescendants() do
		if
			instance:IsA("Shirt") and instance.ShirtTemplate ~= ""
			or instance:IsA("Pants") and instance.PantsTemplate ~= ""
			or instance:IsA("ShirtGraphic") and instance.Graphic ~= ""
			or instance:IsA("CharacterMesh")
			or instance:IsA("WrapLayer")
			or instance:IsA("WrapTextureTransfer")
			or instance:IsA("FaceControls")
			or instance:IsA("MeshPart") and instance.HasSkinnedMesh
		then
			return true
		end
	end
	return false
end

--- The box around some parts of a body, seen from its root.
local function boxAround(model: Model, body: Read, names: { string }): (Vector3?, Vector3)
	local low: Vector3, high: Vector3 = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, name in names do
		local part, rest = model:FindFirstChild(name), body.Rests[name]
		if part and part:IsA("BasePart") and rest then
			local right, up, back = rest.RightVector, rest.UpVector, rest.LookVector
			local half = (right:Abs() * part.Size.X + up:Abs() * part.Size.Y + back:Abs() * part.Size.Z) / 2
			low = low:Min(rest.Position - half) :: Vector3
			high = high:Max(rest.Position + half) :: Vector3
		end
	end
	if low.X > high.X then
		return nil, Vector3.zero
	end
	return high - low, (low + high) / 2
end

--- A new root, which can't be seen and is what gets moved.
local function newRoot(size: Vector3): Part
	local root = Kit.Part("HumanoidRootPart", size, Look.UNKNOWN)
	root.Transparency = 1
	root.Anchored = true
	return root
end

--- Joins a part to another one, turning around the place where the avatar does.
local function addJoint(copy: Model, part: BasePart, to: string, pivot: CFrame, rests: { [string]: CFrame })
	local joint = Instance.new("Motor6D")
	joint.Part0, joint.Part1 = copy:FindFirstChild(to) :: BasePart, part
	joint.C0, joint.C1 = rests[to]:Inverse() * pivot, rests[part.Name]:Inverse() * pivot
	joint.Parent = part
end

--- Puts what is worn onto a body. BlockOf has the block that stands for a part.
local function dress(
	model: Model,
	copy: Model,
	body: Read,
	rests: { [string]: CFrame },
	blockOf: { [string]: string },
	level: number,
	scale: number
)
	for _, child in model:GetChildren() do
		local isAccessory = child:IsA("Accoutrement")
		local handle = if isAccessory
			then child:FindFirstChild("Handle")
			elseif child:IsA("BasePart") and not body.Rests[child.Name] then child
			else nil
		if not handle or not handle:IsA("BasePart") or not isVisible(handle) then
			continue
		end
		local kind = if child:IsA("Accessory") then child.AccessoryType else Enum.AccessoryType.Unknown
		local held = heldBy(model, body, handle)
		if not held then
			continue
		end
		if not isWornAt(level, handle, kind, held.To, scale) then
			continue
		end
		local new = copyPart(handle)
		new.Name = "Handle"
		local to = blockOf[held.To] or held.To
		local place = rests[to]:Inverse() * body.Rests[held.To] * held.At
		new.CFrame = rests[to] * place
		local weld = Instance.new("Weld")
		weld.Part0, weld.Part1, weld.C0 = copy:FindFirstChild(to) :: BasePart, new, place
		weld.Parent = new
		if handle:FindFirstChildOfClass("WrapLayer") then
			-- Roblox fits these to the body, and may want them where it puts them itself.
			local accessory = Instance.new("Accessory")
			accessory.Name = "Accessory"
			accessory.AccessoryType = kind
			-- With the attachment by which it would hang them up again, in the same place.
			for _, own in handle:GetChildren() do
				local part = if own:IsA("Attachment") and not own:IsA("Bone")
					then model:FindFirstChild(held.To)
					else nil
				local other = part and part:FindFirstChild(own.Name)
				if other and other:IsA("Attachment") then
					own:Clone().Parent = new
					local target = copy:FindFirstChild(to) :: BasePart
					if not target:FindFirstChild(other.Name) then
						local twin = Instance.new("Attachment")
						twin.Name, twin.CFrame = other.Name, other.CFrame
						twin.Parent = target
					end
				end
			end
			new.Parent = accessory
			accessory.Parent = copy
		else
			new.Parent = copy
		end
	end
end

--- How the skin of a part is drawn, apart from its picture.
local function skinOf(part: BasePart): string
	return `{part.Color:ToHex()} {part.Material} {part.Transparency} {part.Reflectance}`
end

--- Whether a newer body has the shape of blocks itself.
local function isBlocky(model: Model, body: Read): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local described = humanoid and humanoid:FindFirstChildOfClass("HumanoidDescription")
	if not body.Rests.UpperTorso or not described then
		return false
	end
	for _, name in SHAPES do
		if (described :: any)[name] ~= 0 then
			return false
		end
	end
	return true
end

--- Whether blocks look like this avatar: a newer body that is made of blocks itself, with nothing on it that only its own parts
--- can show. All other shapes have to keep their parts, or somebody slim would get wide in the distance.
local function canBeBlocks(model: Model, body: Read): boolean
	if not isBlocky(model, body) then
		return false
	end
	for _, limb in LIMBS do
		local skin: string? = nil
		for _, name in limb.Parts do
			local part = model:FindFirstChild(name)
			if not part or not part:IsA("BasePart") or name == "Head" then
				continue
			end
			skin = skin or skinOf(part)
			if
				skinOf(part) ~= skin
				or part:FindFirstChildOfClass("SurfaceAppearance")
				or part:FindFirstChildOfClass("Decal")
				or part:IsA("MeshPart") and part.TextureID ~= ""
			then
				return false
			end
		end
	end
	-- Clothes with a shape of their own, also shoes and hair, are only fitted to a newer body.
	return model:FindFirstChildWhichIsA("WrapLayer", true) == nil
end

Rig.LIMBS = LIMBS
Rig.MOVED_BY = MOVED_BY
Rig.NEVER = NEVER
Rig.Read = read
Rig.HeldBy = heldBy
Rig.IsVisible = isVisible
Rig.IsWornAt = isWornAt
Rig.CopyPart = copyPart
Rig.BoxAround = boxAround
Rig.IsBlocky = isBlocky

--- Makes what all bodies of a level are copied from, from dolls to near ones.
function Rig.Prepare(model: Model, look: Wire.Look, level: number): Template
	local body = read(model)
	local isBlocks = level == Rig.DOLL and canBeBlocks(model, body)
	local rests: { [string]: CFrame } = { HumanoidRootPart = CFrame.identity }
	local blockOf: { [string]: string } = {}
	local bones: { Bone } = {}
	local thick: { [string]: number } = {}
	local copy = Instance.new("Model")
	copy.Name = Kit.Name()
	local own = model:FindFirstChild("HumanoidRootPart")
	local root = newRoot(if own and own:IsA("BasePart") then own.Size else Vector3.new(2, 2, 1) * look.Scale)
	root.Parent = copy
	copy.PrimaryPart = root

	local parts: { Joined } = {}
	local function add(part: BasePart, name: string, rest: CFrame, first: string)
		local bone = body.Bones[first]
		part.Name = name
		part.CFrame = rest
		rests[name] = rest
		table.insert(parts, {
			Part = part,
			To = bone.To,
			Pivot = body.Rests[bone.To] * bone.C0,
			Key = MOVED_BY[first],
		})
	end
	for _, limb in LIMBS do
		local size, middle = boxAround(model, body, limb.Parts)
		local flat = if size then math.min(size.X, size.Z) / 2 else 0
		thick[limb.Parts[1]], thick[limb.Block] = flat, flat
		if isBlocks and size and limb.Block ~= "Head" and body.Bones[limb.Parts[1]] then
			local like = model:FindFirstChild(limb.Parts[2]) or model:FindFirstChild(limb.Parts[1])
			local block = Kit.Part(limb.Block, size, (like :: BasePart).Color)
			block.Material = (like :: BasePart).Material
			block.Transparency = (like :: BasePart).Transparency
			block.Reflectance = (like :: BasePart).Reflectance
			for _, name in limb.Parts do
				blockOf[name] = limb.Block
			end
			add(block, limb.Block, CFrame.new(middle), limb.Parts[1])
		end
	end
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and body.Bones[part.Name] and not blockOf[part.Name] then
			add(copyPart(part), part.Name, body.Rests[part.Name], part.Name)
		end
	end
	table.sort(parts, function(a: Joined, b: Joined)
		return a.Key < b.Key
	end)
	for _, one in parts do
		one.Part.Parent = copy
	end
	for _, one in parts do
		local to = blockOf[one.To] or one.To
		addJoint(copy, one.Part, to, one.Pivot, rests)
		if level > (STIFF[one.Key] or 0) then
			table.insert(
				bones,
				{ Key = one.Key, Part = one.Part.Name, To = to, Thick = thick[one.Part.Name] or 0 }
			)
		end
	end
	dress(model, copy, body, rests, blockOf, level, look.Scale)

	for _, child in model:GetChildren() do
		if
			child:IsA("BodyColors")
			or child:IsA("Clothing")
			or child:IsA("ShirtGraphic")
			or child:IsA("CharacterMesh")
		then
			child:Clone().Parent = copy
		end
	end
	local isLayered = copy:FindFirstChildWhichIsA("WrapLayer", true) ~= nil
	for _, instance in copy:GetDescendants() do
		-- What clothes are fitted to is of no use without any. Makeup is put on by that of its own part.
		if
			not isLayered
			and instance:IsA("WrapTarget")
			and not (instance.Parent :: Instance):FindFirstChildWhichIsA("WrapTextureTransfer", true)
		then
			instance:Destroy()
		end
	end
	if needsHumanoid(copy) then
		local humanoid = Instance.new("Humanoid")
		humanoid.RigType = if body.Rests.UpperTorso and not isBlocks
			then Enum.HumanoidRigType.R15
			else Enum.HumanoidRigType.R6
		-- Its size is that of its parts already.
		humanoid.AutomaticScalingEnabled = false
		Kit.Calm(humanoid)
		humanoid.Parent = copy
	end
	return {
		Model = copy,
		Bones = bones,
		Rests = rests,
		IsStiff = level == Rig.DOLL and body.Rests.UpperTorso ~= nil,
	}
end

--- The gray one for somebody whose model isn't there yet: a plain body of the older kind.
function Rig.Gray(): Template
	local copy = Instance.new("Model")
	copy.Name = Kit.Name()
	local root = newRoot(Vector3.new(2, 2, 1))
	root.Parent = copy
	copy.PrimaryPart = root
	local rests: { [string]: CFrame } = { HumanoidRootPart = CFrame.identity }
	local bones: { Bone } = {}
	for _, limb in
		{
			{ "Torso", Vector3.new(2, 2, 1), Vector3.zero, "HumanoidRootPart", Vector3.zero },
			{ "Head", Vector3.new(1.2, 1.2, 1.2), Vector3.new(0, 1.6, 0), "Torso", Vector3.new(0, 1, 0) },
			{ "Left Arm", Vector3.new(1, 2, 1), Vector3.new(-1.5, 0, 0), "Torso", Vector3.new(-1.5, 0.5, 0) },
			{ "Right Arm", Vector3.new(1, 2, 1), Vector3.new(1.5, 0, 0), "Torso", Vector3.new(1.5, 0.5, 0) },
			{ "Left Leg", Vector3.new(1, 2, 1), Vector3.new(-0.5, -2, 0), "Torso", Vector3.new(-0.5, -1, 0) },
			{ "Right Leg", Vector3.new(1, 2, 1), Vector3.new(0.5, -2, 0), "Torso", Vector3.new(0.5, -1, 0) },
		} :: { { any } }
	do
		local name, size, at, to, pivot = table.unpack(limb)
		local part = Kit.Part(name, size, Look.UNKNOWN)
		rests[name] = CFrame.new(at)
		part.CFrame = rests[name]
		part.Parent = copy
		addJoint(copy, part, to, CFrame.new(pivot), rests)
		table.insert(bones, { Key = MOVED_BY[name], Part = name, To = to, Thick = size.Z / 2 })
	end
	return { Model = copy, Bones = bones, Rests = rests, IsStiff = true }
end

--- A body for finding out what an animation does: only joints and what they move, with an Animator, never to be seen.
function Rig.Mannequin(model: Model): Model
	local copy = model:Clone()
	copy.Name = Kit.Name()
	for _, instance in copy:GetChildren() do
		if not instance:IsA("BasePart") and not instance:IsA("Humanoid") then
			instance:Destroy()
		end
	end
	for _, instance in copy:GetDescendants() do
		if instance:IsA("BasePart") then
			Kit.Quiet(instance)
			instance.Anchored = instance.Name == "HumanoidRootPart"
			instance.CastShadow = false
		elseif instance:IsA("AnimationConstraint") then
			instance.IsKinematic = true
		elseif isLook(instance) and not instance:IsA("Bone") then
			instance:Destroy()
		end
	end
	local humanoid = copy:FindFirstChildOfClass("Humanoid") :: Humanoid
	Kit.Calm(humanoid)
	if not humanoid:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = humanoid
	end
	return copy
end

--- By place in KEYS, the joints of a model as it came, Motor6Ds or AnimationConstraints.
function Rig.Joints(model: Model): { [number]: any }
	local joints: { [number]: any } = {}
	for _, instance in model:GetDescendants() do
		if instance:IsA("Motor6D") or instance:IsA("AnimationConstraint") then
			local _, moved = endsOf(instance)
			local key = if moved and moved.Parent == model then MOVED_BY[moved.Name] else nil
			if key then
				joints[key] = instance
			end
		end
	end
	return joints
end

--- By place in KEYS, how the axes of each joint lie, seen from the root while nothing is moved. A turn around the axes of the body
--- is Axes:Inverse() * turn * Axes for the joint. Nil where they are the same.
function Rig.Axes(model: Model): { [number]: CFrame }
	local body = read(model)
	local axes: { [number]: CFrame } = {}
	for name, bone in body.Bones do
		local turned = (body.Rests[bone.To] * bone.C0).Rotation
		if not turned:FuzzyEq(CFrame.identity, 1e-4) then
			axes[MOVED_BY[name]] = turned
		end
	end
	return axes
end

return Rig
