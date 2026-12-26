--!strict
--!native
--[[
	The giant of ;boss with six parts, for experiences whose people have such bodies. BossBody uses it, nobody else has to.

	The poses are made for elbows, knees and a waist. So there is a frame of fifteen joints in here that has the measures of the six
	parts and that nobody sees. It takes the pose, and Fit lays the six parts along it:

		the torso  from the hips to the neck, turned partly as the hips and partly as the chest
		the head   on top of it, facing where it would, so that its eyes meet the people below
		the arms   straight to where the hands would be, but around the head and not through the chest
		the legs   from the foot to the hips. When it crouches they are too long: they slide up into the torso as far as that hides
		           them, and for the rest the feet go further apart

	Afterwards the names of the fifteen parts are places on the six, for all who ask where a hand or the chest is. They have no size, so
	nothing can hit them.
]]

--- A joint, by the part that it moves.
type Bone = { Part: string, To: string, C0: CFrame, C1: CFrame }
type Places = { [string]: CFrame }

--- The frame, which is a skeleton of BossBody.
export type Frame = {
	Bones: { Bone },
	Legs: { [number]: { Bone } },
	Sizes: { [string]: Vector3 },
	Hip: number,
	Leg: number,
	Height: number,
	Rests: { [string]: CFrame },
}

--- What Fit has to know about the pose besides the frame, by side, -1 for the left one: how an arm is held, without its elbow, seen
--- from the chest, and how far a foot is from where it stands.
export type Hold = { Arms: { [number]: CFrame }, Feet: { [number]: Vector3 } }

export type Shape = {
	Frame: Frame,
	--- Where the neck is, from the torso and from the head.
	Neck: Vector3,
	Chin: Vector3,
	--- By side: the box of an arm and of a leg, also of one that the avatar doesn't have. Shoulder is what an arm turns around, from the
	--- middle of the torso, and Hip the middle of the upper end of a leg.
	Arms: { [number]: { Size: Vector3, Shoulder: Vector3 } },
	Legs: { [number]: { Size: Vector3, Hip: Vector3, Foot: Vector3 } },
	Torso: Vector3,
	Head: Vector3,
}

local OldBody = {
	LIMBS = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" },
	--- How much of their width and depth legs are drawn with. They are as thick as the torso, and where they are inside of it both
	--- would flicker otherwise.
	SLIM = Vector3.new(0.96, 1, 0.96),
}

--- By side, how names begin.
local SIDES: { [number]: string } = { [-1] = "Left", [1] = "Right" }
--- How much larger Roblox draws the head of such a body than its part is deep, when its mesh doesn't say it.
local USUAL_HEAD = 1.25
--- How much of the torso would be below a waist, and which share of the way from there the chest turns all of it.
local WAIST, TURNS = 0.2, 0.62
--- From where on its length an arm turns, and where the elbow, the wrist and the middle of the hand would be on the rest.
local SHOULDER, ELBOW, WRIST, HAND = 0.25, 0.5, 0.86, 0.92
--- How high an ankle would be, as a share of a leg.
local ANKLE = 0.12
--- The furthest that the head turns away from the torso, and how deep it sinks into that meanwhile, so that no gap opens.
local NECK, SINKS = math.rad(62), 0.2
--- How far an arm points inwards at most, beside the body and in front of it, as a share of its length.
local INWARD, CROSSING = 0.1, 0.46
--- How deep a fist can be in the ground, as a share of an arm, and how much of a leg can come out of the back of the torso that it has
--- slid into, as a share of a leg.
local DIPS, SHOWS = 0.05, 0.13
--- The most of a leg that can be in the torso.
local MOST = 0.7
--- How fast that becomes less when the leg turns away from the torso, where more than a bit would show.
local EASE = 2.2
--- Without knees and a waist it would lie on the ground when it crouches as deep as others and bows as far. The larger STIFF is the less
--- far the hips go down, above all when others only bend their knees a little, as in a walk: straight legs stay straight then. How far
--- it bows as the others do, in radians, and how much of the rest.
local STIFF = 0.5
local BOWS, FURTHER = math.rad(36), 0.72
--- Shares of a leg from the ground up to which a fist counts as one that is on it.
local GROUND = 0.3
--- How far to its own side a foot starts when the hips come down to it, as a share of a leg. It goes the way that it is off the hip then,
--- so the smaller this is the more it goes ahead or back instead.
local ASIDE = 0.15
--- Without a knee a foot that is lifted a little, as in a step, only makes the hips get in its way. Up to which lift it stays on the
--- ground, and from which one on it is as high as with a knee. Shares of a leg.
local SMALL, LARGE = 0.4, 0.85
--- How high a foot is, as a share of a leg, when it only gets out of the way ahead and not to its side anymore.
local AHEAD = 0.12
--- How much a raised arm points where its elbow is, instead of the hand, so that fists are over the shoulders and not behind them.
local RAISES = 0.75
--- How far feet are on their way out, as a share of a leg, when they only had to start.
local EARLY = 0.3
--- How often a leg is laid to find where its foot goes.
local TRIES = 7

