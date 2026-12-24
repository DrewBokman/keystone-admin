--!nonstrict
--[[
	Draws the caret and the selection of a text box whose own text is hidden. Colours need a label over the box,
	so the box's TextTransparency is 1, and Roblox draws a box's caret and selection with its text: hidden text
	means neither shows.

	It is drawn while the box has the focus and hides its text, also in the parts of a second in which the caret
	stands still after moving. See CodeEditor for what a kit is.
]]

local RunService = game:GetService("RunService")

local BLINK = 0.53 -- Seconds the caret is shown, then hidden
local CARET_WIDTH = 2

local Caret = {}

--- A line of a selection, in the space of the frames it is drawn in.
export type Rect = { X: number, Y: number, Width: number }

--- Where text with lines of one height is. Width gives how wide a piece of one line is.
export type Metrics = {
	Width: (text: string) -> number,
	--- Of a selected line break.
	Space: number,
	LineHeight: number,
	--- The top left of the first character.
	Origin: Vector2,
	--- Lines that aren't between these are left out.
	Top: number?,
	Bottom: number?,
}

export type Options = {
	Box: TextBox,
	--- Frames under and over the text, for the selection and for the caret.
	Below: GuiObject,
	Above: GuiObject,
	--- Where the caret before a byte is, in those frames.
	CaretAt: (position: number) -> Vector2,
	--- The selection from one byte up to another, one per line. Lines that can't be seen may be left out.
	Rects: (from: number, to: number) -> { Rect },
	LineHeight: () -> number,
}

--- The rectangles of a selection from one byte up to another, one per line.
function Caret.rects(source: string, from: number, to: number, metrics: Metrics): { Rect }
	local lineHeight, origin, width = metrics.LineHeight, metrics.Origin, metrics.Width
	local top, bottom = metrics.Top or -math.huge, metrics.Bottom or math.huge
	local rects: { Rect } = {}
	local line, lineStart = 1, 1
	local index = string.find(source, "\n", 1, true)
	while index and index < from do
		line += 1
		lineStart = index + 1
		index = string.find(source, "\n", index + 1, true)
	end
	local position = from
	while position < to do
		local y = origin.Y + (line - 1) * lineHeight
		if y > bottom then
			break
		end
		local newline = string.find(source, "\n", position, true)
		local continues = newline ~= nil and newline < to
		local stop = if continues and newline then newline else to
		if y + lineHeight >= top then
			local before = width(string.sub(source, lineStart, position - 1))
			table.insert(rects, {
				X = origin.X + before,
				Y = y,
				-- A selected line break shows as a character's width
				Width = width(string.sub(source, lineStart, stop - 1)) - before + (if continues
					then metrics.Space
					else 0),
			})
		end
		if not continues or not newline then
			break
		end
		position = newline + 1
		lineStart = position
		line += 1
	end
	return rects
end

--- Returns { Draw }, to call when the text moves without the box changing, such as on a scroll.
function Caret.new(scope, kit, options: Options): { Draw: () -> () }
	local New, color = kit.New, kit.Color
	local box = options.Box
	local caret = New(scope, "Frame", {
		Name = "Caret",
		BackgroundColor3 = color("Text"),
		BackgroundTransparency = 0,
		Visible = false,
		ZIndex = 10,
		Parent = options.Above,
	})
	local rects: { Frame } = {}
	local lastMove = os.clock()
	local focused = box:IsFocused()

	-- Roblox draws its own when the box's text shows, such as while it's empty
	local function showsOwn(): boolean
		return box.TextTransparency < 1
	end

	local function draw()
		local cursor, anchor = box.CursorPosition, box.SelectionStart
		local height = math.ceil(options.LineHeight()) -- Whole, so that there are no gaps between lines

		local shown: { Rect } = {}
		if cursor > 0 and anchor > 0 and anchor ~= cursor and not showsOwn() then
			shown = options.Rects(math.min(anchor, cursor), math.max(anchor, cursor))
		end
		for index, rect in shown do
			local frame = rects[index]
			if not frame then
				frame = New(scope, "Frame", {
					Name = "Selection",
					BackgroundColor3 = color("Selected"),
					BackgroundTransparency = 0,
					Parent = options.Below,
				}) :: Frame
				rects[index] = frame
			end
			frame.Position = UDim2.fromOffset(rect.X, rect.Y)
			frame.Size = UDim2.fromOffset(math.max(rect.Width, 1), height)
			frame.Visible = true
		end
		for index = #shown + 1, #rects do
			rects[index].Visible = false
		end

		if focused and cursor > 0 and not showsOwn() then
			local at = options.CaretAt(cursor)
			caret.Position = UDim2.fromOffset(at.X - CARET_WIDTH / 2, at.Y)
			caret.Size = UDim2.fromOffset(CARET_WIDTH, height)
			caret.Visible = true
		else
			caret.Visible = false
		end
		lastMove = os.clock()
	end

	-- Several of these can change for one keypress, so the drawing waits until they all have
	local queued = false
	local function queue()
		if queued then
			return
		end
		queued = true
		task.defer(function()
			queued = false
			if not scope:IsDestroyed() then
				draw()
			end
		end)
	end
	for _, property in { "CursorPosition", "SelectionStart", "Text", "TextTransparency" } do
		scope:Connect(box:GetPropertyChangedSignal(property), queue)
	end
	scope:Connect(box.Focused, function()
		focused = true
		queue()
	end)
	scope:Connect(box.FocusLost, function()
		focused = false
		queue()
	end)

	-- Blinks, but stays on while the caret moves
	scope:Connect(RunService.Heartbeat, function()
		if focused and box.CursorPosition > 0 and not showsOwn() then
			caret.Visible = (os.clock() - lastMove) % (BLINK * 2) < BLINK
		end
	end)

	return { Draw = draw }
end

return Caret
