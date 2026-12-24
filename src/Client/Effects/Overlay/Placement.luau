--!strict
--!native
--[[
	Finds room for labels, so that those of people who stand together don't cover each other.

	Each label sits on a point. The first ones get their place and later ones move up, or down
	where the screen ends above. One that would end up too far from its point is hidden, and counted
	at the label in its way.

	Labels at the edge of the screen belong to nobody in view. They may go as far as they have to,
	and also keep off obstacles.
]]

export type Item = {
	--- Where the middle of the bottom edge should be.
	X: number,
	Y: number,
	Width: number,
	Height: number,
	AtEdge: boolean?,
}

export type Place = {
	X: number,
	Y: number,
	Hidden: boolean,
	--- How many hidden labels this one stands for.
	More: number,
}

export type Area = { Left: number, Top: number, Right: number, Bottom: number }

--- Pixels between two labels.
local GAP = 2
--- Fewest pixels that a label moves on to get past another one.
local STEP = 0.01
--- Pixels a label may be away from where it should be.
local REACH = 110

local NOTHING: { Area } = {}

local Placement = {}

--- Places labels in an area. Earlier ones go first, so the most important should be there.
function Placement.solve(items: { Item }, area: Area, obstacles: { Area }): { Place }
	local places: { Place } = {}

	--- The first visible label that covers part of a spot.
	local function findBlocker(index: number, x: number, y: number): number?
		local item = items[index]
		for other = 1, index - 1 do
			local place, size = places[other], items[other]
			if
				not place.Hidden
				and math.abs(place.X - x) < (size.Width + item.Width) / 2 + GAP
				and y - item.Height < place.Y + GAP
				and place.Y - size.Height < y + GAP
			then
				return other
			end
		end
		return nil
	end

	--- What covers part of a spot: a label, or an obstacle for those that keep off them.
	local function findCover(index: number, x: number, y: number): (number?, number?)
		local blocker = findBlocker(index, x, y)
		if blocker then
			return places[blocker].Y - items[blocker].Height, places[blocker].Y
		end
		local item = items[index]
		for _, obstacle in if item.AtEdge then obstacles else NOTHING do
			if
				x + item.Width / 2 > obstacle.Left - GAP
				and x - item.Width / 2 < obstacle.Right + GAP
				and y > obstacle.Top - GAP
				and y - item.Height < obstacle.Bottom + GAP
			then
				return obstacle.Top, obstacle.Bottom
			end
		end
		return nil, nil
	end

	--- The nearest free spot in one direction: -1 is up and 1 is down. The second result is true
	--- when the screen ended first.
	local function search(index: number, x: number, start: number, direction: number): (number?, boolean)
		local item = items[index]
		local reach = if item.AtEdge then math.huge else REACH
		local y = start
		while true do
			local top, bottom = findCover(index, x, y)
			if not top or not bottom then
				return y, false
			end
			-- Always further on. Rounding could otherwise end at the same spot again and again.
			y = if direction < 0
				then math.min(top - GAP, y - STEP)
				else math.max(bottom + GAP + item.Height, y + STEP)
			if y - item.Height < area.Top or y > area.Bottom then
				return nil, true
			elseif math.abs(y - start) > reach then
				return nil, false
			end
		end
	end

	for index, item in items do
		local half = item.Width / 2
		local x = math.max(area.Left + half, math.min(item.X, area.Right - half))
		local start = math.max(area.Top + item.Height, math.min(item.Y, area.Bottom))
		local y, isTop = search(index, x, start, -1)
		if not y and isTop then
			y = search(index, x, start, 1)
		end
		places[index] = { X = x, Y = y or start, Hidden = y == nil, More = 0 }
		if not y then
			local blocker = findBlocker(index, x, start)
			if blocker then
				places[blocker].More += 1
			end
		end
	end
	return places
end

return Placement
