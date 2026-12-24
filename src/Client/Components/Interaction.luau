--!strict
--[[
	Hover and press feedback for buttons, the same with mouse, touch and gamepad.

		local interaction = Interaction.watch(scope, button)
		interaction.State    -- "rest", "hover" or "pressed", to pick colours by
		interaction.Scale    -- for a UIScale on what should squash when pressed

	Interaction.wash lightens what is behind a row or quiet button instead of colouring it, so a
	selection underneath stays recognisable.
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Name = "rest" | "hover" | "pressed"

export type Interaction = { State: State.State<Name>, Scale: State.State<number> }

--- How small a button gets while it is held.
local PRESSED_SCALE = 0.94

--- Opacity of the tint over whatever is behind a row.
local WASH: { [string]: number } = { rest = 0, hover = 0.07, pressed = 0.13 }

local Interaction = {}

function Interaction.watch(scope: Scope.Scope, button: GuiButton): Interaction
	local over, down = State.value(false), State.value(false)
	local function leave()
		State.batch(function()
			over:set(false)
			down:set(false)
		end)
	end

	scope:Connect(button.MouseEnter, function()
		over:set(true)
	end)
	scope:Connect(button.MouseLeave, leave)
	scope:Connect(button.MouseButton1Down, function()
		down:set(true)
	end)
	scope:Connect(button.MouseButton1Up, function()
		down:set(false)
		if Device.Input:get() == "touch" then
			-- A finger that was lifted isn't hovering, though nothing says that it left.
			over:set(false)
		end
	end)
	-- A button that disappears under the pointer never hears that it left.
	scope:Connect(button:GetPropertyChangedSignal("Visible"), function()
		if not button.Visible then
			leave()
		end
	end)

	local state = State.computed(scope, { over, down }, function(isOver, isDown): Name
		return if isDown then "pressed" elseif isOver then "hover" else "rest"
	end)
	local scale = State.computed(scope, { down }, function(isDown)
		return if isDown then PRESSED_SCALE else 1
	end)
	return { State = state, Scale = Motion.follow(scope, scale, Motion.Press) }
end

--- Tints a button's own background while it is hovered or pressed.
function Interaction.wash(scope: Scope.Scope, button: GuiButton): Interaction
	local interaction = Interaction.watch(scope, button)
	local opacity = Motion.fade(scope, 0, Motion.Hover)
	scope:Add(interaction.State:onChange(function(state)
		opacity:To(WASH[state])
	end))
	-- A frame of its own, so that the button can have a background as well.
	New(scope, "Frame", {
		Name = "Wash",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		BackgroundColor3 = Theme.color("Text"),
		BackgroundTransparency = State.computed(scope, { opacity.Value }, function(value)
			return 1 - value
		end),
		Parent = button,
	}, { New(scope, "UICorner", { CornerRadius = Theme.radius("Control") }) })
	return interaction
end

return Interaction
