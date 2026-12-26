--!strict
--!native
--[[
	Tells devices where bots are, ten times a second and never more than somebody's connection should have to take.

		Sender.Put(entry)        -- it is somewhere, or does something else than before
		Sender.Take(entry)       -- it is gone
		Sender.Step(tick, untilWhen)  -- sends the news of a tick, and returns whether all of it is out
		Sender.Look(player, x, z)     -- their camera is somewhere else than their character

	Bots are kept by the tile of the map that they are in. Each player gets the tiles around them, those near all the time and
	those farther away less often, see BANDS. Usually only bots that did something are in it, and now and then all of them, so that
	whoever missed a packet is right again soon. What is written of a tile is the same for everybody, so that is done once.

	Everybody within reach is sent, however many that are, or they would come and go on the screen with every step. When it is too much
	for one tick, those that are nearest come first, and those of the last band get what is left and some more in every tick. So
	many bots make the far ones less smooth, and never let one be missing.

	Devices have everybody where the last news said a moment later, and then stop them. So no walker may go into a tile without a word:
	a new one is sent to those near it at once, and whoever comes into one that isn't sent in every tick is told of by themselves.

	Who watches somebody else or flies around has the camera far from their character. Their device says where it is, and then they get
	those around it. That is believed for a few seconds, and tells them nothing that they couldn't find out by going there.

	Everybody who has the effect Horde gets it. Where somebody is who can't be seen says nothing here: packets only go to them.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent
local Effects = require(Server.Effects)
local HordeWire = require(Server.Parent.Shared.HordeWire)
local Network = require(Server.Network)

--- One bot in here. Changed is the tick in which it last did something.
export type Entry = {
	Shown: HordeWire.Shown,
	Changed: number,
	Tile: Tile?,
	--- When it came into that from another one, in ticks.
	CameAt: number?,
	--- Its place in the list of the tile.
	Slot: number,
}

type Tile = {
	X: number,
	Z: number,
	Entries: { Entry },
	--- Which of the ticks are its own, so that not all are sent in the same one.
	Phase: number,
	--- When somebody came into it from another one last, in ticks.
	CameAt: number,
	--- What was written of it, by what is in it, and in which tick.
	Written: { [number]: { buffer } },
	WrittenAt: { [number]: number },
}

--- A tile that somebody gets: every how many ticks, and whether all of it has to be sent the next time.
type Watched = { Tile: Tile, Band: number, IsNew: boolean, IsLate: boolean, Seen: number }

type Viewer = {
	Player: Player,
	X: number,
	Z: number,
	--- Where they were when it was worked out last which tiles they get.
	LookedX: number,
	LookedZ: number,
	Watched: { Watched },
	ByTile: { [Tile]: Watched },
	--- Those that didn't fit into a tick, the first to be sent in the next one. LateFar are those of the last band.
	Late: { Watched },
	LateFar: { Watched },
	--- Bytes that the last band can still have. Below zero when it had more than its share.
	Credit: number,
	Round: number,
	--- How far each band goes for them, squared.
	Ends: { number },
}

type Band = {
	--- Studs from somebody, and how many bots until the next band begins.
	Studs: number,
	Bots: number,
	--- Ticks between two times, and between two times with all bots of the tile.
	Every: number,
	Full: number,
}

local Sender = {
	--- Bytes and packets that have been sent in all.
	Bytes = 0,
	Packets = 0,
}

local BANDS: { Band } = {
	{ Studs = 80, Bots = 100, Every = 1, Full = 20 },
	{ Studs = 200, Bots = 350, Every = 3, Full = 51 },
	{ Studs = HordeWire.REACH, Bots = 1000, Every = 10, Full = 50 },
	{ Studs = HordeWire.REACH, Bots = math.huge, Every = 30, Full = 90 },
}
local LAST = #BANDS
--- Ticks between two looks at who is near what, and the studs that somebody moves after which there is one at once.
local LOOKS, JUMP = 5, 64
--- The most bytes for one player in a tick, which are 30 KB a second, and how many times something that stopped is said.
local MOST, REPEATS = 3000, 3
--- How many the last band gets on top of that, on average, besides what is left of it, and how many it can save up. So those that are
--- near lose nothing when there are more than a thousand.
local FOR_LAST, MOST_CREDIT = 600, 1800
--- Seconds for which it is believed where a camera is. Its device says so again before that.
local BELIEVED = 10
--- The band in which whoever comes into a tile is told of at once. In the one before it everything is, and beyond it nobody sees them stop.
local TOLD = 2
local TILE = HordeWire.TILE
--- The largest coordinate that the number of a tile can say.
local FARTHEST = 32000 * TILE

local tiles: { [number]: Tile } = {}
local tileCount = 0
--- Tiles that are new since the present tick began to be sent, and those that were in the one before it.
local coming: { Tile }, fresh: { Tile } = {}, {}
local viewers: { [Player]: Viewer } = {}
--- Where cameras are that aren't with their character, and until when that counts.
local views: { [Player]: { X: number, Z: number, Until: number } } = {}
--- What is left to do in the present tick.
local queue: { Viewer } = {}
local working = -1
--- How many ticks after the one before it that is. More than one when the server is slow.
local passed = 1
local epoch = 0
--- The last tick that was sent, or is being sent.
local sentTick = 0

local function keyOf(x: number, z: number): number
	return (x + 32768) * 65536 + z + 32768
end

local function leave(entry: Entry)
	local tile = entry.Tile
	if tile then
		local list = tile.Entries
		local last = list[#list]
		list[entry.Slot] = last
		last.Slot = entry.Slot
		list[#list] = nil
		entry.Tile = nil
		if #list == 0 then
			tiles[keyOf(tile.X, tile.Z)] = nil
			tileCount -= 1
		end
	end
end

--- Notes where a bot is now. For whenever it has moved.
function Sender.Put(entry: Entry)
	local shown = entry.Shown
	local x, z = shown.X // TILE, shown.Z // TILE
	local tile = entry.Tile
	if tile and tile.X == x and tile.Z == z then
		return
	end
	leave(entry)
	-- That is sent with the next tick.
	entry.CameAt = if tile then sentTick + 1 else nil
	local key = keyOf(x, z)
	local new = tiles[key]
	if not new then
		new = {
			X = x,
			Z = z,
			Entries = {},
			Phase = (x * 7 + z * 3) % 1020,
			CameAt = -1,
			Written = {},
			WrittenAt = {},
		}
		tiles[key] = new
		tileCount += 1
		table.insert(coming, new)
	end
	if tile then
		new.CameAt = sentTick + 1
	end
	table.insert(new.Entries, entry)
	entry.Tile, entry.Slot = new, #new.Entries
end

--- Forgets one.
function Sender.Take(entry: Entry)
	leave(entry)
end

--- Says which epoch packets are from now on, and forgets everybody who got the last one.
function Sender.Begin(newEpoch: number)
	epoch = newEpoch
	table.clear(viewers)
	table.clear(queue)
	working, sentTick = -1, 0
end

--- Whether something that happens every so many ticks is due in this one, or was in one that had to be left out before it.
local function isDue(tick: number, every: number): boolean
	return tick // every ~= (tick - passed) // every
end

--- What is written of a tile for a band: all of its bots, or those that did something lately.
local function write(tile: Tile, band: number, isFull: boolean, tick: number): { buffer }
	local every = BANDS[band].Every
	local kind = every * 2 + (if isFull then 1 else 0)
	if tile.WrittenAt[kind] == tick then
		return tile.Written[kind]
	end
	local list: { HordeWire.Shown } = {}
	-- Devices take that long to get everybody to where they are now.
	local pause = math.min(math.ceil(every / passed) * passed, 255)
	local since = if isFull then -math.huge else tick - REPEATS * pause
	for _, entry in tile.Entries do
		if entry.Changed > since then
			table.insert(list, entry.Shown)
		end
	end
	local chunks: { buffer } = {}
	for first = 1, #list, HordeWire.CROWD do
		local last = math.min(first + HordeWire.CROWD - 1, #list)
		table.insert(chunks, HordeWire.Chunk(tile.X, tile.Z, pause, list, first, last))
	end
	tile.Written[kind], tile.WrittenAt[kind] = chunks, tick
	return chunks
end

--- What is written of those that have just come into a tile.
local function writeComers(tile: Tile, band: number, tick: number): { buffer }
	local kind = -band
	if tile.WrittenAt[kind] == tick then
		return tile.Written[kind]
	end
	local list: { HordeWire.Shown } = {}
	for _, entry in tile.Entries do
		if entry.CameAt and entry.CameAt > tick - passed then
			table.insert(list, entry.Shown)
		end
	end
	local pause = math.min(math.ceil(BANDS[band].Every / passed) * passed, 255)
	local chunks: { buffer } = {}
	for first = 1, #list, HordeWire.CROWD do
		local last = math.min(first + HordeWire.CROWD - 1, #list)
		table.insert(chunks, HordeWire.Chunk(tile.X, tile.Z, pause, list, first, last))
	end
	tile.Written[kind], tile.WrittenAt[kind] = chunks, tick
	return chunks
end

--- The square of how far a tile is away from somebody.
local function awayOf(viewer: Viewer, tile: Tile): number
	local left, top = tile.X * TILE, tile.Z * TILE
	local x, z = math.clamp(viewer.X, left, left + TILE), math.clamp(viewer.Z, top, top + TILE)
	return (x - viewer.X) ^ 2 + (z - viewer.Z) ^ 2
end

--- Works out which tiles somebody gets, the nearest first.
local function look(viewer: Viewer)
	local near: { { Tile: Tile, Away: number } } = {}
	local farthest = BANDS[LAST].Studs
	for _, tile in tiles do
		local away = awayOf(viewer, tile)
		if away < farthest * farthest then
			table.insert(near, { Tile = tile, Away = away })
		end
	end
	table.sort(near, function(a: { Away: number }, b: { Away: number })
		return a.Away < b.Away
	end)
	viewer.Round += 1
	viewer.LookedX, viewer.LookedZ = viewer.X, viewer.Z
	local watched: { Watched } = {}
	local count, band = 0, 1
	for index, one in BANDS do
		viewer.Ends[index] = one.Studs ^ 2
	end
	for _, one in near do
		while BANDS[band] and (count >= BANDS[band].Bots or one.Away >= BANDS[band].Studs ^ 2) do
			viewer.Ends[band] = math.min(viewer.Ends[band], one.Away)
			band += 1
		end
		if not BANDS[band] then
			break
		end
		count += #one.Tile.Entries
		local known = viewer.ByTile[one.Tile]
		if not known then
			known = { Tile = one.Tile, Band = band, IsNew = true, IsLate = false, Seen = 0 }
			viewer.ByTile[one.Tile] = known
		elseif known.Band ~= band then
			known.Band, known.IsNew = band, true
		end
		known.Seen = viewer.Round
		table.insert(watched, known)
	end
	viewer.Watched = watched
	for tile, known in viewer.ByTile do
		if known.Seen ~= viewer.Round then
			viewer.ByTile[tile] = nil
			-- One that is empty now can still be in the list of what is late.
			known.IsLate = false
		end
	end
end

--- Adds the tiles that have come into being since the last tick, without looking at all others.
local function addFresh(viewer: Viewer)
	for _, tile in fresh do
		local away = awayOf(viewer, tile)
		for band, ends in viewer.Ends do
			if away < ends and not viewer.ByTile[tile] then
				local new = { Tile = tile, Band = band, IsNew = true, IsLate = false, Seen = viewer.Round }
				viewer.ByTile[tile] = new
				table.insert(viewer.Watched, new)
				break
			end
		end
	end
end

--- Sends somebody what is due in a tick.
local function serve(viewer: Viewer, tick: number)
	local character = viewer.Player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local view = views[viewer.Player]
	if view and os.clock() < view.Until then
		viewer.X, viewer.Z = view.X, view.Z
	elseif root and root:IsA("BasePart") then
		viewer.X, viewer.Z = root.Position.X, root.Position.Z
	end
	local movedX, movedZ = viewer.X - viewer.LookedX, viewer.Z - viewer.LookedZ
	-- Whoever is somewhere else at once doesn't wait for those who are there.
	local hasJumped = movedX * movedX + movedZ * movedZ > JUMP * JUMP
	if #viewer.Watched == 0 or isDue(tick, LOOKS) or viewer.Round == 0 or hasJumped then
		look(viewer)
	else
		addFresh(viewer)
	end
	local chunks: { buffer } = {}
	local bytes = HordeWire.HEAD
	local late: { Watched }, lateFar: { Watched } = {}, {}
	local function add(watched: Watched)
		local band = BANDS[watched.Band]
		local isFull = watched.IsNew or watched.IsLate or isDue(tick + watched.Tile.Phase, band.Full)
		local written = write(watched.Tile, watched.Band, isFull, tick)
		local length = 0
		for _, chunk in written do
			length += buffer.len(chunk)
		end
		local isFar = watched.Band == LAST
		if if isFar then viewer.Credit <= 0 else bytes + length > MOST and bytes > HordeWire.HEAD then
			watched.IsLate = true
			table.insert(if isFar then lateFar else late, watched)
			return
		end
		watched.IsNew, watched.IsLate = false, false
		bytes += length
		if isFar then
			viewer.Credit -= length
		end
		for _, chunk in written do
			table.insert(chunks, chunk)
		end
	end
	for _, watched in viewer.Late do
		if watched.IsLate then
			add(watched)
		end
	end
	--- Those of the last band whose turn it is.
	local far: { Watched } = {}
	for _, watched in viewer.Watched do
		if
			not watched.IsLate
			and (watched.IsNew or isDue(tick + watched.Tile.Phase, BANDS[watched.Band].Every))
		then
			if watched.Band == LAST then
				table.insert(far, watched)
			else
				add(watched)
			end
		elseif not watched.IsLate and watched.Band == TOLD and watched.Tile.CameAt > tick - passed then
			-- If there is no room for that it isn't worth making others wait.
			local written = writeComers(watched.Tile, watched.Band, tick)
			for _, chunk in written do
				if bytes + buffer.len(chunk) <= MOST then
					bytes += buffer.len(chunk)
					table.insert(chunks, chunk)
				end
			end
		end
	end
	viewer.Credit = math.min(viewer.Credit + math.max(MOST - bytes, 0) + FOR_LAST, MOST_CREDIT)
	for _, list in { viewer.LateFar, far } do
		for _, watched in list do
			if watched.IsLate or list == far then
				add(watched)
			end
		end
	end
	viewer.Late, viewer.LateFar = late, lateFar
	for _, packet in HordeWire.Pack(epoch, tick, chunks) do
		Sender.Bytes += buffer.len(packet)
		Sender.Packets += 1
		Network.Stream(viewer.Player, packet)
	end
end

--- Sends what is due in a tick, and in those that were left out before it when the server was slow, until a time on os.clock().
--- Returns whether everybody has it. Call it with the same tick again until it says so.
function Sender.Step(tick: number, untilWhen: number): boolean
	if working ~= tick then
		passed = if working < 0 then 1 else math.max(tick - working, 1)
		working, sentTick = tick, tick
		coming, fresh = fresh, coming
		table.clear(coming)
		table.clear(queue)
		for _, player in Players:GetPlayers() do
			if Effects.Has(player, "Horde") then
				local viewer = viewers[player]
				if not viewer then
					viewer = {
						Player = player,
						X = 0,
						Z = 0,
						LookedX = 0,
						LookedZ = 0,
						Watched = {},
						ByTile = {},
						Late = {},
						LateFar = {},
						Credit = 0,
						Round = 0,
						Ends = {},
					}
					viewers[player] = viewer
				end
				table.insert(queue, viewer :: Viewer)
			end
		end
		for player in viewers do
			if player.Parent ~= Players then
				viewers[player] = nil
			end
		end
		for player in views do
			if player.Parent ~= Players then
				views[player] = nil
			end
		end
	end
	while #queue > 0 do
		local viewer = table.remove(queue) :: Viewer
		if viewer.Player.Parent == Players then
			serve(viewer, tick)
		end
		if os.clock() >= untilWhen then
			return #queue == 0
		end
	end
	return true
end

--- Around which place somebody gets bots, or nil when they don't get any. For whoever sends something about them.
function Sender.PlaceOf(player: Player): (number?, number?)
	local viewer = viewers[player]
	if viewer and viewer.Round > 0 then
		return viewer.X, viewer.Z
	end
	return nil, nil
end

--- Notes where the camera of somebody is, or with nil that it is with their character.
function Sender.Look(player: Player, x: number?, z: number?)
	views[player] = if x and z then { X = x, Z = z, Until = os.clock() + BELIEVED } else nil
end

--- Forgets everything, for when the last bot is gone. Not where cameras are: those who watch somebody would see none of the next
--- ones until their device says it again.
function Sender.Clear()
	table.clear(tiles)
	for player, view in views do
		if player.Parent ~= Players or os.clock() >= view.Until then
			views[player] = nil
		end
	end
	table.clear(viewers)
	table.clear(queue)
	table.clear(coming)
	table.clear(fresh)
	tileCount, working, sentTick = 0, -1, 0
end

--- Tiles with bots in them, for tests.
function Sender.CountTiles(): number
	return tileCount
end

--- Whether a coordinate that a device sent can be one of the map.
local function isPlace(value: unknown): boolean
	return type(value) == "number" and math.abs(value) <= FARTHEST
end

Network.Handle("bots", function(player: Player, payload: unknown)
	local place: any = if type(payload) == "table" then payload else nil
	if not place then
		return Network.REFUSAL
	elseif place.X == nil and place.Z == nil then
		Sender.Look(player)
	elseif isPlace(place.X) and isPlace(place.Z) then
		Sender.Look(player, place.X, place.Z)
	else
		return Network.REFUSAL
	end
	return { Ok = true }
end, function(player: Player)
	return Effects.Has(player, "Horde")
end)

return Sender
