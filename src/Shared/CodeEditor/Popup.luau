--!nonstrict
--- The suggestions below the caret of an editor. See CodeEditor for what a kit is.

local UserInputService = game:GetService("UserInputService")

local ROWS = 8
local HIGH_ROWS = 4 -- Of rows as high as a finger, which would hide the code
local ROW_HEIGHT = 22
local MARGIN = 4
local WIDTH = 320
local SCROLL_BAR = 3
local WHEEL_ROWS = 3 -- Rows scrolled by a notch of the mouse wheel
local BADGES = {
	Local = { "L", "Global" },
	Parameter = { "P", "Global" },
	Loop = { "L", "Global" },
	Function = { "F", "Call" },
	Method = { "M", "Call" },
	Property = { "P", "Info" },
	Field = { "F", "Info" },
	Child = { "C", "String" },
	Event = { "E", "Warning" },
	Enum = { "E", "Number" },
	EnumItem = { "E", "Number" },
	Global = { "G", "Global" },
	Library = { "G", "Global" },
	String = { "S", "String" },
	Keyword = { "K", "Keyword" },
}

local function isPrimary(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

--[[
	The list of suggestions, which lies in the overlay. onAccept(item) runs when a row is clicked or tapped, and
	onReleased(), if given, after a press on the list ends, deferred so that a click is handled first. The mouse
	wheel and dragging a finger scroll the list.

	Returns { Show(list, below, above), Place(below, above), Hide, Move(step), Selected, IsPressed }. Below and
	above are points of the screen where it opens, depending on the space left.
]]
return function(parentScope, kit, overlay: ScreenGui, onAccept, onReleased: (() -> ())?)
	local New, color = kit.New, kit.Color
	local scope = parentScope:Child()

	local function label(name: string, font, textSize, properties)
		properties.Name = name
		properties.TextSize = textSize
		properties.TextTruncate = Enum.TextTruncate.AtEnd
		properties.TextColor3 = properties.TextColor3 or color("Text")
		properties.ZIndex = 53
		for property, value in font do
			properties[property] = value
		end
		return New(scope, "TextLabel", properties)
	end

	local items, selected, first = {}, 1, 1
	local popup, thumb = nil, nil
	local width = WIDTH
	local rowHeight = kit.RowHeight or ROW_HEIGHT
	local most = if rowHeight > ROW_HEIGHT then HIGH_ROWS else ROWS
	--- Rows that there is room for, up to that.
	local visible = most
	local rows = {}
	local anchorBelow, anchorAbove = Vector2.zero, Vector2.zero
	local pressing = 0 -- Presses on the list that haven't ended
	local dragged = false -- The last press scrolled the list, so it doesn't pick a row
	local wheel = 0 -- Wheel movement that hasn't scrolled a whole row yet

	-- The first row shown when the list is scrolled to the end
	local function lastFirst(): number
		return math.max(1, #items - visible + 1)
	end

	--- Places the list where it was asked for, with as many rows as there is room for.
	local function arrange()
		-- Below the caret, unless there is more room above it.
		local screen = overlay.AbsoluteSize
		local bottom = if kit.GetBottom then kit.GetBottom() else screen.Y
		local below, above = bottom - MARGIN - anchorBelow.Y, anchorAbove.Y - MARGIN
		local wanted = math.min(most, #items) * rowHeight + MARGIN * 2
		local isAbove = wanted > below and above > below
		local room = if isAbove then above else below
		visible = math.clamp((room - MARGIN * 2) // rowHeight, 1, most)
		local height = math.min(visible, #items) * rowHeight + MARGIN * 2
		width = math.min(WIDTH, screen.X - MARGIN * 2)
		popup.Position = UDim2.fromOffset(
			math.clamp(anchorBelow.X - 28, MARGIN, math.max(MARGIN, screen.X - width - MARGIN)),
			if isAbove then anchorAbove.Y - height else anchorBelow.Y
		)
		popup.Size = UDim2.fromOffset(width, height)
	end

	--- Draws the list. follow scrolls it so that the selected suggestion shows.
	local function draw(follow: boolean?)
		if follow then
			if selected < first then
				first = selected
			elseif selected >= first + visible then
				first = selected - visible + 1
			end
		end
		first = math.clamp(first, 1, lastFirst())
		for index, row in rows do
			local position = first + index - 1
			local item = if index <= visible then items[position] else nil
			row.Button.Visible = item ~= nil
			row.Highlight.Visible = item ~= nil and position == selected
			if item then
				local badge = BADGES[item.Kind] or { "?", "Muted" }
				row.Badge.Text = badge[1]
				row.Badge.TextColor3 = color(badge[2]):get()
				row.Label.Text = item.Label
				row.Detail.Text = item.Detail or item.Kind or ""
			end
		end
		popup.Visible = true
		-- Shows that there are more rows, and where these are
		thumb.Visible = #items > visible
		if #items > visible then
			local track = visible * rowHeight
			local size = math.max(12, track * visible / #items)
			thumb.Size = UDim2.fromOffset(SCROLL_BAR, size)
			thumb.Position = UDim2.fromOffset(
				width - SCROLL_BAR - 1,
				MARGIN + (track - size) * (first - 1) / (lastFirst() - 1)
			)
		end
	end

	-- Scrolls the list to start at a row, without moving the selection. A hidden list stays hidden.
	local function scrollTo(row: number)
		local target = math.clamp(row, 1, lastFirst())
		if target ~= first and #items > 0 then
			first = target
			draw()
		end
	end

	-- Counts a press on a row until it ends. A finger dragged up or down scrolls the list. The list stays in its place
	-- meanwhile: the press takes the focus from the text box and with it the keyboard from the screen, so the text
	-- gets more room and may move.
	local function onPressed(start: InputObject)
		pressing += 1
		dragged = false
		local from, origin = first, start.Position
		local isTouch = start.UserInputType == Enum.UserInputType.Touch
		local press = scope:Child()
		press:Connect(UserInputService.InputChanged, function(input)
			if not isTouch or input ~= start then
				return
			end
			local moved = math.round((origin.Y - input.Position.Y) / rowHeight)
			if moved ~= 0 or dragged then
				dragged = true
				scrollTo(from + moved)
			end
		end)
		press:Connect(UserInputService.InputEnded, function(input)
			-- Other fingers don't end a touch
			if input ~= start and (isTouch or input.UserInputType ~= start.UserInputType) then
				return
			end
			press:Destroy()
			pressing = math.max(0, pressing - 1)
			task.defer(function()
				if scope:IsDestroyed() then
					return
				end
				if pressing == 0 and popup.Visible then
					arrange()
					draw()
				end
				if onReleased then
					onReleased()
				end
			end)
		end)
	end

	local function onWheel(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			wheel -= input.Position.Z * WHEEL_ROWS
			local whole = if wheel > 0 then math.floor(wheel) else math.ceil(wheel)
			wheel -= whole
			scrollTo(first + whole)
		end
	end

	local function createRow(index: number)
		local position = UDim2.fromOffset(MARGIN, MARGIN + (index - 1) * rowHeight)
		local size = UDim2.new(1, -MARGIN * 2, 0, rowHeight)
		-- The selected row is painted under the button, which shows what is hovered
		local highlight = New(scope, "Frame", {
			Name = "SuggestionHighlight",
			BackgroundColor3 = color("Selected"),
			BackgroundTransparency = 0,
			Position = position,
			Size = size,
			Visible = false,
			ZIndex = 51,
			Parent = popup,
		})
		kit.Corner(scope, highlight)
		local button = New(scope, "TextButton", {
			Name = "Suggestion",
			Position = position,
			Size = size,
			ZIndex = 52,
			Parent = popup,
			On = {
				Activated = function()
					local item = items[first + index - 1]
					if item and not dragged then
						onAccept(item)
					end
				end,
				InputBegan = function(input)
					if isPrimary(input) then
						onPressed(input)
					end
				end,
				InputChanged = onWheel,
			},
		})
		kit.Corner(scope, button)
		kit.Hover(scope, button)
		rows[index] = {
			Button = button,
			Highlight = highlight,
			Badge = label("Kind", kit.Bold, kit.SmallSize, {
				Size = UDim2.new(0, 22, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = button,
			}),
			Label = label("Label", kit.Mono, kit.TextSize, {
				Position = UDim2.fromOffset(24, 0),
				Size = UDim2.new(1, -120, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = button,
			}),
			Detail = label("Detail", kit.Small, kit.SmallSize, {
				Position = UDim2.new(1, -96, 0, 0),
				Size = UDim2.new(0, 90, 1, 0),
				TextColor3 = color("Dim"),
				TextXAlignment = Enum.TextXAlignment.Right,
				Parent = button,
			}),
		}
	end

	local function create()
		popup = New(scope, "Frame", {
			Name = "Suggestions",
			BackgroundColor3 = color("Popup"),
			BackgroundTransparency = 0,
			Visible = false,
			ZIndex = 50,
			Parent = overlay,
		})
		kit.Corner(scope, popup, "PopupEdge")
		thumb = New(scope, "Frame", {
			Name = "ScrollThumb",
			BackgroundColor3 = color("Bar"),
			BackgroundTransparency = 0,
			Visible = false,
			ZIndex = 54,
			Parent = popup,
		})
		for index = 1, most do
			createRow(index)
		end
	end

	for _, state in kit.Restyled do
		scope:Add(state:onChange(function()
			if popup and popup.Visible then
				draw()
			end
		end))
	end

	local controller = {}

	local function setAnchors(below: Vector2, above: Vector2)
		-- They are points of the screen, which the overlay may not start at.
		local origin = overlay.AbsolutePosition
		anchorBelow, anchorAbove = below - origin, above - origin
	end

	--- Shows a list with its first item selected.
	function controller.Show(list, below: Vector2, above: Vector2)
		if not popup then
			create()
		end
		items, selected, first, wheel = list, 1, 1, 0
		setAnchors(below, above)
		arrange()
		draw()
	end

	--- Moves the list along with the text that it is at, or as soon as nobody presses it.
	function controller.Place(below: Vector2, above: Vector2)
		if popup and popup.Visible then
			setAnchors(below, above)
			if pressing == 0 then
				arrange()
				draw()
			end
		end
	end

	function controller.Hide()
		items = {}
		if popup then
			popup.Visible = false
		end
	end

	--- Moves the selection by step, wrapping around, and scrolls to it.
	function controller.Move(step: number)
		if #items > 0 then
			selected = ((selected - 1 + step) % #items) + 1
			draw(true)
		end
	end

	function controller.Selected()
		return items[selected]
	end

	--- Whether the list is being pressed, which takes the focus from the text box.
	function controller.IsPressed(): boolean
		return pressing > 0
	end

	return controller
end