local FLAT = Vector3.new(1, 0, 1)

--- How large the head of such a body is drawn. Its part is a block that is wider than what people see.
function OldBody.HeadOf(head: BasePart): Vector3
	local size = head.Size
	if head:IsA("MeshPart") then
		return size
	end
	local mesh = head:FindFirstChildOfClass("SpecialMesh")
	if mesh and mesh.MeshType == Enum.MeshType.Head then
		local wide = math.min(size.X, size.Z)
		return Vector3.new(wide * mesh.Scale.X, size.Y * mesh.Scale.Y, wide * mesh.Scale.Z)
	elseif size.X > size.Z * 1.5 then
		return Vector3.new(size.Z, size.Y, size.Z) * USUAL_HEAD
	end
	return size
end

--- The frame and the measures of a body. Bones are its joints by the part that they move, rests where they hold them, and sizes those
--- of all its parts. Nil without a torso or head. An arm or leg that is missing leaves its place empty.
function OldBody.Shape(
	bones: { [string]: Bone },
	rests: { [string]: CFrame },
	sizes: { [string]: Vector3 }
): Shape?
	local torso, head, neck = rests.Torso, rests.Head, bones.Head
	if not torso or not head or not neck then
		return nil
	end
	local trunk = sizes.Torso
	local bottom = torso.Position.Y - trunk.Y / 2
	local middle = Vector3.new(torso.Position.X, bottom, torso.Position.Z)
	local joined: { Bone } = {}
	local frame: Frame = {
		Bones = joined,
		Legs = {},
		Sizes = {},
		Hip = 0,
		Leg = 0,
		Height = 0,
		Rests = { HumanoidRootPart = CFrame.identity },
	}
	--- Adds a part of the frame between two heights, that turns around a place. It has no turn of its own.
	local function add(
		name: string,
		to: string,
		pivot: Vector3,
		from: number,
		till: number,
		wide: Vector3
	): Bone
		local place = Vector3.new(pivot.X, (from + till) / 2, pivot.Z)
		frame.Rests[name] = CFrame.new(place)
		frame.Sizes[name] = Vector3.new(wide.X, math.abs(till - from), wide.Z)
		return {
			Part = name,
			To = to,
			C0 = CFrame.new(pivot - frame.Rests[to].Position),
			C1 = CFrame.new(pivot - place),
		}
	end
	local waist, top = bottom + trunk.Y * WAIST, bottom + trunk.Y
	table.insert(joined, add("LowerTorso", "HumanoidRootPart", middle, bottom, waist, trunk))
	table.insert(
		joined,
		add("UpperTorso", "LowerTorso", middle * FLAT + Vector3.yAxis * waist, waist, top, trunk)
	)
	local joint = (torso * neck.C0).Position
	table.insert(joined, add("Head", "UpperTorso", joint, joint.Y, joint.Y + sizes.Head.Y, sizes.Head))

	local shape: Shape = {
		Frame = frame,
		Neck = neck.C0.Position,
		Chin = neck.C1.Position,
		Arms = {},
		Legs = {},
		Torso = trunk,
		Head = sizes.Head,
	}
	local ground = math.huge
	for side, own in SIDES do
		local other = SIDES[-side]
		--- A limb, or the one of the other side for one that is missing, or a block as Roblox has them.
		local function limb(name: string, usual: Vector3): (Vector3, Vector3)
			local size = sizes[`{own} {name}`] or sizes[`{other} {name}`] or Vector3.new(0.5, 1, 1) * trunk
			local rest, across = rests[`{own} {name}`], rests[`{other} {name}`]
			if rest then
				return size, rest.Position
			elseif across then
				local place = across.Position
				return size, Vector3.new(2 * middle.X - place.X, place.Y, place.Z)
			end
			return size, middle + usual * trunk
		end
		local size, place = limb("Arm", Vector3.new(side * 0.75, 0.5, 0))
		local long = size.Y * (1 - SHOULDER)
		local shoulder = place + Vector3.new(0, size.Y * (0.5 - SHOULDER), 0)
		local function down(share: number): number
			return shoulder.Y - long * share
		end
		local function at(share: number): Vector3
			return Vector3.new(shoulder.X, down(share), shoulder.Z)
		end
		table.insert(joined, add(`{own}UpperArm`, "UpperTorso", shoulder, down(ELBOW), shoulder.Y, size))
		table.insert(joined, add(`{own}LowerArm`, `{own}UpperArm`, at(ELBOW), down(WRIST), down(ELBOW), size))
		table.insert(
			joined,
			add(`{own}Hand`, `{own}LowerArm`, at(WRIST), down(2 * HAND - WRIST), down(WRIST), size)
		)
		shape.Arms[side] = { Size = size, Shoulder = shoulder - torso.Position }

		size, place = limb("Leg", Vector3.new(side * 0.25, -0.5, 0))
		local floor = place.Y - size.Y / 2
		local hip = Vector3.new(place.X, bottom, place.Z)
		local ankle = floor + size.Y * ANKLE
		local knee = (bottom + ankle) / 2
		frame.Legs[side] = {
			add(`{own}UpperLeg`, "LowerTorso", hip, knee, bottom, size),
			add(`{own}LowerLeg`, `{own}UpperLeg`, Vector3.new(hip.X, knee, hip.Z), ankle, knee, size),
			add(`{own}Foot`, `{own}LowerLeg`, Vector3.new(hip.X, ankle, hip.Z), floor, ankle, size),
		}
		shape.Legs[side] =
			{ Size = size, Hip = hip - torso.Position, Foot = Vector3.new(hip.X, floor, hip.Z) }
		ground = math.min(ground, floor)
		frame.Leg = math.max(frame.Leg, bottom - ankle, 0.1)
	end
	frame.Hip = -ground
	frame.Height = head.Position.Y + sizes.Head.Y / 2 - ground
	return shape
