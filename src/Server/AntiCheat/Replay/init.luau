--!strict
--[[
	Lets staff see again what a player did: the last 20 seconds before the anti-cheat found something, before somebody
	reported them, or before a member of staff asked.

	Recorder remembers the last seconds of everyone. Replay keeps those that matter, together with who was close by and
	what was found, and sends them to a viewer whose device plays them, see Client/Effects/Replay. A bounded number is
	kept, in this server only, and nothing is saved.

	Nobody sees a replay of somebody whose role isn't below theirs, nor learns from one about invisible staff whom they
	may not find. It decides nothing by itself.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Checks = require(script.Parent.Checks)
local Effects = require(Server.Effects)
local Format = require(Server.Parent.Shared.ReplayFormat)
local Permissions = require(Server.Permissions)
local Recorder = require(script.Recorder)
local Score = require(script.Parent.Score)
local Settings = require(Server.Settings)
local Signal = require(Server.Parent.Shared.Signal)
local Types = require(script.Parent.Types)
local Views = require(Server.Parent.Shared.AntiCheatTypes)
local Watching = require(Server.Services.Watching)

--- Needed to watch replays.
local VIEW = "anticheat.replay"
--- Shows staff what was found about themselves, which others don't get to see.
local MANAGE = "anticheat.manage"
--- The command that plays one, and the effect that does it on a device.
local COMMAND, EFFECT = "replay", "Replay"

--- Seconds before and after what it is about.
local BEFORE, AFTER = 20, 4
--- Seconds between two that are kept because of what was found about one player. What comes earlier is on the first one,
--- or on one that ends this much later and has it as well.
local AGAIN_SECONDS = 15
--- Numbers go up by one to this many, so that a missing one doesn't tell staff that there is one of themselves.
local MAX_STEP = 4
--- How many are kept, by why, and of one player. Many are for reports, so that nobody can report a few others to push
--- out the replay of themselves.
local MOST: { [Why]: number } = { found = 15, report = 30, asked = 6 }
local MOST_EACH = 3
--- Others who are shown: the closest, as long as they came this near. They get half of the samples.
local MAX_OTHERS = 8
local NEAR = 100
local OTHERS_STEP = 2
--- Marks that are remembered for each player, and seconds within which the same finding is one mark.
local MAX_MARKS = 40
local SAME_SECONDS = 0.6
--- Seconds between looks at whether a viewer may still watch.
local CHECK_SECONDS = 2
--- With streaming: places that a viewer gets the map around, studs between them, and seconds to wait for one.
local MAX_PLACES, PLACE_STUDS = 6, 150
local STREAM_SECONDS = 5

export type Why = "found" | "report" | "asked"

--- Something that happened at one moment, by os.clock.
type Mark = { At: number, Kind: Format.MarkKind, Text: string, Position: Vector3?, Check: string? }

type Person = {
	UserId: number,
	Name: string,
	DisplayName: string,
	--- Of their role back then.
	Level: number,
	Body: Format.Body,
	Track: Recorder.Track,
}

type Kept = {
	Id: number,
	Why: Why,
	--- Who asked for it, for those that somebody asked for.
	By: number?,
	--- Unix time of what it is about, and that by os.clock.
	At: number,
	Moment: number,
	--- By os.clock.
	From: number,
	Until: number,
	Main: Person,
	Others: { Person },
	Marks: { Mark },
}

--- One that still goes on.
type Open = {
	Id: number,
	Why: Why,
	Player: Player,
	At: number,
	Moment: number,
	From: number,
	Until: number,
}

local Replay = {}

Replay.VIEW = VIEW
--- Fires with the user ID of whoever a replay was kept of.
Replay.Changed = Signal.new() :: Signal.Signal<number>
--- Fires with a viewer right before a replay takes their camera, for others that have it.
Replay.Starting = Signal.new() :: Signal.Signal<Player>

--- Oldest first.
local kept: { Kept } = {}
local open: { Open } = {}
--- Those whose time is over, in the order that they are kept in.
local ending: { Open } = {}
local lastId = 0
local marks: { [Player]: { Mark } } = {}
--- By player, when the last one was kept because of what was found, by os.clock.
local foundAt: { [Player]: number } = {}

--- Whether players are recorded at all in this game.
function Replay.IsOn(): boolean
	return Settings.AntiCheat.Replays
end

--------------------------------------------------------------------------------------------- keeping

--- The size of a part, or the usual one while it isn't there. A size that no body has is left out as well.
local function sizeOf(character: Model, names: { string }, usual: Vector3): Vector3
	local size = Vector3.zero
	for _, name in names do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			-- Parts of one limb lie on top of each other.
			size = Vector3.new(
				math.max(size.X, part.Size.X),
				size.Y + part.Size.Y,
				math.max(size.Z, part.Size.Z)
			)
		end
	end
	return if size.Magnitude > 0.1 and size.Magnitude < 200 then size else usual
end

--- How large somebody's body is, for a ghost of that size.
local function measure(player: Player): Format.Body
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return {
			Head = Vector3.new(1.2, 1.2, 1.2),
			Torso = Vector3.new(2, 2, 1),
			Arm = Vector3.new(1, 2, 1),
			Leg = Vector3.new(1, 2, 1),
			Hip = 3,
		}
	end
	local isOld = humanoid.RigType == Enum.HumanoidRigType.R6
	local leg = sizeOf(
		character,
		if isOld then { "Left Leg" } else { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
		Vector3.new(1, 2, 1)
	)
	local hip = root.Size.Y / 2 + humanoid.HipHeight + (if isOld then leg.Y else 0)
	return {
		Head = sizeOf(character, { "Head" }, Vector3.new(1.2, 1.2, 1.2)),
		Torso = sizeOf(
			character,
			if isOld then { "Torso" } else { "UpperTorso", "LowerTorso" },
			Vector3.new(2, 2, 1)
		),
		Arm = sizeOf(
			character,
			if isOld then { "Left Arm" } else { "LeftUpperArm", "LeftLowerArm", "LeftHand" },
			Vector3.new(1, 2, 1)
		),
		Leg = leg,
		-- From the middle of the root part to the soles.
		Hip = if hip == hip then math.clamp(hip, 0.2, 200) else 3,
	}
end

type Way = { [number]: Vector3 }

--- How near two ways came to each other. They have one place a second.
local function distanceBetween(one: Way, other: Way): number
	local least = math.huge
	for moment, place in one do
		local there = other[moment]
		if there then
			least = math.min(least, (place - there).Magnitude)
		end
	end
	return least
end

local function describePerson(player: Player, track: Recorder.Track): Person
	return {
		UserId = player.UserId,
		Name = player.Name,
		DisplayName = player.DisplayName,
		-- A role that is still loading could turn out to be a high one.
		Level = if Permissions.IsKnown(player) then Permissions.GetRole(player).Level else math.huge,
		Body = measure(player),
		Track = track,
	}
end

--- Forgets the oldest ones that are too many.
local function trim(why: Why, userId: number)
	local ofPlayer, all = 0, 0
	for index = #kept, 1, -1 do
		local entry = kept[index]
		if entry.Why ~= why then
			continue
		end
		all += 1
		ofPlayer += if entry.Main.UserId == userId then 1 else 0
		if all > MOST[why] or (entry.Main.UserId == userId and ofPlayer > MOST_EACH) then
			table.remove(kept, index)
			all -= 1
		end
	end
end

--- Copies what a replay needs, up to now at the latest. Nil when nothing is known.
local function collect(entry: Open): Kept?
	local player = entry.Player
	local to = math.min(entry.Until, os.clock())
	local track = Recorder.Copy(player, entry.From, to)
	if not track then
		return nil
	end
	-- Most people are somewhere else, so only those who are on it are copied.
	local way = Recorder.GetWay(player, entry.From, to)
	local near: { { Player: Player, Distance: number } } = {}
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local distance = distanceBetween(way, Recorder.GetWay(other, entry.From, to))
			if distance <= NEAR then
				table.insert(near, { Player = other, Distance = distance })
			end
		end
	end
	table.sort(near, function(a: any, b: any)
		return a.Distance < b.Distance
	end)
	local others = {}
	for index = 1, math.min(#near, MAX_OTHERS) do
		local other = near[index].Player
		local theirs = Recorder.Copy(other, entry.From, to, OTHERS_STEP)
		if theirs then
			table.insert(others, describePerson(other, theirs))
		end
	end
	local seen = {}
	for _, mark in marks[player] or {} do
		if mark.At >= entry.From and mark.At <= to then
			table.insert(seen, table.clone(mark))
		end
	end
	return {
		Id = entry.Id,
		Why = entry.Why,
		At = entry.At,
		Moment = entry.Moment,
		From = entry.From,
		Until = to,
		Main = describePerson(player, track),
		Others = others,
		Marks = seen,
	}
end

local function keep(entry: Kept)
	table.insert(kept, entry)
	trim(entry.Why, entry.Main.UserId)
	Replay.Changed:Fire(entry.Main.UserId)
end

--- Ends one that still goes on, and keeps it.
local function finish(entry: Open)
	local index = table.find(open, entry)
	if index then
		table.remove(open, index)
		local whole = collect(entry)
		if whole then
			keep(whole)
		end
	end
end

--- Ends one after another, one in each frame, so that many that began together don't hold up the server.
local function finishSoon(entry: Open)
	table.insert(ending, entry)
	if #ending == 1 then
		while ending[1] do
			-- Spawned, so that a mistake in one doesn't keep all others from ending.
			task.spawn(finish, ending[1])
			table.remove(ending, 1)
			task.wait()
		end
	end
end

local function nextId(): number
	lastId += math.random(1, MAX_STEP)
	return lastId
end

--- Keeps the last seconds of a player and a few more, or as many more as it is given. Returns the number that it is
--- going to have, or nil when nobody is recorded.
function Replay.Keep(player: Player, why: Why, after: number?): number?
	if not Recorder.IsOn() or player.Parent ~= Players then
		return nil
	end
	-- One that has just begun has the same on it.
	local now = os.clock()
	for _, entry in open do
		if entry.Player == player and entry.Why == why and now <= entry.Until then
			return entry.Id
		end
	end
	local later = after or AFTER
	local entry: Open = {
		Id = nextId(),
		Why = why,
		Player = player,
		At = os.time(),
		Moment = now,
		From = now + later - AFTER - BEFORE,
		Until = now + later,
	}
	table.insert(open, entry)
	task.delay(later, finishSoon, entry)
	return entry.Id
end

local function addMark(player: Player, kind: Format.MarkKind, text: string, place: Vector3?, check: string?)
	-- What is found when somebody has left already would stay here for good.
	if not Recorder.IsOn() or player.Parent ~= Players then
		return
	end
	local list = marks[player] or {}
	marks[player] = list
	local now = os.clock()
	local last = list[#list]
	if check and last and last.Check == check and now - last.At < SAME_SECONDS then
		-- What counted says more than the same thing when it didn't.
		if kind == "check" and last.Kind == "unsure" then
			last.Kind, last.Text, last.Position = kind, text, place
		end
		return
	end
	table.insert(list, { At = now, Kind = kind, Text = text, Position = place, Check = check })
	if #list > MAX_MARKS then
		table.remove(list, 1)
	end
end

------------------------------------------------------------------------------------------- watching

--- The level of somebody's role now, or back then when they aren't here or it isn't known.
local function levelOf(person: Person): number
	local player = Players:GetPlayerByUserId(person.UserId)
	return if player and Permissions.IsKnown(player) then Permissions.GetRole(player).Level else person.Level
end

--- Whether somebody may see a replay. Of oneself only when one asked for it.
local function mayWatch(viewer: Player, entry: Kept): boolean
	if not Permissions.Has(viewer, VIEW) then
		return false
	elseif viewer.UserId == entry.Main.UserId then
		return entry.By == viewer.UserId
	end
	return Permissions.GetRole(viewer).Level > levelOf(entry.Main)
end

--- Whether a viewer may see that somebody was close by. Invisible staff stay hidden from lower roles, whether they were
--- invisible then or are now.
local function mayKnow(viewer: Player, person: Person): boolean
	if viewer.UserId == person.UserId or not Settings.Moderation.HideInvisibleStaff then
		return true
	end
	local player = Players:GetPlayerByUserId(person.UserId)
	local isHidden = person.Track.WasHidden or (player ~= nil and Effects.Has(player, "Invisible"))
	local level = math.max(levelOf(person), if person.Level == math.huge then 0 else person.Level)
	return not isHidden or Permissions.GetRole(viewer).Level >= level
end

--- What a device gets of one person.
local function forDevice(person: Person): Format.Person
	return {
		UserId = person.UserId,
		Name = person.Name,
		DisplayName = person.DisplayName,
		Body = person.Body,
		Samples = person.Track.Samples,
		Count = person.Track.Count,
		Seats = person.Track.Seats,
	}
end

--- What a viewer's device gets, which has nothing that they may not know.
local function forViewer(viewer: Player, entry: Kept): Format.Replay
	local others = {}
	for _, person in entry.Others do
		if mayKnow(viewer, person) then
			table.insert(others, forDevice(person))
		end
	end
	local isOwn = viewer.UserId == entry.Main.UserId
	local shown = {}
	for _, mark in entry.Marks do
		if not isOwn or mark.Kind == "moved" or Permissions.Has(viewer, MANAGE) then
			table.insert(shown, {
				At = mark.At - entry.From,
				Kind = mark.Kind,
				Text = mark.Text,
				Position = mark.Position,
			})
		end
	end
	return {
		Id = entry.Id,
		At = entry.At,
		-- Where it starts to be about what it is about.
		Moment = math.clamp(entry.Moment - entry.From, 0, entry.Until - entry.From),
		Length = entry.Until - entry.From,
		Main = forDevice(entry.Main),
		Others = others,
		Marks = shown,
	}
end

--- With streaming, has the map around the way that somebody took sent to a viewer. Yields.
local function sendMap(viewer: Player, track: Recorder.Track)
	local places = Recorder.GetPlaces(track)
	local sent: { Vector3 } = {}
	for second = 0, BEFORE + AFTER do
		local place = places[second]
		local isNew = place ~= nil and #sent < MAX_PLACES
		for _, other in sent do
			isNew = isNew and (place - other).Magnitude > PLACE_STUDS
		end
		if isNew then
			table.insert(sent, place)
			-- It only helps, and Roblox refuses it when a device is short of memory.
			pcall(viewer.RequestStreamAroundAsync, viewer, place, STREAM_SECONDS)
		end
	end
end

--- Plays a replay on somebody's device, in place of the one that they are watching. Returns false when they may not
--- see it or it is gone.
function Replay.Play(viewer: Player, id: number): boolean
	local found: Kept? = nil
	for _, entry in kept do
		if entry.Id == id then
			found = entry
		end
	end
	if not found or not mayWatch(viewer, found) then
		return false
	end
	local entry: Kept = found
	if Workspace.StreamingEnabled then
		task.spawn(sendMap, viewer, entry.Main.Track)
	end
	Replay.Starting:Fire(viewer)
	Watching.Start(viewer, {
		Effect = EFFECT,
		Command = COMMAND,
		Params = forViewer(viewer, entry) :: any,
		Interval = CHECK_SECONDS,
		Tick = function()
			if not Replay.IsOn() or not mayWatch(viewer, entry) then
				Watching.Stop(viewer, EFFECT)
			end
		end,
	})
	return true
end

--- Keeps the last seconds of a player as they are now, for somebody who asked. Returns its number, or nil when nothing
--- is known yet.
function Replay.Ask(viewer: Player, player: Player): number?
	if not Recorder.IsOn() then
		return nil
	end
	local now = os.clock()
	local entry = collect({
		Id = nextId(),
		Why = "asked",
		Player = player,
		At = os.time(),
		Moment = now,
		From = now - BEFORE,
		Until = now,
	})
	if not entry then
		return nil
	end
	entry.By = viewer.UserId
	keep(entry)
	return entry.Id
end

--- Ends what somebody watches. False when that is nothing.
function Replay.Stop(viewer: Player): boolean
	return Watching.Stop(viewer, EFFECT)
end

--- The replays of somebody that a viewer may see, newest first.
function Replay.List(viewer: Player, userId: number): { Views.Replay }
	local list = {}
	for index = #kept, 1, -1 do
		local entry = kept[index]
		if entry.Main.UserId ~= userId or not mayWatch(viewer, entry) then
			continue
		end
		-- What was found is what it is about, and otherwise why there is one.
		local texts, count = {}, 0
		for _, mark in if viewer.UserId == userId then {} else entry.Marks do
			if mark.Kind == "check" then
				count += 1
				local name = string.match(mark.Text, "^([^:]+)") or mark.Text
				if not table.find(texts, name) then
					table.insert(texts, name)
				end
			end
		end
		table.insert(list, {
			Id = entry.Id,
			At = entry.At,
			Why = entry.Why,
			Text = if #texts > 0
				then table.concat(texts, ", ")
				elseif entry.Why == "report" then "When they were reported"
				elseif entry.Why == "asked" then "Asked for by staff"
				else "Something was found",
			Findings = count,
		})
	end
	return list
end

--- The number of the newest replay of somebody, or 0. Tells whether there is a new one.
function Replay.GetNewest(userId: number): number
	for index = #kept, 1, -1 do
		if kept[index].Main.UserId == userId then
			return kept[index].Id
		end
	end
	return 0
end

------------------------------------------------------------------------------------------- following

--- Follows the setting, and who comes and goes. Called once.
function Replay.Start()
	Score.Seen:Connect(function(incident: Types.Incident, isCounted: boolean)
		local player = incident.Player
		local text = `{Checks.All[incident.Check].Name}: {Checks.Describe(incident)}`
		if not isCounted then
			text ..= " (didn't count)"
		end
		local place = Recorder.GetLast(player)
		addMark(player, if isCounted then "check" else "unsure", text, place, incident.Check)
	end)
	Score.Noted:Connect(function(incident: Types.Incident, points: number)
		local player = incident.Player
		if points <= 0 or not Recorder.IsOn() or player.Parent ~= Players then
			return
		end
		local now = os.clock()
		local since = now - (foundAt[player] or -math.huge)
		if since >= AGAIN_SECONDS then
			foundAt[player] = now
			Replay.Keep(player, "found")
		elseif since > AFTER then
			-- The last one is over, and has nothing of this. The next one waits a while, so that somebody who goes on
			-- gets one of all of it and not many of nearly the same.
			local wait = AGAIN_SECONDS - since
			foundAt[player] = now + wait
			Replay.Keep(player, "found", wait + AFTER)
		end
	end)
	Score.Undone:Connect(function(player: Player, outcome: string)
		local list = marks[player]
		local last = list and list[#list]
		-- Putting somebody back is a teleport as well.
		if last and last.Kind == "moved" and os.clock() - last.At < 0.1 then
			table.remove(list)
		end
		local parts = Characters.Get(player)
		addMark(
			player,
			"back",
			if outcome == "held" then "Put back and held in place" else "Put back here",
			if parts then parts.Root.Position else nil
		)
	end)
	Characters.Moved:Connect(function(player: Player)
		local parts = Characters.Get(player)
		addMark(player, "moved", "Moved here by a command", if parts then parts.Root.Position else nil)
	end)

	Players.PlayerAdded:Connect(Recorder.Add)
	Players.PlayerRemoving:Connect(function(player)
		-- Before what is known about them goes.
		for _, entry in table.clone(open) do
			if entry.Player == player then
				finish(entry)
			end
		end
		marks[player], foundAt[player] = nil, nil
		Recorder.Remove(player)
	end)
	local function follow()
		Recorder.SetOn(Replay.IsOn())
		if not Replay.IsOn() then
			table.clear(kept)
			table.clear(open)
			table.clear(marks)
		end
	end
	follow()
	Settings.Follow({ "AntiCheat.Replays" }, follow)
end

return Replay
