--!nonstrict
--[[
	A text box for Luau with colours, line numbers, underlined problems and suggestions. The Code page of
	the panel and the script editor in Dex both use it. Each of them has its own states, theme and way of
	making instances, which they pass as a kit:

		New, State     what the interface has in its Core folder
		Color(name)    a state with a colour. The names are in COLORS below.
		Restyled       a list of states that change whenever colours or fonts do
		Mono, Small    properties that give a text its font: the one for code, and the one for details
		TextSize       a state with the size of the code
		SmallSize      a state with the size of details
		Corner(scope, object, border)   rounds a surface, and outlines it if asked
		IsCtrlDown()
		RowHeight      of the suggestions, for fingers. Optional
		PlainGutter    whether the line numbers have the background of the code. Optional
		GetBottom()    how far down the overlay they may go, for keyboards on the screen. Optional

	Tabs are stored as 4 spaces, so that the label with the colours and the text box line up.
]]

local UserInputService = game:GetService("UserInputService")

local Highlighter = require(script.Parent.Luau.Highlighter)
local Popup = require(script.Popup)

--- What Color of a kit has to know. The first ones are the kinds of Highlighter.
local COLORS = {
	Code = { "Keyword", "Global", "Call", "String", "Number", "Comment" },
	Severity = { Error = "Error", Warning = "Warning", Info = "Info" },
	Surface = { "Background", "Gutter", "Edge", "Bar", "Line", "Popup", "PopupEdge", "Selected" },
	Text = { "Text", "Dim", "Muted" },
}

local INDENT = "    "
local PADDING = 6
local GUTTER = 46
local MAX_HIGHLIGHTED = 20000 -- Rich text gets too long for a label after this. The same as in CodeLimits
local RULER = 40
local MAX_UNDERLINES = 200
-- Indent after lines ending in these
local OPENERS =
	{ "then%s*$", "do%s*$", "else%s*$", "repeat%s*$", "function%s*[%w_%.:]*%s*%b()%s*$", "[{%(%[]%s*$" }

