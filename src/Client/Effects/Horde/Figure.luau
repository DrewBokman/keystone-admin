--!strict
--[[
	A bot at some distance: head, torso, arms and legs as six plain parts in the shape of an R6 body, with the colours, clothes and
	hair of the avatar. Walk says how the limbs go.
]]

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Turn = require(script.Parent.Turn)
local Walk = require(script.Parent.Walk)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- Whether figures wear shirts and pants. Roblox only draws those on a body with a Humanoid. Without them there is none, and
--- clothes are plain colours, in case so many of them turn out to cost too much.
local CLOTHED = true

--- The part that is a joint's own, where that is jointed to the other one, and the way back. Sizes are those of a body whose
--- root is FOOT studs over the ground.
type Limb = { Name: string, Size: Vector3, To: string, Joint: string, At: Vector3, Back: Vector3 }
local FOOT = 3
local LIMBS: { Limb } = {
	{
		Name = "Torso",
		Size = Vector3.new(2, 2, 1),
		To = "HumanoidRootPart",
		Joint = "RootJoint",
		At = Vector3.zero,
		Back = Vector3.zero,
	},
	{
		Name = "Head",
		Size = Vector3.new(2, 1, 1),
		To = "Torso",
		Joint = "Neck",
		At = Vector3.new(0, 1, 0),
		Back = Vector3.new(0, -0.5, 0),
	},
	{
		Name = "Left Arm",
		Size = Vector3.new(1, 2, 1),
		To = "Torso",
		Joint = "Left Shoulder",
		At = Vector3.new(-1.5, 0.6, 0),
		Back = Vector3.new(0, 0.6, 0),
	},
	{
		Name = "Right Arm",
		Size = Vector3.new(1, 2, 1),
		To = "Torso",
		Joint = "Right Shoulder",
		At = Vector3.new(1.5, 0.6, 0),
		Back = Vector3.new(0, 0.6, 0),
	},
	{
		Name = "Left Leg",
		Size = Vector3.new(1, 2, 1),
		To = "Torso",
		Joint = "Left Hip",
		At = Vector3.new(-0.5, -1, 0),
		Back = Vector3.new(0, 1, 0),
	},
	{
		Name = "Right Leg",
		Size = Vector3.new(1, 2, 1),
		To = "Torso",
		Joint = "Right Hip",
		At = Vector3.new(0.5, -1, 0),
		Back = Vector3.new(0, 1, 0),
	},
}
--- Heads are drawn that much larger than their part, and how high that makes them.
local HEAD_SCALE, HEAD_HEIGHT = 1.25, 1.25
--- The most pieces of hair and hats, and how much those can be made larger or smaller to fit the head.
local MOST_WORN, WORN_LEAST, WORN_MOST = 2, 0.75, 1.5
--- Less than this isn't worth another write.
local NOTHING = 0.004

local WORN: { [Enum.AccessoryType]: number } = {
	[Enum.AccessoryType.Hair] = 1,
	[Enum.AccessoryType.Hat] = 2,
	-- What was made before there were types.
	[Enum.AccessoryType.Unknown] = 3,
}
local UPPER: { [Enum.AccessoryType]: boolean } = {
	[Enum.AccessoryType.TShirt] = true,
	[Enum.AccessoryType.Shirt] = true,
	[Enum.AccessoryType.Jacket] = true,
	[Enum.AccessoryType.Sweater] = true,
}
local LOWER: { [Enum.AccessoryType]: boolean } = {
	[Enum.AccessoryType.Pants] = true,
	[Enum.AccessoryType.Shorts] = true,
	[Enum.AccessoryType.DressSkirt] = true,
}

export type Joints = { [string]: Motor6D }

--- What only this module and Bits know of a body.
export type Own = {
	--- By the part that they move.
	Joints: Joints,
	Limbs: Walk.Limbs?,
	--- Who that belongs to.
	Id: number,
	Scale: number,
	--- A number that is the same as long as nothing moves, and one for the head alone.
	Written: number,
	HeadWritten: number,
}

local Figure = {
	LIMBS = LIMBS,
	FOOT = FOOT,
	HEAD_SCALE = HEAD_SCALE,
}

