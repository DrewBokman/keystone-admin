--!strict
--[[
	Makes older bodies with six parts wider or flatter, for ;width and ;paper. Newer ones have values for that, and Roblox does the rest.
	Here every part of the body gets another size, and the joints and whatever is attached move along, so that nothing comes apart.

		Stretch.Apply(parts, layer, "Width", Vector3.new(2, 1, 1))
		Stretch.ApplyToHead(parts, layer, 2.5)

	The head keeps its shape, as on newer bodies. Two of these at once are multiplied. For ;headsize the head grows upwards from the neck,
	and hair, hats and whatever else is on it grow along.
]]

local Bodies = require("@Server/Services/Bodies")
local Characters = require("@Server/Characters")
local Looks = require("./Looks")

--- What moves outwards with the parts.
local LIMBS = { "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }

--- What one does, and what all did together when it was last applied.
type Entry = { Factor: Vector3, Layer: Looks.Layer, Applied: Vector3 }

--- By character and by effect what stretches it.
local stretched: { [Model]: { [string]: Entry } } = {}
--- Characters that have their own shape for a moment, because their size changes.
local loose: { [Model]: boolean } = {}

--- By character, what makes their head larger or smaller.
local heads: { [Model]: Looks.Layer } = {}

local Stretch = {}

--- Whether somebody has a body that this can do something with.
function Stretch.Can(parts: Characters.Parts): boolean
	return Bodies.IsOld(parts.Humanoid) and parts.Character:FindFirstChild("Torso") ~= nil
end

--- What all of them do together.
local function factorOf(character: Model): Vector3
	local factor = Vector3.one
	local entries: { [string]: Entry } = stretched[character] or {}
	for _, entry in entries do
		factor *= entry.Factor
	end
	return factor
end

--- What has to change on a body for that.
local function changesOf(parts: Characters.Parts, factor: Vector3): { Looks.Change }
	local changes: { Looks.Change } = {}
	local isLimb: { [Instance]: boolean } = {}
	local function set(instance: Instance, property: string, turn: (value: any) -> any)
		local value = turn(Looks.Original(instance, property))
		table.insert(changes, { Instance = instance, Property = property, Value = value })
	end
	local function outwards(at: CFrame): CFrame
		return at.Rotation + at.Position * factor
	end
	for _, name in LIMBS do
		local limb = parts.Character:FindFirstChild(name)
		if limb and limb:IsA("BasePart") then
			isLimb[limb] = true
			set(limb, "Size", function(size: Vector3)
				return size * factor
			end)
			for _, instance in limb:GetChildren() do
				if instance:IsA("Attachment") then
					set(instance, "CFrame", outwards)
				end
			end
		end
	end
	local function move(joint: Instance)
		-- What is held in a hand comes and goes on its own.
		if joint:IsA("JointInstance") and joint.Name ~= "RightGrip" then
			if joint.Part0 and isLimb[joint.Part0] then
				set(joint, "C0", outwards)
			end
			if joint.Part1 and isLimb[joint.Part1] then
				set(joint, "C1", outwards)
			end
		end
	end
	for _, child in parts.Character:GetChildren() do
		if child:IsA("BasePart") then
			for _, joint in child:GetChildren() do
				move(joint)
			end
		elseif child:IsA("Accoutrement") then
			for _, joint in child:GetDescendants() do
				move(joint)
			end
		end
	end
	return changes
end

--- Lets the others fit to what they do together with a new one, or without one that has ended. That takes a moment, in which one that
--- only starts over is back.
local function refitOthers(character: Model)
	task.defer(function()
		local factor = factorOf(character)
		local entries: { [string]: Entry } = table.clone(stretched[character] or {})
		for _, entry in entries do
			if not entry.Applied:FuzzyEq(factor) and not entry.Layer.Ended and entry.Layer.Refresh then
				entry.Layer.Refresh()
			end
		end
	end)
end

--- Stretches somebody for as long as a layer lasts. The effect is what it belongs to, of which everybody has one.
function Stretch.Apply(parts: Characters.Parts, layer: Looks.Layer, effect: string, factor: Vector3)
	local character = parts.Character
	local entries: { [string]: Entry } = stretched[character] or {}
	stretched[character] = entries
	local entry: Entry = { Factor = factor, Layer = layer, Applied = factor }
	entries[effect] = entry
	entry.Applied = factorOf(character)
	table.insert(layer.Cleanups, function()
		if entries[effect] == entry then
			entries[effect] = nil
			if next(entries) == nil and stretched[character] == entries then
				stretched[character] = nil
			end
			refitOthers(character)
		end
	end)
	if not loose[character] then
		Looks.Change(layer, changesOf(parts, factorOf(character)))
	end
	refitOthers(character)
end

--- What an older head is drawn with, which can be scaled without its part.
local function meshOf(parts: Characters.Parts): (BasePart?, SpecialMesh?)
	local head = parts.Character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil, nil
	end
	return head, head:FindFirstChildOfClass("SpecialMesh")
end

--- Whether somebody has a head that this can do something with.
function Stretch.CanHead(parts: Characters.Parts): boolean
	local _, mesh = meshOf(parts)
	return mesh ~= nil
end

--- What has to change for a head to be so many times as large.
local function headChangesOf(parts: Characters.Parts, factor: number): { Looks.Change }
	local changes: { Looks.Change } = {}
	local head, mesh = meshOf(parts)
	if not head or not mesh then
		return changes
	end
	local function set(instance: Instance, property: string, turn: (value: any) -> any)
		local value = turn(Looks.Original(instance, property))
		table.insert(changes, { Instance = instance, Property = property, Value = value })
	end
	local function grow(size: Vector3): Vector3
		return size * factor
	end
	-- The part stays, since it is what others hit. What is drawn goes up instead of into the chest.
	local up = Vector3.new(0, head.Size.Y / 2 * (factor - 1), 0)
	set(mesh, "Scale", grow)
	set(mesh, "Offset", function(offset: Vector3)
		return offset * factor + up
	end)
	for _, child in parts.Character:GetChildren() do
		local handle = if child:IsA("Accoutrement") then child:FindFirstChild("Handle") else nil
		if not handle or not handle:IsA("BasePart") then
			continue
		end
		local isOnHead = false
		for _, joint in handle:GetChildren() do
			if not joint:IsA("JointInstance") then
				continue
			end
			local isFirst = joint.Part0 == handle
			if (if isFirst then joint.Part1 else joint.Part0) ~= head then
				continue
			end
			isOnHead = true
			set(joint, if isFirst then "C0" else "C1", function(at: CFrame)
				return at.Rotation + at.Position * factor
			end)
			set(joint, if isFirst then "C1" else "C0", function(at: CFrame)
				return at.Rotation + at.Position * factor + up
			end)
		end
		if isOnHead then
			set(handle, "Size", grow)
			local own = handle:FindFirstChildOfClass("SpecialMesh")
			if own then
				set(own, "Offset", grow)
				-- Others are as large as their part.
				if own.MeshType == Enum.MeshType.FileMesh then
					set(own, "Scale", grow)
				end
			end
		end
	end
	return changes
end

--- Makes the head of somebody so many times as large for as long as a layer lasts, with what they wear on it.
function Stretch.ApplyToHead(parts: Characters.Parts, layer: Looks.Layer, factor: number)
	local character = parts.Character
	heads[character] = layer
	table.insert(layer.Cleanups, function()
		if heads[character] == layer then
			heads[character] = nil
		end
	end)
	if loose[character] then
		return
	end
	Looks.Change(layer, headChangesOf(parts, factor))
	local head = parts.Character:FindFirstChild("Head") :: BasePart
	Looks.Follow(layer, head, "Size")
	-- What they get later, such as a hat.
	local added = character.ChildAdded:Connect(function(child)
		if child:IsA("Accoutrement") then
			Looks.Refit(layer)
		end
	end)
	table.insert(layer.Cleanups, function()
		added:Disconnect()
	end)
end

-- Roblox remembers the size of a body from before it was scaled for the first time.
Bodies.BeforeScaling(function(character)
	if not stretched[character] and not heads[character] or loose[character] then
		return nil
	end
	loose[character] = true
	local function refreshAll()
		local layers: { Looks.Layer } = {}
		for _, entry in stretched[character] or {} do
			table.insert(layers, entry.Layer)
		end
		local head = heads[character]
		if head then
			table.insert(layers, head)
		end
		for _, layer in layers do
			if layer.Refresh and not layer.Ended then
				layer.Refresh()
			end
		end
	end
	refreshAll()
	return function()
		loose[character] = nil
		refreshAll()
	end
end)

return Stretch
