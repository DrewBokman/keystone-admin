--!nocheck
--[[
	The client object that tests work with: world:bootClient(player).

	Everything here acts like the person at the keyboard. Positions are those of AbsolutePosition, where
	(0, 0) is below the topbar. All input runs its handlers before returning, up to their first yield;
	use world:step or world:run to let time pass.
]]
local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Instances = require("./Instances")
local Sandbox = require("./Sandbox")
local Snapshot = require("./Snapshot")
local World = require("./World")

local Vector2 = Datatypes.Vector2

local Client = {}
Client.__index = Client

--- Starts the client scripts of a player. options.platform is "desktop", "touch" or "gamepad".
function World:bootClient(player, options)
	local record = assert(Instances.record(player), "bootClient: expected a Player")
	local side = assert(self:clientOf(record), "bootClient: the player is not in the game")
	assert(not side.running, "bootClient: this client is already running")
	options = options or {}
	side.platform = options.platform or self.options.platform or "desktop"
	side.viewport = options.viewport or side.viewport
	side.running = {}
	side.bootedAt = self.scheduler.now
	local client = setmetatable({
		world = self,
		side = side,
		player = player,
		-- Chat window: { text, prefix, metadata, channel, system }.
		chat = side.chat,
		bubbles = side.bubbles,
		-- StarterGui:SetCore("SendNotification") calls.
		notifications = side.notifications,
		core = side.core,
		coreGui = side.coreGui,
	}, Client)
	self:startScripts(side, self.gameRecord)
	self:flush()
	return client
end

--- The globals of this client's scripts. require, Instance.new and task belong to the client,
--- but to read properties as the client does, use client:run.
function Client:env()
	return Sandbox.globals(self.world, self.side)
end

--- The PlayerGui.
function Client:gui()
	return self.side.playerGui.proxy
end

--- Runs a function as this client, stepping the world until it returns.
function Client:run(callback, ...)
	return self.world:awaitAs(self.side, callback, ...)
end

--- Requires a module in this client's module cache, so the test sees the same table as its scripts.
function Client:require(module)
	return self:run(function()
		return Sandbox.require(self.side, module, nil)
	end)
end

--- Runs source text as a client script would, stepping the world until it returns.
function Client:execute(source, ...)
	return self:run(Sandbox.load(self.world, self.side, source), ...)
end

--- Sets a property for this client only, even when scripts could not:
--- client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
function Client:set(instance, name, value)
	Context.with(self.side, Instances.store, Instances.record(instance), name, value)
	self.world:flush()
	return self
end

--- The Transform that a bone had when the last picture was drawn. With options.resetsPoses it is gone again when
--- a step is over. Joints are taken over later in a frame, so theirs can be read as they are.
function Client:getDrawn(bone)
	return (self.world.drawn[self.side] or {})[Instances.record(bone)] or bone.Transform
end

--- Changes the size of the window.
function Client:resize(viewport)
	local world, side = self.world, self.side
	side.viewport = viewport
	for collector in world.collectors do
		collector.layoutDirty = true
	end
	if side.camera then
		Instances.notify(side.camera, "ViewportSize", viewport, nil, side)
	end
	world:noteKeyboardSize(side)
	world:flush()
	return self
end

local function describe(record)
	return `{record.class.name} "{Instances.fullName(record)}"`
end

--- The visible part of a GUI object, or an explanation why there is none.
local function visibleRect(self, record)
	local world, side = self.world, self.side
	return Context.with(side, function()
		if record.destroyed or not world:inGame(record) then
			return nil, "it is not in the game"
		end
		world:ensureLayout(record)
		if not record.measured then
			return nil, "it is not in an enabled ScreenGui"
		end
		local position, size = record.measured.AbsolutePosition, record.measured.AbsoluteSize
		local low, high = position, position + size
		local current = record
		while current and current.class.name ~= "PlayerGui" do
			if current.class.members.Visible and not Instances.read(current, "Visible") then
				return nil, `{describe(current)} is not visible`
			elseif current.class.name == "ScreenGui" and not Instances.read(current, "Enabled") then
				return nil, `{describe(current)} is not enabled`
			elseif current ~= record and current.class.members.ClipsDescendants then
				if Instances.read(current, "ClipsDescendants") and current.measured then
					local corner = current.measured.AbsolutePosition
					low = low:Max(corner)
					high = high:Min(corner + current.measured.AbsoluteSize)
				end
			end
			current = current.parent
		end
		if not current then
			return nil, "it is not in the PlayerGui"
		end
		local inset = world.topbar
		low = low:Max(Vector2.new(0, -inset))
		high = high:Min(Vector2.new(side.viewport.X, side.viewport.Y - inset))
		if high.X - low.X < 1 or high.Y - low.Y < 1 then
			return nil,
				`it has no visible area (position {position}, size {size}); it may be clipped or off screen`
		end
		return { low = low, high = high }, nil
	end)