end

--- A frame that hangs down along a way, with its right side as near as can be to another.
local function hang(position: Vector3, down: Vector3, right: Vector3): CFrame
	right -= down * right:Dot(down)
	right = if right.Magnitude > 1e-3 then right.Unit else down:Cross(Vector3.zAxis).Unit
	return CFrame.fromMatrix(position, right, -down, right:Cross(-down))
end

--- How far the lower end of a limb reaches below its middle.
local function edge(limb: CFrame, size: Vector3): number
	return (math.abs(limb.RightVector.Y) * size.X + math.abs(limb.LookVector.Y) * size.Z) / 2
end

--- How much of a leg fits into the torso above the hip before a corner of it comes out of the back, the belly or the side.
local function hides(shape: Shape, side: number, torso: CFrame, limb: CFrame): number
	local size, trunk, hip = shape.Legs[side].Size, shape.Torso, shape.Legs[side].Hip
	local up = torso:VectorToObjectSpace(limb.UpVector)
	local right, back =
		torso:VectorToObjectSpace(limb.RightVector), torso:VectorToObjectSpace(-limb.LookVector)
	--- By how far a corner is inside when the leg doesn't go in at all, and how fast it comes out.
	local function before(room: number, goes: number): number
		goes = math.max(goes, 0)
		return math.max(room, 0) / math.max(goes, 0.05) + size.Y * SHOWS / (1 + EASE * goes * (1 + 3 * goes))
	end
	local deep = trunk.Z / 2 - (math.abs(right.Z) * size.X + math.abs(back.Z) * size.Z) / 2
	local wide = trunk.X / 2 - math.abs(hip.X) - (math.abs(right.X) * size.X + math.abs(back.X) * size.Z) / 2
	return math.min(before(deep, math.abs(up.Z)), before(wide, up.X * side), size.Y * MOST)
end

