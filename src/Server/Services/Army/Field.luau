--!strict
--[[
	A battlefield: a free and nearly level piece of the map next to somebody, and what is known of its ground.

		local field = Field.Find(feet, look, wide, deep, least, isOver)
		local height = Field.HeightAt(field, x, z)

	It is looked at once, before the armies are there: a grid of cells with the height of the ground in each, or nothing where nobody can
	walk, such as in water, inside of a house or at a wall. After that a thousand soldiers can run around on it without a single ray.
	Nothing of the map is changed.

	Along is the way from the first army to the second one, and Across the way along their ranks. Whoever it is for stands beside the middle
	of it, so that they see one army on the left and one on the right.
]]

local RunService = game:GetService("RunService")

local Server = script.Parent.Parent.Parent
local Bots = require(Server.Services.Bots)
local Places = require(Server.Services.Bots.Places)
local Rays = require(Server.Services.Bots.Rays)

export type Field = {
	Middle: Vector3,
	Along: Vector3,
	Across: Vector3,
	--- Studs of it along both ways, and cells.
	Deep: number,
	Wide: number,
	Rows: number,
	Columns: number,
	--- The height of the ground by cell, or nil where nobody can walk.
	Heights: { [number]: number },
	--- The share of the cells where somebody can.
	Free: number,
}

type Site = { Middle: Vector3, Along: Vector3, Across: Vector3, Share: number }

local Field = {}

--- Studs of a cell, and between two places that are looked at to compare one site with another.
local CELL, SAMPLE = 4, 18
--- Studs above and below the feet of somebody in which the ground is. What is higher is a roof, or another floor that they can't see.
local UP, DOWN = 7, 12
--- How much higher or lower a cell may be than the one before it, and studs of air that somebody needs over them, from knee to head.
local STEP, KNEE, HEAD = 2.4, 1.2, 5
--- Headings that are tried, and studs that the middle is farther away in later tries.
local HEADINGS, FARTHER = 8, { 0, 45, 100 }
--- The share of a site that is good enough to stop looking.
local GOOD = 0.97
--- Rays that are needed for one more place, so that a frame has some for others.
local ENOUGH = 40
local FLAT = Vector3.new(1, 0, 1)

--- Waits until there are rays for some more. Returns false when nobody wants to know any more.
local function waitForRays(isOver: () -> boolean): boolean
	while not Bots.LendRays() or not Rays.HasAny(ENOUGH) do
		RunService.Heartbeat:Wait()
		if isOver() then
			return false
		end
	end
	return true
end

--- The ground under a place where somebody could stand.
local function groundAt(place: Vector3): Vector3?
	local hit = Places.Below(place + Vector3.new(0, UP, 0), UP + DOWN)
	return if hit and hit.Normal.Y > 0.7 and not Places.IsBad(hit) then hit.Position else nil
end

--- The share of a few places on a site that have ground. Nil when nobody wants to know any more.
local function judge(site: Site, wide: number, deep: number, isOver: () -> boolean): number?
	local count, good = 0, 0
	for along = -deep / 2 + 4, deep / 2 - 4, SAMPLE do
		if not waitForRays(isOver) then
			return nil
		end
		for across = -wide / 2 + 4, wide / 2 - 4, SAMPLE do
			count += 1
			local place = site.Middle + site.Along * along + site.Across * across
			local ground = groundAt(place)
			if ground and not Rays.Cast(ground + Vector3.new(0, KNEE, 0), Vector3.new(0, HEAD, 0)) then
				good += 1
			end
		end
	end
	return if count > 0 then good / count else 0
end

local function indexOf(field: Field, row: number, column: number): number
	return row * field.Columns + column
end

local function placeOf(field: Field, row: number, column: number): Vector3
	return field.Middle
		+ field.Along * ((row + 0.5) * CELL - field.Deep / 2)
		+ field.Across * ((column + 0.5) * CELL - field.Wide / 2)
end

