--!nonstrict
--[[
	A text box for Luau with colours, line numbers, underlined problems and suggestions. The Code page of
	the panel and the script editor in Dex both use it. Each of them has its own states, theme and way of
	making instances, which they pass as a kit:

		New, State     what the interface has in its Core folder
		Color(name)    a state with a colour. The names are in COLORS below.
		Restyled       a list of states that change whenever colours or fonts do
		Mono, Small, Bold   properties that give a text its font: for code, for details, and for a letter that stands out
		TextSize       a state with the size of the code
		SmallSize      a state with the size of details
		Corner(scope, object, edge)     rounds a surface, and outlines it in a colour if one is named
		Hover(scope, button)            shows that a button is hovered or pressed
		IsCtrlDown(), IsShiftDown()     Ctrl is also the command key of a Mac
		LineTransparency   a state, of the line that the caret is on. Optional
		RowHeight      of the suggestions, for fingers. Optional
		ScrollBar      how wide the scroll bars are
		PlainGutter    whether the line numbers have the background of the code. Optional
		GetBottom()    how far down the overlay they may go, for keyboards on the screen. Optional

	The colours are of a label over the box, whose own text is hidden. Roblox hides the caret and the selection
	of such a box as well, so Caret draws them. Tabs are stored as 4 spaces, so that the label and the box line
	up, and lines don't wrap: they scroll.
]]

local UserInputService = game:GetService("UserInputService")

local Caret = require(script.Caret)
local Highlighter = require(script.Parent.Luau.Highlighter)
local Lexer = require(script.Parent.Luau.Lexer)
local Measure = require(script.Measure)
local Popup = require(script.Popup)
local Text = require(script.Text)

--- What Color of a kit has to know. The first ones are the kinds of Highlighter.
local COLORS = {
	Code = { "Keyword", "Global", "Call", "String", "Number", "Comment" },
	Severity = { Error = "Error", Warning = "Warning", Info = "Info" },
	Surface = { "Background", "Gutter", "Edge", "Bar", "Line", "Popup", "PopupEdge", "Selected" },
	Text = { "Text", "Dim", "Muted" },
}

local INDENT = Text.INDENT
local PADDING = 6
--- The least width of the line numbers, and what of it isn't for digits: marks on the left, and a gap.
local GUTTER = 46
local GUTTER_SPACE = 16
local GUIDE_TRANSPARENCY = 0.82
--- Roblox draws about 16384 characters of a text. Longer code is coloured in parts, and so are its line numbers.
local MAX_SHOWN = 15000
local SHOWN_MARGIN = 30 -- Lines coloured above and below the ones in view, so that a scroll needn't wait
local READ_BEHIND = 200 -- Lines read above those, so that a string or comment that started there is right
local MAX_UNDERLINES = 200
-- Holding Backspace erases faster: by how long it's been held, each repeat erases this many characters,
-- then whole words
local HELD_ERASE = { { After = 0.8, Count = 2 }, { After = 1.4, Count = 4 } }
local HELD_WORDS = 2

local locate = Text.locate

--- What the editor does by itself, for when the options give no Settings.
local DEFAULT_SETTINGS = {
	SuggestWhileTyping = true,
	InlineSuggestions = true,
	AutoEnd = true,
	AutoCloseBrackets = true,
	AutoCloseQuotes = true,
	IndentGuides = true,
}

--- Where the character starts that the byte at a position is of.
local function characterAt(text: string, position: number): number
	while position > 1 and string.find(text, "^[\128-\191]", position) do
		position -= 1
	end
	return position
end

local function merge(first, second)
	local merged = table.clone(first)
	for key, value in second or {} do
		merged[key] = value
	end
	return merged
end

