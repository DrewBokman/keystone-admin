--!strict
--!native
--[[
	A bot that isn't close: the avatar as Rig or Figure makes it, without an Animator. Clips says where its joints are in what it does,
	so it moves as a full one does and is in the same place of its steps. Those with a gait of their own are one also when they are
	close.
]]

local Client = script.Parent.Parent.Parent
local Act = require(script.Parent.Act)
local Book = require(script.Parent.Book)
local Clips = require(script.Parent.Clips)
local Figure = require(script.Parent.Figure)
local Gaits = require(script.Parent.Gaits)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Rig = require(script.Parent.Rig)
local Turn = require(script.Parent.Turn)
local Wire = require(Client.Parent.Shared.HordeWire)

type Body = Kit.Body

--- What only this module and Bits know of a body.
export type Own = {
	Template: Rig.Template,
	--- Where it gets its clips.
	Clips: Clips.Clips,
	Set: Clips.Set,
	--- By number, the joints that move, their places in a clip, and what was last written.
	Motors: { Motor6D | Figure.Joint },
	Keys: { number },
	Written: { CFrame },
	--- What it does, at which moment, and when that was written.
	Clip: Clips.Clip?,
	Index: number,
	WrittenAt: number,
	--- When that was last looked at.
	StepAt: number,
	--- Seconds that are left of turning from one thing into another.
	Blend: number,
	Yaw: number,
	Pitch: number,
	Lean: number,
	--- The moment of a clip that a figure shows exactly, without its joints knowing of it, see Unfold.
	Posed: Clips.Frame?,
}

--- Seconds between two looks at the ground.
local LOOKS = 0.2
--- Radians that nobody sees.
local NOTHING = 0.01
--- The same for a figure, whose head is a few pixels large.
local NOTHING_AFAR = 0.08
--- A change of place or speed in one frame that is no time at all.
local BLINK = 1e-3

local NECK, WAIST = Rig.Key.Neck, Rig.Key.Waist

local Puppet = {}

function Puppet.new(
	template: Rig.Template | Figure.Template,
	level: number,
	look: Wire.Look?,
	parent: Instance,
	clips: Clips.Clips,
	set: Clips.Set,
	now: number
): Body
	local model = template.Model:Clone()
	local shape: Figure.Shape? = if level == Rig.FIGURE
		then Figure.Shape(template :: Figure.Template, model)
		else nil
	local motors: { Motor6D | Figure.Joint }, keys: { number }, written: { CFrame } = {}, {}, {}
	for index, bone in template.Bones do
		if shape then
			motors[index] = shape.Joints[index]
		else
			local part = model:FindFirstChild(bone.Part) :: BasePart
			motors[index] = part:FindFirstChildOfClass("Motor6D") :: Motor6D
		end
		keys[index], written[index] = bone.Key, CFrame.identity
	end
	local away = Kit.Away()
	local root: BasePart
	if shape then
		Figure.Bend(shape)
		root = shape.Parts[1]
		for index, part in shape.Parts do
			part.CFrame = away * shape.Places[index]
		end
	else
		root = model:FindFirstChild("HumanoidRootPart") :: BasePart
		root.CFrame = away
	end
	model.Parent = parent
	local own: Own = {
		Template = template,
		Clips = clips,
		Set = set,
		Motors = motors,
		Keys = keys,
		Written = written,
		Index = 0,
		WrittenAt = 0,
		StepAt = 0,
		Blend = 0,
		Yaw = 0,
		Pitch = 0,
		Lean = 0,
	}
	return {
		Level = level,
		Class = level,
		Look = look,
		Instance = model,
		Count = #model:GetChildren(),
		Root = root,
		Shape = shape,
		IsStandIn = false,
		IsPlain = look == nil or shape ~= nil and (template :: Figure.Template).IsPlain,
		Away = away,
		MadeAt = now,
		ShownAt = 0,
		Flush = 0,
		Place = 0,
		At = away,
		IsAtRest = false,
		IsLeaving = false,
		IsAnimated = false,
		Own = own,
	}
end

--- A turn of the body, on top of what a joint does.
local function twisted(set: Clips.Set, key: number, place: CFrame, yaw: number, pitch: number): CFrame
	local axes, turn = set.Axes[key], CFrame.fromOrientation(pitch, yaw, 0)
	return if axes then axes:Inverse() * turn * axes * place else turn * place
end

--- Turns the joints of a figure as it is seen, for whoever goes on from there.
function Puppet.Unfold(own: Own)
	local frame = own.Posed
	if frame then
		own.Posed = nil
		for place, motor in own.Motors do
			local goal = frame[own.Keys[place]] or CFrame.identity
			own.Written[place], motor.Transform = goal, goal
		end
	end
end

