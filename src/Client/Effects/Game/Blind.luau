--!strict
--- Covers the whole screen of a seeker while the others hide, with the seconds that are left.

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- How much larger than the largest text of the theme the seconds are.
local SIZE = 3

return function(scope: Scope.Scope, isOn: State.State<boolean>, left: State.State<number>)
	-- There at once, so that nobody sees the first step of anybody. Only leaving it takes a moment.
	local opacity = Motion.fade(scope, if isOn:get() then 1 else 0)
	scope:Add(isOn:observe(function(on)
		if on then
			opacity:Jump(1)
		else
			opacity:To(0)
		end
	end))
	local clear = State.computed(scope, { opacity.Value }, function(value)
		return 1 - value
	end)
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBlind",
		-- Under the time and the scoreboard, over everything of the experience that isn't in front on purpose.
		DisplayOrder = 890,
		ScreenInsets = Enum.ScreenInsets.None,
		Enabled = State.computed(scope, { opacity.Value }, function(value)
			return value > 0.01
		end),
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local beat = Motion.spring(scope, 1, Motion.Pop)
	scope:Add(left:onChange(function(seconds)
		if isOn:get() and seconds <= 5 then
			beat:Push(3)
		end
	end))
	local function line(
		name: string,
		text: State.Can<string>,
		size: string,
		color: string,
		font: string,
		y: number
	)
		return Label(scope, {
			Text = text,
			Size = size,
			Color = color,
			Font = font,
			Props = {
				Name = name,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, y),
				Size = UDim2.new(1, -48, 0, 40),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextTransparency = clear,
			},
		})
	end
	local number = line(
		"Seconds",
		State.computed(scope, { left }, function(seconds)
			return tostring(seconds)
		end),
		"Display",
		"Text",
		"SemiBold",
		-24
	)
	number.Size = UDim2.fromOffset(120, 40)
	New(scope, "UIScale", {
		Scale = State.computed(scope, { beat.Value }, function(value)
			return SIZE * value
		end),
		Parent = number,
	})
	New(scope, "Frame", {
		Name = "Cover",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.color("Backdrop"),
		BackgroundTransparency = clear,
		Parent = layer,
	}, {
		number,
		line("Title", "You're a seeker", "Title", "Text", "SemiBold", 48),
		line("Text", "The others are hiding. Wait until you can look.", "Body", "Secondary", "Regular", 78),
	})
end
