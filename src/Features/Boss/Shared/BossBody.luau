--!strict
--!native
--[[
	How the giant of ;boss holds itself. Both the server, which has to know what a shot hits, and every device, which draws it, work
	out the same body from the same numbers, so nothing about its limbs is ever sent.

		local skeleton = BossBody.Read(model)              -- where the joints of an avatar are
		local places = BossBody.Place(skeleton, pose)      -- by part, from the ground between its feet

	A pose is a list of numbers, see FIELDS, that means the same for every avatar. Feet are given as places and not as angles: they
	stay on the ground while the body above them moves, and the knees follow.

	Avatars have fifteen parts, or six in the older kind of experiences. The places have the names of all fifteen either way. For six
	parts see BossOldBody, which makes the six out of them.
]]

local OldBody = require("./BossOldBody")

--- A joint, by the part that it moves.
export type Bone = {
	Part: string,
	To: string,
	C0: CFrame,
	C1: CFrame,
}

export type Skeleton = {
	--- Parents first, without legs.
	Bones: { Bone },
	--- By side, -1 for the left one, a leg from hip to foot.
	Legs: { [number]: { Bone } },
	Sizes: { [string]: Vector3 },
	--- Studs from the ground to the middle of the root, from hip to ankle, and from the ground to the top of the head.
	Hip: number,
	Leg: number,
	Height: number,
	--- By part, where it is while it only stands.
	Rests: { [string]: CFrame },
	--- For an avatar with six parts: what they are made after. Bones and Legs are those of its frame then, and the rest is its own.
	Old: OldBody.Shape?,
}

--- Degrees, unless something else is said. Forward and outward are positive on both sides.
export type Pose = {
	--- How far the hips are down and forward, as a part of the length of a leg.
	Low: number,
	Ahead: number,
	--- The hips: forward, to its left, and over to its right.
	Lean: number,
	Turn: number,
	Tip: number,
	--- The chest on top of them.
	Bend: number,
	Twist: number,
	Side: number,
	--- The head: down, to its left, and over to its right.
	Nod: number,
	Look: number,
	Cock: number,
	--- An arm: spread to the side, that raised to the front, turned inwards around itself, and its elbow.
	LeftUp: number,
	LeftOut: number,
	LeftIn: number,
	LeftElbow: number,
	RightUp: number,
	RightOut: number,
	RightIn: number,
	RightElbow: number,
	--- A foot, as parts of the length of a leg from where it stands: forward, up and out. Then how far its toes point down.
	LeftFront: number,
	LeftLift: number,
	LeftSpread: number,
	LeftToes: number,
	RightFront: number,
	RightLift: number,
	RightSpread: number,
	RightToes: number,
}

local BossBody = {
	--- For the legs of an avatar with six parts, see BossOldBody.
	SLIM = OldBody.SLIM,
}

BossBody.FIELDS = {
	"Low",
	"Ahead",
	"Lean",
	"Turn",
	"Tip",
	"Bend",
	"Twist",
	"Side",
	"Nod",
	"Look",
	"Cock",
	"LeftUp",
	"LeftOut",
	"LeftIn",
	"LeftElbow",
	"RightUp",
	"RightOut",
	"RightIn",
	"RightElbow",
	"LeftFront",
	"LeftLift",
	"LeftSpread",
	"LeftToes",
	"RightFront",
	"RightLift",
	"RightSpread",
	"RightToes",
}

--- What moves each part, for the bodies that this is for.
local TREE = {
	{ "LowerTorso", "HumanoidRootPart" },
	{ "UpperTorso", "LowerTorso" },
	{ "Head", "UpperTorso" },
	{ "LeftUpperArm", "UpperTorso" },
	{ "LeftLowerArm", "LeftUpperArm" },
	{ "LeftHand", "LeftLowerArm" },
	{ "RightUpperArm", "UpperTorso" },
	{ "RightLowerArm", "RightUpperArm" },
	{ "RightHand", "RightLowerArm" },
}
local LEGS = {
	[-1] = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
	[1] = { "RightUpperLeg", "RightLowerLeg", "RightFoot" },
}
--- Studs that a thigh and a shin have at least.
local LEAST_BONE = 0.05
--- How straight a leg can get. A straight one would snap back and forth.
local REACH = 0.995
--- How far knees point outwards.
local KNEES_OUT = 0.12

