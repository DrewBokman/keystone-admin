--!strict
--[[
	The time and what the player is, at the top of the screen, with a short line below it about what just happened. Pressing
	it opens and closes the scoreboard, which is how a phone gets to see it.
]]

local Client = script.Parent.Parent.Parent
local Counter = require(Client.Components.Counter)
local Device = require(Client.Core.Device)
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Icon = require(Client.Components.Icon)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)
local Top = require(script.Parent.Parent.Overlay.Top)

export type Options = {
	Layer: Instance,
	View: State.State<GameTypes.View>,
	Mine: State.State<GameTypes.Row?>,
	--- Whole seconds until the phase ends.
	Left: State.State<number>,
	--- Whole seconds since it began.
	Since: State.State<number>,
	IsOpen: State.State<boolean>,
	--- Seconds until the player is brought back, or nil while they are on the field.
	Outside: State.State<number?>,
	--- 0 while it is hidden, 1 when it is there.
	Shown: State.State<number>,
}

export type Bar = {
	--- Shows a line about something that happened.
	Note: (text: string) -> (),
}

local HEIGHT, TOP = 40, 8
--- Pixels between it and the line below it, and how high that is.
local UNDER, NOTE = 6, 26
--- Pixels that it moves up to be gone, past the top bar of Roblox.
local AWAY = 130
--- Seconds that a line stays.
local NOTE_SECONDS = 4
--- Seconds before the end of a race from which on racers see what is left.
local LAST = 60

--- What stands at the right: how many are left, or the place in a race.
local function describe(view: GameTypes.View, mine: GameTypes.Row?): string
	if view.Kind == "race" then
		return if mine and mine.Place
			then `{Say.Place(mine.Place)} of {#view.Rows}`
			else `{#view.Rows} racing`
	end
	local counted = if view.Kind == "hideandseek"
		then "hider"
		elseif view.Kind == "zombies" then "alive"
		else "free"
	local count = 0
	for _, row in view.Rows do
		count += if row.Role == counted then 1 else 0
	end
	return `{count} {if counted == "hider" then "hiding" else counted}`
end

--- Whether the time that is left counts. Racers see their own time instead, until the last minute.
local function showsLeft(view: GameTypes.View, left: number): boolean
	return view.Kind ~= "race" or view.Phase ~= "play" or left <= LAST
end

