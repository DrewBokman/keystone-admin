--!strict
--[[
	Plays the sounds in Shared/SoundList on this device, by their name there.

		Sounds.Play("Announcement")
		Sounds.Play("Explode", { Place = position, Travels = true })

		scope:Add(Sounds.Preload({ "Thunder" }))          -- before something that needs it on time
		local rain = Sounds.Loop("Rain")                  -- fades in
		rain.Set({ Volume = 0.4, Muffle = 0.7 }, 0.5)     -- within half a second
		scope:Add(rain.Stop)                              -- fades out when the scope ends

	A sound that doesn't load in time is left out, or something that is part of Roblox plays instead if the list has
	it. Nothing here waits or fails because of one. What Preload can't load is left out from then on, unless a second
	attempt half a minute later succeeds. Others are tried whenever they are to play. Roblox may still write a line of
	its own about each attempt.

	Only so many play at once, which is decided when they start and not when they are planned. Of those that start
	together the nearest are heard, and later ones take the place of earlier ones, but never that of an important one
	unless they are important as well. How loud all of it is, and which sounds were replaced, comes from the server
	in the catalog. When sounds are off, nothing is made or loaded.

	Everything runs in one step per frame, which stops when nothing plays.
]]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Session = require(Client.Stores.Session)
local SoundList = require(Client.Parent.Shared.SoundList)
local Types = require(Client.Parent.Shared.Types)

--- Where a sound comes from. One with a part or an attachment follows it, and ends when that leaves the game.
export type Place = Vector3 | BasePart | Attachment

export type Options = {
	--- Without one it is equally loud everywhere. For a sound without distances in the list it only says how
	--- far away it is, for Travels and for which ones are left out.
	Place: Place?,
	--- Seconds until it starts, as many as you like. Less than nothing for something that has begun already, which
	--- isn't played if that was more than a moment ago.
	Delay: number?,
	--- Lets it arrive later from farther away.
	Travels: boolean?,
	--- Times what the list says.
	Volume: number?,
	Speed: number?,
	--- 0 to 1: how much of the high notes is missing, as from far away or through a wall.
	Muffle: number?,
	--- Instead of the distances in the list.
	Near: number?,
	Far: number?,
}

export type LoopOptions = {
	Place: Place?,
	Volume: number?,
	Speed: number?,
	Muffle: number?,
	Near: number?,
	Far: number?,
	--- Seconds in which it fades in, 2 if left out.
	Fade: number?,
	--- Seconds that it has been playing for others already.
	Since: number?,
}

--- What of a loop can change while it plays. The same as in LoopOptions.
export type Goals = { Volume: number?, Speed: number?, Muffle: number? }

export type Loop = {
	--- Moves to new values within some seconds, or at once. May be called every frame: naming the value again that
	--- it is on its way to doesn't make it slower.
	Set: (goals: Goals, seconds: number?) -> (),
	--- For one with a position.
	Move: (position: Vector3) -> (),
	--- Fades out, within 2 seconds if not told otherwise. Another call can only end it sooner.
	Stop: (seconds: number?) -> (),
}

--- One Sound, and what has to be destroyed along with it.
type Voice = { Sound: Sound, Body: Instance, IsFallback: boolean }

--- Something that plays once, of one or several sounds.
type Shot = {
	Entry: SoundList.Entry,
	Options: Options,
	Distance: number,
	--- When it starts, whether it is one of those that may play by then, and the difference in pitch that it got.
	Due: number,
	IsAdmitted: boolean,
	Speed: number,
	Parts: { ShotPart },
	--- When it began to fade out, and how long that takes.
	Released: number?,
	Release: number,
}
type ShotPart = Voice & { Due: number, Volume: number, From: number, Speed: number, Ends: number? }

--- A value on its way to another.
type Slide = { Now: number, Goal: number, Rate: number }

