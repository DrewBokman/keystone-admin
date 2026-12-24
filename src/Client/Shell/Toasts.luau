--!strict
--[[
	Places toasts, moves them, and takes them away after a time that suits their length.

	They grow out of what caused them and land in a stack, which makes room and closes gaps.
	The time waits while the pointer is on one. A click, tap or swipe sends it off.

	They sit at the bottom right with a mouse and at the top with touch, where the bottom
	corners hold the movement controls. There they stay below an announcement. Phones have them in
	the middle and tablets at the right, so that they leave a window's title free.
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
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Toast = require(Client.Components.Toast)
local Toasts = require(Client.Stores.Toasts)

export type Options = {
	Layer: ScreenGui,
	--- Pixels at the top of the layer that an announcement covers.
	Covered: State.State<number>,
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
--- Where it comes from when nothing caused it.
local FROM_SIDE = Vector2.new(56, 0)
local FROM_TOP = Vector2.new(0, -44)
--- A swipe that goes this far, or this fast, sends it off.
local SWIPE_DISTANCE = 80
local SWIPE_SPEED = 500

local STACK: Motion.Preset = { Speed = 26, Bounce = 0.24 }

--- Reading time in seconds.
local BASE_SECONDS = 2.5
local CHARACTERS_PER_SECOND = 18
local MIN_SECONDS = 3.5
local MAX_SECONDS = 12

local function secondsFor(entry: Toasts.Entry): number
	if entry.Duration then
		return entry.Duration
	end
	local length = #entry.Text + #(entry.Title or "")
	return math.clamp(BASE_SECONDS + length / CHARACTERS_PER_SECOND, MIN_SECONDS, MAX_SECONDS)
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

	function timer.Restart()
		timer.Pause()
		remaining = seconds
		timer.Resume()
	end

	return timer
end

type Place = "Bottom right" | "Top" | "Top right"

local function createToast(entry: Each.Entry<Toasts.Entry>, layer: ScreenGui, place: Place): Placed
	local scope = entry.Scope
	local toast = entry.Item:get()
	local id = toast.Id
	local atTop, centered = place ~= "Bottom right", place == "Top"
	local side = if atTop then MARGIN_ON_TOUCH else MARGIN

	--- Distance from the edge the stack starts at.
	local slot = Motion.spring(scope, 0, STACK)
	local landed = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	local swiped = Motion.spring(scope, Vector2.zero, STACK)
	local shaken = Motion.spring(scope, 0, Motion.Shake)
	local height = State.value(0)
	local start: State.State<Vector2> = State.value(if centered then FROM_TOP else FROM_SIDE)

	local count = State.computed(scope, { entry.Item }, function(item)
		return item.Count
	end)
	local card: Toast.Toast
	card = Toast(scope, {
		Kind = toast.Kind,
		Title = toast.Title,
		Text = toast.Text,
		Count = count,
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
			Size = UDim2.fromScale(1, 0),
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
		Position = State.computed(scope, { slot.Value }, function(distance)
			return UDim2.new(
				if centered then 0.5 else 1,
				if centered then 0 else -side,
				if atTop then 0 else 1,
				if atTop then distance else -distance
			)
		end),
		Size = State.computed(scope, { height }, function(tall)
			return UDim2.new(1, -side * 2, 0, tall)
		end),
		Parent = layer,
	}, {
		New(scope, "UISizeConstraint", { MaxSize = Vector2.new(WIDTH, math.huge) }),
		card.Root,
	})
	Fade(scope, card.Root, opacity.Value)

	local timer = createTimer(scope, secondsFor(toast), card.Time, function()
		Toasts.Dismiss(id)
	end)
	--- A mouse pointer is on it, or it is being swiped. Either stops the time.
	local over, held = false, false
	local function resume()
		if entry.Present:get() and not over and not held then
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
		--- Up as well when it is at the top. The other way it resists.
		local function limit(delta: Vector2): Vector2
			return Vector2.new(delta.X, if atTop then math.min(delta.Y, 0) else 0)
		end
		Input.drag(scope, input, {
			OnMove = function(delta)
				swiped:Jump(limit(delta))
			end,
			OnEnd = function(delta, velocity)
				held = false
				local way, speed = limit(delta), limit(velocity)
				if way.Magnitude < Input.TAP_DISTANCE then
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
		timer.Restart()
		if over or held then
			timer.Pause()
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
				if centered then size.X / 2 else size.X - side - math.min(WIDTH, size.X - side * 2) / 2,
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
	local place = State.computed(scope, { Device.Input, Device.Compact }, function(input, compact): Place
		return if input ~= "touch" then "Bottom right" elseif compact then "Top" else "Top right"
	end)
	--- Oldest first, without the ones that are leaving.
	local stack: { Placed } = {}

	--- Puts every toast in its place. The newest is nearest the edge of the screen.
	local function arrange()
		local atTop = place:get() ~= "Bottom right"
		local covered = options.Covered:get()
		local distance = if atTop then MARGIN_ON_TOUCH + covered else MARGIN
		-- At the top they sit over whatever is being used, so they leave it at least half.
		local tall = layer.AbsoluteSize.Y
		local room = math.min(tall - covered - MARGIN, if atTop then tall / 2 else math.huge)
		local most = if atTop then MAX_VISIBLE_ON_TOUCH else MAX_VISIBLE
		local extra: { number } = {}
		for index = #stack, 1, -1 do
			local placed = stack[index]
			local isNewest = index == #stack
			local used = distance + placed.Height:get() - (if atTop then covered else 0)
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
			local placed = createToast(entry, layer, place:get())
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
	scope:Add(options.Covered:onChange(arrange))
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), arrange)
	scope:Add(place:onChange(function()
		own:Clear()
		mount(own)
	end))
	return layer
end)