--- Shows what a bot does now. IsAtOnce is for a body that just took over from another one. Every is how many seconds pass between
--- two times at which its joints are moved. Returns whether it has to be moved although the bot didn't.
function Puppet.Show(body: Body, entry: Book.Entry, now: number, isAtOnce: boolean, every: number): boolean
	local own: Own = body.Own
	local set = own.Set
	local look = set.Look
	body.ShownAt = now
	local isNear = body.Level >= Rig.NEAR
	local hasMoved = Ground.Step(entry, look.Scale, now, if isNear then LOOKS else nil)
	local delta = math.min(now - own.StepAt, 0.25)
	if not isAtOnce and delta < every - BLINK then
		-- Its limbs aren't due. They go on from here the next time.
		body.IsAtRest = false
		return hasMoved
	end
	own.StepAt = now

	-- Where it is in what it does.
	local name, speed = Act.Step(entry, look, now)
	local gait = look.Gait
	local clip = Clips.Get(own.Clips, set, if gait then Gaits.Pick(gait, name, entry.Id) else name)
	-- Nobody sees from afar how one breathes. It stays as it is in that moment, each in another one.
	local isHeld = name == "idle" and not isNear
	if clip.Seconds > 0 and not isHeld then
		local phase = entry.Phase + (if isAtOnce then 0 else delta) * speed / clip.Seconds
		entry.Phase = if clip.IsLooped then phase % 1 else math.min(phase, 1)
	end
	local share = entry.Phase
	local gesture, passed = Act.Gesture(entry, look, now)
	local isGesture = false
	if gesture then
		local shown = Clips.Get(own.Clips, set, if gait then Gaits.Pick(gait, gesture, entry.Id) else gesture)
		if shown.IsLooped or passed < shown.Seconds then
			-- Soldiers that began together don't strike as one.
			local ahead = if gait and shown.IsLooped then entry.Id * 0.37 else 0
			clip, share, isGesture = shown, (passed / shown.Seconds + ahead) % 1, true
		end
	end
	local count = #clip.Frames
	local index = math.min(share * count // 1 + 1, count)

	local isOther = own.Clip ~= clip
	if isAtOnce then
		own.Blend = 0
	elseif isOther then
		own.Blend = Act.FADE
		-- It may not have moved for long.
		own.WrittenAt = math.max(own.WrittenAt, now - delta)
	end
	own.Clip = clip
	local neck, waist = Turn.Split(entry.Yaw, isNear)
	local pitch = math.clamp(entry.Pitch, -Turn.PITCH, Turn.PITCH)
	local lean = if isNear then Turn.Lean else 0
	local hasTurned = math.abs(entry.Yaw - own.Yaw) > NOTHING
		or math.abs(pitch - own.Pitch) > NOTHING
		or math.abs(lean - own.Lean) > NOTHING
	local isStatic = (isHeld or speed == 0 or not clip.IsLooped and share >= 1) and not isGesture
	body.IsAtRest = isStatic and own.Blend == 0 and not hasTurned and index == own.Index and not hasMoved
	if not isAtOnce and own.Blend == 0 and index == own.Index and not hasTurned then
		return hasMoved
	end

	local shape: Figure.Shape? = body.Shape
	local since = now - own.WrittenAt
	own.WrittenAt, own.Index, own.Yaw, own.Pitch = now, index, entry.Yaw, pitch
	own.Lean = lean
	local frames = if own.Template.IsStiff then Clips.Straight(clip) else clip.Frames
	local frame, keys, written, motors = frames[index], own.Keys, own.Written, own.Motors
	local blend = own.Blend
	local part = if blend > since then since / blend else 1
	own.Blend = if blend > since then blend - since else 0
	--- What figures of this look have worked out of this clip already, for one that shows nothing but that.
	local known: { [number]: { CFrame } }? = nil
	if shape then
		if math.abs(neck) < NOTHING_AFAR and math.abs(pitch) < NOTHING_AFAR then
			neck, pitch = 0, 0
			if part >= 1 then
				local poses = (own.Template :: Figure.Template).Poses
				known = poses[frames]
				if not known then
					known = {}
					poses[frames] = known
				end
				local places = (known :: any)[index]
				if places then
					shape.Places, own.Posed = places, frame
					return true
				end
			end
		end
		Puppet.Unfold(own)
	end
	local hasBent = isAtOnce
	for place, motor in motors do
		local key = keys[place]
		local goal = frame[key] or CFrame.identity
		if key == NECK and (neck ~= 0 or pitch ~= 0) then
			goal = twisted(set, key, goal, neck, pitch)
		elseif key == WAIST and (waist ~= 0 or lean ~= 0) then
			goal = twisted(set, key, goal, waist, -lean)
		end
		if part < 1 then
			goal = written[place]:Lerp(goal, part)
		end
		if goal ~= written[place] or isAtOnce then
			written[place] = goal
			motor.Transform = goal
			hasBent = true
		end
	end
	if shape and hasBent then
		-- Its limbs hang on nothing, so all of them have to be put there.
		Figure.Bend(shape)
	end
	if known and shape then
		known[index] = table.clone(shape.Places)
	end
	return hasMoved or shape ~= nil and hasBent
end

--- Lets it wait for the next bot that needs it.
function Puppet.Rest(body: Body)
	local own: Own = body.Own
	own.Clip, own.Index, own.Blend, own.Posed = nil, 0, 0, nil
end

return Puppet