end

local function pointOf(self, target)
	if Datatypes.typeof(target) == "Vector2" then
		return target
	end
	local record = assert(Instances.record(target), "expected a GuiObject or Vector2")
	local rect, reason = visibleRect(self, record)
	if not rect then
		error(`cannot point at {describe(record)}: {reason}`, 3)
	end
	return ((rect.low + rect.high) / 2):Floor()
end

--- Whether any part of the object is visible on the screen.
function Client:isVisible(guiObject): boolean
	return visibleRect(self, Instances.record(guiObject)) ~= nil
end

--- Moves the mouse to a GUI object or point. Without an argument it leaves the window.
function Client:hover(target)
	local point = if target then pointOf(self, target) else Vector2.new(-1, -1000)
	self.world:inputMove(self.side, point)
	return self
end

--- Clicks a GUI object or point. Raises when the click would hit something else, unless options.force
--- is set. options.button is "Left" (default) or "Right"; on touch clients this is a tap.
function Client:click(target, options)
	options = options or {}
	local world, side = self.world, self.side
	local which = options.button or if side.platform == "touch" then "Touch" else "Left"
	local record = Instances.record(target)
	if options.force and record then
		-- Skips geometry: the press goes straight to the button.
		local input = world:inputOf(side)
		local objects = world.objectsAt
		world.objectsAt = function()
			return { record }
		end
		input.hovered = {}
		world:inputPress(side, which)
		world:inputRelease(side, which)
		world.objectsAt = objects
		return self
	end
	local point = pointOf(self, target)
	if which == "Touch" then
		world:inputOf(side).mouse = point
	else
		self:hover(point)
		-- Hovering may have moved things.
		point = pointOf(self, target)
		world:inputMove(side, point)
	end
	if record then
		local top = world:objectsAt(side, point)
		local position = table.find(top, record)
		for index, other in top do
			if index >= (position or math.huge) then
				break
			end
			local blocks = Context.with(side, function()
				return Instances.read(other, "Active")
					or other.class.members.Activated
					or other.class.name == "TextBox"
			end)
			if blocks then
				error(`click on {describe(record)} would hit {describe(other)} instead`, 2)
			end
		end
		if not Context.with(side, Instances.read, record, "Interactable") then
			error(`click on {describe(record)}: it is not interactable`, 2)
		end
	end
	world:inputPress(side, which)
	world:inputRelease(side, which)
	return self
end

--- Presses at one place, moves in steps, and lets go at another. Time passes between the steps.
function Client:drag(from, to, steps)
	local world, side = self.world, self.side
	local start, stop = pointOf(self, from), pointOf(self, to)
	steps = steps or 8
	local which = if side.platform == "touch" then "Touch" else "Left"
	if which == "Touch" then
		-- A finger isn't anywhere before it presses.
		world:inputOf(side).mouse = start
	else
		world:inputMove(side, start)
	end
	world:inputPress(side, which)
	for index = 1, steps do
		world:inputMove(side, start:Lerp(stop, index / steps))
		world:step()
	end
	world:inputRelease(side, which)
	return self
end

--- Turns the mouse wheel over an object. Positive steps scroll up, negative ones down.
function Client:scroll(target, steps)
	self:hover(target)
	self.world:inputWheel(self.side, steps)
	return self
end

--- Presses a key down. options.gameProcessed overrides what handlers get as their second argument.
--- With a focused text box the key edits its text.
function Client:pressKey(keyCode, options)
	self.world:inputKeyDown(self.side, keyCode, options and options.gameProcessed)
	return self
end

function Client:releaseKey(keyCode, options)
	self.world:inputKeyUp(self.side, keyCode, options and options.gameProcessed)
	return self
end

--- Presses and releases keys, for example client:tapKey(Enum.KeyCode.Tab).
function Client:tapKey(keyCode, options)
	return self:pressKey(keyCode, options):releaseKey(keyCode, options)
