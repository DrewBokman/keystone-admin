--!strict
--[[
	A scrolling list that only has instances for the rows in view, so hundreds cost the same as
	ten. Rows all have one height.

		local list = VirtualList(scope, {
			Items = players,            -- a state of an array
			RowHeight = Theme.Control,
			Key = function(player) return player.UserId end,
			CreateRow = function(rowScope, row)
				Label(rowScope, {
					Text = State.computed(rowScope, { row.Item }, nameOf),
					Props = { Parent = row.Button },
				})
			end,
			OnActivated = function(player, index) ... end,
		})

	CreateRow fills an empty row once. The row is used for other items later, so everything in it
	has to follow row.Item.

	With a Key, rows slide to their new place when the list changes, new ones come in and old
	ones leave. Leave it out for lists that are replaced as a whole, such as search results.

	Selected marks a row, for lists driven by the keyboard, and scrolls to it. The list never
	takes keyboard input itself: whoever has the focus sets that state.
]]

local Client = script.Parent.Parent
local Fade = require(script.Parent.Fade)
local Interaction = require(script.Parent.Interaction)
local Marker = require(script.Parent.Marker)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Window = require(Client.Core.Window)

--- What CreateRow gets.
export type Row<T> = {
	--- Parent the contents to this.
	Button: TextButton,
	Item: State.State<T>,
	Index: State.State<number>,
	Selected: State.State<boolean>,
}

export type Options<T> = {
	Items: State.State<{ T }>,
	RowHeight: State.Can<number>,
	--- Pixels between the rows and the edges of the list, where the scroll bar is.
	Padding: number?,
	--- Tells items apart when the list changes.
	Key: ((item: T) -> any)?,
	--- Index of the marked row.
	Selected: State.State<number?>?,
	--- Starts at the end and stays there when the items change, for a list above the field it
	--- belongs to, with the best item last.
	FromEnd: State.State<boolean>?,
	CreateRow: (scope: Scope.Scope, row: Row<T>) -> (),
	--- Rows can't be pressed without it.
	OnActivated: ((item: T, index: number) -> ())?,
	--- The pointer moved onto a row. For lists where hovering selects.
	OnHovered: ((item: T, index: number) -> ())?,
	Props: New.Properties?,
}

export type VirtualList = {
	Root: ScrollingFrame,
	--- Height that fits every item without scrolling.
	ContentHeight: State.State<number>,
	--- To the end with FromEnd.
	ScrollToTop: () -> (),
	--- Lets the rows in view come in one after another. For when the list appears.
	Cascade: () -> (),
}

type Slot = {
	Button: TextButton,
	Item: State.State<any>,
	Index: State.State<number>,
	--- Distance from the top, how far it is out of place, and how visible it is.
	Top: Motion.Spring<number>,
	Offset: Motion.Spring<Vector2>,
	Opacity: Motion.Spring<number>,
	Key: any,
}

--- Rows kept ready beyond each edge.
local OVERSCAN = 2
--- Where rows come from and go to.
local BELOW = Vector2.new(0, 10)
local ASIDE = Vector2.new(-14, 0)
--- Rows after this many come in together, so that a tall list isn't slow to appear.
local MAX_CASCADE = 14

