--!strict
--!native
--[[
	Remembers where every player was during the last seconds, in a ring of samples for each. Whatever is older is
	written over, so it never grows: about 11 kilobytes for each player.

	Movement looks at everyone too, but only six times a second, which is too coarse to be watched, and it leaves out
	those it doesn't check. So this takes samples of its own. It does as little as possible: it finds nothing in the
	character again that it knows already, asks for the ping only now and then, and players take turns, so that no
	frame has to look at all of them.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent.Parent
local Effects = require(Server.Effects)
local Format = require(Server.Parent.Shared.ReplayFormat)

--- Seconds between two samples of a player.
local INTERVAL = 1 / 12
--- Seconds that are kept: what a replay shows before and after a finding, and some room.
local KEPT = 27
local CAPACITY = math.ceil(KEPT / INTERVAL)
--- Seconds that it may take in one frame. Whoever doesn't get a turn then gets the next one.
local BUDGET = 0.0004
--- Samples from one to the next that GetWay looks at: half a second.
local WAY_STEP = 6
--- The ping is asked for with every so manyth sample.
local PING_EVERY = 6
--- Different seats that are remembered for one player.
local MAX_SEATS = 12
--- Studs of the largest vehicle that is drawn as large as it is.
local MAX_VEHICLE = 60

type Seat = Format.Seat

--- One player, from one moment to another. Samples are in order, and their times start at 0 with From.
export type Track = {
	Samples: buffer,
	Count: number,
	Seats: { [string]: Seat },
	--- Whether ;invisible was on at any time.
	WasHidden: boolean,
}

type Watch = {
	Player: Player,
	Ring: buffer,
	--- The index that is written next, and how many were ever written.
	Next: number,
	Written: number,
	Character: Model?,
	Humanoid: Humanoid?,
	Root: BasePart?,
	Last: CFrame,
	Ping: number,
	Turns: number,
	Seat: Instance?,
	SeatIndex: number,
	Seats: { [number]: Seat },
	SeatCount: number,
}

local Recorder = {}

Recorder.INTERVAL = INTERVAL

local watches: { Watch } = {}
local byPlayer: { [Player]: Watch } = {}
--- Whose turn is next, and how many turns are due.
local turn, due = 0, 0
local connection: RBXScriptConnection? = nil
--- Times are counted from here, so that they fit into 32 bits of milliseconds. A while ago, since what is copied can
--- begin before this server did.
local epoch = os.clock() - 1000

--- Finds the parts of a character once, as long as they stay in it.
local function find(watch: Watch): (Humanoid?, BasePart?)
	local character = watch.Player.Character
	local humanoid, root = watch.Humanoid, watch.Root
	if character ~= watch.Character or not root or root.Parent ~= character or not humanoid then
		watch.Character = character
		humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local found = if character then character:FindFirstChild("HumanoidRootPart") else nil
		root = if found and found:IsA("BasePart") then found else nil
		watch.Humanoid, watch.Root = humanoid, root
	end
	return humanoid, root
end

--- The number of what somebody sits in. Its box is only measured when they sit down.
local function noteSeat(watch: Watch, seat: BasePart?, root: BasePart): number
	if seat == watch.Seat then
		return watch.SeatIndex
	end
	watch.Seat = seat
	watch.SeatIndex = 0
	if not seat then
		return 0
	end
	watch.SeatCount += 1
	local index = watch.SeatCount
	watch.Seats[index - MAX_SEATS] = nil
	-- A vehicle is the model right around its seat. One that is as large as a building isn't one.
	local model = seat:FindFirstAncestorOfClass("Model")
	local name, box, size = seat.Name, seat.CFrame, seat.Size
	if model then
		local middle, extents = model:GetBoundingBox()
		if math.max(extents.X, extents.Y, extents.Z) <= MAX_VEHICLE then
			name, box, size = model.Name, middle, extents
		end
	end
	watch.Seats[index] = { Name = name, Size = size, Offset = root.CFrame:ToObjectSpace(box) }
	watch.SeatIndex = index
	return index
end

local function sample(watch: Watch, now: number)
	local before = watch.Character
	local humanoid, root = find(watch)
	local index = watch.Next
	watch.Next = (index + 1) % CAPACITY
	watch.Written += 1
	watch.Turns += 1
	if watch.Turns % PING_EVERY == 1 then
		watch.Ping = watch.Player:GetNetworkPing() * 1000
	end
	local time = math.floor((now - epoch) * 1000)
	local flags = if Effects.Has(watch.Player, "Invisible") then Format.HIDDEN else 0
	local frame = if root then root.CFrame else nil
	-- A position that isn't a number can't be shown.
	if not humanoid or not root or not frame or humanoid.Health <= 0 or frame.Position ~= frame.Position then
		watch.Seat, watch.SeatIndex = nil, 0
		Format.Write(watch.Ring, index, time, Vector3.zero, 0, 0, 0, Vector3.zero, 7, flags, watch.Ping, 0)
		return
	end
	flags += Format.ALIVE
	if frame ~= watch.Last then
		flags += Format.IS_NEW
		watch.Last = frame
	end
	if before ~= watch.Character then
		flags += Format.FIRST
	end
	local pitch, yaw, roll = frame:ToOrientation()
	Format.Write(
		watch.Ring,
		index,
		time,
		frame.Position,
		pitch,
		yaw,
		roll,
		root.AssemblyLinearVelocity,
		Format.ReadState(humanoid:GetState()),
		flags,
		watch.Ping,
		noteSeat(watch, humanoid.SeatPart, root)
	)
end

local function onStep(delta: number)
	local count = #watches
	if count == 0 then
		return
	end
	-- After a long frame nobody gets two turns at once, which would only be the same twice.
	due = math.min(due + delta * count / INTERVAL, count)
	local started = os.clock()
	while due >= 1 do
		due -= 1
		turn = turn % #watches + 1
		sample(watches[turn], os.clock())
		if os.clock() - started > BUDGET then
			break
		end
	end
end

local function add(player: Player)
	if byPlayer[player] then
		return
	end
	local watch: Watch = {
		Player = player,
		Ring = buffer.create(CAPACITY * Format.SIZE),
		Next = 0,
		Written = 0,
		Character = nil,
		Humanoid = nil,
		Root = nil,
		Last = CFrame.identity,
		Ping = 0,
		Turns = 0,
		Seat = nil,
		SeatIndex = 0,
		Seats = {},
		SeatCount = 0,
	}
	byPlayer[player] = watch
	table.insert(watches, watch)
end

--- Forgets a player. Copy what is still needed first.
function Recorder.Remove(player: Player)
	local watch = byPlayer[player]
	if watch then
		byPlayer[player] = nil
		table.remove(watches, table.find(watches, watch) :: number)
	end
end

--- Starts looking at everyone here, or stops and forgets it all.
function Recorder.SetOn(isOn: boolean)
	if isOn and not connection then
		connection = RunService.Heartbeat:Connect(onStep)
		for _, player in Players:GetPlayers() do
			add(player)
		end
	elseif not isOn and connection then
		connection:Disconnect()
		connection = nil
		table.clear(watches)
		table.clear(byPlayer)
	end
end

function Recorder.IsOn(): boolean
	return connection ~= nil
end

--- Starts looking at somebody who joined.
function Recorder.Add(player: Player)
	if connection then
		add(player)
	end
end

--- Copies what is known about a player between two moments, by os.clock. With a step of 2, only every second sample, and
--- those at which somebody came, died or came back. Nil when there is nothing.
function Recorder.Copy(player: Player, from: number, to: number, step: number?): Track?
	local watch = byPlayer[player]
	if not watch then
		return nil
	end
	local first, last = math.floor((from - epoch) * 1000), math.floor((to - epoch) * 1000)
	local every = step or 1
	local stored = math.min(watch.Written, CAPACITY)
	local samples = buffer.create(stored * Format.SIZE)
	local count, skipped = 0, 0
	--- Whether something arrived with a sample that was left out, and whether the last one that wasn't had a character.
	local hasNews, wasAlive = 0, 0
	local wasHidden = false
	local seats: { [string]: Seat } = {}
	for back = stored, 1, -1 do
		local at = ((watch.Next - back) % CAPACITY) * Format.SIZE
		local time = buffer.readu32(watch.Ring, at)
		if time < first or time > last then
			continue
		end
		local flags = buffer.readu8(watch.Ring, at + 29)
		wasHidden = wasHidden or bit32.band(flags, Format.HIDDEN) ~= 0
		-- The first sample of a character is where a line ends.
		skipped += 1
		local isAlive = bit32.band(flags, Format.ALIVE)
		if skipped < every and isAlive == wasAlive and bit32.band(flags, Format.FIRST) == 0 then
			hasNews = bit32.bor(hasNews, bit32.band(flags, Format.IS_NEW))
			continue
		end
		local into = count * Format.SIZE
		buffer.copy(samples, into, watch.Ring, at, Format.SIZE)
		buffer.writeu32(samples, into, time - first)
		buffer.writeu8(samples, into + 29, bit32.bor(flags, hasNews))
		skipped, hasNews, wasAlive = 0, 0, isAlive
		count += 1
		local seat = watch.Seats[buffer.readu16(watch.Ring, at + 32)]
		if seat then
			-- By text, since remotes turn a table with some numbers as keys into something else.
			seats[tostring(buffer.readu16(watch.Ring, at + 32))] = seat
		end
	end
	if count == 0 then
		return nil
	end
	local whole = buffer.create(count * Format.SIZE)
	buffer.copy(whole, 0, samples, 0, count * Format.SIZE)
	return { Samples = whole, Count = count, Seats = seats, WasHidden = wasHidden }
end

--- Where a player was in each second between two moments, by os.clock. Costs much less than a copy: it looks at two
--- samples a second.
function Recorder.GetWay(player: Player, from: number, to: number): { [number]: Vector3 }
	local places = {}
	local watch = byPlayer[player]
	if not watch then
		return places
	end
	local ring = watch.Ring
	local first, last = math.floor((from - epoch) * 1000), math.floor((to - epoch) * 1000)
	for back = math.min(watch.Written, CAPACITY), 1, -WAY_STEP do
		local at = ((watch.Next - back) % CAPACITY) * Format.SIZE
		local time = buffer.readu32(ring, at)
		local second = (time - first) // 1000
		if
			time >= first
			and time <= last
			and not places[second]
			and bit32.band(buffer.readu8(ring, at + 29), Format.ALIVE) ~= 0
		then
			places[second] = Vector3.new(
				buffer.readf32(ring, at + 4),
				buffer.readf32(ring, at + 8),
				buffer.readf32(ring, at + 12)
			)
		end
	end
	return places
end

--- Where somebody was in each second of a track.
function Recorder.GetPlaces(track: Track): { [number]: Vector3 }
	local places = {}
	for index = 0, track.Count - 1 do
		local second = buffer.readu32(track.Samples, index * Format.SIZE) // 1000
		if not places[second] then
			local at = Format.Read(track.Samples, index)
			if bit32.band(at.Flags, Format.ALIVE) ~= 0 then
				places[second] = Vector3.new(at.X, at.Y, at.Z)
			end
		end
	end
	return places
end

--- Where a player was at the last sample, or nil.
function Recorder.GetLast(player: Player): Vector3?
	local watch = byPlayer[player]
	if not watch or watch.Written == 0 then
		return nil
	end
	local last = Format.Read(watch.Ring, (watch.Next - 1) % CAPACITY)
	return if bit32.band(last.Flags, Format.ALIVE) ~= 0 then Vector3.new(last.X, last.Y, last.Z) else nil
end

return Recorder
