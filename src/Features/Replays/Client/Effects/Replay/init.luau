--!strict
--[[
	Plays back what a player did, for one member of staff: a ghost of them in the real map, gray ghosts of who was
	close by, their way, and everything that the anti-cheat found or did on it. Nobody else sees it.

	The camera follows the ghost, or flies freely. Everything is drawn from the samples as they came to the server, and
	what is missing in them is shown as missing, so that a bad connection can be told from cheating.

	One from another server says so. When it is from another place, whose map isn't here, it plays on a plain ground.

	Params: a Replay of Shared/ReplayFormat.luau.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Controls = require("@self/Controls")
local Format = require("@Features/Replays/Shared/ReplayFormat")
local Freecam = require("@Features/Camera/Client/Effects/Freecam")
local Ghost = require("@self/Ghost")
local Ground = require("@self/Ground")
local New = require("@Client/Core/New")
local Path = require("@self/Path")
local ReplayTrack = require("@Features/Replays/Shared/ReplayTrack")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local State = require("@Client/Core/State")
local Windows = require("@Client/Stores/Windows")

--- An event is shown from this many seconds before it to that many after it.
local EVENT_BEFORE, EVENT_AFTER = 0.25, 1.6
--- Studs down to where the ground is looked for.
local GROUND = 500
--- Studs from the soles to the ground from which somebody is in the air.
local IN_AIR = 1.5
--- Seconds between changes of the text about what they do.
local FACTS_SECONDS = 0.1

--- What each state is called.
local DOING: { [string]: string } = {
	Ground = "On the ground",
	Jump = "Jumping",
	Fall = "Falling",
	Climb = "Climbing",
	Swim = "Swimming",
	Sit = "Sitting",
	Limp = "Knocked over",
}

local function ownHumanoid(): Humanoid?
	local character = (Players.LocalPlayer :: Player).Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

--- What to know about a replay that was recorded in another server, or nil.
local function describeOrigin(replay: Format.Replay): string?
	local origin = replay.Elsewhere
	if not origin then
		return nil
	elseif not origin.IsSamePlace then
		return `Recorded in {origin.Place or "another place of this game"}. That map isn't here, so this shows only the way.`
	elseif origin.Version then
		return `Recorded in another server with {if origin.Version == "older" then "an older" else "a newer"} version of this place. The map may be different.`
	end
	return "Recorded in another server. The map may look different there."
end

--- What somebody does at a moment, in a few words. IsPlain says that the height is only that above the plain ground.
local function describe(moment: ReplayTrack.Moment?, height: number?, isPlain: boolean): string
	if not moment or not moment.IsAlive then
		return "No character"
	elseif moment.Leap and moment.Leap.Kind == "gap" and not moment.Leap.WasStill then
		return `No data · {moment.Ping} ms`
	end
	if isPlain and height then
		-- What is under them isn't known, so it can't say whether they stand on something.
		return `Height {math.round(height)} · {math.round(moment.Speed)} studs/s · {moment.Ping} ms`
	end
	local kind = Format.States[moment.State]
	local doing = if moment.Seat then `In {moment.Seat.Name}` else DOING[kind] or DOING.Ground
	if kind == "Ground" and not moment.Seat then
		if height and height > IN_AIR then
			doing = `{math.round(height)} studs up`
		elseif moment.Speed >= 1 then
			doing = "Moving"
		else
			doing = "Standing"
		end
	end
	return `{doing} · {math.round(moment.Speed)} studs/s · {moment.Ping} ms`
end

return function(params: { [string]: any }): () -> ()
	local replay = (params :: any) :: Format.Replay
	local origin = replay.Elsewhere
	local isPlain = origin ~= nil and not origin.IsSamePlace
	local floor = 0
	if isPlain then
		replay, floor = Ground.Move(replay)
	end
	local scope = Scope.new()
	local track = ReplayTrack.New(replay.Main, replay.Marks)
	local events = ReplayTrack.GetEvents(track, replay.Marks)
	local length = math.max(0.1, replay.Length)

	local time, isPlaying, speed = State.value(0), State.value(true), State.value(1)
	local isFree = State.value(false)
	local facts = State.value("")
	--- The latest one that is close enough.
	local current: State.State<ReplayTrack.Event?> = State.computed(
		scope,
		{ time },
		function(at): ReplayTrack.Event?
			local found: ReplayTrack.Event? = nil
			for _, event in events do
				if at >= event.At - EVENT_BEFORE and at <= event.At + EVENT_AFTER then
					found = event
				end
			end
			return found
		end
	)

	-- The map is what this is about, and the panel covers it. It comes back when the replay is closed there.
	local hadPanel = Windows.PanelOpen:get()
	Windows.ClosePanel()

	local folder: Folder = New(scope, "Folder", { Name = "KeystoneReplay", Parent = Workspace })
	local main = Ghost(scope, { Person = replay.Main, IsMain = true, Parent = folder })
	local others: { { Ghost: Ghost.Ghost, Track: ReplayTrack.Track } } = {}
	for _, person in replay.Others do
		table.insert(others, {
			Ghost = Ghost(scope, { Person = person, IsMain = false, Parent = folder }),
			Track = ReplayTrack.New(person),
		})
	end
	local moveGround = if isPlain then Ground.Build(scope, { Floor = floor, Parent = folder }) else nil
	local path = Path(scope, {
		Track = track,
		Events = events,
		Current = current,
		Hip = replay.Main.Body.Hip,
		Parent = folder,
	})
	Controls(scope, {
		Title = replay.Main.DisplayName,
		Name = `@{replay.Main.Name}`,
		When = DateTime.fromUnixTimestamp(replay.At):FormatLocalTime("LT", "en-us"),
		UserId = replay.Main.UserId,
		Length = length,
		Moment = replay.Moment,
		Events = events,
		Leaps = track.Leaps,
		Time = time,
		IsPlaying = isPlaying,
		Speed = speed,
		IsFree = isFree,
		Facts = facts,
		Current = current,
		Origin = describeOrigin(replay),
		OnJoin = if origin
				and origin.CanJoin
				and Session.CanUse("joinplayer")
			then function(from)
				Runner.Run(`joinplayer {replay.Main.UserId}`, from)
			end
			else nil,
		OnClose = function()
			task.spawn(function()
				Runner.Run("unreplay")
				if hadPanel then
					Windows.OpenPanel()
				end
			end)
		end,
	})

	--- Looks for the ground under the soles. Ghosts are never hit by rays.
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	local function getHeight(moment: ReplayTrack.Moment?): number?
		if not moment or not moment.IsAlive then
			return nil
		elseif isPlain then
			return moment.Frame.Position.Y - replay.Main.Body.Hip - floor
		end
		local characters: { Instance } = {}
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(characters, player.Character)
			end
		end
		rays.FilterDescendantsInstances = characters
		local hit = Workspace:Raycast(moment.Frame.Position, Vector3.new(0, -GROUND, 0), rays)
		return if hit then hit.Distance - replay.Main.Body.Hip else nil
	end

	local lastFacts, lastIndex = -math.huge, 0
	local height: number? = nil
	local function draw(delta: number)
		local at = time:get()
		local moment = ReplayTrack.At(track, at)
		if moment and moment.Index ~= lastIndex then
			lastIndex = moment.Index
			height = getHeight(moment)
		end
		local parts: { BasePart }, frames: { CFrame } = {}, {}
		main.Show(moment, delta, if isPlain then nil else height)
		main.Finish(parts, frames)
		for _, other in others do
			other.Ghost.Show(ReplayTrack.At(other.Track, at), delta)
			other.Ghost.Finish(parts, frames)
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		path.Show(at)
		if moveGround and moment and moment.IsAlive then
			local position = moment.Frame.Position
			moveGround(position, position.Y - replay.Main.Body.Hip)
		end
		if os.clock() - lastFacts >= FACTS_SECONDS then
			lastFacts = os.clock()
			facts:set(describe(moment, height, isPlain))
		end
	end

	--- Points the camera at the ghost. Respawns and other scripts change that, so it is looked at every frame.
	local function aim()
		local camera = Workspace.CurrentCamera
		if camera and camera.CameraSubject ~= main.Eye then
			camera.CameraSubject = main.Eye
		end
	end
	local flying = scope:Child()
	scope:Add(isFree:onChange(function(free)
		flying:Clear()
		if free then
			flying:Add(Freecam({}))
		end
	end))

	draw(0)
	aim()
	scope:Connect(RunService.PreRender, function(delta: number)
		if isPlaying:get() then
			local at = time:get() + delta * speed:get()
			if at >= length then
				at = length
				isPlaying:set(false)
			end
			time:set(at)
		end
		draw(delta)
		if not isFree:get() then
			aim()
		end
	end)

	return function()
		scope:Destroy()
		local camera = Workspace.CurrentCamera
		local own = ownHumanoid()
		if camera and own then
			camera.CameraSubject = own
		end
	end
end
