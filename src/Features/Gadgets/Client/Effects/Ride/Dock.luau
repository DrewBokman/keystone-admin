--!strict
--[[
	Where the bars of gadgets are: at the lower edge of the screen, over the bar with the tools and the button to jump, one above
	the other when somebody has several.

		local bar = Dock.Bar(scope, { Name = "Fuel", Order = 1, IsShown = isShown, Content = function(row) ... end })

	A bar is as wide as what is in it. It slides in and out.
]]

local Players = game:GetService("Players")

local Button = require("@Client/Components/Button")
local Device = require("@Client/Core/Device")
local Interaction = require("@Client/Components/Interaction")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local Signs = require("@Client/Effects/Surge/Signs")
local State = require("@Client/Core/State")
local Surface = require("@Client/Components/Surface")
local Theme = require("@Client/Theme")

export type Options = {
	Name: string,
	--- Lower ones are further down.
	Order: number,
	IsShown: State.State<boolean>,
	--- What is in it, in a row.
	Content: { Instance },
	--- Whether fingers need room in it: with buttons that Hold and Tap make.
	HasButtons: boolean?,
}

local Dock = {}

--- Pixels from the bottom, also on a screen that isn't high, so that the character in its middle stays in sight, between two bars, and that one slides.
local OVER, LOW, GAP, RISES = 100, 78, 8, 18
--- Below this many pixels a screen isn't high. And pixels up to over a sign, such as that of the air under water.
local SHORT, SIGN = 500, 66
local HEIGHT, PADDING = 40, 14

local layer: ScreenGui? = nil
local list: Frame? = nil
local inside: Scope.Scope? = nil
local count = 0

local function open(): Frame
	count += 1
	if list and layer and layer.Parent then
		return list
	end
	local own = Scope.new()
	inside = own
	local gui: ScreenGui = New(own, "ScreenGui", {
		Name = "KeystoneRide",
		-- Below everything else of Keystone.
		DisplayOrder = 898,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	layer = gui
	local made: Frame = New(own, "Frame", {
		Name = "Bars",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = State.computed(own, { Device.Viewport, Signs }, function(size, signs)
			return UDim2.new(
				0.5,
				0,
				1,
				-(if size.Y < SHORT then LOW else OVER) - (if signs > 0 then SIGN else 0)
			)
		end),
		AutomaticSize = Enum.AutomaticSize.XY,
		Parent = gui,
	}, {
		New(own, "UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, GAP),
		}),
	})
	list = made
	return made
end

local function close()
	count -= 1
	if count == 0 and inside then
		inside:Destroy()
		inside, layer, list = nil, nil, nil
	end
end

--- Whether a touch screen is used, as a state that lives as long as the scope.
function Dock.Touch(scope: Scope.Scope): State.State<boolean>
	return State.computed(scope, { Device.Input }, function(now)
		return now == "touch"
	end)
end

--- What a key is called on what the player uses, for a KeyHint.
function Dock.Key(scope: Scope.Scope, keyboard: string, gamepad: string): State.State<string>
	return State.computed(scope, { Device.Input }, function(now)
		return if now == "gamepad" then gamepad else keyboard
	end)
end

function Dock.Bar(scope: Scope.Scope, options: Options): Frame
	local parent = open()
	scope:Add(close)
	local isTouch = Dock.Touch(scope)
	local width = State.value(0)
	local shown = Motion.fade(scope, 0, Motion.Open)
	local function follow(isShown: boolean)
		shown:To(if isShown then 1 else 0, if isShown then Motion.Open else Motion.Close)
	end
	scope:Add(options.IsShown:observe(follow))
	local height = State.computed(scope, { isTouch }, function(touch)
		return if touch and options.HasButtons then Theme.TOUCH_TARGET + 12 else HEIGHT
	end)
	--- Keeps its place in the list, while what is in it slides.
	local place: Frame = New(scope, "Frame", {
		Name = options.Name,
		LayoutOrder = -options.Order,
		Size = State.computed(scope, { width, height, shown.Value }, function(pixels, high, value)
			return UDim2.fromOffset(pixels, math.round(high * math.clamp(value * 2, 0, 1)))
		end),
		Visible = State.computed(scope, { shown.Value }, function(value)
			return value > 0.02
		end),
		Parent = parent,
	})
	local content: Frame
	local surface = Surface(scope, {
		Visible = options.IsShown,
		Props = {
			Name = "Bar",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = State.computed(scope, { shown.Value }, function(value)
				return UDim2.new(0.5, 0, 1, math.round((1 - value) * RISES))
			end),
			Size = State.computed(scope, { width, height }, function(pixels, high)
				return UDim2.fromOffset(pixels, high)
			end),
			Parent = place,
		},
	})
	local children = table.clone(options.Content)
	table.insert(children, Shape.row(scope, 3))
	table.insert(children, Shape.padding(scope, 0, PADDING / 4))
	content = New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Changed = {
			AbsoluteSize = function()
				width:set(content.AbsoluteSize.X)
			end,
		},
		Parent = surface.Body,
	}, children)
	return content
end

--- A button that only a touch screen has, and that can be held down. IsDown says whether a finger is on it.
function Dock.Hold(
	scope: Scope.Scope,
	label: string,
	order: number,
	isDown: State.State<boolean>,
	variant: Button.Variant?
): Instance
	local button = Button(scope, {
		Label = label,
		Variant = variant or "secondary",
		OnActivated = function() end,
		Props = {
			Name = label,
			LayoutOrder = order,
			Size = UDim2.fromOffset(92, Theme.TOUCH_TARGET),
			Visible = Dock.Touch(scope),
		},
	})
	local state = Interaction.watch(scope, button).State
	scope:Add(state:observe(function(now)
		isDown:set(now == "pressed")
	end))
	return button
end

--- One that does something once.
function Dock.Press(
	scope: Scope.Scope,
	label: State.Can<string>,
	order: number,
	run: () -> (),
	variant: Button.Variant?
): Instance
	return Button(scope, {
		Label = label,
		Variant = variant or "secondary",
		OnActivated = run,
		Props = {
			Name = if type(label) == "string" then label else "Press",
			LayoutOrder = order,
			Size = UDim2.fromOffset(92, Theme.TOUCH_TARGET),
			Visible = Dock.Touch(scope),
		},
	})
end

return Dock