--- The colours of an avatar. WithClothes says that something draws shirts and pants on them.
function Figure.Colors(model: Model, withClothes: boolean): Kit.Colors
	local body = model:FindFirstChildOfClass("BodyColors")
	--- What is really seen of a part, or what the avatar says that it should be.
	local function of(said: Color3?, ...: string): Color3
		for _, name in { ... } do
			local part = model:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				return part.Color
			end
		end
		return said or Look.SKIN
	end
	local colors: Kit.Colors = {
		Head = of(body and body.HeadColor3, "Head"),
		Torso = of(body and body.TorsoColor3, "UpperTorso", "Torso"),
		Arms = of(body and body.LeftArmColor3, "LeftUpperArm", "Left Arm"),
		Legs = of(body and body.LeftLegColor3, "LeftUpperLeg", "Left Leg"),
	}
	local shirt, pants = model:FindFirstChildOfClass("Shirt"), model:FindFirstChildOfClass("Pants")
	local hasShirt = shirt ~= nil and shirt.ShirtTemplate ~= ""
	local hasPants = pants ~= nil and pants.PantsTemplate ~= ""
	local hasUpper, hasLower = false, false
	for _, worn in model:GetChildren() do
		if worn:IsA("Accessory") then
			hasUpper = hasUpper or UPPER[worn.AccessoryType] == true
			hasLower = hasLower or LOWER[worn.AccessoryType] == true
		end
	end
	-- Nobody should look as if they had nothing on because only their skin has a colour.
	if hasUpper or (hasShirt and not withClothes) then
		colors.Torso, colors.Arms = Look.SHIRT, Look.SHIRT
	end
	if hasLower or (hasPants and not withClothes) then
		colors.Legs = Look.PANTS
	end
	return colors
end

--- Where something that is worn is from the head: by its joint, by its attachment, or where it lies.
local function fromHead(head: BasePart, handle: BasePart): CFrame?
	local weld = handle:FindFirstChildWhichIsA("Weld")
	if weld then
		if weld.Part1 == head then
			return weld.C1 * weld.C0:Inverse()
		elseif weld.Part0 == head then
			return weld.C0 * weld.C1:Inverse()
		end
		return nil
	end
	local own = handle:FindFirstChildOfClass("Attachment")
	if own then
		local other = head:FindFirstChild(own.Name)
		if other and other:IsA("Attachment") then
			return other.CFrame * own.CFrame:Inverse()
		end
		return nil
	end
	return (head.CFrame:ToObjectSpace(handle.CFrame))
end

--- Something on the head, and which kind of it comes first.
type Worn = { Handle: BasePart, At: CFrame, Order: number }