-- Returns what was removed, what was inserted, and where
local function difference(old: string, new: string): (string, string, number)
	local limit = math.min(#old, #new)
	local prefix = 0
	while prefix < limit and string.byte(old, prefix + 1) == string.byte(new, prefix + 1) do
		prefix += 1
	end
	local suffix = 0
	while suffix < limit - prefix and string.byte(old, #old - suffix) == string.byte(new, #new - suffix) do
		suffix += 1
	end
	return string.sub(old, prefix + 1, #old - suffix), string.sub(new, prefix + 1, #new - suffix), prefix + 1
end

-- Returns line, column and line start
local function locate(text: string, position: number): (number, number, number)
	local line, lineStart = 1, 1
	local index = string.find(text, "\n", 1, true)
	while index and index < position do
		line += 1
		lineStart = index + 1
		index = string.find(text, "\n", index + 1, true)
	end
	return line, position - lineStart + 1, lineStart
end

local function countLines(text: string): number
	local _, count = string.gsub(text, "\n", "")
	return count + 1
end

local function merge(first, second)
	local merged = table.clone(first)
	for key, value in second or {} do
		merged[key] = value
	end
	return merged
end

--[[
	options: Text (State), Diagnostics, Complete(text, cursor, explicit), Overlay, OnCaret(line, column),
		OnSave, OnRun, ReadOnly, Placeholder, Props
	Returns { Container, Box, GoTo(line, column) }
]]
return function(scope, kit, options)
	local New, State, color = kit.New, kit.State, kit.Color
	local text = options.Text
	local diagnostics = options.Diagnostics or State.value({})
	local textSize = kit.TextSize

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
	kit.Corner(scope, container, true)

	local gutter = New(scope, "Frame", {
		BackgroundColor3 = color("Gutter"),
		BackgroundTransparency = if kit.PlainGutter then 1 else 0,
		ClipsDescendants = true,
		Size = UDim2.new(0, GUTTER, 1, 0),
		Parent = container,
	})
	local gutterContent = New(scope, "Frame", { Size = UDim2.fromScale(1, 0), Parent = gutter })
	local numbers = New(
		scope,
		"TextLabel",
		merge({
			Position = UDim2.fromOffset(0, PADDING),
			Size = UDim2.new(1, -8, 1, 0),
			TextColor3 = color("Dim"),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Top,
			Parent = gutterContent,
		}, kit.Mono)
	)
	local markers = New(scope, "Frame", { Size = UDim2.fromScale(1, 1), Parent = gutterContent })

	local scroller = New(scope, "ScrollingFrame", {
		BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		Selectable = false,
		Position = UDim2.fromOffset(GUTTER, 0),
		ScrollBarImageColor3 = color("Bar"),
		ScrollBarThickness = 8,
		ScrollingDirection = Enum.ScrollingDirection.XY,
		Size = UDim2.new(1, -GUTTER, 1, 0),
		TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
		VerticalScrollBarInset = Enum.ScrollBarInset.Always,
		HorizontalScrollBarInset = Enum.ScrollBarInset.Always,
		Parent = container,
	})
	local content = New(scope, "Frame", { Parent = scroller })
	local currentLine = New(scope, "Frame", {
		BackgroundColor3 = color("Line"),
		BackgroundTransparency = 0.5,
		Size = UDim2.fromScale(1, 0),
		Visible = false,
		Parent = content,
	})
	local underlines = New(scope, "Frame", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = content })
	local highlighted = New(
		scope,
		"TextLabel",
		merge({
			Position = UDim2.fromOffset(PADDING, PADDING),
			RichText = true,
			Size = UDim2.new(1, -PADDING * 2, 1, -PADDING * 2),
			TextColor3 = color("Text"),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 3,
			Parent = content,
		}, kit.Mono)
	)
	local box = New(
		scope,
		"TextBox",
		merge({
			MultiLine = true,
			Position = UDim2.fromOffset(PADDING, PADDING),
			Size = UDim2.new(1, -PADDING * 2, 1, -PADDING * 2),
			Name = "Code",
			PlaceholderText = options.Placeholder or "",
			PlaceholderColor3 = color("Dim"),
			TextEditable = not options.ReadOnly,
			TextColor3 = color("Text"),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 4,
			Parent = content,
		}, kit.Mono)
	)
	scope:Add(textSize:observe(function(size)
		numbers.TextSize = size
		highlighted.TextSize = size
		box.TextSize = size
	end))

	-- Every character is as wide as the others, so measuring some of them once is enough.
	local charWidth, lineHeight = 8, 16
	local ruler = New(
		scope,
		"TextLabel",
		merge({
			Name = "Ruler",
			Position = UDim2.fromOffset(0, -1000),
			Size = UDim2.fromOffset(1000, 500),
			TextTransparency = 1,
			TextSize = textSize,
			TextYAlignment = Enum.TextYAlignment.Top,
			Parent = container,
		}, kit.Mono)
	)
	local isMeasuring = false
	local function measure()
		isMeasuring = true
		local function read(sample: string): Vector2
			ruler.Text = sample
			return ruler.TextBounds
		end
		local size = textSize:get()
		local two, one = read("M\nM").Y, read("M").Y
		local wide = read(string.rep("M", RULER)).X
		-- There is nothing to measure before the font has loaded.
		charWidth = if wide > 0 then wide / RULER else size * 0.6
		lineHeight = if two > one then two - one else size
		isMeasuring = false
	end
	measure()

	local function pixelOf(source: string, position: number): Vector2
		local line, _, lineStart = locate(source, position)
		local prefix = string.sub(source, lineStart, position - 1)
		local width = (utf8.len(prefix) or #prefix) * charWidth
		return Vector2.new(PADDING + width, PADDING + (line - 1) * lineHeight)
	end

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
			local width = math.max(charWidth, (utf8.len(underlined) or #underlined) * charWidth)
			local shade = color(COLORS.Severity[diagnostic.Severity] or "Info")
			New(markScope, "Frame", {
				BackgroundColor3 = shade,
				BackgroundTransparency = if diagnostic.Severity == "Info" then 0.5 else 0,
				Position = UDim2.fromOffset(from.X, from.Y + lineHeight - 2),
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
					BackgroundColor3 = shade,
					Position = UDim2.fromOffset(2, PADDING + (line - 1) * lineHeight + 2),
					Size = UDim2.fromOffset(3, lineHeight - 4),
					ZIndex = rank,
					Parent = markers,
				})
			end
		end
	end
	scope:Add(diagnostics:onChange(drawDiagnostics))

	local lineCount = 0
	local function layout()
		local source = box.Text
		local lines = countLines(source)
		if lines ~= lineCount then
			lineCount = lines
			local list = table.create(lines)
			for index = 1, lines do
				list[index] = tostring(index)
			end
			numbers.Text = table.concat(list, "\n")
		end
		local window = scroller.AbsoluteWindowSize
		local width = math.max(window.X, box.TextBounds.X + PADDING * 2 + charWidth * 2)
		local height = math.max(window.Y, lines * lineHeight + PADDING * 2 + lineHeight)
		content.Size = UDim2.fromOffset(width, height)
		scroller.CanvasSize = UDim2.fromOffset(width, height)
		gutterContent.Size = UDim2.new(1, 0, 0, height)
	end
	scope:Connect(scroller:GetPropertyChangedSignal("CanvasPosition"), function()
		gutterContent.Position = UDim2.fromOffset(0, -scroller.CanvasPosition.Y)
	end)
	scope:Connect(scroller:GetPropertyChangedSignal("AbsoluteWindowSize"), layout)

	local function paint()
		local source = box.Text
		if #source > MAX_HIGHLIGHTED then
			highlighted.Text = ""
			box.TextTransparency = 0
			return
		end
		local colors = {}
		for _, kind in COLORS.Code do
			colors[kind] = color(kind):get():ToHex()
		end
		highlighted.Text = Highlighter.format(source, colors)
		-- The label shows the text, the box just has the caret
		box.TextTransparency = if source == "" then 0 else 1
	end
	local function restyle()
		measure()
		lineCount = 0
		paint()
		layout()
		drawDiagnostics()
	end
	for _, state in kit.Restyled do
		scope:Add(state:onChange(function()
			paint()
			drawDiagnostics()
		end))
	end
	scope:Add(textSize:onChange(restyle))
	-- The font may have loaded only now.
	scope:Connect(ruler:GetPropertyChangedSignal("TextBounds"), function()
		if
			not isMeasuring
			and ruler.TextBounds.X > 0
			and math.abs(ruler.TextBounds.X - charWidth * RULER) > 1
		then
			restyle()
		end
	end)

	-- Keep the caret in view
	local function followCaret()
		local position = box.CursorPosition
		if position < 1 then
			currentLine.Visible = false
			return
		end
		local source = box.Text
		local pixel = pixelOf(source, position)
		currentLine.Visible = true
		currentLine.Position = UDim2.fromOffset(0, pixel.Y)
		currentLine.Size = UDim2.new(1, 0, 0, lineHeight)

		local canvas, window = scroller.CanvasPosition, scroller.AbsoluteWindowSize
		local x, y = canvas.X, canvas.Y
		if pixel.X < x + PADDING then
			x = math.max(0, pixel.X - PADDING - charWidth * 4)
		elseif pixel.X > x + window.X - charWidth * 2 then
			x = pixel.X - window.X + charWidth * 4
		end
		if pixel.Y < y then
			y = pixel.Y - PADDING
		elseif pixel.Y + lineHeight > y + window.Y then
			y = pixel.Y + lineHeight + PADDING - window.Y
		end
		scroller.CanvasPosition = Vector2.new(math.max(0, x), math.max(0, y))

		if options.OnCaret then
			local line, column = locate(source, position)
			options.OnCaret(line, column, position)
		end
	end

	local suggestions = nil -- { Items, From } while the popup is open
	local lastCursor = 1 -- Before focus was lost
	local accept
	local popup = Popup(scope, kit, options.Overlay, function(item)
		accept(item)
	end)

	local function closePopup()
		suggestions = nil
		popup.Hide()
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
		local caret = pixelOf(box.Text, result.From)
		local origin = scroller.AbsolutePosition - scroller.CanvasPosition
		popup.Show(
			result.Items,
			origin + caret + Vector2.new(0, lineHeight + 2),
			origin + caret - Vector2.new(0, 2)
		)
	end

	-- Text we set ourselves. A flag doesn't work with deferred signals.
	local expected = {}
	local function setText(value: string)
		if box.Text ~= value then
			expected[value] = true
			box.Text = value
		end
	end

	-- Puts the caret after the replacement
	local function replace(from: number, to: number, replacement: string)
		local source = box.Text
		setText(string.sub(source, 1, from - 1) .. replacement .. string.sub(source, to))
		box.CursorPosition = from + #replacement
	end

	accept = function(chosen)
		local current = suggestions
		local item = chosen or popup.Selected()
		closePopup()
		if not current or not item then
			return
		end
		-- Clicking loses focus, so there's no caret
		local cursor = if box.CursorPosition > 0 then box.CursorPosition else lastCursor
		replace(item.From or current.From, cursor, item.Insert or item.Label)
		if not box:IsFocused() then
			cursor = box.CursorPosition
			box:CaptureFocus()
			box.CursorPosition = cursor
		end
	end

	local previousText = ""
	-- Ignore tabs typed before this time, the key was already handled
	local swallowTabUntil = 0
	local function onTextChanged()
		local source = box.Text
		local removed, inserted, at = difference(previousText, source)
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
			local fixedBefore = Highlighter.normalize(before)
			local fixed = Highlighter.normalize(source)
			box.Text = fixed
			if cursor > 0 then
				box.CursorPosition = #fixedBefore + 1
			end
			return -- This runs again
		end

		local old = previousText
		previousText = source
		text:set(source)
		paint()
		layout()

		if expected[source] then
			expected[source] = nil
			return
		end
		if inserted == "\n" and removed == "" then
			local picked = popup.Selected()
			local isWhole = suggestions
				and picked
				and string.sub(old, suggestions.From, at - 1) == (picked.Insert or picked.Label)
			if suggestions and not isWhole then
				-- Enter picks the suggestion, unless it is there already
				setText(old)
				box.CursorPosition = at
				accept()
				return
			elseif kit.IsCtrlDown() then
				setText(old)
				box.CursorPosition = at
				return -- Ctrl+Enter runs instead
			end
			-- Auto indent
			local _, _, lineStart = locate(source, at)
			local line = string.sub(source, lineStart, at - 1)
			local indentation = string.match(line, "^[ ]*")
			for _, pattern in OPENERS do
				if string.find(line, pattern) then
					indentation ..= INDENT
					break
				end
			end
			if indentation ~= "" then
				replace(at + 1, at + 1, indentation)
			end
			closePopup()
			return
		end

		-- Suggest while typing a word or erasing
		local typedWord = removed == "" and #inserted == 1 and string.find(inserted, "[%w_%.:\"'%[]")
		if typedWord or (suggestions and inserted == "" and #removed == 1) then
			suggest(false)
		else
			closePopup()
		end
	end
	scope:Connect(box:GetPropertyChangedSignal("Text"), onTextChanged)
	-- Arrow keys also move the caret, so this puts it back
	local navigatingTo = nil
	scope:Connect(box:GetPropertyChangedSignal("CursorPosition"), function()
		if navigatingTo then
			if box.CursorPosition == navigatingTo then
				navigatingTo = nil
			end
			return -- Don't close suggestions for this
		end
		if box.CursorPosition > 0 then
			lastCursor = box.CursorPosition
		end
		followCaret()
		-- This can run before the text handler if signals are deferred
		if suggestions and box.Text == previousText then
			local cursor = box.CursorPosition
			local word = string.sub(box.Text, suggestions.From, cursor - 1)
			if cursor < suggestions.From or string.find(word, "[^%w_]") then
				closePopup()
			end
		end
	end)
	scope:Connect(box.FocusLost, function()
		-- Clicking a suggestion loses focus before the click registers
		task.delay(0.4, function()
			if not box:IsFocused() and not scope:IsDestroyed() then
				closePopup()
			end
		end)
	end)

	local function toggleComment()
		local source = box.Text
		local cursor = box.CursorPosition
		local anchor = if box.SelectionStart > 0 then box.SelectionStart else cursor
		local first, last = math.min(anchor, cursor), math.max(anchor, cursor)
		local _, _, start = locate(source, first)
		local finish = string.find(source, "\n", last, true) or (#source + 1)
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
		replace(start, finish, changed)
	end

	scope:Connect(UserInputService.InputBegan, function(input)
		if input.UserInputType ~= Enum.UserInputType.Keyboard or options.ReadOnly or not box:IsFocused() then
			return
		end
		local key = input.KeyCode
		if suggestions and (key == Enum.KeyCode.Up or key == Enum.KeyCode.Down) then
			-- The box moves the caret too
			local cursor = box.CursorPosition
			navigatingTo = cursor
			popup.Move(if key == Enum.KeyCode.Up then -1 else 1)
			task.defer(function()
				box.CursorPosition = cursor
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
			local cursor = box.CursorPosition
			if cursor > 1 and string.sub(box.Text, cursor - 1, cursor - 1) == "\t" then
				replace(cursor - 1, cursor, "")
				cursor -= 1
				swallowTabUntil = 0
			end
			if suggestions then
				accept()
			else
				replace(cursor, cursor, INDENT)
			end
		elseif key == Enum.KeyCode.F5 then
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
				options.OnRun()
			elseif key == Enum.KeyCode.Slash then
				task.defer(function()
					local cursor = box.CursorPosition
					if string.sub(box.Text, cursor - 1, cursor - 1) == "/" then
						replace(cursor - 1, cursor, "")
					end
					toggleComment()
				end)
			end
		end
	end)

	scope:Add(text:observe(function(value)
		-- Another script was opened
		if box.Text ~= value then
			closePopup()
			expected[value] = true
			box.Text = value
		end
	end))
	previousText = box.Text
	paint()
	layout()
	drawDiagnostics()

	return {
		Container = container,
		Box = box,
		--- Moves the caret to a line and column and focuses the editor.
		GoTo = function(line: number, column: number?)
			line = math.clamp(line, 1, countLines(box.Text))
			local source = box.Text
			local position = 1
			for _ = 2, line do
				local newline = string.find(source, "\n", position, true)
				if not newline then
					break
				end
				position = newline + 1
			end
			box:CaptureFocus()
			box.CursorPosition = position + (column or 1) - 1
		end,
	}
end
