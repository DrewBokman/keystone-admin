--!strict
--[[
	A key of the keyboard. Pressing the field waits for the key that somebody presses next.

		KeyField(scope, {
			Value = key,                         -- a state with the name of an Enum.KeyCode
			Capturing = Windows.Capturing,       -- a state that is true while it waits
			OnChanged = function(name) key:set(name) end,
		})

	With Modifiers it also takes keys that are pressed together with Ctrl, Alt or Shift, and the value is written as in
	Shared/Automation/Hotkey.

	Whoever listens for keys has to leave them alone while Capturing is true. Escape stops waiting, and so does
	setting Capturing to false. With touch or a gamepad the name of the key is typed instead.
]]

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Hotkey = require(Client.Parent.Shared.Automation.Hotkey)
local Interaction = require(script.Parent.Interaction)
local Label = require(script.Parent.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local TextField = require(script.Parent.TextField)
local Theme = require(Client.Theme)

export type Options = {
	Value: State.State<string>,
	Capturing: State.State<boolean>,
	Modifiers: boolean?,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	Invalid: State.State<boolean>?,
	--- The name of a key, which may be one that can't be used.
	OnChanged: (name: string) -> (),
	Props: New.Properties?,
}

--- Longer than the name of any key.
local MAX_LENGTH = 20
local MAX_LENGTH_TOGETHER = 40

--- Keys that are only held while another is pressed, and what they are called.
local HELD: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.LeftControl] = "Ctrl",
	[Enum.KeyCode.RightControl] = "Ctrl",
	[Enum.KeyCode.LeftAlt] = "Alt",
	[Enum.KeyCode.RightAlt] = "Alt",
	[Enum.KeyCode.LeftShift] = "Shift",
	[Enum.KeyCode.RightShift] = "Shift",
}

--- What is printed on a key, with its name when that says more.
local function show(name: string): string
	if string.find(name, "+", 1, true) then
		return (string.gsub(name, "%+", " + "))
	elseif name == "" then
		return "Press to choose a key"
	end
	local key = Enum.KeyCode:FromName(name)
	local text = if key then UserInputService:GetStringForKeyCode(key) else ""
	return if text == "" or string.upper(text) == string.upper(name) then name else `{name}  {text}`
end

--- A key with everything that is held at the moment.
local function together(key: Enum.KeyCode): string
	local held: { [string]: boolean } = {}
	for code, name in HELD do
		held[name] = held[name] or UserInputService:IsKeyDown(code)
	end
	return Hotkey.Format({ Key = key.Name, Ctrl = held.Ctrl, Alt = held.Alt, Shift = held.Shift })
end

--- Fills the width it is given unless Props has a Size.
return Theme.component("KeyField", function(scope: Scope.Scope, options: Options): Frame
	local value, capturing = options.Value, options.Capturing
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local invalid = options.Invalid or State.value(false)
	--- Whether this is the one that waits. There can be several fields.
	local isWaiting = State.value(false)
	local root: Frame = New(scope, "Frame", {
		Name = "KeyField",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
	}, nil, options.Props)

	local listening = scope:Child()
	--- The same key press may still reach others, so they only listen again a moment later.
	local function stop()
		if isWaiting:get() then
			isWaiting:set(false)
			listening:Clear()
			task.delay(0, function()
				if not isWaiting:get() then
					capturing:set(false)
				end
			end)
		end
	end
	local function start()
		if capturing:get() then
			stop()
			return
		end
		isWaiting:set(true)
		capturing:set(true)
		listening:Connect(UserInputService.InputBegan, function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Keyboard then
				local key = input.KeyCode
				if options.Modifiers and HELD[key] then
					return
				end
				local name = if options.Modifiers then together(key) else key.Name
				stop()
				if key ~= Enum.KeyCode.Escape and key ~= Enum.KeyCode.None then
					options.OnChanged(name)
				end
			elseif string.match(input.UserInputType.Name, "^Gamepad%d") then
				-- Whoever took a gamepad meanwhile has no key to press.
				stop()
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
				-- A press on the field itself comes as Activated later, and starts it again.
				listening:Delay(0.2, stop)
			end
		end)
		listening:Connect(UserInputService.WindowFocusReleased, stop)
	end
	scope:Add(stop)
	-- Whoever has the state can end it, for example because the window closes.
	scope:Add(capturing:onChange(function(is)
		if not is then
			stop()
		end
	end))
	scope:Add(disabled:onChange(stop))

	local button: TextButton = New(scope, "TextButton", {
		Name = "Key",
		Size = UDim2.fromScale(1, 1),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = start },
		Parent = root,
	})
	local interaction = Interaction.watch(scope, button)
	local fill = State.computed(scope, {
		isWaiting,
		interaction.State,
		Theme.color("Selected"),
		Theme.color("Raised"),
		Theme.color("Hover"),
	}, function(waiting, state, selected, rest, hover): Color3
		return if waiting then selected elseif state == "rest" then rest else hover
	end)
	local line = State.computed(
		scope,
		{ isWaiting, invalid, Theme.color("Accent"), Theme.color("Danger"), Theme.color("Line") },
		function(waiting, wrong, accent, danger, rest): Color3
			return if waiting then accent elseif wrong then danger else rest
		end
	)
	New(scope, "Frame", {
		Name = "Face",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = button,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		Label(scope, {
			Text = State.computed(scope, { isWaiting, value }, function(waiting, name)
				return if waiting
					then (if options.Modifiers then "Press a key, with Ctrl if you like" else "Press a key")
					else show(tostring(name))
			end),
			Font = "Medium",
			Color = State.computed(
				scope,
				{ disabled, Theme.color("Text"), Theme.color("Faint") },
				function(off, normal, faint): Color3
					return if off then faint else normal
				end
			),
			Props = {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
			},
		}) :: Instance,
	})

	-- Without a keyboard.
	local text = State.value(tostring(value:get()))
	scope:Add(value:onChange(function(name)
		text:set(tostring(name))
	end))
	scope:Add(text:onChange(function(typed)
		if typed ~= value:get() then
			options.OnChanged(typed)
		end
	end))
	local field = TextField(scope, {
		Text = text,
		Placeholder = "Name of a key",
		MaxLength = if options.Modifiers then MAX_LENGTH_TOGETHER else MAX_LENGTH,
		Invalid = invalid,
		Props = { Parent = root },
	})
	scope:Add(State.computed(scope, { Device.Input, disabled }, function(input, off)
		return input ~= "mouse" and not off
	end):observe(function(isTyped)
		field.Root.Visible = isTyped
		button.Visible = not isTyped
	end))
	return root
end)
