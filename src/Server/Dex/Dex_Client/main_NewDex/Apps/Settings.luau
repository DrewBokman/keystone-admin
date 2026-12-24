--!nonstrict
-- Settings reset when Dex is closed

local Checkbox = require(script.Parent.Parent.Components.Checkbox)
local Corner = require(script.Parent.Parent.Components.Corner)
local Label = require(script.Parent.Parent.Components.Label)
local Motion = require(script.Parent.Parent.Theme.Motion)
local New = require(script.Parent.Parent.Core.New)
local PropertyTypes = require(script.Parent.Parent.Stores.PropertyTypes)
local SegmentedControl = require(script.Parent.Parent.Components.SegmentedControl)
local State = require(script.Parent.Parent.Core.State)
local TextField = require(script.Parent.Parent.Components.TextField)
local Theme = require(script.Parent.Parent.Theme)

local DEFINITIONS = {
	{
		Category = "Explorer",
		Settings = {
			{ Name = "Sorting", Text = "Sort instances", Type = "boolean" },
			{ Name = "AutoUpdateSearch", Text = "Keep search results up to date", Type = "boolean" },
			{ Name = "ClickToSelect", Text = "Select parts by clicking them", Type = "boolean" },
			{ Name = "PartSelectionBox", Text = "Outline selected parts", Type = "boolean" },
			{ Name = "GuiSelectionBox", Text = "Outline selected UI", Type = "boolean" },
			{ Name = "CopyPathUseGetChildren", Text = "Paths by index if names repeat", Type = "boolean" },
			{ Name = "TeleportToOffset", Text = "Teleport offset", Type = "Vector3" },
		},
	},
	{
		Category = "Properties",
		Settings = {
			{ Name = "ShowAttributes", Text = "Show attributes", Type = "boolean" },
			{ Name = "ShowDeprecated", Text = "Show deprecated properties", Type = "boolean" },
			{ Name = "ShowHidden", Text = "Show hidden properties", Type = "boolean" },
			{ Name = "NumberRounding", Text = "Decimals shown", Type = "number", Min = 0, Max = 10 },
			{ Name = "MaxConflictCheck", Text = "Instances compared", Type = "number", Min = 1, Max = 500 },
			{ Name = "MaxAttributes", Text = "Attributes shown", Type = "number", Min = 1, Max = 500 },
		},
	},
	{
		Category = "ScriptEditor",
		Title = "Script editor",
		Extension = "CodeExecution",
		Settings = {
			{
				Name = "SuggestWhileTyping",
				Text = "Suggest while typing",
				Tip = "Shows suggestions as you type. Off, press Ctrl+Space for them.",
				Type = "boolean",
			},
			{
				Name = "InlineSuggestions",
				Text = "Show the suggestion after the caret",
				Tip = "Shows the rest of the chosen suggestion faded after the caret. Tab fills it in.",
				Type = "boolean",
			},
			{
				Name = "AutoEnd",
				Text = "Add end after blocks",
				Tip = "Enter after a line that starts a block, such as if, for or function, adds its end.",
				Type = "boolean",
			},
			{
				Name = "AutoCloseBrackets",
				Text = "Close brackets",
				Tip = "Typing an opening bracket adds the closing one.",
				Type = "boolean",
			},
			{
				Name = "AutoCloseQuotes",
				Text = "Close quotes",
				Tip = "Typing a quote adds the closing one.",
				Type = "boolean",
			},
			{
				Name = "IndentGuides",
				Text = "Show indent guides",
				Tip = "Draws a faint line at each level of indentation.",
				Type = "boolean",
			},
		},
	},
}

local ROW_HEIGHT = 32
-- Pixels for the control on the right of a row
local FIELD = 140
local CHECKBOX = 28
-- Seconds the pointer rests on a setting before its explanation shows, and pixels between the two
local TIP_DELAY = 0.4
local TIP_GAP = 4

