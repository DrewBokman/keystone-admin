--!strict
--!native
--[[
	The simplest body of a bot, for those that are small on the screen or too many for this device: the avatar put together from very
	few parts, in its own size and build and with its own hair, hats and wings.

	A figure has one part for the trunk, the head, each arm and each leg, and nothing that joins them. All are anchored, and go to their
	places in the same call that moves everybody else. So it has a fraction of the instances of a doll, and Roblox has no joints to
	work out. Its limbs swing as those of a doll do, since Puppet moves both.

	Its colours are never made up. There are three ways to that, and Prepare finds out which an avatar needs:

		plain    all colours are those of parts, as with soldiers and whoever wears no pictures. Nothing but parts, without a Humanoid,
		         so Roblox can draw all that have the same mesh and material at once. A body with a picture on it keeps its meshes for that.
		dressed  a shirt, pants or a T-shirt. Scripts can't find out the colours of those pictures, so it wears them, which takes a Humanoid.
		none     clothes with a shape of their own, or both kinds of pictures. Only a doll looks like that avatar.

	For the last kind there is a stand-in, for as long as it takes to make the doll: its build, skin and hair, with gray clothes.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Rig = require(script.Parent.Rig)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- Stands in for a Motor6D, with the same names, so that whatever moves the joints of a body moves these too.
export type Joint = { C0: CFrame, C1: CFrame, Transform: CFrame }

--- One limb: its joint, the limb that this hangs on or 0 for the root, and C1 the other way around.
type Limb = { C0: CFrame, C1: CFrame, Back: CFrame, To: number }

--- What figures of a look are copied from.
export type Template = Rig.Template & {
	--- In the order of the bones.
	Limbs: { Limb },
	--- The parts, each with its name, the limb that it goes with, and where it is on that.
	Pieces: { { Name: string, Limb: number, At: CFrame } },
	--- Whether it wears nothing that Roblox puts on later, so that it can be seen at once.
	IsPlain: boolean,
	--- By the frames of a clip and the number of one, where all parts are in that. Everybody who walks the same way shares it.
	Poses: { [any]: { [number]: { CFrame } } },
}

--- What a body has of a figure.
export type Shape = {
	Limbs: { Limb },
	Joints: { Joint },
	--- By number, the parts, the limbs they go with, where they are on those, and where they are from the root by now. Places are
	--- those that Bend worked out, or belong to the template and are never changed.
	Parts: { BasePart },
	LimbOf: { number },
	At: { CFrame },
	Places: { CFrame },
	OwnPlaces: { CFrame },
	--- By limb, where it is from the root. Kept so that nothing is made anew each time.
	Bent: { CFrame },
}

--- How wide a box may be for a trunk, and for an arm or leg, that is round and gets narrower, as a share of its widest place. A box
--- of the whole width would cover much more, most of all when it is seen across its corners, and look like somebody else, see Rig.
local ROUND_TRUNK, ROUND_LIMB = 0.84, 0.68
--- The most things that one wears, the largest first, and the least size of those that sit on the head, in studs.
local MOST_WORN, LEAST_ON_HEAD = 4, 0.4
--- What sits on a face counts from this height on, like a mask or a beard. Glasses are less than a pixel.
local LEAST_ON_FACE = 0.7
--- How much larger Roblox draws the head of an older body than its part is deep.
local OLD_HEAD = 1.25

--- What an avatar wears, as far as it matters here.
type Clothes = {
	HasShirt: boolean,
	HasPants: boolean,
	HasPicture: boolean,
	IsLayered: boolean,
	HasShapes: boolean,
}

local Figure = {}

local function clothesOf(model: Model): Clothes
	local clothes: Clothes =
		{ HasShirt = false, HasPants = false, HasPicture = false, IsLayered = false, HasShapes = false }
	for _, child in model:GetChildren() do
		if child:IsA("Shirt") then
			clothes.HasShirt = clothes.HasShirt or child.ShirtTemplate ~= ""
		elseif child:IsA("ShirtGraphic") then
			clothes.HasPicture = clothes.HasPicture or child.Graphic ~= ""
		elseif child:IsA("Pants") then
			clothes.HasPants = clothes.HasPants or child.PantsTemplate ~= ""
		elseif child:IsA("CharacterMesh") then
			clothes.HasShapes = true
		elseif child:IsA("Accoutrement") then
			local isTiny = child:IsA("Accessory") and Rig.NEVER[child.AccessoryType]
			if not isTiny and child:FindFirstChildWhichIsA("WrapLayer", true) then
				clothes.IsLayered = true
			end
		end
	end
	return clothes
end

--- Whether a part of a body has a picture on it, so that its colour says nothing.
local function isPainted(part: BasePart): boolean
	return part:IsA("MeshPart") and part.TextureID ~= ""
		or part:FindFirstChildOfClass("SurfaceAppearance") ~= nil
		or part:FindFirstChildOfClass("Decal") ~= nil
end

--- Whether only its own shape or picture can stand for a head. One that moves its face costs a lot without a Humanoid, and has the
--- colour of its part nearly everywhere.
local function isOwnHead(head: BasePart): boolean
	if head:FindFirstChildOfClass("FaceControls") then
		return false
	elseif head:IsA("MeshPart") then
		return head.TextureID ~= "" and not head.HasSkinnedMesh
	end
	local mesh = head:FindFirstChildOfClass("SpecialMesh")
	return mesh ~= nil and mesh.MeshType == Enum.MeshType.FileMesh
end

--- One colour for several parts: what is seen of them from afar.
local function mixed(parts: { BasePart }): Color3
	local color, whole = parts[1].Color, 0
	for _, part in parts do
		local size = part.Size
		local share = math.max(size.Y * math.max(size.X, size.Z), 1e-3)
		whole += share
		color = color:Lerp(part.Color, share / whole)
	end
	return color
end

--- How wide and deep the box for some parts should be, so that it covers about as much of the screen as they do.
local function widthOf(parts: { BasePart }, whole: Vector3, isBlocks: boolean, round: number): Vector3
	if isBlocks or #parts == 0 then
		return whole
	end
	local wide, deep, tall = 0, 0, 0
	local share = 1
	for _, part in parts do
		local size = part.Size
		wide, deep, tall = wide + size.X * size.Y, deep + size.Z * size.Y, tall + size.Y
		if part:IsA("MeshPart") then
			share = round
		end
	end
	return Vector3.new(
		math.min(wide / tall, whole.X) * share,
		whole.Y,
		math.min(deep / tall, whole.Z) * share
	)
end

--- The head: round, so that it is as wide from every side. The size of the part and how it lies on the head.
local function headOf(head: BasePart): (Part, CFrame)
	local mesh = head:FindFirstChildOfClass("SpecialMesh")
	local size = head.Size
	local wide, tall = (size.X + size.Z) / 2, size.Y
	if mesh and mesh.MeshType == Enum.MeshType.Head then
		wide, tall = math.min(size.X, size.Z) * mesh.Scale.X, size.Y * mesh.Scale.Y
	elseif not head:IsA("MeshPart") then
		-- The part of an older one is wider than the head that is drawn.
		wide = math.min(size.X, size.Z)
		if size.X > size.Z * 1.5 then
			wide, tall = wide * OLD_HEAD, tall * OLD_HEAD
		end
	end
	local part = Kit.Part("Head", Vector3.new(tall, wide, wide), head.Color)
	part.Shape = Enum.PartType.Cylinder
	return part, CFrame.Angles(0, 0, math.pi / 2)
end

--- Something worn that can be seen from afar.
type Worn = { Handle: BasePart, Held: Rig.Held, Size: number }

local function wornOf(model: Model, body: Rig.Read, scale: number): { Worn }
	local worn: { Worn } = {}
	for _, child in model:GetChildren() do
		local handle = if child:IsA("Accoutrement")
			then child:FindFirstChild("Handle")
			elseif child:IsA("BasePart") and not body.Rests[child.Name] then child
			else nil
		if not handle or not handle:IsA("BasePart") or not Rig.IsVisible(handle) then
			continue
		elseif handle:FindFirstChildOfClass("WrapLayer") then
			continue
		end
		local kind = if child:IsA("Accessory") then child.AccessoryType else Enum.AccessoryType.Unknown
		local held = Rig.HeldBy(model, body, handle)
		if not held or not Rig.IsWornAt(Rig.FIGURE, handle, kind, held.To, scale) then
			continue
		end
		local size = math.max(handle.Size.X, handle.Size.Y, handle.Size.Z)
		local isFile = handle:FindFirstChildOfClass("SpecialMesh") ~= nil
		if kind == Enum.AccessoryType.Face and handle.Size.Y < LEAST_ON_FACE * scale and not isFile then
			continue
		elseif size < LEAST_ON_HEAD * scale and not isFile then
			continue
		end
		-- An older thing doesn't say how large it is, and hair and hats count more than what hangs somewhere else.
		local counts = size + if isFile then 2 else 0
		table.insert(
			worn,
			{ Handle = handle, Held = held, Size = counts + if held.To == "Head" then 100 else 0 }
		)
	end
	table.sort(worn, function(a: Worn, b: Worn)
		return a.Size > b.Size
	end)
	return worn
end

--- Makes what figures of a look are copied from, or returns nil when only a doll can look like it. A stand-in can be made of
--- everybody who can be seen.
function Figure.Prepare(model: Model, look: Wire.Look, isStandIn: boolean): Template?
	local body = Rig.Read(model)
	local clothes = clothesOf(model)
	local isDressed = clothes.HasShirt or clothes.HasPants or clothes.HasPicture
	--- By limb, its parts that can be seen, and the first of all, which is on the joint.
	local seen: { { BasePart } }, firsts: { string? } = {}, {}
	local hasPainted, hasBent = false, false
	for index, limb in Rig.LIMBS do
		seen[index] = {}
		local names = table.clone(limb.Parts)
		if limb.Block ~= "Head" then
			table.insert(names, limb.Block)
		end
		for _, name in names do
			local part = model:FindFirstChild(name)
			if not part or not part:IsA("BasePart") or not body.Bones[name] then
				continue
			end
			firsts[index] = firsts[index] or name
			if Rig.IsVisible(part) then
				table.insert(seen[index], part)
				if name ~= "Head" then
					hasPainted = hasPainted or isPainted(part)
					hasBent = hasBent or part:IsA("MeshPart") and part.HasSkinnedMesh
				end
			end
		end
	end
	local worn = wornOf(model, body, look.Scale)
	if not isStandIn then
		if clothes.IsLayered or clothes.HasShapes or hasPainted and (isDressed or hasBent) then
			return nil
		end
		for index = 1, math.min(#worn, MOST_WORN) do
			local handle = worn[index].Handle
			if handle:IsA("MeshPart") and handle.HasSkinnedMesh then
				-- Without a Humanoid those cost more than anything else when they move.
				return nil
			end
		end
	end

	local isBlocks = body.Rests.UpperTorso == nil or Rig.IsBlocky(model, body)
	local keepsMeshes = hasPainted and not isStandIn
	local copy = Instance.new("Model")
	copy.Name = Kit.Name()
	local rests: { [string]: CFrame } = { HumanoidRootPart = CFrame.identity }
	local bones: { Rig.Bone }, limbs: { Limb } = {}, {}
	local template: Template = {
		Model = copy,
		Bones = bones,
		Rests = rests,
		IsStiff = body.Rests.UpperTorso ~= nil,
		Limbs = limbs,
		Pieces = {},
		IsPlain = isStandIn or not isDressed,
		-- Those of a sketch go once the animation itself is known.
		Poses = setmetatable({}, { __mode = "k" }) :: any,
	}
	--- By part of the avatar, the limb that it belongs to, and by name of a limb, its number.
	local limbOf: { [string]: string }, numbers: { [string]: number } = {}, { HumanoidRootPart = 0 }
	local function add(part: BasePart, name: string, limb: number, at: CFrame)
		part.Name = name
		part.Anchored = true
		part.CFrame = rests[bones[limb].Part] * at
		part.Parent = copy
		table.insert(template.Pieces, { Name = name, Limb = limb, At = at })
	end
	for index, limb in Rig.LIMBS do
		local first, parts = firsts[index], seen[index]
		if not first then
			continue
		end
		local bone = body.Bones[first]
		local names = if first == limb.Block then { first } else limb.Parts
		local whole, middle = Rig.BoxAround(model, body, names)
		if not whole then
			continue
		end
		local name = limb.Block
		rests[name] = CFrame.new(middle)
		for _, own in names do
			limbOf[own] = name
		end
		local to = limbOf[bone.To] or bone.To
		local pivot = body.Rests[bone.To] * bone.C0
		local c1 = rests[name]:Inverse() * pivot
		table.insert(limbs, {
			C0 = rests[to]:Inverse() * pivot,
			C1 = c1,
			Back = c1:Inverse(),
			To = numbers[to],
		})
		table.insert(bones, {
			Key = Rig.MOVED_BY[first],
			Part = name,
			To = to,
			Thick = math.min(whole.X, whole.Z) / 2,
		})
		local number = #limbs
		numbers[name] = number
		if #parts == 0 then
			continue
		end
		if if name == "Head" then isOwnHead(parts[1]) else keepsMeshes then
			for place, part in parts do
				local at = rests[name]:Inverse() * body.Rests[part.Name]
				add(Rig.CopyPart(part), `{name}{place}`, number, at)
			end
			continue
		elseif name == "Head" then
			if parts[1].Transparency >= 1 then
				-- Somebody without a head, of which only a face is left.
				continue
			end
			local head, turned = headOf(parts[1])
			head.Material, head.Transparency, head.Reflectance =
				parts[1].Material, parts[1].Transparency, parts[1].Reflectance
			add(head, name, number, rests[name]:Inverse() * body.Rests.Head * turned)
			continue
		end
		local isLeg = string.find(name, "Leg") ~= nil
		local isUnknown = isStandIn
			and (
				hasPainted
				or clothes.IsLayered and name == "Torso"
				or (if isLeg then clothes.HasPants else clothes.HasShirt)
			)
		local block = Kit.Part(
			name,
			widthOf(parts, whole, isBlocks, if name == "Torso" then ROUND_TRUNK else ROUND_LIMB),
			if isUnknown then Look.UNKNOWN else mixed(parts)
		)
		local like = parts[math.min(2, #parts)]
		block.Material, block.Transparency, block.Reflectance =
			like.Material, like.Transparency, like.Reflectance
		add(block, name, number, CFrame.identity)
	end
	for index = 1, math.min(#worn, MOST_WORN) do
		local one = worn[index]
		local name = limbOf[one.Held.To]
		if name then
			local at = rests[name]:Inverse() * body.Rests[one.Held.To] * one.Held.At
			add(Rig.CopyPart(one.Handle), `Handle{index}`, numbers[name], at)
		end
	end
	if #template.Pieces == 0 then
		copy:Destroy()
		return nil
	end
	if not template.IsPlain then
		for _, child in model:GetChildren() do
			if
				child:IsA("Shirt")
				or child:IsA("Pants")
				or child:IsA("ShirtGraphic")
				or child:IsA("BodyColors")
			then
				child:Clone().Parent = copy
			end
		end
		local humanoid = Instance.new("Humanoid")
		-- The pictures are laid out for a body of six blocks.
		humanoid.RigType = Enum.HumanoidRigType.R6
		humanoid.AutomaticScalingEnabled = false
		Kit.Calm(humanoid)
		humanoid.Parent = copy
	end
	return template
end

--- What a new body of a figure needs for being moved. Model is a copy of that of the template.
function Figure.Shape(template: Template, model: Model): Shape
	local places: { CFrame } = {}
	local shape: Shape = {
		Limbs = template.Limbs,
		Joints = {},
		Parts = {},
		LimbOf = {},
		At = {},
		Places = places,
		OwnPlaces = places,
		Bent = {},
	}
	for index, limb in template.Limbs do
		shape.Joints[index] = { C0 = limb.C0, C1 = limb.C1, Transform = CFrame.identity }
		shape.Bent[index] = CFrame.identity
	end
	for index, piece in template.Pieces do
		shape.Parts[index] = model:FindFirstChild(piece.Name) :: BasePart
		shape.LimbOf[index], shape.At[index], places[index] = piece.Limb, piece.At, CFrame.identity
	end
	return shape
end

--- Works out where all parts are from the root, after some of its joints were turned.
function Figure.Bend(shape: Shape)
	local bent, joints = shape.Bent, shape.Joints
	for index, limb in shape.Limbs do
		local way = limb.C0 * joints[index].Transform * limb.Back
		bent[index] = if limb.To == 0 then way else bent[limb.To] * way
	end
	local limbOf, places = shape.LimbOf, shape.OwnPlaces
	shape.Places = places
	for index, at in shape.At do
		places[index] = bent[limbOf[index]] * at
	end
end

return Figure