--- Fills its parent unless Props has a Size.
return Theme.component("VirtualList", function(scope: Scope.Scope, options: Options<any>): VirtualList
	local items = options.Items
	local rowHeight = State.from(options.RowHeight) :: State.State<number>
	local padding = options.Padding or 0
	local selected = options.Selected or State.value(nil :: number?) :: State.State<number?>
	local fromEnd = options.FromEnd or State.value(false)
	local keyOf = options.Key

	--- Rows on screen by item index, and unused ones. Rows that are leaving are in neither.
	local slots: { [number]: Slot } = {}
	local spare: { Slot } = {}
	--- Keys of the items at the last change.
	local known: { [any]: boolean } = {}
	local filled = false

	local range: State.State<Marker.Range?> = State.value(nil :: Marker.Range?)
	local contentHeight = State.computed(scope, { items, rowHeight }, function(list: { any }, height)
		return #list * height + padding * 2
	end)
	local root: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "List",
		Size = UDim2.fromScale(1, 1),
		CanvasSize = State.computed(scope, { contentHeight }, function(height)
			return UDim2.fromOffset(0, height)
		end),
		ScrollBarImageColor3 = Theme.color("Faint"),
	}, {
		Marker(scope, {
			Range = range,
			Axis = "Y",
			Props = {
				Name = "Selection",
				Position = UDim2.fromOffset(padding, 0),
				Size = UDim2.new(1, -padding * 2, 0, 0),
			},
		}) :: Instance,
	}, options.Props)

	local function topOf(index: number): number
		return padding + (index - 1) * rowHeight:get()
	end

	local function viewHeight(): number
		return root.AbsoluteWindowSize.Y / Measure.scale(root)
	end

	local function createSlot(item: any, index: number): Slot
		local rowScope = scope:Child()
		local top = Motion.spring(rowScope, topOf(index), Motion.Size)
		local offset = Motion.spring(rowScope, Vector2.zero, Motion.Open)
		local opacity = Motion.fade(rowScope, 1)
		local slot: Slot
		local button: TextButton = New(rowScope, "TextButton", {
			Name = "Row",
			Size = State.computed(rowScope, { rowHeight }, function(height)
				return UDim2.new(1, -padding * 2, 0, height)
			end),
			Position = State.computed(rowScope, { top.Value, offset.Value }, function(y, away)
				return UDim2.fromOffset(padding + away.X, y + away.Y)
			end),
			ZIndex = 2,
			Selectable = options.OnActivated ~= nil,
			Interactable = options.OnActivated ~= nil,
			SelectionImageObject = Shape.selection(rowScope, "Control"),
			On = {
				Activated = function()
					local onActivated = options.OnActivated
					if onActivated and slots[slot.Index:get()] == slot then
						onActivated(slot.Item:get(), slot.Index:get())
					end
				end,
			},
		}, { Shape.corner(rowScope, "Control") })

		slot = {
			Button = button,
			Item = State.value(item),
			Index = State.value(index),
			Top = top,
			Offset = offset,
			Opacity = opacity,
			Key = nil,
		}
		rowScope:Add(slot.Index:observe(function(new)
			button.LayoutOrder = new
		end))
		local onHovered = options.OnHovered
		if onHovered then
			-- MouseMoved rather than MouseEnter: rows that scroll under a resting pointer must
			-- not take the selection away from the keyboard.
			rowScope:Connect(button.MouseMoved, function()
				if slot.Index:get() ~= selected:get() and slots[slot.Index:get()] == slot then
					onHovered(slot.Item:get(), slot.Index:get())
				end
			end)
		elseif options.OnActivated then
			-- Lists where hovering selects show that with the marker instead.
			Interaction.wash(rowScope, button)
		end
		options.CreateRow(rowScope, {
			Button = button,
			Item = slot.Item,
			Index = slot.Index,
			Selected = State.computed(rowScope, { slot.Index, selected }, function(own, marked)
				return own == marked
			end),
		})
		Fade(rowScope, button, opacity.Value)
		return slot
	end

	--- Takes a row out of use.
	local function release(slot: Slot)
		slot.Button.Visible = false
		slot.Opacity:Jump(1)
		slot.Offset:Jump(Vector2.zero)
		table.insert(spare, slot)
	end

	--- How far down the list is, in the units of the rows.
	local scroll = Motion.spring(scope, 0, Motion.Size)

	--- Gives an index a row, at its place at once.
	local function place(index: number): Slot
		local item = items:get()[index]
		local slot = table.remove(spare) or createSlot(item, index)
		State.batch(function()
			slot.Item:set(item)
			slot.Index:set(index)
			slot.Top:Jump(topOf(index))
		end)
		slot.Button.Visible = true
		slot.Button.Interactable = options.OnActivated ~= nil
		slot.Button.Parent = root
		slot.Key = if keyOf then keyOf(item) else nil
		slots[index] = slot
		return slot
	end

	local function visibleRange(): (number, number)
		return Window.range(
			#items:get(),
			rowHeight:get(),
			math.max(0, scroll.Value:get() - padding),
			viewHeight(),
			OVERSCAN
		)
	end

	--- Gives every index in view a row and takes back the others. The items are the same.
	local function scrolled()
		local first, last = visibleRange()
		for index, slot in slots do
			if index < first or index > last then
				slots[index] = nil
				release(slot)
			end
		end
		for index = first, last do
			if not slots[index] then
				place(index)
			end
		end
	end

	local function cascade()
		if Motion.Reduced:get() then
			return
		end
		local top = scroll.Value:get()
		local order = 0
		local count = #items:get()
		for position = 1, count do
			local index = if fromEnd:get() then count + 1 - position else position
			local slot = slots[index]
			if slot and topOf(index) + rowHeight:get() > top then
				order += 1
				local delay = math.min(order, MAX_CASCADE) * Motion.STAGGER
				slot.Opacity:Jump(0)
				slot.Offset:Jump(BELOW)
				slot.Opacity:To(1, Motion.after(delay, Motion.Fade))
				slot.Offset:To(Vector2.zero, Motion.after(delay, Motion.Open))
			end
		end
	end

	local function leave(slot: Slot)
		slot.Button.Interactable = false
		slot.Offset:To(ASIDE, Motion.Close)
		slot.Opacity:To(0, Motion.Vanish, function()
			release(slot)
		end)
	end

	--- Matches the rows with new items.
	local function changed()
		local list = items:get()
		local first, last = visibleRange()
		local before = slots
		slots = {}

		if keyOf then
			local byKey: { [any]: Slot } = {}
			for _, slot in before do
				byKey[slot.Key] = slot
			end
			local wasKnown = known
			known = {}
			for index, item in list do
				local key = keyOf(item)
				known[key] = true
				local slot = byKey[key]
				if slot and index >= first and index <= last then
					byKey[key] = nil
					slots[index] = slot
					State.batch(function()
						slot.Item:set(item)
						slot.Index:set(index)
					end)
					slot.Top:To(topOf(index))
				end
			end
			for key, slot in byKey do
				if known[key] then
					release(slot)
				else
					leave(slot)
				end
			end
			for index = first, last do
				if not slots[index] then
					local slot = place(index)
					if filled and not wasKnown[slot.Key] then
						slot.Opacity:Jump(0)
						slot.Offset:Jump(ASIDE)
						slot.Opacity:To(1)
						slot.Offset:To(Vector2.zero, Motion.Open)
					end
				end
			end
		else
			for index, slot in before do
				if index >= first and index <= last then
					slots[index] = slot
					slot.Item:set(list[index])
				else
					release(slot)
				end
			end
			for index = first, last do
				if not slots[index] then
					place(index)
				end
			end
		end

		if not filled and #list > 0 and last > 0 then
			filled = true
			cascade()
		end
	end

	-- What was last written to the list. Any other position means the player scrolled.
	local scrolledTo = 0
	local isPlayer = false
	--- While a window is larger than usual as it swings open, so is the canvas. Smaller ones cut the position
	--- off at the end.
	local function write()
		scrolledTo = math.round(scroll.Value:get() * math.max(1, Measure.scale(root)))
		root.CanvasPosition = Vector2.new(0, scrolledTo)
	end
	scope:Add(scroll.Value:onChange(function()
		if not isPlayer then
			write()
		end
	end))

	local function furthest(): number
		return math.max(0, contentHeight:get() - viewHeight())
	end

	--- Goes back to where the list starts.
	local function rewind()
		scroll:Jump(if fromEnd:get() then furthest() else 0)
		write()
	end

	local function show(index: number, instantly: boolean?)
		local from, to = topOf(index) - padding, topOf(index) + rowHeight:get() + padding
		local target = math.min(Window.reveal(from, to, scroll:Target(), viewHeight()), furthest())
		if instantly then
			scroll:Jump(target)
		elseif target ~= scroll:Target() then
			scroll:To(target)
		end
	end

	--- Moves the marker to the selected row.
	local function mark(instantly: boolean?)
		local index = selected:get()
		if index and index <= #items:get() then
			range:set({ Start = topOf(index), Size = rowHeight:get(), Instantly = instantly })
		else
			range:set(nil)
		end
	end

	scope:Connect(root:GetPropertyChangedSignal("CanvasPosition"), function()
		local position = root.CanvasPosition.Y
		if math.abs(position - scrolledTo) >= 1 then
			-- Only taken note of. Writing a position back would cut off a flick on touch screens.
			isPlayer = true
			scroll:Jump(position / math.min(1, Measure.scale(root)))
			isPlayer = false
			scrolledTo = position
		end
		scrolled()
	end)
	scope:Connect(root:GetPropertyChangedSignal("AbsoluteWindowSize"), function()
		-- A smaller list must not cut off the marked row, unless the player scrolled away from it.
		local index = selected:get()
		if fromEnd:get() then
			rewind()
		end
		if index and slots[index] then
			show(index, true)
		end
		if filled then
			scrolled()
		else
			changed()
		end
	end)
	scope:Add(items:onChange(function()
		if scroll:Target() > furthest() then
			scroll:Jump(furthest())
		end
		changed()
		mark(true)
		if fromEnd:get() then
			rewind()
		end
	end))
	scope:Add(fromEnd:onChange(rewind))
	scope:Add(contentHeight:onChange(function()
		-- The canvas only has room for the new items by now.
		if fromEnd:get() then
			rewind()
		end
	end))
	scope:Add(rowHeight:onChange(function()
		for index, slot in slots do
			slot.Top:Jump(topOf(index))
		end
		scrolled()
		mark(true)
	end))
	scope:Add(selected:onChange(function(index: number?)
		if index and index <= #items:get() then
			show(index)
		end
		mark()
	end))
	changed()
	mark(true)

	return {
		Root = root,
		ContentHeight = contentHeight,
		Cascade = cascade,
		ScrollToTop = rewind,
	}
end, { "Root", "ContentHeight", "ScrollToTop", "Cascade" })
