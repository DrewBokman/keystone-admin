--!strict
--[[
	Lets staff see again what a player did: the last 20 seconds before the anti-cheat found something, before somebody
	reported them, or before a member of staff asked.

	Recorder remembers the last seconds of everyone. Replay keeps those that matter, together with who was close by and
	what was found, and sends them to a viewer whose device plays them, see Client/Effects/Replay. A bounded number is
	kept in this server, and nothing is saved. Some of them also go to memory that all servers share, see Archive, for as
	long as Config.AntiCheat.ReplayHours says. Staff see those of other servers in the same lists as ours, and the same
	rules decide here who may, by the roles of now and of when it was recorded, before anything goes to a device.

	Nobody sees a replay of somebody whose role isn't below theirs, nor learns from one about invisible staff whom they
	may not find. It decides nothing by itself.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Archive = require("@self/Archive")
local Bus = require("@Server/Bus")
local Characters = require("@Server/Characters")
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local Effects = require("@Server/Effects")
local Format = require("@Features/Replays/Shared/ReplayFormat")
local Pack = require("@self/Pack")
local Permissions = require("@Server/Permissions")
local Places = require("@Server/Places")
local Recorder = require("@self/Recorder")
local Score = require("@Features/AntiCheat/Server/AntiCheat/Score")
local Settings = require("@Server/Settings")
local Signal = require("@Shared/Signal")
local Types = require("@Features/AntiCheat/Server/AntiCheat/Types")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")
local Watching = require("@Features/Watch/Server/Watching")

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
--- The question to another server for a replay of somebody in it, and seconds until it has to answer.
local ASK = "replays.ask"
local ANSWER_SECONDS = 10
--- Seconds between two questions of one member of staff, and in which two who ask for the same player get the same one.
local ASK_SECONDS, SAME_ASK_SECONDS = 2, 3
--- Replays of other servers that are remembered after somebody watched them, and how long a role counts that was looked up.
local MAX_FETCHED = 6
local MAX_REMOTES = 300
local LEVEL_SECONDS = 120
--- Seconds until one is forgotten that nobody asked for again.
local FORGET_SECONDS = 3600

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
	--- Where it is from, for one of another server.
	Elsewhere: Archive.Info?,
}

--- One of another server, by the number that it has here.
type Remote = { Id: number, UserId: number, Info: Archive.Info }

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
--- Those of other servers that are known here, by key, and those that somebody watched, the latest last.
local remotes: { [string]: Remote } = {}
local fetched: { Kept } = {}
--- Levels of people who aren't here, by user ID.
local levels: { [number]: { Level: number, At: number } } = {}
--- Those that are being looked up.
local finding: { [number]: boolean } = {}
--- By user ID, when somebody of another server asked for a replay, and what was made last of whom.
local askedAt: { [number]: number } = {}
local madeFor: { [number]: { At: number, Key: string, IsSent: boolean? } } = {}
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

--- What a replay is about, and how much was found that counted.
local function describeContent(entry: Kept): (string, number)
	local texts, count = {}, 0
	for _, mark in entry.Marks do
		if mark.Kind == "check" then
			count += 1
			local name = string.match(mark.Text, "^([^:]+)") or mark.Text
			if not table.find(texts, name) then
				table.insert(texts, name)
			end
		end
	end
	return if #texts > 0
		then table.concat(texts, ", ")
		elseif entry.Why == "report" then "When they were reported"
		elseif entry.Why == "asked" then "Asked for by staff"
		else "Something was found",
		count
end

--- What goes into shared memory of one person. The rule about invisible staff goes along, see mayKnow.
local function toPack(person: Person): Pack.Person
	return {
		UserId = person.UserId,
		Name = person.Name,
		DisplayName = person.DisplayName,
		Level = person.Level,
		WasHidden = person.Track.WasHidden,
		Body = person.Body,
		Samples = person.Track.Samples,
		Count = person.Track.Count,
		Seats = person.Track.Seats,
	}
end

--- Sends one to where other servers find it. Returns its key there, or nil when that isn't possible now.
local function share(entry: Kept, isUrgent: boolean, done: (isSent: boolean) -> ()): string?
	local others = {}
	for _, person in entry.Others do
		table.insert(others, toPack(person))
	end
	local shown = {}
	for _, mark in entry.Marks do
		table.insert(
			shown,
			{ At = mark.At - entry.From, Kind = mark.Kind, Text = mark.Text, Position = mark.Position }
		)
	end
	local text, count = describeContent(entry)
	return Archive.Share(
		entry.Main.UserId,
		{ At = entry.At, Why = entry.Why, Text = text, Findings = count, Level = entry.Main.Level },
		{
			At = entry.At,
			Moment = math.clamp(entry.Moment - entry.From, 0, entry.Until - entry.From),
			Length = entry.Until - entry.From,
			Main = toPack(entry.Main),
			Others = others,
			Marks = shown,
		},
		isUrgent,
		done
	)
end

local function keep(entry: Kept)
	table.insert(kept, entry)
	trim(entry.Why, entry.Main.UserId)
	Replay.Changed:Fire(entry.Main.UserId)
	-- One for a report goes along with that, if others are told of it.
	local _, count = describeContent(entry)
	if (entry.Why == "found" and count > 0) or entry.Why == "asked" then
		share(entry, false, function() end)
	end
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

--- Whether somebody may see a replay of another server: with a role above theirs, whichever is higher of the one that
--- they had there and the one that they have here.
local function mayWatchRemote(viewer: Player, userId: number, level: number): boolean
	if viewer.UserId == userId or not Permissions.Has(viewer, VIEW) then
		return false
	end
	local player = Players:GetPlayerByUserId(userId)
	local found = levels[userId]
	local now = if player and Permissions.IsKnown(player)
		then Permissions.GetRole(player).Level
		elseif found then found.Level
		else math.huge
	return Permissions.GetRole(viewer).Level > math.max(level, now)
end

--- Whether somebody may see a replay. Of oneself only when one asked for it.
local function mayWatch(viewer: Player, entry: Kept): boolean
	local info = entry.Elsewhere
	if info then
		return mayWatchRemote(viewer, entry.Main.UserId, math.max(info.Level, entry.Main.Level))
	elseif not Permissions.Has(viewer, VIEW) then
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
	local info = entry.Elsewhere
	return {
		Id = entry.Id,
		At = entry.At,
		Elsewhere = if info
			then {
				IsSamePlace = info.PlaceId == game.PlaceId,
				Place = if info.PlaceId ~= game.PlaceId then Places.GetName(info.PlaceId) else nil,
				Version = if info.PlaceId ~= game.PlaceId or info.Version == game.PlaceVersion
					then nil
					elseif info.Version < game.PlaceVersion then "older" :: "older"
					else "newer" :: "newer",
				CanJoin = Players:GetPlayerByUserId(entry.Main.UserId) == nil,
			}
			else nil,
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

--- Looks up the role of somebody who may not be here, unless that was a moment ago. What was known counts until then, so
--- that nobody's replay ends for it. Yields.
local function findLevel(userId: number)
	while finding[userId] do
		task.wait()
	end
	local known = levels[userId]
	if known and os.clock() - known.At < LEVEL_SECONDS then
		return
	end
	for other, one in levels do
		if os.clock() - one.At >= FORGET_SECONDS then
			levels[other] = nil
		end
	end
	finding[userId] = true
	local ok, role, _, isCertain = pcall(Permissions.ResolveUser, userId)
	finding[userId] = nil
	if ok and isCertain then
		levels[userId] = { Level = role.Level, At = os.clock() }
		if known and known.Level ~= role.Level then
			Replay.Changed:Fire(userId)
		end
	end
end

--- Looks up what other servers kept of somebody, unless that was a moment ago. Yields.
function Replay.LoadElsewhere(userId: number, isNow: boolean?)
	if not Archive.IsOn() then
		return
	end
	findLevel(userId)
	Archive.Load(userId, isNow)
end

--- The number that a replay of another server has here.
local function getNumber(userId: number, info: Archive.Info): number
	local remote = remotes[info.Key]
	if not remote then
		local count = 0
		for key, other in remotes do
			count += 1
			if count > MAX_REMOTES or os.time() - other.Info.At > 24 * 3600 then
				remotes[key] = nil
			end
		end
		remote = { Id = nextId(), UserId = userId, Info = info }
		remotes[info.Key] = remote
	end
	remote.Info = info
	return remote.Id
end

--- Gets a replay that is in another server's care, so that Play can play it. The first result is false when there is none
--- with that number that somebody may see, and the second why. Yields for those.
function Replay.Prepare(viewer: Player, id: number): (boolean, string?)
	for _, list in { kept, fetched } do
		for _, entry in list do
			if entry.Id == id then
				if entry.Elsewhere then
					findLevel(entry.Main.UserId)
				end
				return mayWatch(viewer, entry), nil
			end
		end
	end
	local remote: Remote? = nil
	for _, one in remotes do
		if one.Id == id then
			remote = one
		end
	end
	if not remote then
		return false, nil
	end
	findLevel(remote.UserId)
	if not mayWatchRemote(viewer, remote.UserId, remote.Info.Level) then
		return false, nil
	end
	local info = remote.Info
	local replay, problem = Archive.Fetch(info)
	if not replay then
		return false, problem
	elseif replay.Main.UserId ~= remote.UserId then
		return false, "That replay is damaged and can't be played."
	end
	if info.PlaceId ~= game.PlaceId then
		Places.Load()
	end
	local function fromPack(person: Pack.Person): Person
		return {
			UserId = person.UserId,
			Name = person.Name,
			DisplayName = person.DisplayName,
			Level = person.Level,
			Body = person.Body,
			Track = {
				Samples = person.Samples,
				Count = person.Count,
				Seats = person.Seats,
				WasHidden = person.WasHidden,
			},
		}
	end
	local others, found = {}, {}
	for _, person in replay.Others do
		table.insert(others, fromPack(person))
	end
	for _, mark in replay.Marks do
		table.insert(found, { At = mark.At, Kind = mark.Kind, Text = mark.Text, Position = mark.Position })
	end
	local entry: Kept = {
		Id = id,
		Why = info.Why,
		At = replay.At,
		Moment = replay.Moment,
		From = 0,
		Until = replay.Length,
		Main = fromPack(replay.Main),
		Others = others,
		Marks = found,
		Elsewhere = info,
	}
	table.insert(fetched, entry)
	if #fetched > MAX_FETCHED then
		table.remove(fetched, 1)
	end
	return mayWatch(viewer, entry), nil
end

--- Plays a replay on somebody's device, in place of the one that they are watching. Returns false when they may not
--- see it or it is gone, or is one of another server and Prepare wasn't called.
function Replay.Play(viewer: Player, id: number): boolean
	local found: Kept? = nil
	for _, list in { kept, fetched } do
		for _, entry in list do
			if entry.Id == id then
				found = entry
			end
		end
	end
	if not found or not mayWatch(viewer, found) then
		return false
	end
	local entry: Kept = found
	if Workspace.StreamingEnabled and (not entry.Elsewhere or entry.Elsewhere.PlaceId == game.PlaceId) then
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
			elseif entry.Elsewhere then
				-- Their role can change while somebody watches.
				task.spawn(findLevel, entry.Main.UserId)
			end
		end,
	})
	return true
