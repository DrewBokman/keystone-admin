--!strict
--[[
	The line that is typed in: a text box with invisible text, and the same text drawn over it in
	colour, followed by the suggested rest of it.

	Roblox hides the caret of a text box together with its text, so the caret and the selection
	are drawn here too. The box is always as wide as its text and is scrolled in a frame. That way
	it never scrolls by itself, and a click lands on the character that is seen there.

	Edits are read at the end of the step in which they happen, when the text and the caret have
	both been updated.
]]

local RunService = game:GetService("RunService")

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Blink = require(Client.Parent.Shared.CodeEditor.Blink)
local Ink = require(script.Parent.Ink)
local Label = require(Client.Components.Label)
local Line = require(script.Parent.Line)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Content: State.State<Line.Content>,
	Completion: State.State<Autocomplete.Completion>,
	--- Shown after the text.
	Ghost: State.State<string?>,
	--- Text size token.
	Size: State.State<string>,
	Placeholder: string,
	--- For what has to be drawn to be measured. Not scaled, unlike the window.
	Layer: ScreenGui,
	--- Nothing is measured while this is false.
	Open: State.State<boolean>,
	OnEdit: (raw: string, caret: number) -> (),
	OnMoveCaret: (caret: number) -> (),
	OnFocusLost: (submitted: boolean, input: InputObject?) -> (),
	Props: New.Properties?,
}

export type Field = {
	Root: Frame,
	Box: TextBox,
	Focused: State.State<boolean>,
	--- Takes the keyboard. The caret stays where it was.
	Focus: () -> (),
	--- Reads the box now, for keys that act on what was typed just before.
	Read: () -> (),
	--- Keeps the caret where it belongs for a moment, whatever Roblox does to it because of a key that does something else.
	HoldCaret: () -> (),
	--- Ends that, because the player does something that may move it.
	FreeCaret: () -> (),
	--- Whether some text is selected.
	HasSelection: () -> boolean,
}

local CARET_WIDTH = 2
--- Space kept free behind the caret at the end of a long line.
local END_SPACE = 24
local CARET: Motion.Preset = { Speed = 70, Bounce = 0 }
--- Seconds after a key that filled something in, in which only that says where the caret is.
local HOLDS = 0.2

--- Trailing spaces count when something follows them.
local STOP = "."