--- Puts hair and hats of the avatar on a simple head.
local function dress(model: Model, copy: Model, scale: number)
	local head, top = model:FindFirstChild("Head"), copy:FindFirstChild("Head") :: BasePart
	if not head or not head:IsA("BasePart") then
		return
	end
	local worn: { Worn } = {}
	for _, accessory in model:GetChildren() do
		local handle = accessory:FindFirstChild("Handle")
		local order: number? = if accessory:IsA("Accessory") then WORN[accessory.AccessoryType] else nil
		-- What bends around a body has no shape of its own.
		if order and handle and handle:IsA("BasePart") and not handle:FindFirstChildOfClass("WrapLayer") then
			local at = fromHead(head, handle)
			if at then
				table.insert(worn, { Handle = handle, At = at, Order = order })
			end
		end
	end
	table.sort(worn, function(a: Worn, b: Worn)
		return a.Order < b.Order
	end)
	local height = head.Size.Y * if head:FindFirstChildOfClass("SpecialMesh") then HEAD_SCALE else 1
	local fits = math.clamp(HEAD_HEIGHT * scale / height, WORN_LEAST * scale, WORN_MOST * scale)
	for index = 1, math.min(#worn, MOST_WORN) do
		local handle = worn[index].Handle:Clone()
		for _, instance in handle:GetDescendants() do
			if instance:IsA("SpecialMesh") then
				instance.Scale *= fits
				instance.Offset *= fits
			elseif not instance:IsA("SurfaceAppearance") and instance.Parent == handle then
				instance:Destroy()
			end
		end
		Kit.Quiet(handle)
		handle.Name = "Handle"
		handle.Anchored = false
		handle.Massless = true
		handle.CastShadow = false
		handle.Size *= fits
		local at = worn[index].At
		local place = at.Rotation + at.Position * fits
		handle.CFrame = top.CFrame * place
		local weld = Instance.new("Weld")
		weld.Part0, weld.Part1, weld.C0 = top, handle, place
		weld.Parent = handle
		handle.Parent = copy
	end
end

--- Makes what all figures of a look are copied from.
function Figure.Prepare(model: Model, look: Wire.Look): Model
	local scale = look.Foot / FOOT
	local colors = Figure.Colors(model, CLOTHED)
	local copy = Instance.new("Model")
	copy.Name = Kit.Name()
	local root = Kit.Part("HumanoidRootPart", Vector3.new(2, 2, 1) * scale, colors.Torso)
	root.Transparency = 1
	root.Anchored = true
	root.Parent = copy
	copy.PrimaryPart = root
	local tints: { [string]: Color3 } = { Head = colors.Head, Torso = colors.Torso }
	for _, limb in LIMBS do
		local tint = tints[limb.Name]
			or if string.find(limb.Name, "Arm", 1, true) then colors.Arms else colors.Legs
		local part = Kit.Part(limb.Name, limb.Size * scale, tint)
		local to = copy:FindFirstChild(limb.To) :: BasePart
		local joint = Instance.new("Motor6D")
		joint.Name = limb.Joint
		joint.Part0, joint.Part1 = to, part
		joint.C0, joint.C1 = CFrame.new(limb.At * scale), CFrame.new(limb.Back * scale)
		part.CFrame = to.CFrame * joint.C0 * joint.C1:Inverse()
		joint.Parent = part
		part.Parent = copy
	end
	local head = copy:FindFirstChild("Head") :: BasePart
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = Vector3.one * HEAD_SCALE
	mesh.Parent = head
	local face = Instance.new("Decal")
	local own = model:FindFirstChild("Head")
	local drawn = if own then own:FindFirstChildOfClass("Decal") else nil
	face.Name = "face"
	face.Texture = if drawn and drawn.Texture ~= "" then drawn.Texture else Look.FACE
	face.Parent = head
	dress(model, copy, scale)
	if CLOTHED then
		for _, class in { "Shirt", "Pants", "ShirtGraphic" } do
			local clothes = model:FindFirstChildOfClass(class)
			if clothes then
				clothes:Clone().Parent = copy
			end
		end
		-- Roblox takes the colours of a body with a Humanoid from this.
		local tones = Instance.new("BodyColors")
		tones.HeadColor3, tones.TorsoColor3 = colors.Head, colors.Torso
		tones.LeftArmColor3, tones.RightArmColor3 = colors.Arms, colors.Arms
		tones.LeftLegColor3, tones.RightLegColor3 = colors.Legs, colors.Legs
		tones.Parent = copy
		local humanoid = Instance.new("Humanoid")
		humanoid.RigType = Enum.HumanoidRigType.R6
		Kit.Calm(humanoid)
		humanoid.Parent = copy
	end
	return copy
end

function Figure.new(template: Model, look: Wire.Look, parent: Instance): Body
	local model = template:Clone()
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local joints: Joints = {}
	for _, limb in LIMBS do
		local part = model:FindFirstChild(limb.Name) :: BasePart
		joints[limb.Name] = part:FindFirstChildOfClass("Motor6D") :: Motor6D
	end
	local away = Kit.Away()
	root.CFrame = away
	model.Parent = parent
	local own: Own = { Joints = joints, Id = 0, Scale = look.Foot / FOOT, Written = 0, HeadWritten = 0 }
	return {
		Level = 2,
		Look = look,
		Instance = model,
		Parts = { root },
		Offsets = { CFrame.identity },
		Away = away,
		ShownAt = 0,
		Flush = 0,
		First = 0,
		Own = own,
	}
end

--- Shows what a bot does now. IsAtOnce is for a body that just took over from another one.
function Figure.Show(body: Body, entry: Book.Entry, now: number, isAtOnce: boolean): boolean
	local own: Own = body.Own
	local limbs = own.Limbs
	if not limbs or own.Id ~= entry.Id then
		limbs = Walk.new(entry.Id)
		own.Limbs, own.Id, isAtOnce = limbs, entry.Id, true
	end
	assert(limbs, "made above")
	local delta = math.min(now - body.ShownAt, 0.25)
	body.ShownAt = now
	local scale = own.Scale
	Walk.Step(limbs, entry.Pose, now - entry.PoseSince, entry.Speed, scale, now, delta, isAtOnce)
	local swing, bounce = Walk.SwingOf(limbs)
	local neck = Turn.Split(entry.Yaw, false)
	local pitch, tilt = entry.Pitch, limbs.Tilt
	local leftArm, rightArm = limbs.LeftArm - swing * 0.9, limbs.RightArm + swing * 0.9
	-- Legs hang straight down although the body leans to the front.
	local leftLeg, rightLeg = limbs.LeftLeg + swing + tilt, limbs.RightLeg - swing + tilt

	local head = neck * 17.9 + pitch * 19.3
	-- One that stands there doesn't have to be written again.
	local whole = leftArm
		+ rightArm * 1.7
		+ leftLeg * 2.9
		+ rightLeg * 3.7
		+ limbs.LeftOut * 5.3
		+ limbs.RightOut * 7.1
		+ limbs.Sway * 11.3
		+ (limbs.Lift + bounce) * 13.7
		+ head
	if not isAtOnce and math.abs(whole - own.Written) < NOTHING then
		return false
	end
	own.Written = whole
	local joints = own.Joints
	joints.Torso.Transform = CFrame.new(0, (limbs.Lift + bounce) * scale, 0)
		* CFrame.Angles(-tilt, 0, limbs.Sway)
	if isAtOnce or math.abs(head - own.HeadWritten) > NOTHING then
		own.HeadWritten = head
		joints.Head.Transform = CFrame.fromOrientation(pitch, neck, 0)
	end
	joints["Left Arm"].Transform = CFrame.Angles(leftArm, 0, -limbs.LeftOut)
	joints["Right Arm"].Transform = CFrame.Angles(rightArm, 0, limbs.RightOut)
	joints["Left Leg"].Transform = CFrame.Angles(leftLeg, 0, 0)
	joints["Right Leg"].Transform = CFrame.Angles(rightLeg, 0, 0)
	return false
end

--- Lets it wait for the next bot that needs it.
function Figure.Rest(body: Body)
	(body.Own :: Own).Limbs = nil
end

return Figure
