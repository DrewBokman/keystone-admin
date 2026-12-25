--!nocheck
--[[
	Keyboard, mouse and touch: UserInputService, ContextActionService, GuiService, Mouse, text boxes and
	the events of GUI objects. The World.input* functions are what the client object in Client.luau drives.
]]
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local Layout = require("../LayoutLoader")
local World = require("../World")

local Enum = Datatypes.Enum
local Vector3, Vector2, Rect = Datatypes.Vector3, Datatypes.Vector2, Datatypes.Rect
local throw = Context.throw
local read, store, fire = Instances.read, Instances.store, Instances.fire
local InputType, InputState = Enum.UserInputType, Enum.UserInputState

local TOPBAR_FREE_X = if Layout then Layout.TOPBAR_FREE_X else 164

local function inputOf(side)
	if not side.input then
		side.input = {
			mouse = Vector2.new(-1, -1),
			delta = Vector2.zero,
			keys = {},
			buttons = {},
			hovered = {},
			objects = {},
			actions = {},
			lastType = InputType.None,
		}
	end
	return side.input
end

local function service(world, name)
	return world:serviceRecord(name)
end

----------------------------------------------------------------------------------------- input objects

local function newInput(world, side, kind, state, keyCode, position, delta)
	return Instances.build(world, "InputObject", {
		UserInputType = kind,
		UserInputState = state,
		KeyCode = keyCode or Enum.KeyCode.None,
		Position = position or Vector3.zero,
		Delta = delta or Vector3.zero,
	}, nil, side)
end

--- The mouse keeps one object per input type, so scripts may compare them.
local function mouseInput(world, side, kind, state, z)
	local input = inputOf(side)
	local object = input.objects[kind]
	if not object then
		object = newInput(world, side, kind, state)
		input.objects[kind] = object
	end
	object.props.UserInputState = state
	object.props.Position = Vector3.new(input.mouse.X, input.mouse.Y, z or 0)
	object.props.Delta = Vector3.new(input.delta.X, input.delta.Y, 0)
	return object
end

Instances.define("methods", "InputObject", {
	IsModifierKeyDown = function(record, _, modifier)
		local keys = inputOf(record.side).keys
		local names = ({
			Shift = { "LeftShift", "RightShift" },
			Ctrl = { "LeftControl", "RightControl" },
			Alt = { "LeftAlt", "RightAlt" },
			Meta = { "LeftMeta", "RightMeta", "LeftSuper", "RightSuper" },
		})[modifier.Name]
		for _, name in names do
			if keys[Enum.KeyCode[name]] then
				return true
			end
		end
		return false
	end,
})

local function noteType(world, side, kind)
	local input = inputOf(side)
	if input.lastType ~= kind then
		input.lastType = kind
		fire(service(world, "UserInputService"), "LastInputTypeChanged", side, kind)
	end
	local preferred = if kind == InputType.Touch
		then Enum.PreferredInput.Touch
		elseif kind.Name:find("^Gamepad") then Enum.PreferredInput.Gamepad
		else Enum.PreferredInput.KeyboardAndMouse
	if world:preferredInput(side) ~= preferred then
		input.preferred = preferred
		Instances.notify(service(world, "UserInputService"), "PreferredInput", preferred, nil, side)
	end
end

local PLATFORM_INPUT = { desktop = "KeyboardAndMouse", touch = "Touch", gamepad = "Gamepad" }

function World:preferredInput(side)
	local platform = side.platform or self.options.platform or "desktop"
	return inputOf(side).preferred
		or Enum.PreferredInput[assert(PLATFORM_INPUT[platform], `unknown platform {platform}`)]
end

--------------------------------------------------------------------------------- ContextActionService

--- Offers an input to bound actions, highest priority first. Returns whether one took it.
local function runActions(world, side, kind, keyCode, state, object)
	local actions = table.clone(inputOf(side).actions)
	table.sort(actions, function(a, b)
		return if a.priority == b.priority then a.order > b.order else a.priority > b.priority
	end)
	for _, action in actions do
		if table.find(action.inputs, keyCode) or table.find(action.inputs, kind) then
			local result
			world.scheduler:spawn(side, function()
				result = action.handler(action.name, state, object.proxy)
			end)
			if result ~= Enum.ContextActionResult.Pass then
				return true
			end
		end
	end
	return false
end

local actionCount = 0
local function unbind(side, name)
	local actions = inputOf(side).actions
	for index = #actions, 1, -1 do
		if actions[index].name == name then
			table.remove(actions, index)
		end
	end
end
local function bind(side, name, handler, touchButton, priority, ...)
	if side.kind ~= "client" then
		throw("ContextActionService can only bind actions on the client")
	end
	local inputs = { ... }
	for index, item in inputs do
		if type(item) == "string" then
			inputs[index] = Enum.KeyCode[item]
		elseif typeof(item) ~= "EnumItem" then
			throw(`Unable to cast value to UserInputType or KeyCode (argument {index + 3})`)
		end
	end
	unbind(side, name)
	actionCount += 1
	table.insert(inputOf(side).actions, {
		name = name,
		handler = handler,
		touchButton = touchButton,
		priority = priority,
		inputs = inputs,
		order = actionCount,
	})