end

--- Copies the last seconds of a player as they are now, for somebody who asked.
local function collectNow(player: Player): Kept?
	if not Recorder.IsOn() then
		return nil
	end
	local now = os.clock()
	return collect({
		Id = nextId(),
		Why = "asked",
		Player = player,
		At = os.time(),
		Moment = now,
		From = now - BEFORE,
		Until = now,
	})
end

--- Keeps the last seconds of a player as they are now, for somebody who asked. Returns its number, or nil when nothing
--- is known yet.
function Replay.Ask(viewer: Player, player: Player): number?
	local entry = collectNow(player)
	if not entry then
		return nil
	end
	entry.By = viewer.UserId
	keep(entry)
	return entry.Id
end

--- Sends one that is kept here to where all servers find it, for a report that others are told of. Returns false when
--- that isn't possible now, and nil when there is no such replay, or not yet. With isLast it doesn't wait for the seconds
--- after, since the server closes. Done says later whether it worked.
function Replay.Share(id: number, done: (isSent: boolean) -> (), isLast: boolean?): boolean?
	for _, entry in if isLast then table.clone(open) else {} do
		if entry.Id == id then
			finish(entry)
		end
	end
	for _, entry in kept do
		if entry.Id == id then
			return share(entry, true, done) ~= nil
		end
	end
	return nil
