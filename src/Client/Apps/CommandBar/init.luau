--!strict
--[[
	The command bar: a line that is typed in and says back what it understood.

	From the line outwards there is what the line will do, the arguments of the command, and what
	can come next. With a mouse all of that is below the line. On touch screens the line sits
	right above the keyboard with the rest above it, and there are quick keys for what is tedious
	to type. A phone held sideways has the suggestions side by side.

	Before anything is typed the lines that the player pinned come first. Choosing one that is complete runs it, and Ctrl
	with a number does the same.

	Line.luau explains what the keys do. The line is only sent as text: the server reads it again.

	Running a line closes the bar at once, and a toast says what came of it. When a command failed,
	Up brings the line back, without the commands before it, which have already run. With Ctrl held
	the bar stays open for the next line, and a line that failed stays in it.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Choices = require(script.Choices)
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Edits = require(script.Edits)
local Field = require(script.Field)
local Floating = require(Client.Shell.Floating)
local Hints = require(script.Hints)
local Icon = require(Client.Components.Icon)
local IconButton = require(Client.Components.IconButton)
local Input = require(Client.Core.Input)
local Line = require(script.Line)
local Meaning = require(script.Meaning)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Questions = require(Client.Stores.Questions)
local QuickKeys = require(script.QuickKeys)
local Readback = require(script.Readback)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local Shortcuts = require(Client.Stores.Shortcuts)
local Signature = require(script.Signature)
local Spinner = require(Client.Components.Spinner)
local State = require(Client.Core.State)
local Suggestions = require(script.Suggestions)
local Theme = require(Client.Theme)
local Windows = require(Client.Stores.Windows)

export type Options = { Layer: ScreenGui }

local WIDTH = 640
--- Space around the window, which Floating keeps free as well.
local MARGIN = 8
--- A screen this low has no room for rows above a keyboard.
local LOW_SCREEN = 500
local TIGHT_ROOM = 260
local MAX_ROWS = 8
local READBACK_HEIGHT = 40
--- Seconds until a held arrow key moves on, and between two moves, which get faster after the first few.
local HOLD_SECONDS = 0.35
local SLOW_INTERVAL = 0.08
local FAST_INTERVAL = 0.04
local SLOW_MOVES = 10
local SIGNATURE_HEIGHT = 32
local HINTS_HEIGHT = 36
--- Under what the line says, when nothing else follows it.
local TAIL = 6
--- Part of a sideways phone's width that the quick keys take.
local KEYS_PART = 0.5

--- What unfolds moves like the window that grows for it.
local FOLD: Motion.Preset = { Speed = 28, Bounce = 0.2 }
local SWEEP_FRONT: Motion.Preset = { Speed = 26, Bounce = 0 }
local SWEEP_BACK: Motion.Preset = { Speed = 17, Bounce = 0 }
--- Past the end of the line, so that the light leaves it without slowing down.
local SWEEP_END = 1.4
--- An answer usually comes sooner than this, and a spinner would only flash.
local SPINNER_SECONDS = 0.25

--- Layers that can be used while the bar is open. A press anywhere else closes it.
local KEEPS_OPEN: { [string]: boolean } = {
	[Disguise.Get("KeystoneLauncher")] = true,
	[Disguise.Get("KeystoneToasts")] = true,
	[Disguise.Get("KeystoneConfirm")] = true,
}

--- Together with Ctrl they choose a pinned line while nothing is typed.
local PIN_KEYS = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
}

type Suggestion = Autocomplete.Suggestion

local function isControlDown(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
end

--- A light that runs along the line when it is sent, brightest in front.
local function createSweep(scope: Scope.Scope, parent: GuiObject): () -> ()
	local front, back = Motion.spring(scope, 0, SWEEP_FRONT), Motion.spring(scope, 0, SWEEP_BACK)
	local function follow(read: (from: number, to: number) -> any): any
		return State.computed(scope, { back.Value, front.Value }, function(from, to)
			return read(math.min(from, 1), math.min(to, 1))
		end)
	end
	New(scope, "Frame", {
		Name = "Sweep",
		Position = follow(function(from)
			return UDim2.fromScale(from, 0)
		end),
		Size = follow(function(from, to)
			return UDim2.fromScale(math.max(0, to - from), 1)
		end),
		BackgroundColor3 = Theme.color("Accent"),
		BackgroundTransparency = 0.5,
		Visible = follow(function(from, to)
			return to > from
		end),
		Parent = parent,
	}, {
		Shape.corner(scope, "Control"),
		New(scope, "UIGradient", { Transparency = NumberSequence.new(1, 0) }),
	})
	return function()
		for _, edge in { front, back } do
			edge:Jump(0)
			edge:To(SWEEP_END)
		end
	end
end

--- The mark in front of the line, which turns into a spinner when the server takes its time.
local function createMark(scope: Scope.Scope, running: State.State<boolean>, parent: Instance)
	local slow = State.value(false)
	local waiting = scope:Child()
	scope:Add(running:onChange(function(isRunning)
		waiting:Clear()
		slow:set(false)
		if isRunning then
			waiting:Delay(SPINNER_SECONDS, function()
				Spinner(waiting, { Side = 16, Props = { Parent = parent } })
				slow:set(true)
			end)
		end
	end))
	Icon(scope, {
		Name = "Prompt",
		Color = Theme.color("Accent"),
		Props = {
			Visible = State.computed(scope, { slow }, function(isSlow)
				return not isSlow
			end),
			Parent = parent,
		},
	})
end

return Theme.component("CommandBar", function(scope: Scope.Scope, options: Options)
	local layer, open = options.Layer, Windows.BarOpen
	local line = Line(scope, open)
	--- The line waits for the player to agree to it, or for the server while the bar stays open.
	local busy = State.value(false)
	local running = State.computed(scope, { busy, Questions.Current }, function(isBusy, question)
		return isBusy and question == nil
	end)

	------------------------------------------------------------------------------------- contents

	local meaning = State.computed(
		scope,
		{ line.Content, line.Completion, line.Tried, line.Failure, Session.Catalog },
		function(content: Line.Content, completion, tried, failure, catalog)
			return Meaning.Read({
				Text = content.Text,
				Completion = completion,
				Tried = tried,
				HasCommands = #catalog.Commands > 0,
				Failure = failure,
			})
		end
	)
	local suggestions = State.computed(scope, { line.Completion }, function(completion): { Suggestion }
		local list = completion.Suggestions
		return if list[1] and list[1].Kind == "hint" then {} else list
	end)
	local hasRows = State.computed(scope, { suggestions }, function(list: { Suggestion })
		return #list > 0
	end)
	--- The last ones there were, which stay while the list folds away.
	local shownSuggestions = State.value(suggestions:get())
	scope:Add(suggestions:onChange(function(list)
		if #list > 0 then
			shownSuggestions:set(list)
		end
	end))

	--------------------------------------------------------------------------------------- layout

	--- Whether the line is at the bottom, above the on-screen keyboard.
	local docked = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	--- Whether everything has to fit next to one another.
	local low = State.computed(scope, { docked, Device.Viewport }, function(isDocked, screen)
		return isDocked and screen.Y < LOW_SCREEN
	end)
	local layerSize = State.value(layer.AbsoluteSize)
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		layerSize:set(layer.AbsoluteSize)
	end)

	local fieldHeight = State.computed(
		scope,
		{ Theme.Control, docked, low },
		function(control, isDocked, isLow): number
			return control + (if isLow then 4 elseif isDocked then 10 else 24)
		end
	)
	--- Space between the line and the edges of the window.
	local inset = State.computed(scope, { docked, low }, function(isDocked, isLow): number
		return if isLow then 2 elseif isDocked then 5 else 8
	end)
	--- The rows of quick keys and key hints, where they aren't part of the line.
	local keysHeight = State.computed(
		scope,
		{ Device.Input, Theme.Control, low },
		function(input, control, isLow): number
			return if input == "mouse" or isLow then 0 else control + 8
		end
	)
	--- Height that the window can have.
	local room = State.computed(scope, { layerSize, Device.KeyboardHeight }, function(size, keyboard): number
		return size.Y - Device.coveredBy(keyboard, layer) - MARGIN * 2
	end)
	--- Whether there is only room for what matters most, as in a small window.
	local tight = State.computed(scope, { room, low }, function(height, isLow)
		return isLow or height < TIGHT_ROOM
	end)
	local hintsHeight = State.computed(scope, { docked, tight }, function(isDocked, isTight): number
		return if isDocked or isTight then 0 else HINTS_HEIGHT
	end)
	local readbackHeight = State.computed(scope, { low }, function(isLow): number
		return if isLow then READBACK_HEIGHT - 4 else READBACK_HEIGHT
	end)
	local readback = Readback(scope, {
		Meaning = meaning,
		UserId = (Players.LocalPlayer :: Player).UserId,
		RunLabel = State.computed(scope, { line.Content }, function(content: Line.Content)
			local count = Edits.Count(content.Text, Session.Catalog:get().Interface.Prefix, Session.FindArgs)
			return if count > 1 then `Run {count} commands` else "Run"
		end),
		MinHeight = readbackHeight,
	})
	local readbackTarget = State.computed(scope, { meaning, readback.Height }, function(said, height)
		return if said.Kind == "none" then 0 else height
	end)
	local signatureTarget = State.computed(scope, { line.Completion, tight }, function(completion, isTight)
		return if completion.ArgIndex and not isTight then SIGNATURE_HEIGHT else 0
	end)
	local rowHeight = State.computed(scope, { Theme.Control }, function(control)
		return control + 4
	end)

	local accept: (index: number) -> ()
	local list = Suggestions(scope, {
		Suggestions = shownSuggestions,
		Selected = line.Selected,
		CanComplete = State.computed(scope, { line.Offers }, function(offers: Line.Offers)
			return offers.Complete
		end),
		Upwards = docked,
		RowHeight = rowHeight,
		OnAccept = function(index)
			accept(index)
		end,
	})
	--- What everything but the suggestions takes.
	local fixedHeight = State.computed(
		scope,
		{ fieldHeight, readbackTarget, signatureTarget, keysHeight, hintsHeight },
		function(field, said, signature, keys, hints)
			return field + said + signature + keys + hints
		end
	)
	--- Height of the suggestions, also while they are folded away.
	local listHeight = State.computed(scope, {
		list.ContentHeight,
		rowHeight,
		fixedHeight,
		room,
		low,
	}, function(content, row, fixed, height, isLow): number
		if isLow then
			return Theme.TOUCH_TARGET
		end
		return math.clamp(height - fixed, row, math.max(row, math.min(content, (MAX_ROWS + 0.5) * row)))
	end)

	local tail = State.computed(
		scope,
		{ tight, readbackTarget, signatureTarget },
		function(isTight, said, signature): number
			return if not isTight and said + signature > 0 then TAIL else 0
		end
	)

	--- The topmost row, for a gamepad to start at.
	local function firstRow(): GuiObject?
		local first: GuiObject? = nil
		for _, row in list.Root:GetChildren() do
			if row:IsA("GuiButton") and row.Visible then
				if not first or row.AbsolutePosition.Y < first.AbsolutePosition.Y then
					first = row
				end
			end
		end
		return first
	end

	local window: Floating.Floating
	window = Floating(scope, {
		Layer = layer,
		Name = "CommandBar",
		Open = open,
		Width = State.computed(scope, { Device.Compact, layerSize }, function(compact, size): number
			return if compact then size.X else WIDTH
		end),
		Height = State.computed(
			scope,
			{ fixedHeight, listHeight, hasRows, tail },
			function(fixed, rows, any, rest)
				return fixed + (if any then rows else rest)
			end
		),
		Sheet = false,
		Place = function(available, size)
			local top = if docked:get() then available.Y - size.Y - MARGIN else available.Y * 0.1
			return Vector2.new((available.X - size.X) / 2, top)
		end,
		From = Windows.BarFrom,
		BlurRank = 2,
		Focus = firstRow,
		OnDismiss = Windows.CloseBar,
	})

	local readbackSpace = Motion.spring(scope, 0, FOLD)
	local signatureSpace = Motion.spring(scope, 0, FOLD)
	for target, space in { [readbackTarget] = readbackSpace, [signatureTarget] = signatureSpace } :: any do
		space:Jump(target:get())
		scope:Add(target:onChange(function(height)
			if open:get() then
				space:To(height)
			else
				space:Jump(height)
			end
		end))
	end

	--- Position of something at a distance from the edge where the line is.
	local function at(distance: State.State<number>): State.State<UDim2>
		return State.computed(scope, { distance, docked }, function(offset, isDocked)
			return if isDocked
				then UDim2.new(0, 0, 1, -math.round(offset))
				else UDim2.fromOffset(0, math.round(offset))
		end)
	end
	local anchor = State.computed(scope, { docked }, function(isDocked)
		return Vector2.new(0, if isDocked then 1 else 0)
	end)
	--- Something as wide as the window and with a height of its own.
	local function section(
		name: string,
		distance: State.State<number>,
		height: State.State<number>,
		children: { Instance }
	): Frame
		return New(scope, "Frame", {
			Name = name,
			AnchorPoint = anchor,
			Position = at(distance),
			Size = State.computed(scope, { height }, function(pixels)
				return UDim2.new(1, 0, 0, math.max(0, math.round(pixels)))
			end),
			ClipsDescendants = true,
			Visible = State.computed(scope, { height }, function(pixels)
				return pixels >= 0.5
			end),
			Parent = window.Body,
		}, children)
	end

	--- Distances from the edge: past the quick keys, the line, what it says, and the arguments.
	local lineStart = State.computed(scope, { docked, keysHeight }, function(isDocked, keys): number
		return if isDocked then keys else 0
	end)
	local lineEnd = State.computed(scope, { lineStart, fieldHeight }, function(start, height)
		return start + height
	end)
	local readbackEnd = State.computed(scope, { lineEnd, readbackSpace.Value }, function(start, height)
		return start + height
	end)
	local signatureEnd = State.computed(scope, { readbackEnd, signatureSpace.Value }, function(start, height)
		return start + height
	end)

	---------------------------------------------------------------------------------------- parts

	local run: (keepOpen: boolean) -> ()
	local enter: (keepOpen: boolean) -> ()
	local field: Field.Field
	local keys: QuickKeys.QuickKeys

	--- Takes the keyboard again after a press or key took it away. Not at once: on iOS that makes
	--- the on-screen keyboard close and open forever. A gamepad goes on with the rows instead, or
	--- the button that runs the line.
	local function focusSoon()
		task.defer(function()
			if not open:get() or Questions.Current:get() or scope:IsDestroyed() then
				return
			elseif Device.Input:get() == "gamepad" then
				GuiService.SelectedObject = if hasRows:get() then firstRow() else keys.Run
			else
				field.Focus()
			end
		end)
	end

	--- Runs the line when it was a pinned one that was chosen, and otherwise goes on with typing.
	accept = function(index: number)
		local suggestion = line.Completion:get().Suggestions[index]
		line.Accept(index)
		if suggestion and suggestion.Runs then
			enter(false)
		else
			focusSoon()
		end
	end

	enter = function(keepOpen: boolean)
		local result = line.Enter()
		if result == "run" then
			run(keepOpen)
		elseif result == "refused" then
			window.Shake()
		end
	end

	--- Whether the line can be pinned, which needs a command in it.
	local canPin = State.computed(scope, { line.Completion, Session.Catalog }, function(completion)
		return completion.Command ~= nil and Shortcuts.CanUse()
	end)
	local pinSpace = State.computed(scope, { canPin, Theme.Control }, function(can, side): number
		return if can then side else 0
	end)
	field = Field(scope, {
		Content = line.Content,
		Completion = line.Completion,
		Ghost = line.Ghost,
		Size = State.computed(scope, { Device.Compact }, function(compact)
			return if compact then "Body" else "Title"
		end),
		Placeholder = "Type a command",
		Layer = layer,
		Open = open,
		OnEdit = line.Edit,
		OnMoveCaret = line.MoveCaret,
		OnFocusLost = function(submitted, input)
			if not open:get() then
				return
			elseif submitted then
				enter(isControlDown())
				focusSoon()
			elseif input and input.KeyCode == Enum.KeyCode.Escape then
				Windows.CloseBar()
			elseif input and Input.isPrimary(input) then
				-- On something in the bar. A press outside closes it, which comes first.
				focusSoon()
			end
		end,
		Props = {
			Position = UDim2.fromOffset(38, 0),
			Size = State.computed(scope, { docked, pinSpace }, function(isDocked, pinned)
				return UDim2.new(1, -38 - pinned - (if isDocked then Theme.TOUCH_TARGET else 12), 1, 0)
			end),
		},
	})

	local isEmpty = State.computed(scope, { line.Content }, function(content: Line.Content)
		return content.Text == ""
	end)
	local isWrong = State.computed(scope, { meaning }, function(said: Meaning.Meaning)
		return said.Kind == "problem"
	end)
	local box: Frame = New(scope, "Frame", {
		Name = "Field",
		Position = State.computed(scope, { inset }, function(space)
			return UDim2.fromOffset(MARGIN, space)
		end),
		Size = State.computed(scope, { inset, low }, function(space, isLow)
			return UDim2.new(if isLow then 1 - KEYS_PART else 1, -MARGIN * 2, 1, -space * 2)
		end),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(
			scope,
			Motion.follow(
				scope,
				State.computed(
					scope,
					{ isWrong, Theme.color("Danger"), Theme.color("Line") },
					function(wrong, danger, rest): Color3
						return if wrong then danger else rest
					end
				),
				Motion.Hover
			)
		),
		IconButton(scope, {
			Icon = "Close",
			Label = "Clear",
			OnActivated = function()
				if isEmpty:get() then
					Windows.CloseBar()
				else
					line.Clear()
				end
			end,
			Props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				Visible = docked,
			},
		}) :: Instance,
	})
	local isPinned = State.computed(scope, { line.Content, Shortcuts.Pins }, function(content: Line.Content)
		return Shortcuts.FindPin(content.Text) ~= nil
	end)
	for _, pinned in { false, true } do
		local pin: TextButton
		pin = IconButton(scope, {
			Icon = if pinned then "Pinned" else "Pin",
			Label = if pinned then "Unpin" else "Pin",
			Color = if pinned then "Accent" else nil,
			LitColor = if pinned then "Accent" else nil,
			OnActivated = function()
				task.spawn(Shortcuts.TogglePin, line.Content:get().Text, Measure.center(pin))
				if Device.Input:get() ~= "gamepad" then
					focusSoon()
				end
			end,
			Props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = State.computed(scope, { docked, Theme.Control }, function(isDocked, side)
					return UDim2.new(1, if isDocked then -side else -4, 0.5, 0)
				end),
				Visible = State.computed(scope, { canPin, isPinned }, function(can, is)
					return can and is == pinned
				end),
				Parent = box,
			},
		}) :: TextButton
	end
	local sweep = createSweep(scope, box)
	field.Root.Parent = box
	createMark(
		scope,
		running,
		New(scope, "Frame", {
			Name = "Mark",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 12, 0.5, 0),
			Size = UDim2.fromOffset(16, 16),
			Parent = box,
		})
	)
	local lineSection = section("LineSection", lineStart, fieldHeight, { box })

	readback.Root.Size = UDim2.new(1, -MARGIN * 4, 1, 0)
	readback.Root.Position = UDim2.fromOffset(MARGIN * 2, 0)
	section("ReadbackSection", lineEnd, readbackSpace.Value, { readback.Root })
	section("SignatureSection", readbackEnd, signatureSpace.Value, {
		Signature(scope, {
			Completion = line.Completion,
			Props = {
				Position = UDim2.fromOffset(MARGIN, 0),
				Size = UDim2.new(1, -MARGIN * 3, 0, SIGNATURE_HEIGHT),
			},
		}) :: Instance,
	})

	--- Fills what the rest of the window leaves, except for the tail, and clips the list while that grows or shrinks.
	local rows: Frame = New(scope, "Frame", {
		Name = "Rows",
		AnchorPoint = anchor,
		Position = at(signatureEnd),
		Size = State.computed(
			scope,
			{ signatureEnd, docked, keysHeight, hintsHeight, hasRows, tail },
			function(used, isDocked, below, hints, any, rest)
				local taken = used + (if isDocked then 0 else below + hints) + (if any then 0 else rest)
				return UDim2.new(1, 0, 1, -math.round(taken))
			end
		),
		ClipsDescendants = true,
		Interactable = hasRows,
		Parent = window.Body,
	})
	local listSize = State.computed(scope, { listHeight }, function(height)
		return UDim2.new(1, 0, 0, height)
	end)
	local listPosition = State.computed(scope, { docked }, function(isDocked)
		return UDim2.fromScale(0, if isDocked then 1 else 0)
	end)
	local listArea = New(scope, "Frame", {
		Name = "ListArea",
		AnchorPoint = anchor,
		Position = listPosition,
		Size = listSize,
		Visible = State.computed(scope, { low }, function(isLow)
			return not isLow
		end),
		Parent = rows,
	})
	list.Root.Parent = listArea
	Choices(scope, {
		Suggestions = shownSuggestions,
		Selected = line.Selected,
		OnAccept = accept,
		Props = {
			AnchorPoint = anchor,
			Position = State.computed(scope, { listPosition }, function(position: UDim2)
				return position + UDim2.fromOffset(MARGIN, 0)
			end),
			Size = State.computed(scope, { listSize }, function(size: UDim2)
				return size - UDim2.fromOffset(MARGIN * 2, 0)
			end),
			Visible = low,
			Parent = rows,
		},
	})

	keys = QuickKeys(scope, {
		Line = line,
		CanRun = State.computed(scope, { isEmpty, busy }, function(empty, isBusy)
			return not empty and not isBusy
		end),
		OnRun = function()
			enter(false)
		end,
		OnPressed = function()
			-- A gamepad stays on the key.
			if Device.Input:get() ~= "gamepad" then
				focusSoon()
			end
		end,
	})
	local keysSection = New(scope, "Frame", {
		Name = "KeysSection",
		AnchorPoint = Vector2.new(0, 1),
		Position = State.computed(scope, { hintsHeight }, function(hints)
			return UDim2.new(0, 0, 1, -hints)
		end),
		Size = State.computed(scope, { keysHeight }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = State.computed(scope, { keysHeight }, function(height)
			return height > 0
		end),
		Parent = window.Body,
	})
	scope:Add(low:observe(function(isLow)
		keys.Root.Parent = if isLow then lineSection else keysSection
		keys.Root.Position = if isLow then UDim2.new(1 - KEYS_PART, 0, 0, 2) else UDim2.fromOffset(MARGIN, 0)
		keys.Root.Size = UDim2.new(
			if isLow then KEYS_PART else 1,
			if isLow then -MARGIN else -MARGIN * 2,
			0,
			Theme.TOUCH_TARGET
		)
	end))
	Hints(scope, {
		Line = line,
		HasRows = hasRows,
		Props = {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, HINTS_HEIGHT),
			Visible = State.computed(scope, { hintsHeight }, function(height)
				return height > 0
			end),
			Parent = window.Body,
		},
	})

	-------------------------------------------------------------------------------------- running

	--- Shows what the server answered. The bar may have been closed, opened again or changed
	--- meanwhile, or built again by the very command that was run, so this goes by the stores.
	local function finish(text: string, results: { any }, stayed: boolean, from: Vector2?)
		local last = results[#results]
		local prefix = Session.Catalog:get().Interface.Prefix
		local rest = if last.Ok then "" else Edits.Without(text, prefix, #results - 1, Session.FindArgs)
		local isSame = stayed and Windows.BarOpen:get() and Windows.BarText:get() == text
		if not isSame or (scope:IsDestroyed() and not last.Ok) then
			Runner.Report(results, from)
			line.Abandon(rest)
		elseif last.Ok then
			Runner.Report(results, from)
			Windows.BarText:set("")
		else
			Runner.Report(table.move(results, 1, #results - 1, 1, {}), from)
			line.Fail(last.Message or "That didn't work.", rest)
			window.Shake()
			focusSoon()
		end
	end

	run = function(keepOpen)
		if busy:get() then
			return
		end
		local text = line.Content:get().Text
		local from = Measure.center(window.Root)
		busy:set(true)
		task.spawn(function()
			local results = Runner.Send(text, from, nil, function()
				if not keepOpen then
					-- Another line can be run while the server still works on this one.
					busy:set(false)
					-- Shrinks to where the toast will come from.
					Windows.BarFrom:set(from)
					Windows.CloseBar()
				end
			end)
			if keepOpen or not results then
				busy:set(false)
			end
			if results and #results > 0 then
				finish(text, results, keepOpen, from)
			elseif keepOpen or not results then
				focusSoon()
			end
		end)
	end
	scope:Add(Questions.Current:onChange(function(question)
		if question then
			-- Its answer is a press, and an on-screen keyboard would only be in the way.
			field.Box:ReleaseFocus()
		end
	end))
	scope:Add(running:onChange(function(isRunning)
		if isRunning then
			sweep()
		end
	end))

	----------------------------------------------------------------------------------------- keys

	--- Accepts the suggested rest of the line when the caret is right in front of it.
	local function acceptGhost()
		local content = line.Content:get()
		if line.Ghost:get() and content.Cursor > #content.Text and not field.HasSelection() then
			line.Accept()
			field.HoldCaret()
		end
	end

	--- Ends when the held key is let go.
	local holding = scope:Child()

	--- Moves once, and on and on while the key stays down.
	local function move(key: Enum.KeyCode, step: number)
		line.Move(step)
		field.HoldCaret()
		holding:Add(task.delay(HOLD_SECONDS, function()
			local moves = 0
			while open:get() and field.Focused:get() and UserInputService:IsKeyDown(key) do
				line.Move(step, true)
				field.HoldCaret()
				moves += 1
				task.wait(if moves < SLOW_MOVES then SLOW_INTERVAL else FAST_INTERVAL)
			end
		end))
	end

	local keyHandlers: { [Enum.KeyCode]: () -> () } = {
		[Enum.KeyCode.Tab] = function()
			line.Accept()
			-- Studio moves the caret with this key.
			field.HoldCaret()
		end,
		[Enum.KeyCode.Up] = function()
			move(Enum.KeyCode.Up, -1)
		end,
		[Enum.KeyCode.Down] = function()
			move(Enum.KeyCode.Down, 1)
		end,
		[Enum.KeyCode.Right] = acceptGhost,
	}

	--- Whether a press at a place on the screen is meant for the bar or something that belongs
	--- to it.
	local function isOurs(position: Vector3): boolean
		local corner = window.Root.AbsolutePosition
		local inside = Vector2.new(position.X, position.Y) - corner
		local size = window.Root.AbsoluteSize
		if inside.X >= 0 and inside.Y >= 0 and inside.X <= size.X and inside.Y <= size.Y then
			return true
		end
		local playerGui = layer.Parent :: PlayerGui
		for _, object in playerGui:GetGuiObjectsAtPosition(position.X, position.Y) do
			local owner = object:FindFirstAncestorWhichIsA("LayerCollector")
			if owner and KEEPS_OPEN[owner.Name] then
				return true
			end
		end
		return false
	end

	scope:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Up or input.KeyCode == Enum.KeyCode.Down then
			holding:Clear()
		end
	end)
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		-- Any other key ends it as well, so that nothing moves under what is typed.
		holding:Clear()
		if not open:get() or Questions.Current:get() then
			return
		elseif Input.isPrimary(input) then
			field.FreeCaret()
			if not isOurs(input.Position) then
				Windows.CloseBar()
			end
		elseif field.Focused:get() then
			if input.KeyCode ~= Enum.KeyCode.Unknown then
				field.FreeCaret()
			end
			local handler, number = keyHandlers[input.KeyCode], table.find(PIN_KEYS, input.KeyCode)
			if handler then
				field.Read()
				handler()
			elseif number and isControlDown() and line.Content:get().Text == "" then
				local suggestion = line.Completion:get().Suggestions[number]
				if suggestion and suggestion.Kind == "pin" then
					accept(number)
				end
			end
		end
	end)

	local function opened()
		list.Cascade()
		-- With a gamepad the rows are used instead. The field would cover them with a keyboard.
		if Device.Input:get() ~= "gamepad" then
			field.Focus()
		end
	end
	scope:Add(open:onChange(function(isOpen)
		if isOpen then
			opened()
		else
			line.Abandon()
			field.Box:ReleaseFocus()
		end
	end))
	if open:get() then
		opened()
	end
	return window.Root
end)
