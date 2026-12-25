--!strict
--[[
	What it feels like when zombies come near: the edge of the screen gets dark, and the heart beats faster and louder. The server says
	how near the nearest one is, from 0 to 4.

	The edge pulses with the heart, twice in a second at most and only a little. With reduced motion it stays as it is.
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- For each step: how dark the edge is, how much of the screen it covers from each side, seconds from beat to beat, and how loud
--- those are. The first one is only a shadow.
local STEPS = {
	{ Dark = 0.3, Deep = 0.16, Beat = nil, Volume = 0 },
	{ Dark = 0.5, Deep = 0.22, Beat = 1, Volume = 0.45 },
	{ Dark = 0.7, Deep = 0.28, Beat = 0.72, Volume = 0.75 },
	{ Dark = 0.88, Deep = 0.34, Beat = 0.52, Volume = 1 },
}
--- How much darker a beat makes it, seconds between the two halves of a beat, and how loud the
--- second one is.
local PULSE, SECOND, SECOND_VOLUME = 0.12, 0.17, 0.6
--- How it fades after that.
local FADES: Motion.Preset = { Speed = 9, Bounce = 0 }
--- How much of the color of danger is in the dark.
local RED = 0.2

local SIDES = {
	{ Name = "Top", Anchor = Vector2.new(0, 0), At = UDim2.fromScale(0, 0), IsTall = false, Turn = 90 },
	{ Name = "Bottom", Anchor = Vector2.new(0, 1), At = UDim2.fromScale(0, 1), IsTall = false, Turn = -90 },
	{ Name = "Left", Anchor = Vector2.new(0, 0), At = UDim2.fromScale(0, 0), IsTall = true, Turn = 0 },
	{ Name = "Right", Anchor = Vector2.new(1, 0), At = UDim2.fromScale(1, 0), IsTall = true, Turn = 180 },
}

--- Shows it while the player can be caught. Returns what to tell it.
return function(scope: Scope.Scope, isOn: State.State<boolean>): (danger: number) -> ()
	local danger = State.value(0)
	local step = State.computed(scope, { danger, isOn }, function(now: number, on: boolean): number
		return if on then math.clamp(now, 0, #STEPS) else 0
	end)
	local dark = Motion.follow(
		scope,
		State.computed(scope, { step }, function(now: number)
			return if now > 0 then STEPS[now].Dark else 0
		end),
		Motion.Glide
	)
	local deep = Motion.follow(
		scope,
		State.computed(scope, { step }, function(now: number)
			return if now > 0 then STEPS[now].Deep else STEPS[1].Deep * 0.7
		end),
		Motion.Glide
	)
	local pulse = Motion.spring(scope, 0, FADES)
	local color = State.computed(
		scope,
		{ Theme.color("Backdrop"), Theme.color("Danger") },
		function(base: Color3, red: Color3)
			return base:Lerp(red, RED)
		end
	)
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneDanger",
		-- Under the time and the scoreboard, over the experience.
		DisplayOrder = 889,
		ScreenInsets = Enum.ScreenInsets.None,
		Enabled = State.computed(scope, { dark }, function(value)
			return value > 0.01
		end),
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	for _, side in SIDES do
		New(scope, "Frame", {
			Name = side.Name,
			AnchorPoint = side.Anchor,
			Position = side.At,
			Size = State.computed(scope, { deep }, function(share)
				return if side.IsTall then UDim2.fromScale(share, 1) else UDim2.fromScale(1, share * 1.25)
			end),
			BackgroundColor3 = color,
			BackgroundTransparency = State.computed(scope, { dark, pulse.Value }, function(value, beat)
				return 1 - math.clamp(value * (1 + beat), 0, 0.95)
			end),
			Parent = layer,
		}, {
			New(scope, "UIGradient", {
				Rotation = side.Turn,
				-- Soft at both ends, so that nobody sees where it begins.
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.05),
					NumberSequenceKeypoint.new(0.35, 0.5),
					NumberSequenceKeypoint.new(0.7, 0.86),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})
	end

	local function beat(now: number)
		local own = STEPS[now]
		Sounds.Play("Heartbeat", { Volume = own.Volume })
		Sounds.Play("Heartbeat", { Volume = own.Volume * SECOND_VOLUME, Delay = SECOND, Speed = 0.88 })
		if not Motion.Reduced:get() then
			pulse:Jump(PULSE * 2)
			pulse:To(0)
		end
	end
	scope:Add(task.spawn(function()
		local last = -math.huge
		while true do
			local now = step:get()
			local every = if now > 0 then STEPS[now].Beat else nil
			if every and os.clock() - last >= every then
				last = os.clock()
				beat(now)
			end
			task.wait(if every then 0.03 else 0.1)
		end
	end))

	return function(now)
		danger:set(now)
	end
end
