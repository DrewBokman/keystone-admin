--!strict
--[[
	What the joints of a body do in every animation, as a list of moments. A body without an Animator only takes over the moment
	that it is at, so hundreds of them cost little, and they do what a full one does. Avatars with the same animation share it, and
	Roblox may fit it a little otherwise to a body of other proportions.

	Nobody but an Animator knows what is in an animation. So one body that nobody sees plays each that is needed, once, moment by
	moment, and this writes down where its joints are. That takes a second or so for each and happens when somebody first needs it.
	Until then, or when a device doesn't work it out, the sketches of Walk stand in.
]]

local Client = script.Parent.Parent.Parent
local Act = require(script.Parent.Act)
local Gaits = require(script.Parent.Gaits)
local Kit = require(script.Parent.Kit)
local Rig = require(script.Parent.Rig)
local Walk = require(script.Parent.Walk)
local Wire = require(Client.Parent.Shared.HordeWire)

--- By place in Rig.KEYS, the Transform of each joint. A joint that isn't in there isn't moved.
export type Frame = { [number]: CFrame }

export type Clip = {
	Seconds: number,
	IsLooped: boolean,
	Frames: { Frame },
	--- The same for a body whose arms and legs don't bend, from when somebody first asks for it.
	Straight: { Frame }?,
	--- Whether it is a sketch, until the real one is there.
	IsSketch: boolean,
}

--- All clips of a look, by what they are for.
export type Set = {
	Look: Wire.Look,
	--- The model of the avatar, as long as the server has it.
	Model: Model,
	Axes: { [number]: CFrame },
	Clips: { [string]: Clip },
}

--- An animation as it was played, and how high the root of the body was that played it.
type Take = { Clip: Clip, Foot: number }

--- Something that is still to be found out, or just is.
type Job = {
	Id: string,
	Name: string,
	Set: Set,
	Tries: number,
	--- Not before this time.
	After: number,
}

--- What is at work on a job. Index is the moment that the body shows, or 0 while the animation is loaded.
type Work = {
	Job: Job,
	Model: Model,
	Track: AnimationTrack,
	Joints: { [number]: any },
	Since: number,
	Index: number,
	Count: number,
	--- How much of the animation those are.
	Seconds: number,
	Frames: { Frame },
}

export type Clips = {
	--- What the body is in that plays them.
	Folder: Instance,
	Sets: { Set },
	--- By id of an animation.
	Takes: { [string]: Take },
	Asked: { [string]: boolean },
	Jobs: { Job },
	Work: Work?,
}

--- Moments in a second for what is fast and for what isn't, and the most of one animation. A dance that takes longer begins again
--- early.
local FAST, SLOW, MOST = 30, 12, 240
local IS_SLOW: { [string]: boolean } = { idle = true, sit = true, dance = true, dance2 = true, dance3 = true }
--- Seconds that an animation has to load and that a body has to be worked out, and until the next try.
local PATIENCE, AGAIN, TRIES = 10, 20, 3
--- A joint that turns or moves less than that doesn't move at all.
local STILL = 1e-4
--- How much another height of the root has to be to matter, as a share.
local TALLER = 0.02

local KEY = Rig.Key
--- What is stiff in a doll: a joint, and the one after it, half of which it does itself.
local PAIRS: { { number } } = {
	{ KEY.LeftShoulder, KEY.LeftElbow },
	{ KEY.RightShoulder, KEY.RightElbow },
	{ KEY.LeftHip, KEY.LeftKnee },
	{ KEY.RightHip, KEY.RightKnee },
}

local Clips = {}

function Clips.new(folder: Instance): Clips
	return { Folder = folder, Sets = {}, Takes = {}, Asked = {}, Jobs = {} }
end

