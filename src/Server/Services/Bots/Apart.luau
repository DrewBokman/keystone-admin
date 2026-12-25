--!strict
--!native
--[[
	Who is near whom, for thousands that move all the time: a grid of cells that each know who is in them. It only knows
	numbers. Everybody is kept up to date with Set, and nothing here ever compares all with all.
]]

local CELL = 4
--- Studs up or down from which on others don't matter.
local UP = 5
--- Others that push somebody at most. More only happens where a crowd is squeezed together, and then it makes no difference.
local MOST_PUSHES = 24
--- How far somebody is pushed at most.
local STRONGEST = 3
--- Studs that somebody looks ahead for others who walk the same way, and the share of what they keep in front that is enough beside
--- them.
local AHEAD, BESIDE = 3, 0.88
--- How much two have to go in opposite directions to pass each other without waiting, as the cosine of the angle between them.
local HEAD_ON = -0.8
--- Studs per second that somebody may go faster than whoever is in front, for each stud more than they keep.
local CATCHES_UP = 5

export type Grid = {
	--- By id.
	X: { [number]: number },
	Y: { [number]: number },
	Z: { [number]: number },
	--- Which way those who walk go, and how fast. The others have no speed in here.
	WayX: { [number]: number },
	WayZ: { [number]: number },
	Speed: { [number]: number },
	--- In which step they last walked.
	Step: { [number]: number },
	Cell: { [number]: number },
	--- Its place in the list of its cell.
	Slot: { [number]: number },
	--- The ids in each cell that has any.
	Cells: { [number]: { number } },
	--- Empty lists to use again.
	Spare: { { number } },
	Count: number,
}

local Apart = {}

function Apart.new(): Grid
	return {
		X = {},
		Y = {},
		Z = {},
		WayX = {},
		WayZ = {},
		Speed = {},
		Step = {},
		Cell = {},
		Slot = {},
		Cells = {},
		Spare = {},
		Count = 0,
	}
end

local function keyOf(cellX: number, cellZ: number): number
	return (cellX + 1048576) * 2097152 + cellZ + 1048576
end

local function leave(grid: Grid, id: number, cell: number)
	local list = grid.Cells[cell]
	local count = #list
	local slot, last = grid.Slot[id], list[count]
	list[slot] = last
	grid.Slot[last] = slot
	list[count] = nil
	if count == 1 then
		grid.Cells[cell] = nil
		if #grid.Spare < 256 then
			table.insert(grid.Spare, list)
		end
	end
end

