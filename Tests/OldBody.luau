--!nocheck
--[[
	Gives everybody in the harness the older kind of body, with six parts, before the server starts.

		OldBody.use(world)
		OldBody.use(world, { HasConstraints = true, HasFileHead = true })
		OldBody.dressForReal()      -- changing an avatar changes it, and accessories get welds, for the whole run

	HasConstraints gives them the newer joints, which only a script or a StarterCharacter can do. HasFileHead gives them the heads that
	Roblox gives out since the end of 2026, which are a mesh of their own. Only is a name, for games where both kinds can join.
]]

local Datatypes = require("./Harness/Datatypes")
local Instances = require("./Harness/Instances")
local World = require("./Harness/World")

local CFrame, Color3, Vector3 = Datatypes.CFrame, Datatypes.Color3, Datatypes.Vector3
local Enum = Datatypes.Enum

local OldBody = {}

OldBody.LIMBS = {
	{ "Torso", Vector3.new(2, 2, 1), Vector3.zero },
	{ "Head", Vector3.new(2, 1, 1), Vector3.new(0, 1.5, 0) },
	{ "Left Arm", Vector3.new(1, 2, 1), Vector3.new(-1.5, 0, 0) },
	{ "Right Arm", Vector3.new(1, 2, 1), Vector3.new(1.5, 0, 0) },
	{ "Left Leg", Vector3.new(1, 2, 1), Vector3.new(-0.5, -2, 0) },
	{ "Right Leg", Vector3.new(1, 2, 1), Vector3.new(0.5, -2, 0) },
}

--- The joints with the axes that Roblox gives them.
local ACROSS = CFrame.Angles(-math.pi / 2, 0, math.pi)
local LEFT, RIGHT = CFrame.Angles(0, -math.pi / 2, 0), CFrame.Angles(0, math.pi / 2, 0)
local JOINTS = {
	{ "RootJoint", "HumanoidRootPart", "Torso", Vector3.zero, Vector3.zero, ACROSS },
	{ "Neck", "Torso", "Head", Vector3.new(0, 1, 0), Vector3.new(0, -0.5, 0), ACROSS },
	{ "Left Shoulder", "Torso", "Left Arm", Vector3.new(-1, 0.5, 0), Vector3.new(0.5, 0.5, 0), LEFT },
	{ "Right Shoulder", "Torso", "Right Arm", Vector3.new(1, 0.5, 0), Vector3.new(-0.5, 0.5, 0), RIGHT },
	{ "Left Hip", "Torso", "Left Leg", Vector3.new(-1, -1, 0), Vector3.new(-0.5, 1, 0), LEFT },
	{ "Right Hip", "Torso", "Right Leg", Vector3.new(1, -1, 0), Vector3.new(0.5, 1, 0), RIGHT },
}

--- Where things are attached that people wear, as far as the tests need them.
local PLACES = {
	{ "Head", "HairAttachment", Vector3.new(0, 0.6, 0) },
	{ "Head", "HatAttachment", Vector3.new(0, 0.6, 0) },
	{ "Head", "FaceFrontAttachment", Vector3.new(0, 0, -0.6) },
	{ "Torso", "NeckAttachment", Vector3.new(0, 1, 0) },
	{ "Torso", "BodyBackAttachment", Vector3.new(0, 0, 0.5) },
	{ "Torso", "RightCollarAttachment", Vector3.new(1, 1, 0) },
	{ "Left Arm", "LeftGripAttachment", Vector3.new(0, -1, 0) },
	{ "Right Arm", "RightGripAttachment", Vector3.new(0, -1, 0) },
	{ "HumanoidRootPart", "RootAttachment", Vector3.zero },
}

--- What everybody wears. Each hangs on the attachment that it has too.
local HAT = Vector3.new(1.2, 1, 1.2)

local function weld(world, handle, own, limb, at)
	return Instances.build(world, "Weld", {
		Name = "AccessoryWeld",
		Part0 = handle.proxy,
		Part1 = limb.proxy,
		C0 = own,
		C1 = at,
	}, handle)
end

--- Adds something worn to a character, by the name of an attachment of its body. Like all of this, before it is in the world.
function OldBody.wear(world, model, name, attachment, size, offset, color)
	local limb, at
	for _, child in model.children do
		local place = Instances.childNamed(child, attachment)
		if place then
			limb, at = child, Instances.get(place, "CFrame")
		end
	end
	local accessory = Instances.build(world, "Accessory", { Name = name }, model)
	local handle = Instances.build(world, "Part", {
		Name = "Handle",
		Size = size,
		Color = color or Color3.fromRGB(90, 60, 40),
		CFrame = Instances.get(limb, "CFrame") * at * CFrame.new(offset),
		CanCollide = false,
	}, accessory)
	local own = CFrame.new(-offset)
	Instances.build(world, "Attachment", { Name = attachment, CFrame = own }, handle)
	weld(world, handle, own, limb, at)
	return accessory
