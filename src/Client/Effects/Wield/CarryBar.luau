--!strict
--[[
	Says what the player carries with a gravity gun, and how to throw it, move it and let go. With keys it is only a hint.
	On a touch screen it has the buttons for that.

		CarryBar(scope, { Name = "Bob", OnThrow = throw, OnDrop = drop })
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Device = require(Client.Core.Device)
local KeyHint = require(Client.Components.KeyHint)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

export type Options = {
	--- Who is carried, or nil for a thing.
	Name: string?,
	OnThrow: () -> (),
	OnDrop: () -> (),
}

--- Pixels from the bottom, over the bar with the tools and the button to jump, and how far below that it starts.
local OVER, RISES = 100, 18
local HEIGHT = 40
--- The width of a button, and of the text at most. Next to the buttons it has to fit on a phone that is held upright.
local WIDE, LONGEST, LONGEST_TOUCH = 104, 210, 120

return function(scope: Scope.Scope, options: Options)
	local input = Device.Input
	local isTouch = State.computed(scope, { input }, function(now)
		return now == "touch"
	end)
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneCarry",
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local width = State.value(0)
	local place = Motion.spring(scope, RISES, Motion.Open)
	place:To(0)
	local bar = Surface(scope, {
		Props = {
			Name = "Bar",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = State.computed(scope, { place.Value }, function(offset)
				return UDim2.new(0.5, 0, 1, math.round(offset) - OVER)
			end),
			Size = State.computed(scope, { width, isTouch }, function(pixels, touch)
				return UDim2.fromOffset(pixels, if touch then Theme.TOUCH_TARGET + 12 else HEIGHT)
			end),
			Parent = layer,
		},
	})

	local function keys(gamepad: string, keyboard: string)
		return State.computed(scope, { input }, function(now)
			return if now == "gamepad" then gamepad else keyboard
		end)
	end
	local function button(label: string, variant: Button.Variant, order: number, run: () -> ())
		return Button(scope, {
			Label = label,
			Variant = variant,
			OnActivated = run,
			Props = {
				Name = label,
				LayoutOrder = order,
				Size = UDim2.fromOffset(WIDE, Theme.TOUCH_TARGET),
				Visible = isTouch,
			},
		})
	end

	local content: Frame
	content = New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Changed = {
			AbsoluteSize = function()
				width:set(content.AbsoluteSize.X)
			end,
		},
		Parent = bar.Body,
	}, {
		Shape.row(scope, 3),
		Shape.padding(scope, 0, 3.5),
		Label(scope, {
			Text = State.computed(scope, { isTouch }, function(touch)
				local name = options.Name
				-- Next to the buttons there is only room for the name.
				return if not name then "Carrying" elseif touch then name else `Carrying {name}`
			end),
			Font = "Medium",
			Props = {
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 20),
				TextTruncate = Enum.TextTruncate.AtEnd,
			},
		}) :: Instance,
		KeyHint(scope, { Key = keys("X", "F"), Label = "Throw", Props = { LayoutOrder = 2 } }) :: Instance,
		KeyHint(scope, { Key = keys("D-pad", "Scroll"), Label = "Distance", Props = { LayoutOrder = 3 } }) :: Instance,
		KeyHint(scope, { Key = keys("RT", "Mouse"), Label = "Let go to drop", Props = { LayoutOrder = 4 } }) :: Instance,
		button("Throw", "primary", 5, options.OnThrow) :: Instance,
		button("Drop", "secondary", 6, options.OnDrop) :: Instance,
	})
	New(scope, "UISizeConstraint", {
		MaxSize = State.computed(scope, { isTouch }, function(touch)
			return Vector2.new(if touch then LONGEST_TOUCH else LONGEST, math.huge)
		end),
		Parent = content:FindFirstChildOfClass("TextLabel"),
	})
end