return function(scope: Scope.Scope, options: Options): Field
	local content, completion = options.Content, options.Completion
	local focused = State.value(false)
	local ink = Ink(scope)

	local textSize = State.computed(scope, {
		options.Size,
		Theme.textSize("Body"),
		Theme.textSize("Title"),
	}, function(name, body, title)
		return if name == "Title" then title else body
	end)

	local ruler: TextLabel = New(scope, "TextLabel", {
		Name = "Ruler",
		Size = UDim2.fromOffset(10000, 100),
		Position = UDim2.fromOffset(0, -1000),
		TextTransparency = 1,
		TextSize = textSize,
		FontFace = Theme.font("Mono"),
		Visible = options.Open,
		Parent = options.Layer,
	})
	--- Known widths by text, since the same ones are needed several times for each change.
	local widths: { [string]: number } = {}
	local function measure(text: string): number
		local width = widths[text]
		if not width then
			ruler.Text = text
			width = ruler.TextBounds.X
			widths[text] = width
		end
		return width
	end
	--- Width of the text up to a byte.
	local function widthTo(byte: number): number
		return measure(string.sub(content:get().Text, 1, byte - 1) .. STOP) - measure(STOP)
	end

	local viewWidth = State.value(0)
	local textWidth = State.value(0)
	--- How much of the line is scrolled away to the left.
	local scroll = State.value(0)
	--- The caret as seen in the frame, so that it stands still while a long line moves under it.
	local caret = Motion.spring(scope, 0, CARET)
	local selection = State.value({ Start = 0, Finish = 0 })
	--- How far the caret has faded, and when it was last moved or something was typed.
	local faded = State.value(0)
	local lastMove = os.clock()

	local box: TextBox
	local place: () -> ()

	--- The box is about to be read.
	local reading = false
	--- What the caret does before that isn't the player's doing, and is undone.
	local held = false
	--- The same until then. Roblox puts its own caret back a moment after a key that filled something in.
	local heldUntil = 0
	local writing = false

	local function putCaret()
		if box:IsFocused() then
			box.CursorPosition = content:get().Cursor
		end
	end

	--- Shows the content, if it isn't what the box has.
	local write: () -> ()

	--- Takes over what happened to the box.
	local function read()
		reading = false
		local current = content:get()
		local raw, at = box.Text, box.CursorPosition
		if raw ~= current.Text and string.gsub(raw, "\t", "", 1) == current.Text then
			-- Only the Tab key itself was typed, after what it completes was filled in.
			write()
		elseif raw ~= current.Text then
			held = false
			options.OnEdit(raw, if at > 0 then at else #raw + 1)
		elseif held or os.clock() < heldUntil or not box:IsFocused() then
			held = false
			putCaret()
		elseif at > 0 then
			options.OnMoveCaret(at)
		end
		place()
	end
	local function readSoon()
		if not reading and not writing then
			reading = true
			task.defer(function()
				if reading and not scope:IsDestroyed() then
					read()
				end
			end)
		end
	end

	write = function()
		if box.Text ~= content:get().Text then
			writing = true
			box.Text = content:get().Text
			putCaret()
			writing = false
			-- Whatever the key that caused this does to the caret comes after it.
			held = true
			readSoon()
		end
	end

	local boxSize = State.computed(scope, { viewWidth, textWidth }, function(view, text)
		return UDim2.new(0, math.max(view, text + END_SPACE), 1, 0)
	end)
	box = New(scope, "TextBox", {
		Name = "Input",
		Size = boxSize,
		Text = content:get().Text,
		TextTransparency = 1,
		TextSize = textSize,
		FontFace = Theme.font("Mono"),
		-- The keyboard is in it already, and a gamepad has its own way to get there.
		Selectable = true,
		SelectionImageObject = Shape.selection(scope, "Chip"),
		On = {
			Focused = function()
				focused:set(true)
				held = true
				readSoon()
			end,
			FocusLost = function(submitted: boolean, input: InputObject?)
				if reading then
					read()
				end
				focused:set(false)
				options.OnFocusLost(submitted, input)
			end,
		},
		Changed = { Text = readSoon, CursorPosition = readSoon, SelectionStart = readSoon },
	})

	local lineHeight = State.computed(scope, { textSize }, function(size: number)
		return size + 4
	end)
	local canvas: Frame = New(scope, "Frame", {
		Name = "Canvas",
		Size = boxSize,
		Position = State.computed(scope, { scroll }, function(left)
			-- Half a caret further, so that the caret is between two characters.
			return UDim2.fromOffset(CARET_WIDTH / 2 - left, 0)
		end),
	}, {
		New(scope, "Frame", {
			Name = "Selection",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = State.computed(scope, { selection }, function(range)
				return UDim2.new(0, range.Start, 0.5, 0)
			end),
			Size = State.computed(scope, { selection, lineHeight }, function(range, height)
				return UDim2.fromOffset(range.Finish - range.Start, height)
			end),
			BackgroundColor3 = Theme.color("Selected"),
			BackgroundTransparency = 0,
			ZIndex = 1,
		}),
		New(scope, "TextLabel", {
			Name = "Ink",
			Size = UDim2.fromScale(1, 1),
			RichText = true,
			Text = ink.Text,
			TextSize = textSize,
			TextColor3 = Theme.color("SyntaxText"),
			FontFace = Theme.font("Mono"),
			ZIndex = 2,
		}),
		box,
	})
	box.ZIndex = 3
	local root: Frame
	root = New(scope, "Frame", {
		Name = "Line",
		ClipsDescendants = true,
		Changed = {
			AbsoluteSize = function()
				viewWidth:set(Measure.size(root).X)
			end,
		},
	}, {
		canvas,
		Label(scope, {
			Text = options.Placeholder,
			Size = "Body",
			Color = "Secondary",
			Props = {
				Name = "Placeholder",
				Size = UDim2.fromScale(1, 1),
				Position = UDim2.fromOffset(CARET_WIDTH * 2, 0),
				-- The row chosen with the arrow keys is shown there as well, before anything is typed.
				Visible = State.computed(
					scope,
					{ content, options.Ghost },
					function(current: Line.Content, ghost: string?)
						return current.Text == "" and (ghost or "") == ""
					end
				),
			},
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Caret",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = State.computed(scope, { caret.Value }, function(x)
				return UDim2.new(0, x, 0.5, 0)
			end),
			Size = State.computed(scope, { lineHeight }, function(height)
				return UDim2.fromOffset(CARET_WIDTH, height)
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = faded,
			Visible = focused,
			ZIndex = 3,
		}, { Shape.corner(scope, "Round") }),
	}, options.Props)

	local wasEmpty = true
	--- Moves the caret and the selection to where they are in the text, and scrolls to the caret.
	place = function()
		local view = viewWidth:get()
		if not options.Open:get() or view <= 0 then
			return
		end
		local current = content:get()
		local at = widthTo(current.Cursor)
		local total = widthTo(#current.Text + 1)
		textWidth:set(total)
		local left = scroll:get()
		if at - left > view - END_SPACE then
			left = at - view + END_SPACE
		elseif at < left then
			left = at
		end
		left = math.clamp(left, 0, math.max(0, total + END_SPACE - view))
		scroll:set(math.round(left))

		lastMove = os.clock()
		faded:set(0)
		local x = at - scroll:get()
		if wasEmpty then
			caret:Jump(x)
		else
			caret:To(x)
		end
		wasEmpty = current.Text == ""
		if wasEmpty then
			table.clear(widths)
		end

		local other = box.SelectionStart
		local isSelecting = other > 0 and other ~= current.Cursor and box:IsFocused()
		local from = if isSelecting then widthTo(other) else at
		selection:set({ Start = math.min(from, at), Finish = math.max(from, at) })
	end

	scope:Add(
		State.computed(
			scope,
			{ content, completion, options.Ghost },
			function(current: Line.Content, result: Autocomplete.Completion, ghost: string?)
				return { Content = current, Spans = result.Spans, Ghost = ghost }
			end
		):observe(function(shown)
			ink.Write(shown.Content.Text, shown.Spans, shown.Ghost, shown.Content.Completed)
			write()
			place()
		end)
	)
	scope:Add(viewWidth:onChange(place))
	--- Ends when the caret is the player's again.
	local holding = scope:Child()
	--- Only runs while there is a caret.
	local blinking = scope:Child()
	scope:Add(focused:observe(function(isFocused)
		blinking:Clear()
		if isFocused then
			lastMove = os.clock()
			faded:set(0)
			blinking:Connect(RunService.Heartbeat, function()
				faded:set(Blink.At(os.clock() - lastMove))
			end)
		end
	end))
	local function measureAgain()
		table.clear(widths)
		place()
	end
	for _, state in { textSize, Theme.font("Mono") } :: { any } do
		scope:Add(state:onChange(measureAgain))
	end
	-- The font may still have been loading when the text was measured.
	scope:Connect(ruler:GetPropertyChangedSignal("TextBounds"), function()
		local known = widths[ruler.Text]
		if known and known ~= ruler.TextBounds.X then
			measureAgain()
		end
	end)

	return {
		Root = root,
		Box = box,
		Focused = focused,
		Focus = function()
			box:CaptureFocus()
			putCaret()
		end,
		Read = function()
			if reading then
				read()
			end
		end,
		HoldCaret = function()
			held = true
			heldUntil = os.clock() + HOLDS
			readSoon()
			holding:Clear()
			holding:Add(task.delay(HOLDS, function()
				if not reading and box.CursorPosition ~= content:get().Cursor then
					putCaret()
				end
				-- The width of the new text may not have been known at once.
				measureAgain()
			end))
		end,
		FreeCaret = function()
			heldUntil = 0
			holding:Clear()
		end,
		HasSelection = function()
			local other = box.SelectionStart
			return other > 0 and other ~= box.CursorPosition
		end,
	}
end
