--!strict
--[[
	Puts characters into a pose on this device, on top of whatever animations the experience has, and gives their joints back to
	those afterwards. It works for both kinds of bodies, whether their joints are Motor6Ds or AnimationConstraints.

		joints = Joints.Find(character, { Neck = { "Neck" } }, joints)
		Joints.Write(joints.Neck, CFrame.Angles(-0.5, 0, 0), true)     -- in every PreSimulation
		Joints.LetGo(joints)
]]

--- A joint, the way that it lies in its part, what the animation did with it, and what was written into it last.
export type Joint = { Instance: any, Rest: CFrame, Back: CFrame, Clean: CFrame, Written: CFrame? }

--- By how much two turns can differ that are the same.
local SAME = 1e-5

local Joints = {}

local function new(instance: any, rest: CFrame): Joint
	return {
		Instance = instance,
		Rest = rest,
		Back = rest:Inverse(),
		Clean = instance.Transform,
		Written = nil,
	}
end

--- The joints of a body by the names that they are asked for, each with those that it can have there. Those that are known already
--- stay the same.
function Joints.Find(
	character: Model,
	wanted: { [string]: { string } },
	known: { [string]: Joint }
): { [string]: Joint }
	local joints: { [string]: Joint } = {}
	for _, part in character:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		for _, child in part:GetChildren() do
			for name, names in wanted do
				local joint: any = child
				if joints[name] or not table.find(names, child.Name) then
					continue
				elseif known[name] and known[name].Instance == child then
					joints[name] = known[name]
				elseif child:IsA("Motor6D") then
					joints[name] = new(joint, joint.C0.Rotation)
				elseif child:IsA("AnimationConstraint") and joint.Attachment0 then
					joints[name] = new(joint, joint.Attachment0.CFrame.Rotation)
				end
			end
		end
	end
	return joints
end

--- Puts a joint into a pose by the axes of the body, instead of or on top of what the animation does with it.
function Joints.Write(joint: Joint?, pose: CFrame, isOnTop: boolean)
	if joint and joint.Instance.Parent then
		local instance, written = joint.Instance, joint.Written
		-- An animation that isn't worked out in every frame leaves what was written there, which mustn't add up.
		if not written or not instance.Transform:FuzzyEq(written, SAME) then
			joint.Clean = instance.Transform
		end
		local turned = joint.Back * pose * joint.Rest
		local whole = if isOnTop then turned * joint.Clean else turned
		instance.Transform = whole
		joint.Written = whole
	end
end

--- Gives the joints back to the animations.
function Joints.LetGo(joints: { [string]: Joint })
	for _, joint in joints do
		if
			joint.Written
			and joint.Instance.Parent
			and joint.Instance.Transform:FuzzyEq(joint.Written, SAME)
		then
			joint.Instance.Transform = joint.Clean
		end
		joint.Written = nil
	end
end

return Joints
