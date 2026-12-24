--!nonstrict
--- The suggestions below the caret of an editor. See CodeEditor for what a kit is.

local ROWS = 8
local ROW_HEIGHT = 22
local MARGIN = 4
local WIDTH = 320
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

--- Lies in the overlay. Below and above are where it opens, depending on the space left.
return function(parentScope, kit, overlay: ScreenGui, onAccept)
	local New, color = kit.New, kit.Color
	local scope = parentScope:Child()

	local function label(font, textSize, properties)
		properties.TextSize = textSize
		properties.TextTruncate = Enum.TextTruncate.AtEnd
		properties.TextColor3 = properties.TextColor3 or color("Text")
		for property, value in font do
			properties[property] = value
		end
		return New(scope, "TextLabel", properties)
	end

	local items, selected, first = {}, 1, 1
	local popup = nil
	local rowHeight = kit.RowHeight or ROW_HEIGHT
	local visible = ROWS
	local rows = {}
	local anchorBelow, anchorAbove = Vector2.zero, Vector2.zero

	local function create()
		popup = New(scope, "Frame", {
			Name = "Suggestions",
			BackgroundColor3 = color("Popup"),
			BackgroundTransparency = 0,
			Visible = false,
			ZIndex = 50,
			Parent = overlay,
		})
		kit.Corner(scope, popup, true)
		for index = 1, ROWS do
			local button = New(scope, "TextButton", {
				BackgroundColor3 = color("Selected"),
				Position = UDim2.fromOffset(MARGIN, MARGIN + (index - 1) * rowHeight),
				Size = UDim2.new(1, -MARGIN * 2, 0, rowHeight),
				ZIndex = 51,
				Parent = popup,
				On = {
					Activated = function()
						local item = items[first + index - 1]
						if item then
							onAccept(item)
						end
					end,
				},
			})
			kit.Corner(scope, button, false)
			rows[index] = {
				Button = button,
				Badge = label(kit.Mono, kit.SmallSize, {
					Size = UDim2.new(0, 22, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Center,
					ZIndex = 52,
					Parent = button,
				}),
				Label = label(kit.Mono, kit.TextSize, {
					Position = UDim2.fromOffset(24, 0),
					Size = UDim2.new(1, -120, 1, 0),
					ZIndex = 52,
					Parent = button,
				}),
				Detail = label(kit.Small, kit.SmallSize, {
					Position = UDim2.new(1, -96, 0, 0),
					Size = UDim2.new(0, 90, 1, 0),
					TextColor3 = color("Dim"),
					TextXAlignment = Enum.TextXAlignment.Right,
					ZIndex = 52,
					Parent = button,
				}),
			}
		end
	end

	local function draw()
		-- Below the caret, unless there is more room above it.
		local screen = overlay.AbsoluteSize
		local bottom = if kit.GetBottom then kit.GetBottom() else screen.Y
		local below, above = bottom - MARGIN - anchorBelow.Y, anchorAbove.Y - MARGIN
		local wanted = math.min(ROWS, #items) * rowHeight + MARGIN * 2
		local isAbove = wanted > below and above > below
		local room = if isAbove then above else below
		visible = math.clamp((room - MARGIN * 2) // rowHeight, 1, ROWS)
		if selected < first then
			first = selected
		elseif selected >= first + visible then
			first = selected - visible + 1
		end
		for index, row in rows do
			local item = if index <= visible then items[first + index - 1] else nil
			row.Button.Visible = item ~= nil
			if item then
				local badge = BADGES[item.Kind] or { "?", "Muted" }
				row.Badge.Text = badge[1]
				row.Badge.TextColor3 = color(badge[2]):get()
				row.Label.Text = item.Label
				row.Detail.Text = item.Detail or item.Kind or ""
				row.Button.BackgroundTransparency = if first + index - 1 == selected then 0 else 1
			end
		end
		local height = math.min(visible, #items) * rowHeight + MARGIN * 2
		local width = math.min(WIDTH, screen.X - MARGIN * 2)
		popup.Position = UDim2.fromOffset(
			math.clamp(anchorBelow.X - 28, MARGIN, math.max(MARGIN, screen.X - width - MARGIN)),
			if isAbove then anchorAbove.Y - height else anchorBelow.Y
		)
		popup.Size = UDim2.fromOffset(width, height)
		popup.Visible = true
	end
	for _, state in kit.Restyled do
		scope:Add(state:onChange(function()
			if popup and popup.Visible then
				draw()
			end
		end))
	end

	local controller = {}

	function controller.Show(list, below: Vector2, above: Vector2)
		if not popup then
			create()
		end
		items, selected, first = list, 1, 1
		-- They are points of the screen, which the overlay may not start at.
		local origin = overlay.AbsolutePosition
		anchorBelow, anchorAbove = below - origin, above - origin
		draw()
	end

	function controller.Hide()
		items = {}
		if popup then
			popup.Visible = false
		end
	end

	function controller.Move(step: number)
		if #items > 0 then
			selected = ((selected - 1 + step) % #items) + 1
			draw()
		end
	end

	function controller.Selected()
		return items[selected]
	end

	return controller
end