end
local function describe(action)
	return {
		createTouchButton = action.touchButton,
		inputTypes = table.clone(action.inputs),
		priorityLevel = action.priority,
		stackOrder = action.order,
		title = action.title or "",
		description = action.description or "",
		image = "",
	}
end
local function actionNamed(name)
	for _, action in inputOf(Context.side).actions do
		if action.name == name then
			return action
		end
	end
	return nil
end
Instances.define("methods", "ContextActionService", {
	BindAction = function(_, _, name, handler, touchButton, ...)
		bind(Context.side, name, handler, touchButton, 2000, ...)
	end,
	BindActionAtPriority = function(_, _, name, handler, touchButton, priority, ...)
		bind(Context.side, name, handler, touchButton, priority, ...)
	end,
	UnbindAction = function(_, _, name)
		unbind(Context.side, name)
	end,
	UnbindAllActions = function()
		table.clear(inputOf(Context.side).actions)
	end,
	GetBoundActionInfo = function(_, _, name)
		local action = actionNamed(name)
		return if action then describe(action) else {}
	end,
	GetAllBoundActionInfo = function()
		local result = {}
		for _, action in inputOf(Context.side).actions do
			result[action.name] = describe(action)
		end
		return result
	end,
	SetTitle = function(_, _, name, title)
		local action = actionNamed(name)
		if action then
			action.title = title
		end
	end,
	SetDescription = function(_, _, name, description)
		local action = actionNamed(name)
		if action then
			action.description = description
		end
	end,
	SetPosition = function(_, _, name, position)
		local action = actionNamed(name)
		if action then
			action.position = position
		end
	end,
	SetImage = function() end,
	GetButton = function()
		return nil
	end,
})

--- Presses or lets go of the button that BindAction made on a touch screen.
function World:inputActionButton(side, name, down)
	local action = Context.with(side, actionNamed, name)
	assert(side.platform == "touch", "only touch screens have buttons for actions")
	assert(action and action.touchButton, `there is no button for the action "{name}"`)
	local state = if down then InputState.Begin else InputState.End
	local object = newInput(self, side, InputType.Touch, state)
	self.scheduler:spawn(side, action.handler, name, state, object.proxy)
	self:flush()
	return action
end

------------------------------------------------------------------------------------------- text boxes

local function isTextBox(record)
	return record.class.name == "TextBox"
end

--- Changes a text box the way typing does: the caret follows.
local function editText(side, record, text, cursor)
	Context.with(side, function()
		record.editing = true
		store(record, "Text", text)
		record.editing = false
		store(record, "CursorPosition", cursor)
		store(record, "SelectionStart", -1)
	end)
end

