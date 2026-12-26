--!strict
--[[
	Both armies at the top of the screen: their names, how many are standing of how many, and a bar for each. The bars meet in the middle
	and get shorter toward it. What just fell stays there in a pale color for a moment and then runs after it.

	When it is over the words give way to who has won. Nothing of it can be pressed.
]]

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)
local Top = require(script.Parent.Parent.Overlay.Top)
local Wire = require(Client.Parent.Shared.BlowsWire)

export type Options = {
	Layer: Instance,
	--- Their names, colors and how many there were.
	Sides: { Wire.Side },
	--- How many of both are standing.
	Up: { State.State<number> },
	IsOver: State.State<boolean>,
	--- Who has won, once it is over.
	Winner: () -> number?,
	--- 0 while it is hidden, 1 when it is there.
	Shown: State.State<number>,
}

--- Pixels: the widest that it gets, how high it is, also on a low screen, from the top, and at the sides at least.
local WIDEST, HEIGHT, LOW_HEIGHT, TOP, SIDE = 480, 56, 46, 8, 12
--- Pixels that a low screen has to have besides it, for the buttons of Roblox at both ends.
local ENDS = 320
--- How high the bars are, how far they are from the edges, and what is between them.
local THICK, LOW_THICK, INSET, GAP = 12, 10, 14, 4
--- Pixels that it moves up to be gone.
local AWAY = 130
--- Seconds that a lost piece stays, and how it goes.
local STAYS = 0.45
local RUNS: Motion.Preset = { Speed = 7, Bounce = 0 }
local DROPS: Motion.Preset = { Speed = 40, Bounce = 0 }
--- How much the color of a side stands out from the surface where it is text.
local READABLE = 4.5
--- How clear a lost piece is.
local PALE = 0.3
--- Pixels that the words of the winner come from below, and how far those before them go up.
local TURNS = 14

