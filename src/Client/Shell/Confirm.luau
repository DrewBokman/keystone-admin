--!strict
--[[
	Shows the questions of Stores/Questions.luau.

	Enter agrees and Escape cancels. So does clicking outside, or B on a gamepad. The keyboard
	focus moves to the dialog while it is open. A dangerous question lands heavily.

	Every part has a height that is known, and the window is as high as all of them. With AutomaticSize it was far too high
	in Studio, with the buttons below its edge. Nothing in here may get its height from what is inside of it.
	The buttons have known widths as well. With AutomaticSize, a theme that draws light around one made it as wide as the
	whole row, which pushed the other one out of the window.
]]

local UserInputService = game:GetService("UserInputService")

local Button = require("@Client/Components/Button")
local Device = require("@Client/Core/Device")
local Each = require("@Client/Core/Each")
local Floating = require("./Floating")
local Icon = require("@Client/Components/Icon")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Questions = require("@Client/Stores/Questions")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextHeight = require("@Client/Core/TextHeight")
local TextWidth = require("@Client/Core/TextWidth")
local Theme = require("../Theme")

export type Options = { Layer: ScreenGui }

local WIDTH = 420
--- Enter is ignored for this long, so the key press that led here can't also agree.
local GUARD_SECONDS = 0.35
--- Side of the warning sign, in pixels.
local MARK = 28
--- How wide a button is at least and at most.
local LEAST_BUTTON, MOST_BUTTON = 72, 240

--- Takes the keyboard while the dialog is open. A focused text box is the only way to stop
--- Escape from also opening the Roblox menu, and keys from moving the character.
local function captureKeyboard(
	scope: Scope.Scope,
	parent: Instance,
	present: State.State<boolean>,
	tooEarly: () -> ()
)
	local openedAt = os.clock()
	local box: TextBox
	box = New(scope, "TextBox", {
		Name = "Keyboard",
		-- Outside the dialog, which clips it. Not even the caret should show.
		Position = UDim2.fromOffset(0, -40),
		Size = UDim2.fromOffset(1, 1),
		TextTransparency = 1,
		FontFace = Theme.font("Regular"),
		Selectable = false,
		Changed = {
			Text = function()
				box.Text = ""
			end,
		},
		On = {
			FocusLost = function(submitted: boolean, input: InputObject?)
				if not present:get() then
					return
				end
				if submitted and os.clock() - openedAt >= GUARD_SECONDS then
					Questions.Answer(true)
				elseif input and input.KeyCode == Enum.KeyCode.Escape then
					Questions.Answer(false)
				else
					-- Clicked somewhere in the dialog, or Enter came too early.
					if submitted then
						tooEarly()
					end
					scope:Add(task.defer(function()
						if present:get() then
							box:CaptureFocus()
						end
					end))
				end
			end,
		},
		Parent = parent,
	})
	box:CaptureFocus()
	scope:Add(present:onChange(function(isPresent)
		if not isPresent then
			box:ReleaseFocus()
		end
	end))
end

--- The size of something with a height that may change, and this part of the width around it.
local function getSize(scope: Scope.Scope, height: State.State<number>, across: number): State.State<UDim2>
	return State.computed(scope, { height }, function(tall)
		return UDim2.new(across, 0, 0, tall)
	end)
end

--- A button that is as wide as its text is known to be.
local function newButton(scope: Scope.Scope, options: Button.Options, height: State.State<number>): GuiObject
	--- Of the text, which can only be measured in the button: themes choose the font, and may write in capitals.
	local width = State.value(0)
	local given = options.Props or {} :: New.Properties
	given.Size = State.computed(
		scope,
		{ width, height, Theme.space(3.5) },
		function(wide: number, tall: number, space: UDim)
			return UDim2.fromOffset(math.clamp(wide + space.Offset * 2, LEAST_BUTTON, MOST_BUTTON), tall)
		end
	)
	options.Props = given
	local button = Button(scope, options)
	local label = button:FindFirstChildWhichIsA("TextLabel", true) or button
	scope:Add(TextWidth(scope, label):observe(function(wide)
		width:set(wide)
	end))
	return button
end