return function(scope: Scope.Scope, options: Options): Bar
	local view, mine = options.View, options.Mine
	local isTouch = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	local roleColor = Motion.follow(scope, Say.Color(scope, mine), Motion.Hover)

	local isThere = State.computed(scope, { options.Shown }, function(value)
		return value > 0.02
	end)
	-- Also while there is no line, or whatever is below would jump with each one.
	Top.Take(
		scope,
		State.computed(scope, { isThere, isTouch }, function(there, touch): number
			return if there then TOP + (if touch then Theme.TOUCH_TARGET else HEIGHT) + UNDER + NOTE else 0
		end)
	)
	local width = State.value(0)
	local bar = Surface(scope, {
		Class = "TextButton",
		Props = {
			Name = "Bar",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = State.computed(scope, { options.Shown }, function(value)
				return UDim2.new(0.5, 0, 0, math.round(TOP - (1 - value) * AWAY))
			end),
			Size = State.computed(
				scope,
				{ Motion.follow(scope, width, Motion.Size), isTouch },
				function(pixels, touch)
					return UDim2.fromOffset(math.round(pixels), if touch then Theme.TOUCH_TARGET else HEIGHT)
				end
			),
			Visible = isThere,
			SelectionImageObject = Shape.selection(scope, "Surface"),
			On = {
				Activated = function()
					options.IsOpen:set(not options.IsOpen:get())
				end,
			},
			Parent = options.Layer,
		},
	})
	Interaction.wash(scope, bar.Root :: TextButton)

	local function text(
		properties: { [string]: any },
		value: State.State<string>,
		color: any,
		font: string?
	): Instance
		return Label(scope, { Text = value, Color = color, Font = font or "Medium", Props = properties })
	end
	local function divider(order: number): Instance
		return New(scope, "Frame", {
			Name = "Divider",
			LayoutOrder = order,
			Size = UDim2.fromOffset(1, 18),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.color("Line"),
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
		Shape.padding(scope, 0, 4),
		New(scope, "Frame", {
			Name = "Dot",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(10, 10),
			BackgroundTransparency = 0,
			BackgroundColor3 = roleColor,
		}, { Shape.corner(scope, "Round") }),
		text(
			{ Name = "Role", LayoutOrder = 2 },
			State.computed(scope, { mine }, function(row): string
				return Say.Role(row).Label
			end),
			"Text",
			"SemiBold"
		),
		divider(3),
		Counter(scope, {
			Text = State.computed(scope, { options.Left, options.Since, view }, function(left, since, now)
				return Say.Time(if showsLeft(now, left) then left else since)
			end),
			Size = "Title",
			Font = "SemiBold",
			Color = State.computed(
				scope,
				{ options.Left, view, Theme.color("Text"), Theme.color("Danger") },
				function(left, now: GameTypes.View, usual, urgent)
					return if now.Phase == "play" and left <= 10 then urgent else usual
				end
			),
			Props = { Name = "Time", LayoutOrder = 4 },
		}) :: Instance,
		Label(scope, {
			Text = "left",
			Color = "Secondary",
			Props = {
				Name = "Left",
				LayoutOrder = 5,
				Visible = State.computed(scope, { options.Left, view }, function(left, now: GameTypes.View)
					return now.Kind == "race" and now.Phase == "play" and showsLeft(now, left)
				end),
			},
		}) :: Instance,
		divider(6),
		text(
			{ Name = "Count", LayoutOrder = 7 },
			State.computed(scope, { view, mine }, describe),
			"Secondary"
		),
		New(scope, "Frame", { Name = "Chevron", LayoutOrder = 8, Size = UDim2.fromOffset(16, 16) }, {
			Icon(scope, {
				Name = "ChevronDown",
				Props = {
					Rotation = Motion.follow(
						scope,
						State.computed(scope, { options.IsOpen }, function(open)
							return if open then 180 else 0
						end),
						Motion.Glide
					),
				},
			}) :: Instance,
		}),
	})

	------------------------------------------------------------------------------- the line below it
	local note = State.value("")
	local noteOpacity = Motion.fade(scope, 0)
	local cancel: (() -> ())? = nil
	local isOutside = State.computed(scope, { options.Outside }, function(seconds)
		return seconds ~= nil
	end)
	scope:Add(isOutside:onChange(function(outside)
		noteOpacity:To(if outside then 1 else 0)
	end))
	New(scope, "Frame", {
		Name = "Note",
		AnchorPoint = Vector2.new(0.5, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = isThere,
		Position = State.computed(scope, { isTouch, options.Shown }, function(touch, value)
			local below = (if touch then Theme.TOUCH_TARGET else HEIGHT) + TOP + UNDER
			return UDim2.new(0.5, 0, 0, math.round(below * value))
		end),
		Size = UDim2.fromOffset(0, NOTE),
		BackgroundColor3 = State.computed(
			scope,
			{ isOutside, Theme.color("Base"), Theme.color("Danger") },
			function(outside, usual, danger)
				return if outside then danger else usual
			end
		),
		BackgroundTransparency = State.computed(scope, { noteOpacity.Value }, function(value)
			return 1 - 0.85 * value
		end),
		Parent = options.Layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.padding(scope, 0, 3),
		Label(scope, {
			Text = State.computed(scope, { options.Outside, note }, function(seconds: number?, latest)
				return if seconds then `Come back to the field: {seconds}` else latest
			end),
			Size = "Small",
			Font = "Medium",
			Color = State.computed(
				scope,
				{ isOutside, Theme.color("Text"), Theme.color("OnDanger") },
				function(outside, usual, danger)
					return if outside then danger else usual
				end
			),
			Props = {
				Name = "Text",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				TextTransparency = State.computed(scope, { noteOpacity.Value }, function(value)
					return 1 - value
				end),
			},
		}) :: Instance,
	})

	return {
		Note = function(line)
			note:set(line)
			noteOpacity:To(1)
			if cancel then
				cancel()
			end
			cancel = scope:Delay(NOTE_SECONDS, function()
				cancel = nil
				if not isOutside:get() then
					noteOpacity:To(0)
				end
			end)
		end,
	}
end
