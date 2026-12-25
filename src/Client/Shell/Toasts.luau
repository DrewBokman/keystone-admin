--!strict
--[[
	Places toasts, moves them, and takes them away after a time that suits their length.

	They grow out of what caused them and land in a stack, which makes room and closes gaps.
	The time waits while the pointer is on one, and some have none. A click, tap or swipe sends it off.

	They sit at the bottom right with a mouse. With touch the bottom corners hold the movement
	controls, so there they are in the middle of the edge that has room, see Room. They never
	cover an announcement.
]]

local TweenService = game:GetService("TweenService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local Fade = require(Client.Components.Fade)
local Input = require(Client.Core.Input)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Room = require(script.Parent.Room)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Toast = require(Client.Components.Toast)
local Toasts = require(Client.Stores.Toasts)
local Windows = require(Client.Stores.Windows)

export type Options = {
	Layer: ScreenGui,
	Room: Room.Room,
	--- Pixels that an announcement covers at the top of the layer, as X, and at its bottom, as Y.
	Covered: State.State<Vector2>,
}

--- What the stack knows about a toast.
type Placed = { Id: number, Height: State.State<number>, MoveTo: (distance: number) -> () }

local WIDTH = 340
local GAP = 8
local MARGIN = 16
local MARGIN_ON_TOUCH = 8
--- More than this and the oldest leaves early.
local MAX_VISIBLE = 5
local MAX_VISIBLE_ON_TOUCH = 3
--- How far the stack reaches from the top while the command bar is open, and from the bottom, as parts of
--- the height that isn't under a keyboard. The line of the bar starts right below the first, and searches in
--- the panel end above the second.
local MOST_WITH_BAR, MOST_AT_BOTTOM = 0.62, 0.42
--- Where it comes from when nothing caused it.
local FROM_SIDE = Vector2.new(56, 0)
local FROM_TOP = Vector2.new(0, -44)
local FROM_BOTTOM = Vector2.new(0, 44)
--- A swipe that goes this far, or this fast, sends it off.
local SWIPE_DISTANCE = 80
local SWIPE_SPEED = 500

local STACK: Motion.Preset = { Speed = 26, Bounce = 0.24 }

--- Reading time in seconds.
local BASE_SECONDS = 2.5
local CHARACTERS_PER_SECOND = 18
local MIN_SECONDS = 3.5
local MAX_SECONDS = 12
--- As long as this for one with a button for undoing, because "oops" comes a moment later.
local UNDO_SECONDS = 10

local function secondsFor(entry: Toasts.Entry): number
	if entry.Duration then
		return entry.Duration
	end
	local length = #entry.Text + #(entry.Title or "")
	local seconds = math.clamp(BASE_SECONDS + length / CHARACTERS_PER_SECOND, MIN_SECONDS, MAX_SECONDS)
	return if entry.Undo and entry.Undo.Phase == "ready" then math.max(seconds, UNDO_SECONDS) else seconds
end

--- Runs a function after some time that can be paused. The bar shrinks along with it.
local function createTimer(scope: Scope.Scope, seconds: number, bar: Frame, onEnd: () -> ())
	local remaining, startedAt = seconds, 0
	local running = scope:Child()
	local isRunning = false
	local timer = {}

	function timer.Pause()
		if isRunning then
			isRunning = false
			remaining -= os.clock() - startedAt
			running:Clear()
		end
	end

	function timer.Resume()
		if isRunning then
			return
		end
		isRunning = true
		-- Not gone the moment the pointer leaves.
		remaining = math.max(remaining, 1)
		startedAt = os.clock()
		bar.Size = UDim2.fromScale(math.min(remaining / seconds, 1), 1)
		-- A tween, because Roblox then runs it without any script.
		local shrinking = running:Add(
			TweenService:Create(
				bar,
				TweenInfo.new(remaining, Enum.EasingStyle.Linear),
				{ Size = UDim2.fromScale(0, 1) }
			)
		)
		shrinking:Play()
		running:Delay(remaining, onEnd)
	end

	function timer.Restart(again: number)
		timer.Pause()
		seconds, remaining = again, again
		timer.Resume()
	end

	return timer
end

local function isOver(object: GuiObject, input: InputObject): boolean
	local corner = Vector2.new(input.Position.X, input.Position.Y) - object.AbsolutePosition
	local size = object.AbsoluteSize
	return corner.X >= 0 and corner.Y >= 0 and corner.X <= size.X and corner.Y <= size.Y
end

type Place = "Bottom right" | "Bottom" | "Top"

--- Aside is how far those in the middle are moved, in pixels.
local function createToast(
	entry: Each.Entry<Toasts.Entry>,
	layer: ScreenGui,
	place: Place,
	aside: State.State<number>
): Placed
	local scope = entry.Scope
	local toast = entry.Item:get()
	local id = toast.Id
	local atTop, centered = place == "Top", place ~= "Bottom right"
	local side = if centered then MARGIN_ON_TOUCH else MARGIN

	--- Distance from the edge the stack starts at.
	local slot = Motion.spring(scope, 0, STACK)
	local landed = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	local swiped = Motion.spring(scope, Vector2.zero, STACK)
	local shaken = Motion.spring(scope, 0, Motion.Shake)
	local height = State.value(0)
	local start: State.State<Vector2> =
		State.value(if atTop then FROM_TOP elseif centered then FROM_BOTTOM else FROM_SIDE)

	local count = State.computed(scope, { entry.Item }, function(item)
		return item.Count
	end)
	local function fit(): number
		return math.max(1, math.min(WIDTH, layer.AbsoluteSize.X - side * 2))
	end
	local width = State.value(fit())
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		width:set(fit())
	end)
	local card: Toast.Toast
	local actions = {}
	for index, action in toast.Actions do
		actions[index] = {
			Label = action.Label,
			OnActivated = function()
				local latest = entry.Item:get().Actions[index] or action
				local from = Measure.center(card.Root)
				Toasts.Dismiss(id)
				latest.OnActivated(from)
			end,
		}
	end
	local phase = State.computed(scope, { entry.Item }, function(item: Toasts.Entry): string
		return if item.Undo then item.Undo.Phase else ""
	end)
	card = Toast(scope, {
		Width = width,
		Kind = toast.Kind,
		Title = toast.Title,
		Text = toast.Text,
		Count = count,
		Actions = actions,
		Undo = if toast.Undo and toast.Undo.Phase ~= "done"
			then {
				Phase = phase,
				Kind = State.computed(scope, { entry.Item }, function(item)
					return item.Kind
				end),
				Text = State.computed(scope, { entry.Item }, function(item)
					return item.Text
				end),
				OnActivated = function()
					task.spawn(Toasts.Undo, id)
				end,
			}
			else nil,
		Props = {
			Name = "Card",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(
				scope,
				{ height, landed.Value, swiped.Value, shaken.Value, start },
				function(tall, value, swipe, shake, from)
					local away = from * (1 - value) + swipe
					return UDim2.new(0.5, away.X + shake, 0, tall / 2 + away.Y)
				end
			),
			-- Messages must not take the selection from whatever a gamepad is being used for.
			Selectable = false,
			Interactable = entry.Present,
			Changed = {
				AbsoluteSize = function()
					height:set(Measure.size(card.Root).Y)
				end,
			},
		},
	})
	New(scope, "UIScale", {
		Scale = State.computed(scope, { landed.Value }, function(value)
			return math.max(0.05, 0.7 + 0.3 * value)
		end),
		Parent = card.Root,
	})
	local root: Frame = New(scope, "Frame", {
		Name = "Toast",
		AnchorPoint = Vector2.new(if centered then 0.5 else 1, if atTop then 0 else 1),
		Position = State.computed(scope, { slot.Value, aside }, function(distance, pixels)
			return UDim2.new(
				if centered then 0.5 else 1,
				if centered then pixels else -side,
				if atTop then 0 else 1,
				if atTop then distance else -distance
			)
		end),
		Size = State.computed(scope, { width, height }, function(across, tall)
			return UDim2.fromOffset(across, tall)
		end),
		Parent = layer,
	}, { card.Root })
	Fade(scope, card.Root, opacity.Value)

	local timer = createTimer(scope, secondsFor(toast), card.Time, function()
		Toasts.Dismiss(id)
	end)
	card.Time.Visible = not toast.Stays
	--- A mouse pointer is on it, or it is being swiped. Either stops the time.
	local over, held = false, false
	local function resume()
		if entry.Present:get() and not toast.Stays and not over and not held and phase:get() ~= "running" then
			timer.Resume()
		end
	end
	scope:Connect(card.Root.MouseEnter, function()
		-- Touches enter too, but don't always leave.
		if Device.Input:get() ~= "touch" then
			over = true
			timer.Pause()
		end
	end)
	scope:Connect(card.Root.MouseLeave, function()
		over = false
		resume()
	end)
	scope:Connect(card.Root.InputBegan, function(input: InputObject)
		if held or not Input.isPrimary(input) then
			return
		end
		held = true
		timer.Pause()
		--- Its buttons take care of a press by themselves.
		local isOnButton = false
		for _, button in card.Buttons or {} do
			isOnButton = isOnButton or (button.Parent ~= nil and isOver(button, input))
		end
		--- Towards the edge as well when it is in the middle of one. The other way it resists.
		local function limit(delta: Vector2): Vector2
			if not centered then
				return Vector2.new(delta.X, 0)
			end
			return Vector2.new(delta.X, if atTop then math.min(delta.Y, 0) else math.max(delta.Y, 0))
		end
		Input.drag(scope, input, {
			OnMove = function(delta)
				swiped:Jump(limit(delta))
			end,
			OnEnd = function(delta, velocity)
				held = false
				local way, speed = limit(delta), limit(velocity)
				if way.Magnitude < Input.TAP_DISTANCE and not isOnButton then
					Toasts.Dismiss(id)
				elseif way.Magnitude > SWIPE_DISTANCE or speed.Magnitude > SWIPE_SPEED then
					swiped:To(way + way.Unit * WIDTH, { Speed = 14, Bounce = 0 })
					swiped:Push(speed)
					Toasts.Dismiss(id)
				else
					swiped:To(Vector2.zero)
					resume()
				end
			end,
		})
	end)
	scope:Add(count:onChange(function()
		if toast.Stays then
			return
		end
		timer.Restart(secondsFor(entry.Item:get()))
		if over or held then
			timer.Pause()
		end
	end))
	scope:Add(phase:onChange(function(now)
		if now == "running" then
			timer.Pause()
		elseif now == "done" and entry.Present:get() then
			timer.Restart(secondsFor(entry.Item:get()))
			if over or held then
				timer.Pause()
			end
			if entry.Item:get().Kind == "error" then
				shaken:Push(Motion.SHAKE_SPEED)
			end
		end
	end))

	local placed = false
	local function moveTo(distance: number)
		if placed then
			slot:To(distance)
			return
		end
		placed = true
		slot:Jump(distance)
		local from = toast.From
		if from then
			-- The way from its place to what caused it. That has no size yet to be exact with.
			local size = layer.AbsoluteSize
			local inward = distance + height:get() / 2
			local middle = Vector2.new(
				if centered
					then size.X / 2 + aside:get()
					else size.X - side - math.min(WIDTH, size.X - side * 2) / 2,
				if atTop then inward else size.Y - inward
			)
			start:set(from - layer.AbsolutePosition - middle)
		end
	end

	height:set(Measure.size(card.Root).Y)
	scope:Add(entry.Present:observe(function(present)
		if present then
			landed:To(1, Motion.Open)
			opacity:To(1)
			resume()
		else
			timer.Pause()
			opacity:To(0, nil, entry.Remove)
			if swiped:Target() == Vector2.zero and not Motion.Reduced:get() then
				-- Shrinks where it is, rather than going back to what caused it.
				start:set(Vector2.zero)
				landed:To(0, Motion.Close)
			end
		end
	end))
	if toast.Kind == "error" then
		scope:Delay(0.12, function()
			shaken:Push(Motion.SHAKE_SPEED)
		end)
	end
	root.ZIndex = id
	return { Id = id, Height = height, MoveTo = moveTo }