--- Looks at every cell of a site.
local function read(site: Site, wide: number, deep: number, isOver: () -> boolean): Field?
	local field: Field = {
		Middle = site.Middle,
		Along = site.Along,
		Across = site.Across,
		Deep = deep,
		Wide = wide,
		Rows = math.ceil(deep / CELL),
		Columns = math.ceil(wide / CELL),
		Heights = {},
		Free = 0,
	}
	local grounds: { [number]: Vector3 } = {}
	for row = 0, field.Rows - 1 do
		for column = 0, field.Columns - 1 do
			if column % 10 == 0 and not waitForRays(isOver) then
				return nil
			end
			local ground = groundAt(placeOf(field, row, column))
			if ground and not Rays.Cast(ground + Vector3.new(0, KNEE, 0), Vector3.new(0, HEAD, 0)) then
				grounds[indexOf(field, row, column)] = ground
			end
		end
	end
	-- A wall between two cells, or a step that is too high, ends the one behind it.
	local free = 0
	for row = 0, field.Rows - 1 do
		for column = 0, field.Columns - 1 do
			if column % 10 == 0 and not waitForRays(isOver) then
				return nil
			end
			local index = indexOf(field, row, column)
			local ground = grounds[index]
			if not ground then
				continue
			end
			local isOpen = true
			local before = {
				if row > 0 then grounds[index - field.Columns] else nil,
				if column > 0 then grounds[index - 1] else nil,
			}
			for _, other in before :: { [number]: Vector3 } do
				local knee = Vector3.new(0, KNEE * 1.5, 0)
				isOpen = isOpen
					and math.abs(other.Y - ground.Y) <= STEP
					and Rays.Cast(other + knee, ground - other) == nil
			end
			if isOpen then
				field.Heights[index] = ground.Y
				free += 1
			end
		end
	end
	field.Free = free / (field.Rows * field.Columns)
	return field
end

--- Finds one next to somebody, as wide and deep as that, on the side that they look at if possible. Feet is the ground below them.
--- Least is the share of it that has to be open. IsOver tells whether nobody needs it any more. Yields. Nil when there is no place
--- for it.
function Field.Find(
	feet: Vector3,
	look: Vector3,
	wide: number,
	deep: number,
	least: number,
	isOver: () -> boolean
): Field?
	local ahead = look * FLAT
	ahead = if ahead.Magnitude > 0.05 then ahead.Unit else Vector3.zAxis
	local best: Site? = nil
	for _, farther in FARTHER do
		for turn = 0, HEADINGS - 1 do
			-- First straight ahead, then more and more to both sides.
			local side = if turn % 2 == 0 then 1 else -1
			local angle = (turn + 1) // 2 * side * 2 * math.pi / HEADINGS
			local across = CFrame.Angles(0, angle, 0) * ahead
			local site: Site = {
				Middle = feet + across * (wide / 2 + 14 + farther),
				Along = across:Cross(Vector3.yAxis),
				Across = across,
				Share = 0,
			}
			local share = judge(site, wide, deep, isOver)
			if not share then
				return nil
			end
			site.Share = share
			if not best or share > best.Share + 0.03 then
				best = site
			end
			if share >= GOOD then
				break
			end
		end
		if best and best.Share >= GOOD then
			break
		end
	end
	if not best or best.Share < least then
		return nil
	end
	local field = read(best, wide, deep, isOver)
	return if field and field.Free >= least then field else nil
end

--- The height of the ground at a place, between the cells around it. Nil where nobody can walk, and outside.
function Field.HeightAt(field: Field, x: number, z: number): number?
	local offX, offZ = x - field.Middle.X, z - field.Middle.Z
	local along = (offX * field.Along.X + offZ * field.Along.Z + field.Deep / 2) / CELL
	local across = (offX * field.Across.X + offZ * field.Across.Z + field.Wide / 2) / CELL
	local row, column = along // 1, across // 1
	if row < 0 or column < 0 or row >= field.Rows or column >= field.Columns then
		return nil
	end
	local index = row * field.Columns + column
	local heights = field.Heights
	local here = heights[index]
	if not here then
		return nil
	end
	-- As if there were a slope from the middle of this cell to the middles of the next ones, where one can go there.
	local shareRow, shareColumn = along - row - 0.5, across - column - 0.5
	local nextRow = if shareRow < 0 then row - 1 else row + 1
	local nextColumn = if shareColumn < 0 then column - 1 else column + 1
	local other = if nextRow >= 0 and nextRow < field.Rows
		then heights[nextRow * field.Columns + column]
		else nil
	local height = here
	if other then
		height += (other - here) * math.abs(shareRow)
	end
	other = if nextColumn >= 0 and nextColumn < field.Columns
		then heights[row * field.Columns + nextColumn]
		else nil
	if other then
		height += (other - here) * math.abs(shareColumn)
	end
	return height
end

--- A place on the field by studs along and across from its middle, at the height of its middle.
function Field.PlaceAt(field: Field, along: number, across: number): Vector3
	return field.Middle + field.Along * along + field.Across * across
end

return Field