end

--- A key that is held down edits the focused text box again, as its repeats do: client:repeatKey(Backspace).
function Client:repeatKey(keyCode)
	self.world:inputKeyRepeat(self.side, keyCode)
	return self
end

--- Holds or lets go of the jump button of a touch screen. Roblox's controls keep Humanoid.Jump on meanwhile.
function Client:holdJump(held)
	local character = self.player.Character
	Instances.record(character:FindFirstChildOfClass("Humanoid")).jumpHeld = held
	return self
end

--- Presses or lets go of the on-screen button of a ContextActionService action. Returns the action.
function Client:holdAction(name, down)
	return self.world:inputActionButton(self.side, name, down)
end

--- Holds a gamepad stick somewhere: client:moveStick(Enum.KeyCode.Thumbstick1, Vector2.new(0, 1)).
function Client:moveStick(keyCode, position)
	self.world:inputStick(self.side, keyCode, position)
	return self
end

--- Focuses a text box by clicking it, unless it already has the focus. The caret is at the end then, so that
--- what is typed comes after the text. A click puts it where it hits.
function Client:focus(textBox)
	if self.world:inputOf(self.side).focus ~= Instances.record(textBox) then
		self:click(textBox)
		if self:focused() == textBox then
			self:placeCaret(textBox, #textBox.Text + 1)
		end
	end
	if self.world:inputOf(self.side).focus ~= Instances.record(textBox) then
		error(`{describe(Instances.record(textBox))} did not get the focus`, 2)
	end
	return self
end

--- Puts the caret of a text box before a byte. From is where a selection starts, if there is one.
function Client:placeCaret(textBox, position, from)
	Context.with(self.side, function()
		Instances.store(Instances.record(textBox), "SelectionStart", from or -1)
		Instances.store(Instances.record(textBox), "CursorPosition", position)
	end)
	self.world:flush()
	return self
end

--- Where the character at a byte of a text box begins on the screen, as { Position, Height }.
function Client:caretPlace(textBox, position)
	return self.world:caretPlace(self.side, Instances.record(textBox), position)
end

--- Where Roblox itself draws the caret of a text box, as { Position, Height, HasSelection }, or nil when it
--- draws none: without the focus, and when the box hides its text, which hides the caret and the selection too.
function Client:drawnCaret(textBox)
	return self.world:drawnCaret(self.side, Instances.record(textBox))
end

--- The text box that has the focus, or nil.
function Client:focused()
	local focus = self.world:inputOf(self.side).focus
	return if focus then focus.proxy else nil
end

--- Types text into a text box, one character at a time. "\n" submits single-line boxes.
--- Handlers run between characters, so what they do to the text counts.
function Client:type(textBox, text)
	self:focus(textBox)
	for _, code in utf8.codes(text) do
		local character = utf8.char(code)
		if self:focused() ~= textBox then
			error(`the text box lost the focus before "{character}" was typed`, 2)
		elseif character == "\n" then
			self:tapKey(Datatypes.Enum.KeyCode.Return)
		else
			self.world:insertText(self.side, character)
			self.world:flush()
		end
	end
	return self
end

--- Puts a line on this client's console as injected code would: LogService and ScriptContext tell of it, and
--- there is no script behind it. kind is "print", "warn" or "error".
function Client:console(message, kind)
	self.world:console(self.side, message, kind)
	return self
end

--- Puts a device to sleep, like a phone in the background: no script in it that waits goes on, and what the server sends
--- waits as well. Things that run in every frame still do.
function Client:sleep()
	self.side.held = self.side.held or {}
end

--- Wakes it up. Everything that was sent meanwhile arrives at once.
function Client:wake()
	local held = self.side.held or {}
	self.side.held = nil
	table.move(held, 1, #held, #self.world.network + 1, self.world.network)
end

--- Puts a function in front of something of Roblox on this device, in place: also those who had it already get the new
--- one. target is the name of a method, whose replacement gets the original first, or a function such as pcall. That
--- one only looks replaced, and still does what it did. Nil as the replacement takes it away again.
function Client:hook(target, replacement)
	self.side.hooks = self.side.hooks or {}
	self.side.hooks[target] = replacement
	return self
end

--- Everything needed to paint this client's screen. See Snapshot.luau.
function Client:snapshotGui()
	return Snapshot.capture(self.world, self.side)
end

return Client