local rad = math.rad

--- Both parts of a joint, and where it is from each of them.
local function endsOf(joint: any): (Instance?, Instance?, CFrame, CFrame)
	if joint:IsA("Motor6D") then
		return joint.Part0, joint.Part1, joint.C0, joint.C1
	end
	local first, second = joint.Attachment0, joint.Attachment1
	if not first or not second then
		return nil, nil, CFrame.identity, CFrame.identity
	end
	return first.Parent, second.Parent, first.CFrame, second.CFrame
end

--- The same for one with six parts. Add takes on a part and what it hangs on.
local function readOld(
	model: Model,
	joints: { [string]: Bone },
	sizes: { [string]: Vector3 },
	rests: { [string]: CFrame },
	add: (name: string, to: string) -> Bone?
): Skeleton?
	for _, name in OldBody.LIMBS do
		add(name, if name == "Torso" then "HumanoidRootPart" else "Torso")
	end
	local head = model:FindFirstChild("Head")
	if not rests.Torso or not head or not head:IsA("BasePart") then
		return nil
	end
	sizes.Head = OldBody.HeadOf(head)
	local shape = OldBody.Shape(joints, rests, sizes)
	if not shape then
		return nil
	end
	local frame = shape.Frame
	return {
		Bones = frame.Bones,
		Legs = frame.Legs,
		Sizes = sizes,
		Hip = frame.Hip,
		Leg = frame.Leg,
		Height = frame.Height,
		Rests = rests,
		Old = shape,
	}
end

--- Finds the joints of an avatar with fifteen parts or six. Nil when it has others.
function BossBody.Read(model: Model): Skeleton?
	local joints: { [string]: Bone } = {}
	for _, instance in model:GetDescendants() do
		if instance:IsA("Motor6D") or instance:IsA("AnimationConstraint") then
			local first, second, from, to = endsOf(instance)
			if first and second and first.Parent == model and second.Parent == model then
				joints[second.Name] = { Part = second.Name, To = first.Name, C0 = from, C1 = to }
			end
		end
	end
	local sizes: { [string]: Vector3 } = {}
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			sizes[part.Name] = part.Size
		end
	end
	local rests: { [string]: CFrame } = { HumanoidRootPart = CFrame.identity }
	local bones: { Bone } = {}
	local function add(name: string, to: string): Bone?
		local bone = joints[name]
		if not bone or bone.To ~= to or not sizes[name] or not rests[to] then
			return nil
		end
		rests[name] = rests[to] * bone.C0 * bone.C1:Inverse()
		return bone
	end
	if not sizes.UpperTorso then
		return readOld(model, joints, sizes, rests, add)
	end
	for _, entry in TREE do
		local bone = add(entry[1], entry[2])
		if not bone then
			return nil
		end
		table.insert(bones, bone)
	end
	local legs: { [number]: { Bone } } = {}
	local low = math.huge
	for side, names in LEGS do
		legs[side] = {}
		for index, name in names do
			local bone = add(name, names[index - 1] or "LowerTorso")
			if not bone then
				return nil
			end
			table.insert(legs[side], bone)
		end
		local foot = names[3]
		low = math.min(low, rests[foot].Position.Y - sizes[foot].Y / 2)
	end
	local leg = legs[-1]
	local hip = (rests.LowerTorso * leg[1].C0).Position
	local ankle = (rests[leg[2].Part] * leg[3].C0).Position
	return {
		Bones = bones,
		Legs = legs,
		Sizes = sizes,
		Hip = -low,
		Leg = math.max(hip.Y - ankle.Y, 0.1),
		Height = rests.Head.Position.Y + sizes.Head.Y / 2 - low,
		Rests = rests,
	}