type Playing = {
	Entry: SoundList.Entry,
	Options: LoopOptions,
	Volume: Slide,
	Speed: Slide,
	Muffle: Slide,
	--- Seconds in which it comes back when sounds are turned on in the middle of it.
	Fade: number,
	--- The one that plays, and the next one towards its end.
	Copies: { Copy },
	--- When the first one was made.
	Made: number,
	IsEnding: boolean,
}
type Copy = Voice & {
	--- Seconds into the file, or nil before it plays, and how long the file is.
	At: number?,
	Length: number,
	--- Whether it fades in while the one before it fades out.
	IsNext: boolean,
}

--- Studs per second of sounds that take their time. Roughly the real speed, with 0.28 metres to a stud.
local TRAVEL = 1200
--- Seconds after which it is too late to start something. What is part of Roblox takes over sooner.
local LATE = 0.4
local GRACE = 0.1
--- Seconds after which something from the server isn't played any more. It is on the way for a part of that. Those
--- who join get everything that was sent since, and shouldn't hear what is long over.
local OLD = 2
--- Everything that plays once, together. The list has how many of each there can be.
local MOST = 12
--- Seconds within which sounds count as starting together.
local TOGETHER = 0.5
--- Seconds that sounds take to fade out so that they don't click: one that is ended early, one that gives way,
--- and a loop. The last is also how long one takes to fade in.
local RELEASE = 0.3
local GIVE_WAY = 0.1
local FADE = 2
--- Seconds after which one is taken away whose length isn't known.
local LONGEST = 30
--- Seconds before a copy of a loop is needed at which it is made, so that it has loaded by then.
local AHEAD = 1
--- Seconds until what couldn't be loaded is tried once more.
local RETRY = 30
--- What an equalizer takes away at most, in decibels.
local MUFFLE_HIGH, MUFFLE_MIDDLE = -30, -12
--- Decibels from which all of them together are held back, and how much.
local LIMIT, LIMIT_RATIO = -10, 8

local Sounds = {}

local random = Random.new()
--- How loud everything is, from 0 to 1, and the IDs that replace those in the list. 0 is for none.
local level = 0
local replaced: { [string]: number } = {}
--- What all sounds go through. Nil until they are on.
local group: SoundGroup? = nil
--- Content that couldn't be loaded, and that was tried a second time.
local broken: { [string]: boolean } = {}
local retried: { [string]: boolean } = {}
local shots: { Shot } = {}
local loops: { Playing } = {}
local stepping: RBXScriptConnection? = nil

local function find(name: string): SoundList.Entry
	return SoundList.ByName[name] or error(`There is no sound called "{name}"`, 3)
end

--- The files that can be played for an entry.
local function filesOf(entry: SoundList.Entry): { string }
	local ids: { number } = {}
	local own = replaced[entry.Name]
	if own then
		ids = if own == 0 then {} else { own }
	else
		for index, file in entry.Files do
			ids[index] = file.Id
		end
	end
	local files: { string } = {}
	for _, id in ids do
		local content = `rbxassetid://{string.format("%d", id)}`
		if not broken[content] then
			table.insert(files, content)
		end
	end
	return files
end

--- Whether an entry isn't to be heard, which its replacement by 0 means. What is part of Roblox isn't used then.
local function isSilent(entry: SoundList.Entry): boolean
	return level == 0 or replaced[entry.Name] == 0
end

--- Where this player hears from. Games can move that away from the camera. The second result is whether it is the
--- camera while that follows the player's own character.
local function getEar(): (Vector3?, boolean)
	local kind, listener = SoundService:GetListener()
	if kind == Enum.ListenerType.CFrame then
		return (listener :: CFrame).Position, false
	elseif kind ~= Enum.ListenerType.Camera and listener then
		return (listener :: BasePart).Position, false
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil, false
	end
	-- The camera has no subject for a moment after a respawn.
	local character, subject = Players.LocalPlayer.Character, camera.CameraSubject
	local follows = camera.CameraType ~= Enum.CameraType.Scriptable
		and character ~= nil
		and (subject == nil or subject:IsDescendantOf(character))
	return camera.CFrame.Position, follows