end

--- What this server says to another one whose staff wants to see somebody here. Whether they may is decided here, by the
--- role that this server finds out for them. Yields.
local function answerAsk(payload: any): { Key: string?, Problem: string? }
	local userId = if type(payload) == "table" then payload.UserId else nil
	local by = if type(payload) == "table" then payload.By else nil
	if type(userId) ~= "number" or type(by) ~= "number" or userId ~= userId or by ~= by then
		return { Problem = "refused" }
	elseif not Archive.IsOn() or not Recorder.IsOn() then
		return { Problem = "off" }
	end
	local now = os.clock()
	for other, at in askedAt do
		if now - at >= ASK_SECONDS then
			askedAt[other] = nil
		end
	end
	if askedAt[by] then
		return { Problem = "busy" }
	end
	askedAt[by] = now
	local player = Players:GetPlayerByUserId(userId)
	local ok, role, _, isCertain = pcall(Permissions.ResolveUser, by)
	if not player or player.Parent ~= Players then
		return { Problem = "gone" }
	elseif not ok or not isCertain then
		return { Problem = "busy" }
	elseif
		by == userId
		or not Permissions.RoleHas(role, VIEW)
		or not Permissions.IsKnown(player)
		or role.Level <= Permissions.GetRole(player).Level
	then
		return { Problem = "refused" }
	end
	local made = madeFor[userId]
	if not made or now - made.At >= SAME_ASK_SECONDS or made.IsSent == false then
		local entry = collectNow(player)
		if not entry then
			return { Problem = "nothing" }
		end
		local own = { At = now, Key = "", IsSent = nil :: boolean? }
		local key = share(entry, true, function(isSent)
			own.IsSent = isSent
		end)
		if not key then
			return { Problem = "busy" }
		end
		own.Key, made = key, own
	end
	local current = made :: { At: number, Key: string, IsSent: boolean? }
	for other, one in madeFor do
		if now - one.At >= ANSWER_SECONDS then
			madeFor[other] = nil
		end
	end
	madeFor[userId] = current
	while current.IsSent == nil and os.clock() - now < ANSWER_SECONDS do
		task.wait()
	end
	return if current.IsSent then { Key = current.Key } else { Problem = "failed" }