--[[
	Lays a leg from the foot to the hip. Foot is the middle of its sole when it stands upright there. A leg that is too long goes up into
	the torso, but only as far as that hides it, which depends on the angle between both: its upper corner comes out of the back
	otherwise. So the foot goes to where the rest of the leg fits: to its own side on the ground, and ahead when it is lifted. All of
	that changes smoothly with the pose, or feet would jump.
]]
local function step(shape: Shape, side: number, torso: CFrame, hips: CFrame, foot: Vector3): CFrame
	local leg = shape.Legs[side]
	local size = leg.Size
	local long = size.Y
	local hip = torso * leg.Hip
	local from = (foot - hip) * FLAT
	local away = from.Magnitude
	local back = -torso.LookVector
	--- A leg from the hip, turned around itself so that its front and its back stay inside of those of the torso.
	local function lay(down: Vector3): CFrame
		local both = down - torso.UpVector
		local right = torso.RightVector
		local least = right - both * (2 * right:Dot(both) / math.max(both:Dot(both), 1e-3))
		return hang(hip, down, back:Cross(down) + least * math.abs(down:Dot(back)))
	end
	local lifted = math.clamp(foot.Y / long / AHEAD, 0, 1)
	local right, ahead = hips.RightVector * FLAT, hips.LookVector * FLAT
	local aside = from
		+ right * (side * ASIDE * long * (1 - lifted) - from:Dot(right) * lifted)
		+ ahead * (ASIDE * long * lifted)
	aside = if aside.Magnitude > 1e-3 then aside.Unit else Vector3.xAxis * side
	local along = from:Dot(aside)
	local way = foot - hip
	local limb = torso
	for _ = 1, TRIES do
		local down = if way.Magnitude > 1e-3 then way.Unit else -torso.UpVector
		limb = lay(down)
		local hidden = hides(shape, side, torso, limb)
		-- It stands on the edge of its sole, which is higher the more it leans.
		local height = foot.Y + edge(limb, size) - hip.Y
		local least, most = long - hidden, long
		local now = math.sqrt(away * away + height * height)
		local to = from
		-- The way out grows with the root of how far the hips sink, which is a jump at first. So it starts a bit earlier.
		local soon = (EARLY * long) ^ 2
		local short = least * least - height * height
		local reach = if short > soon
			then math.sqrt(short)
			else math.max(short + soon, 0) / (2 * EARLY * long)
		if reach > away then
			to += aside * (math.sqrt(math.max(along * along + reach * reach - away * away, 0)) - along)
		elseif now > most then
			to *= math.sqrt(math.max(most * most - height * height, 0)) / math.max(away, 1e-3)
		end
		way = way:Lerp(to + Vector3.new(0, height, 0), 0.7)
	end
	local down = if way.Magnitude > 1e-3 then way.Unit else -torso.UpVector
	limb = lay(down)
	local reach = way.Magnitude
	if down.Y < -0.2 then
		reach = (foot.Y + edge(limb, size) - hip.Y) / down.Y
	end
	-- It never comes off the hip, even if it doesn't get to the ground then.
	return limb + down * (math.min(reach, long) - long / 2)
end

--- Lays an arm from the shoulder to where the hand would be.
local function reach(shape: Shape, side: number, torso: CFrame, hand: Vector3, held: CFrame): CFrame
	local arm = shape.Arms[side]
	local size = arm.Size
	local shoulder = torso * arm.Shoulder
	local long = size.Y * (1 - SHOULDER)
	local way = torso:VectorToObjectSpace(hand - shoulder)
	way = if way.Magnitude > 1e-3 then way.Unit else -Vector3.yAxis
	-- In front of it there is room between both arms, but beside it there are the chest and the head.
	local room = INWARD + (CROSSING - INWARD) * math.clamp(-way.Z / 0.7, 0, 1)
	if way.X * side < -room then
		local rest = Vector3.new(0, way.Y, way.Z)
		rest = if rest.Magnitude > 1e-3 then rest.Unit else -Vector3.zAxis
		way = rest * math.sqrt(1 - room * room) - Vector3.new(room * side, 0, 0)
	end
	way = torso:VectorToWorldSpace(way)
	local limb = hang(shoulder, way, held.RightVector)
	-- Fists hit the ground and don't go into it.
	local low = (edge(limb, size) - DIPS * size.Y - shoulder.Y) / long
	if way.Y < low and low < 1 then
		local flat = way * FLAT
		flat = if flat.Magnitude > 1e-3 then flat.Unit else torso.LookVector * FLAT
		way = (flat.Unit * math.sqrt(1 - low * low) + Vector3.new(0, low, 0)).Unit
		limb = hang(shoulder, way, held.RightVector)
	end
	return limb * CFrame.new(0, size.Y * (SHOULDER - 0.5), 0)
end

--- Where the sole of a foot is, and without a small lift.
local function footOf(shape: Shape, side: number, away: Vector3): Vector3
	local lift = math.max(away.Y / shape.Frame.Leg, 0)
	local share = math.clamp((lift - SMALL) / (LARGE - SMALL), 0, 1)
	share *= share * (3 - 2 * share)
	return shape.Legs[side].Foot + Vector3.new(away.X, shape.Frame.Hip + away.Y * share, away.Z)
end

