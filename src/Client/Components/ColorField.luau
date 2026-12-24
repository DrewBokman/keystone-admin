--!strict
--[[
	A colour, written as "#RRGGBB" or picked from an area that opens below.

		ColorField(scope, {
			Value = color,                       -- a state: the colour as text, or nil for none
			None = "Each theme's own",           -- leave it out when there has to be a colour
			OnChanged = function(text) color:set(text) end,
		})

	Anything that is typed is passed on, for the caller to say what is wrong with it.
]]

local Client = script.Parent.Parent
local Button = require(script.Parent.Button)
local Input = require(Client.Core.Input)
local Interaction = require(script.Parent.Interaction)
local New = require(Client.Core.New)
local Reveal = require(script.Parent.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local TextField = require(script.Parent.TextField)
local Theme = require(Client.Theme)

type Scope = Scope.Scope

export type Options = {
	Value: State.State<string?>,
	--- What it is called when there is no colour. Adds a button for that.
	None: string?,
	--- What the colour is then. Without it the field stays empty.
	Without: State.State<Color3>?,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	Invalid: State.State<boolean>?,
	OnChanged: (color: string?) -> (),
	Props: New.Properties?,
}

--- Hue, saturation and value, each from 0 to 1.
type Mix = { Hue: number, Saturation: number, Value: number }

local FIELD_WIDTH = 132
local AREA_HEIGHT = 132
local HUE_HEIGHT = 16
local HANDLE = 16
local PRESET = 28
--- The picker doesn't get wider than this.
local MAX_WIDTH = 360
--- Colours of the theme that are offered.
local PRESETS = { "Accent", "Series1", "Series2", "Series3", "Series4", "Series5", "Series6", "Secondary" }

local function toMix(color: Color3): Mix
	local hue, saturation, value = color:ToHSV()
	return { Hue = hue, Saturation = saturation, Value = value }
end

local function toColor(mix: Mix): Color3
	return Color3.fromHSV(mix.Hue, mix.Saturation, mix.Value)
end

local function toText(color: Color3): string
	return `#{string.upper(color:ToHex())}`
end

--- A ring that shows where in an area a colour is.
local function handle(scope: Scope, position: State.State<UDim2>, color: State.State<Color3>): Frame
	return New(scope, "Frame", {
		Name = "Handle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = UDim2.fromOffset(HANDLE, HANDLE),
		BackgroundColor3 = color,
		BackgroundTransparency = 0,
		ZIndex = 3,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIStroke", {
			Color = Color3.new(1, 1, 1),
			Thickness = 2,
		}),
	})
end

--- Calls back with where in an object the pointer is, from 0 to 1, from the press on until it is let go.
local function follow(scope: Scope, area: TextButton, moved: (at: Vector2, isDone: boolean) -> ())
	local dragging = scope:Child()
	scope:Connect(area.InputBegan, function(input: InputObject)
		if not Input.isPrimary(input) then
			return
		end
		dragging:Clear()
		local start = Vector2.new(input.Position.X, input.Position.Y)
		local function tell(delta: Vector2, isDone: boolean)
			local at = (start + delta - area.AbsolutePosition) / area.AbsoluteSize
			moved(Vector2.new(math.clamp(at.X, 0, 1), math.clamp(at.Y, 0, 1)), isDone)
		end
		tell(Vector2.zero, false)
		Input.drag(dragging, input, {
			OnMove = function(delta)
				tell(delta, false)
			end,
			OnEnd = function(delta)
				tell(delta, true)
			end,
		})
	end)
end

--- The area with every shade of a hue, the hues below it, and a few colours of the theme.
local function picker(
	scope: Scope,
	mix: State.State<Mix>,
	choose: (mix: Mix, isDone: boolean) -> (),
	parent: Frame
)
	local color = State.computed(scope, { mix }, toColor)
	local hue = State.computed(scope, { mix }, function(current: Mix)
		return Color3.fromHSV(current.Hue, 1, 1)
	end)
	local area: TextButton = New(scope, "TextButton", {
		Name = "Shades",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, AREA_HEIGHT),
		BackgroundColor3 = hue,
		BackgroundTransparency = 0,
		Selectable = false,
	}, {
		Shape.corner(scope, "Control"),
		New(scope, "Frame", {
			Name = "White",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0,
		}, {
			Shape.corner(scope, "Control"),
			New(scope, "UIGradient", { Transparency = NumberSequence.new(0, 1) }),
		}),
		New(scope, "Frame", {
			Name = "Black",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0,
			ZIndex = 2,
		}, {
			Shape.corner(scope, "Control"),
			New(scope, "UIGradient", { Transparency = NumberSequence.new(1, 0), Rotation = 90 }),
		}),
		handle(
			scope,
			State.computed(scope, { mix }, function(current: Mix)
				return UDim2.fromScale(current.Saturation, 1 - current.Value)
			end),
			color
		),
	})
	follow(scope, area, function(at, isDone)
		choose({ Hue = mix:get().Hue, Saturation = at.X, Value = 1 - at.Y }, isDone)
	end)

	local keypoints: { ColorSequenceKeypoint } = {}
	for index = 0, 6 do
		keypoints[index + 1] = ColorSequenceKeypoint.new(index / 6, Color3.fromHSV(index / 6 % 1, 1, 1))
	end
	local hues: TextButton = New(scope, "TextButton", {
		Name = "Hues",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, HUE_HEIGHT),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		Selectable = false,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIGradient", { Color = ColorSequence.new(keypoints) }),
		handle(
			scope,
			State.computed(scope, { mix }, function(current: Mix)
				return UDim2.fromScale(current.Hue, 0.5)
			end),
			hue
		),
	})
	follow(scope, hues, function(at, isDone)
		local current = mix:get()
		-- Grey has no hue, so there would be nothing to see.
		local isGrey = current.Saturation < 0.05 or current.Value < 0.05
		choose({
			-- The end is the same red as the start, and would jump there.
			Hue = math.min(at.X, 0.999),
			Saturation = if isGrey then 0.7 else current.Saturation,
			Value = if isGrey then 0.8 else current.Value,
		}, isDone)
	end)

	local row: Frame = New(scope, "Frame", {
		Name = "Presets",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.row(scope, 2, { Wraps = true }) })
	for index, name in PRESETS do
		local preset = Theme.color(name)
		local button: TextButton = New(scope, "TextButton", {
			Name = name,
			LayoutOrder = index,
			Size = UDim2.fromOffset(PRESET, PRESET),
			SelectionImageObject = Shape.selection(scope, "Round"),
			On = {
				Activated = function()
					choose(toMix(preset:get()), true)
				end,
			},
			Parent = row,
		})
		local interaction = Interaction.watch(scope, button)
		New(scope, "Frame", {
			Name = "Face",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = preset,
			BackgroundTransparency = 0,
			Parent = button,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIScale", { Scale = interaction.Scale }),
		})
	end

	New(scope, "Frame", {
		Name = "Picker",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		New(scope, "UISizeConstraint", { MaxSize = Vector2.new(MAX_WIDTH, math.huge) }),
		-- The handles and outlines reach over the edges.
		Shape.padding(scope, 3, 2, 1, 2),
		Shape.column(scope, 3),
		area,
		hues,
		row,
	})
