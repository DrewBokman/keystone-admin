--!strict
--[[
	A plain ground with a grid, for a replay from another place: its map isn't here, and the ghost inside of walls that it
	never saw would say something wrong.

		local moved, floor = Ground.Move(replay)          -- far away from the map, on a floor at that height
		local show = Ground.Build(scope, { Floor = floor, Parent = folder })
		show(position, soles)                             -- each frame: where the ghost is

	The squares are 10 studs wide, with a stronger line every 50. Nobody knows how high the real ground was, so the floor is
	where they walked lowest, and a line leads down from whoever is above it.
]]

local Client = script.Parent.Parent.Parent
local Format = require(Client.Parent.Shared.ReplayFormat)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Theme = require(Client.Theme)

export type Options = {
	Floor: number,
	Parent: Instance,
}

--- Where it is: far to the side of any map, but near enough for places to be exact.
local STAGE = Vector3.new(30000, 500, 30000)
--- Studs of the floor, of a square and of a large one, and from the middle to the last line of each.
local FLOOR = 2000
local SQUARE, LARGE = 10, 50
local REACH, LARGE_REACH = 150, 400
--- Studs above the floor of the lines, and from which on a line leads down.
local LIFT, POLE_FROM = 0.06, 1.5
--- The part of the samples that may be lower than the floor. Somebody who fell out of the map would take it along.
local LOWER = 0.05

local Ground = {}

--- How high the soles were where somebody walked lowest.
local function getFloor(person: Format.Person): number
	local walked: { number }, all: { number } = {}, {}
	for index = 0, person.Count - 1 do
		local sample = Format.Read(person.Samples, index)
		if bit32.btest(sample.Flags, Format.ALIVE) then
			local soles = sample.Y - person.Body.Hip
			table.insert(all, soles)
			if Format.States[sample.State] == "Ground" then
				table.insert(walked, soles)
			end
		end
	end
	local list = if #walked > 0 then walked else all
	table.sort(list)
	return list[math.floor(#list * LOWER) + 1] or 0
end

--- The same person somewhere else.
local function movePerson(person: Format.Person, by: Vector3): Format.Person
	local moved = table.clone(person)
	local samples = buffer.create(buffer.len(person.Samples))
	buffer.copy(samples, 0, person.Samples)
	for index = 0, person.Count - 1 do
		Format.Move(samples, index, by)
	end
	moved.Samples = samples
	return moved
end

--- Moves a whole replay to where the floor is. The second result is how high the floor is.
function Ground.Move(replay: Format.Replay): (Format.Replay, number)
	local first = Format.Read(replay.Main.Samples, 0)
	local by = STAGE - Vector3.new(first.X, getFloor(replay.Main), first.Z)
	local moved = table.clone(replay)
	moved.Main = movePerson(replay.Main, by)
	moved.Others = {}
	for _, person in replay.Others do
		table.insert(moved.Others, movePerson(person, by))
	end
	moved.Marks = {}
	for _, mark in replay.Marks do
		local copy = table.clone(mark)
		copy.Position = if mark.Position then mark.Position + by else nil
		table.insert(moved.Marks, copy)
	end
	return moved, STAGE.Y
end

--- Draws the floor. The returned function moves it along with the ghost, so that it never ends.
function Ground.Build(scope: Scope.Scope, options: Options): (position: Vector3, soles: number) -> ()
	local floor: Part = New(scope, "Part", {
		Name = "Floor",
		Size = Vector3.new(FLOOR, 1, FLOOR),
		Position = Vector3.new(STAGE.X, options.Floor - 0.5, STAGE.Z),
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.SmoothPlastic,
		Color = Theme.color("Raised"),
		Parent = options.Parent,
	})
	local function lines(
		name: string,
		color: string,
		thickness: number,
		transparency: number
	): WireframeHandleAdornment
		return New(scope, "WireframeHandleAdornment", {
			Name = name,
			Adornee = floor,
			AdornCullingMode = Enum.AdornCullingMode.Never,
			Color3 = Theme.color(color),
			Thickness = thickness,
			Transparency = transparency,
			Parent = options.Parent,
		})
	end
	local function grid(into: WireframeHandleAdornment, isLarge: boolean)
		local ends: { Vector3 } = {}
		local reach = if isLarge then LARGE_REACH else REACH
		for at = -reach, reach, SQUARE do
			if (at % LARGE == 0) == isLarge then
				table.insert(ends, Vector3.new(at, 0.5 + LIFT, -reach))
				table.insert(ends, Vector3.new(at, 0.5 + LIFT, reach))
				table.insert(ends, Vector3.new(-reach, 0.5 + LIFT, at))
				table.insert(ends, Vector3.new(reach, 0.5 + LIFT, at))
			end
		end
		into:AddLines(ends)
	end
	grid(lines("KeystoneReplayGrid", "Secondary", 1, 0.84), false)
	grid(lines("KeystoneReplayGridLarge", "Secondary", 1.5, 0.68), true)

	local pole = lines("KeystoneReplayHeight", "Text", 2, 0.3)
	local hasPole = false
	return function(position, soles)
		local x = math.round((position.X - STAGE.X) / LARGE) * LARGE + STAGE.X
		local z = math.round((position.Z - STAGE.Z) / LARGE) * LARGE + STAGE.Z
		local middle = Vector3.new(x, options.Floor - 0.5, z)
		if floor.Position ~= middle then
			floor.Position = middle
		end
		local isAbove = soles - options.Floor >= POLE_FROM
		if isAbove or hasPole then
			pole:Clear()
			hasPole = isAbove
			if isAbove then
				local down = Vector3.new(position.X, options.Floor + LIFT, position.Z) - middle
				pole:AddLine(down, Vector3.new(position.X, soles, position.Z) - middle)
			end
		end
	end
end

return Ground
