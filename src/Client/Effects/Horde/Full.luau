--!strict
--[[
	A bot near by: a copy of the avatar with its own animations, which this device plays. Its head turns first, then its waist,
	and its feet stand on the ground as it is here.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Book)
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Turn = require(script.Parent.Turn)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- A joint that is turned on top of what the animation does with it.
export type Joint = {
	--- A Motor6D or an AnimationConstraint.
	Instance: any,
	--- The axes of the joint as seen from the body, whether those are the same, and the way back.
	Rest: CFrame,
	IsPlain: boolean,
	Back: CFrame,
	--- What was written last, and what the animation had there. Animations aren't worked out in every frame for all bodies, and
	--- then what is there is still that. Without looking, one turn would be added to the last one.
	Written: CFrame?,
	Clean: CFrame,
}

--- What only this module knows of a body.
type Own = {
	Animator: Animator,
	Tracks: { [string]: AnimationTrack },
	--- What it does all the time, how fast that is played, and what it does on top of it.
	Base: AnimationTrack?,
	BaseName: string,
	BaseSpeed: number,
	--- Whether that still has to be moved away from the beginning, for which it has to be loaded.
	IsEven: boolean,
	Gesture: AnimationTrack?,
	--- The pose that this belongs to, and since when it has it.
	PoseSince: number,
	--- How fast it goes, evened out.
	Speed: number,
	Neck: Joint?,
	Waist: Joint?,
	Tag: BillboardGui?,
	--- Studs that the ground here is higher than the server says, what that follows, what the last ray said, and when that was.
	Ground: number,
	GroundPull: number,
	GroundGoal: number,
	GroundAt: number,
}

--- Studs per second at which an animation looks right when it is played as it is.
local WALK_SPEED, RUN_SPEED, R6_SPEED, CLIMB_SPEED = 6.4, 12.8, 14.5, 5
--- From this speed on it runs, below that one it walks again, and below the last it stands.
local RUNS, WALKS, STANDS = 13, 12, 0.8
--- Seconds in which one thing turns into another.
local FADE, GESTURE_FADE = 0.2, 0.25
--- A speed has to change by this share before the animation does.
local NOTICED = 0.12
--- How fast it plays its fall while it flies, which looks like it flails.
local FLAILS = 1.7
--- Seconds in which a gesture still begins that this device heard of late, or that a new body has to show.
local LATE = 0.6
--- How quickly the speed of the animation follows, as the share of what is left in a second.
local EVENS = 10
--- Seconds between two looks at the ground, how far from where the server has it that can be, and how quickly it gets there: with
--- a soft start, or each step of stairs would be a jerk.
local LOOKS, NEAR_GROUND, SETTLES = 0.1, 1.5, 18
--- Radians that nobody sees, and how much two turns can differ that are the same.
local NOTHING, SAME = 0.002, 1e-5

local POSE = Wire.Pose
--- By pose, the animation for a gesture or dance.
local GESTURES: { [number]: string } = {}
for _, name in { "wave", "point", "cheer", "laugh", "dance", "dance2", "dance3" } do
	GESTURES[(POSE :: any)[name]] = name
end
--- Poses in which it has its feet on the ground.
local ON_GROUND: { [number]: boolean } = { [POSE.Stands] = true, [POSE.Walks] = true }
for pose in GESTURES do
	ON_GROUND[pose] = true
end
--- What to play instead when an avatar doesn't have it.
local INSTEAD: { [string]: string } = { run = "walk", walk = "run" }

local Full = {
	--- What rays for the ground pass through. Whoever starts this keeps it up to date.
	Rays = RaycastParams.new(),
}
Full.Rays.RespectCanCollide = true

--- Makes what all bodies of a look are copied from.
function Full.Prepare(model: Model, look: Wire.Look): Model
	local copy = model:Clone()
	copy.Name = Kit.Name()
	for _, instance in copy:GetDescendants() do
		if instance:IsA("BasePart") then
			Kit.Quiet(instance)
			instance.Anchored = false
		elseif instance:IsA("AnimationConstraint") then
			-- The parts have to go with the root in the same moment and not be pulled after it.
			instance.IsKinematic = true
		end
	end
	local root = copy:FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	local humanoid = copy:FindFirstChildOfClass("Humanoid") :: Humanoid
	Kit.Calm(humanoid)
	if not humanoid:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = humanoid
	end
	if look.Tag ~= "" then
		Look.Tag(look.Tag, look.Scale).Parent = copy:FindFirstChild("Head") or root
	end
	return copy
end

--- Finds a joint by its name in the parts of a body that can have one. What it wears has joints of its own.
function Full.FindJoint(model: Instance, name: string): Joint?
	for _, holder in { "Head", "UpperTorso", "Torso" } do
		local part = model:FindFirstChild(holder)
		local joint: any = if part then part:FindFirstChild(name) else nil
		if not joint then
			continue
		end
		local rest: CFrame
		if joint:IsA("Motor6D") then
			rest = joint.C0.Rotation
		elseif joint:IsA("AnimationConstraint") and joint.Attachment0 then
			-- Its C0 can't be seen, but its attachment lies the same way.
			rest = joint.Attachment0.CFrame.Rotation
		else
			continue
		end
		local found: Joint = {
			Instance = joint :: any,
			Rest = rest,
			IsPlain = rest:FuzzyEq(CFrame.identity, SAME),
			Back = rest:Inverse(),
			Clean = CFrame.identity,
		}
		return found
	end
	return nil
end

--- Turns a joint around the axes of the body, on top of its animation. Right before the physics, when that is worked out.
function Full.Twist(joint: Joint, yaw: number, pitch: number)
	local isTurned = math.abs(yaw) > NOTHING or math.abs(pitch) > NOTHING
	local written = joint.Written
	if not isTurned and not written then
		return
	end
	local instance = joint.Instance
	local current: CFrame = instance.Transform
	local isLeft = written ~= nil and current:FuzzyEq(written, SAME)
	if not isLeft then
		joint.Clean = current
	end
	if not isTurned then
		joint.Written = nil
		if isLeft then
			instance.Transform = joint.Clean
		end
		return
	end
	local turn = CFrame.fromOrientation(pitch, yaw, 0)
	local whole = if joint.IsPlain then turn * joint.Clean else joint.Back * turn * joint.Rest * joint.Clean
	instance.Transform = whole
	joint.Written = whole
end

function Full.new(template: Model, look: Wire.Look, parent: Instance): Body
	local model = template:Clone()
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local away = Kit.Away()
	root.CFrame = away
	model.Parent = parent
	local own: Own = {
		Animator = humanoid:FindFirstChildOfClass("Animator") :: Animator,
		Tracks = {},
		BaseName = "",
		BaseSpeed = 1,
		IsEven = false,
		PoseSince = 0,
		Speed = 0,
		Neck = Full.FindJoint(model, "Neck"),
		Waist = Full.FindJoint(model, "Waist"),
		Tag = model:FindFirstChildWhichIsA("BillboardGui", true),
		Ground = 0,
		GroundPull = 0,
		GroundGoal = 0,
		GroundAt = 0,
	}
	return {
		Level = 3,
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

--- The track for what it does, or nil when the avatar has nothing for that.
local function trackOf(own: Own, look: Wire.Look, name: string): AnimationTrack?
	local ids = look.Set[name] or look.Set[INSTEAD[name] or "idle"]
	local id = ids and ids[1]
	if not id then
		return nil
	end
	local track = own.Tracks[id]
	if not track then
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		track = own.Animator:LoadAnimation(animation)
		animation:Destroy()
		own.Tracks[id] = track
	end
	return track
end

--- Shows what it does all the time, at a speed. Those with the same animation aren't in step.
local function setBase(own: Own, look: Wire.Look, name: string, speed: number, fade: number, id: number)
	if own.BaseName ~= name then
		local old, track = own.Base, trackOf(own, look, name)
		if old and old ~= track then
			old:Stop(fade)
		end
		own.Base, own.BaseName, own.BaseSpeed = track, name, speed
		if track then
			track.Looped = name ~= "jump"
			track.Priority = Enum.AnimationPriority.Movement
			track:Play(fade, 1, speed)
			own.IsEven = track.Looped
		end
	elseif own.Base and math.abs(speed - own.BaseSpeed) > own.BaseSpeed * NOTICED + 0.01 then
		own.Base:AdjustSpeed(speed)
		own.BaseSpeed = speed
	end
	local base = own.Base
	if own.IsEven and base and base.Length > 0 then
		own.IsEven = false
		base.TimePosition = id * 0.37 % 1 * base.Length
	end
end

--- Goes by its pose and how fast it is.
local function animate(own: Own, look: Wire.Look, entry: Book.Entry, now: number, fade: number)
	local pose = entry.Pose
	local pace = own.Speed / look.Scale
	local id = entry.Id
	local isWalking = pace > STANDS and (pose == POSE.Walks or entry.IsArriving)
	if pose == POSE.Sits then
		setBase(own, look, "sit", 1, fade, id)
	elseif pose == POSE.Jumps then
		setBase(own, look, "jump", 1, fade, id)
	elseif pose == POSE.Falls then
		setBase(own, look, "fall", 1, fade, id)
	elseif pose == POSE.Climbs then
		setBase(own, look, "climb", pace / CLIMB_SPEED, fade, id)
	elseif pose == POSE.Thrown or pose == POSE.Lies then
		setBase(own, look, "fall", if pose == POSE.Thrown then FLAILS else 0, fade, id)
	elseif isWalking then
		local isRunning = pace > (if own.BaseName == "run" then WALKS else RUNS)
		local usual = if not look.IsR15 then R6_SPEED elseif isRunning then RUN_SPEED else WALK_SPEED
		setBase(own, look, if isRunning then "run" else "walk", pace / usual, fade, id)
	else
		setBase(own, look, "idle", 1, fade, id)
	end

	if own.PoseSince == entry.PoseSince then
		return
	end
	own.PoseSince = entry.PoseSince
	if own.Gesture then
		own.Gesture:Stop(GESTURE_FADE)
		own.Gesture = nil
	end
	local gesture = GESTURES[pose]
	local isDance = pose >= POSE.dance
	if gesture and (isDance or now - entry.PoseSince < LATE) and look.Set[gesture] then
		local track = trackOf(own, look, gesture) :: AnimationTrack
		track.Looped = isDance
		track.Priority = Enum.AnimationPriority.Action
		track:Play(if fade == 0 then 0 else GESTURE_FADE)
		own.Gesture = track
	end
end

--- Shows what a bot does now. IsAtOnce is for a body that just took over from another one. Returns whether it has to be moved
--- although the bot didn't.
function Full.Show(body: Body, entry: Book.Entry, now: number, isAtOnce: boolean): boolean
	local own: Own, look = body.Own, body.Look :: Wire.Look
	local delta = math.min(now - body.ShownAt, 0.25)
	body.ShownAt = now
	own.Speed += (entry.Speed - own.Speed) * if isAtOnce then 1 else math.min(EVENS * delta, 1)
	animate(own, look, entry, now, if isAtOnce then 0 else FADE)

	local neck, waist = own.Neck, own.Waist
	local neckYaw, waistYaw = Turn.Split(entry.Yaw, waist ~= nil)
	if neck then
		Full.Twist(neck, neckYaw, math.clamp(entry.Pitch, -Turn.PITCH, Turn.PITCH))
	end
	if waist then
		Full.Twist(waist, waistYaw, 0)
	end

	local before = own.Ground
	if not ON_GROUND[entry.Pose] then
		own.GroundGoal = 0
	elseif now - own.GroundAt >= LOOKS and not (entry.IsStill and own.GroundAt > entry.Since + 1) then
		own.GroundAt = now
		local reach = NEAR_GROUND * look.Scale
		local hit = Workspace:Raycast(
			Vector3.new(entry.X, entry.Y + reach, entry.Z),
			Vector3.new(0, -2 * reach, 0),
			Full.Rays
		)
		own.GroundGoal = if hit then hit.Position.Y - entry.Y else 0
	end
	local share = if isAtOnce then 1 else 1 - math.exp(-SETTLES * delta)
	own.GroundPull += (own.GroundGoal - own.GroundPull) * share
	own.Ground += (own.GroundPull - own.Ground) * share
	return math.abs(own.Ground - before) > 0.001
end

--- Has its tag shown from afar, or only near by when there is a crowd.
function Full.SetCrowded(body: Body, isCrowded: boolean)
	local tag = (body.Own :: Own).Tag
	if tag then
		Look.SetCrowded(tag, isCrowded)
	end
end

--- Lets it wait for the next bot that needs it. Keeps what it has loaded.
function Full.Rest(body: Body)
	local own: Own = body.Own
	for _, track in own.Tracks do
		if track.IsPlaying then
			track:Stop(0)
		end
	end
	own.Base, own.BaseName, own.IsEven, own.Gesture, own.PoseSince = nil, "", false, nil, 0
	own.Ground, own.GroundPull, own.GroundGoal, own.GroundAt, own.Speed = 0, 0, 0, 0, 0
	for _, joint in { own.Neck, own.Waist } :: { Joint? } do
		if joint then
			Full.Twist(joint, 0, 0)
		end
	end
end

--- Has its animations worked out although nobody sees it, or again only as often as Roblox likes. For the moment before it takes
--- over from another body, or it would stand there with its arms out for a frame.
function Full.Wake(body: Body, isWaiting: boolean)
	(body.Own :: Own).Animator.PreferLodEnabled = not isWaiting
end

return Full