end

--- As high as it needs to be, and as wide as its parent unless Props has a Size.
return Theme.component("ColorField", function(scope: Scope, options: Options): Frame
	local value = options.Value
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local isOpen = State.value(false)
	scope:Add(disabled:onChange(function()
		isOpen:set(false)
	end))

	--- What is drawn. It follows the pointer, and the value follows once that is let go.
	local mix = State.value(toMix(Theme.hex(value:get() or "") or Theme.color("Accent"):get()))
	local text = State.value(value:get() or "")
	scope:Add(value:onChange(function(new)
		text:set(new or "")
		local color = Theme.hex(new or "")
		if color and toText(toColor(mix:get())) ~= string.upper(new :: string) then
			mix:set(toMix(color))
		end
	end))
	scope:Add(text:onChange(function(typed)
		if typed ~= (value:get() or "") then
			local short = string.match(typed, "^%s*#?(%x%x%x%x%x%x)%s*$")
			options.OnChanged(
				if short then `#{string.upper(short)}` elseif typed == "" and options.None then nil else typed
			)
		end
	end))
	local function choose(new: Mix, isDone: boolean)
		mix:set(new)
		if isDone then
			options.OnChanged(toText(toColor(new)))
		end
	end

	local isSet = State.computed(scope, { value }, function(current)
		return Theme.hex(current or "") ~= nil
	end)
	local swatch: TextButton = New(scope, "TextButton", {
		Name = "Swatch",
		LayoutOrder = 1,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(height, height)
		end),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				isOpen:set(not isOpen:get())
			end,
		},
	})
	local interaction = Interaction.watch(scope, swatch)
	New(scope, "Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = State.computed(
			scope,
			{ mix, isSet, isOpen, options.Without or Theme.color("Raised") },
			function(current: Mix, set, open, rest): Color3
				return if set or open then toColor(current) else rest
			end
		),
		BackgroundTransparency = 0,
		Parent = swatch,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(
			scope,
			State.computed(scope, {
				isOpen,
				interaction.State,
				Theme.color("Accent"),
				Theme.color("Secondary"),
				Theme.color("Line"),
			}, function(open, state, accent, lit, rest): Color3
				return if open then accent elseif state ~= "rest" then lit else rest
			end)
		),
		New(scope, "UIScale", { Scale = interaction.Scale }),
	})
	local field = TextField(scope, {
		Text = text,
		Placeholder = options.None or "#RRGGBB",
		MaxLength = 20,
		Invalid = options.Invalid,
		Props = {
			LayoutOrder = 2,
			Interactable = State.computed(scope, { disabled }, function(off)
				return not off
			end),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.fromOffset(FIELD_WIDTH + (if options.None then 24 else 0), height)
			end),
		},
	})
	local children: { Instance } = {
		Shape.row(scope, 2),
		swatch,
		field.Root,
		Button(scope, {
			Label = State.computed(scope, { isOpen }, function(open)
				return if open then "Done" else "Pick"
			end),
			Variant = "ghost",
			Disabled = disabled,
			OnActivated = function()
				isOpen:set(not isOpen:get())
			end,
			Props = { Name = "Pick", LayoutOrder = 3 },
		}) :: Instance,
	}
	local root: Frame = New(scope, "Frame", {
		Name = "ColorField",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.column(scope, 0),
		New(scope, "Frame", {
			Name = "Line",
			LayoutOrder = 1,
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.new(1, 0, 0, height)
			end),
		}, children),
	}, options.Props)
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, parent)
			picker(own, mix, choose, parent)
		end,
		Props = { LayoutOrder = 2, Parent = root },
	})
	return root
end)
