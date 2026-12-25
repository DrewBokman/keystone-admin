--!strict
--[[
	How a bot looks: the animations of its avatar, played on the server, where its head turns to, and the tag over it.

	The script that every character has for that needs a player. What it would play is in it, though, also when somebody wears
	an animation pack, so Poses.Read takes that out of it before it is destroyed.
]]

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)

--- IDs of animations by what Roblox's own script calls them.
export type Set = { [string]: { string } }

--- What is turned to turn a joint: an older one itself, or the attachment that a newer one hangs on.
type Joint = Motor6D | Attachment

export type Poses = {
	Set: Set,
	Animator: Animator,
	IsR15: boolean,
	Scale: number,
	--- Those that were loaded, by ID.
	Tracks: { [string]: AnimationTrack },
	--- What it does all the time, how fast that is played, and what it does on top of it.
	Base: AnimationTrack?,
	BaseName: string,
	BaseSpeed: number,
	Gesture: AnimationTrack?,
	--- The joint of the head and that of the waist, which older bodies don't have, and how they are without looking anywhere.
	Neck: Joint?,
	NeckRest: CFrame,
	Waist: Joint?,
	WaistRest: CFrame,
	--- What it looks at, or how far to the side in radians.
	Target: BasePart?,
	Aside: number?,
	--- Where the head is turned to, and when devices were told last.
	Yaw: number,
	Pitch: number,
	TurnedAt: number,
	IsWaistTurned: boolean,
	IsFrozen: boolean,
	Tag: BillboardGui,
	--- How fast it plays standing around, so that a group doesn't breathe in step.
	Calm: number,
	Parts: Characters.Parts,
}

local Poses = {}

local random = Random.new()

--- What Roblox's scripts play for avatars without a pack. Every experience may.
local USUAL: { [string]: { R15: { number }, R6: { number } } } = {
	idle = { R15 = { 507766388, 507766666 }, R6 = { 180435571, 180435792 } },
	walk = { R15 = { 507777826 }, R6 = { 180426354 } },
	run = { R15 = { 507767714 }, R6 = { 180426354 } },
	jump = { R15 = { 507765000 }, R6 = { 125750702 } },
	fall = { R15 = { 507767968 }, R6 = { 180436148 } },
	climb = { R15 = { 507765644 }, R6 = { 180436334 } },
	sit = { R15 = { 507768133 }, R6 = { 178130996 } },
	wave = { R15 = { 507770239 }, R6 = { 128777973 } },
	point = { R15 = { 507770453 }, R6 = { 128853357 } },
	cheer = { R15 = { 507770677 }, R6 = { 129423030 } },
	laugh = { R15 = { 507770818 }, R6 = { 129423131 } },
	dance = { R15 = { 507771019 }, R6 = { 182435998 } },
	dance2 = { R15 = { 507776043 }, R6 = { 182436842 } },
	dance3 = { R15 = { 507777268 }, R6 = { 182436935 } },
}
--- Studs per second at which an animation looks right when it is played as it is.
local WALK_SPEED, RUN_SPEED, R6_SPEED, CLIMB_SPEED = 6.4, 12.8, 14.5, 5
--- From this speed on it runs, and below that one it walks again.
local RUNS, WALKS = 13, 12
--- Seconds in which one thing turns into another.
local FADE, GESTURE_FADE = 0.2, 0.25
--- How often it stands in its other way, if there is one, and how much its speed differs then.
local OTHER_IDLE, CALM = 0.2, 0.1
--- A speed has to change by this share before devices are told.
local NOTICED = 0.12
--- How far a head turns to the side and up or down, in radians, and how much the waist adds once that isn't enough. What is
--- farther around than the last one isn't looked at.
local MOST_YAW, MOST_PITCH, MOST_WAIST, BEHIND = 1.1, 0.4, 0.55, 1.9
--- How fast it turns, as the share of what is left and in radians per second, and how often devices are told.
local TURN_EASE, TURN_MOST, TURN_RATE = 7, 3.5, 30
--- Studs from which the tag can be read, its height, and its width: for each letter, at both ends, and at most.
local TAG_DISTANCE, TAG_HEIGHT, TAG_LETTER, TAG_SIDES, TAG_WIDEST = 70, 0.75, 0.27, 0.6, 7

--- Takes the animations out of the script of a character.
function Poses.Read(container: Instance, into: Set)
	for _, folder in container:GetChildren() do
		if not USUAL[folder.Name] then
			continue
		end
		local ids: { string } = {}
		for _, animation in folder:GetChildren() do
			if animation:IsA("Animation") and animation.AnimationId ~= "" then
				table.insert(ids, animation.AnimationId)
			end
		end
		if #ids > 0 then
			into[folder.Name] = ids
		end
	end
end