end

local function addMesh(world, head, isFile)
	Instances.build(world, "SpecialMesh", {
		Name = "Mesh",
		MeshType = if isFile then Enum.MeshType.FileMesh else Enum.MeshType.Head,
		MeshId = if isFile then "rbxassetid://83001" else "",
		Scale = if isFile then Vector3.one else Vector3.new(1.25, 1.25, 1.25),
	}, head)
end

function OldBody.build(world, name, cframe, description, options)
	options = options or {}
	local model = Instances.build(world, "Model", { Name = name })
	local skin = options.Skin or Color3.fromRGB(204, 142, 105)
	local parts = {
		HumanoidRootPart = Instances.build(world, "Part", {
			Name = "HumanoidRootPart",
			Size = Vector3.new(2, 2, 1),
			Transparency = 1,
			CanCollide = false,
			CFrame = cframe,
		}, model),
	}
	for _, limb in OldBody.LIMBS do
		parts[limb[1]] = Instances.build(world, "Part", {
			Name = limb[1],
			Size = limb[2],
			Color = skin,
			CanCollide = limb[1] == "Torso" or limb[1] == "Head",
			CFrame = cframe * CFrame.new(limb[3]),
		}, model)
	end
	for _, place in PLACES do
		Instances.build(
			world,
			"Attachment",
			{ Name = place[2], CFrame = CFrame.new(place[3]) },
			parts[place[1]]
		)
	end
	for _, joint in JOINTS do
		local jointName, from, to, at, back, turn = table.unpack(joint)
		local first, second = CFrame.new(at) * turn, CFrame.new(back) * turn
		if options.HasConstraints then
			local ends = {}
			for index, part in { from, to } do
				ends[index] = Instances.build(world, "Attachment", {
					Name = `{string.gsub(jointName, " ", "")}RigAttachment`,
					CFrame = if index == 1 then first else second,
				}, parts[part]).proxy
			end
			Instances.build(world, "AnimationConstraint", {
				Name = jointName,
				Attachment0 = ends[1],
				Attachment1 = ends[2],
			}, parts[to])
		else
			Instances.build(world, "Motor6D", {
				Name = jointName,
				Part0 = parts[from].proxy,
				Part1 = parts[to].proxy,
				C0 = first,
				C1 = second,
			}, parts[from])
		end
	end
	addMesh(world, parts.Head, options.HasFileHead)
	Instances.build(world, "Decal", { Name = "face", Texture = "rbxasset://textures/face.png" }, parts.Head)
	model.props.PrimaryPart = parts.HumanoidRootPart.proxy

	local humanoid = Instances.build(world, "Humanoid", {
		RigType = Enum.HumanoidRigType.R6,
		DisplayName = "",
		HipHeight = 0,
	}, model)
	humanoid.state = Enum.HumanoidStateType.Running
	Instances.build(world, "Animator", {}, humanoid)
	Instances.setParent(
		if description
			then Instances.clone(description, nil)
			else Instances.create(world, "HumanoidDescription"),
		humanoid
	)
	local colors = {}
	for _, limb in { "Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
		colors[`{limb}Color3`] = skin
	end
	colors.Name = "Body Colors"
	Instances.build(world, "BodyColors", colors, model)
	Instances.build(world, "Shirt", { ShirtTemplate = "rbxassetid://11" }, model)
	Instances.build(world, "Pants", { PantsTemplate = "rbxassetid://12" }, model)
	OldBody.wear(world, model, "Hair", "HairAttachment", HAT, Vector3.new(0, 0.125, 0))
	return model
end

--- From now on characters in this world are of the older kind, or only the one with a name. Dress gets each one that is made.
function OldBody.use(world, options)
	options = options or {}
	world.buildCharacter = function(self, name, cframe, description)
		if options.Only and name ~= options.Only then
			return World.buildCharacter(self, name, cframe, description)
		end
		local model = OldBody.build(self, name, cframe, description, options)
		if options.Dress then
			options.Dress(model, name)
		end
		return model
	end
end

--- What a HumanoidDescription does to somebody: everything that they wear goes, and what it says comes. Here that is the shirt,
--- the color of the head for all of the body, and a red hat for everybody who has a shirt.
local function putOn(record, description)
	local world, model = record.world, record.parent
	for _, child in table.clone(model.children) do
		for _, class in { "Clothing", "ShirtGraphic", "CharacterMesh", "BodyColors", "Accoutrement" } do
			if child.proxy:IsA(class) then
				Instances.destroy(child)
				break
			end
		end
	end
	local skin = Instances.get(description, "HeadColor")
	for _, limb in OldBody.LIMBS do
		local part = Instances.childNamed(model, limb[1])
		if part then
			part.proxy.Color = skin
			part.proxy.Material = Enum.Material.Plastic
		end
	end
	local head = Instances.childNamed(model, "Head")
	for _, child in table.clone(head.children) do
		if child.proxy:IsA("Decal") or child.proxy:IsA("SpecialMesh") then
			Instances.destroy(child)
		end
	end
	addMesh(world, head, false)
	Instances.build(world, "Decal", { Name = "face", Texture = "rbxasset://textures/face.png" }, head)
	local colors = {}
	for _, limb in { "Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
		colors[`{limb}Color3`] = skin
	end
	colors.Name = "Body Colors"
	Instances.build(world, "BodyColors", colors, model)
	local shirt = Instances.get(description, "Shirt")
	if shirt ~= 0 then
		Instances.build(world, "Shirt", { ShirtTemplate = `rbxassetid://{shirt}` }, model)
		OldBody.wear(
			world,
			model,
			"Red hat",
			"HatAttachment",
			HAT,
			Vector3.new(0, 0.2, 0),
			Color3.new(1, 0, 0)
		)
	end
end

--- What BodyColors do when they get into a character, when somebody gets a humanoid, and when one of them changes: the limbs of a
--- person get those colors, whatever they had.
local function colorsForReal()
	local OF = {
		Head = "HeadColor3",
		Torso = "TorsoColor3",
		["Left Arm"] = "LeftArmColor3",
		["Right Arm"] = "RightArmColor3",
		["Left Leg"] = "LeftLegColor3",
		["Right Leg"] = "RightLegColor3",
	}
	local function color(model, only)
		local colors = model and Instances.childOfClass(model, "BodyColors")
		local humanoid = model and Instances.childOfClass(model, "Humanoid")
		if not colors or not humanoid or Instances.get(humanoid, "RigType") ~= Enum.HumanoidRigType.R6 then
			return
		end
		for name, property in OF do
			local limb = Instances.childNamed(model, name)
			if limb and (not only or only == property) then
				Instances.set(limb, "Color", Instances.get(colors, property))
			end
		end
	end
	local function onParent(_, _, parent)
		color(parent)
	end
	Instances.define("parented", "BodyColors|Humanoid", onParent)
	local changed = {}
	for _, property in OF do
		changed[property] = function(record)
			color(record.parent, property)
		end
	end
	Instances.define("changed", "BodyColors", changed)
end

--- Lets the harness do to older bodies what Roblox does, in this whole run.
function OldBody.dressForReal()
	colorsForReal()
	local methods = Instances.methods.Humanoid
	for _, name in
		{ "ApplyDescriptionReset", "ApplyDescriptionResetAsync", "ApplyDescription", "ApplyDescriptionAsync" }
	do
		local usual = methods[name]
		methods[name] = function(record, world, description, ...)
			if Instances.get(record, "RigType") == Enum.HumanoidRigType.R6 then
				-- Before those hear of it who wait for that.
				local copy = Instances.clone(Instances.record(description), nil)
				world:async("Humanoid.Dressing")
				if not record.parent then
					return
				end
				putOn(record, copy)
			end
			return usual(record, world, description, ...)
		end
	end
	local players = Instances.methods.Players
	local make = players.CreateHumanoidModelFromDescriptionAsync
	players.CreateHumanoidModelFromDescriptionAsync = function(record, world, description, rigType)
		-- By name, for specs that want to know.
		world.askedKinds = world.askedKinds or {}
		world.askedKinds[rigType.Name] = (world.askedKinds[rigType.Name] or 0) + 1
		if rigType ~= Enum.HumanoidRigType.R6 then
			return make(record, world, description, rigType)
		end
		-- Also where a test has given only some people that kind.
		world:async("Players.CreateHumanoidModelFromDescriptionAsync")
		return OldBody.build(world, "Model", CFrame.identity, Instances.record(description)).proxy
	end
	local add = methods.AddAccessory
	methods.AddAccessory = function(record, world, accessory)
		add(record, world, accessory)
		local handle = Instances.childNamed(Instances.record(accessory), "Handle")
		if not handle or not record.parent then
			return
		end
		local old = Instances.childNamed(handle, "AccessoryWeld")
		for _, own in handle.children do
			if own.class.name ~= "Attachment" then
				continue
			end
			local name = Instances.get(own, "Name")
			for _, limb in record.parent.children do
				local place = limb.proxy:IsA("BasePart") and Instances.childNamed(limb, name)
				if place then
					if old then
						Instances.destroy(old)
					end
					local back, at = Instances.get(own, "CFrame"), Instances.get(place, "CFrame")
					weld(world, handle, back, limb, at)
					handle.proxy.CFrame = limb.proxy.CFrame * at * back:Inverse()
					return
				end
			end
		end
	end
end

return OldBody