end

--- What to tell somebody whose question was answered with a problem.
local PROBLEMS: { [string]: string } = {
	refused = "That server doesn't let you watch them. Your role there is too low.",
	off = "Replays are turned off in the server that they are in.",
	busy = "That server has sent several replays already. Try again in a minute.",
	gone = "They have just left that server.",
	nothing = "Nothing of them is recorded there yet. Try again in a few seconds.",
	failed = "The replay couldn't be sent from the other server. Try again in a moment.",
}

--- Has the server that somebody is in now send their last seconds. Returns the number that the replay has here, once Play
--- can play it. Otherwise nil, and why, or nothing when they are in no server that can be found. Yields for some seconds.
function Replay.AskElsewhere(viewer: Player, userId: number): (number?, string?)
	if not Archive.IsOn() then
		return nil, nil
	end
	local address = Places.Locate(userId)
	if not address or address.JobId == Bus.Id then
		return nil, nil
	end
	local ok, answer = Bus.Ask(address.JobId, ASK, { UserId = userId, By = viewer.UserId }, ANSWER_SECONDS)
	if not ok or type(answer) ~= "table" then
		return nil, "The server that they are in didn't answer in time. Try again in a moment."
	elseif type(answer.Key) ~= "string" then
		return nil, PROBLEMS[tostring(answer.Problem)] or PROBLEMS.failed
	end
	Replay.LoadElsewhere(userId, true)
	for _, info in Archive.Get(userId) do
		if info.Key == answer.Key then
			local id = getNumber(userId, info)
			local isReady, problem = Replay.Prepare(viewer, id)
			return if isReady then id else nil, problem or PROBLEMS.refused
		end
	end
	return nil, PROBLEMS.failed
