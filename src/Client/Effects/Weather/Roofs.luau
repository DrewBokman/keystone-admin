--!strict
--[[
	Where it stays dry: what is above and below the camera, looked up by column and remembered.

	A column is the way that something takes on its way down, so it leans with the wind. Columns stand STEP studs
	apart and are named by two whole numbers. One ray from high above finds the first thing in a column.
	Below the camera, that is what drops land on. Above it, a second ray from the height of the camera tells whether
	there is a roof with room below, or only a hill or the inside of a wall.

	Rays cost the most of all that the weather does, so there is a limit to how many are cast in one frame. Whoever
	asks for a column that isn't known yet gets nothing then, and IsShort says to ask again in the next.

	Positions and heights are those of a space that leans with the wind. What is as high as the camera there isn't
	so in the world: that can be thirty studs higher or lower in a column far to one side.
]]

local Workspace = game:GetService("Workspace")

--- Studs between columns.
local STEP = 7
--- Studs above the camera in which a roof keeps it dry, and how far below it columns are looked at. Tiles reach
--- 100 below, and a column stays in use until the camera is RISE lower.
local ABOVE = 200
local BELOW = 180
--- Rays in one frame for columns that aren't known, and for looking again at those that are.
local NEW = 48
local AGAIN = 32
--- What is known of a column is worth nothing when the camera is this many studs higher or lower than back then.
--- It is looked at again from half of that on, as rays allow, so not all of them run out in the same frame.
local RISE = 80
--- Columns that nobody asked for in as many seconds are forgotten, once there are more than MANY. Short, since a
--- camera that flies fast would leave thousands behind, which all have to be gone through.
local FORGET_SECONDS = 0.3
local MANY = 300
--- Studs by which the height of something has to change.
local SMALLEST = 0.05

export type Column = {
	X: number,
	Z: number,
	--- Height of the first thing on the way down, or minus infinity.
	Top: number,
	--- Which way its surface faces, in the space of the world.
	Normal: Vector3,
	--- Whether it is a roof with room below. Only known while it is above the camera.
	IsRoof: boolean?,
	--- What is as high as the camera now, in this column.
	Here: number,
	--- What was back when it was looked at, and when that was.
	Level: number,
	Time: number,
	--- When somebody last asked, and after how many seconds they want it looked at again.
	Asked: number,
	Seconds: number,
}

export type Roofs = {
	--- Whether something wasn't answered since Begin, because there were too many rays.
	IsShort: boolean,
	--- Starts a frame, with the height of the camera in the world.
	Begin: (self: Roofs, height: number) -> (),
	--- Looks again at the columns that were asked for in the last frame that asked for any, as far as it is time for
	--- that. Returns whether any of them is different now.
	Renew: (self: Roofs) -> boolean,
	--- A column, which should be looked at again after so many seconds.
	Look: (self: Roofs, x: number, z: number, seconds: number) -> Column?,
	--- Whether there is a roof above a position.
	IsBelowRoof: (self: Roofs, position: Vector3) -> boolean,
	--- What is no roof, such as the character.
	Ignore: (self: Roofs, ignored: { Instance }) -> (),
}

local Roofs = { STEP = STEP }

--- Lean turns the space of the world into the one that leans with the wind.
function Roofs.new(lean: CFrame): Roofs
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	params.FilterType = Enum.RaycastFilterType.Exclude

	local down = -lean.UpVector * (ABOVE + BELOW)
	local up = lean.UpVector * ABOVE
	local columns: { [number]: Column } = {}
	local count = 0
	--- The height of the camera in the column in the middle, and how much more it is in the next one.
	local level, now = 0, 0
	local slope = -lean.RightVector.Y / lean.UpVector.Y * STEP
	local new = 0
	--- When the last frame began that asked for something.
	local asked = 0
	local self = { IsShort = false } :: Roofs

	--- What stands in a column and where it is.
	local function getPlace(x: number, height: number, z: number): Vector3
		return lean * Vector3.new(x * STEP, height, z * STEP)
	end

	local function measure(column: Column)
		column.Here = level + slope * column.X
		local start = column.Here + ABOVE
		local hit = Workspace:Raycast(getPlace(column.X, start, column.Z), down, params)
		column.Top = if hit then start - hit.Distance else -math.huge
		column.Normal = if hit then hit.Normal else Vector3.yAxis
		column.Level, column.Time = column.Here, now
	end

	local function findRoof(column: Column)
		column.IsRoof = if column.Top > column.Here
			then self:IsBelowRoof(getPlace(column.X, column.Here, column.Z))
			else nil
	end

	function self.Begin(_, height: number)
		level, now = height / lean.UpVector.Y, os.clock()
		new = NEW
		self.IsShort = false
	end

	function self.Renew(_): boolean
		local isDifferent = false
		local again = AGAIN
		for key, column in columns do
			if column.Asked == asked then
				if again > 0 and now - column.Time > column.Seconds then
					again -= 1
					local top, isRoof = column.Top, column.IsRoof
					measure(column)
					findRoof(column)
					isDifferent = isDifferent
						or column.IsRoof ~= isRoof
						or (column.Top ~= top and math.abs(column.Top - top) > SMALLEST)
				end
			elseif count > MANY and now - column.Asked > FORGET_SECONDS then
				columns[key] = nil
				count -= 1
			end
		end
		return isDifferent
	end

	function self.Look(_, x: number, z: number, seconds: number): Column?
		local key = x * 2 ^ 26 + z
		local column = columns[key]
		local off = if column then math.abs(level + slope * x - column.Level) else math.huge
		if not column or off > RISE or (off > RISE / 2 and new > 0) then
			if new <= 0 then
				self.IsShort = true
				return nil
			end
			new -= 1
			if not column then
				column = {
					X = x,
					Z = z,
					Top = 0,
					Normal = Vector3.yAxis,
					IsRoof = nil :: boolean?,
					Here = 0,
					Level = 0,
					Time = 0,
					Asked = 0,
					Seconds = seconds,
				}
				columns[key] = column
				count += 1
			end
			measure(column)
			column.IsRoof = nil
		end
		if column.Asked ~= now then
			column.Asked, column.Seconds = now, seconds
			asked = now
		elseif seconds < column.Seconds then
			column.Seconds = seconds
		end
		column.Here = level + slope * x
		if column.IsRoof == nil and column.Top > column.Here then
			-- This can't wait: without an answer it isn't known at all.
			new -= 1
			findRoof(column)
		end
		return column
	end

	function self.IsBelowRoof(_, position: Vector3): boolean
		return Workspace:Raycast(position, up, params) ~= nil
	end

	function self.Ignore(_, ignored: { Instance })
		params.FilterDescendantsInstances = ignored
	end

	return self
end

return Roofs