--- Writes a sketch for the joints of a look. They stand for the axes of a body, and those of its joints can lie otherwise.
local function fromSketch(set: Set, name: string): Clip
	local sketch = Gaits.Sketch(name) or Walk.Sketch(name)
	local scale = set.Look.Foot / 3
	local frames: { Frame } = {}
	for index, stance in sketch.Frames do
		local frame: Frame = {}
		for joint, turned in stance do
			local key = KEY[joint]
			local turn = CFrame.Angles(turned.Pitch or 0, turned.Yaw or 0, turned.Roll or 0)
				+ Vector3.new(0, (turned.Lift or 0) * scale, 0)
			local axes = set.Axes[key]
			frame[key] = if axes then axes:Inverse() * turn * axes else turn
		end
		frames[index] = frame
	end
	return { Seconds = sketch.Seconds, IsLooped = sketch.IsLooped, Frames = frames, IsSketch = true }
end

--- The same clip for a body of another height. Only its trunk goes up and down.
local function fitted(take: Take, foot: number): Clip
	local ratio = foot / take.Foot
	if math.abs(ratio - 1) < TALLER then
		return take.Clip
	end
	local frames: { Frame } = {}
	for index, frame in take.Clip.Frames do
		local copy = table.clone(frame)
		local root = copy[KEY.Root]
		if root then
			copy[KEY.Root] = root.Rotation + root.Position * ratio
		end
		frames[index] = copy
	end
	local clip = table.clone(take.Clip)
	clip.Frames, clip.Straight = frames, nil
	return clip
end

--- Begins to keep clips for a look whose model is there.
function Clips.Add(clips: Clips, look: Wire.Look, model: Model): Set
	local set: Set = { Look = look, Model = model, Axes = Rig.Axes(model), Clips = {} }
	table.insert(clips.Sets, set)
	return set
end

--- Forgets those of a look, but not what its animations are. Another one may have the same.
function Clips.Remove(clips: Clips, set: Set)
	local index = table.find(clips.Sets, set)
	if index then
		table.remove(clips.Sets, index)
	end
end

--- What the joints of a look do for something. A sketch at first, and later another one. Whoever plays it asks again each time.
function Clips.Get(clips: Clips, set: Set, name: string): Clip
	local clip = set.Clips[name]
	if clip then
		return clip
	end
	local id = Act.IdOf(set.Look, name)
	local take = if id then clips.Takes[id] else nil
	if take then
		clip = fitted(take, set.Look.Foot)
	else
		clip = fromSketch(set, name)
		if id and not clips.Asked[id] then
			clips.Asked[id] = true
			table.insert(clips.Jobs, { Id = id, Name = name, Set = set, Tries = 0, After = 0 })
		end
	end
	set.Clips[name] = clip
	return clip
end

--- The moments of a clip for a body whose arms and legs don't bend. Each of those goes where the whole limb does.
function Clips.Straight(clip: Clip): { Frame }
	local straight = clip.Straight
	if straight then
		return straight
	end
	local frames: { Frame }, none = {}, CFrame.identity
	for index, frame in clip.Frames do
		local copy = table.clone(frame)
		for _, pair in PAIRS do
			local bend = frame[pair[2]]
			if bend then
				local first = frame[pair[1]] or none
				copy[pair[1]] = first * none:Lerp(bend.Rotation, 0.5)
			end
		end
		frames[index] = copy
	end
	clip.Straight = frames
	return frames
end

--- Whether two places of a joint are the same.
local function isSame(first: CFrame, second: CFrame): boolean
	return first:FuzzyEq(second, STILL)
end

--- Whether the joints did anything. When a device doesn't work out a body that it doesn't show, they are all where they were.
local function isPlayed(name: string, frames: { Frame }): boolean
	local moves, changes = false, false
	for _, frame in frames do
		for key, place in frame do
			moves = moves or not isSame(place, CFrame.identity)
			changes = changes or not isSame(place, frames[1][key])
		end
	end
	return if name == "run" or name == "walk" then changes else moves
end

local function stop(clips: Clips)
	local work = clips.Work
	if work then
		clips.Work = nil
		work.Track:Stop(0)
		work.Track:Destroy()
		work.Model:Destroy()
	end
end

