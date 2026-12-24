--!strict
--[[
	A number with buttons that make it smaller and larger. It can be typed as well.

		NumberField(scope, {
			Value = days,                       -- a state of the caller, which decides
			Show = function(value) return `{value} days` end,
			Min = 0,
			Max = 365,
			OnChanged = function(value) days:set(value) end,
		})

	It shows the text of Show, and only the number while somebody types. What isn't a number is passed on as the text
	that it is, for the caller to say what is wrong with it. So is a number outside of Min and Max, which are only for
	the buttons.
]]

local Client = script.Parent.Parent
local IconButton = require(script.Parent.IconButton)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- A number, or whatever was typed.
	Value: State.State<any>,
	Show: ((value: any) -> string)?,
	Min: number?,
	Max: number?,
	--- What a button adds or takes away. Defaults to 1.
	Step: number?,
	--- 0 is allowed although it is less than Min. The button goes there from Min.
	HasZero: boolean?,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	Invalid: State.State<boolean>?,
	OnChanged: (value: any) -> (),
	Props: New.Properties?,
}

local MAX_LENGTH = 20

--- A number as somebody would type it.
local function write(value: any): string
	return if type(value) == "number" then OptionRules.WriteNumber(value) else tostring(value or "")
end

--- Fills the width it is given unless Props has a Size.
return Theme.component("NumberField", function(scope: Scope.Scope, options: Options): Frame
	local value = options.Value
	local step = options.Step or 1
	local min, max = options.Min or -math.huge, options.Max or math.huge
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local focused = State.value(false)

	--- Where a button leads: the next step in a direction, or nil at the end.
	local function getNext(current: any, direction: number): number?
		if type(current) ~= "number" then
			return nil
		elseif options.HasZero and direction > 0 and current == 0 and min > 0 then
			return min
		elseif options.HasZero and direction < 0 and current <= min and min > 0 then
			return if current > 0 then 0 else nil
		end
		-- Goes along the steps, whatever was typed before.
		local steps = current / step
		local to = if direction > 0
			then (math.floor(steps + 1e-6) + 1) * step
			else (math.ceil(steps - 1e-6) - 1) * step
		to = math.clamp(tonumber(string.format("%.10g", to)) :: number, min, max)
		return if (to - current) * direction > 0 then to else nil
	end

	local function button(name: "Plus" | "Minus", label: string, direction: number): GuiObject
		local isOver = State.computed(scope, { value, disabled }, function(current, off)
			return off or getNext(current, direction) == nil
		end)
		return IconButton(scope, {
			Icon = name,
			IconSize = 12,
			Label = label,
			Radius = "Chip",
			OnActivated = function()
				local to = getNext(value:get(), direction)
				if to then
					options.OnChanged(to)
				end
			end,
			Props = {
				AnchorPoint = Vector2.new(if direction > 0 then 1 else 0, 0.5),
				Position = UDim2.new(if direction > 0 then 1 else 0, if direction > 0 then -3 else 3, 0.5, 0),
				Size = State.computed(scope, { Theme.Control }, function(height)
					return UDim2.fromOffset(height - 6, height - 6)
				end),
				Visible = State.computed(scope, { isOver }, function(over)
					return not over
				end),
			},
		})
	end

	local box: TextBox
	local function show()
		if focused:get() then
			return
		end
		local current = value:get()
		box.Text = if options.Show and type(current) == "number"
			then options.Show(current)
			else write(current)
	end
	box = New(scope, "TextBox", {
		Name = "Input",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, -height * 2, 1, 0)
		end),
		Position = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(height, 0)
		end),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = State.computed(
			scope,
			{ disabled, Theme.color("Text"), Theme.color("Faint") },
			function(off, normal, faint): Color3
				return if off then faint else normal
			end
		),
		TextSize = Theme.textSize("Body"),
		FontFace = Theme.font("Medium"),
		TextEditable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		ClipsDescendants = true,
		SelectionImageObject = Shape.selection(scope, "Chip"),
		On = {
			Focused = function()
				focused:set(true)
				box.Text = write(value:get())
				box.SelectionStart = 1
				box.CursorPosition = #box.Text + 1
			end,
			FocusLost = function()
				focused:set(false)
				show()
			end,
		},
		Changed = {
			Text = function()
				if not focused:get() then
					return
				elseif #box.Text > MAX_LENGTH then
					box.Text = string.sub(box.Text, 1, MAX_LENGTH)
					return
				end
				-- Some keyboards only have a comma.
				local text = string.gsub(string.gsub(box.Text, ",", "."), "%s", "")
				local number = tonumber(text)
				local typed: any = if number
						and number == number
						and string.match(text, "^%-?[%d%.]+$")
					then number
					else box.Text
				if typed ~= value:get() then
					options.OnChanged(typed)
				end
			end,
		},
	})
	scope:Add(value:observe(show))

	local line = State.computed(scope, {
		focused,
		options.Invalid or State.value(false),
		Theme.color("Accent"),
		Theme.color("Danger"),
		Theme.color("Line"),
	}, function(active, invalid, accent, danger, rest): Color3
		return if invalid then danger elseif active then accent else rest
	end)
	return New(scope, "Frame", {
		Name = "NumberField",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		button("Minus", "Less", -1),
		box :: Instance,
		button("Plus", "More", 1),
	}, options.Props)
end)