--- The tag, which nobody can take for that of a player: those have no background.
local function tag(parts: Characters.Parts, text: string, scale: number): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = Disguise.Get("KeystoneBotTag")
	local head = parts.Character:FindFirstChild("Head")
	gui.Adornee = if head and head:IsA("BasePart") then head else parts.Root
	-- About as wide as the text. Wider letters are drawn smaller.
	local width = math.clamp((utf8.len(text) or #text) * TAG_LETTER + TAG_SIDES, 2, TAG_WIDEST)
	gui.Size = UDim2.fromScale(width * scale, TAG_HEIGHT * scale)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 1.8 * scale, 0)
	gui.MaxDistance = TAG_DISTANCE
	gui.LightInfluence = 0
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(14, 22, 34)
	back.BackgroundTransparency = 0.35
	back.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = back
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1 - TAG_SIDES / width * 0.8, 0.7)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.BuilderSansBold
	label.Text = text
	label.TextColor3 = Color3.fromRGB(172, 226, 255)
	label.TextScaled = true
	label.Parent = back
	back.Parent = gui
	gui.Parent = parts.Character
	return gui
end

--- Finds a joint by its name in the parts of a body that can have one. What it wears has joints of its own.
local function jointOf(parts: Characters.Parts, name: string): Joint?
	for _, holder in { "Head", "UpperTorso", "Torso" } do
		local part = parts.Character:FindFirstChild(holder)
		local joint = if part then part:FindFirstChild(name) else nil
		if joint and joint:IsA("Motor6D") then
			return joint
		elseif joint and joint:IsA("AnimationConstraint") and joint.Attachment0 then
			-- Avatars of newer experiences. Their C0 can only be read, and the attachments of the avatar have to stay as they
			-- are because animations are fitted to them. So it gets one of its own in the same place.
			local rest = joint.Attachment0
			local own = Instance.new("Attachment")
			own.Name = Disguise.Get("KeystoneCopy")
			own.CFrame = rest.CFrame
			own.Parent = rest.Parent
			joint.Attachment0 = own
			return own
		end
	end
	return nil
end

--- How a joint is right now.
local function restOf(joint: Joint?): CFrame
	if not joint then
		return CFrame.identity
	end
	return if joint:IsA("Attachment") then joint.CFrame else (joint :: Motor6D).C0
end

--- Turns a joint around the axes of the body, whichever way the joint itself lies.
local function turnJoint(joint: Joint, rest: CFrame, yaw: number, pitch: number)
	local turn = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	local turned = CFrame.new(rest.Position) * turn * rest.Rotation
	if joint:IsA("Attachment") then
		joint.CFrame = turned
	else
		(joint :: Motor6D).C0 = turned
	end
end

--- For a body in the world.
function Poses.new(parts: Characters.Parts, set: Set, name: string): Poses
	local animator = parts.Humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = parts.Humanoid
	end
	local scale = parts.Character:GetScale()
	local neck, waist = jointOf(parts, "Neck"), jointOf(parts, "Waist")
	return {
		Set = set,
		Animator = animator :: Animator,
		IsR15 = parts.Humanoid.RigType == Enum.HumanoidRigType.R15,
		Scale = scale,
		Tracks = {},
		BaseName = "",
		BaseSpeed = 1,
		Neck = neck,
		NeckRest = restOf(neck),
		Waist = waist,
		WaistRest = restOf(waist),
		Yaw = 0,
		Pitch = 0,
		TurnedAt = 0,
		IsWaistTurned = false,
		IsFrozen = false,
		Tag = tag(parts, name, scale),
		Calm = random:NextNumber(1 - CALM, 1 + CALM),
		Parts = parts,
	}
end

--- The track of an animation, by its name. Of several it is the first, or the one with an index.
function Poses.Track(poses: Poses, name: string, index: number?): AnimationTrack
	local usual = USUAL[name]
	local ids = poses.Set[name]
	local id = if ids
		then ids[index or 1] or ids[1]
		else `rbxassetid://{(if poses.IsR15 then usual.R15 else usual.R6)[index or 1] or (if poses.IsR15
			then usual.R15
			else usual.R6)[1]}`
	local track = poses.Tracks[id]
	if not track then
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		track = poses.Animator:LoadAnimation(animation)
		animation:Destroy()
		poses.Tracks[id] = track
	end
	return track
end

--- Shows what it does all the time, at so many studs per second.
local function setBase(poses: Poses, name: string, speed: number)
	if poses.BaseName ~= name then
		local old = poses.Base
		local index = if name == "idle" and random:NextNumber() < OTHER_IDLE then 2 else 1
		local track = Poses.Track(poses, name, index)
		if old and old ~= track then
			old:Stop(FADE)
		end
		track.Looped = name ~= "jump"
		track.Priority = Enum.AnimationPriority.Movement
		track:Play(FADE, 1, speed)
		poses.Base, poses.BaseName, poses.BaseSpeed = track, name, speed
	elseif poses.Base and math.abs(speed - poses.BaseSpeed) > poses.BaseSpeed * NOTICED + 0.01 then
		poses.Base:AdjustSpeed(speed)
		poses.BaseSpeed = speed
	end