end

--- Studs from where this player hears. Nothing on their own character is far away while the camera follows it, even
--- when it is teleported and the camera isn't there yet.
local function measure(place: Place?): number
	local ear, follows = getEar()
	if not place or not ear then
		return 0
	elseif typeof(place) == "Vector3" then
		return (ear - place).Magnitude
	end
	local character = Players.LocalPlayer.Character
	if follows and character and place:IsDescendantOf(character) then
		return 0
	end
	local position = if place:IsA("Attachment") then place.WorldPosition else (place :: BasePart).Position
	return (ear - position).Magnitude
end

--- Whether what a sound comes from has left the game.
local function hasLost(place: Place?): boolean
	return place ~= nil and typeof(place) ~= "Vector3" and not place:IsDescendantOf(game)
end

local function newVoice(
	entry: SoundList.Entry,
	content: string,
	place: Place?,
	near: number?,
	far: number?,
	isFallback: boolean
): Voice
	local sound = Instance.new("Sound")
	sound.Name = Disguise.Get(`Keystone{entry.Name}`)
	sound.SoundId = content
	sound.SoundGroup = group
	local from, to = near or entry.Near, far or entry.Far
	if not place or not from or not to then
		sound.Parent = group
		return { Sound = sound, Body = sound, IsFallback = isFallback }
	end
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = from
	sound.RollOffMaxDistance = to
	if typeof(place) ~= "Vector3" then
		sound.Parent = place
		return { Sound = sound, Body = sound, IsFallback = isFallback }
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = sound.Name
	attachment.Position = place
	sound.Parent = attachment
	attachment.Parent = Workspace.Terrain
	return { Sound = sound, Body = attachment, IsFallback = isFallback }
end

--- Takes away high notes, from 0 to 1.
local function muffle(sound: Sound, amount: number)
	local filter = sound:FindFirstChildOfClass("EqualizerSoundEffect")
	if not filter and amount > 0 then
		local made = Instance.new("EqualizerSoundEffect")
		made.LowGain = 0
		made.Parent = sound
		filter = made
	end
	if filter then
		filter.HighGain = MUFFLE_HIGH * amount
		filter.MidGain = MUFFLE_MIDDLE * amount
	end
end

--- Starts a sound that has loaded, some seconds into the file. Returns how long the file is, or 0 if that
--- isn't known.
local function play(sound: Sound, from: number): number
	if from > 0 then
		sound.TimePosition = from
	end
	sound:Play()
	return sound.TimeLength
end

------------------------------------------------------------------------------------- once

local function addPart(
	shot: Shot,
	content: string,
	due: number,
	volume: number,
	speed: number,
	from: number,
	isFallback: boolean
)
	local options = shot.Options
	local part: ShotPart =
		newVoice(shot.Entry, content, options.Place, options.Near, options.Far, isFallback) :: any
	part.Due, part.From = due, from
	part.Volume = volume * (options.Volume or 1)
	part.Speed = speed * shot.Speed
	part.Sound.Volume = part.Volume
	part.Sound.PlaybackSpeed = part.Speed
	muffle(part.Sound, options.Muffle or 0)
	table.insert(shot.Parts, part)
end

--- Adds what is part of Roblox and plays instead.
local function addFallback(shot: Shot, due: number)
	for _, other in shot.Entry.Fallback or {} do
		addPart(shot, other.Id, due + (other.Delay or 0), other.Volume, other.Speed, 0, true)
	end
end

