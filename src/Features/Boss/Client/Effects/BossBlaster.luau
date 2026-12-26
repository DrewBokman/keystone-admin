--!strict
--[[
	The holder's half of the blaster for boss fights, see Server/Boss/Blaster: it fires for as long as the button is
	held. The server decides what each shot hits. This only shows it at once, so that it feels right with a slow
	connection as well.

	With a finger there is a large button for it, next to the one for jumping, and it aims with the middle of the screen, where a small
	cross shows. Fingers and sticks get some help with aiming. A mouse doesn't need it.

	Params are Cooldown, the seconds between two shots, and Reach, how many studs they fly.
]]

local Players = game:GetService("Players")

local Aim = require("@Client/Effects/Wield/Aim")
local Device = require("@Client/Core/Device")
local Follow = require("@Client/Effects/Wield/Follow")
local Icon = require("@Client/Components/Icon")
local Link = require("@Features/Boss/Client/Effects/Boss/Link")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

--- Degrees within which shots are bent to what they were meant for.
local HELP: { [string]: number } = { touch = 9, gamepad = 5 }
--- Shots of which no answer has come yet, at most.
local MOST_WAITING = 5
--- Pixels of the button, and from the right and the bottom to its middle: left of the one for jumping. On a narrow screen, where the
--- health of the fight is there, it is above both.
local BUTTON, RIGHT, BOTTOM = 84, 168, 118
local NARROW, NARROW_RIGHT, NARROW_BOTTOM = 560, 76, 196

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local aim = Aim(scope)
	local cooldown: number = params.Cooldown
	local isHolding, readyAt, waiting = false, 0, 0

	local function shoot()
		local link = Link.Current
		local input = Device.Input:get()
		local ray = aim(input ~= "mouse")
		if not link or not ray or not link.CanShoot() or waiting >= MOST_WAITING then
			return
		end
		ray = link.Help(ray, HELP[input] or 0)
		readyAt = os.clock() + cooldown
		waiting += 1
		link.Fire(Players.LocalPlayer :: Player, link.Guess(ray), nil)
		-- Doesn't hold up the next one.
		task.spawn(function()
			local isDone, _, answer: any =
				Net.UseTool("shoot", { Origin = ray.Origin, Direction = ray.Direction })
			waiting -= 1
			local now = Link.Current
			if isDone and now and answer and answer.Kind and (answer.Damage or 0) > 0 then
				now.Score(answer.At, answer.Damage, answer.Kind)
			end
		end)
	end

	Follow(scope, "KeystoneBlaster", function(held, tool)
		held:Connect(tool.Activated, function()
			isHolding = true
			-- A tap is over before the next frame.
			if os.clock() >= readyAt then
				shoot()
			end
		end)
		held:Connect(tool.Deactivated, function()
			isHolding = false
		end)
		held:Add(function()
			isHolding = false
		end)
		held:Add(task.spawn(function()
			while true do
				if isHolding and os.clock() >= readyAt then
					shoot()
				end
				task.wait()
			end
		end))

		----------------------------------------------------------------------- for fingers and sticks
		local isTouch = State.computed(held, { Device.Input }, function(input)
			return input == "touch"
		end)
		local layer: ScreenGui = New(held, "ScreenGui", {
			Name = "KeystoneBlasterButton",
			DisplayOrder = 895,
			Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
		})
		local pressed = Motion.spring(held, 0, Motion.Pop)
		local function press(isDown: boolean)
			isHolding = isDown
			pressed:To(if isDown then 1 else 0)
		end
		local button: TextButton = New(held, "TextButton", {
			Name = "Fire",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(held, { Device.Viewport }, function(size: Vector2)
				return if size.X < NARROW
					then UDim2.new(1, -NARROW_RIGHT, 1, -NARROW_BOTTOM)
					else UDim2.new(1, -RIGHT, 1, -BOTTOM)
			end),
			Size = State.computed(held, { pressed.Value }, function(value)
				local side = math.round(BUTTON * (1 - 0.08 * value))
				return UDim2.fromOffset(side, side)
			end),
			Visible = isTouch,
			BackgroundColor3 = Theme.color("Base"),
			BackgroundTransparency = State.computed(held, { pressed.Value }, function(value)
				return 0.35 - 0.2 * math.clamp(value, 0, 1)
			end),
			Parent = layer,
		}, {
			Shape.corner(held, "Round"),
			Shape.stroke(held, Theme.color("Accent"), "Focus"),
			Icon(held, {
				Name = "Bolt",
				Size = 34,
				Color = Theme.color("Text"),
				Props = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) },
			}) :: Instance,
		})
		--- The finger that is on it.
		local finger = held:Child()
		held:Connect(button.InputBegan, function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				press(true)
				finger:Clear()
				finger:Connect(input.Changed, function()
					if
						input.UserInputState == Enum.UserInputState.End
						or input.UserInputState == Enum.UserInputState.Cancel
					then
						press(false)
					end
				end)
			end
		end)
		held:Add(isTouch:onChange(function(touch)
			if not touch then
				press(false)
			end
		end))
		-- Where it aims without a mouse.
		local cross: Frame = New(held, "Frame", {
			Name = "Aim",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(22, 22),
			Visible = State.computed(held, { Device.Input }, function(input)
				return input ~= "mouse"
			end),
			Parent = New(held, "ScreenGui", {
				Name = "KeystoneBlasterAim",
				DisplayOrder = 894,
				ScreenInsets = Enum.ScreenInsets.None,
				Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
			}),
		}, { Shape.corner(held, "Round"), Shape.stroke(held, Theme.color("Text"), "Focus") })
		New(held, "Frame", {
			Name = "Dot",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(4, 4),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.color("Text"),
			Parent = cross,
		}, { Shape.corner(held, "Round") })
	end)
	return function()
		scope:Destroy()
	end
end
