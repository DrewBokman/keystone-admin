--!strict
--[[
	The health of the giant at the top of the screen, for everybody: its name, the phase, and how much time is left. What a blow takes
	stays there in another color for a moment and then runs after it, so that everybody sees how much that was. The two gaps in
	it are where the next phase begins.

	Pressing it opens a line below with a button to get into the fight or out of it. For somebody who was only asked that is open
	from the start.
]]

local Client = script.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Device = require(Client.Core.Device)
local Icon = require(Client.Components.Icon)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)
local Timeline = require(Client.Parent.Shared.BossTimeline)
local Toasts = require(Client.Stores.Toasts)
local Top = require(script.Parent.Parent.Overlay.Top)

export type Options = {
	Layer: Instance,
	Title: string,
	Health: State.State<number>,
	Phase: State.State<number>,
	--- Whole seconds until time runs out.
	Left: State.State<number>,
	--- Whether the player may join by themselves, and whether they are in it.
	MayJoin: State.State<boolean>,
	IsIn: State.State<boolean>,
	--- 0 while it is hidden, 1 when it is there.
	Shown: State.State<number>,
}

--- Pixels: the widest that it gets, how high it is with a mouse and with a finger, from the top, and at the sides at least.
local WIDEST, HEIGHT, TOUCH_HEIGHT, TOP, SIDE = 560, 58, 46, 8, 12
--- Pixels that a screen has to have besides it when that is low, for the buttons of Roblox at both ends.
local ENDS = 300
--- How high the bar itself is.
local THICK, TOUCH_THICK = 16, 13
--- How wide the line below it is, and how high.
local LINE = 316
local LINE_HIGH = Theme.TOUCH_TARGET + 12
--- Pixels that it moves up to be gone.
local AWAY = 130
--- Seconds that a lost piece stays, and how it goes.
local STAYS = 0.45
local RUNS: Motion.Preset = { Speed = 7, Bounce = 0 }
local DROPS: Motion.Preset = { Speed = 40, Bounce = 0 }
--- How the bar jumps when it loses much at once, in pixels per second.
local KICK, NOTICED = 90, 0.004
--- Seconds of the last minute, in which the time is red.
local LAST = 60