--- Moves a part on. Returns whether it is over.
local function stepPart(shot: Shot, part: ShotPart, now: number): boolean
	local sound = part.Sound
	if part.Ends then
		if shot.Released then
			local share = 1 - (now - shot.Released) / shot.Release
			sound.Volume = part.Volume * math.max(share, 0)
			return share <= 0
		end
		return now > part.Ends
	elseif shot.Released then
		return true
	elseif now < part.Due then
		return false
	elseif sound.IsLoaded then
		local length = play(sound, part.From)
		part.Ends = now + (if length > 0 then (length - part.From) / part.Speed else LONGEST) + RELEASE
		return false
	elseif shot.Entry.Fallback and not part.IsFallback then
		if now > part.Due + GRACE then
			addFallback(shot, now)
			return true
		end
		return false
	end
	return now > part.Due + LATE
end

--- Returns whether something is over.
local function stepShot(shot: Shot, now: number): boolean
	local isLost = hasLost(shot.Options.Place)
	for index = #shot.Parts, 1, -1 do
		local part = shot.Parts[index]
		if isLost or stepPart(shot, part, now) then
			table.remove(shot.Parts, table.find(shot.Parts, part))
			part.Body:Destroy()
		end
	end
	return #shot.Parts == 0
end

--- Fades one out. One that fades already can only be ended sooner, and goes on from how loud it is.
local function release(shot: Shot, seconds: number)
	local now = os.clock()
	local length = math.max(seconds, 0.01)
	local share = 1
	if shot.Released then
		share = 1 - (now - shot.Released) / shot.Release
		if share * shot.Release <= length then
			return
		end
	end
	shot.Release = length / share
	shot.Released = now - (1 - share) * shot.Release
end

--- Makes sure that a shot can play, and lets another give way for it if need be. Returns false when it would be the
--- one to give way.
local function makeRoom(new: Shot, now: number): boolean
	local entry = new.Entry
	local same, all = 0, 0
	for _, shot in shots do
		if shot.IsAdmitted and not shot.Released then
			all += 1
			same += if shot.Entry == entry then 1 else 0
		end
	end
	local isCrowded = same >= (entry.Most or 1)
	if not isCrowded and all < MOST then
		return true
	end
	-- Less important ones go first, then those that have been heard for a while, then the farthest.
	local last: Shot? = nil
	local lastRank = -1
	for _, shot in shots do
		if
			shot.IsAdmitted
			and not shot.Released
			and (shot.Entry == entry or not isCrowded)
			and (entry.IsImportant or not shot.Entry.IsImportant)
		then
			local rank = shot.Distance
				+ (if now - shot.Due > TOGETHER then 1e6 else 0)
				+ (if entry.IsImportant and not shot.Entry.IsImportant then 1e7 else 0)
			if rank > lastRank then
				last, lastRank = shot, rank
			end
		end
	end
	if not last or lastRank <= new.Distance then
		return false
	end
	release(last, GIVE_WAY)
	return true
end

--- Lets those that are to start now play, or ends them if there is no room.
local function admit(now: number)
	local starting: { Shot } = {}
	for _, shot in shots do
		if not shot.IsAdmitted and not shot.Released and now >= shot.Due then
			-- Much can have moved since it was planned.
			shot.Distance = measure(shot.Options.Place)
			table.insert(starting, shot)
		end
	end
	table.sort(starting, function(a: Shot, b: Shot)
		local isImportant = a.Entry.IsImportant == true
		if isImportant ~= (b.Entry.IsImportant == true) then
			return isImportant
		end
		return a.Distance < b.Distance
	end)
	for _, shot in starting do
		if makeRoom(shot, now) then
			shot.IsAdmitted = true
		else
			release(shot, 0)
		end
	end
end

------------------------------------------------------------------------------------- loops

local function slide(goal: number, from: number, seconds: number): Slide
	return { Now = from, Goal = goal, Rate = math.abs(goal - from) / math.max(seconds, 0.01) }
end

local function move(value: Slide, delta: number)
	local left = value.Goal - value.Now
	value.Now += math.clamp(left, -value.Rate * delta, value.Rate * delta)
end

