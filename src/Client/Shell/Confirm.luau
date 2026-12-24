--!strict
--[[
	Shows the questions of Stores/Questions.luau.

	Enter agrees and Escape cancels. So does clicking outside, or B on a gamepad. The keyboard
	focus moves to the dialog while it is open. A dangerous question lands heavily.
]]

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Button = require(Client.Components.Button)
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local Floating = require(script.Parent.Floating)
local Icon = require(Client.Components.Icon)
local KeyHint = require(Client.Components.KeyHint)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Questions = require(Client.Stores.Questions)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextHeight = require(Client.Core.TextHeight)
local Theme = require(Client.Theme)

export type Options = { Layer: ScreenGui }

local WIDTH = 420
--- Enter is ignored for this long, so the key press that led here can't also agree.
local GUARD_SECONDS = 0.35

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

local function show(
	scope: Scope.Scope,
	layer: ScreenGui,
	question: Questions.Question,
	present: State.State<boolean>,
	onClosed: () -> ()
)
	local danger = question.Danger == true
	local compact = Device.Compact:get()
	local height = State.value(0)
	local function answer(agreed: boolean): () -> ()
		return function()
			-- Another question may have taken its place.
			if present:get() then
				Questions.Answer(agreed)
			end
		end
	end

	local buttonSize = if compact then UDim2.new(0.5, -4, 0, Theme.TOUCH_TARGET) else nil
	local cancel = Button(scope, {
		Label = "Cancel",
		OnActivated = answer(false),
		Props = { LayoutOrder = 2, Size = buttonSize },
	})
	local buttons: { Instance } = {
		Shape.padding(scope, 3, 0, 0, 0),
		Shape.row(scope, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Right }),
		cancel,
		Button(scope, {
			Label = question.ConfirmLabel or "Continue",
			Variant = if danger then "danger" else "primary",
			OnActivated = answer(true),
			Props = { LayoutOrder = 3, Size = buttonSize },
		}),
	}
	if not compact then
		table.insert(
			buttons,
			New(scope, "Frame", { Name = "Keys", LayoutOrder = 1, Size = UDim2.fromScale(0, 1) }, {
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
		Props = { Name = "Title", LayoutOrder = 2 },
	})
	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				height:set(Measure.size(column).Y)
			end,
		},
	}, {
		Shape.padding(scope, if compact then 2 else 5, 5, if compact then 4 else 5),
		Shape.column(scope, 2),
		title,
		Label(scope, {
			Text = question.Text,
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Text", LayoutOrder = 3 },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Buttons",
			LayoutOrder = 5,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, buttons),
	})
	TextHeight(scope, title)
	TextHeight(scope, column:FindFirstChild("Text") :: TextLabel)
	if danger then
		-- Draws itself while the dialog settles.
		local drawn = Motion.spring(scope, 0)
		drawn:To(1, { Speed = 10, Bounce = 0, Delay = 0.12 })
		New(scope, "Frame", {
			Name = "Mark",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(28, 28),
			Parent = column,
		}, {
			Icon(scope, {
				Name = "Warning",
				Size = 24,
				Color = Theme.color("Danger"),
				Drawn = drawn.Value,
			}) :: Instance,
		})
	end
	if question.Command then
		Label(scope, {
			Text = question.Command,
			Size = "Small",
			Font = "Mono",
			Wrapped = true,
			Props = {
				Name = "Command",
				LayoutOrder = 4,
				BackgroundColor3 = Theme.color("Raised"),
				BackgroundTransparency = 0,
				Parent = column,
			},
		})
		local command = column:FindFirstChild("Command") :: TextLabel
		Shape.corner(scope, "Control").Parent = command
		Shape.padding(scope, 2.5, 3).Parent = command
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
