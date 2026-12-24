--!strict
--[[
	How much work each cape is worth. Knows nothing about instances.

	Level 3, full: three columns, clear of the legs, 60 times a second. Level 2, reduced: one column, 30 times.
	Level 1, low: one column, 15 times. Level 0: hangs still and costs nothing. The height on the screen says
	which a cape deserves, and the device how many can have it. The player's own cape comes first.
]]

export type Cape = {
	Level: number,
	--- Share of the screen's height that the cape takes up. 0 when it isn't on the screen.
	Height: number,
	IsOwn: boolean,
}

export type Device = {
	--- The most capes at levels 1, 2 and 3. No more than MOST move in all.
	Most: { number },
	--- Seconds that all capes together may take in a frame.
	Budget: number,
}

export type Load = {
	--- How much of the numbers in Most is in use, from 0 to 1.
	Share: number,
	FramesOver: number,
	SecondsUnder: number,
}

local Levels = {}

--- Updates per second at levels 1, 2 and 3.
Levels.Rates = { 15, 30, 60 }

--- Least height for levels 1, 2 and 3, and how much more or less it takes to change from the current one.
local HEIGHTS = { 0.015, 0.035, 0.07 }
local MARGIN = 0.2

Levels.Weak = { Most = { 12, 4, 0 }, Budget = 0.4e-3 } :: Device
Levels.Touch = { Most = { 16, 8, 4 }, Budget = 0.8e-3 } :: Device
Levels.Strong = { Most = { 40, 20, 12 }, Budget = 1e-3 } :: Device

--- The most capes that move at once, whatever the device can take.
local MOST = 40

--- Frames over the budget before fewer capes move, seconds well below it before more do, and how many.
local FRAMES_OVER, SECONDS_UNDER = 30, 5
local FEWER, MORE = 0.75, 1.25
local LEAST_SHARE = 0.1

--- The level that a height deserves.
function Levels.Wanted(height: number, level: number): number
	for candidate = #HEIGHTS, 1, -1 do
		local least = HEIGHTS[candidate] * if candidate <= level then 1 - MARGIN else 1 + MARGIN
		if height >= least then
			return candidate
		end
	end
	return 0
end

local function comesFirst(a: Cape, b: Cape): boolean
	if a.IsOwn ~= b.IsOwn then
		return a.IsOwn
	end
	return a.Height > b.Height
end

--- Sorts the capes by importance and hands out the levels. Share is that of the load, see Measure.
function Levels.Assign(capes: { Cape }, device: Device, share: number)
	table.sort(capes, comesFirst)
	local low, reduced, full =
		math.floor(device.Most[1] * share),
		math.floor(device.Most[2] * share),
		math.floor(device.Most[3] * share)
	local left = MOST
	for _, cape in capes do
		local level = if left > 0 then Levels.Wanted(cape.Height, cape.Level) else 0
		if level == 3 then
			if full > 0 then
				full -= 1
			else
				level = 2
			end
		end
		if level == 2 then
			if reduced > 0 then
				reduced -= 1
			elseif not cape.IsOwn then
				level = 1
			end
		end
		if level == 1 then
			if low > 0 then
				low -= 1
			else
				level = 0
			end
		end
		if level > 0 then
			left -= 1
		end
		cape.Level = level
	end
end

function Levels.NewLoad(): Load
	return { Share = 1, FramesOver = 0, SecondsUnder = 0 }
end

--- Notes how long the capes took in a frame and changes how many may move when that stays too much.
function Levels.Measure(load: Load, device: Device, spent: number, delta: number)
	load.FramesOver = if spent > device.Budget then load.FramesOver + 1 else math.max(load.FramesOver - 1, 0)
	load.SecondsUnder = if spent < device.Budget / 2 then load.SecondsUnder + delta else 0
	if load.FramesOver >= FRAMES_OVER then
		load.Share = math.max(load.Share * FEWER, LEAST_SHARE)
		load.FramesOver = 0
	elseif load.SecondsUnder >= SECONDS_UNDER and load.Share < 1 then
		load.Share = math.min(load.Share * MORE, 1)
		load.SecondsUnder = 0
	end
end

return Levels