--- Says where somebody is. The first time adds them.
function Apart.Set(grid: Grid, id: number, x: number, z: number, y: number)
	grid.X[id], grid.Y[id], grid.Z[id] = x, y, z
	local cell = keyOf(x // CELL, z // CELL)
	local before = grid.Cell[id]
	if before == cell then
		return
	elseif before then
		leave(grid, id, before)
	else
		grid.Count += 1
	end
	local list = grid.Cells[cell]
	if not list then
		list = table.remove(grid.Spare) or {}
		grid.Cells[cell] = list
	end
	local slot = #list + 1
	list[slot] = id
	grid.Cell[id], grid.Slot[id] = cell, slot
end

--- Says that somebody walks some way at a speed in a step, for those behind them, or without one that they don't.
function Apart.SetWay(grid: Grid, id: number, wayX: number, wayZ: number, speed: number?, step: number?)
	grid.WayX[id], grid.WayZ[id], grid.Speed[id], grid.Step[id] = wayX, wayZ, speed :: any, step :: any
end

--- Forgets somebody.
function Apart.Remove(grid: Grid, id: number)
	local cell = grid.Cell[id]
	if cell then
		leave(grid, id, cell)
		grid.X[id], grid.Y[id], grid.Z[id], grid.Cell[id], grid.Slot[id] =
			nil :: any, nil :: any, nil :: any, nil :: any, nil :: any
		Apart.SetWay(grid, id, nil :: any, nil :: any)
		grid.Count -= 1
	end
end

--[[
	What somebody who walks along x and z has to know about the others around them, as all of them were before a step of so many
	seconds:

		pushX, pushZ  which way those nearer than reach push them: the nearer, the more, up to 1 for each and 3 for all of them.
		              Two at the very same place are pushed in opposite directions
		most          how fast they can go without coming nearer than keeps to anybody who walks in front of them. Those next to
		              them hold up nobody. Of two who are in front of each other only the one with the higher id waits
]]
function Apart.Feel(
	grid: Grid,
	id: number,
	reach: number,
	keeps: number,
	wayX: number,
	wayZ: number,
	step: number,
	delta: number
): (number, number, number)
	local x, y, z = grid.X[id], grid.Y[id], grid.Z[id]
	if not x then
		return 0, 0, math.huge
	end
	local pushX, pushZ, count = 0, 0, 0
	local most, beside = math.huge, keeps * BESIDE
	local allX, allY, allZ, cells = grid.X, grid.Y, grid.Z, grid.Cells
	local speeds, waysX, waysZ, steps = grid.Speed, grid.WayX, grid.WayZ, grid.Step
	-- As far as it looks ahead, but only there.
	local fromX, toX = x - reach + math.min(wayX, 0) * AHEAD, x + reach + math.max(wayX, 0) * AHEAD
	local fromZ, toZ = z - reach + math.min(wayZ, 0) * AHEAD, z + reach + math.max(wayZ, 0) * AHEAD
	for cellX = fromX // CELL, toX // CELL do
		for cellZ = fromZ // CELL, toZ // CELL do
			local list = cells[keyOf(cellX, cellZ)]
			if not list or count >= MOST_PUSHES then
				continue
			end
			-- Not always the same ones, if there are more than count.
			local length = #list
			local start = if length > MOST_PUSHES then id % length else 0
			for index = 1, math.min(length, MOST_PUSHES + 1) do
				local other = list[(start + index - 1) % length + 1]
				if other == id or math.abs(allY[other] - y) > UP then
					continue
				end
				local offX, offZ = allX[other] - x, allZ[other] - z
				local speed, otherX, otherZ = speeds[other], waysX[other], waysZ[other]
				if speed and steps[other] == step then
					-- They have made this step already.
					offX -= otherX * speed * delta
					offZ -= otherZ * speed * delta
				end
				local square = offX * offX + offZ * offZ
				if square < reach * reach then
					local away = math.sqrt(square)
					if away < 0.01 then
						-- By both ids, so that it is another way for each pair and the opposite one for the other.
						local angle = (id + other) * 2.4 + (if id > other then math.pi else 0)
						pushX += math.sin(angle)
						pushZ += math.cos(angle)
					else
						local share = (reach - away) / reach / away
						pushX -= offX * share
						pushZ -= offZ * share
					end
					count += 1
				end
				if not speed or square < 1e-4 then
					continue
				end
				local ahead, aside = offX * wayX + offZ * wayZ, math.abs(offX * wayZ - offZ * wayX)
				local same = otherX * wayX + otherZ * wayZ
				if ahead <= 0 or ahead > AHEAD + reach or aside > beside or same < HEAD_ON then
					continue
				elseif offX * otherX + offZ * otherZ < 0 and other > id then
					-- Each is in front of the other, and that one waits.
					continue
				end
				-- As far behind them as leaves enough between the two, on a way that passes a little beside them.
				local limit = same * speed + (ahead - math.sqrt(keeps * keeps - aside * aside)) * CATCHES_UP
				if limit < most then
					most = limit
				end
			end
		end
	end
	most = math.max(most, 0)
	local square = pushX * pushX + pushZ * pushZ
	if square > STRONGEST * STRONGEST then
		local share = STRONGEST / math.sqrt(square)
		return pushX * share, pushZ * share, most
	end
	return pushX, pushZ, most
end

--- Puts everybody around a place into a list and returns how many. What else is in the list stays there.
function Apart.Near(grid: Grid, x: number, z: number, reach: number, into: { number }): number
	local count = 0
	local allX, allZ = grid.X, grid.Z
	local fromX, toX = (x - reach) // CELL, (x + reach) // CELL
	local fromZ, toZ = (z - reach) // CELL, (z + reach) // CELL
	if (toX - fromX + 1) * (toZ - fromZ + 1) > grid.Count then
		-- There are fewer of them than cells.
		for id, otherX in allX do
			if (otherX - x) ^ 2 + (allZ[id] - z) ^ 2 <= reach * reach then
				count += 1
				into[count] = id
			end
		end
		return count
	end
	for cellX = fromX, toX do
		for cellZ = fromZ, toZ do
			local list = grid.Cells[keyOf(cellX, cellZ)]
			if list then
				for _, id in list do
					if (allX[id] - x) ^ 2 + (allZ[id] - z) ^ 2 <= reach * reach then
						count += 1
						into[count] = id
					end
				end
			end
		end
	end
	return count
end

return Apart