local function clock(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

return function(scope: Scope.Scope, options: Options)
	local isTouch = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	local isLow = State.computed(scope, { Device.Viewport }, function(size: Vector2)
		return size.Y < 480
	end)
	local width = State.computed(scope, { Device.Viewport, isLow }, function(size: Vector2, low)
		return math.floor(math.min(WIDEST, size.X - (if low then ENDS else 2 * SIDE)))
	end)
	local height = State.computed(scope, { isTouch }, function(touch)
		return if touch then TOUCH_HEIGHT else HEIGHT
	end)
	local isOpen = State.value(options.MayJoin:get() and not options.IsIn:get())
	scope:Add(options.MayJoin:onChange(function(mayJoin)
		isOpen:set(mayJoin and not options.IsIn:get())
	end))
	local isBusy = State.value(false)

	------------------------------------------------------------------------------- how much is left
	local main = Motion.spring(scope, options.Health:get(), DROPS)
	local late = Motion.spring(scope, options.Health:get(), RUNS)
	local kick = Motion.spring(scope, 0, Motion.Pop)
	local cancel: (() -> ())? = nil
	local before = options.Health:get()
	scope:Add(options.Health:onChange(function(health)
		if before - health > NOTICED then
			kick:Push(KICK)
		end
		before = health
		main:To(health)
		if not cancel then
			-- Only once the blows stop for a moment does the rest run after it, or in steps while they go on.
			cancel = scope:Delay(STAYS, function()
				cancel = nil
				late:To(options.Health:get())
			end)
		end
	end))
	local color = Motion.follow(
		scope,
		State.computed(
			scope,
			{ options.Phase, Theme.color("Danger"), Theme.color("Series2") },
			function(phase, usual: Color3, hot: Color3)
				return if phase >= Timeline.PHASES then hot else usual
			end
		),
		Motion.Hover
	)

	local bar = Surface(scope, {
		Class = "TextButton",
		Props = {
			Name = "Boss",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = State.computed(scope, { options.Shown, kick.Value }, function(value, moved)
				return UDim2.new(0.5, 0, 0, math.round(TOP - (1 - value) * AWAY + moved))
			end),
			Size = State.computed(scope, { width, height }, function(across, high)
				return UDim2.fromOffset(across, high)
			end),
			Visible = State.computed(scope, { options.Shown }, function(value)
				return value > 0.02
			end),
			SelectionImageObject = Shape.selection(scope, "Surface"),
			On = {
				Activated = function()
					if options.MayJoin:get() then
						isOpen:set(not isOpen:get())
					end
				end,
			},
			Parent = options.Layer,
		},
	})
	Interaction.wash(scope, bar.Root :: TextButton)
	local textSize = State.computed(scope, { isTouch }, function(touch)
		return if touch then 20 else 26
	end)
	New(scope, "Frame", {
		Name = "Words",
		Position = State.computed(scope, { isTouch }, function(touch)
			return UDim2.fromOffset(14, if touch then 3 else 6)
		end),
		Size = State.computed(scope, { textSize }, function(high)
			return UDim2.new(1, -28, 0, high)
		end),
		Parent = bar.Body,
	}, {
		Shape.row(scope, 2),
		Label(scope, {
			Text = options.Title,
			Font = "SemiBold",
			Props = { Name = "Title", LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { options.Phase }, function(phase)
				return if phase >= Timeline.PHASES then "Enraged" else `Phase {phase} of {Timeline.PHASES}`
			end),
			Size = "Small",
			Font = "Medium",
			Color = State.computed(
				scope,
				{ options.Phase, Theme.color("Secondary"), Theme.color("Danger") },
				function(phase, usual, hot)
					return if phase >= Timeline.PHASES then hot else usual
				end
			),
			Props = { Name = "Phase", LayoutOrder = 2 },
		}) :: Instance,
		New(scope, "Frame", { Name = "Rest", LayoutOrder = 3, Size = UDim2.fromOffset(0, 1) }, {
			Shape.fill(scope),
		}),
		Label(scope, {
			Text = State.computed(scope, { options.Left }, clock),
			Size = "Small",
			Font = "Medium",
			Color = State.computed(
				scope,
				{ options.Left, Theme.color("Secondary"), Theme.color("Danger") },
				function(left, usual, urgent)
					return if left <= LAST then urgent else usual
				end
			),
			Props = { Name = "Time", LayoutOrder = 4 },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Chevron",
			LayoutOrder = 5,
			Size = UDim2.fromOffset(14, 14),
			Visible = options.MayJoin,
		}, {
			Icon(scope, {
				Name = "ChevronDown",
				Size = 14,
				Props = {
					Rotation = Motion.follow(
						scope,
						State.computed(scope, { isOpen }, function(open)
							return if open then 180 else 0
						end),
						Motion.Glide
					),
				},
			}) :: Instance,
		}),
	})
	local function piece(name: string, order: number, value: State.State<number>, paint: any): Frame
		return New(scope, "Frame", {
			Name = name,
			ZIndex = order,
			BackgroundTransparency = 0,
			BackgroundColor3 = paint,
			Size = State.computed(scope, { value }, function(share)
				return UDim2.fromScale(math.clamp(share, 0, 1), 1)
			end),
		}, { Shape.corner(scope, "Chip") })
	end
	local track: Frame = New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 1),
		Position = State.computed(scope, { isTouch }, function(touch)
			return UDim2.new(0, 14, 1, if touch then -7 else -9)
		end),
		Size = State.computed(scope, { isTouch }, function(touch)
			return UDim2.new(1, -28, 0, if touch then TOUCH_THICK else THICK)
		end),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.color("Line"),
		ClipsDescendants = true,
		Parent = bar.Body,
	}, {
		Shape.corner(scope, "Chip"),
		piece("Lost", 2, late.Value, Theme.color("Warning")),
		piece("Health", 3, main.Value, color),
	})
	for _, share in Timeline.TURNS do
		New(scope, "Frame", {
			Name = "Turn",
			ZIndex = 5,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(share, 0),
			Size = UDim2.new(0, 3, 1, 0),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.color("Base"),
			Parent = track,
		})
	end

	------------------------------------------------------------------------------- the line below it
	local open = Motion.spring(scope, if isOpen:get() then 1 else 0, Motion.Open)
	Top.Take(
		scope,
		State.computed(scope, { options.Shown, height, isOpen }, function(shown, high, isWide)
			if shown <= 0.5 then
				return 0
			end
			return TOP + high + if isWide then LINE_HIGH + 12 else 6
		end)
	)
	scope:Add(isOpen:onChange(function(now)
		open:To(if now then 1 else 0, if now then Motion.Open else Motion.Close)
	end))
	local function ask()
		if isBusy:get() then
			return
		end
		isBusy:set(true)
		local isIn = not options.IsIn:get()
		local isDone, message = Net.UseTool("boss", { Do = if isIn then "join" else "leave" })
		if scope:IsDestroyed() then
			return
		end
		isBusy:set(false)
		if isDone then
			options.IsIn:set(isIn)
			isOpen:set(false)
		elseif message then
			Toasts.Show({ Kind = "warning", Text = message }, nil, { Key = "boss" })
		end
	end
	local line = Surface(scope, {
		Props = {
			Name = "Join",
			-- On a phone it is where the health of this player is.
			ZIndex = 5,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = State.computed(
				scope,
				{ open.Value, height, options.Shown },
				function(value, high, there)
					return UDim2.new(0.5, 0, 0, math.round((TOP + high + 6) * there - 10 * (1 - value)))
				end
			),
			Size = UDim2.fromOffset(LINE, LINE_HIGH),
			Visible = State.computed(scope, { open.Value, options.Shown }, function(value, there)
				return value > 0.05 and there > 0.5
			end),
			Parent = options.Layer,
		},
	})
	New(scope, "Frame", {
		Name = "Row",
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -20, 1, 0),
		Parent = line.Body,
	}, {
		Shape.row(scope, 3),
		Label(scope, {
			Text = State.computed(scope, { options.IsIn }, function(isIn)
				return if isIn then "You're in this fight." else "Fight it with everybody?"
			end),
			Size = "Small",
			Props = { Name = "Text", LayoutOrder = 1 },
		}) :: Instance,
		New(scope, "Frame", { Name = "Rest", LayoutOrder = 2, Size = UDim2.fromOffset(0, 1) }, {
			Shape.fill(scope),
		}),
		Button(scope, {
			Label = State.computed(scope, { options.IsIn }, function(isIn)
				return if isIn then "Sit out" else "Join"
			end),
			Variant = "primary",
			Disabled = isBusy,
			OnActivated = ask,
			Props = {
				Name = "Answer",
				LayoutOrder = 3,
				Size = UDim2.fromOffset(92, Theme.TOUCH_TARGET),
			},
		}) :: Instance,
	})
end