--- Seconds that two copies of a loop overlap, or 0 if one is repeated by the engine.
local function overlapOf(loop: Playing, copy: Copy): number
	if copy.IsFallback or not loop.Entry.Overlap or copy.Length == 0 then
		return 0
	end
	return math.min(loop.Entry.Overlap, copy.Length / 2)
end

local function addCopy(loop: Playing, content: string, isFallback: boolean): Copy
	local options = loop.Options
	local copy: Copy =
		newVoice(loop.Entry, content, options.Place, options.Near, options.Far, isFallback) :: any
	copy.Length, copy.IsNext = 0, #loop.Copies > 0
	copy.Sound.Looped = isFallback or not loop.Entry.Overlap
	copy.Sound.Volume = 0
	table.insert(loop.Copies, copy)
	return copy
end

local function takeCopies(loop: Playing)
	for _, copy in loop.Copies do
		copy.Body:Destroy()
	end
	table.clear(loop.Copies)
end

--- Makes the first copy, once sounds are on.
local function beginLoop(loop: Playing, now: number)
	local files = filesOf(loop.Entry)
	local fallback = loop.Entry.Fallback
	if #files > 0 then
		addCopy(loop, files[random:NextInteger(1, #files)], false)
	elseif fallback then
		addCopy(loop, fallback[1].Id, true)
	end
	loop.Made = now
end

--- Moves a loop on. Returns whether it is over.
local function stepLoop(loop: Playing, delta: number, now: number): boolean
	if
		hasLost(loop.Options.Place)
		or (loop.IsEnding and (loop.Volume.Now <= 0 or not loop.Copies[1] or not loop.Copies[1].At))
	then
		takeCopies(loop)
		return true
	elseif isSilent(loop.Entry) then
		if #loop.Copies > 0 then
			takeCopies(loop)
		end
		return loop.IsEnding
	elseif #loop.Copies == 0 then
		loop.Volume = slide(loop.Volume.Goal, 0, loop.Fade)
		beginLoop(loop, now)
	end

	local current = loop.Copies[1]
	if not current then
		return false
	elseif current.At then
		move(loop.Volume, delta)
	elseif current.Sound.IsLoaded then
		local since = if current.IsFallback then 0 else (loop.Entry.From or 0) + (loop.Options.Since or 0)
		current.At = since
		current.Length = play(current.Sound, since)
	elseif loop.Entry.Fallback and not current.IsFallback and now - loop.Made > LATE then
		takeCopies(loop)
		current = addCopy(loop, loop.Entry.Fallback[1].Id, true)
	end
	move(loop.Speed, delta)
	move(loop.Muffle, delta)

	local overlap = overlapOf(loop, current)
	local left = if overlap > 0 and current.At then current.Length - current.At else math.huge
	if left < overlap + AHEAD and #loop.Copies == 1 then
		addCopy(loop, current.Sound.SoundId, false)
	end
	local nextCopy = loop.Copies[2]
	if nextCopy and not nextCopy.At and left <= overlap and nextCopy.Sound.IsLoaded then
		nextCopy.At = 0
		nextCopy.Length = play(nextCopy.Sound, 0)
	end

	for _, copy in loop.Copies do
		local own: { Volume: number, Speed: number } =
			{ Volume = loop.Entry.Volume, Speed = loop.Entry.Speed or 1 }
		if copy.IsFallback and loop.Entry.Fallback then
			own = loop.Entry.Fallback[1]
		end
		local speed = own.Speed * loop.Speed.Now
		local share = 1
		if overlap > 0 and copy.At then
			copy.At += speed * delta
			share =
				math.min((copy.Length - copy.At) / overlap, if copy.IsNext then copy.At / overlap else 1, 1)
		end
		-- The root keeps two different noises together as loud as one.
		copy.Sound.Volume = own.Volume * loop.Volume.Now * math.sqrt(math.max(share, 0))
		copy.Sound.PlaybackSpeed = speed
		muffle(copy.Sound, loop.Muffle.Now)
	end
	if left <= 0 then
		table.remove(loop.Copies, 1)
		current.Body:Destroy()
	end
	return false
end

local function step(delta: number)
	local now = os.clock()
	admit(now)
	for index = #shots, 1, -1 do
		if stepShot(shots[index], now) then
			table.remove(shots, index)
		end
	end
	for index = #loops, 1, -1 do
		if stepLoop(loops[index], delta, now) then
			table.remove(loops, index)
		end
	end
	if #shots == 0 and #loops == 0 and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end

local function keepStepping()
	stepping = stepping or RunService.Heartbeat:Connect(step)
end

------------------------------------------------------------------------------------- what others use

--- Plays a sound once. Returns what fades it out early, quickly if no seconds are given. That may be called at any
--- time, also when nothing was played. Another call can only end it sooner.
function Sounds.Play(name: string, options: Options?): (seconds: number?) -> ()
	local entry = find(name)
	local given: Options = options or {}
	local delay = given.Delay or 0
	local distance = measure(given.Place)
	local far = given.Far or entry.Far
	local now = os.clock()
	if isSilent(entry) or delay < -LATE or (far and distance > far) then
		return function() end
	end
	if given.Travels then
		delay += distance / TRAVEL
	end

	local vary = entry.Vary or 0
	local shot: Shot = {
		Entry = entry,
		Options = given,
		Distance = distance,
		Due = now + delay,
		IsAdmitted = false,
		Speed = (given.Speed or 1) * random:NextNumber(1 - vary, 1 + vary),
		Parts = {},
		Release = RELEASE,
	}
	local files = filesOf(entry)
	if #files > 0 then
		local file = files[random:NextInteger(1, #files)]
		addPart(shot, file, shot.Due, entry.Volume, entry.Speed or 1, entry.From or 0, false)
	else
		addFallback(shot, shot.Due)
	end
	table.insert(shots, shot)
	keepStepping()
	return function(seconds)
		release(shot, seconds or RELEASE)
	end
end

--- Plays a sound again and again until it is stopped. Fades in once it has loaded.
function Sounds.Loop(name: string, options: LoopOptions?): Loop
	local given: LoopOptions = table.clone(options or {} :: LoopOptions)
	local speed, muffled = given.Speed or 1, given.Muffle or 0
	local loop: Playing = {
		Entry = find(name),
		Options = given,
		Volume = slide(given.Volume or 1, 0, given.Fade or FADE),
		Speed = slide(speed, speed, 0),
		Muffle = slide(muffled, muffled, 0),
		Fade = given.Fade or FADE,
		Copies = {},
		Made = 0,
		IsEnding = false,
	}
	table.insert(loops, loop)
	keepStepping()

	local function set(value: Slide, goal: number?, seconds: number)
		if goal then
			local rate = math.abs(goal - value.Now) / math.max(seconds, 0.01)
			value.Rate = if goal == value.Goal then math.max(rate, value.Rate) else rate
			value.Goal = goal
			if seconds == 0 then
				value.Now = goal
			end
		end
	end
	return {
		Set = function(goals, seconds)
			if not loop.IsEnding then
				set(loop.Volume, goals.Volume, seconds or 0)
				set(loop.Speed, goals.Speed, seconds or 0)
				set(loop.Muffle, goals.Muffle, seconds or 0)
			end
		end,
		Move = function(position)
			given.Place = position
			for _, copy in loop.Copies do
				if copy.Body:IsA("Attachment") then
					copy.Body.Position = position
				end
			end
		end,
		Stop = function(seconds)
			local length = seconds or FADE
			if not loop.IsEnding or loop.Volume.Now > length * loop.Volume.Rate then
				set(loop.Volume, 0, length)
				loop.IsEnding = true
			end
		end,
	}
end

--- Leaves something out from now on, and tries to load it once more later. The connection may have been bad.
local function giveUp(content: string)
	broken[content] = true
	if retried[content] then
		return
	end
	retried[content] = true
	task.delay(RETRY, function()
		local sound = Instance.new("Sound")
		sound.SoundId = content
		pcall(function()
			ContentProvider:PreloadAsync({ sound }, function(_, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Success then
					broken[content] = nil
				end
			end)
		end)
		sound:Destroy()
	end)
end

--- Loads sounds in the background, so that they start on time later. Returns what lets go of them.
function Sounds.Preload(names: { string }): () -> ()
	if level == 0 then
		return function() end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Loaded"
	local content: { Instance } = {}
	for _, name in names do
		local entry = find(name)
		local files = filesOf(entry)
		for _, other in if isSilent(entry) then {} else entry.Fallback or {} do
			table.insert(files, other.Id)
		end
		for _, file in files do
			local sound = Instance.new("Sound")
			sound.Name = name
			sound.SoundId = file
			sound.SoundGroup = group
			sound.Parent = folder
			table.insert(content, sound)
		end
	end
	folder.Parent = group
	local loading = task.spawn(function()
		-- Nothing depends on it. One that takes too long is just late.
		pcall(function()
			ContentProvider:PreloadAsync(content, function(file: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Failure then
					giveUp(file)
				end
			end)
		end)
	end)
	return function()
		if coroutine.status(loading) == "suspended" then
			task.cancel(loading)
		end
		folder:Destroy()
	end
end

------------------------------------------------------------------------------------- the server

--- What last played on a player, by its name, for the server to end it early.
local following: { [string]: { Player: Player, Stop: (seconds: number?) -> () } } = {}

--- Where something from the server is. The character of somebody far away may not be here.
local function resolve(place: Vector3 | Player): Place?
	if typeof(place) == "Vector3" then
		return place
	end
	local character = place.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- Does what Server/Services/Sounds sent. Of several places at once only the nearest is heard.
function Sounds.Receive(message: Types.SoundUpdate)
	local playing = following[message.Name]
	if playing and table.find(message.Ends, playing.Player) then
		following[message.Name] = nil
		playing.Stop()
	end
	if Workspace:GetServerTimeNow() - message.At > OLD then
		return
	end
	local nearest: Place?, from: (Vector3 | Player)? = nil, nil
	local least = math.huge
	for _, origin in message.Places do
		local place = resolve(origin)
		local distance = measure(place)
		if place and distance < least then
			nearest, from, least = place, origin, distance
		end
	end
	if nearest then
		local stop = Sounds.Play(message.Name, { Place = nearest, Travels = true })
		if from and typeof(from) ~= "Vector3" then
			following[message.Name] = { Player = from, Stop = stop }
		end
	end
end

--- Follows how loud sounds are to be. Loads those that come without warning once they are on. Call once.
function Sounds.Start()
	local hasLoaded = false
	Session.Catalog:observe(function(catalog)
		local settings = catalog.Interface.Sounds
		level = settings.Volume
		replaced = settings.Replace
		if level > 0 and not group then
			local made = Instance.new("SoundGroup")
			made.Name = Disguise.Get("KeystoneSounds")
			-- For when many loud ones come together, such as a nuke during fireworks. The usual ones stay below it.
			local limiter = Instance.new("CompressorSoundEffect")
			limiter.Threshold = LIMIT
			limiter.Ratio = LIMIT_RATIO
			limiter.Attack, limiter.Release = 0.1, 0.5
			limiter.GainMakeup = 0
			limiter.Parent = made
			made.Parent = SoundService
			group = made
		end
		if group then
			group.Volume = level
		end
		if level > 0 and not hasLoaded then
			hasLoaded = true
			local names: { string } = {}
			for _, entry in SoundList.List do
				if entry.Group == "Interface" or entry.Group == "Commands" then
					table.insert(names, entry.Name)
				end
			end
			Sounds.Preload(names)
		end
	end)
end

return Sounds