--- Ends a job that led to nothing. It is tried again later, a few times.
local function fail(clips: Clips, job: Job, now: number)
	stop(clips)
	job.Tries += 1
	job.After = now + AGAIN
	if job.Tries < TRIES then
		table.insert(clips.Jobs, job)
	end
end

local function finish(clips: Clips, work: Work, now: number)
	local job, frames = work.Job, work.Frames
	if not isPlayed(job.Name, frames) then
		fail(clips, job, now)
		return
	end
	local clip: Clip = {
		Seconds = work.Seconds,
		IsLooped = Act.IsLooped(job.Name),
		Frames = frames,
		IsSketch = false,
	}
	local take: Take = { Clip = clip, Foot = job.Set.Look.Foot }
	clips.Takes[job.Id] = take
	for _, set in clips.Sets do
		for name in set.Clips do
			if Act.IdOf(set.Look, name) == job.Id then
				set.Clips[name] = fitted(take, set.Look.Foot)
			end
		end
	end
	stop(clips)
end

--- Finds a look that has only a sketch for an animation and whose model is there, and what it is for.
local function findUser(clips: Clips, id: string): (Set?, string?)
	for _, set in clips.Sets do
		for name, clip in set.Clips do
			if clip.IsSketch and set.Model.Parent and Act.IdOf(set.Look, name) == id then
				return set, name
			end
		end
	end
	return nil, nil
end

--- Begins with the next job that is due.
local function begin(clips: Clips, now: number)
	for index, job in clips.Jobs do
		if now < job.After then
			continue
		end
		table.remove(clips.Jobs, index)
		if not job.Set.Model.Parent or not table.find(clips.Sets, job.Set) then
			-- Its bots are gone. Others may wait for the same.
			local set, name = findUser(clips, job.Id)
			if not set or not name then
				clips.Asked[job.Id] = nil
				return
			end
			job.Set, job.Name = set, name
		end
		local model = Rig.Mannequin(job.Set.Model)
		model:PivotTo(Kit.Away())
		model.Parent = clips.Folder
		local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local animator = humanoid:FindFirstChildOfClass("Animator") :: Animator
		-- Or it would be worked out seldom, since nobody sees it.
		animator.PreferLodEnabled = false
		local animation = Instance.new("Animation")
		animation.AnimationId = job.Id
		local track = animator:LoadAnimation(animation)
		animation:Destroy()
		track.Looped = true
		track.Priority = Enum.AnimationPriority.Action
		track:Play(0, 1, 0)
		clips.Work = {
			Job = job,
			Model = model,
			Track = track,
			Joints = Rig.Joints(model),
			Since = now,
			Index = 0,
			Count = 0,
			Seconds = 0,
			Frames = {},
		}
		return
	end
end

--- Goes on with that, one moment in a frame. Right before the physics, when animations have been worked out.
function Clips.Step(clips: Clips, now: number)
	local work = clips.Work
	if not work then
		if #clips.Jobs > 0 then
			begin(clips, now)
		end
		return
	end
	local track = work.Track
	if now - work.Since > PATIENCE + work.Count / FAST or not work.Model.Parent then
		fail(clips, work.Job, now)
		return
	elseif work.Index == 0 then
		if track.Length <= 0 then
			return
		end
		local rate = if IS_SLOW[work.Job.Name] then SLOW else FAST
		work.Seconds = math.min(track.Length, MOST / rate)
		work.Count = math.max(math.ceil(work.Seconds * rate), 2)
	else
		local frame: Frame = {}
		for key, joint in work.Joints do
			frame[key] = joint.Transform
		end
		work.Frames[work.Index] = frame
		if work.Index == work.Count then
			finish(clips, work, now)
			return
		end
	end
	work.Index += 1
	-- The next moment, which is worked out until the next frame.
	track.TimePosition = (work.Index - 1) / work.Count * work.Seconds
end

--- Ends it all.
function Clips.Clear(clips: Clips)
	stop(clips)
	table.clear(clips.Jobs)
	table.clear(clips.Sets)
end

return Clips
