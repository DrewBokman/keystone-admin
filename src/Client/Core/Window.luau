--!strict
--- Works out which rows of a long list have to exist, and where to scroll to show one.

local Window = {}

--- The first and last row to have, with a few more than fit. The last is lower than the first
--- when there are none.
function Window.range(
	count: number,
	rowHeight: number,
	top: number,
	view: number,
	extra: number
): (number, number)
	if count <= 0 or view <= 0 then
		return 1, 0
	end
	-- The list may have become shorter than where it is scrolled to.
	top = math.clamp(top, 0, math.max(0, count * rowHeight - view))
	local first = math.floor(top / rowHeight) + 1 - extra
	local last = math.ceil((top + view) / rowHeight) + extra
	return math.max(1, first), math.min(count, last)
end

--- The scroll position nearest to the current one that shows a stretch of the list completely.
function Window.reveal(from: number, to: number, top: number, view: number): number
	if from < top then
		return math.max(0, from)
	elseif to > top + view then
		return math.max(0, to - view)
	end
	return top
end

return Window