end

--- Everything at zero, but for what is given.
function BossBody.Pose(given: { [string]: number }?): Pose
	local pose: { [string]: number } = {}
	for _, field in BossBody.FIELDS do
		pose[field] = if given then given[field] or 0 else 0
	end
	return pose :: any
end

--- Part of the way from one pose to another, into the last one.
function BossBody.Mix(from: Pose, to: Pose, share: number, into: Pose)
	local first: { [string]: number }, second: { [string]: number } = from :: any, to :: any
	local mixed: { [string]: number } = into :: any
	for _, field in BossBody.FIELDS do
		mixed[field] = first[field] + (second[field] - first[field]) * share
	end
end

--- The turn of an arm, which is spread first and raised then. Side is 1 for the right one.
local function arm(up: number, out: number, inwards: number, side: number): CFrame
	return CFrame.Angles(rad(up), 0, 0)
		* CFrame.Angles(0, 0, rad(out) * side)
		* CFrame.Angles(0, rad(inwards) * side, 0)
end

--- A frame that hangs down along a way, with its front as near as can be to another.
local function hang(position: Vector3, down: Vector3, front: Vector3): CFrame
	local up = -down
	local right = front:Cross(up)
	right = if right.Magnitude > 1e-4 then right.Unit else Vector3.xAxis
	return CFrame.fromMatrix(position, right, up, right:Cross(up))
end

--- Bends a leg so that its ankle gets to a place.
local function bend(
	skeleton: Skeleton,
	places: { [string]: CFrame },
	side: number,
	offset: Vector3,
	toes: number
)
	local upper, lower, foot = table.unpack(skeleton.Legs[side])
	local rests = skeleton.Rests
	local lift = Vector3.new(0, skeleton.Hip, 0)
	local hip = (places.LowerTorso * upper.C0).Position
	local restHip = (rests.LowerTorso * upper.C0).Position
	local restKnee = (rests[upper.Part] * lower.C0).Position
	local restAnkle = (rests[lower.Part] * foot.C0).Position
	-- Some avatars have hardly any legs, or knees where their hips are.
	local first = math.max((restKnee - restHip).Magnitude, LEAST_BONE)
	local second = math.max((restAnkle - restKnee).Magnitude, LEAST_BONE)
	-- As the foot turns around its toes, the ankle goes up.
	local heel = skeleton.Sizes[foot.Part].Z * 0.35 * math.sin(rad(math.max(toes, 0)))
	local ankle = restAnkle + lift + offset + Vector3.new(0, heel, 0)
	local way = ankle - hip
	local long = math.max(math.min(way.Magnitude, (first + second) * REACH), math.abs(first - second) + 0.01)
	local straight = if way.Magnitude > 1e-3 then way.Unit else -Vector3.yAxis
	ankle = hip + straight * long
	-- The knee goes to where the hips face, and a little out.
	local ahead = places.LowerTorso.LookVector
		+ places.LowerTorso.RightVector * (KNEES_OUT * side + offset.X / skeleton.Leg)
	ahead -= straight * ahead:Dot(straight)
	ahead = if ahead.Magnitude > 1e-3 then ahead.Unit else -Vector3.zAxis
	local cosine = (first * first + long * long - second * second) / (2 * first * long)
	local angle = math.acos(math.clamp(cosine, -1, 1))
	local knee = hip + (straight * math.cos(angle) + ahead * math.sin(angle)) * first
	places[upper.Part] = hang(hip, (knee - hip).Unit, ahead) * upper.C1:Inverse()
	places[lower.Part] = hang(knee, (ankle - knee).Unit, ahead) * lower.C1:Inverse()
	-- Flat on the ground, turned as the hips are.
	local look = places.LowerTorso.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 1e-3 then look.Unit else -Vector3.zAxis
	places[foot.Part] = CFrame.lookAlong(ankle, look) * CFrame.Angles(-rad(toes), 0, 0) * foot.C1:Inverse()
end

