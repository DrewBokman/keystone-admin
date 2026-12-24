--!strict
--[[
	Tells somebody who was thrown into the air from somebody who flies.

	Whatever threw them, gravity bends their way down like that of a ball. Flying doesn't, unless the cheat takes
	great care, and then it gets no higher than a throw. No instances in here, so that tests can call it directly.
]]

local Launch = {}

--- When and how high, one after the other. In two lists, since there is one entry per sample.
export type Points = { At: { number }, Y: { number } }

local function determinant(
	a: number,
	b: number,
	c: number,
	d: number,
	e: number,
	f: number,
	g: number,
	h: number,
	i: number
): number
	return a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
end

--- The gravity of the parabola that fits best through at least three points, in studs per second squared. Not a
--- number when the points say nothing about it.
function Launch.Fit(points: Points): number
	local count = #points.At
	local middle = 0
	for _, at in points.At do
		middle += at
	end
	middle /= count
	-- Least squares. Times count from the middle, or the sums get too large to be exact.
	local t1, t2, t3, t4, y0, y1, y2 = 0, 0, 0, 0, 0, 0, 0
	for index, at in points.At do
		local t, y = at - middle, points.Y[index]
		local square = t * t
		t1 += t
		t2 += square
		t3 += square * t
		t4 += square * square
		y0 += y
		y1 += t * y
		y2 += square * y
	end
	return -2
		* determinant(count, t1, y0, t1, t2, y1, t2, t3, y2)
		/ determinant(count, t1, t2, t1, t2, t3, t2, t3, t4)
end

return Launch
