--!nonstrict
--[[
	Where the Remote Spy window's controls and columns go, worked out from widths only. Narrow
	windows (docked, resized, or on a small screen) keep every control usable and the arguments
	in view: the filter field moves to a row of its own, the direction labels get shorter, and
	the call list drops its player and time columns.
]]

local Layout = {}

local GAP = 6
local ROW = 28 -- Height of a toolbar row
local ROW_GAP = 4
local RECORD, MINE, OWN, CLEAR = 58, 48, 68, 50
local DIRECTION, MIN_DIRECTION = 230, 84
local LABELS_WIDTH = 210 -- Narrowest the direction control can be with its full labels
local MIN_FIELD = 120
local MIN_SHARED_FIELD = 90 -- The same beside both Own and Clear, in the narrowest windows

export type Place = { X: number, Y: number, Width: number }

--[[
	The toolbar for a bar of the given width. Returns a Place for Record, Direction, Mine, Own (for
	Keystone's calls), Filter and Clear (Direction, Mine and Own are nil when portable, as they'd
	show nothing), ShortLabels when the direction control is too narrow for its full labels, and
	Height, the toolbar's height. Y is the top of the control's row.
]]
function Layout.toolbar(width: number, portable: boolean)
	local second = ROW + ROW_GAP
	local result: { [string]: any } = { Record = { X = 0, Y = 0, Width = RECORD }, ShortLabels = false }
	local x = RECORD + GAP
	if portable then
		local field = width - x - GAP - CLEAR
		result.Clear = { X = width - CLEAR, Y = 0, Width = CLEAR }
		if field >= MIN_FIELD then
			result.Filter = { X = x, Y = 0, Width = field }
			result.Height = ROW
		else
			result.Filter = { X = 0, Y = second, Width = width }
			result.Height = second + ROW
		end
		return result
	end

	-- Everything on one row when the filter field still has a usable width
	if width >= x + DIRECTION + GAP + MINE + GAP + OWN + GAP + MIN_FIELD + GAP + CLEAR then
		result.Direction = { X = x, Y = 0, Width = DIRECTION }
		x += DIRECTION + GAP
		result.Mine = { X = x, Y = 0, Width = MINE }
		x += MINE + GAP
		result.Own = { X = x, Y = 0, Width = OWN }
		x += OWN + GAP
		result.Filter = { X = x, Y = 0, Width = width - x - GAP - CLEAR }
		result.Clear = { X = width - CLEAR, Y = 0, Width = CLEAR }
		result.Height = ROW
		return result
	end

	-- Otherwise the filter field gets the second row, and Clear and then Own join it if the first
	-- is full. If that leaves too little for the field, it gets a third row.
	local least = x + MIN_DIRECTION + GAP + MINE
	local ownOnTop = width >= least + GAP + OWN
	local clearOnTop = width >= least + GAP + OWN + GAP + CLEAR
	local room = width
		- x
		- GAP
		- MINE
		- (if ownOnTop then GAP + OWN else 0)
		- (if clearOnTop then GAP + CLEAR else 0)
	local direction = math.clamp(room, MIN_DIRECTION, DIRECTION)
	result.Direction = { X = x, Y = 0, Width = direction }
	result.Mine = { X = x + direction + GAP, Y = 0, Width = MINE }
	result.ShortLabels = direction < LABELS_WIDTH
	result.Height = second + ROW
	if ownOnTop then
		result.Own = { X = x + direction + GAP + MINE + GAP, Y = 0, Width = OWN }
	else
		local field = width - OWN - GAP - GAP - CLEAR
		result.Own = { X = 0, Y = second, Width = OWN }
		result.Clear = { X = width - CLEAR, Y = second, Width = CLEAR }
		if field >= MIN_SHARED_FIELD then
			result.Filter = { X = OWN + GAP, Y = second, Width = field }
		else
			result.Filter = { X = 0, Y = 2 * second, Width = width }
			result.Height = 2 * second + ROW
		end
		return result
	end
	if clearOnTop then
		result.Clear = { X = width - CLEAR, Y = 0, Width = CLEAR }
		result.Filter = { X = 0, Y = second, Width = width }
	else
		result.Filter = { X = 0, Y = second, Width = math.max(0, width - GAP - CLEAR) }
		result.Clear = { X = width - CLEAR, Y = second, Width = CLEAR }
	end
	return result
end

-- Columns of the call list. Arguments has no Width: it takes the rest of the row.
local WIDE = table.freeze({
	Time = table.freeze({ X = 8, Width = 96 }),
	Arrow = table.freeze({ X = 108, Width = 16 }),
	Name = table.freeze({ X = 128, Width = 150 }),
	Player = table.freeze({ X = 284, Width = 110 }),
	Arguments = table.freeze({ X = 400 }),
})
local MEDIUM = table.freeze({
	Time = WIDE.Time,
	Arrow = WIDE.Arrow,
	Name = table.freeze({ X = 128, Width = 130 }),
	Arguments = table.freeze({ X = 264 }),
})
local NARROW = table.freeze({
	Arrow = table.freeze({ X = 8, Width = 16 }),
	Name = table.freeze({ X = 28, Width = 110 }),
	Arguments = table.freeze({ X = 144 }),
})

--- The call list's columns for a list of the given width: { X, Width? } for Time, Arrow, Name,
--- Player and Arguments, nil for the columns that are hidden. The same widths give the same table.
function Layout.columns(width: number)
	if width >= 560 then
		return WIDE
	elseif width >= 420 then
		return MEDIUM
	end
	return NARROW
end

return Layout
