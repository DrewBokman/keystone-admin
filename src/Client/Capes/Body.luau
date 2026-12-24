--!strict
--[[
	Where a cape hangs, how large it is, and where the legs of its wearer are. All of it is read from the strips
	that the server made and from the parts of the body, so every kind and size of body works.
]]

local Shape = require(script.Parent.Parent.Parent.Shared.CapeShape)
local Solver = require(script.Parent.Solver)

export type Body = {
	Character: Instance,
	Torso: BasePart,
	--- What the server made, from the shoulders down.
	Strips: { BasePart },
	Joints: { Motor6D },
	--- The middle of the top edge on the torso.
	Offset: CFrame,
	Scale: number,
	Widen: number,
	--- The parts of the legs, and the column of the cape that each belongs to.
	Legs: { BasePart },
	Sides: { number },
}

local STRIPS = { "Cape", "Cape2", "Cape3" }
local LEGS: { [string]: number } = {
	["Left Leg"] = 1,
	LeftUpperLeg = 1,
	LeftLowerLeg = 1,
	["Right Leg"] = 3,
	RightUpperLeg = 3,
	RightLowerLeg = 3,
}

local Body = {}

--- Reads a cape, or nil while parts of it aren't here. With streaming, parts come and go while the folder stays.
function Body.Find(folder: Instance): Body?
	local character = folder.Parent
	local strips: { BasePart } = {}
	local joints: { Motor6D } = {}
	for _, name in STRIPS do
		local strip = folder:FindFirstChild(name)
		local joint = strip and strip:FindFirstChild("CapeJoint")
		if not strip or not strip:IsA("BasePart") or not joint or not joint:IsA("Motor6D") then
			return nil
		end
		table.insert(strips, strip)
		table.insert(joints, joint)
	end
	local torso = joints[1].Part0
	if not character or not torso or not torso.Parent then
		return nil
	end
	local height = (joints[1].C1.Y - joints[2].C0.Y) * #strips
	local scale = height / Shape.Height
	return {
		Character = character,
		Torso = torso,
		Strips = strips,
		Joints = joints,
		Offset = CFrame.new(joints[1].C0.Position),
		Scale = scale,
		Widen = strips[1].Size.X / (2 * Shape.Rest(0, Shape.Columns).x * scale),
		Legs = {},
		Sides = {},
	}
end

--- Where the ends of the strips are in the space of the cape, from the shoulders down. Turns are those of the
--- joints. Without them it is the cape as the server made it.
function Body.GetLine(body: Body, turns: { CFrame }?): { vector }
	local line: { vector } = {}
	local length = Shape.Height * body.Scale / #body.Joints
	local turned, at = CFrame.identity, vector.zero
	for index, joint in body.Joints do
		turned *= joint.C0.Rotation
		if turns then
			turned *= turns[index]
		end
		local up = turned.UpVector
		at -= vector.create(up.X, up.Y, up.Z) * length
		line[index] = at
	end
	return line
end

--- Looks for the legs again. They can arrive later than the cape, and change with the avatar.
function Body.FindLegs(body: Body)
	table.clear(body.Legs)
	table.clear(body.Sides)
	for name, side in LEGS do
		local part = body.Character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			table.insert(body.Legs, part)
			table.insert(body.Sides, side)
		end
	end
end

--- Tells the cape where the legs are now. Frame is where the cape hangs.
function Body.ReadLegs(body: Body, frame: CFrame, cloth: Solver.Cloth)
	local legs = cloth.Legs
	local at = 0
	for index, part in body.Legs do
		local place = frame:ToObjectSpace(part.CFrame)
		local position, up, size = place.Position, place.UpVector, part.Size
		local half = size.Y / 2
		legs[at + 1], legs[at + 2] = position.Y + up.Y * half, position.Z + up.Z * half
		legs[at + 3], legs[at + 4] = -up.Y * size.Y, -up.Z * size.Y
		legs[at + 5], legs[at + 6] = size.Z / 2, body.Sides[index]
		at += 6
	end
	cloth.LegCount = at
end

return Body