return function(scope: Scope.Scope, options: Options)
	local isLow = State.computed(scope, { Device.Viewport }, function(size: Vector2)
		return size.Y < 480
	end)
	local width = State.computed(scope, { Device.Viewport, isLow }, function(size: Vector2, low)
		return math.floor(math.min(WIDEST, size.X - (if low then ENDS else 2 * SIDE)))
	end)
	-- How far the words of both are from the middle: closer on a narrow screen, where a long name needs the room.
	local apart = State.computed(scope, { width }, function(value)
		return if value < 400 then 8 else 14
	end)
	local colors: { State.State<Color3> }, inks: { State.State<Color3> } = {}, {}
	for index, side in options.Sides do
		colors[index] = State.computed(scope, { Theme.color("Base"), Theme.color("Text") }, function()
			return Theme.visible(side.Color)
		end)
		inks[index] = State.computed(scope, { Theme.color("Base"), Theme.color("Text") }, function()
			return Theme.visible(side.Color, READABLE)
		end)
	end

	-- The bar of a game stays where it is, and this goes below it.
	local from = Motion.follow(scope, Top.Taken, Motion.Size)
	local banner = Surface(scope, {
		Props = {
			Name = "Battle",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = State.computed(scope, { options.Shown, from }, function(value, taken)
				return UDim2.new(0.5, 0, 0, math.round(TOP + taken - (1 - value) * (AWAY + taken)))
			end),
			Size = State.computed(scope, { width, isLow }, function(across, low)
				return UDim2.fromOffset(across, if low then LOW_HEIGHT else HEIGHT)
			end),
			Visible = State.computed(scope, { options.Shown }, function(value)
				return value > 0.02
			end),
			Parent = options.Layer,
		},
	})
	local wordsHigh = State.computed(scope, { isLow }, function(low)
		return UDim2.new(1, -2 * INSET, 0, if low then 26 else 30)
	end)

	------------------------------------------------------------------------------- while they fight
	local turned = Motion.spring(scope, if options.IsOver:get() then 1 else 0, Motion.Glide)
	local clear = Motion.fade(scope, if options.IsOver:get() then 1 else 0)
	scope:Add(options.IsOver:onChange(function(over)
		turned:To(if over then 1 else 0)
		clear:To(if over then 1 else 0)
	end))
	local going = State.computed(scope, { clear.Value }, function(value)
		return math.clamp(value * 2, 0, 1)
	end)
	local coming = State.computed(scope, { clear.Value }, function(value)
		return math.clamp(2 - value * 2, 0, 1)
	end)
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		Position = State.computed(scope, { turned.Value }, function(value)
			return UDim2.fromOffset(INSET, math.round(4 - TURNS * value))
		end),
		Size = wordsHigh,
		Visible = State.computed(scope, { going }, function(value)
			return value < 1
		end),
		Parent = banner.Body,
	})
	for index, side in options.Sides do
		local isLeft = index == 1
		local title = Label(scope, {
			Text = side.Name,
			Font = "SemiBold",
			Color = inks[index],
			Props = {
				Name = "Title",
				LayoutOrder = if isLeft then 1 else 4,
				Size = UDim2.fromScale(0, 1),
				TextXAlignment = if isLeft then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right,
				TextTransparency = going,
			},
		})
		-- What is left beside the numbers.
		Shape.fill(scope).Parent = title
		-- From the outside to the middle: the name, and how many are standing.
		New(scope, "Frame", {
			Name = if isLeft then "First" else "Second",
			Position = State.computed(scope, { apart }, function(value)
				return if isLeft then UDim2.new() else UDim2.new(0.5, value, 0, 0)
			end),
			Size = State.computed(scope, { apart }, function(value)
				return UDim2.new(0.5, -value, 1, 0)
			end),
			Parent = words,
		}, {
			Shape.row(scope, 1),
			title,
			Label(scope, {
				Text = State.computed(scope, { options.Up[index] }, tostring),
				Size = "Title",
				Font = "SemiBold",
				Props = { Name = "Up", LayoutOrder = 2, TextTransparency = going },
			}) :: Instance,
			Label(scope, {
				Text = `of {side.Count}`,
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "Count", LayoutOrder = 3, TextTransparency = going },
			}) :: Instance,
		})
	end

	-------------------------------------------------------------------------------------- the bars
	local track: Frame = New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 1),
		Position = State.computed(scope, { isLow }, function(low)
			return UDim2.new(0, INSET, 1, if low then -7 else -9)
		end),
		Size = State.computed(scope, { isLow }, function(low)
			return UDim2.new(1, -2 * INSET, 0, if low then LOW_THICK else THICK)
		end),
		Parent = banner.Body,
	})
	for index, side in options.Sides do
		local isLeft = index == 1
		local up = options.Up[index]
		local function shareOf(): number
			return math.clamp(up:get() / math.max(side.Count, 1), 0, 1)
		end
		local main, late = Motion.spring(scope, shareOf(), DROPS), Motion.spring(scope, shareOf(), RUNS)
		local cancel: (() -> ())? = nil
		scope:Add(up:onChange(function()
			main:To(shareOf())
			if not cancel then
				-- In steps while they go on falling.
				cancel = scope:Delay(STAYS, function()
					cancel = nil
					late:To(shareOf())
				end)
			end
		end))
		local function piece(name: string, order: number, value: State.State<number>, color: any): Frame
			return New(scope, "Frame", {
				Name = name,
				ZIndex = order,
				AnchorPoint = Vector2.new(if isLeft then 1 else 0, 0),
				Position = UDim2.fromScale(if isLeft then 1 else 0, 0),
				Size = State.computed(scope, { value }, function(share)
					return UDim2.fromScale(math.clamp(share, 0, 1), 1)
				end),
				BackgroundTransparency = if name == "Lost" then PALE else 0,
				BackgroundColor3 = color,
			}, { Shape.corner(scope, "Chip") })
		end
		New(scope, "Frame", {
			Name = if isLeft then "First" else "Second",
			AnchorPoint = Vector2.new(if isLeft then 0 else 1, 0),
			Position = UDim2.fromScale(if isLeft then 0 else 1, 0),
			Size = UDim2.new(0.5, -GAP / 2, 1, 0),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.color("Line"),
			Parent = track,
		}, {
			Shape.corner(scope, "Chip"),
			piece("Lost", 2, late.Value, Theme.color("Text")),
			piece("Up", 3, main.Value, colors[index]),
		})
	end

	--------------------------------------------------------------------------------- when it is won
	local winner = State.computed(scope, { options.IsOver }, function(over): number
		return if over then options.Winner() or 0 else 0
	end)
	local ink = State.computed(
		scope,
		{ winner, Theme.color("Text"), Theme.color("Base") },
		function(who, usual): Color3
			local side = options.Sides[who]
			return if side then Theme.visible(side.Color, READABLE) else usual
		end
	)
	local title = Label(scope, {
		Text = State.computed(scope, { winner }, function(who)
			local side = options.Sides[who]
			return if side then side.Name else "It's a draw"
		end),
		Size = "Title",
		Font = "SemiBold",
		Color = ink,
		Props = { Name = "Title", LayoutOrder = 1, TextTransparency = coming },
	})
	-- A team of the experience can have a long name. Then only that gets shorter.
	New(scope, "UIFlexItem", { FlexMode = Enum.UIFlexMode.Shrink, Parent = title })
	New(scope, "Frame", {
		Name = "Winner",
		Position = State.computed(scope, { turned.Value }, function(value)
			return UDim2.fromOffset(INSET, math.round(4 + TURNS * (1 - value)))
		end),
		Size = wordsHigh,
		Visible = State.computed(scope, { coming }, function(value)
			return value < 1
		end),
		Parent = banner.Body,
	}, {
		Shape.row(scope, 1.5, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		title,
		Label(scope, {
			Text = "wins",
			Size = "Title",
			Font = "SemiBold",
			Color = ink,
			Props = {
				Name = "Wins",
				LayoutOrder = 2,
				TextTransparency = coming,
				Visible = State.computed(scope, { winner }, function(who)
					return options.Sides[who] ~= nil
				end),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(
				scope,
				{ winner, options.Up[1], options.Up[2] },
				function(who, first, second)
					local side = options.Sides[who]
					return if side
						then `{if who == 1 then first else second} of {side.Count} still standing`
						else "Nobody is left standing"
				end
			),
			Color = "Secondary",
			Props = { Name = "Left", LayoutOrder = 3, TextTransparency = coming },
		}) :: Instance,
	})
end