end

return Theme.component("Toasts", function(scope: Scope.Scope, options: Options)
	local layer = options.Layer
	local place = State.computed(scope, { Device.Input, options.Room.AtTop }, function(input, atTop): Place
		return if input ~= "touch" then "Bottom right" elseif atTop then "Top" else "Bottom"
	end)
	--- To the left as far as it takes to be next to a poll.
	local aside = State.computed(scope, { options.Room.Right, Device.Viewport }, function(right): number
		local across = layer.AbsoluteSize.X
		return if right > 0 then math.min(0, across / 2 - right - GAP - WIDTH / 2) else 0
	end)
	--- Oldest first, without the ones that are leaving.
	local stack: { Placed } = {}

	--- Whether a card at the bottom reaches into the corner where toasts are with a mouse.
	local function isCardNear(): boolean
		local across = Windows.Card:get().X
		return across > 0 and (layer.AbsoluteSize.X - across) / 2 < WIDTH + MARGIN * 2
	end

	--- Puts every toast in its place. The newest is nearest the edge of the screen.
	local function arrange()
		local atTop, onTouch = place:get() == "Top", place:get() ~= "Bottom right"
		local covered = options.Covered:get()
		--- Where the stack starts, without a margin.
		local start: number
		local keyboard = Device.coveredBy(Device.KeyboardHeight:get(), layer)
		if atTop then
			start = if covered.X > 0 then covered.X else options.Room.Top:get()
		else
			start = if covered.Y > 0
				then covered.Y
				elseif onTouch then options.Room.Bottom:get() + keyboard
				elseif isCardNear() then Windows.Card:get().Y
				else 0
		end
		local distance = start + (if onTouch then MARGIN_ON_TOUCH else MARGIN)
		-- With touch they sit over whatever is being used, so they leave it a good part.
		local tall = layer.AbsoluteSize.Y
		local room = tall - start - MARGIN
		if atTop and Windows.BarOpen:get() then
			room = math.min(room, (tall - keyboard) * MOST_WITH_BAR - start)
		elseif atTop then
			room = math.min(room, tall / 2)
		elseif onTouch then
			room = math.min(room, (tall - keyboard) * MOST_AT_BOTTOM - options.Room.Bottom:get())
		end
		local most = if onTouch then MAX_VISIBLE_ON_TOUCH else MAX_VISIBLE
		local extra: { number } = {}
		for index = #stack, 1, -1 do
			local placed = stack[index]
			local isNewest = index == #stack
			local used = distance + placed.Height:get() - start
			if not isNewest and (#stack - index >= most or used > room) then
				table.insert(extra, placed.Id)
			end
			placed.MoveTo(distance)
			distance += placed.Height:get() + GAP
		end
		for _, id in extra do
			Toasts.Dismiss(id)
		end
	end

	local function mount(own: Scope.Scope)
		stack = {}
		Each(own, Toasts.List, function(entry: Toasts.Entry)
			return entry.Id
		end, function(entry)
			local placed = createToast(entry, layer, place:get(), aside)
			table.insert(stack, placed)
			entry.Scope:Add(entry.Present:onChange(function(present)
				local index = table.find(stack, placed)
				if not present and index then
					table.remove(stack, index)
				elseif present and not index then
					table.insert(stack, placed)
				end
				arrange()
			end))
			entry.Scope:Add(placed.Height:onChange(arrange))
			arrange()
			return true
		end)
	end

	local own = scope:Child()
	mount(own)
	for _, state in
		{
			options.Covered,
			Windows.BarOpen,
			Windows.Card,
			options.Room.Top,
			options.Room.Bottom,
			Device.KeyboardHeight,
		} :: { State.State<any> }
	do
		scope:Add(state:onChange(arrange))
	end
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), arrange)
	scope:Add(place:onChange(function()
		own:Clear()
		mount(own)
	end))
	return layer
end)