--- Lays the six parts along the frame, which is in the places already, and makes places on them out of those.
function OldBody.Fit(shape: Shape, places: Places, hold: Hold)
	local frame, trunk = shape.Frame, shape.Torso
	local lower, upper = places.LowerTorso, places.UpperTorso
	local hips = lower * Vector3.new(0, -frame.Sizes.LowerTorso.Y / 2, 0)
	local top = upper * Vector3.new(0, frame.Sizes.UpperTorso.Y / 2, 0)
	local up = if (top - hips).Magnitude > 1e-3 then (top - hips).Unit else lower.UpVector
	local bow = math.acos(math.clamp(up.Y, -1, 1))
	if bow > BOWS then
		local less = BOWS + (bow - BOWS) * FURTHER
		up = (up * FLAT).Unit * math.sin(less) + Vector3.new(0, math.cos(less), 0)
	end
	local low = (frame.Hip + frame.Rests.LowerTorso.Position.Y - frame.Sizes.LowerTorso.Y / 2 - hips.Y)
		/ frame.Leg
	local higher = if low > 0 then low * STIFF / (low + STIFF) * frame.Leg else 0
	hips += Vector3.new(0, higher, 0)
	local torso = hang(hips, -up, lower.RightVector:Lerp(upper.RightVector, TURNS))
		* CFrame.new(0, trunk.Y / 2, 0)
	-- But never so high that a foot doesn't get to where it is.
	local feet: { [number]: Vector3 } = {}
	local far = 0
	for side in SIDES do
		local foot, size = footOf(shape, side, hold.Feet[side]), shape.Legs[side].Size
		feet[side] = foot
		local hip = torso * shape.Legs[side].Hip
		local away = math.min(((foot - hip) * FLAT).Magnitude / size.Y, 1)
		far = math.max(far, hip.Y - foot.Y - math.sqrt(1 - away * away) * size.Y - away * size.Z / 2)
	end
	torso -= Vector3.new(0, far, 0)
	higher = math.max(higher - far, 0)
	-- Nor so high that a fist that belongs on the ground hangs above it.
	local misses = 0
	for side, own in SIDES do
		local arm, hand = shape.Arms[side], places[`{own}Hand`].Position
		local shoulder = torso * arm.Shoulder
		local long = arm.Size.Y * (1 - SHOULDER)
		local tip = shoulder.Y + (hand - shoulder).Unit.Y * long
		local near = math.clamp(2 - hand.Y / (GROUND * frame.Leg), 0, 1)
		misses = math.max(misses, (tip - math.max(hand.Y - long * (1 - HAND), 0)) * near)
	end
	torso -= Vector3.new(0, math.min(misses, higher), 0)
	places.Torso = torso

	local turned = torso.Rotation:ToObjectSpace(places.Head.Rotation)
	local axis, angle = turned:ToAxisAngle()
	local much = math.min(math.abs(angle), NECK) * math.sign(angle)
	local sinks = SINKS * shape.Head.Z * math.sin(math.abs(much))
	places.Head = torso
		* CFrame.new(shape.Neck - Vector3.new(0, sinks, 0))
		* (if math.abs(much) > 1e-4 then CFrame.fromAxisAngle(axis, much) else CFrame.identity)
		* CFrame.new(-shape.Chin)

	for side, own in SIDES do
		local held = upper.Rotation * hold.Arms[side]
		local shoulder = torso * shape.Arms[side].Shoulder
		local hand = places[`{own}Hand`].Position - shoulder
		-- An elbow would be up beside the head and the hand above it. A straight arm goes all the way.
		local raised = math.max(-held.UpVector.Y, 0) * RAISES
		hand = hand:Lerp(-held.UpVector * hand.Magnitude, raised)
		local arm = reach(shape, side, torso, shoulder + hand, held)
		local leg = step(shape, side, torso, lower, feet[side])
		places[`{own} Arm`], places[`{own} Leg`] = arm, leg
		local long, tall = shape.Arms[side].Size.Y, shape.Legs[side].Size.Y
		places[`{own}UpperArm`] = arm * CFrame.new(0, long * 0.2, 0)
		places[`{own}LowerArm`] = arm * CFrame.new(0, -long * 0.18, 0)
		places[`{own}Hand`] = arm * CFrame.new(0, -long * 0.42, 0)
		places[`{own}UpperLeg`] = leg * CFrame.new(0, tall * 0.2, 0)
		places[`{own}LowerLeg`] = leg * CFrame.new(0, -tall * 0.2, 0)
		places[`{own}Foot`] = leg * CFrame.new(0, -tall * 0.45, 0)
	end
	places.UpperTorso = torso * CFrame.new(0, trunk.Y * 0.1, 0)
	places.LowerTorso = torso * CFrame.new(0, -trunk.Y * 0.4, 0)
end

return OldBody
