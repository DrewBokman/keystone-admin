--!nonstrict
local UserInputService = game:GetService("UserInputService")

local Dex = script:FindFirstAncestor("main_NewDex") :: any
local Shared = (game:GetService("ReplicatedStorage") :: any).Keystone.Shared

local Caret = require(Shared.CodeEditor.Caret)
local Colors = require(script.Parent.Parent.Colors)
local CompletionPopup = require(Shared.CodeEditor.Popup)
local Corner = require(Dex.Components.Corner)
local Highlighter = require(Shared.Luau.Highlighter)
local Input = require(Dex.Core.Input)
local Kit = require(script.Parent.Parent.Kit)
local Label = require(Dex.Components.Label)
local Measure = require(Shared.CodeEditor.Measure)
local New = require(Dex.Core.New)
local Settings = require(Dex.Stores.Settings)
local State = require(Dex.Core.State)
local Text = require(Shared.CodeEditor.Text)
local Theme = require(Dex.Theme)

local BADGE_WIDTH = 56 -- Room for "Server" in bold, and a gap before the code

--[[
	options: Text (State), Placeholder (text or a State), OnSubmit, Complete(text, cursor, explicit)?, Overlay?,
		Diagnostics?, Badge?, OnMultiline(text)?, OnAccept(item)?, Props
	Badge is a State of { Text, Color } or nil: a word shown before the code, in a theme color.
	OnMultiline gets the field's code when several lines are pasted into it, and the field keeps what it had,
	since joining the lines could change what the code does. Without it, the lines are joined.
	Returns the frame, the TextBox and { IsSuggesting }
]]
return function(scope, options)
	local text = options.Text
	local diagnostics = options.Diagnostics or State.value({})
	local badge = options.Badge or State.value(nil)
	local settings = Settings.ScriptEditor
	local container = New(
		scope,
		"Frame",
		{ Name = "CodeField", BackgroundColor3 = Theme.color("Field"), BackgroundTransparency = 0 }
	)
	for property, value in options.Props or {} do
		(container :: any)[property] = value
	end
	Corner(scope, container, "Medium", "BorderSubtle")

	Label(scope, {
		Name = "Badge",
		Font = Theme.FontBold,
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(0, BADGE_WIDTH - 8, 1, 0),
		Text = State.computed(scope, { badge }, function(shown)
			return if shown then shown.Text else ""
		end),
		TextColor3 = State.computed(scope, { badge, Theme.Mode }, function(shown)
			return Theme.color(if shown then shown.Color else "TextMuted"):get()
		end),
		TextSize = Theme.Text.Small,
		Visible = State.computed(scope, { badge }, function(shown)
			return shown ~= nil
		end),
		Parent = container,
	})
	local scroller = New(scope, "ScrollingFrame", {
		Name = "Scroller",
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		Position = State.computed(scope, { badge }, function(shown)
			return UDim2.fromOffset(if shown then BADGE_WIDTH else 8, 0)
		end),
		ScrollBarThickness = 0,
		ScrollingDirection = Enum.ScrollingDirection.X,
		Size = State.computed(scope, { badge }, function(shown)
			return UDim2.new(1, if shown then -BADGE_WIDTH - 8 else -16, 1, 0)
		end),
		Parent = container,
	})
	local selectionLayer =
		New(scope, "Frame", { Name = "SelectionLayer", Size = UDim2.fromScale(1, 1), Parent = scroller })
	local underlines =
		New(scope, "Frame", { Name = "Underlines", Size = UDim2.fromScale(1, 1), Parent = scroller })
	local highlighted = New(scope, "TextLabel", {
		Name = "Highlighted",
		AutomaticSize = Enum.AutomaticSize.X,
		Font = Enum.Font.Code,
		RichText = true,
		Size = UDim2.fromScale(0, 1),
		TextColor3 = Theme.color("Text"),
		TextSize = Theme.Text.Body,
		Parent = scroller,
	})
	local box = New(scope, "TextBox", {
		Name = "Code",
		AutomaticSize = Enum.AutomaticSize.X,
		Font = Enum.Font.Code,
		PlaceholderColor3 = Theme.color("TextDisabled"),
		PlaceholderText = options.Placeholder,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Theme.color("Text"),
		TextSize = Theme.Text.Body,
		ZIndex = 2,
		Parent = scroller,
	})
	local caretLayer = New(
		scope,
		"Frame",
		{ Name = "CaretLayer", Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = scroller }
	)
	local update, drawDiagnostics -- Below
	local metrics = Measure.new(scope, Kit, options.Overlay or container, function()
		update()
		drawDiagnostics()
	end)

	local function widthBefore(position: number): number
		return metrics.Width(string.sub(text:get(), 1, position - 1))
	end

	-- The text is centered in the field
	local function lineTop(): number
		return math.floor((scroller.AbsoluteSize.Y - metrics.LineHeight) / 2)
	end
	Caret.new(scope, Kit, {
		Box = box,
		Below = selectionLayer,
		Above = caretLayer,
		CaretAt = function(position: number)
			return Vector2.new(widthBefore(position), lineTop())
		end,
		Rects = function(from: number, to: number)
			local x = widthBefore(from)
			return { { X = x, Y = lineTop(), Width = widthBefore(to) - x } }
		end,
		LineHeight = function()
			return metrics.LineHeight
		end,
	})

	-- The rest of the selected suggestion, shown faded after the caret: { At, Text }
	local ghost = nil
	function update()
		local colors = {}
		for _, kind in Colors.Code do
			colors[kind] = Theme.color(`Code{kind}`):get():ToHex()
		end
		local shownGhost = if ghost
			then { At = ghost.At, Text = ghost.Text, Color = Theme.color("TextMuted"):get():ToHex() }
			else nil
		highlighted.Text = Highlighter.format(text:get(), colors, shownGhost)
		-- The label shows the text. An empty box shows its placeholder, unless a suggestion is there instead.
		box.TextTransparency = if text:get() == "" and not ghost then 0 else 1
	end

	local markScope = scope:Child()
	function drawDiagnostics()
		markScope:Clear()
		local length = #text:get()
		for _, diagnostic in diagnostics:get() do
			local start = math.clamp(diagnostic.Start, 1, length + 1)
			local finish = math.clamp(diagnostic.Finish, start, math.max(start, length))
			local x = widthBefore(start)
			New(markScope, "Frame", {
				Name = "Underline",
				BackgroundColor3 = Theme.color(Colors.Severity[diagnostic.Severity] or "Info"),
				BackgroundTransparency = if diagnostic.Severity == "Info" then 0.5 else 0,
				Position = UDim2.new(0, x, 1, -6),
				Size = UDim2.fromOffset(math.max(metrics.CharWidth, widthBefore(finish + 1) - x), 2),
				Parent = underlines,
			})
		end
	end
	scope:Add(diagnostics:onChange(drawDiagnostics))
	scope:Add(Theme.Mode:onChange(drawDiagnostics))

	local suggestions = nil
	local lastCursor = 1
	-- Focusing might move the caret before it's put back here, which doesn't close the suggestions
	local restoringTo = nil

	--- Focuses the box with the caret at position
	local function refocus(position: number)
		restoringTo = position
		box:CaptureFocus()
		box.CursorPosition = position
		task.delay(0.1, function()
			-- In case it never moved
			if restoringTo == position then
				restoringTo = nil
			end
		end)
	end

	local accept
	local popup = options.Overlay
		and CompletionPopup(scope, Kit, options.Overlay, function(item)
			accept(item)
		end, function()
			-- A press on the list that didn't pick a suggestion, such as scrolling it, gives the focus back
			if suggestions and not box:IsFocused() and not scope:IsDestroyed() then
				refocus(lastCursor)
			end
		end)

	local function setGhost(shown)
		if ghost or shown then
			ghost = shown
			update()
		end
	end

	-- Shows the rest of the selected suggestion after the caret, if it starts with what's typed
	local function updateGhost()
		local item = suggestions and popup and popup.Selected()
		local cursor = box.CursorPosition
		if not item or not settings.InlineSuggestions or cursor < 1 then
			setGhost(nil)
			return
		end
		local from, insert = item.From or suggestions.From, item.Insert or item.Label
		local typed = string.sub(box.Text, from, cursor - 1)
		local continues = from <= cursor and #insert > #typed and string.sub(insert, 1, #typed) == typed
		setGhost(if continues then { At = cursor, Text = string.sub(insert, #typed + 1) } else nil)
	end

	local function closePopup()
		suggestions = nil
		if popup then
			popup.Hide()
		end
		setGhost(nil)
	end

	local function suggest(explicit: boolean?)
		if not popup or not options.Complete or not box:IsFocused() then
			return
		end
		local result = options.Complete(box.Text, box.CursorPosition, explicit)
		if not result or #result.Items == 0 then
			closePopup()
			return
		end
		suggestions = result
		local x = scroller.AbsolutePosition.X - scroller.CanvasPosition.X + widthBefore(result.From)
		popup.Show(
			result.Items,
			Vector2.new(x, container.AbsolutePosition.Y + container.AbsoluteSize.Y + 2),
			Vector2.new(x, container.AbsolutePosition.Y - 2)
		)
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

	accept = function(chosen)
		local current = suggestions
		local item = chosen or (popup and popup.Selected())
		closePopup()
		if not current or not item then
			return
		end
		local cursor = if box.CursorPosition > 0 then box.CursorPosition else lastCursor
		local source = box.Text
		local insert = item.Insert or item.Label
		local from = item.From or current.From
		-- Functions get their brackets, with the caret between them, unless they're already there
		local callable = item.Kind == "Function" or item.Kind == "Method"
		local brackets = callable
			and settings.AutoCloseBrackets
			and not item.Insert
			and string.sub(source, cursor, cursor) ~= "("
		setText(
			string.sub(source, 1, from - 1)
				.. insert
				.. (if brackets then "()" else "")
				.. string.sub(source, cursor)
		)
		if options.OnAccept then
			options.OnAccept(item)
		end
		local position = from + #insert + (if brackets then 1 else 0)
		if box:IsFocused() then
			box.CursorPosition = position
		else
			refocus(position)
		end
	end

	local previous = ""
	-- Ignore tabs typed before this time, the key was already handled
	local swallowTabUntil = 0
	-- Set when a line break that Enter typed picked a suggestion, so the Enter that follows doesn't run
	local enterAcceptedAt = 0
	scope:Connect(box:GetPropertyChangedSignal("Text"), function()
		-- Enter can type a line break before the field hears of the key. It's Enter, not a space: it picks
		-- the suggestion, or does nothing here and runs the code when the focus goes.
		local removed, inserted = Text.difference(previous, box.Text)
		if removed == "" and string.find(inserted, "^[\r\n]+$") then
			local cursor = box.CursorPosition
			setText(previous)
			if suggestions then
				enterAcceptedAt = os.clock()
				box.CursorPosition = math.max(1, cursor - #inserted)
				accept()
			elseif cursor > 0 then
				box.CursorPosition = math.max(1, cursor - #inserted)
			end
			return
		end
		if options.OnMultiline and string.find(box.Text, "[\r\n]") and box.Text ~= text:get() then
			-- Pasted lines. Joined into one, a comment would hide the code after it. A line break at either
			-- end of what was pasted is only joined.
			if string.find(string.match(inserted, "^%s*(.-)%s*$") or "", "[\r\n]") then
				local pasted = string.gsub(box.Text, "\r\n?", "\n")
				setText(previous)
				options.OnMultiline(pasted)
				return
			end
		end
		local line = string.gsub(box.Text, "[\r\n]+", " ")
		if string.find(line, "\t") then
			local cursor = box.CursorPosition
			local tab = string.find(line, "\t")
			local before = string.sub(line, 1, math.max(0, cursor - 1))
			if os.clock() < swallowTabUntil then
				swallowTabUntil = 0
				line = string.sub(line, 1, tab - 1) .. string.sub(line, tab + 1)
				if cursor > tab then
					before = string.sub(before, 1, tab - 1) .. string.sub(before, tab + 1)
				end
			end
			line = string.gsub(line, "\t", "    ")
			box.Text = line
			if cursor > 0 then
				box.CursorPosition = #string.gsub(before, "\t", "    ") + 1
			end
			return
		elseif line ~= box.Text then
			box.Text = line
			return
		end
		local old = previous
		previous = line
		text:set(line)
		if expected[line] then
			expected[line] = nil
			return
		end
		-- Suggest while typing a word or erasing, but not for what is pasted
		local isWord = removed == "" and Text.isWordTyped(inserted) and not Input.isCtrlDown()
		local waitsForCtrlSpace = not settings.SuggestWhileTyping and not suggestions
		if (isWord and not waitsForCtrlSpace) or (suggestions and #line == #old - 1) then
			suggest(false)
		else
			closePopup()
		end
	end)
	scope:Add(text:onChange(function(value)
		if box.Text ~= value then
			box.Text = value
		end
		ghost = nil -- Its place moved; suggesting puts it back
		update()
		drawDiagnostics()
	end))
	scope:Add(Theme.Mode:observe(update))
	scope:Connect(box:GetPropertyChangedSignal("CursorPosition"), function()
		if restoringTo then
			if box.CursorPosition ~= restoringTo then
				return
			end
			restoringTo = nil
		end
		if box.CursorPosition > 0 then
			lastCursor = box.CursorPosition
		end
		if box.CursorPosition > 0 and #box.Text > 0 then
			local x = widthBefore(box.CursorPosition)
			local left, width = scroller.CanvasPosition.X, scroller.AbsoluteWindowSize.X
			if x < left then
				scroller.CanvasPosition = Vector2.new(x, 0)
			elseif x > left + width - 4 then
				scroller.CanvasPosition = Vector2.new(x - width + 4, 0)
			end
		end
		-- This can run before the text handler if signals are deferred. Without focus there's no caret:
		-- pressing a suggestion takes the focus, and closing the list here would lose the click.
		if suggestions and box.CursorPosition > 0 and box.Text == previous then
			local word = string.sub(box.Text, suggestions.From, box.CursorPosition - 1)
			if box.CursorPosition < suggestions.From or string.find(word, "[^%w_]") then
				closePopup()
			end
		end
	end)
	scope:Connect(box.FocusLost, function(enterPressed)
		if enterPressed and os.clock() - enterAcceptedAt < 0.3 then
			-- This Enter already picked a suggestion
			enterAcceptedAt = 0
			refocus(lastCursor)
			return
		elseif enterPressed and suggestions then
			-- A suggestion that is the word already typed, as Ctrl+Space can show, would change nothing, so
			-- Enter runs the code instead
			local item = popup and popup.Selected()
			local cursor = if box.CursorPosition > 0 then box.CursorPosition else lastCursor
			local isTyped = item ~= nil
				and (item.Insert or item.Label)
					== string.sub(box.Text, item.From or suggestions.From, cursor - 1)
			if not isTyped then
				-- Enter picks the suggestion
				accept()
				return
			end
			closePopup()
			options.OnSubmit()
		elseif enterPressed then
			options.OnSubmit()
		end
		-- Pressing a suggestion takes the focus before the click registers, so wait while it's pressed
		task.delay(0.4, function()
			if not box:IsFocused() and not scope:IsDestroyed() and not (popup and popup.IsPressed()) then
				closePopup()
			end
		end)
	end)
	scope:Connect(UserInputService.InputBegan, function(input)
		if input.UserInputType ~= Enum.UserInputType.Keyboard or not box:IsFocused() then
			return
		end
		local key = input.KeyCode
		if suggestions and (key == Enum.KeyCode.Up or key == Enum.KeyCode.Down) then
			popup.Move(if key == Enum.KeyCode.Up then -1 else 1)
			updateGhost()
		elseif key == Enum.KeyCode.Escape then
			closePopup()
		elseif key == Enum.KeyCode.Tab and suggestions then
			-- The box might type a tab before or after this
			swallowTabUntil = os.clock() + 0.3
			local cursor = box.CursorPosition
			if cursor > 1 and string.sub(box.Text, cursor - 1, cursor - 1) == "\t" then
				setText(string.sub(box.Text, 1, cursor - 2) .. string.sub(box.Text, cursor))
				box.CursorPosition = cursor - 1
				swallowTabUntil = 0
			end
			accept()
		elseif key == Enum.KeyCode.Space and Input.isCtrlDown() then
			task.defer(function()
				local cursor = box.CursorPosition
				if string.sub(box.Text, cursor - 1, cursor - 1) == " " then
					setText(string.sub(box.Text, 1, cursor - 2) .. string.sub(box.Text, cursor))
					box.CursorPosition = cursor - 1
				end
				suggest(true)
			end)
		end
	end)

	return container, box, {
		IsSuggesting = function(): boolean
			return suggestions ~= nil
		end,
	}
end
