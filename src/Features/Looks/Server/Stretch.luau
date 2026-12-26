--!strict
--[[
	Makes older bodies with six parts wider or flatter, for ;width and ;paper. Newer ones have values for that, and Roblox does the rest.
	Here every part of the body gets another size, and the joints and whatever is attached move along, so that nothing comes apart.

		Stretch.Apply(parts, layer, "Width", Vector3.new(2, 1, 1))

	The head keeps its shape, as on newer bodies. Two of these at once are multiplied.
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

-- Roblox remembers the size of a body from before it was scaled for the first time.
Bodies.BeforeScaling(function(character)
	local entries = stretched[character]
	if not entries or loose[character] then
		return nil
	end
	loose[character] = true
	local function refreshAll()
		local layers: { Looks.Layer } = {}
		for _, entry in stretched[character] or {} do
			table.insert(layers, entry.Layer)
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