end

--- Forgets everything that is kept of somebody in this server, and replays that they are on.
function Replay.Forget(userId: number)
	for _, list in { kept, fetched } do
		for index = #list, 1, -1 do
			local entry = list[index]
			local isOn = entry.Main.UserId == userId
			for _, person in entry.Others do
				isOn = isOn or person.UserId == userId
			end
			if isOn then
				table.remove(list, index)
			end
		end
	end
	for key, remote in remotes do
		if remote.UserId == userId then
			remotes[key] = nil
		end
	end
	levels[userId], madeFor[userId], askedAt[userId] = nil, nil, nil
	Archive.Forget(userId)
	Replay.Changed:Fire(userId)
end

--- The same, and in the memory that servers share. Returns whether that worked. Yields.
function Replay.Erase(userId: number): boolean
	Replay.Forget(userId)
	return Archive.Erase(userId)
end

--- Why replays of other servers can't be had, for ;doctor, or nil.
function Replay.GetProblem(): string?
	return if Archive.IsOn() then Archive.GetProblem() else nil
end

--- Ends what somebody watches. False when that is nothing.
function Replay.Stop(viewer: Player): boolean
	return Watching.Stop(viewer, EFFECT)
end

--- The replays of somebody that a viewer may see, newest first, with those of other servers that LoadElsewhere found.
function Replay.List(viewer: Player, userId: number): { Views.Replay }
	local list = {}
	for index = #kept, 1, -1 do
		local entry = kept[index]
		if entry.Main.UserId ~= userId or not mayWatch(viewer, entry) then
			continue
		end
		-- What was found is what it is about, and otherwise why there is one. Nobody learns what was found about
		-- themselves, and those who see their own asked for it.
		local text, count = describeContent(entry)
		table.insert(list, {
			Id = entry.Id,
			At = entry.At,
			Why = entry.Why,
			Text = if viewer.UserId == userId then "Asked for by staff" else text,
			Findings = if viewer.UserId == userId then 0 else count,
		})
	end
	for _, info in Archive.Get(userId) do
		if not mayWatchRemote(viewer, userId, info.Level) then
			continue
		end
		table.insert(list, {
			Id = getNumber(userId, info),
			At = info.At,
			Why = info.Why,
			Text = info.Text,
			Findings = info.Findings,
			Elsewhere = {
				Place = if info.PlaceId ~= game.PlaceId
					then Places.GetName(info.PlaceId) or "Another place"
					else nil,
				IsRunning = info.IsRunning,
			},
		})
	end
	table.sort(list, function(a: Views.Replay, b: Views.Replay)
		return if a.At ~= b.At then a.At > b.At else a.Id > b.Id
	end)
	return list
end

--- The number of the newest replay of somebody, or 0. Tells whether there is a new one.
function Replay.GetNewest(userId: number): number
	local newest = 0
	for _, info in Archive.Get(userId) do
		newest = math.max(newest, getNumber(userId, info))
	end
	for index = #kept, 1, -1 do
		if kept[index].Main.UserId == userId then
			return math.max(newest, kept[index].Id)
		end
	end
	return newest
end

------------------------------------------------------------------------------------------- following

--- Follows the setting, and who comes and goes. Called once.
function Replay.Start()
	Archive.Start()
	Archive.OnLoaded = function(userId: number)
		if #Archive.Get(userId) > 0 then
			Replay.Changed:Fire(userId)
		end
	end
	Bus.Answer(ASK, answerAsk)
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
			table.clear(fetched)
			table.clear(remotes)
			table.clear(open)
			table.clear(marks)
		end
	end
	follow()
	Settings.Follow({ "AntiCheat.Replays" }, follow)
end

return Replay