local function show(
	scope: Scope.Scope,
	layer: ScreenGui,
	question: Questions.Question,
	present: State.State<boolean>,
	onClosed: () -> ()
)
	local danger = question.Danger == true
	local compact = Device.Compact:get()
	local function answer(agreed: boolean): () -> ()
		return function()
			-- Another question may have taken its place.
			if present:get() then
				Questions.Answer(agreed)
			end
		end
	end

	local rowHeight = if compact then State.value(Theme.TOUCH_TARGET) else Theme.Control
	local function makeButton(options: Button.Options): GuiObject
		if not compact then
			return newButton(scope, options, rowHeight)
		end
		(options.Props :: New.Properties).Size = UDim2.new(0.5, -4, 0, Theme.TOUCH_TARGET)
		return Button(scope, options)
	end
	local cancel = makeButton({ Label = "Cancel", OnActivated = answer(false), Props = { LayoutOrder = 2 } })
	local buttons: { Instance } = {
		Shape.row(scope, 2, {
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
		}),
		cancel,
		makeButton({
			Label = question.ConfirmLabel or "Continue",
			Variant = if danger then "danger" else "primary",
			OnActivated = answer(true),
			Props = { LayoutOrder = 3 },
		}),
	}
	if not compact then
		table.insert(
			buttons,
			New(scope, "Frame", { Name = "Keys", LayoutOrder = 1, Size = getSize(scope, rowHeight, 0) }, {
				Shape.fill(scope),
				Shape.row(scope, 3),
				KeyHint(scope, {
					Key = State.computed(scope, { Device.Input }, function(input)
						return if input == "gamepad" then "B" else "Esc"
					end),
					Label = "Cancel",
				}) :: Instance,
			})
		)
	end

	local title = Label(scope, {
		Text = question.Title,
		Size = "Title",
		Font = "SemiBold",
		Wrapped = true,
		Props = { Name = "Title" },
	})
	local text = Label(scope, {
		Text = question.Text,
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Text" },
	})
	--- The parts from top to bottom, and how high each of them is.
	local parts: { { Part: GuiObject, Height: State.State<number> } } = {}
	local function add(part: GuiObject, height: State.State<number>)
		table.insert(parts, { Part = part, Height = height })
		part.LayoutOrder = #parts
	end
	--- A frame that is as high as its text is known to be, whatever Roblox makes of the label in it.
	local function addText(label: TextLabel)
		local height = TextHeight(scope, label)
		add(New(scope, "Frame", { Name = "Line", Size = getSize(scope, height, 1) }, { label }), height)
	end

	if danger then
		-- Draws itself while the dialog settles.
		local drawn = Motion.spring(scope, 0)
		drawn:To(1, { Speed = 10, Bounce = 0, Delay = 0.12 })
		local mark = New(scope, "Frame", { Name = "Mark", Size = UDim2.fromOffset(MARK, MARK) }, {
			Icon(scope, {
				Name = "Warning",
				Size = 24,
				Color = Theme.color("Danger"),
				Drawn = drawn.Value,
			}) :: Instance,
		})
		add(mark, State.value(MARK))
	end
	addText(title)
	addText(text)
	if question.Command then
		local command = Label(scope, {
			Text = question.Command,
			Size = "Small",
			Font = "Mono",
			Wrapped = true,
			Props = { Name = "Command" },
		})
		local height = State.computed(
			scope,
			{ TextHeight(scope, command), Theme.space(2.5) },
			function(tall, space: UDim)
				return tall + space.Offset * 2
			end
		)
		add(
			New(scope, "Frame", {
				Name = "CommandBox",
				Size = getSize(scope, height, 1),
				BackgroundColor3 = Theme.color("Raised"),
				BackgroundTransparency = 0,
			}, { Shape.corner(scope, "Control"), Shape.padding(scope, 2.5, 3), command }),
			height
		)
	end
	-- They stand at the bottom of their row, with some more space above them.
	local buttonsHeight = State.computed(scope, { rowHeight, Theme.space(3) }, function(tall, space: UDim)
		return tall + space.Offset
	end)
	add(
		New(scope, "Frame", { Name = "Buttons", Size = getSize(scope, buttonsHeight, 1) }, buttons),
		buttonsHeight
	)

	local above, below, gap = if compact then 2 else 5, if compact then 4 else 5, 2
	local sources: { State.State<any> } = { Theme.space(above), Theme.space(below), Theme.space(gap) }
	for _, entry in parts do
		table.insert(sources, entry.Height)
	end
	local height = State.computed(
		scope,
		sources,
		function(top: UDim, bottom: UDim, between: UDim, ...: number)
			local total = top.Offset + bottom.Offset + between.Offset * (#parts - 1)
			for _, tall in { ... } do
				total += tall
			end
			return total
		end
	)
	local column: Frame = New(scope, "Frame", { Name = "Column", Size = getSize(scope, height, 1) }, {
		Shape.padding(scope, above, 5, below),
		Shape.column(scope, gap),
	})
	for _, entry in parts do
		entry.Part.Parent = column
	end

	local window = Floating(scope, {
		Layer = layer,
		Name = "Confirm",
		Open = present,
		Width = WIDTH,
		Height = height,
		From = State.value(question.From),
		Modal = true,
		Preset = if danger then Motion.Heavy else Motion.Open,
		-- Comes down onto the screen instead of up to it.
		Scale = if danger then 1.14 else nil,
		Offset = Vector2.zero,
		BlurRank = 3,
		Focus = function(): GuiObject?
			return cancel
		end,
		OnDismiss = answer(false),
		OnClosed = onClosed,
	})
	column.Parent = window.Body
	window.DragFrom(title)
	if UserInputService.KeyboardEnabled and Device.Input:get() == "mouse" then
		captureKeyboard(scope, window.Body, present, window.Shake)
	end
end

return Theme.component("Confirm", function(scope: Scope.Scope, options: Options)
	local list = State.computed(scope, { Questions.Current }, function(current): { Questions.Question }
		return if current then { current } else {}
	end)
	Each(scope, list, function(question)
		return question
	end, function(entry)
		show(entry.Scope, options.Layer, entry.Item:get(), entry.Present, entry.Remove)
		return true
	end)
	return options.Layer
end)