--- context: Settings, Opened (State), OnChanged(category, name) and Extensions, the folder with the extensions that
--- this copy of Dex has. The settings of one that it lacks are left out. Resting the pointer on a setting with a Tip
--- shows that.
return function(scope, content: Frame, context)
	local list = New(scope, "ScrollingFrame", {
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarImageColor3 = Theme.color("Border"),
		ScrollBarThickness = 6,
		Size = UDim2.fromScale(1, 1),
		Parent = content,
	}, {
		New(scope, "UIListLayout"),
		New(scope, "UIPadding", {
			PaddingBottom = UDim.new(0, 12),
			PaddingLeft = UDim.new(0, 14),
			PaddingRight = UDim.new(0, 14),
		}),
	})
	local tipText = Label(scope, {
		Name = "TipText",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		TextSize = Theme.Text.Small,
		TextTruncate = Enum.TextTruncate.None,
		TextWrapped = true,
	})
	local tip = New(scope, "Frame", {
		Name = "Tip",
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.color("SurfaceRaised"),
		BackgroundTransparency = 0,
		Visible = false,
		ZIndex = 10,
		Parent = content,
	}, {
		New(scope, "UIPadding", {
			PaddingBottom = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
			PaddingTop = UDim.new(0, 6),
		}),
		tipText,
	})
	Corner(scope, tip, "Small", "Border")
	-- The row whose explanation shows, or will once the pointer has rested on it
	local tipFor: GuiObject? = nil
	local function hideTip()
		tipFor = nil
		tip.Visible = false
	end
	local function explain(frame: GuiObject, text: string)
		scope:Connect(frame.MouseEnter, function()
			tipFor = frame
			task.delay(TIP_DELAY, function()
				if tipFor ~= frame or scope:IsDestroyed() then
					return
				end
				tipText.Text = text
				local place, height = frame.AbsolutePosition - content.AbsolutePosition, frame.AbsoluteSize.Y
				tip.Position = UDim2.fromOffset(place.X, place.Y + height + TIP_GAP)
				tip.Size = UDim2.fromOffset(frame.AbsoluteSize.X, 0)
				tip.Visible = true
				-- Above the setting where it doesn't fit below, which is known once it has its size
				task.defer(function()
					local bottom = place.Y + height + TIP_GAP + tip.AbsoluteSize.Y
					if tipFor == frame and bottom > content.AbsoluteSize.Y then
						tip.Position = UDim2.fromOffset(place.X, place.Y - TIP_GAP - tip.AbsoluteSize.Y)
					end
				end)
			end)
		end)
		scope:Connect(frame.MouseLeave, function()
			if tipFor == frame then
				hideTip()
			end
		end)
	end
	-- Scrolling moves the setting away from its explanation
	scope:Connect(list:GetPropertyChangedSignal("CanvasPosition"), hideTip)

	local order = 0
	local function row(height)
		order += 1
		return New(scope, "Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, height), Parent = list })
	end
	local function heading(text)
		Label(scope, {
			Font = Theme.FontBold,
			Position = UDim2.fromOffset(0, 8),
			Size = UDim2.new(1, 0, 1, -8),
			Text = text,
			TextColor3 = Theme.color("TextMuted"),
			Parent = row(36),
		})
	end
	--- room is what the control on the right needs.
	local function setting(text, room: number)
		local frame = row(ROW_HEIGHT)
		Label(scope, { Size = UDim2.new(1, -room, 1, 0), Text = text, Parent = frame })
		return frame
	end
	local function checkbox(frame, value, onToggled)
		Checkbox(scope, {
			Value = value,
			OnToggled = onToggled,
			Props = { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Parent = frame },
		})
	end

	heading("Appearance")
	SegmentedControl(scope, {
		Choices = { "Dark", "Light" },
		Value = Theme.Mode,
		OnSelected = function(mode)
			Theme.Mode:set(mode)
		end,
		Props = {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(130, 26),
			Parent = setting("Theme", FIELD),
		},
	})
	checkbox(setting("Animations", CHECKBOX), Motion.Enabled, function(enabled)
		Motion.Enabled:set(enabled)
	end)

	for _, section in DEFINITIONS do
		local values = context.Settings[section.Category]
		if section.Extension and not context.Extensions:FindFirstChild(section.Extension) then
			continue
		end
		heading(section.Title or section.Category)
		for _, definition in section.Settings do
			local frame = setting(definition.Text, if definition.Type == "boolean" then CHECKBOX else FIELD)
			if definition.Tip then
				explain(frame, definition.Tip)
			end
			local function change(value)
				values[definition.Name] = value
				context.OnChanged(section.Category, definition.Name)
			end
			if definition.Type == "boolean" then
				local state = State.value(values[definition.Name])
				-- ShowAttributes can also be changed from Properties
				scope:Add(context.Opened:onChange(function()
					state:set(values[definition.Name])
				end))
				checkbox(frame, state, function(value)
					state:set(value)
					change(value)
				end)
				continue
			end

			local valueType = { Name = if definition.Type == "number" then "double" else definition.Type }
			local box
			local function show()
				box.Text = PropertyTypes.format(valueType, values[definition.Name], 3)
			end
			local _
			_, box = TextField(scope, {
				Props = {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(1, 0.5),
					Size = UDim2.fromOffset(130, Theme.Control),
					Parent = frame,
				},
				OnSubmit = function(text)
					local parsed = PropertyTypes.parse(valueType, text)
					if definition.Type == "number" and parsed then
						parsed = if parsed == parsed
							then math.clamp(math.round(parsed :: any), definition.Min, definition.Max)
							else nil
					end
					if parsed ~= nil and parsed ~= values[definition.Name] then
						change(parsed)
					end
					show()
				end,
			})
			show()
		end
	end
end
