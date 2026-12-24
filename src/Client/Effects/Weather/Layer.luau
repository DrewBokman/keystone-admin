--!strict
--[[
	A fixed number of tiles, each a box of air full of flakes, that are always where the camera looks.

	Space is divided into slots, which never move. Tiles go to the slots nearest to the camera that are in the picture.
	One that stays in the picture stays where it is. One that leaves it is moved to a slot that comes into
	it, and takes its flakes along, since they are locked to its part. So wherever the camera flies, turns or jumps to,
	it snows there from the first frame on, as densely as after a while of standing still. Nothing has to
	fall or fill up first, and no device draws more for it.

	A slot fades in with distance, so nobody sees one appear. What changes for another reason than the camera, such as a
	roof that is built, takes FADE_SECONDS.
]]

--- Seconds in which a tile comes and goes in the middle of the picture.
local FADE_SECONDS = 0.3
--- The last part of the way to the furthest slot, in which tiles fade out, and the studs in which they do close by.
--- Short, since what is half seen costs as much as the rest.
local FAR_FADE = 0.15
local NEAR_FADE = 6
--- Studs that the camera moves while a tile fades completely, at the most sudden.
local FADE_STUDS = 4
--- Smaller changes aren't worth setting.
local SMALLEST = 0.04
--- A tile that is seen less than this may be moved away from the middle of the picture.
local HARDLY = 0.15
--- The part of a slot that has to reach into the picture. Tiles that only touch it with a corner would be wasted.
local CORE = 0.7
--- Studs from where tiles should wait that aren't needed before they are brought along.
local WAIT_STUDS = 20

--- What a slot is like: unknown when nil, else CLOSED, WHOLE, or how it is halved, as the caller likes.
export type State = number?

export type Tile = {
	--- The slot that it is in, by its key.
	Slot: number?,
	--- What the last slot was like that it was placed in.
	State: number,
	Part: Part,
	Emitters: { ParticleEmitter },
	--- What each emitter makes when the whole tile is in use.
	Rates: { number },
	--- How much of it is seen, from 0 to 1, how much should be, and how much is set.
	Seen: number,
	Goal: number,
	Set: number,
	--- The last update that needed it, and the last that didn't although it was in the picture.
	Update: number,
	Left: number,
}

--- What the camera sees, in the space that the slots are in: the five planes around it, which point inwards.
export type View = { Position: Vector3, Planes: { Vector3 } }

export type Options = {
	--- Studs across and high. A layer without a height has no slots above each other, and Place knows
	--- how high they are.
	Size: number,
	Height: number,
	--- The middle of what a slot shows above the middle of the slot, or above the camera without a height, and
	--- half of how high that reaches.
	Middle: number,
	Extent: number,
	--- Studs from the camera at which slots begin and end.
	From: number,
	To: number,
	Tiles: { Tile },
	--- What the slot with these numbers is like now. Those that aren't known are left out.
	Judge: (x: number, y: number, z: number, view: View) -> State,
	--- Puts a tile into a slot. It still has the state from before.
	Place: (tile: Tile, x: number, y: number, z: number, state: number) -> (),
}

export type Layer = {
	--- Gives out the tiles anew. IsAgain says that roofs have changed, so what lies on them is put into its
	--- place again. Returns whether a slot still waits for a tile that has to fade before. Then this has to be called
	--- again in the next frame.
	Update: (self: Layer, view: View, isAgain: boolean) -> boolean,
	--- Goes on with what comes and goes. Has to be called in every frame, right after Update, with the seconds that
	--- have passed and the studs that the camera has moved since the last one.
	Fade: (self: Layer, delta: number, moved: number) -> (),
	--- Brings the tiles that aren't needed to a place in the picture, where nobody sees them. Roblox may let emitters
	--- rest that are outside of it, and these should stay full.
	Wait: (self: Layer, position: Vector3) -> (),
}

local Layer = { CLOSED = 0, WHOLE = 1 }

--- Whether the core of a box reaches into the picture, half as wide and high as given.
function Layer.isSeen(view: View, middle: Vector3, width: number, height: number): boolean
	local offset = middle - view.Position
	for _, plane in view.Planes do
		local reach = (math.abs(plane.X) + math.abs(plane.Z)) * width + math.abs(plane.Y) * height
		if offset:Dot(plane) + reach * CORE < 0 then
			return false
		end
	end
	return true
end

