--!strict
--[[
	Values to choose one from, in a small window next to what opened it.

		local isOpen = State.value(false)
		local button = Button(scope, { Label = "Change", OnActivated = function() isOpen:set(true) end })
		Menu(scope, {
			Open = isOpen,                  -- a state. The menu sets it to false when it closes itself
			Anchor = button,                -- lies below this, or above it when there is more room
			Items = { { Id = "1h", Label = "1 hour" }, { Id = "perm", Label = "Forever" } },
			Selected = duration,            -- a state with the ID of the one that is ticked
			OnSelected = function(id) duration:set(id) end,
		})

	It lies in the layer of its anchor, over everything else in it, so scrolling frames and windows don't cut
	it off. Only one is open at a time. It closes when something is chosen, on a press outside, on Escape or
	B, when what its anchor lies in is scrolled, and when the anchor disappears or there are no items any more.
	Anything else that moves the anchor takes the menu along. Its scope should end with the anchor.

	Up, Down and Enter work while a text box has the focus: Box if there is one, and otherwise an unseen one of
	its own. Up and Down also open the menu of a Box. ComboField does all of this for a field.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Fade = require(script.Parent.Fade)
local Icon = require(script.Parent.Icon)
local Input = require(Client.Core.Input)
local Label = require(script.Parent.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Surface = require(script.Parent.Surface)
local Theme = require(Client.Theme)
local VirtualList = require(script.Parent.VirtualList)

--- Detail says more about it behind the label.
export type Item = { Id: string, Label: string, Detail: string? }

export type Options = {
	Open: State.State<boolean>,
	Anchor: GuiObject,
	Items: State.Can<{ Item }>,
	--- Anything that isn't an ID means that none is ticked.
	Selected: State.State<string>,
	OnSelected: (id: string) -> (),
	--- What opens and closes it. A press on it isn't one outside. Defaults to the anchor.
	Opener: GuiObject?,
	--- A text box that belongs to the anchor. Loses the focus when something is chosen.
	Box: TextBox?,
	--- Font token of the labels. Defaults to "Regular", with "Medium" for the one that is ticked.
	Font: string?,
	--- Said below the items, e.g. why some are missing. Not shown when it is empty.
	Note: State.Can<string>?,
}

--- Space between the menu and its anchor, and to the edges of the screen.
local GAP = 6
local MARGIN = 8
--- Between the rows and the edges of the menu.
local PADDING = 5
--- What a row needs besides its text: space at both sides and the tick. Texts start below that of a field.
local TICK = 14
local SIDE = 7
local ROW_SPACE = SIDE + 12 + TICK + SIDE + 3
--- Between a label and what is said about it.
local DETAIL_GAP = 10
--- It isn't wider than this unless its anchor is.
local MAX_WIDTH = 360
--- More items than this scroll, also when there is room.
local MAX_ROWS = 9
--- How many times as much room there has to be above the anchor for a menu that has to scroll either way.
local UP_FACTOR = 1.3
--- Over the suggestions of the code editor.
local ORDER = 60
--- How far from its place it comes, towards the anchor, and how large it is there.
local AWAY = 8
local START_SCALE = 0.96
--- Scrolling frames also move when they get another size, such as with an on-screen keyboard. Within this many
--- seconds of that, or of opening, nobody scrolled.
local SETTLE_SECONDS = 0.15
--- Seconds until a held arrow key moves on, and between two moves.
local HOLD_SECONDS = 0.35
local HOLD_INTERVAL = 0.07

type Window = {
	--- Moves it in, also while it is on its way out.
	Appear: () -> (),
	Vanish: () -> (),
}

local STEPS: { [Enum.KeyCode]: number } = { [Enum.KeyCode.Up] = -1, [Enum.KeyCode.Down] = 1 }

--- The one that is open.
local current: State.State<boolean>? = nil
local created = 0

local function contains(object: GuiObject, point: Vector2): boolean
	local inside = point - object.AbsolutePosition
	local size = object.AbsoluteSize
	return inside.X >= 0 and inside.Y >= 0 and inside.X <= size.X and inside.Y <= size.Y
end

--- Everything the object is in, up to its layer.
local function ancestorsOf(object: GuiObject, layer: LayerCollector): { any }
	local list: { any } = {}
	local at = object.Parent
	while at and at ~= layer do
		table.insert(list, at)
		at = at.Parent
	end
	return list
end

--- Fills a row with the text of an item and a tick. Measured hears how wide the text is, which is cut off when
--- it needs more than Most.
local function fillRow(
	scope: Scope.Scope,
	row: VirtualList.Row<Item>,
	selected: State.State<string>,
	most: State.State<number>,
	font: string?,
	measured: (width: number) -> ()
)
	local isTicked = State.computed(scope, { row.Item, selected }, function(item: Item, id)
		return item.Id == id
	end)
	local label: TextLabel
	local detail: TextLabel? = nil
	local function measure()
		local besides = if detail and detail.Visible then DETAIL_GAP + Measure.size(detail).X else 0
		measured(Measure.size(label).X + besides)
	end
	label = Label(scope, {
		Text = State.computed(scope, { row.Item }, function(item: Item)
			return item.Label
		end),
		Font = if font
			then font
			else State.computed(
				scope,
				{ isTicked, Theme.font("Medium"), Theme.font("Regular") },
				function(ticked, medium, regular)
					return if ticked then medium else regular
				end
			),
		Props = {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, SIDE, 0.5, 0),
			Changed = {
				AbsoluteSize = measure,
			},
			Parent = row.Button,
		},
	}) :: TextLabel
	New(scope, "UISizeConstraint", {
		MaxSize = State.computed(scope, { most }, function(width)
			return Vector2.new(width, math.huge)
		end),
		Parent = label,
	})
	-- What is left of the row after the label.
	detail = Label(scope, {
		Text = State.computed(scope, { row.Item }, function(item: Item)
			return item.Detail or ""
		end),
		Size = "Small",
		Color = "Secondary",
		Props = {
			Name = "Detail",
			AnchorPoint = Vector2.new(0, 0.5),
			Visible = State.computed(scope, { row.Item }, function(item: Item)
				return item.Detail ~= nil
			end),
			Changed = { AbsoluteSize = measure },
			Parent = row.Button,
		},
	}) :: TextLabel
	local labelWidth = State.value(0)
	scope:Connect(label:GetPropertyChangedSignal("AbsoluteSize"), function()
		labelWidth:set(Measure.size(label).X)
	end)
	labelWidth:set(Measure.size(label).X)
	scope:Add(labelWidth:observe(function(width)
		(detail :: TextLabel).Position = UDim2.new(0, SIDE + math.ceil(width) + DETAIL_GAP, 0.5, 0)
	end))
	New(scope, "UISizeConstraint", {
		MaxSize = State.computed(scope, { most, labelWidth }, function(width, taken)
			return Vector2.new(math.max(0, width - taken - DETAIL_GAP), math.huge)
		end),
		Parent = detail,
	})
	measure()
	Icon(scope, {
		Name = "Check",
		Size = TICK,
		Color = Theme.color("Accent"),
		Props = {
			Name = "Tick",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -SIDE - 3, 0.5, 0),
			Visible = isTicked,
			Parent = row.Button,
		},
	})
end

return function(scope: Scope.Scope, options: Options)
	created += 1
	local dismissAction = Disguise.Get(`KeystoneMenu{created}`)
	local open, anchor, box = options.Open, options.Anchor, options.Box
	local opener = options.Opener or anchor
	local items = State.from(options.Items) :: State.State<{ Item }>
	local note = State.from(options.Note or "") :: State.State<string>
	--- The row that Enter would choose.
	local at = State.value(nil :: number?)
	--- What was made for it, until it has faded away.
	local window: Window? = nil

	local function close()
		open:set(false)
	end

	local function choose(index: number?)
		local item = if index then items:get()[index] else nil
		close()
		if box and box:IsFocused() then
			box:ReleaseFocus()
		end
		if item then
			options.OnSelected(item.Id)
		end
	end

	--- To the next row. From none it goes to the first or last.
	local function move(step: number)
		local count, index = #items:get(), at:get()
		if count > 0 then
			at:set(if index then (index - 1 + step) % count + 1 elseif step > 0 then 1 else count)
		end
	end

	--- Enter and Escape leave a text box, which is how they are heard of.
	local function left(submitted: boolean, input: InputObject?)
		if not open:get() then
			return
		elseif submitted then
			choose(at:get())
		elseif input and input.KeyCode == Enum.KeyCode.Escape then
			close()
		end
	end

	local function build(layer: LayerCollector): Window
		local own = scope:Child()
		local opacity = Motion.fade(own, 0)
		local progress = Motion.spring(own, 0)
		local corner, size = State.value(Vector2.zero), State.value(Vector2.one)
		--- Whether it lies above its anchor.
		local isAbove = State.value(false)
		local surface = Surface(own, {
			Visible = open,
			BlurRank = 2,
			Props = {
				Name = "Menu",
				ZIndex = ORDER,
				AnchorPoint = State.computed(own, { isAbove }, function(above)
					return Vector2.new(0, if above then 1 else 0)
				end),
				Position = State.computed(
					own,
					{ corner, size, isAbove, progress.Value },
					function(from: Vector2, extent: Vector2, above, value)
						local out = (1 - value) * AWAY
						return UDim2.fromOffset(
							from.X,
							if above then from.Y + extent.Y + out else from.Y - out
						)
					end
				),
				Size = State.computed(own, { size }, function(extent: Vector2)
					return UDim2.fromOffset(extent.X, extent.Y)
				end),
				Interactable = open,
				-- Presses on it must not reach what is behind.
				Active = true,
				SelectionGroup = true,
				SelectionBehaviorUp = Enum.SelectionBehavior.Stop,
				SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
				SelectionBehaviorLeft = Enum.SelectionBehavior.Stop,
				SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
			},
		})
		local root = surface.Root
		New(own, "UIScale", {
			Scale = State.computed(own, { progress.Value }, function(value)
				return START_SCALE + (1 - START_SCALE) * value
			end),
			Parent = root,
		})

		--- The widest text so far, the most there is room for, and the height of the note.
		local widest, most, noteHeight = State.value(0), State.value(MAX_WIDTH), State.value(0)
		--- The number of the item that each row shows at the moment.
		local rows: { [GuiObject]: State.State<number> } = {}
		--- With a gamepad the marked row has to be selected, as soon as there is one for it.
		local needsSelection = false
		local function selectRow()
			if not needsSelection or not open:get() then
				return
			end
			for button, index in rows do
				if button.Visible and index:get() == (at:get() or 1) then
					needsSelection = false
					GuiService.SelectedObject = button
					return
				end
			end
		end
		VirtualList(own, {
			Items = items,
			RowHeight = Theme.Control,
			Padding = PADDING,
			Selected = at,
			CreateRow = function(rowScope: Scope.Scope, row: VirtualList.Row<Item>)
				fillRow(rowScope, row, options.Selected, most, options.Font, function(width)
					widest:set(math.max(widest:get(), width))
				end)
				rows[row.Button] = row.Index
				rowScope:Add(row.Index:observe(function()
					task.defer(selectRow)
				end))
			end,
			OnHovered = function(_, index)
				at:set(index)
			end,
			OnActivated = function(_, index)
				choose(index)
			end,
			Props = {
				Size = State.computed(own, { noteHeight }, function(height)
					return UDim2.new(1, 0, 1, -height)
				end),
				Parent = surface.Body,
			},
		})
		local foot: Frame
		foot = New(own, "Frame", {
			Name = "Note",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Visible = State.computed(own, { note }, function(text)
				return text ~= ""
			end),
			Parent = surface.Body,
		}, {
			New(own, "Frame", {
				Name = "Divider",
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Theme.color("Line"),
				BackgroundTransparency = 0,
			}),
			New(
				own,
				"Frame",
				{ Name = "Text", AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromScale(1, 0) },
				{
					Shape.padding(own, 2, 3),
					Label(own, { Text = note, Size = "Small", Color = "Secondary", Wrapped = true }) :: Instance,
				}
			),
		})

		own:Connect(GuiService:GetPropertyChangedSignal("SelectedObject"), function()
			local chosen = GuiService.SelectedObject
			local index = if chosen then rows[chosen] else nil
			if index then
				at:set(index:get())
			end
		end)

		local around = ancestorsOf(anchor, layer)
		--- Whether something that the anchor is in cuts off its middle.
		local function isOutOfSight(): boolean
			local middle = Measure.center(anchor)
			for _, object in around do
				if object:IsA("GuiObject") and object.ClipsDescendants and not contains(object, middle) then
					return true
				end
			end
			return false
		end
		local isLooking = false
		--- Closes it when the anchor stays out of sight. For a moment it also is while a window makes room for
		--- an on-screen keyboard, or takes back the room.
		local function lookAgain()
			if isLooking then
				return
			end
			isLooking = true
			own:Delay(SETTLE_SECONDS, function()
				isLooking = false
				if isOutOfSight() then
					close()
				end
			end)
		end

		--- Works out where it lies.
		local function arrange()
			if not open:get() then
				return
			elseif #items:get() == 0 then
				close()
				return
			end
			if isOutOfSight() then
				lookAgain()
			end
			local screen = layer.AbsoluteSize
			local bottom = screen.Y - Device.coveredBy(Device.KeyboardHeight:get(), layer)
			local from = anchor.AbsolutePosition - layer.AbsolutePosition
			local to = from + anchor.AbsoluteSize
			local below, above = bottom - MARGIN - to.Y - GAP, from.Y - GAP - MARGIN

			noteHeight:set(if note:get() == "" then 0 else Measure.size(foot).Y)
			local rowHeight = Theme.Control:get()
			local rest = noteHeight:get() + PADDING * 2
			local count = #items:get()
			local wanted = math.min(count, MAX_ROWS) * rowHeight + rest
			-- Up when only that shows everything, or clearly more of it.
			local goesUp = wanted > below and (wanted <= above or above > below * UP_FACTOR)
			local room = if goesUp then above else below
			local height = wanted
			if wanted > room or count > MAX_ROWS then
				-- Half a row at the end says that it goes on.
				local fitting = math.floor((math.min(wanted, room) - rest) / rowHeight - 0.5) + 0.5
				height = math.min(room, math.max(fitting, 1.5) * rowHeight + rest)
			end
			local besides = ROW_SPACE + PADDING * 2
			local widthOfRows = math.min(widest:get() + besides, MAX_WIDTH)
			local fits = screen.X - MARGIN * 2
			local width = math.min(math.max(anchor.AbsoluteSize.X, widthOfRows), fits)
			-- Starts with its anchor. In the right half of the screen it ends with it.
			local x = if (from.X + to.X) / 2 > screen.X / 2 then to.X - width else from.X
			x = math.max(MARGIN, math.min(x, screen.X - MARGIN - width))
			State.batch(function()
				most:set(math.min(math.max(anchor.AbsoluteSize.X, MAX_WIDTH), fits) - besides)
				isAbove:set(goesUp)
				size:set(Vector2.new(width, math.max(height, 1)):Ceil())
				corner:set(
					Vector2.new(x, if goesUp then from.Y - GAP - math.ceil(height) else to.Y + GAP):Floor()
				)
			end)
		end
		own:Connect(foot:GetPropertyChangedSignal("AbsoluteSize"), arrange)
		for _, state in { widest, items, note, Theme.Control, Device.KeyboardHeight } :: { any } do
			own:Add(state:onChange(arrange))
		end
		own:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), arrange)
		for _, property in { "AbsolutePosition", "AbsoluteSize" } do
			own:Connect(anchor:GetPropertyChangedSignal(property :: any), arrange)
		end

		--- What takes the keys: the text box that it belongs to or, further down, one of its own.
		local keyboard: TextBox? = box
		local function takeKeys()
			local taker = keyboard
			if taker and open:get() and UserInputService.KeyboardEnabled and not taker:IsFocused() then
				taker:CaptureFocus()
			end
		end

		--- Closes it because the anchor can't be used any more, so that neither the keyboard nor a gamepad
		--- stays with something that nobody sees.
		local function leave()
			close()
			if box and box:IsFocused() then
				box:ReleaseFocus()
			end
			if GuiService.SelectedObject == opener then
				GuiService.SelectedObject = nil
			end
		end

		-- Closing windows and pages that are left stop answering presses at once.
		local settledAt = os.clock() + SETTLE_SECONDS
		for _, object in { anchor, table.unpack(around) } do
			if not object:IsA("GuiObject") then
				continue
			end
			for _, property in { "Visible", "Interactable" } do
				own:Connect(object:GetPropertyChangedSignal(property :: any), function()
					if open:get() and not (object :: any)[property] then
						leave()
					end
				end)
			end
			if object:IsA("ScrollingFrame") then
				for _, property in { "AbsoluteWindowSize", "AbsoluteCanvasSize" } do
					own:Connect(object:GetPropertyChangedSignal(property :: any), function()
						settledAt = os.clock() + SETTLE_SECONDS
					end)
				end
				own:Connect(object:GetPropertyChangedSignal("CanvasPosition"), function()
					if os.clock() > settledAt then
						close()
					end
				end)
			end
		end
		local isPressed = false
		own:Connect(UserInputService.InputBegan, function(input: InputObject)
			if Input.isPrimary(input) or input.UserInputType == Enum.UserInputType.MouseButton2 then
				local point = Vector2.new(input.Position.X, input.Position.Y)
				isPressed = contains(root, point)
				if not isPressed and not contains(opener, point) then
					close()
				end
			end
		end)
		own:Connect(UserInputService.InputEnded, function(input: InputObject)
			-- A press in it that chose nothing took the keys away as well. Escape would close the window then.
			if isPressed and input.UserInputType ~= Enum.UserInputType.Keyboard then
				isPressed = false
				if Device.Input:get() == "mouse" then
					task.defer(takeKeys)
				end
			end
		end)
		own:Add(Device.Input:onChange(function(input)
			needsSelection = input == "gamepad"
			selectRow()
		end))

		--- The row that is ticked, to start from.
		local function first(): number?
			for index, item in items:get() do
				if item.Id == options.Selected:get() then
					return index
				end
			end
			return nil
		end
		if not box then
			-- A focused text box is the only way to keep Escape from the Roblox menu, and the arrow keys from
			-- the character.
			local made: TextBox
			made = New(own, "TextBox", {
				Name = "Keyboard",
				-- Outside the menu, which clips it, so that not even the caret shows.
				Position = UDim2.fromOffset(0, -40),
				Size = UDim2.fromOffset(1, 1),
				TextTransparency = 1,
				FontFace = Theme.font("Regular"),
				Selectable = false,
				Changed = {
					Text = function()
						made.Text = ""
					end,
				},
				On = { FocusLost = left },
				Parent = surface.Body,
			})
			keyboard = made
		end

		local function appear()
			settledAt = os.clock() + SETTLE_SECONDS
			arrange()
			if not open:get() then
				return
			end
			opacity:To(1)
			progress:To(1, Motion.Open)
			-- Its rows only exist once it was drawn.
			at:set(nil)
			own:Delay(0, function()
				at:set(first())
				needsSelection = Device.Input:get() == "gamepad"
				selectRow()
			end)
			if not box and Device.Input:get() == "mouse" then
				takeKeys()
			end
			ContextActionService:BindActionAtPriority(dismissAction, function(_, state)
				local chosen = GuiService.SelectedObject
				if state ~= Enum.UserInputState.Begin or not chosen or not chosen:IsDescendantOf(root) then
					return Enum.ContextActionResult.Pass
				end
				close()
				return Enum.ContextActionResult.Sink
			end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonB)
		end

		local function vanish()
			ContextActionService:UnbindAction(dismissAction)
			if keyboard and not box then
				(keyboard :: TextBox):ReleaseFocus()
			end
			local chosen = GuiService.SelectedObject
			if chosen and chosen:IsDescendantOf(root) then
				GuiService.SelectedObject = opener
			end
			-- With reduced motion it would jump first.
			if not Motion.Reduced:get() then
				progress:To(0, Motion.Close)
			end
			opacity:To(0, Motion.Fade, function()
				own:Destroy()
				window = nil
			end)
		end

		Fade(own, root, opacity.Value)
		root.Parent = layer
		return { Appear = appear, Vanish = vanish }
	end

	if box then
		scope:Connect(box.FocusLost, left)
	end

	local holding = scope:Child()
	scope:Connect(UserInputService.InputEnded, function(input: InputObject)
		if STEPS[input.KeyCode] then
			holding:Clear()
		end
	end)
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		local step = STEPS[input.KeyCode]
		if not step then
			return
		end
		holding:Clear()
		if open:get() then
			move(step)
			holding:Add(task.delay(HOLD_SECONDS, function()
				while open:get() and UserInputService:IsKeyDown(input.KeyCode) do
					move(step)
					task.wait(HOLD_INTERVAL)
				end
			end))
		elseif box and box:IsFocused() then
			open:set(true)
		end
	end)

	scope:Add(function()
		ContextActionService:UnbindAction(dismissAction)
		if current == open then
			current = nil
		end
	end)
	scope:Add(open:observe(function(isOpen)
		holding:Clear()
		if not isOpen then
			if current == open then
				current = nil
			end
			if window then
				window.Vanish()
			end
			return
		end
		local layer = anchor:FindFirstAncestorWhichIsA("LayerCollector")
		if not layer or #items:get() == 0 then
			close()
			return
		end
		if current and current ~= open then
			current:set(false)
		end
		current = open
		local shown = window or build(layer)
		window = shown
		shown.Appear()
	end))
end