--[[
	options: Text (State), Document, Diagnostics, Complete(text, cursor, explicit), Overlay, OnCaret(line, column),
		OnSave, OnRun, OnAccept(item), Settings, ReadOnly, Placeholder, Props
	Document is a State of a table, with another table for each script that is opened. The editor keeps its undo
	history, caret and scroll position in there, so one that is made later for the same script goes on with them.
	Settings is a table that is read when it's needed (see DEFAULT_SETTINGS), so changes to it apply at once.
	The selected suggestion shows faded after the caret, and Tab or Enter fills it in. Brackets and quotes
	close themselves, and Enter after a line that opens a block adds its end.
	Keys: Tab and Shift+Tab indent and outdent the selected lines, Ctrl+/ comments them, Ctrl+Z undoes and
	Ctrl+Y or Ctrl+Shift+Z redoes, Ctrl+Space suggests, Ctrl+S saves, and Ctrl+Enter or F5 runs.
	Returns { Container, Box, Replace(value), GoTo(line, column), Refresh(), Undo(), Redo(), CanUndo, CanRedo }, of
	which the last two are States.
]]
return function(scope, kit, options)
	local New, State, color = kit.New, kit.State, kit.Color
	local text = options.Text
	local diagnostics = options.Diagnostics or State.value({})
	local textSize = kit.TextSize
	local settings = options.Settings or DEFAULT_SETTINGS
	--- Whether a setting is on. One that's missing counts as on.
	local function on(name: string): boolean
		return settings[name] ~= false
	end

	local container = New(
		scope,
		"Frame",
		merge({
			Name = "CodeEditor",
			BackgroundColor3 = color("Background"),
			BackgroundTransparency = 0,
			ClipsDescendants = true,
		}, options.Props)
	)
	kit.Corner(scope, container, "Edge")

	local gutter = New(scope, "Frame", {
		Name = "Gutter",
		BackgroundColor3 = color("Gutter"),
		BackgroundTransparency = if kit.PlainGutter then 1 else 0,
		ClipsDescendants = true,
		Size = UDim2.new(0, GUTTER, 1, 0),
		Parent = container,
	})
	local gutterWidth = GUTTER
	local gutterContent = New(scope, "Frame", {
		Name = "GutterContent",
		Size = UDim2.fromScale(1, 0),
		Parent = gutter,
	})
	local numbers = New(
		scope,
		"TextLabel",
		merge({
			Name = "LineNumbers",
			Position = UDim2.fromOffset(0, PADDING),
			Size = UDim2.new(1, -8, 1, 0),
			TextColor3 = color("Dim"),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Top,
			Parent = gutterContent,
		}, kit.Mono)
	)
	local function layer(name: string, zIndex: number, parent: Instance)
		return New(scope, "Frame", {
			Name = name,
			Size = UDim2.fromScale(1, 1),
			ZIndex = zIndex,
			Parent = parent,
		})
	end
	local markers = layer("LineMarkers", 1, gutterContent)

	local scroller = New(scope, "ScrollingFrame", {
		Name = "Scroller",
		BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		Selectable = false,
		Position = UDim2.fromOffset(GUTTER, 0),
		ScrollBarImageColor3 = color("Bar"),
		ScrollBarThickness = kit.ScrollBar,
		ScrollingDirection = Enum.ScrollingDirection.XY,
		Size = UDim2.new(1, -GUTTER, 1, 0),
		TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		VerticalScrollBarInset = Enum.ScrollBarInset.Always,
		HorizontalScrollBarInset = Enum.ScrollBarInset.Always,
		Parent = container,
	})
	local content = New(scope, "Frame", { Name = "Content", Parent = scroller })
	local currentLine = New(scope, "Frame", {
		Name = "CurrentLine",
		BackgroundColor3 = color("Line"),
		BackgroundTransparency = kit.LineTransparency or 0.5,
		Size = UDim2.fromScale(1, 0),
		Visible = false,
		Parent = content,
	})
	local selectionLayer = layer("Selections", 2, content)
	local guideLayer = layer("Guides", 3, content)
	local underlines = layer("Underlines", 3, content)
	local highlighted = New(
		scope,
		"TextLabel",
		merge({
			Name = "Highlighted",
			Position = UDim2.fromOffset(PADDING, PADDING),
			RichText = true,
			Size = UDim2.new(1, -PADDING * 2, 1, -PADDING * 2),
			TextColor3 = color("Text"),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 4,
			Parent = content,
		}, kit.Mono)
	)
	local box = New(
		scope,
		"TextBox",
		merge({
			Name = "Code",
			MultiLine = true,
			PlaceholderText = options.Placeholder or "",
			PlaceholderColor3 = color("Dim"),
			Position = UDim2.fromOffset(PADDING, PADDING),
			Size = UDim2.new(1, -PADDING * 2, 1, -PADDING * 2),
			TextColor3 = color("Text"),
			TextEditable = not options.ReadOnly,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 5,
			Parent = content,
		}, kit.Mono)
	)
	local caretLayer = layer("Carets", 6, content)
	scope:Add(textSize:observe(function(size)
		numbers.TextSize = size
		highlighted.TextSize = size
		box.TextSize = size
	end))

	local restyle -- Below
	local metrics = Measure.new(scope, kit, options.Overlay, function()
		restyle()
	end)

	local function pixelOf(source: string, position: number): Vector2
		local line, _, lineStart = locate(source, position)
		return Vector2.new(
			PADDING + metrics.Width(string.sub(source, lineStart, position - 1)),
			PADDING + (line - 1) * metrics.LineHeight
		)
	end

	--- The first and the last line in view, which may be past the end of the code.
	local function linesInView(): (number, number)
		local top, height = scroller.CanvasPosition.Y - PADDING, scroller.AbsoluteWindowSize.Y
		return math.max(1, math.floor(top / metrics.LineHeight) + 1),
			math.ceil((top + height) / metrics.LineHeight)
	end

	local drawn = Caret.new(scope, kit, {
		Box = box,
		Below = selectionLayer,
		Above = caretLayer,
		CaretAt = function(position: number)
			return pixelOf(box.Text, position)
		end,
		Rects = function(from: number, to: number)
			local canvas, window = scroller.CanvasPosition.Y, scroller.AbsoluteWindowSize.Y
			return Caret.rects(box.Text, from, to, {
				Width = metrics.Width,
				Space = metrics.CharWidth,
				LineHeight = metrics.LineHeight,
				Origin = Vector2.new(PADDING, PADDING),
				Top = canvas - metrics.LineHeight,
				Bottom = canvas + window + metrics.LineHeight,
			})
		end,
		LineHeight = function()
			return metrics.LineHeight
		end,
	})

	local markScope = scope:Child()
	local function drawDiagnostics()
		markScope:Clear()
		local source = box.Text
		local marked = {}
		for index, diagnostic in diagnostics:get() do
			if index > MAX_UNDERLINES then
				break
			end
			local start = math.clamp(diagnostic.Start, 1, #source + 1)
			local line, _, lineStart = locate(source, start)
			local lineEnd = string.find(source, "\n", lineStart, true) or (#source + 1)
			local finish = math.clamp(diagnostic.Finish, start, math.max(start, lineEnd - 1))
			local from = pixelOf(source, start)
			local underlined = string.sub(source, start, finish)
			local width = math.max(metrics.CharWidth, metrics.Width(underlined))
			local shade = color(COLORS.Severity[diagnostic.Severity] or "Info")
			New(markScope, "Frame", {
				Name = "Underline",
				BackgroundColor3 = shade,
				BackgroundTransparency = if diagnostic.Severity == "Info" then 0.5 else 0,
				Position = UDim2.fromOffset(from.X, from.Y + metrics.LineHeight - 2),
				Size = UDim2.fromOffset(width, 2),
				Parent = underlines,
			})
			-- Show the worst problem on the line
			local rank = if diagnostic.Severity == "Error"
				then 3
				elseif diagnostic.Severity == "Warning" then 2
				else 1
			if (marked[line] or 0) < rank then
				marked[line] = rank
				New(markScope, "Frame", {
					Name = "LineMarker",
					BackgroundColor3 = shade,
					Position = UDim2.fromOffset(2, PADDING + (line - 1) * metrics.LineHeight + 2),
					Size = UDim2.fromOffset(3, metrics.LineHeight - 4),
					ZIndex = rank,
					Parent = markers,
				})
			end
		end
	end
	scope:Add(diagnostics:onChange(drawDiagnostics))

	local document = options.Document or State.value({})
	--- What is kept of the script that is open: its History, Cursor and Scroll. Cursor is where the caret was last,
	--- since a box without the focus has none.
	local memory
	local canUndo, canRedo = State.value(false), State.value(false)
	local function countSteps()
		canUndo:set(memory.History:CanUndo())
		canRedo:set(memory.History:CanRedo())
	end
	--- Takes the memory of the script that is open now. Returns whether it is another one.
	local function openDocument(): boolean
		if memory == document:get() then
			return false
		end
		memory = document:get()
		memory.History = memory.History or Text.history()
		memory.Cursor = memory.Cursor or 1
		countSteps()
		return true
	end
	openDocument()
	--- Where to scroll to as soon as the editor has a size.
	local scrollWanted = memory.Scroll
	local function restoreScroll()
		if scrollWanted and scroller.AbsoluteWindowSize.Y > 0 then
			local wanted = scrollWanted
			scrollWanted = nil
			scroller.CanvasPosition = wanted
		end
	end

	local drawGuides, paint, placePopup, followCaret -- Below
	--- The lines of long code that are coloured now, or nil when all of it is, and in a line that is too long by
	--- itself the first and last character.
	local shownFrom, shownTo = nil, nil
	local shownLeft, shownRight = nil, nil

	-- Where each line starts, worked out again when the code changes
	local startsOf, starts = nil, {}
	local function lineStarts(source: string)
		if startsOf ~= source then
			startsOf = source
			starts = { 1 }
			local index = string.find(source, "\n", 1, true)
			while index do
				table.insert(starts, index + 1)
				index = string.find(source, "\n", index + 1, true)
			end
		end
		return starts
	end

	-- Shows the numbers of some lines, at the height of these
	local numberedFrom, numberedTo = 0, 0
	local function number(from: number, to: number)
		if from ~= numberedFrom or to ~= numberedTo then
			numberedFrom, numberedTo = from, to
			local list = table.create(to - from + 1)
			for index = from, to do
				table.insert(list, tostring(index))
			end
			numbers.Text = table.concat(list, "\n")
		end
		numbers.Position = UDim2.fromOffset(0, PADDING + (from - 1) * metrics.LineHeight)
	end

	local function layout()
		local lines = #lineStarts(box.Text)
		local wanted = math.max(GUTTER, math.ceil(#tostring(lines) * metrics.CharWidth) + GUTTER_SPACE)
		if wanted ~= gutterWidth then
			gutterWidth = wanted
			gutter.Size = UDim2.new(0, wanted, 1, 0)
			scroller.Position = UDim2.fromOffset(wanted, 0)
			scroller.Size = UDim2.new(1, -wanted, 1, 0)
		end
		local window = scroller.AbsoluteWindowSize
		local width = math.max(window.X, box.TextBounds.X + PADDING * 2 + metrics.CharWidth * 2)
		local height = math.max(window.Y, lines * metrics.LineHeight + PADDING * 2 + metrics.LineHeight)
		content.Size = UDim2.fromOffset(width, height)
		scroller.CanvasSize = UDim2.fromOffset(width, height)
		gutterContent.Size = UDim2.new(1, 0, 0, height)
	end

	--- The first and the last character of a line that would be in view, if all were as wide as each other.
	local function columnsInView(): (number, number)
		local left, width = scroller.CanvasPosition.X - PADDING, scroller.AbsoluteWindowSize.X
		return math.max(1, math.floor(left / metrics.CharWidth) + 1),
			math.ceil((left + width) / metrics.CharWidth)
	end

	-- Colours long code again when what is in view goes past what is coloured
	local function paintInView()
		if not shownFrom then
			return
		end
		local first, last = linesInView()
		last = math.min(last, #lineStarts(box.Text))
		local left, right = columnsInView()
		if
			(first < shownFrom or last > shownTo) and not shownLeft
			or shownLeft and (first ~= shownFrom or left < shownLeft or right > shownRight)
		then
			paint()
		end
	end
	scope:Connect(scroller:GetPropertyChangedSignal("CanvasPosition"), function()
		gutterContent.Position = UDim2.fromOffset(0, -scroller.CanvasPosition.Y)
		if not scrollWanted then
			memory.Scroll = scroller.CanvasPosition
		end
		paintInView()
		drawGuides()
		placePopup()
		-- Only the lines that can be seen are selected
		if box.SelectionStart > 0 then
			drawn.Draw()
		end
	end)
	local windowHeight = scroller.AbsoluteWindowSize.Y
	scope:Connect(scroller:GetPropertyChangedSignal("AbsoluteWindowSize"), function()
		local before = windowHeight
		windowHeight = scroller.AbsoluteWindowSize.Y
		layout()
		restoreScroll()
		paintInView()
		drawGuides()
		drawn.Draw()
		-- An on-screen keyboard takes room from the editor right after someone starts to write
		if windowHeight < before and box:IsFocused() then
			followCaret()
		end
		placePopup()
	end)
	scope:Connect(scroller:GetPropertyChangedSignal("AbsolutePosition"), function()
		placePopup()
	end)

	-- The selected suggestion's rest, shown faded after the caret: { At, Text }
	local ghost = nil

	--[[
		Indent guides: a faint line at each level of indentation, through the lines that are indented
		past it. Blank lines take the indentation of the next line that isn't blank. Only lines in view
		are drawn, a line for each run of lines.
	]]
	local guides = {}
	drawGuides = function()
		local shown = 0
		if on("IndentGuides") then
			local source = box.Text
			local lines = lineStarts(source)
			local first, last = linesInView()
			first, last = math.max(1, first - 1), math.min(last + 1, #lines)
			--- The level of a line, or nil when it's blank
			local function levelOf(line: number): number?
				local spaces = string.match(source, "^( *)[^%s]", lines[line])
				return if spaces then #spaces // #INDENT else nil
			end
			-- Blank lines: the next line with text, so a block's guide runs through its blank lines
			local following = 0
			for line = last + 1, math.min(last + 200, #lines) do
				local level = levelOf(line)
				if level then
					following = level
					break
				end
			end
			local levels = {}
			for line = last, first, -1 do
				following = levelOf(line) or following
				levels[line] = following
			end
			local stride = #INDENT * metrics.CharWidth
			local open = {} -- level -> first line of its run
			local function finish(level: number, from: number, to: number)
				shown += 1
				local frame = guides[shown]
				if not frame then
					frame = New(scope, "Frame", {
						Name = "IndentGuide",
						BackgroundColor3 = color("Muted"),
						BackgroundTransparency = GUIDE_TRANSPARENCY,
						Parent = guideLayer,
					})
					guides[shown] = frame
				end
				frame.Position = UDim2.fromOffset(
					PADDING + (level - 1) * stride,
					PADDING + (from - 1) * metrics.LineHeight
				)
				frame.Size = UDim2.fromOffset(1, (to - from + 1) * metrics.LineHeight)
				frame.Visible = true
			end
			for line = first, last + 1 do
				local level = levels[line] or 0
				for depth, start in open do
					if depth > level then
						finish(depth, start, line - 1)
						open[depth] = nil
					end
				end
				for depth = 1, level do
					open[depth] = open[depth] or line
				end
			end
		end
		for index = shown + 1, #guides do
			guides[index].Visible = false
		end
	end

	paint = function()
		local source = box.Text
		local colors = {}
		for _, kind in COLORS.Code do
			colors[kind] = color(kind):get():ToHex()
		end
		local lines = lineStarts(source)
		local shownGhost = if ghost
			then { At = ghost.At, Text = ghost.Text, Color = color("Muted"):get():ToHex() }
			else nil
		if #source <= MAX_SHOWN then
			shownFrom, shownTo, shownLeft, shownRight = nil, nil, nil, nil
			highlighted.Position = UDim2.fromOffset(PADDING, PADDING)
			highlighted.Size = UDim2.new(1, -PADDING * 2, 1, -PADDING * 2)
			highlighted.Text = Highlighter.format(source, colors, shownGhost)
			number(1, #lines)
		else
			-- Only the lines in view and around them are coloured, in a label placed over them. The lines above
			-- are read too, so a string or comment that started there is coloured right.
			local top, bottom = linesInView()
			-- Scrolled past the end, as when the code just got shorter: the last lines
			top = math.min(top, #lines)
			local first = math.max(1, top - SHOWN_MARGIN)
			local last = math.clamp(bottom + SHOWN_MARGIN, top, #lines)
			-- Within what Roblox draws, even with very long lines: from the lines in view out
			local function length(from: number, to: number): number
				return (lines[to + 1] or #source + 1) - lines[from]
			end
			while last > top and length(first, last) > MAX_SHOWN do
				if first < top then
					first += 1
				else
					last -= 1
				end
			end
			local sliceStart = lines[math.max(1, first - READ_BEHIND)]
			local sliceEnd = if lines[last + 1] then lines[last + 1] - 2 else #source
			-- A line that is too long by itself, as minified code is: the characters in view and around them
			local shownStart, indent = lines[first], 0
			shownLeft, shownRight = nil, nil
			if sliceEnd - shownStart >= MAX_SHOWN then
				local left, right = columnsInView()
				shownLeft, shownRight = math.max(1, left - MAX_SHOWN // 4), right + MAX_SHOWN // 4
				local lineStart = shownStart
				shownStart = characterAt(source, math.min(lineStart + shownLeft - 1, sliceEnd))
				sliceEnd = math.min(sliceEnd, characterAt(source, lineStart + shownRight) - 1)
				indent = metrics.Width(string.sub(source, lineStart, shownStart - 1))
			end
			local slice = string.sub(source, sliceStart, sliceEnd)
			if shownGhost then
				shownGhost.At -= sliceStart - 1
				if shownGhost.At < 1 or shownGhost.At > #slice + 1 then
					shownGhost = nil
				end
			end
			shownFrom, shownTo = first, last
			highlighted.Position =
				UDim2.fromOffset(PADDING + indent, PADDING + (first - 1) * metrics.LineHeight)
			highlighted.Size = UDim2.new(1, -PADDING * 2 - indent, 0, (last - first + 1) * metrics.LineHeight)
			highlighted.Text = Highlighter.format(slice, colors, shownGhost, shownStart - sliceStart + 1)
			number(first, last)
		end
		-- The label shows the text. An empty box shows its placeholder, with a caret of its own, unless a suggestion
		-- is there instead.
		box.TextTransparency = if source == "" and not ghost then 0 else 1
	end
	restyle = function()
		layout()
		paint()
		drawDiagnostics()
		drawGuides()
		drawn.Draw()
		followCaret()
		placePopup()
	end
	for _, state in kit.Restyled do
		scope:Add(state:onChange(function()
			paint()
			drawDiagnostics()
		end))
	end
	scope:Add(textSize:onChange(function()
		metrics.Refresh()
		restyle()
	end))

	--- Scrolls no further than it takes to show a position.
	local function reveal(position: number)
		local pixel = pixelOf(box.Text, position)
		local canvas, window = scroller.CanvasPosition, scroller.AbsoluteWindowSize
		local x, y = canvas.X, canvas.Y
		if pixel.X < x + PADDING then
			x = math.max(0, pixel.X - PADDING - metrics.CharWidth * 4)
		elseif pixel.X > x + window.X - metrics.CharWidth * 2 then
			x = pixel.X - window.X + metrics.CharWidth * 4
		end
		if pixel.Y < y then
			y = pixel.Y - PADDING
		elseif pixel.Y + metrics.LineHeight > y + window.Y then
			y = pixel.Y + metrics.LineHeight + PADDING - window.Y
		end
		scroller.CanvasPosition = Vector2.new(math.max(0, x), math.max(0, y))
	end

	-- Keeps the caret in view
	followCaret = function()
		local position = box.CursorPosition
		if position < 1 then
			currentLine.Visible = false
			return
		end
		local source = box.Text
		currentLine.Visible = true
		currentLine.Position = UDim2.fromOffset(0, pixelOf(source, position).Y)
		currentLine.Size = UDim2.new(1, 0, 0, math.ceil(metrics.LineHeight))
		reveal(position)
		if options.OnCaret then
			local line, column, lineStart = locate(source, position)
			-- In characters, of which some are several bytes
			options.OnCaret(line, (utf8.len(source, lineStart, position - 1) or column - 1) + 1, position)
		end
	end

	local suggestions = nil -- { Items, From } while the popup is open
	--- Where the caret is, or was before the focus was lost.
	local function lastCaret(): number
		return if box.CursorPosition > 0 then box.CursorPosition else math.min(memory.Cursor, #box.Text + 1)
	end
	--- Puts the caret somewhere. Without the focus, that is where the next edit of the editor itself continues.
	local function putCaret(position: number)
		if box:IsFocused() then
			box.CursorPosition = position
		else
			memory.Cursor = position
		end
	end
	-- Arrow keys and focusing move the caret, so this is where it's being put back
	local navigatingTo = nil

	--- Focuses the box with the caret at position. The caret might move elsewhere first, which is ignored.
	local function refocus(position: number)
		navigatingTo, memory.Cursor = position, position
		box:CaptureFocus()
		box.CursorPosition = position
		task.delay(0.1, function()
			-- In case it never moved
			if navigatingTo == position then
				navigatingTo = nil
			end
		end)
	end

	local accept
	local popup = Popup(scope, kit, options.Overlay, function(item)
		accept(item)
	end, function()
		-- A press on the list that didn't pick a suggestion, such as scrolling it, gives the focus back
		if suggestions and not box:IsFocused() and not scope:IsDestroyed() then
			refocus(lastCaret())
		end
	end)

	-- Shows the rest of the selected suggestion after the caret, if it starts with what's typed
	local function updateGhost()
		local before = ghost
		ghost = nil
		local item = suggestions and popup.Selected()
		local cursor = box.CursorPosition
		if item and on("InlineSuggestions") and cursor > 0 and box:IsFocused() then
			local from = item.From or suggestions.From
			local insert = item.Insert or item.Label
			local typed = string.sub(box.Text, from, cursor - 1)
			if from <= cursor and string.sub(insert, 1, #typed) == typed and #insert > #typed then
				ghost = { At = cursor, Text = string.sub(insert, #typed + 1) }
			end
		end
		if before or ghost then
			paint()
		end
	end

	local function closePopup()
		suggestions = nil
		popup.Hide()
		if ghost then
			ghost = nil
			paint()
		end
	end

	-- The points of the screen below and above the word that the suggestions are for
	local function suggestionPoints(): (Vector2, Vector2)
		local at = scroller.AbsolutePosition - scroller.CanvasPosition + pixelOf(box.Text, suggestions.From)
		return at + Vector2.new(0, metrics.LineHeight + 2), at - Vector2.new(0, 2)
	end
	placePopup = function()
		if suggestions then
			popup.Place(suggestionPoints())
		end
	end

	local function suggest(explicit: boolean?)
		if not options.Complete or options.ReadOnly or not box:IsFocused() then
			closePopup()
			return
		end
		local result = options.Complete(box.Text, box.CursorPosition, explicit)
		if not result or #result.Items == 0 then
			closePopup()
			return
		end
		suggestions = result
		popup.Show(result.Items, suggestionPoints())
		updateGhost()
	end

	-- Text we set ourselves. A flag doesn't work with deferred signals. Only the last text set is kept: the
	-- handler reads the text the box has when it runs, so earlier ones would never match and stay forever.
	local expected = {}
	local function setText(value: string)
		if box.Text ~= value then
			expected = { [value] = true }
			box.Text = value
		end
	end

	-- Puts the caret after the replacement
	local function replace(from: number, to: number, replacement: string)
		local source = box.Text
		setText(string.sub(source, 1, from - 1) .. replacement .. string.sub(source, to))
		box.CursorPosition = from + #replacement
	end

	-- The editor's own edits record the text before them here, and edits from the box are recorded as they're seen
	local function record(before: string, cursor: number, edit: any?)
		memory.History:Record(before, cursor, edit)
	end

	accept = function(chosen)
		local current = suggestions
		local item = chosen or popup.Selected()
		closePopup()
		if not current or not item then
			return
		end
		-- Clicking takes the focus, so there's no caret
		local cursor = lastCaret()
		local from, insert = item.From or current.From, item.Insert or item.Label
		record(box.Text, cursor)
		-- Functions get their brackets, with the caret between them, unless they're already there
		local callable = item.Kind == "Function" or item.Kind == "Method"
		local brackets = callable
			and on("AutoCloseBrackets")
			and not item.Insert
			and string.sub(box.Text, cursor, cursor) ~= "("
		if brackets then
			replace(from, cursor, insert .. "()")
			box.CursorPosition = from + #insert + 1
			insert ..= "("
		else
			replace(from, cursor, insert)
		end
		if options.OnAccept then
			options.OnAccept(item)
		end
		if not box:IsFocused() then
			refocus(from + #insert)
		end
	end

	local previousText = ""
	-- The caret while the box showed previousText, which is where it was before an edit, and the other end of the
	-- selection
	local caretBefore, anchorBefore = 0, -1
	local backspaceSince = nil -- When Backspace went down, while it's held
	-- From an undo or redo until the check after it, so a change that the key makes isn't recorded
	local applyingHistory = false
	-- Whether Ctrl+Z or Ctrl+Y (⌘ on a Mac) is held: the text box may undo on its own then, with its own history
	local function historyKeyDown(): boolean
		return kit.IsCtrlDown()
			and (UserInputService:IsKeyDown(Enum.KeyCode.Z) or UserInputService:IsKeyDown(Enum.KeyCode.Y))
	end
	-- Ignore tabs typed before this time, the key was already handled
	local swallowTabUntil = 0
	local function onTextChanged()
		local source = box.Text
		local removed, inserted, at = Text.difference(previousText, source)
		if string.find(source, "[\t\r]") then
			-- Tabs to spaces
			local cursor = box.CursorPosition
			local before = string.sub(source, 1, math.max(0, cursor - 1))
			if os.clock() < swallowTabUntil and string.find(before, "\t") then
				swallowTabUntil = 0
				local tab = string.find(before, "\t[^\t]*$")
				source = string.sub(source, 1, tab - 1) .. string.sub(source, tab + 1)
				before = string.sub(before, 1, tab - 1) .. string.sub(before, tab + 1)
			end
			-- Line breaks as \r\n or \r, as Enter types on some keyboards, become \n, so Enter still works
			local fixedBefore, fixed = Highlighter.normalize(before), Highlighter.normalize(source)
			box.Text = fixed
			if cursor > 0 then
				box.CursorPosition = #fixedBefore + 1
			end
			return -- This runs again
		end
		if not applyingHistory and source ~= previousText and historyKeyDown() then
			-- The text box undid or redid something itself, before the key arrived here. Its history doesn't know
			-- what the editor changed, and taking this as an edit would wipe the steps that can be redone: put
			-- the text back, and let the editor's history do it when the key arrives.
			local cursor = box.CursorPosition
			setText(previousText)
			box.CursorPosition = math.min(cursor, #previousText + 1)
			return
		end

		-- Pasting a line break isn't Enter
		local isRunKey = inserted == "\n"
			and kit.IsCtrlDown()
			and not UserInputService:IsKeyDown(Enum.KeyCode.V)
		if isRunKey and not applyingHistory and not expected[source] then
			-- Ctrl+Enter runs the code as it is: what it typed goes, and what it typed over comes back
			local caret, anchor = caretBefore, anchorBefore
			closePopup()
			setText(previousText)
			box.CursorPosition = if caret > 0 then caret else at + #removed
			box.SelectionStart = if removed ~= "" then anchor else -1
			return
		end

		local old = previousText
		previousText = source
		text:set(source)
		ghost = nil -- Its place moved; suggesting puts it back
		paint()
		layout()
		drawGuides()

		if expected[source] then
			expected[source] = nil
			return
		end
		if inserted == "\n" and removed == "" then
			-- With the caret at the end of a line, the next character is a line break too
			at = Text.newlineAt(source, box.CursorPosition, caretBefore, at)
			-- A suggestion that is what's already typed, as Ctrl+Space can show, would change nothing
			local item = suggestions and popup.Selected()
			local isTyped = item ~= nil
				and (item.Insert or item.Label) == string.sub(old, item.From or suggestions.From, at - 1)
			if isTyped then
				closePopup()
			end
			if suggestions then
				-- Enter picks the suggestion
				setText(old)
				box.CursorPosition = at
				accept()
				return
			end
			if not applyingHistory then
				record(old, at)
			end
			-- Auto indent
			local _, _, lineStart = locate(source, at)
			local line = string.sub(source, lineStart, at - 1)
			local base = string.match(line, "^ *") or ""
			local indentation = Text.indentAfter(line)
			-- What was after the caret, now on the new line
			local rest = string.match(source, "^ *([^\n]*)", at + 1) or ""
			local spaces = #(string.match(source, "^ *", at + 1) or "")
			local opener = string.match(line, "([%(%[{])%s*$")
			local closer = nil
			if on("AutoEnd") and #indentation > #base and string.find(rest, "^[%)%]},;%s]*$") then
				closer = Text.blockCloser(source, at, Lexer.tokenize(source))
			end
			-- Enter in a for, while or if line that's missing its do or then, such as before the last
			-- bracket of for i, v in pairs(x:GetChildren()): the rest of the line stays up there, the
			-- word goes after it, and the caret goes in the block
			local header = if on("AutoEnd") and string.find(rest, "^[%)%]}]*%s*$")
				then Text.missingHeaderWord(line .. rest)
				else nil
			if header then
				local finished = (string.gsub(line .. rest, "%s+$", "")) .. " " .. header
				local body = base .. INDENT
				local before = string.sub(source, 1, lineStart - 1)
				local after = string.sub(source, at + 1 + spaces + #rest)
				local closing = ""
				if header == "do" or not string.find(line, "^%s*elseif") then
					local candidate = before .. finished .. "\n" .. body .. after
					if Text.blockDepth(Lexer.tokenize(candidate)) > 0 then
						closing = "\n" .. base .. "end"
					end
				end
				setText(before .. finished .. "\n" .. body .. closing .. after)
				box.CursorPosition = #before + #finished + 1 + #body + 1
				closePopup()
				return
			elseif opener and string.sub(rest, 1, 1) == Text.PAIRS[opener] then
				-- Between brackets: the caret's line is indented, and the closer goes on the line after it
				replace(at + 1, at + 1 + spaces, indentation .. "\n" .. base)
				box.CursorPosition = at + 1 + #indentation
			elseif closer then
				replace(at + 1, at + 1 + spaces, indentation .. "\n" .. base .. closer)
				box.CursorPosition = at + 1 + #indentation
			elseif indentation ~= "" then
				replace(at + 1, at + 1, indentation)
			end
			closePopup()
			return
		end

		-- Brackets and quotes: typing a closer that's already next steps over it, and erasing an opener
		-- erases the closer that came with it
		-- Next to the same character, the comparison can't tell which one was typed, but the caret can
		local typedAt = at
		if
			#inserted == 1
			and caretBefore > 0
			and string.sub(source, caretBefore, caretBefore) == inserted
		then
			typedAt = caretBefore
		end
		local next = string.sub(source, typedAt + 1, typedAt + 1)
		local isQuote = inserted == '"' or inserted == "'" or inserted == "`"
		local closesBrackets, closesQuotes = on("AutoCloseBrackets"), on("AutoCloseQuotes")
		if not applyingHistory and removed == "" and #inserted == 1 then
			local wanted = if isQuote then closesQuotes else closesBrackets
			if wanted and next == inserted and (isQuote or string.find(inserted, "[%)%]}]")) then
				setText(old)
				box.CursorPosition = typedAt + 1
				closePopup()
				return
			end
			local closer = Text.PAIRS[inserted]
			if closer and wanted and Text.shouldClose(old, typedAt, inserted) then
				record(old, typedAt)
				setText(string.sub(source, 1, typedAt) .. closer .. string.sub(source, typedAt + 1))
				box.CursorPosition = typedAt + 1
				if inserted == "(" or inserted == "{" then
					closePopup()
				else
					suggest(false) -- Strings and indexes can have suggestions
				end
				return
			end
		elseif not applyingHistory and inserted == "" and #removed == 1 then
			-- Backspace in the indentation at the start of a line erases back to the previous indent level,
			-- as Tab added a whole one. Delete, which leaves the caret where it was, erases one space.
			local cursor = box.CursorPosition
			if removed == " " and cursor > 0 and (caretBefore <= 0 or caretBefore == cursor + 1) then
				local _, _, lineStart = Text.locate(source, cursor)
				local lead = string.sub(source, lineStart, cursor - 1)
				local extra = #lead % #INDENT
				if extra > 0 and string.find(lead, "^ *$") then
					record(old, cursor + 1)
					setText(string.sub(source, 1, cursor - 1 - extra) .. string.sub(source, cursor))
					box.CursorPosition = cursor - extra
					closePopup()
					return
				end
			end
			-- Held Backspace: each repeat erases more, then a word at a time
			local held = if backspaceSince then os.clock() - backspaceSince else 0
			if
				held >= HELD_ERASE[1].After
				and cursor > 0
				and (caretBefore <= 0 or caretBefore == cursor + 1)
			then
				local before = string.sub(source, 1, cursor - 1)
				local more = 0
				if held >= HELD_WORDS then
					-- The rest of the word, or of the spaces or symbols, before the caret
					local run = string.match(before, "[%w_]+$")
						or string.match(before, "[ \t]+$")
						or string.match(before, "[^%w_%s]+$")
						or ""
					more = #run
				else
					local count = 0
					for _, step in HELD_ERASE do
						if held >= step.After then
							count = step.Count - 1
						end
					end
					-- Whole characters, and not past the start of the line
					local start = cursor
					for _ = 1, count do
						if start == 1 or string.sub(before, start - 1, start - 1) == "\n" then
							break
						end
						start = characterAt(before, start - 1)
					end
					more = cursor - start
				end
				if more > 0 then
					record(old, cursor + 1, { Kind = "Erase", At = cursor - more })
					setText(string.sub(source, 1, cursor - 1 - more) .. string.sub(source, cursor))
					box.CursorPosition = cursor - more
					closePopup()
					return
				end
			end
			local closer = Text.PAIRS[removed]
			local wanted = if Text.PAIRS[removed] == removed then closesQuotes else closesBrackets
			if closer and wanted and string.sub(source, at, at) == closer then
				record(old, at + 1)
				setText(string.sub(source, 1, at - 1) .. string.sub(source, at + 1))
				box.CursorPosition = at
				closePopup()
				return
			end
		end

		if source ~= old and not applyingHistory then
			-- Typing or erasing a word is one step
			local edit = nil
			if removed == "" and string.find(inserted, "^[%w_]$") then
				edit = { Kind = "Type", At = at }
			elseif inserted == "" and #removed == 1 then
				edit = { Kind = "Erase", At = at }
			end
			record(old, if caretBefore > 0 then caretBefore else at, edit)
		end

		-- Suggest while typing a word or erasing, but not for what is pasted
		local typedWord = removed == "" and Text.isWordTyped(inserted) and not kit.IsCtrlDown()
		local waitsForCtrlSpace = not on("SuggestWhileTyping") and not suggestions
		if (typedWord and not waitsForCtrlSpace) or (suggestions and inserted == "" and #removed == 1) then
			suggest(false)
		else
			closePopup()
		end
	end
	scope:Connect(box:GetPropertyChangedSignal("Text"), function()
		onTextChanged()
		countSteps()
	end)
	-- After the text handler, which might still have to see the edit that moved the caret
	local function noteCaret()
		task.defer(function()
			if box.CursorPosition > 0 and box.Text == previousText then
				caretBefore, anchorBefore = box.CursorPosition, box.SelectionStart
			end
		end)
	end
	scope:Connect(box:GetPropertyChangedSignal("SelectionStart"), noteCaret)
	scope:Connect(box:GetPropertyChangedSignal("CursorPosition"), function()
		noteCaret()
		if navigatingTo then
			if box.CursorPosition == navigatingTo then
				navigatingTo = nil
				-- The caret's back, or was put after a suggestion: show its line again
				followCaret()
			end
			return -- Don't close suggestions for this
		end
		local cursor = box.CursorPosition
		if cursor > 0 then
			memory.Cursor = cursor
		end
		followCaret()
		-- This can run before the text handler if signals are deferred. Without focus there's no caret:
		-- pressing a suggestion takes the focus, and closing the list here would lose the click.
		if suggestions and cursor > 0 and box.Text == previousText then
			local word = string.sub(box.Text, suggestions.From, cursor - 1)
			if cursor < suggestions.From or string.find(word, "[^%w_]") then
				closePopup()
			end
		end
	end)
	scope:Connect(box.FocusLost, function()
		-- Pressing a suggestion takes the focus before the click registers, so wait while it's pressed
		task.delay(0.4, function()
			if not box:IsFocused() and not scope:IsDestroyed() and not popup.IsPressed() then
				closePopup()
			end
		end)
	end)

	local function toggleComment()
		local source = box.Text
		local cursor = box.CursorPosition
		local anchor = if box.SelectionStart > 0 then box.SelectionStart else cursor
		local start, finish = Text.lineRange(source, anchor, cursor)
		local block = string.sub(source, start, finish - 1)
		local commented = true
		for line in string.gmatch(block .. "\n", "([^\n]*)\n") do
			if string.find(line, "%S") and not string.find(line, "^%s*%-%-") then
				commented = false
			end
		end
		local changed = string.gsub(block .. "\n", "([^\n]*)\n", function(line)
			if not string.find(line, "%S") then
				return line .. "\n"
			elseif commented then
				return string.gsub(line, "^(%s*)%-%- ?", "%1", 1) .. "\n"
			end
			return (string.gsub(line, "^(%s*)", "%1-- ", 1)) .. "\n"
		end)
		changed = string.sub(changed, 1, -2)
		record(source, cursor)
		replace(start, finish, changed)
	end

	--[[
		Indents the lines from anchor to cursor in source by a level, or with outdent, removes up to a level.
		A selection stays selected, covering whole lines. A caret stays at the same place in its line.
	]]
	local function indent(source: string, anchor: number, cursor: number, outdent: boolean)
		local start, finish = Text.lineRange(source, anchor, cursor)
		local changed, firstChange = Text.indentLines(string.sub(source, start, finish - 1), outdent)
		local result = string.sub(source, 1, start - 1) .. changed .. string.sub(source, finish)
		record(source, cursor)
		closePopup()
		setText(result)
		box.SelectionStart = -1
		if anchor == cursor then
			box.CursorPosition = math.max(start, cursor + firstChange)
			return
		end
		local stop = start + #changed
		local caret, other = stop, start
		if cursor < anchor then
			caret, other = start, stop
		end
		box.CursorPosition = caret
		-- Selected after the box types its tab, if it does, so the tab doesn't replace the lines
		task.defer(function()
			if not scope:IsDestroyed() and box.Text == result then
				box.CursorPosition = caret
				box.SelectionStart = other
			end
		end)
	end

	--[[
		Undoes the last step, or redoes the last one undone. The key might also type a letter, or make the box
		change the text itself, so the text is set again after that.
	]]
	local function applyHistory(redo: boolean)
		if options.ReadOnly then
			return
		end
		local cursor = lastCaret()
		local source, caret
		if redo then
			source, caret = memory.History:Redo(previousText, cursor)
		else
			source, caret = memory.History:Undo(previousText, cursor)
		end
		local target, targetCaret = source or previousText, caret or cursor
		local changes = source ~= nil or box.Text ~= target
		closePopup()
		applyingHistory = true
		setText(target)
		if changes then
			if box:IsFocused() then
				box.SelectionStart = -1
			end
			putCaret(targetCaret)
			reveal(targetCaret)
		end
		countSteps()
		task.defer(function()
			applyingHistory = false
			if not scope:IsDestroyed() and box.Text ~= target then
				setText(target)
				putCaret(targetCaret)
			end
		end)
	end

	scope:Connect(UserInputService.InputEnded, function(input)
		if input.KeyCode == Enum.KeyCode.Backspace then
			backspaceSince = nil
		end
	end)
	scope:Connect(box.FocusLost, function()
		backspaceSince = nil
	end)
	scope:Connect(UserInputService.InputBegan, function(input)
		if input.UserInputType ~= Enum.UserInputType.Keyboard or options.ReadOnly or not box:IsFocused() then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.Backspace then
			backspaceSince = os.clock()
		end
		if suggestions and (key == Enum.KeyCode.Up or key == Enum.KeyCode.Down) then
			-- The box moves the caret too
			local cursor = box.CursorPosition
			navigatingTo = cursor
			popup.Move(if key == Enum.KeyCode.Up then -1 else 1)
			task.defer(function()
				box.CursorPosition = cursor
				updateGhost()
			end)
			task.delay(0.1, function()
				-- In case it never moved
				if navigatingTo == cursor then
					navigatingTo = nil
				end
			end)
		elseif key == Enum.KeyCode.Escape then
			closePopup()
		elseif key == Enum.KeyCode.Tab then
			-- The box might type a tab before or after this, or not at all
			swallowTabUntil = os.clock() + 0.3
			local source, cursor, anchor = box.Text, box.CursorPosition, box.SelectionStart
			if source ~= previousText then
				-- It typed it already, maybe over a selection
				local removed, inserted, at = Text.difference(previousText, source)
				if inserted == "\t" then
					source, cursor, anchor = previousText, at + #removed, if removed ~= "" then at else -1
					swallowTabUntil = 0
				end
			end
			local selects, outdent = anchor > 0 and anchor ~= cursor, kit.IsShiftDown()
			if suggestions and not selects and not outdent then
				setText(source)
				box.CursorPosition = cursor
				accept()
			elseif selects or outdent then
				indent(source, if selects then anchor else cursor, cursor, outdent)
			else
				record(source, cursor)
				setText(string.sub(source, 1, cursor - 1) .. INDENT .. string.sub(source, cursor))
				box.CursorPosition = cursor + #INDENT
			end
		elseif key == Enum.KeyCode.F5 then
			closePopup()
			if options.OnRun then
				options.OnRun()
			end
		elseif kit.IsCtrlDown() then
			if key == Enum.KeyCode.Space then
				task.defer(function()
					local cursor = box.CursorPosition
					if string.sub(box.Text, cursor - 1, cursor - 1) == " " then
						replace(cursor - 1, cursor, "")
					end
					suggest(true)
				end)
			elseif key == Enum.KeyCode.S and options.OnSave then
				options.OnSave()
			elseif (key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter) and options.OnRun then
				closePopup()
				options.OnRun()
			elseif key == Enum.KeyCode.Slash then
				task.defer(function()
					local cursor = box.CursorPosition
					if string.sub(box.Text, cursor - 1, cursor - 1) == "/" then
						replace(cursor - 1, cursor, "")
					end
					toggleComment()
				end)
			elseif key == Enum.KeyCode.Z then
				-- Ctrl+Shift+Z redoes, like Ctrl+Y
				applyHistory(kit.IsShiftDown())
			elseif key == Enum.KeyCode.A then
				-- Text boxes don't all take ⌘A on a Mac, so select everything here too
				task.defer(function()
					if box:IsFocused() then
						box.CursorPosition = #box.Text + 1
						box.SelectionStart = 1
					end
				end)
			elseif key == Enum.KeyCode.Y then
				applyHistory(true)
			end
		end
	end)

	--- Puts in text that wasn't written here.
	local function load(value: string)
		closePopup()
		-- Tabs to spaces here: the text handler would record that as an edit, which undo could take back to
		-- the last script
		local fixed = Highlighter.normalize(value)
		expected = { [fixed] = true }
		box.Text = fixed
	end
	local function goToStart()
		putCaret(1)
		memory.Cursor = 1
		scrollWanted = nil
		scroller.CanvasPosition = Vector2.zero
	end
	-- Another script was opened. Which of the two changes first is up to the owner.
	scope:Add(text:onChange(function(value)
		if box.Text ~= value then
			if not openDocument() then
				memory.History:Clear()
				countSteps()
			end
			load(value)
			goToStart()
		end
	end))
	scope:Add(document:onChange(function()
		if openDocument() then
			closePopup()
			goToStart()
		end
	end))
	if box.Text ~= text:get() then
		load(text:get())
	end
	previousText = box.Text
	paint()
	layout()
	restoreScroll()
	drawDiagnostics()
	drawGuides()

	return {
		Container = container,
		Box = box,
		--- Replaces all the code, as one step that can be undone. The caret stays on its line, and the scroll
		--- position where it is.
		Replace = function(value: string)
			local old, cursor = box.Text, lastCaret()
			if value == old then
				return
			end
			closePopup()
			record(old, cursor)
			local line, column = locate(old, cursor)
			setText(value)
			putCaret(Text.positionOf(value, line, column))
		end,
		--- Moves the caret to a line and column and focuses the editor.
		GoTo = function(line: number, column: number?)
			local position = Text.positionOf(box.Text, line, column or 1)
			box:CaptureFocus()
			box.CursorPosition = position
		end,
		--- The same as the keys, for buttons. They scroll to what changed.
		Undo = function()
			applyHistory(false)
		end,
		Redo = function()
			applyHistory(true)
		end,
		CanUndo = canUndo,
		CanRedo = canRedo,
		--- Draws what the settings are about again, after they changed.
		Refresh = function()
			drawGuides()
			updateGhost()
		end,
	}
end
