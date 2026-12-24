--!nonstrict
--[[
	How large text in the font for code is. Its characters are all as wide as each other, so measuring some of
	them once is enough, except for those that the font lacks: letters of other scripts and emoji come from other
	fonts, and are measured themselves.

	Measure.new(scope, kit, parent, onChanged) returns { CharWidth, LineHeight, Width(text), Refresh() }. onChanged
	is called when the font turns out to have loaded only now. The label that it measures with is in parent, which
	should be a layer without a UIScale: a window that grows as it opens has smaller text until then.
]]

--- Characters to measure at once. Bounds are whole pixels, so with a few of them the caret would be more and more
--- off to the right.
local SAMPLE = 4000
--- The same for lines, below the first.
local LINES = 100
--- And that the ruler has the rest of the time, to notice when the font has loaded.
local RESTING = 40
--- Pieces of text whose width is kept.
local MAX_KEPT = 500

local Measure = {}

function Measure.new(scope, kit, parent: Instance, onChanged: () -> ())
	local properties = {
		Name = "Ruler",
		Position = UDim2.fromOffset(0, -6000),
		Size = UDim2.fromOffset(1000, 5000),
		TextTransparency = 1,
		TextSize = kit.TextSize,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = parent,
	}
	for name, value in kit.Mono do
		properties[name] = value
	end
	local ruler: TextLabel = kit.New(scope, "TextLabel", properties)

	local isMeasuring = false
	local function read(text: string): Vector2
		isMeasuring = true
		local before = ruler.Text
		ruler.Text = text
		local bounds = ruler.TextBounds
		ruler.Text = before
		isMeasuring = false
		return bounds
	end

	local kept, keptCount = {}, 0
	local restingWidth = 0
	local metrics = { CharWidth = 8, LineHeight = 16 }

	--- Measures again, for another size or font.
	function metrics.Refresh()
		kept, keptCount = {}, 0
		local size = kit.TextSize:get()
		isMeasuring = true
		ruler.Text = string.rep("M", RESTING)
		isMeasuring = false
		restingWidth = ruler.TextBounds.X
		local many, one = read(string.rep("M\n", LINES) .. "M").Y, read("M").Y
		local wide = read(string.rep("M", SAMPLE)).X
		-- There is nothing to measure before the font has loaded.
		metrics.CharWidth = if wide > 0 then (wide - 0.5) / SAMPLE else size * 0.6
		metrics.LineHeight = if many > one then (many - one) / LINES else size
	end

	-- The width of characters that the font may lack
	local function widthOf(run: string): number
		local width = kept[run]
		if not width then
			-- Between letters, since space around a text may not count
			width = math.max(0, read(`M{run}M`).X - 2 * metrics.CharWidth)
			if keptCount >= MAX_KEPT then
				kept, keptCount = {}, 0
			end
			kept[run] = width
			keptCount += 1
		end
		return width
	end

	--- How wide a piece of one line is.
	function metrics.Width(text: string): number
		if not string.find(text, "[\128-\255]") then
			return #text * metrics.CharWidth
		elseif not utf8.len(text) then
			return #text * metrics.CharWidth -- A character that is cut in half
		end
		local width, plain = 0, #text
		for run in string.gmatch(text, "[\128-\255]+") do
			width += widthOf(run)
			plain -= #run
		end
		return width + plain * metrics.CharWidth
	end

	metrics.Refresh()
	scope:Connect(ruler:GetPropertyChangedSignal("TextBounds"), function()
		if not isMeasuring and ruler.TextBounds.X > 0 and math.abs(ruler.TextBounds.X - restingWidth) > 1 then
			metrics.Refresh()
			onChanged()
		end
	end)
	return metrics
end

return Measure
