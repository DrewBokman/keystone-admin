--!strict
--[[
	A value between two others, chosen by dragging along a line.

		Slider(scope, {
			Label = "Zoom",
			Value = zoom,                 -- a state of the caller, which decides
			Min = 10, Max = 100, Step = 1,
			Usual = 70,                   -- a mark there, and a double click goes back to it
			Show = function(value) return `{value}°` end,
			OnChanged = function(value) zoom:set(value) end,
		})

	The whole of it can be pressed, so a finger finds it. With a gamepad left and right change it while it is selected.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Input = require(Client.Core.Input)
local Label = require(script.Parent.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Label: string,
	Value: State.State<number>,
	Min: number,
	Max: number,
	--- What values are rounded to. Defaults to a hundredth of the whole.
	Step: number?,
	--- Where it usually is.
	Usual: number?,
	Show: ((value: number) -> string)?,
	OnChanged: (value: number) -> (),
	Props: New.Properties?,
}

local LINE, KNOB = 4, 14
--- Pixels of the text above the line.
local TEXT = 16
--- Seconds between two presses that go back to the usual value.
local DOUBLE = 0.35
--- Steps of a gamepad in the whole line, and seconds between two while it is held.
local PAD_STEPS, PAD_SECONDS = 40, 0.08

local LEFT = { [Enum.KeyCode.DPadLeft] = true }
local RIGHT = { [Enum.KeyCode.DPadRight] = true }

--- Fills the width it is given unless Props has a Size.
return Theme.component("Slider", function(scope: Scope.Scope, options: Options): TextButton
	local min, max = options.Min, options.Max
	local step = options.Step or (max - min) / 100
	local isHeld = State.value(false)

	local function share(value: number): number
		return math.clamp((value - min) / (max - min), 0, 1)
	end
	local function choose(value: number)
		local rounded = math.clamp(math.round((value - min) / step) * step + min, min, max)
		rounded = math.round(rounded * 1000) / 1000
		if rounded ~= options.Value:get() then
			options.OnChanged(rounded)
		end
	end

	local at = State.computed(scope, { options.Value }, share)
	--- The part of the line that is lit starts at the usual value, so that one sees which way it went.
	local usual = if options.Usual then share(options.Usual) else 0
	local line: Frame = New(scope, "Frame", {
		Name = "Line",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, KNOB / 2, 0.5, TEXT / 2),
		Size = UDim2.new(1, -KNOB, 0, LINE),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "Frame", {
			Name = "Passed",
			Position = State.computed(scope, { at }, function(value: number)
				return UDim2.fromScale(math.min(value, usual), 0)
			end),
			Size = State.computed(scope, { at }, function(value: number)
				return UDim2.fromScale(math.abs(value - usual), 1)
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
		New(scope, "Frame", {
			Name = "Usual",
			Visible = usual > 0.01 and usual < 0.99,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(usual, 0.5),
			Size = UDim2.fromOffset(2, LINE + 6),
			BackgroundColor3 = Theme.color("Faint"),
			BackgroundTransparency = 0,
		}),
		New(scope, "Frame", {
			Name = "Knob",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(scope, { at }, function(value: number)
				return UDim2.fromScale(value, 0.5)
			end),
			Size = UDim2.fromOffset(KNOB, KNOB),
			BackgroundColor3 = Theme.color("Text"),
			BackgroundTransparency = 0,
			ZIndex = 3,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIStroke", { Color = Theme.color("Base"), Thickness = 2 }),
			New(scope, "UIScale", {
				Scale = Motion.follow(
					scope,
					State.computed(scope, { isHeld }, function(held)
						return if held then 1.3 else 1
					end),
					Motion.Pop
				),
			}),
		}),
	})

	local dragging = scope:Child()
	local pressedAt = -math.huge
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = options.Label,
		Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			InputBegan = function(input: InputObject)
				if not Input.isPrimary(input) then
					return
				end
				local left, width = line.AbsolutePosition.X, line.AbsoluteSize.X
				if width <= 0 then
					return
				end
				dragging:Clear()
				if options.Usual and os.clock() - pressedAt < DOUBLE then
					pressedAt = -math.huge
					choose(options.Usual)
					return
				end
				pressedAt = os.clock()
				local start = input.Position.X
				isHeld:set(true)
				choose(min + (start - left) / width * (max - min))
				Input.drag(dragging, input, {
					OnMove = function(delta)
						choose(min + (start + delta.X - left) / width * (max - min))
					end,
					OnEnd = function()
						isHeld:set(false)
					end,
				})
			end,
		},
	}, {
		Label(scope, {
			Text = options.Label,
			Size = "Tiny",
			Color = "Secondary",
			Props = {
				Name = "Title",
				Position = UDim2.fromOffset(KNOB / 2, 3),
				Size = UDim2.new(0.7, 0, 0, TEXT),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { options.Value }, function(value: number)
				return if options.Show then options.Show(value) else tostring(value)
			end),
			Size = "Tiny",
			Font = "Medium",
			Props = {
				Name = "Value",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -KNOB / 2, 0, 3),
				Size = UDim2.new(0.5, 0, 0, TEXT),
				TextXAlignment = Enum.TextXAlignment.Right,
			},
		}) :: Instance,
		line,
	}, options.Props)
	-- Left and right are for the value while it is selected.
	root.NextSelectionLeft, root.NextSelectionRight = root, root

	local repeating = scope:Child()
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		local way = if LEFT[input.KeyCode] then -1 elseif RIGHT[input.KeyCode] then 1 else 0
		if way == 0 or GuiService.SelectedObject ~= root then
			return
		end
		repeating:Clear()
		repeating:Add(task.spawn(function()
			while GuiService.SelectedObject == root do
				choose(options.Value:get() + way * math.max(step, (max - min) / PAD_STEPS))
				task.wait(PAD_SECONDS)
			end
		end))
	end)
	scope:Connect(UserInputService.InputEnded, function(input: InputObject)
		if LEFT[input.KeyCode] or RIGHT[input.KeyCode] then
			repeating:Clear()
		end
	end)
	-- The size of a phone can change under a finger.
	scope:Connect(line:GetPropertyChangedSignal("AbsoluteSize"), function()
		if Measure.size(line).X <= 0 then
			dragging:Clear()
			isHeld:set(false)
		end
	end)
	return root
end)