end

--- Goes by what its legs do.
function Poses.Move(poses: Poses, mode: string, speed: number, isSeated: boolean)
	local pace = speed / poses.Scale
	if isSeated then
		setBase(poses, "sit", 1)
	elseif mode == "jumps" then
		setBase(poses, "jump", 1)
	elseif mode == "falls" then
		setBase(poses, "fall", 1)
	elseif mode == "climbs" then
		setBase(poses, "climb", pace / CLIMB_SPEED)
	elseif mode == "walks" and pace > 0.8 then
		local isRunning = pace > (if poses.BaseName == "run" then WALKS else RUNS)
		local usual = if not poses.IsR15 then R6_SPEED elseif isRunning then RUN_SPEED else WALK_SPEED
		setBase(poses, if isRunning then "run" else "walk", pace / usual)
	else
		setBase(poses, "idle", poses.Calm)
	end
end

--- Ends what it does on top of standing or sitting.
function Poses.EndGesture(poses: Poses)
	if poses.Gesture then
		poses.Gesture:Stop(GESTURE_FADE)
		poses.Gesture = nil
	end
end

--- Waves, points, cheers, laughs or dances. Dances go on until something else begins.
function Poses.Play(poses: Poses, name: string)
	Poses.EndGesture(poses)
	local track = Poses.Track(poses, name)
	track.Looped = string.find(name, "dance", 1, true) ~= nil
	track.Priority = Enum.AnimationPriority.Action
	track:Play(GESTURE_FADE)
	poses.Gesture = track
end

--- Stops everything where it is, as in ice, or lets it go on.
function Poses.Freeze(poses: Poses, isFrozen: boolean)
	for _, track in { poses.Base, poses.Gesture } :: { AnimationTrack? } do
		if track then
			track:AdjustSpeed(if isFrozen then 0 else 1)
		end
	end
	poses.BaseSpeed = if isFrozen then 0 else 1
	poses.IsFrozen = isFrozen
end

--- Its body has come apart: nobody reads a tag over a head that rolls away, and there is nothing to turn.
function Poses.End(poses: Poses)
	poses.Tag:Destroy()
	poses.Neck, poses.Waist = nil, nil
end

--- Shows that something throws or carries it. The track is the one that Copies slows down and speeds up.
function Poses.Flail(poses: Poses)
	Poses.EndGesture(poses)
	Poses.LookAt(poses, nil, nil)
	setBase(poses, "fall", 1)
end

--- Lets the head turn to something, or to the side by so many radians, or ahead.
function Poses.LookAt(poses: Poses, target: BasePart?, aside: number?)
	poses.Target, poses.Aside = target, aside
end

--- Turns the head on, only as far as necks go, and then the waist for a little more. What is behind it, or gets there while it walks, isn't followed.
function Poses.Turn(poses: Poses, now: number)
	local neck = poses.Neck
	if not neck or poses.IsFrozen or now - poses.TurnedAt < 1 / TURN_RATE then
		return
	end
	local most = MOST_YAW + (if poses.Waist then MOST_WAIST else 0)
	local yaw, pitch = 0, 0
	local target = poses.Target
	if target then
		local head = poses.Parts.Character:FindFirstChild("Head")
		local from = if head and head:IsA("BasePart") then head.Position else poses.Parts.Root.Position
		local offset = poses.Parts.Root.CFrame:VectorToObjectSpace(target.Position - from)
		local around = math.atan2(-offset.X, -offset.Z)
		if math.abs(around) < BEHIND then
			yaw = math.clamp(around, -most, most)
			pitch = math.atan2(offset.Y, math.sqrt(offset.X * offset.X + offset.Z * offset.Z))
			pitch = math.clamp(pitch, -MOST_PITCH, MOST_PITCH)
		end
	elseif poses.Aside then
		yaw = math.clamp(poses.Aside, -most, most)
	end
	local left, up = yaw - poses.Yaw, pitch - poses.Pitch
	if math.abs(left) < 0.01 and math.abs(up) < 0.01 then
		return
	end
	-- After a while in which it didn't have to turn, it begins gently.
	local delta = math.min(now - poses.TurnedAt, 0.05)
	poses.TurnedAt = now
	local share, step = math.min(TURN_EASE * delta, 1), TURN_MOST * delta
	poses.Yaw += math.clamp(left * share, -step, step)
	poses.Pitch += math.clamp(up * share, -step, step)
	local head = math.clamp(poses.Yaw, -MOST_YAW, MOST_YAW)
	turnJoint(neck, poses.NeckRest, head, poses.Pitch)
	local rest = poses.Yaw - head
	if poses.Waist and (rest ~= 0 or poses.IsWaistTurned) then
		turnJoint(poses.Waist, poses.WaistRest, rest, 0)
		poses.IsWaistTurned = rest ~= 0
	end
end

return Poses
