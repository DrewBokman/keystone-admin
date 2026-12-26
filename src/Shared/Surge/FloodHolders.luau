--!strict
--[[
	Whether something else has somebody, so that a flood leaves them alone. The device of a player asks before it lets the water
	move them, and the server before it says what the water costs. Both have to say the same: whoever isn't moved can't get out
	of the way of what drifts in the water, and can't come up for air.
]]

local Holders = {
	--- Effects that hold a character or move it by themselves. Not those that only push it for a moment.
	EFFECTS = {
		"Carry",
		"Devour",
		"Float",
		"Fly",
		"Freeze",
		"GameHold",
		"Ice",
		"Jail",
		"Launch",
		"Noclip",
		"Refuge",
		"Ride",
		"Stun",
		"Swing",
		"Whirl",
	},
}

--- What moves only what its first attachment is on, what ties two things together, and their predecessors.
local PULLS = { "AlignPosition", "LinearVelocity", "LineForce" }
local TIES = { "RodConstraint", "RopeConstraint" }
local OLD = { "BodyPosition", "BodyVelocity", "RocketPropulsion" }

local function isAny(instance: Instance, classNames: { string }): boolean
	for _, className in classNames do
		if instance:IsA(className) then
			return true
		end
	end
	return false
end

--- Whether a joint moves a character right now. Many experiences keep one there that is switched off, and what follows somebody,
--- such as a pet, is tied to them as well.
local function moves(joint: any, character: Instance): boolean
	if isAny(joint, PULLS) then
		local first: Attachment? = joint.Attachment0
		return joint.Enabled == true and first ~= nil and first:IsDescendantOf(character)
	end
	return isAny(joint, TIES) and joint.Enabled == true
end

--- Whether a root part is fixed, or tied to something that moves it. IsOurs is asked about joints that don't count.
function Holders.HasJoint(root: BasePart, isOurs: ((joint: Instance) -> boolean)?): boolean
	if root.Anchored or root:IsGrounded() then
		return true
	end
	local character = root.Parent or root
	for _, joint in root:GetJoints() do
		if not (isOurs and isOurs(joint)) and moves(joint, character) then
			return true
		end
	end
	for _, child in root:GetChildren() do
		if isAny(child, OLD) then
			return true
		end
	end
	return false
end

return Holders