local function show(tile: Tile)
	local seen = tile.Seen
	if math.abs(seen - tile.Set) > SMALLEST or (seen ~= tile.Set and (seen == 0 or seen == 1)) then
		tile.Set = seen
		for _, emitter in tile.Emitters do
			emitter.LocalTransparencyModifier = 1 - seen
		end
	end
end

--- The slots of one level that can be in reach of a camera somewhere in the slot 0, 0, as x and z in one list.
local function findColumns(size: number, to: number): { number }
	local columns: { number } = {}
	local wide = math.ceil(to / size)
	for x = -wide, wide do
		for z = -wide, wide do
			local gapX, gapZ = math.max(0, math.abs(x) - 0.5), math.max(0, math.abs(z) - 0.5)
			if (gapX * gapX + gapZ * gapZ) * size * size < to * to then
				table.insert(columns, x)
				table.insert(columns, z)
			end
		end
	end
	return columns
end

--- One number for three.
local function getKey(x: number, y: number, z: number): number
	return (x * 2 ^ 17 + y) * 2 ^ 17 + z
end

function Layer.new(options: Options): Layer
	local size, height, from, to = options.Size, options.Height, options.From, options.To
	local tiles = options.Tiles
	local columns = findColumns(size, to)
	--- Slots are sorted by one number, which is much faster: their distance, and below that the column and level.
	local LEVELS = 2 ^ 5
	local PLACES = LEVELS * 2 ^ 10
	assert(#columns < PLACES / LEVELS and (height == 0 or 2 * to / height < LEVELS - 2), "too many slots")
	local self = {} :: Layer

	local order: { number } = {}
	local reaches: { number } = {}
	local bySlot: { [number]: Tile } = {}
	--- By key, the slots in the picture that stay empty, under a roof or too far away, now and in the last update.
	local empty: { [number]: boolean }, wasEmpty: { [number]: boolean } = {}, {}
	--- The slots that get a tile: their numbers, state, distance and how much of them should be seen.
	local xs: { number }, ys: { number }, zs: { number } = {}, {}, {}
	local states: { number }, distances: { number }, goals: { number } = {}, {}, {}
	--- Which of those have no tile yet.
	local missing: { number } = {}
	local update = 0
	local isSettled = true

	--- Puts the slots in the picture in order. The numbers are those of the slot that the camera is in. The planes
	--- of the view leave a stretch of each column, so slots needn't be looked at one by one.
	local function sortVisible(view: View, baseX: number, baseY: number, baseZ: number)
		local position, planes = view.Position, view.Planes
		for index, plane in planes do
			local reach = (math.abs(plane.X) + math.abs(plane.Z)) * size / 2
				+ math.abs(plane.Y) * options.Extent
			reaches[index] = reach * CORE + plane.Y * options.Middle
		end
		local toMiddleX = (baseX + 0.5) * size - position.X
		local toMiddleY = if height > 0 then (baseY + 0.5) * height - position.Y else 0
		local toMiddleZ = (baseZ + 0.5) * size - position.Z
		local nearest, furthest = from * from, to * to
		table.clear(order)
		for index = 1, #columns, 2 do
			local x, z = columns[index] * size + toMiddleX, columns[index + 1] * size + toMiddleZ
			local across = x * x + z * z
			if across >= furthest then
				continue
			end
			local high = math.sqrt(furthest - across)
			local low = -high
			for number, plane in planes do
				local inside = x * plane.X + z * plane.Z + reaches[number]
				local up = plane.Y
				if up > 0.001 then
					low = math.max(low, -inside / up)
				elseif up < -0.001 then
					high = math.min(high, -inside / up)
				elseif inside < 0 then
					high = -math.huge
				end
				if low >= high then
					break
				end
			end
			if low >= high then
				continue
			elseif height == 0 then
				if low < 0 and high > 0 then
					table.insert(order, (across * 8 // 1 * 2 ^ 10 + index) * LEVELS)
				end
				continue
			end
			for level = math.ceil((low - toMiddleY) / height), math.floor((high - toMiddleY) / height) do
				local y = level * height + toMiddleY
				local squared = across + y * y
				if squared >= nearest then
					table.insert(order, (squared * 8 // 1 * 2 ^ 10 + index) * LEVELS + level + LEVELS / 2)
				end
			end
		end
		table.sort(order)
	end

	--- A tile that isn't needed. One that was in a slot of the same kind can take its flakes along. Those that
	--- are still seen in the picture have to fade before.
	local function findFree(state: number): Tile?
		local best: Tile?, lowest = nil, math.huge
		for _, tile in tiles do
			if tile.Update ~= update and (tile.Left ~= update or tile.Seen < HARDLY) then
				local value = tile.Seen + (if tile.State == state then 0 else 2)
				if value < lowest then
					best, lowest = tile, value
				end
			end
		end
		return best
	end

	local function leave(tile: Tile)
		if tile.Slot then
			bySlot[tile.Slot] = nil
			tile.Slot = nil
		end
	end

	--- What the camera has only just come to see is there at once. A slot that was in the picture without
	--- a tile fades in, or its flakes would pop up before everybody's eyes.
	local function use(tile: Tile, key: number, goal: number)
		if tile.Update ~= update - 1 or tile.Slot ~= key then
			tile.Seen = if wasEmpty[key] then 0 else goal
		end
		tile.Update, tile.Goal = update, goal
	end

	function self.Update(_, view: View, isAgain: boolean): boolean
		local position = view.Position
		local baseX, baseZ = position.X // size, position.Z // size
		local baseY = if height > 0 then position.Y // height else 0
		sortVisible(view, baseX, baseY, baseZ)

		-- The nearest open ones, and how far away the first is that there is no tile left for.
		update += 1
		empty, wasEmpty = wasEmpty, empty
		table.clear(empty)
		local count, reach, isFull = 0, to, false
		for _, value in order do
			local place = value % PLACES
			local column = place // LEVELS
			local x, z = baseX + columns[column], baseZ + columns[column + 1]
			local y = if height > 0 then baseY + place % LEVELS - LEVELS / 2 else 0
			local distance = math.sqrt(value // PLACES / 8)
			local key = getKey(x, y, z)
			local tile = bySlot[key]
			local state = if isFull then Layer.CLOSED else options.Judge(x, y, z, view)
			if state and state ~= Layer.CLOSED and count < #tiles then
				count += 1
				xs[count], ys[count], zs[count] = x, y, z
				states[count], distances[count] = state, distance
				continue
			elseif state then
				empty[key] = true
				if state ~= Layer.CLOSED then
					isFull = true
					reach = distance
				end
			end
			if tile then
				tile.Left = update
			end
		end

		isSettled = false
		table.clear(missing)
		for number = 1, count do
			local distance, state = distances[number], states[number]
			local goal = math.clamp((reach - distance) / (reach * FAR_FADE), 0, 1)
			if from > 0 then
				goal *= math.min(1, (distance - from) / NEAR_FADE)
			end
			goals[number] = goal
			local x, y, z = xs[number], ys[number], zs[number]
			local key = getKey(x, y, z)
			local tile = bySlot[key]
			if not tile then
				table.insert(missing, number)
				continue
			end
			if tile.State ~= state or (isAgain and height == 0) then
				options.Place(tile, x, y, z, state)
				tile.State = state
			end
			use(tile, key, goal)
		end
		local isWaiting = false
		for _, number in missing do
			local state = states[number]
			local tile = findFree(state)
			if not tile then
				isWaiting = true
				break
			end
			local x, y, z = xs[number], ys[number], zs[number]
			local key = getKey(x, y, z)
			leave(tile)
			bySlot[key] = tile
			options.Place(tile, x, y, z, state)
			tile.State = state
			use(tile, key, goals[number])
			tile.Slot = key
		end
		for _, tile in tiles do
			if tile.Update ~= update then
				tile.Goal = 0
			end
		end
		return isWaiting
	end

	function self.Fade(_, delta: number, moved: number)
		if isSettled then
			return
		end
		-- As fast as distances change, however fast the camera is.
		local step = delta / FADE_SECONDS + moved / FADE_STUDS
		isSettled = true
		for _, tile in tiles do
			if tile.Seen ~= tile.Goal then
				tile.Seen = math.clamp(tile.Goal, tile.Seen - step, tile.Seen + step)
				isSettled = isSettled and tile.Seen == tile.Goal
			end
			show(tile)
		end
	end

	function self.Wait(_, position: Vector3)
		for _, tile in tiles do
			if tile.Update ~= update and tile.Seen == 0 then
				local part = tile.Part
				if (part.Position - position).Magnitude > WAIT_STUDS then
					leave(tile)
					part.CFrame = part.CFrame.Rotation + position
				end
			end
		end
	end

	return self
end

return Layer