--- Every place the caret can stand at in a text box, with x and y on the screen. See Layout.caretStops.
local function caretStops(world, side, record)
	return Context.with(side, function()
		world:ensureLayout(record)
		local corner, size = Instances.get(record, "AbsolutePosition"), Instances.get(record, "AbsoluteSize")
		local font = read(record, "FontFace")
		local wrapped, textSize = read(record, "TextWrapped"), read(record, "TextSize")
		local spec = {
			text = read(record, "Text"),
			family = font.Family,
			weight = font.Weight.Value,
			style = font.Style.Name,
			size = textSize,
			lineHeight = read(record, "LineHeight"),
			boxWidth = size.X,
			wrapWidth = if wrapped then size.X else nil,
		}
		local stops = Layout.caretStops(spec, read(record, "TextXAlignment").Name)
		local last = stops[#stops]
		local vertical = read(record, "TextYAlignment").Name
		local part = if vertical == "Center" then 0.5 elseif vertical == "Bottom" then 1 else 0
		local top = corner.Y + (size.Y - (last.y + last.height)) * part
		local moved = {}
		for index, stop in stops do
			moved[index] = {
				position = stop.position,
				line = stop.line,
				x = corner.X + stop.x,
				y = top + stop.y,
				height = stop.height,
			}
		end
		return moved
	end)
end

--- The place nearest to a point: on the line at its height, or the first or last one.
local function nearestStop(stops, point)
	local line = 1
	for _, stop in stops do
		if stop.y <= point.Y then
			line = stop.line
		end
	end
	local nearest
	for _, stop in stops do
		if
			stop.line == line and (not nearest or math.abs(stop.x - point.X) < math.abs(nearest.x - point.X))
		then
			nearest = stop
		end
	end
	return nearest
end

--- Puts the caret of the focused box somewhere. From is where a selection starts, or nil for none.
local function moveCaret(side, record, position, from)
	Context.with(side, function()
		store(record, "SelectionStart", if from and from ~= position then from else -1)
		store(record, "CursorPosition", position)
	end)
end

--- Where the character at a byte of a text box begins on the screen, as { Position, Height }, whether the text
--- is hidden or not.
function World:caretPlace(side, record, position)
	for _, stop in caretStops(self, side, record) do
		if stop.position == position then
			return { Position = Vector2.new(stop.x, stop.y), Height = stop.height }
		end
	end
	return throw(`no character of the text begins at byte {position}`)
end

--- Where Roblox itself draws the caret of a box: { Position, Height, HasSelection }, or nil when it draws none.
--- It draws the caret and the selection with the text, so neither shows for text that is hidden.
function World:drawnCaret(side, record)
	if inputOf(side).focus ~= record then
		return nil
	end
	local transparency, cursor, selection = Context.with(side, function()
		return read(record, "TextTransparency"),
			read(record, "CursorPosition"),
			read(record, "SelectionStart")
	end)
	if transparency >= 1 or cursor < 1 then
		return nil
	end
	local place = self:caretPlace(side, record, cursor)
	place.HasSelection = selection > 0 and selection ~= cursor
	return place
end

--- Tells scripts that the on-screen keyboard of a touch device came up or went away.
local function noteKeyboard(world, side, visible)
	if side.platform == "touch" then
		Instances.notify(
			service(world, "UserInputService"),
			"OnScreenKeyboardVisible",
			visible,
			not visible,
			side
		)
	end
end

--- Tells scripts that the on-screen keyboard has another size, because the device was turned.
function World:noteKeyboardSize(side)
	if side.platform == "touch" and inputOf(side).focus then
		local size = Vector2.new(side.viewport.X, math.floor(side.viewport.Y * 0.45))
		Instances.notify(service(self, "UserInputService"), "OnScreenKeyboardSize", size, nil, side)
	end
end

local function release(world, side, submitted, object)
	local input = inputOf(side)
	local record = input.focus
	if not record then
		return
	end
	input.focus = nil
	Context.with(side, function()
		store(record, "CursorPosition", -1)
		store(record, "SelectionStart", -1)
	end)
	noteKeyboard(world, side, false)
	fire(record, "FocusLost", side, submitted, if object then object.proxy else nil)
	fire(service(world, "UserInputService"), "TextBoxFocusReleased", side, record.proxy)
end

--- Focuses a box. The caret goes to a point on the screen, or to the end without one.
local function capture(world, side, record, point)
	local input = inputOf(side)
	if input.focus == record then
		return
	elseif not world:inGame(record) or not read(record, "TextEditable", side) then
		return
	end
	release(world, side, false, nil)
	input.focus = record
	Context.with(side, function()
		if read(record, "ClearTextOnFocus") then
			store(record, "Text", "")
		end
		store(record, "CursorPosition", #read(record, "Text") + 1)
	end)
	if point then
		moveCaret(side, record, nearestStop(caretStops(world, side, record), point).position)
	end
	noteKeyboard(world, side, true)
	fire(record, "Focused", side)
	fire(service(world, "UserInputService"), "TextBoxFocused", side, record.proxy)
end

local function focusSide(what)
	local side = Context.side
	if side.kind ~= "client" then
		throw(`TextBox:{what} can only be called from the client`)
	end
	return side
end
Instances.define("methods", "TextBox", {
	CaptureFocus = function(record, world)
		capture(world, focusSide("CaptureFocus"), record)
	end,
	ReleaseFocus = function(record, world, submitted)
		local side = focusSide("ReleaseFocus")
		if inputOf(side).focus == record then
			release(world, side, submitted or false, nil)
		end
	end,
	IsFocused = function(record, world)
		local side = Context.side
		if side.kind == "test" then
			for _, client in world.clients do
				if inputOf(client).focus == record then
					return true
				end
			end
			return false
		end
		return inputOf(side).focus == record
	end,
})
Instances.define("setters", "TextBox", {
	CursorPosition = function(record, value)
		store(record, "CursorPosition", math.clamp(value, -1, #read(record, "Text") + 1))
	end,
	Text = function(record, value)
		-- Single-line boxes cannot hold line breaks that were typed, but scripts can set them.
		store(record, "Text", value)
		if not record.editing and read(record, "CursorPosition") > #value + 1 then
			store(record, "CursorPosition", #value + 1)
		end
	end,
})
Instances.fires("TextBox.Focused TextBox.FocusLost")

--- Inserts typed text at the caret. Returns false when no text box has the focus.
function World:insertText(side, text)
	local record = inputOf(side).focus
	if not record then
		return false
	end
	local old = read(record, "Text", side)
	local cursor = read(record, "CursorPosition", side)
	local selection = read(record, "SelectionStart", side)
	local from, to = cursor, cursor
	if selection > 0 and selection ~= cursor then
		from, to = math.min(cursor, selection), math.max(cursor, selection)
	end
	from = math.clamp(from, 1, #old + 1)
	to = math.clamp(to, from, #old + 1)
	editText(side, record, old:sub(1, from - 1) .. text .. old:sub(to), from + #text)
	return true
end

local PRINTABLE = { Tab = "\t", Space = " " }
local SHIFTED = {
	["1"] = "!",
	["2"] = "@",
	["3"] = "#",
	["4"] = "$",
	["5"] = "%",
	["6"] = "^",
	["7"] = "&",
	["8"] = "*",
	["9"] = "(",
	["0"] = ")",
	["-"] = "_",
	["="] = "+",
	[";"] = ":",
	["'"] = '"',
	[","] = "<",
	["."] = ">",
	["/"] = "?",
	["\\"] = "|",
	["["] = "{",
	["]"] = "}",
	["`"] = "~",
}

local function isDown(side, ...)
	local keys = inputOf(side).keys
	for _, name in { ... } do
		if keys[Enum.KeyCode[name]] then
			return true
		end
	end
	return false
end

--- The character a key types on a US keyboard, or nil.
local function characterOf(side, keyCode)
	if PRINTABLE[keyCode.Name] then
		return PRINTABLE[keyCode.Name]
	elseif keyCode.Value <= 32 or keyCode.Value > 126 then
		return nil
	end
	local character = string.char(keyCode.Value)
	if isDown(side, "LeftShift", "RightShift") then
		return SHIFTED[character] or character:upper()
	end
	return character
end

--- What a key does inside the focused text box.
local function editKey(world, side, keyCode, object)
	local record = inputOf(side).focus
	local text = read(record, "Text", side)
	local cursor = read(record, "CursorPosition", side)
	local selection = read(record, "SelectionStart", side)
	local control =
		isDown(side, "LeftControl", "RightControl", "LeftMeta", "RightMeta", "LeftSuper", "RightSuper")
	local name = keyCode.Name
	--- Moves the caret, and with Shift the end of the selection.
	local function move(position)
		local from = if isDown(side, "LeftShift", "RightShift")
			then (if selection > 0 then selection else cursor)
			else nil
		moveCaret(side, record, position, from)
	end
	--- Moves to the line some lines below, or to the start or end of the text when there is none.
	local function moveLines(by)
		local stops = caretStops(world, side, record)
		local current
		for _, stop in stops do
			if stop.position == cursor then
				current = stop
			end
		end
		local line = current.line + by
		if line < 1 then
			move(1)
		elseif line > stops[#stops].line then
			move(#text + 1)
		else
			local nearest
			for _, stop in stops do
				local isNearer = not nearest or math.abs(stop.x - current.x) < math.abs(nearest.x - current.x)
				if stop.line == line and isNearer then
					nearest = stop
				end
			end
			move(nearest.position)
		end
	end
	if name == "Return" or name == "KeypadEnter" then
		if read(record, "MultiLine", side) then
			world:insertText(side, "\n")
		else
			release(world, side, true, object)
		end
	elseif name == "Escape" then
		release(world, side, false, object)
	elseif (name == "Backspace" or name == "Delete") and selection > 0 and selection ~= cursor then
		world:insertText(side, "")
	elseif name == "Backspace" then
		if cursor > 1 then
			local previous = utf8.offset(text, -1, cursor) or cursor - 1
			editText(side, record, text:sub(1, previous - 1) .. text:sub(cursor), previous)
		end
	elseif name == "Delete" then
		if cursor <= #text then
			local after = utf8.offset(text, 2, cursor) or #text + 1
			editText(side, record, text:sub(1, cursor - 1) .. text:sub(after), cursor)
		end
	elseif name == "Left" then
		move(if cursor > 1 then utf8.offset(text, -1, cursor) or cursor - 1 else 1)
	elseif name == "Right" then
		move(if cursor <= #text then utf8.offset(text, 2, cursor) or #text + 1 else cursor)
	elseif name == "Up" or name == "Down" then
		if read(record, "MultiLine", side) then
			moveLines(if name == "Up" then -1 else 1)
		end
	elseif name == "Home" then
		local before = string.match(string.sub(text, 1, cursor - 1), "[^\n]*$")
		move(cursor - #before)
	elseif name == "End" then
		move(cursor + #string.match(text, "^[^\n]*", cursor))
	elseif control and name == "A" then
		Context.with(side, function()
			store(record, "SelectionStart", 1)
			store(record, "CursorPosition", #text + 1)
		end)
	elseif not control then
		local character = characterOf(side, keyCode)
		if character then
			world:insertText(side, character)
		end
	end
end

--------------------------------------------------------------------------------------------- keyboard

--- Buttons of a gamepad are KeyCodes too, but come from another device.
local function deviceOf(keyCode)
	local name = keyCode.Name
	if name:find("^Button") or name:find("^DPad") or name:find("^Thumbstick") then
		return InputType.Gamepad1
	end
	return InputType.Keyboard
end

--- Presses a key. `processed` overrides the gameProcessedEvent argument.
function World:inputKeyDown(side, keyCode, processed)
	local input = inputOf(side)
	local device = deviceOf(keyCode)
	noteType(self, side, device)
	local object = newInput(self, side, device, InputState.Begin, keyCode)
	input.keys[keyCode] = object
	local focus = input.focus
	local sunk = focus ~= nil
	if not focus and not processed then
		sunk = runActions(self, side, device, keyCode, InputState.Begin, object)
		self:inputActionKey(side, keyCode, true)
	end
	local userInput = service(self, "UserInputService")
	fire(userInput, "InputBegan", side, object.proxy, if processed == nil then sunk else processed)
	if not sunk and (keyCode == Enum.KeyCode.Space or keyCode == Enum.KeyCode.ButtonA) then
		fire(userInput, "JumpRequest", side)
	end
	if focus then
		if input.focus == focus then
			editKey(self, side, keyCode, object)
		end
		self:flush()
		return
	end
	if input.mouseObject then
		local character = characterOf(side, keyCode)
		if character then
			fire(input.mouseObject, "KeyDown", side, character)
		end
	end
	self:flush()
	-- The character arrives after the key event. A text box that a handler just focused gets it too,
	-- which is why a command bar opened with ";" has to deal with a stray semicolon.
	if input.focus and self.typedKeyLeaks then
		local character = characterOf(side, keyCode)
		if character then
			self:insertText(side, character)
			self:flush()
		end
	end
end

--- What a key that is held down does again and again to the focused text box. Scripts get no event for it.
function World:inputKeyRepeat(side, keyCode)
	local input = inputOf(side)
	assert(input.focus and input.keys[keyCode], "inputKeyRepeat: the key isn't held in a text box")
	editKey(self, side, keyCode, input.keys[keyCode])
	self:flush()
end

--- A gamepad's A button presses what GuiService.SelectedObject points at.
local function pressSelected(world, side, object)
	local guiService = service(world, "GuiService")
	local selected = Context.with(side, function()
		return read(guiService, "SelectedObject")
	end)
	local record = if selected then Instances.record(selected) else nil
	if record and Api.isA(record.class, "GuiButton") then
		fire(record, "Activated", side, object.proxy, 1)
	end
end

function World:inputKeyUp(side, keyCode, processed)
	local input = inputOf(side)
	local object = input.keys[keyCode]
	if not object then
		return
	end
	input.keys[keyCode] = nil
	object.props.UserInputState = InputState.End
	local sunk = input.focus ~= nil
	if not sunk then
		sunk = runActions(self, side, deviceOf(keyCode), keyCode, InputState.End, object)
		self:inputActionKey(side, keyCode, false)
	end
	if not sunk and keyCode == Enum.KeyCode.ButtonA then
		pressSelected(self, side, object)
	end
	fire(
		service(self, "UserInputService"),
		"InputEnded",
		side,
		object.proxy,
		if processed == nil then sunk else processed
	)
	self:flush()
end

--- Moves a gamepad stick to a position between (-1, -1) and (1, 1), where up and right are positive.
function World:inputStick(side, keyCode, position)
	local input = inputOf(side)
	input.sticks = input.sticks or {}
	input.sticks[keyCode] = position
	noteType(self, side, InputType.Gamepad1)
	self:flush()
end

------------------------------------------------------------------------------------------------ mouse

local function isButton(record)
	return Api.isA(record.class, "GuiButton")
end

--- Whether an object keeps input from reaching what is behind it.
local function sinks(side, record)
	return Context.with(side, function()
		return isButton(record)
			or isTextBox(record)
			or read(record, "Active")
			or read(record, "InputSink") ~= Enum.InputSink.None
	end)
end

--- The objects that receive input at the mouse position, topmost first, and whether the last one sinks it.
local function receivers(world, side)
	local list = {}
	for _, record in world:objectsAt(side, inputOf(side).mouse) do
		table.insert(list, record)
		if sinks(side, record) then
			return list, true
		end
	end
	return list, false
end

local function setGuiState(record, state)
	if record.guiState ~= state then
		local old = record.guiState
		record.guiState = state
		Instances.notify(record, "GuiState", state, old)
	end
end

--- Moves the mouse, with everything that hovering causes.
function World:inputMove(side, point)
	local input = inputOf(side)
	if input.buttons[InputType.Touch] then
		-- A finger that moves is the same touch, and nothing is hovered.
		input.delta = point - input.mouse
		input.mouse = point
		local touch = mouseInput(self, side, InputType.Touch, InputState.Change)
		local _, sunk = receivers(self, side)
		fire(service(self, "UserInputService"), "InputChanged", side, touch.proxy, sunk)
		fire(service(self, "UserInputService"), "TouchMoved", side, touch.proxy, sunk)
		self:flush()
		return
	end
	noteType(self, side, InputType.MouseMovement)
	input.delta = point - input.mouse
	input.frameDelta = (input.frameDelta or Vector2.zero) + input.delta
	input.mouse = point
	local over = self:objectsAt(side, point)
	for _, record in input.hovered do
		if not table.find(over, record) and not record.destroyed then
			fire(record, "MouseLeave", side, point.X, point.Y)
			fire(
				record,
				"InputEnded",
				side,
				mouseInput(self, side, InputType.MouseMovement, InputState.End).proxy
			)
			setGuiState(record, Enum.GuiState.Idle)
		end
	end
	local object = mouseInput(self, side, InputType.MouseMovement, InputState.Change)
	for _, record in over do
		if not table.find(input.hovered, record) then
			fire(record, "MouseEnter", side, point.X, point.Y)
			fire(record, "InputBegan", side, object.proxy)
			if isButton(record) then
				setGuiState(record, Enum.GuiState.Hover)
			end
		end
		fire(record, "MouseMoved", side, point.X, point.Y)
		fire(record, "InputChanged", side, object.proxy)
	end
	input.hovered = over
	local selecting = input.selecting
	if selecting and input.focus == selecting.record then
		local stop = nearestStop(caretStops(self, side, selecting.record), point)
		moveCaret(side, selecting.record, stop.position, selecting.from)
	end
	local _, sunk = receivers(self, side)
	fire(service(self, "UserInputService"), "InputChanged", side, object.proxy, sunk)
	if input.mouseObject then
		fire(input.mouseObject, "Move", side)
	end
	self:flush()
end

local BUTTONS = {
	Left = { InputType.MouseButton1, "MouseButton1", "Button1" },
	Right = { InputType.MouseButton2, "MouseButton2", "Button2" },
	Touch = { InputType.Touch, "MouseButton1", "Button1" },
}

--- Presses a mouse button, or puts a finger down, at the current position.
--- Returns the button that takes the press, and everything that received it.
function World:inputPress(side, which)
	local input = inputOf(side)
	local kind, prefix, mouseName = table.unpack(BUTTONS[which])
	noteType(self, side, kind)
	local list, sunk = receivers(self, side)
	local target = list[#list]
	local object = mouseInput(self, side, kind, InputState.Begin)
	input.buttons[kind] = object
	input.pressed = nil

	if input.focus and target ~= input.focus then
		release(self, side, false, object)
	end
	for _, record in list do
		fire(record, "InputBegan", side, object.proxy)
	end
	if sunk and Context.with(side, read, target, "Interactable") then
		if isButton(target) then
			input.pressed = target
			setGuiState(target, Enum.GuiState.Press)
			fire(target, `{prefix}Down`, side, input.mouse.X, input.mouse.Y)
		elseif isTextBox(target) and which ~= "Right" then
			if input.focus == target then
				moveCaret(side, target, nearestStop(caretStops(self, side, target), input.mouse).position)
			else
				capture(self, side, target, input.mouse)
			end
			if which == "Left" and input.focus == target then
				input.selecting = { record = target, from = read(target, "CursorPosition", side) }
			end
		end
	end
	if not sunk then
		sunk = runActions(self, side, kind, Enum.KeyCode.None, InputState.Begin, object)
	end
	local userInput = service(self, "UserInputService")
	fire(userInput, "InputBegan", side, object.proxy, sunk)
	if which == "Touch" then
		fire(userInput, "TouchStarted", side, object.proxy, sunk)
	end
	if input.mouseObject and not sunk then
		fire(input.mouseObject, `{mouseName}Down`, side)
	end
	self:flush()
	return input.pressed, list
end

function World:inputRelease(side, which)
	local input = inputOf(side)
	local kind, prefix, mouseName = table.unpack(BUTTONS[which])
	local object = input.buttons[kind]
	if not object then
		return
	end
	input.buttons[kind] = nil
	input.selecting = nil
	object = mouseInput(self, side, kind, InputState.End)
	local list, sunk = receivers(self, side)
	for _, record in list do
		fire(record, "InputEnded", side, object.proxy)
	end
	local pressed = input.pressed
	input.pressed = nil
	if pressed and not pressed.destroyed then
		local over = list[#list] == pressed
		setGuiState(pressed, if over and which ~= "Touch" then Enum.GuiState.Hover else Enum.GuiState.Idle)
		if over then
			fire(pressed, `{prefix}Up`, side, input.mouse.X, input.mouse.Y)
			fire(pressed, `{prefix}Click`, side)
			if which == "Right" then
				fire(pressed, "SecondaryActivated", side, object.proxy)
			else
				fire(pressed, "Activated", side, object.proxy, 1)
			end
		end
	end
	if not sunk then
		sunk = runActions(self, side, kind, Enum.KeyCode.None, InputState.End, object)
	end
	local userInput = service(self, "UserInputService")
	fire(userInput, "InputEnded", side, object.proxy, sunk)
	if which == "Touch" then
		fire(userInput, "TouchEnded", side, object.proxy, sunk)
		fire(userInput, "TouchTap", side, { input.mouse }, sunk)
	end
	if input.mouseObject and not sunk then
		fire(input.mouseObject, `{mouseName}Up`, side)
	end
	self:flush()
end

-- How far one notch of the wheel scrolls.
local WHEEL_STEP = 100

--- Turns the mouse wheel. Positive steps scroll up.
function World:inputWheel(side, steps)
	noteType(self, side, InputType.MouseWheel)
	local direction = math.sign(steps)
	for _ = 1, math.abs(steps) do
		local object = mouseInput(self, side, InputType.MouseWheel, InputState.Change, direction)
		local list, sunk = receivers(self, side)
		for _, record in list do
			fire(record, "InputChanged", side, object.proxy)
			fire(record, if direction > 0 then "MouseWheelForward" else "MouseWheelBackward", side, 0, 0)
		end
		for _, record in self:objectsAt(side, inputOf(side).mouse) do
			if
				record.class.name == "ScrollingFrame" and Context.with(side, read, record, "ScrollingEnabled")
			then
				sunk = true
				Context.with(side, function()
					local canvas = Instances.get(record, "AbsoluteCanvasSize")
					local window = Instances.get(record, "AbsoluteWindowSize")
					local position = read(record, "CanvasPosition")
					local y =
						math.clamp(position.Y - direction * WHEEL_STEP, 0, math.max(0, canvas.Y - window.Y))
					store(record, "CanvasPosition", Vector2.new(position.X, y))
				end)
				break
			end
		end
		fire(service(self, "UserInputService"), "InputChanged", side, object.proxy, sunk)
		self:flush()
	end
end

Instances.fires([[
	GuiObject.MouseEnter GuiObject.MouseLeave GuiObject.MouseMoved GuiObject.InputBegan GuiObject.InputChanged
	GuiObject.InputEnded GuiObject.MouseWheelForward GuiObject.MouseWheelBackward
	GuiButton.Activated GuiButton.SecondaryActivated GuiButton.MouseButton1Click GuiButton.MouseButton1Down
	GuiButton.MouseButton1Up GuiButton.MouseButton2Click GuiButton.MouseButton2Down GuiButton.MouseButton2Up
	UserInputService.InputBegan UserInputService.InputChanged UserInputService.InputEnded
	UserInputService.TouchStarted UserInputService.TouchMoved UserInputService.TouchEnded UserInputService.TouchTap
	UserInputService.JumpRequest UserInputService.LastInputTypeChanged UserInputService.TextBoxFocused UserInputService.TextBoxFocusReleased
	Mouse.Button1Down Mouse.Button1Up Mouse.Button2Down Mouse.Button2Up Mouse.KeyDown Mouse.Move
	ClickDetector.MouseClick ClickDetector.RightMouseClick
]])

------------------------------------------------------------------------------------- UserInputService

local function platformIs(...)
	local names = { ... }
	return function(_, world)
		local side = Context.side
		return side.kind == "client"
			and table.find(names, side.platform or world.options.platform or "desktop") ~= nil
	end
end

Instances.define("getters", "UserInputService", {
	KeyboardEnabled = platformIs("desktop"),
	MouseEnabled = platformIs("desktop"),
	TouchEnabled = platformIs("touch"),
	GamepadEnabled = platformIs("gamepad"),
	GyroscopeEnabled = platformIs("touch"),
	AccelerometerEnabled = platformIs("touch"),
	--- Set hasHeadset of a client's side for one with a headset.
	VREnabled = function()
		return Context.side.hasHeadset == true
	end,
	PreferredInput = function(_, world)
		return world:preferredInput(Context.side)
	end,
	OnScreenKeyboardVisible = function()
		local side = Context.side
		return side.kind == "client" and side.platform == "touch" and inputOf(side).focus ~= nil
	end,
	OnScreenKeyboardPosition = function(_, world)
		local view = Context.side.viewport or world.viewport
		return Vector2.new(0, view.Y - math.floor(view.Y * 0.45))
	end,
	OnScreenKeyboardSize = function(_, world)
		local view = Context.side.viewport or world.viewport
		return Vector2.new(view.X, math.floor(view.Y * 0.45))
	end,
})
local function isGamepadKey(keyCode)
	return keyCode.Name:find("^Button") ~= nil or keyCode.Name:find("^DPad") ~= nil
end
Instances.define("methods", "UserInputService", {
	IsKeyDown = function(_, _, keyCode)
		return not isGamepadKey(keyCode) and inputOf(Context.side).keys[keyCode] ~= nil
	end,
	GetKeysPressed = function()
		local list = {}
		for _, object in inputOf(Context.side).keys do
			table.insert(list, object.proxy)
		end
		return list
	end,
	IsMouseButtonPressed = function(_, _, button)
		return inputOf(Context.side).buttons[button] ~= nil
	end,
	GetMouseButtonsPressed = function()
		local list = {}
		for _, object in inputOf(Context.side).buttons do
			table.insert(list, object.proxy)
		end
		return list
	end,
	GetMouseLocation = function(_, world)
		-- Measured from the top of the window, unlike InputObject.Position.
		return inputOf(Context.side).mouse + Vector2.new(0, world.topbar)
	end,
	-- The movement since the last frame, and only while the pointer is locked.
	GetMouseDelta = function(record)
		local locked = read(record, "MouseBehavior") ~= Enum.MouseBehavior.Default
		return if locked then inputOf(Context.side).frameDelta or Vector2.zero else Vector2.zero
	end,
	GetFocusedTextBox = function()
		local focus = inputOf(Context.side).focus
		return if focus then focus.proxy else nil
	end,
	GetLastInputType = function()
		return inputOf(Context.side).lastType
	end,
	GetStringForKeyCode = function(_, _, keyCode)
		if keyCode.Value > 32 and keyCode.Value <= 126 then
			return string.char(keyCode.Value):upper()
		end
		return if keyCode.Name == "Space" then " " else ""
	end,
	GetImageForKeyCode = function()
		return ""
	end,
	GetConnectedGamepads = function(_, world)
		return if platformIs("gamepad")(nil, world) then { InputType.Gamepad1 } else {}
	end,
	GetGamepadConnected = function(_, world, gamepad)
		return gamepad == InputType.Gamepad1 and platformIs("gamepad")(nil, world)
	end,
	IsGamepadButtonDown = function(_, _, gamepad, keyCode)
		return gamepad == InputType.Gamepad1
			and isGamepadKey(keyCode)
			and inputOf(Context.side).keys[keyCode] ~= nil
	end,
	GetGamepadState = function(_, world, gamepad)
		local list = {}
		if gamepad == InputType.Gamepad1 then
			local side = Context.side
			for keyCode, position in inputOf(side).sticks or {} do
				local place = Vector3.new(position.X, position.Y, 0)
				local object = newInput(world, side, InputType.Gamepad1, InputState.Change, keyCode, place)
				table.insert(list, object.proxy)
			end
		end
		return list
	end,
})

Instances.define("getters", "VRService", {
	--- Set hasHeadset of a client's side for one with a headset.
	VREnabled = function()
		return Context.side.hasHeadset == true
	end,
})

------------------------------------------------------------------------------------------- GuiService

Instances.define("methods", "GuiService", {
	GetGuiInset = function(_, world)
		return Vector2.new(0, world.topbar), Vector2.zero
	end,
	IsTenFootInterface = function()
		return false
	end,
	GetEmotesMenuOpen = function()
		return false
	end,
	SetEmotesMenuOpen = function() end,
	GetInspectMenuEnabled = function(record)
		return record.inspectEnabled ~= false
	end,
	SetInspectMenuEnabled = function(record, _, enabled)
		record.inspectEnabled = enabled
	end,
	InspectPlayerFromUserId = function() end,
	CloseInspectMenu = function() end,
	Select = function(record, _, parent)
		-- Picks the first selectable object below the given one.
		local found
		Instances.descend(Instances.record(parent), function(child)
			if not found and Api.isA(child.class, "GuiObject") and read(child, "Selectable") then
				found = child
			end
		end)
		if found then
			store(record, "SelectedObject", found.proxy)
		end
	end,
})
Instances.define("getters", "GuiService", {
	TopbarInset = function(_, world)
		local view = Context.side.viewport or world.viewport
		return Rect.new(TOPBAR_FREE_X, 0, view.X, world.topbar)
	end,
	IsWindows = function()
		return true
	end,
	MenuIsOpen = function()
		return false
	end,
	IsModalDialog = function()
		return false
	end,
	PreferredTransparency = function(record)
		-- 1 means that the player did not ask for less transparency.
		local overlay = record.overlays and record.overlays[Context.side]
		return if overlay and overlay.PreferredTransparency then overlay.PreferredTransparency else 1
	end,
	PreferredTextSize = function(record)
		local overlay = record.overlays and record.overlays[Context.side]
		return if overlay and overlay.PreferredTextSize
			then overlay.PreferredTextSize
			else Enum.PreferredTextSize.Medium
	end,
	ReducedMotionEnabled = function(record)
		local overlay = record.overlays and record.overlays[Context.side]
		return overlay ~= nil and overlay.ReducedMotionEnabled == true
	end,
	ViewportDisplaySize = function(_, world)
		local view = Context.side.viewport or world.viewport
		return if view.X < 900 then Enum.DisplaySize.Small else Enum.DisplaySize.Medium
	end,
})
Instances.fires("GuiService.MenuOpened GuiService.MenuClosed")

--- Another window comes to the front of this client's, or this one is back.
function World:focusWindow(client, isFocused)
	local name = if isFocused then "WindowFocused" else "WindowFocusReleased"
	fire(service(self, "UserInputService"), name, client.side)
	self:flush()
end

Instances.fires("UserInputService.WindowFocused UserInputService.WindowFocusReleased")

----------------------------------------------------------------------------------------------- Mouse

--- The PlayerMouse of a client.
function World:mouseOf(side)
	local input = inputOf(side)
	if not input.mouseObject then
		input.mouseObject = Instances.create(self, "PlayerMouse", side)
	end
	return input.mouseObject.proxy
end

local function cast(record, world)
	local side = record.side
	return Context.with(side, function()
		local camera = Instances.record(world:service("Workspace").CurrentCamera)
		local mouse = inputOf(side).mouse
		local ray = camera.proxy:ScreenPointToRay(mouse.X, mouse.Y)
		local params = Datatypes.RaycastParams.new()
		local ignore = {}
		local character = read(side.player, "Character")
		table.insert(ignore, character)
		table.insert(ignore, read(record, "TargetFilter"))
		params.FilterDescendantsInstances = ignore
		return ray, world:service("Workspace"):Raycast(ray.Origin, ray.Direction * 1000, params)
	end)
end
Instances.define("getters", "Mouse", {
	X = function(record)
		return math.floor(inputOf(record.side).mouse.X)
	end,
	Y = function(record)
		return math.floor(inputOf(record.side).mouse.Y)
	end,
	ViewSizeX = function(record)
		return record.side.viewport.X
	end,
	ViewSizeY = function(record, world)
		return record.side.viewport.Y - world.topbar
	end,
	UnitRay = function(record, world)
		return (cast(record, world))
	end,
	Origin = function(record, world)
		return Datatypes.CFrame.new(cast(record, world).Origin)
	end,
	Hit = function(record, world)
		local ray, result = cast(record, world)
		return Datatypes.CFrame.new(if result then result.Position else ray.Origin + ray.Direction * 1000)
	end,
	Target = function(record, world)
		local _, result = cast(record, world)
		return if result then result.Instance else nil
	end,
})

--- Clicks a part's ClickDetector as a player.
function World:clickDetector(player, detector)
	fire(Instances.record(detector), "MouseClick", nil, player)
	self:flush()
	return self
end

World.extend({
	setup = function(world)
		-- Whether the key that made a script focus a text box also types into it, as it can in Roblox.
		world.typedKeyLeaks = world.options.typedKeyLeaks ~= false
	end,
	step = {
		finish = function(world)
			for _, side in world.clients do
				inputOf(side).frameDelta = nil
			end
		end,
	},
	destroyed = function(world, record)
		for _, side in world.clients do
			if side.input and side.input.focus == record then
				side.input.focus = nil
			end
		end
	end,
})

World.inputOf = function(_, side)
	return inputOf(side)
end

return nil
