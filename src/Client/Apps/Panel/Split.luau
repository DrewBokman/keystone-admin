--!strict
--[[
	A list with the details of what is selected in it. They are next to each other when there is
	room. Otherwise the details take the place of the list, and a swipe to the right goes back.

		local list = Split(scope, context, {
			Key = selectedId,                -- a state, nil when nothing is selected
			Build = function(own, id, parent) ... end,
			Placeholder = { Icon = "Person", Title = "Select a player" },
			OnBack = deselect,
			Parent = parent,
		})

	Returns the frame for the list.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Context = require(script.Parent.Context)
local Device = require(Client.Core.Device)
local EmptyState = require(Client.Components.EmptyState)
local Icon = require(Client.Components.Icon)
local Input = require(Client.Core.Input)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Swap = require(Client.Components.Swap)
local Theme = require(Client.Theme)

export type Options = {
	--- What is selected in the list, or nil.
	Key: State.State<any?>,
	--- Builds the details of it.
	Build: (scope: Scope.Scope, key: any, parent: Frame) -> (),
	--- Shown next to the list while nothing is selected.
	Placeholder: { Icon: Icon.Name, Title: string, Text: string? },
	--- Which way the details move when another is selected: 1 for further down the list, 0 for not
	--- at all. Defaults to 1.
	Direction: ((from: any, to: any) -> number)?,
	--- Whether a finger at a point of the screen scrolls something sideways, instead of going back.
	KeepsSwipe: ((at: Vector2) -> boolean)?,
	--- Deselects.
	OnBack: () -> (),
	--- Width of the list when the details are next to it. Defaults to 300.
	ListWidth: number?,
	Parent: Instance,
}

--- Stands for nothing being selected, as a key can't be nil.
local NOTHING = {}

local PUSH: Motion.Preset = { Speed = 26, Bounce = 0.06 }
--- Details swiped this part of the width, or faster than this many widths a second, go away.
local BACK_PART = 0.35
local BACK_SPEED = 1.2

local function isOver(object: GuiObject, point: Vector2): boolean
	local corner = point - object.AbsolutePosition
	local size = object.AbsoluteSize
	return corner.X >= 0 and corner.Y >= 0 and corner.X <= size.X and corner.Y <= size.Y
end

return function(scope: Scope.Scope, context: Context.Context, options: Options): Frame
	local narrow = context.Narrow
	local open = State.computed(scope, { options.Key }, function(key)
		return key ~= nil
	end)
	local listWidth = options.ListWidth or 300
	--- 0 with the list in view and 1 with the details. Only matters with one column.
	local depth = Motion.spring(scope, if open:get() then 1 else 0, PUSH)
	local swiping = State.value(false)
	scope:Add(open:onChange(function(isOpen)
		if narrow:get() then
			depth:To(if isOpen then 1 else 0)
		else
			depth:Jump(if isOpen then 1 else 0)
		end
	end))
	scope:Add(narrow:onChange(function()
		depth:Jump(if open:get() then 1 else 0)
	end))

	local list: Frame = New(scope, "Frame", {
		Name = "ListPane",
		Position = State.computed(scope, { narrow, depth.Value }, function(isNarrow, value)
			return UDim2.fromScale(if isNarrow then -value else 0, 0)
		end),
		Size = State.computed(scope, { narrow }, function(isNarrow)
			return if isNarrow then UDim2.fromScale(1, 1) else UDim2.new(0, listWidth, 1, 0)
		end),
		Visible = State.computed(scope, { narrow, depth.Value }, function(isNarrow, value)
			return not isNarrow or value < 1
		end),
		Parent = options.Parent,
	})
	New(scope, "Frame", {
		Name = "Divider",
		Position = UDim2.fromOffset(listWidth, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { narrow }, function(isNarrow)
			return not isNarrow
		end),
		Parent = options.Parent,
	})
	local detail: Frame = New(scope, "Frame", {
		Name = "DetailPane",
		Position = State.computed(scope, { narrow, depth.Value }, function(isNarrow, value)
			return if isNarrow then UDim2.fromScale(1 - value, 0) else UDim2.fromOffset(listWidth + 1, 0)
		end),
		Size = State.computed(scope, { narrow }, function(isNarrow)
			return if isNarrow then UDim2.fromScale(1, 1) else UDim2.new(1, -listWidth - 1, 1, 0)
		end),
		Visible = State.computed(scope, { narrow, depth.Value }, function(isNarrow, value)
			return not isNarrow or value > 0
		end),
		-- A finger that swipes doesn't press what is under it.
		Interactable = State.computed(scope, { swiping }, function(isSwiping)
			return not isSwiping
		end),
		Parent = options.Parent,
	})

	local covering = State.computed(scope, { narrow, open }, function(isNarrow, isOpen)
		return isNarrow and isOpen
	end)
	scope:Add(covering:observe(function(isCovering)
		context.Back:set(if isCovering then options.OnBack else nil)
	end))
	-- What was selected with a gamepad is out of view now.
	scope:Add(covering:onChange(function(isCovering)
		if Device.Input:get() == "gamepad" and context.Open:get() then
			scope:Delay(0, function()
				GuiService:Select(if isCovering then detail else list)
			end)
		end
	end))
	scope:Add(function()
		if context.Back:get() == options.OnBack then
			context.Back:set(nil)
		end
	end)

	local swipe = scope:Child()
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		local at = Vector2.new(input.Position.X, input.Position.Y)
		if
			input.UserInputType ~= Enum.UserInputType.Touch
			or swiping:get()
			or not covering:get()
			or not context.Open:get()
			or not isOver(detail, at)
			or (options.KeepsSwipe and options.KeepsSwipe(at))
		then
			return
		end
		swipe:Clear()
		local width = math.max(1, detail.AbsoluteSize.X)
		--- Undecided until the finger has moved enough to tell a swipe from scrolling.
		local isSwipe: boolean? = nil
		Input.drag(swipe, input, {
			OnMove = function(delta)
				if isSwipe == nil and delta.Magnitude > Input.TAP_DISTANCE then
					isSwipe = delta.X > math.abs(delta.Y) * 1.5
					swiping:set(isSwipe == true)
				end
				if isSwipe then
					depth:Jump(1 - math.clamp(delta.X / width, 0, 1))
				end
			end,
			OnEnd = function(delta, velocity)
				if not isSwipe then
					return
				end
				-- Not before the button under the finger has heard that it was let go.
				scope:Delay(0, function()
					swiping:set(false)
				end)
				local speed = velocity.X / width
				if (delta.X > width * BACK_PART and speed > -0.2) or speed > BACK_SPEED then
					options.OnBack()
				end
				-- What was opened over it stays, for example when there is nothing to go back to.
				depth:To(if open:get() then 1 else 0)
				depth:Push(-speed)
			end,
		})
	end)

	--- Stays while the details slide away, which would otherwise be empty.
	local shown = State.value(NOTHING :: any)
	local function show()
		local key = options.Key:get()
		if key ~= nil or not narrow:get() then
			shown:set(if key == nil then NOTHING else key)
		end
	end
	scope:Add(options.Key:observe(show))
	scope:Add(narrow:onChange(show))

	Swap(scope, {
		Key = shown,
		Direction = function(from, to)
			if narrow:get() or from == NOTHING or to == NOTHING then
				return 0
			end
			return if options.Direction then options.Direction(from, to) else 1
		end,
		Build = function(own, key, parent)
			if key ~= NOTHING then
				options.Build(own, key, parent)
				return
			end
			context.DragFrom(New(own, "Frame", {
				Name = "Header",
				Size = UDim2.new(1, 0, 0, Context.HEADER),
				Parent = parent,
			}))
			EmptyState(own, {
				Icon = options.Placeholder.Icon,
				Title = options.Placeholder.Title,
				Text = options.Placeholder.Text,
				Props = {
					-- With one column, the details would slide in over it.
					Visible = State.computed(own, { narrow }, function(isNarrow)
						return not isNarrow
					end),
					Parent = parent,
				},
			})
		end,
		Props = { Parent = detail },
	})
	return list
end
