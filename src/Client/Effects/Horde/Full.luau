--!strict
--[[
	A bot near by: a copy of the avatar with its own animations, which this device plays. Its head turns first, then its waist,
	and its feet stand on the ground as it is here.
]]

local Client = script.Parent.Parent.Parent
local Act = require(script.Parent.Act)
local Book = require(script.Parent.Book)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Look = require(script.Parent.Look)
local Rig = require(script.Parent.Rig)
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
	--- Where in it that begins, from 0 to 1, until it is loaded and can.
	Begins: number?,
	Gesture: AnimationTrack?,
	--- The pose that this belongs to, since when it has it, and whether the gesture still has to go to where it is by now.
	PoseSince: number,
	IsLate: boolean,
	Neck: Joint?,
	Waist: Joint?,
	Tag: BillboardGui?,
}

--- A speed has to change by this share before the animation does.
local NOTICED = 0.12
--- Seconds after which a gesture isn't begun any more that this device heard of late, or that a new body has to show.
local LATE = 2
--- Seconds between two looks at the ground.
local LOOKS = 0.1
--- Seconds that one waits for its animations before it is shown without them.
local LOADS = 2
--- Radians that nobody sees, and how much two turns can differ that are the same.
local NOTHING, SAME = 0.002, 1e-5

local Full = {}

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

function Full.new(template: Model, look: Wire.Look, parent: Instance, now: number): Body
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
		PoseSince = 0,
		IsLate = false,
		Neck = Full.FindJoint(model, "Neck"),
		Waist = Full.FindJoint(model, "Waist"),
		Tag = model:FindFirstChildWhichIsA("BillboardGui", true),
	}
	return {
		Level = Rig.FULL,
		Class = Rig.FULL,
		Look = look,
		Instance = model,
		Count = #model:GetChildren(),
		Root = root,
		IsStandIn = false,
		IsPlain = false,
		Away = away,
		MadeAt = now,
		ShownAt = 0,
		Flush = 0,
		Place = 0,
		At = away,
		IsAtRest = false,
		IsLeaving = false,
		IsAnimated = true,
		Own = own,
	}
end

--- The track for what it does, or nil when the avatar has nothing for that.
local function trackOf(own: Own, look: Wire.Look, name: string): AnimationTrack?
	local id = Act.IdOf(look, name)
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

--- Shows what it does all the time, at a speed.
local function setBase(own: Own, look: Wire.Look, name: string, speed: number, fade: number, phase: number)
	if own.BaseName ~= name then
		local old, track = own.Base, trackOf(own, look, name)
		if old and old ~= track then
			old:Stop(fade)
		end
		own.Base, own.BaseName, own.BaseSpeed = track, name, speed
		if track then
			track.Looped = Act.IsLooped(name)
			track.Priority = Enum.AnimationPriority.Movement
			track:Play(fade, 1, speed)
			own.Begins = phase
		end
	elseif own.Base and math.abs(speed - own.BaseSpeed) > own.BaseSpeed * NOTICED + 0.01 then
		own.Base:AdjustSpeed(speed)
		own.BaseSpeed = speed
	end
	local base, begins = own.Base, own.Begins
	if begins and base and base.Length > 0 then
		own.Begins = nil
		base.TimePosition = begins * base.Length
	end
end

--- Goes by its pose and how fast it is.
local function animate(own: Own, look: Wire.Look, entry: Book.Entry, now: number, isAtOnce: boolean)
	local name, speed = Act.Step(entry, look, now)
	setBase(own, look, name, speed, if isAtOnce then 0 else Act.FADE, entry.Phase)

	local gesture = own.Gesture
	if gesture and own.IsLate and gesture.Length > 0 then
		own.IsLate = false
		local passed = now - entry.PoseSince
		if gesture.Looped then
			gesture.TimePosition = passed % gesture.Length
		elseif passed < gesture.Length then
			gesture.TimePosition = passed
		else
			gesture:Stop(0)
		end
	end
	if own.PoseSince == entry.PoseSince then
		return
	end
	own.PoseSince = entry.PoseSince
	if gesture then
		gesture:Stop(Act.GESTURE_FADE)
		own.Gesture = nil
	end
	local wanted, passed = Act.Gesture(entry, look, now)
	local isDance = wanted ~= nil and Act.IsLooped(wanted)
	if wanted and (isDance or passed < LATE) then
		local track = trackOf(own, look, wanted) :: AnimationTrack
		track.Looped = isDance
		track.Priority = Enum.AnimationPriority.Action
		track:Play(if isAtOnce then 0 else Act.GESTURE_FADE)
		own.Gesture, own.IsLate = track, true
	end
end

--- Shows what a bot does now. IsAtOnce is for a body that just took over from another one. Returns whether it has to be moved
--- although the bot didn't.
function Full.Show(body: Body, entry: Book.Entry, now: number, isAtOnce: boolean): boolean
	local own: Own, look = body.Own, body.Look :: Wire.Look
	body.ShownAt = now
	animate(own, look, entry, now, isAtOnce)

	local neck, waist = own.Neck, own.Waist
	local neckYaw, waistYaw = Turn.Split(entry.Yaw, waist ~= nil)
	if neck then
		Full.Twist(neck, neckYaw, math.clamp(entry.Pitch, -Turn.PITCH, Turn.PITCH))
	end
	if waist then
		Full.Twist(waist, waistYaw, -Turn.Lean)
	end

	return Ground.Step(entry, look.Scale, now, LOOKS)
end

--- Goes to the place in its steps where another body has the bot now.
function Full.Follow(body: Body, entry: Book.Entry)
	(body.Own :: Own).Begins = entry.Phase
end

--- Notes for the body that comes next how far it is in what it does.
function Full.Leave(body: Body, entry: Book.Entry)
	local own: Own = body.Own
	local base = own.Base
	if base and not own.Begins and base.Length > 0 then
		local share = base.TimePosition / base.Length
		entry.Phase = if base.Looped then share % 1 else math.min(share, 1)
	end
end

--- Whether it has its animation, without which it would hold out its arms. After some seconds that has to do.
function Full.IsReady(body: Body, since: number, now: number): boolean
	local base = (body.Own :: Own).Base
	return base == nil or base.Length > 0 or now - since > LOADS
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
	own.Base, own.BaseName, own.Begins, own.Gesture, own.PoseSince, own.IsLate = nil, "", nil, nil, 0, false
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
