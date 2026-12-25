--!strict
--[[
	The dancing clones of ;clone, from the first to the last moment.

		local made, problem = Clones.Make(player, 12, { Seconds = 300, Level = 500, MakerId = 1 })
		local gone, kept = Clones.Clear(executor, { [player.UserId] = true })

	A clone belongs to the server and not to anybody in it. It stays when whoever was copied, or whoever made it, dies,
	respawns, turns invisible or leaves, until it is taken away, its time is over, a tool breaks it or it falls off the map. It
	never follows anybody, so it says nothing about where somebody is now.

	One that stands costs the server nothing: it is anchored, touches nothing and isn't looked at by anything here. What
	tools do to it is in Services/Copies, and where it stands in Services/Formation.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Crowd = require(script.Parent.Crowd)
local Effects = require(Server.Effects)
local Formation = require(script.Parent.Formation)
local Readings = require(script.Parent.Readings)
local Settings = require(Server.Settings)
local States = require(script.Parent.Undo.States)

type Parts = Characters.Parts

export type Options = {
	--- How long they stay, or nil for until they are taken away.
	Seconds: number?,
	--- That of whoever makes them, for tools and commands that spare what higher roles made.
	Level: number,
	MakerId: number,
}

--- Why there are fewer than asked for: Roblox didn't give the avatar, there is no room on the ground, somebody took them
--- away while they were being made, or a script of the experience did as soon as one appeared.
export type Problem = "avatar" | "ground" | "cleared" | "removed"

type Clone = {
	Person: Crowd.Person,
	MakerId: number,
	Level: number,
	Copy: Copies.Copy,
	--- The formation that it was made for.
	Frame: CFrame,
	--- Destroys it in whatever state it is.
	Remove: () -> (),
	--- Ends it when its time is over.
	Timer: thread?,
	--- Notices when something else takes it out of the map.
	Watch: RBXScriptConnection?,
	IsOver: boolean,
}

--- Clones that are being made.
type Job = { Person: Crowd.Person, MakerId: number, Level: number, Left: number, IsOver: boolean }

local Clones = {
	--- The most of one player with one command.
	AT_ONCE = 100,
	--- The argument type for those whom clones look like.
	PEOPLE = "clone",
}

--- A dance that every experience may play, because Roblox's own character scripts use it.
local DANCE = { R15 = 507771019, R6 = 182435998 }
--- Longest wait for an avatar, in seconds.
local TIMEOUT = 10
--- Seconds between two clones of one player, and in which all of them are there. So they come one after another, and dance
--- one after another too: neighbors nearly together, with a wave that goes back through the rows.
local PAUSE, ALL_THERE = 0.07, 2.4
--- What may be done in one frame, for all commands together: looking at a place on the ground counts as one.
local EFFORT, EFFORT_OF_BODY = 32, 8
--- Studs, for a scale of 1, in which new clones of somebody join those that stand there already.
local JOINS = 12
--- Studs below somebody in which there has to be ground.
local GROUND = 500
--- This many are destroyed in one frame. Each is a whole avatar.
local ENDS = 10

local LEVEL = Vector3.new(1, 0, 1)

local all: { Clone } = {}
local jobs: { Job } = {}
--- Clones by whom they look like, for the list of names.
local counts: { [number]: number } = {}
--- Who stands where, in every formation that is being filled.
local filling: { Formation.Formation } = {}

local spent = 0

--- Waits until there is time left in a frame, and takes some of it.
local function pace(effort: number)
	while spent >= EFFORT do
		RunService.Heartbeat:Wait()
	end
	if spent == 0 then
		-- This comes before Heartbeat in every frame.
		RunService.PreSimulation:Once(function()
			spent = 0
		end)
	end
	spent += effort
end

local function paceSlot()
	pace(1)
end

------------------------------------------------------------------------------------- how one ends

--- Ends one for good. Returns false when it is over already.
local function finish(clone: Clone): boolean
	if clone.IsOver then
		return false
	end
	clone.IsOver = true
	local index = table.find(all, clone)
	if index then
		table.remove(all, index)
	end
	if clone.Watch then
		clone.Watch:Disconnect()
	end
	if clone.Timer then
		task.cancel(clone.Timer)
		clone.Timer = nil
	end
	clone.Remove()
	local id = clone.Person.UserId
	counts[id] -= 1
	if counts[id] == 0 then
		counts[id] = nil
		Arguments.ListChanged:Fire(Clones.PEOPLE)
	end
	return true
end

------------------------------------------------------------------------------------- how one is made

--- Makes the body that all clones of a job are copies of. Yields.
local function buildTemplate(parts: Parts): Parts?
	local body: Parts? = nil
	local isDone, isLate = false, false
	task.spawn(function()
		local built = Copies.Build(parts)
		if isLate and built then
			built.Character:Destroy()
		else
			body = built
		end
		isDone = true
	end)
	local deadline = os.clock() + TIMEOUT
	while not isDone and os.clock() < deadline do
		task.wait()
	end
	isLate = not isDone
	if body then
		-- Clone returns nil for whatever isn't archivable, as the characters of players aren't.
		local character, humanoid = (body :: Parts).Character, (body :: Parts).Humanoid
		character.Archivable = true
		if not humanoid:FindFirstChildOfClass("Animator") then
			Instance.new("Animator").Parent = humanoid
		end
		local animation = Instance.new("Animation")
		local id = if humanoid.RigType == Enum.HumanoidRigType.R15 then DANCE.R15 else DANCE.R6
		animation.AnimationId = `rbxassetid://{id}`
		animation.Parent = humanoid
	end
	return body
end

--- Puts a copy of a body on a place on the ground and lets it dance. Raises when it isn't in the map any more by then.
local function place(model: Model, spot: Vector3, frame: CFrame, person: Crowd.Person, options: Options)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local parts: Parts = { Character = model, Humanoid = humanoid, Root = root }
	local middle = spot + Vector3.new(0, Readings.StandingHeight(parts), 0)
	model:PivotTo(CFrame.new(middle) * frame.Rotation * root.CFrame:ToObjectSpace(model:GetPivot()))
	model.Parent = Workspace
	-- Scripts that watch the map run right away in some experiences.
	assert(model:IsDescendantOf(Workspace), "Something took it out of the map.")

	local animator = humanoid:FindFirstChildOfClass("Animator") :: Animator
	local track = animator:LoadAnimation(humanoid:FindFirstChildOfClass("Animation") :: Animation)
	track.Looped = true
	track:Play()

	local clone: Clone? = nil
	local remove, copy = Copies.Add(parts, `{person.DisplayName}'s clone`, options.Level, track, function()
		if clone then
			finish(clone)
		end
	end)
	local new: Clone = {
		Person = person,
		MakerId = options.MakerId,
		Level = options.Level,
		Copy = copy,
		Frame = frame,
		Remove = remove,
		IsOver = false,
	}
	clone = new
	table.insert(all, new)
	new.Watch = model.AncestryChanged:Connect(function()
		-- Such as a script that empties the map. Nothing may be destroyed while something else is destroying it.
		if not model:IsDescendantOf(Workspace) then
			task.defer(finish, new)
		end
	end)
	if options.Seconds then
		new.Timer = task.delay(options.Seconds, function()
			new.Timer = nil
			finish(new)
		end)
	end
	local id = person.UserId
	counts[id] = (counts[id] or 0) + 1
	if counts[id] == 1 then
		Arguments.ListChanged:Fire(Clones.PEOPLE)
	end
end

--- Everybody whom a new clone must not stand in. Who is invisible isn't one of them, or the gap would show where they are.
local function lookAround(): { Formation.Taken }
	local taken: { Formation.Taken } = {}
	for _, copy in Copies.GetAll() do
		table.insert(taken, { Place = Copies.PlaceOf(copy), Scale = copy.Scale })
	end
	for _, player in Players:GetPlayers() do
		local parts = if Effects.Has(player, "Invisible") then nil else Characters.Get(player)
		if parts then
			table.insert(taken, { Place = parts.Root.Position, Scale = parts.Character:GetScale() })
		end
	end
	return taken
end

--- The formation that clones of somebody belong to: the one that they stand at already, or a new one around the ground
--- below them. Nil without any ground.
local function findFrame(person: Crowd.Person, root: CFrame, scale: number): CFrame?
	local ground = Workspace:Raycast(root.Position, Vector3.new(0, -GROUND, 0), Readings.SolidParams())
	if not ground then
		return nil
	end
	for index = #all, 1, -1 do
		local clone = all[index]
		if clone.Person.UserId == person.UserId and Copies.Stands(clone.Copy) then
			local offset = clone.Frame.Position - ground.Position
			if (offset * LEVEL).Magnitude < JOINS * scale and math.abs(offset.Y) < JOINS / 2 * scale then
				return clone.Frame
			end
		end
	end
	local _, heading = root:ToOrientation()
	return CFrame.new(ground.Position) * CFrame.Angles(0, heading, 0)
end

------------------------------------------------------------------------------------- for commands

--- Clones that exist or are being made.
function Clones.Count(): number
	local count = #all
	for _, job in jobs do
		count += job.Left
	end
	return count
end

--- How many more fit into the server.
function Clones.Room(): number
	return math.max(Settings.Limits.Clones - Clones.Count(), 0)
end

--[[
	Makes clones of a player next to them. Room for all of them has to be there, see Room, and is theirs from the first moment.
	Returns how many there are now, and when it is fewer than asked for why. Yields while Roblox makes the avatar and while
	they come.
]]
function Clones.Make(player: Player, count: number, options: Options): (number, Problem?)
	local parts = Characters.Get(player)
	if not parts then
		return 0, "avatar"
	end
	local person = { UserId = player.UserId, Name = player.Name, DisplayName = player.DisplayName }
	local job: Job = {
		Person = person,
		MakerId = options.MakerId,
		Level = options.Level,
		Left = count,
		IsOver = false,
	}
	table.insert(jobs, job)
	local root = parts.Root.CFrame

	local body = buildTemplate(parts)
	-- Who has walked on has them where they are now, and who is gone or invisible by now where they were.
	local now = Characters.Get(player)
	if now and not Effects.Has(player, "Invisible") then
		root = now.Root.CFrame
	end
	local made = 0
	local problem: Problem? = if job.IsOver then "cleared" elseif not body then "avatar" else nil
	if body and not problem then
		local scale = body.Character:GetScale()
		local frame = findFrame(person, root, scale)
		local formation = if frame then Formation.New(frame, scale, lookAround()) else nil
		if formation then
			table.insert(filling, formation)
		end
		local pause = math.min(PAUSE, ALL_THERE / count)
		while not problem and made < count do
			-- First, because nothing may wait between finding a place and standing there, or two could get the same.
			pace(EFFORT_OF_BODY)
			local spot = if formation then Formation.Next(formation, paceSlot) else nil
			if job.IsOver then
				problem = "cleared"
			elseif not formation or not spot then
				problem = "ground"
			else
				local model = body.Character:Clone()
				local ok, reason = pcall(place, model, spot, formation.Frame, person, options)
				if not ok then
					warn(`[Keystone] Could not make a clone: {reason}`)
					model:Destroy()
					problem = "removed"
					break
				end
				made += 1
				job.Left -= 1
				for _, other in filling do
					if other ~= formation then
						table.insert(other.Taken, { Place = spot, Scale = scale })
					end
				end
				if made < count then
					task.wait(pause)
				end
			end
		end
		if formation then
			table.remove(filling, table.find(filling, formation))
		end
	end
	if body then
		body.Character:Destroy()
	end
	table.remove(jobs, table.find(jobs, job))
	return made, problem
end

--- Those that somebody made.
States.Define("Clones", {
	Of = "self",
	Read = function(userId: number)
		local own: { [Clone]: Clone } = {}
		for _, clone in all do
			if clone.MakerId == userId then
				own[clone] = clone
			end
		end
		return own
	end,
	Put = function(_, clone: Clone)
		local isGone = finish(clone)
		return isGone
	end,
})

--- Takes clones away in whatever state they are, also those that are still being made: all, or those that look like some
--- people, by user ID. Returns how many went, and how many stay because whoever made them ranks above whoever asks. Yields when
--- there are many.
function Clones.Clear(executor: Player, people: { [number]: boolean }?): (number, number)
	local gone, kept = 0, 0
	for _, job in jobs do
		if job.IsOver or (people and not people[job.Person.UserId]) then
			continue
		elseif Crowd.MayClear(executor, job.MakerId, job.Level) then
			gone += job.Left
			job.IsOver, job.Left = true, 0
		else
			kept += job.Left
		end
	end
	local ended = 0
	for _, clone in table.clone(all) do
		if clone.IsOver or (people and not people[clone.Person.UserId]) then
			continue
		elseif not Crowd.MayClear(executor, clone.MakerId, clone.Level) then
			kept += 1
		elseif finish(clone) then
			gone += 1
			ended += 1
			if ended % ENDS == 0 then
				task.wait()
			end
		end
	end
	return gone, kept
end

Crowd.DefinePeople(Clones.PEOPLE, function()
	local people: { Crowd.Person } = {}
	local isKnown: { [number]: boolean } = {}
	for _, list in { all, jobs } :: { any } do
		for _, entry in list do
			if not isKnown[entry.Person.UserId] then
				isKnown[entry.Person.UserId] = true
				table.insert(people, entry.Person)
			end
		end
	end
	return people
end)

return Clones