--- By part, where it is from the ground between its feet, with its front to -Z. Into is used again when it is given.
function BossBody.Place(skeleton: Skeleton, pose: Pose, into: { [string]: CFrame }?): { [string]: CFrame }
	local places = into or {}
	local old = skeleton.Old
	-- What the joints are worked out for: the body itself, or the frame of one with six parts.
	local body: Skeleton = if old then old.Frame :: any else skeleton
	local leg = skeleton.Leg
	places.HumanoidRootPart = CFrame.new(0, skeleton.Hip, 0)
	local moves: { [string]: CFrame } = {
		LowerTorso = CFrame.new(0, -pose.Low * leg, -pose.Ahead * leg)
			* CFrame.Angles(0, rad(pose.Turn), 0)
			* CFrame.Angles(-rad(pose.Lean), 0, -rad(pose.Tip)),
		UpperTorso = CFrame.Angles(0, rad(pose.Twist), 0)
			* CFrame.Angles(-rad(pose.Bend), 0, -rad(pose.Side)),
		Head = CFrame.Angles(0, rad(pose.Look), 0) * CFrame.Angles(-rad(pose.Nod), 0, -rad(pose.Cock)),
		LeftUpperArm = arm(pose.LeftUp, pose.LeftOut, pose.LeftIn, -1),
		LeftLowerArm = CFrame.Angles(rad(pose.LeftElbow), 0, 0),
		RightUpperArm = arm(pose.RightUp, pose.RightOut, pose.RightIn, 1),
		RightLowerArm = CFrame.Angles(rad(pose.RightElbow), 0, 0),
	}
	for _, bone in body.Bones do
		local move = moves[bone.Part] or CFrame.identity
		places[bone.Part] = places[bone.To] * bone.C0 * move * bone.C1:Inverse()
	end
	local left = Vector3.new(-pose.LeftSpread, pose.LeftLift, -pose.LeftFront) * leg
	local right = Vector3.new(pose.RightSpread, pose.RightLift, -pose.RightFront) * leg
	if old then
		OldBody.Fit(old, places, {
			Arms = {
				[-1] = arm(pose.LeftUp, pose.LeftOut, 0, -1),
				[1] = arm(pose.RightUp, pose.RightOut, 0, 1),
			},
			Feet = { [-1] = left, [1] = right },
		})
	else
		bend(skeleton, places, -1, left, pose.LeftToes)
		bend(skeleton, places, 1, right, pose.RightToes)
	end
	return places
end

--- How far a ray goes until it is in a box that is so much larger than its size on every side, or nil. Seen from the box.
local function intoBox(from: Vector3, way: Vector3, size: Vector3, grow: number): number?
	local first, last = 0, math.huge
	for _, axis in { "X", "Y", "Z" } do
		local at: number, goes: number = (from :: any)[axis], (way :: any)[axis]
		local half = (size :: any)[axis] / 2 + grow
		if math.abs(goes) < 1e-6 then
			if math.abs(at) > half then
				return nil
			end
			continue
		end
		local near, far = (-half - at) / goes, (half - at) / goes
		if near > far then
			near, far = far, near
		end
		first, last = math.max(first, near), math.min(last, far)
		if first > last then
			return nil
		end
	end
	return first
end

--- The first part of a body that a ray hits, and after how many studs. Stand is where the ground between its feet is, and grow
--- how many studs next to it still count.
function BossBody.Cast(
	skeleton: Skeleton,
	places: { [string]: CFrame },
	stand: CFrame,
	from: Vector3,
	way: Vector3,
	grow: number
): (string?, number)
	local start, along = stand:PointToObjectSpace(from), stand:VectorToObjectSpace(way)
	local found: string?, best = nil, math.huge
	for name, place in places do
		local size = skeleton.Sizes[name]
		if not size or name == "HumanoidRootPart" then
			continue
		end
		local at = intoBox(place:PointToObjectSpace(start), place:VectorToObjectSpace(along), size, grow)
		if at and at < best then
			found, best = name, at
		end
	end
	return found, best
end

return BossBody
