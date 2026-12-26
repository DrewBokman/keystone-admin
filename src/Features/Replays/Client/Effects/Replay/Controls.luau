--!strict
--[[
	The card that plays a replay: a timeline with everything that happened on it, play and pause, how fast it goes, what
	the camera does, and what the player was doing at the moment that is shown.

	It is at the bottom of the screen, and at the top with touch, where the thumbs don't cover it.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Device = require("@Client/Core/Device")
local Fade = require("@Client/Components/Fade")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Input = require("@Client/Core/Input")
local Label = require("@Client/Components/Label")
local Look = require("./Look")
local Marks = require("@Client/Effects/Overlay/Marks")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local ReplayTrack = require("@Features/Replays/Shared/ReplayTrack")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Surface = require("@Client/Components/Surface")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local Windows = require("@Client/Stores/Windows")

export type Options = {
	Title: string,
	--- "@bob", and what time it was.
	Name: string,
	When: string,
	UserId: number,
	--- Seconds, and where what it is about happened.
	Length: number,
	Moment: number,
	Events: { ReplayTrack.Event },
	Leaps: { ReplayTrack.Leap },
	--- The moment that is shown, in seconds. The card changes it when the player goes somewhere on the timeline.
	Time: State.State<number>,
	IsPlaying: State.State<boolean>,
	Speed: State.State<number>,
	IsFree: State.State<boolean>,
	--- What the player does at that moment, such as "Falling, 41 studs/s".
	Facts: State.State<string>,
	--- The event that is near that moment, or nil.
	Current: State.State<ReplayTrack.Event?>,
	--- What to know about a replay of another server, and what brings the viewer to that player, if anything can.
	Origin: string?,
	OnJoin: ((from: Vector2?) -> ())?,
	OnClose: () -> (),
}

export type Controls = {
	--- Goes some seconds forward, or back with a negative number.
	Step: (seconds: number) -> (),
	Toggle: () -> (),
}

--- Widest that the card gets, and its space to the edges of the screen.
local WIDTH = 640
--- A screen lower than this gets the short card, and one narrower than that has two rows of buttons.
local LOW, NARROW = 500, 560
local MARGIN = 12
--- The part of the timeline that can be pressed is this high, and the line in it that high.
local GRAB = Theme.TOUCH_TARGET
local LINE = 6
local KNOB = 16
local DOT = 9
--- Seconds that the buttons beside play go.
local STEP = 1
--- An event is at the moment being shown while it is this close, for going to the next one.
local HERE = 0.15
--- Goes to a little before an event, so that it is seen to happen.
local BEFORE = 0.6

local SPEEDS =
	{ { Id = "0.25", Label = "0.25x" }, { Id = "0.5", Label = "0.5x" }, { Id = "1", Label = "1x" } }
local CAMERAS = { { Id = "follow", Label = "Follow" }, { Id = "free", Label = "Free" } }

--- "0:07.2"
local function clock(seconds: number): string
	local tenths = math.floor(seconds * 10 + 0.5)
	return string.format("%d:%02d.%d", tenths // 600, tenths // 10 % 60, tenths % 10)
end

--- The line that can be pressed and dragged, with everything on it.
local function buildTimeline(scope: Scope.Scope, options: Options, goTo: (at: number) -> ()): Frame
	local length = options.Length
	local function share(at: number): number
		return math.clamp(at / length, 0, 1)
	end
	local isHeld = State.value(false)
	local line: Frame = New(scope, "Frame", {
		Name = "Line",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, LINE),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "Frame", {
			Name = "Passed",
			Size = State.computed(scope, { options.Time }, function(at)
				return UDim2.fromScale(share(at), 1)
			end),
			BackgroundColor3 = Theme.color("Accent"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
	})
	-- Stretches in which nothing arrived. After standing still nobody knows when one began.
	for _, leap in options.Leaps do
		if leap.Kind == "gap" and not leap.WasStill then
			New(scope, "Frame", {
				Name = "Gap",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(share(leap.From), 0.5),
				Size = UDim2.new(math.max(0.004, share(leap.To) - share(leap.From)), 0, 0, LINE + 6),
				BackgroundColor3 = Theme.color(Look.Kinds.gap.Color),
				BackgroundTransparency = 0.25,
				ZIndex = 2,
				Parent = line,
			}, { Shape.corner(scope, "Round") })
		end
	end
	-- Where what it is about happened.
	if options.Moment < length - 0.1 then
		New(scope, "Frame", {
			Name = "Moment",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(share(options.Moment), 0.5),
			Size = UDim2.fromOffset(2, LINE + 14),
			BackgroundColor3 = Theme.color("Text"),
			BackgroundTransparency = 0,
			ZIndex = 3,
			Parent = line,
		})
	end
	for _, event in options.Events do
		local isNow = State.computed(scope, { options.Current }, function(current)
			return if current == event then 1.45 else 1
		end)
		New(scope, "Frame", {
			Name = "Event",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(share(event.At), 0.5),
			Size = UDim2.fromOffset(DOT, DOT),
			BackgroundColor3 = Theme.color(Look.Kinds[event.Kind].Color),
			BackgroundTransparency = 0,
			ZIndex = 4,
			Parent = line,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIStroke", { Color = Theme.color("Base"), Thickness = 1.5 }),
			New(scope, "UIScale", { Scale = Motion.follow(scope, isNow, Motion.Pop) }),
		})
	end
	local grip = State.computed(scope, { isHeld }, function(held)
		return if held then 1.3 else 1
	end)
	New(scope, "Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = State.computed(scope, { options.Time }, function(at)
			return UDim2.fromScale(share(at), 0.5)
		end),
		Size = UDim2.fromOffset(KNOB, KNOB),
		BackgroundColor3 = Theme.color("Text"),
		BackgroundTransparency = 0,
		ZIndex = 5,
		Parent = line,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "UIStroke", { Color = Theme.color("Base"), Thickness = 2 }),
		New(scope, "UIScale", { Scale = Motion.follow(scope, grip, Motion.Pop) }),
	})

	local dragging = scope:Child()
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = "Timeline",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, GRAB),
		-- The stick has the buttons for going through it.
		Selectable = false,
		On = {
			InputBegan = function(input: InputObject)
				if not Input.isPrimary(input) then
					return
				end
				local left, width = line.AbsolutePosition.X, line.AbsoluteSize.X
				if width <= 0 then
					return
				end
				dragging:Clear()
				local start = input.Position.X
				isHeld:set(true)
				goTo((start - left) / width * length)
				Input.drag(dragging, input, {
					OnMove = function(delta)
						goTo((start + delta.X - left) / width * length)
					end,
					OnEnd = function()
						isHeld:set(false)
					end,
				})
			end,
		},
	}, { Shape.padding(scope, 0, 2), line })
	return root :: any
end

--- What the contents of the card need of it.
type Parts = {
	Options: Options,
	GoTo: (at: number) -> (),
	Step: (seconds: number) -> (),
	Toggle: () -> (),
	Skip: (way: number) -> (),
	LayerSize: State.State<Vector2>,
}

local function iconButton(
	scope: Scope.Scope,
	icon: Icon.Name,
	label: string,
	order: number,
	press: () -> ()
): TextButton
	return IconButton(scope, {
		Icon = icon,
		Label = label,
		IconSize = 20,
		OnActivated = press,
		Props = {
			LayoutOrder = order,
			Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
		},
	}) :: TextButton
end

--- The one main button. Both of its icons are there, and one is seen.
local function playButton(scope: Scope.Scope, parts: Parts, order: number): Frame
	local isPlaying = parts.Options.IsPlaying
	local function face(icon: Icon.Name, isVisible: State.State<boolean>): Instance
		return IconButton(scope, {
			Icon = icon,
			Label = icon,
			IconSize = 20,
			Color = "OnPrimary",
			LitColor = "OnPrimary",
			Radius = "Round",
			OnActivated = parts.Toggle,
			Props = { Size = UDim2.fromScale(1, 1), Visible = isVisible },
		}) :: Instance
	end
	return New(scope, "Frame", {
		Name = "Play",
		LayoutOrder = order,
		Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
		BackgroundColor3 = Theme.color("Primary"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Round"),
		face(
			"Play",
			State.computed(scope, { isPlaying }, function(value)
				return not value
			end)
		),
		face("Pause", isPlaying),
	})
end

--- What happens right now, which goes away a while after it did.
local function eventLine(scope: Scope.Scope, options: Options): (Frame, State.State<number>)
	local last: ReplayTrack.Event? = nil
	local kept = State.computed(scope, { options.Current }, function(event: ReplayTrack.Event?)
		last = event or last
		return last
	end)
	local shown = Motion.follow(
		scope,
		State.computed(scope, { options.Current }, function(event)
			return if event then 1 else 0
		end),
		Motion.Fade
	)
	local line: Frame = New(scope, "Frame", {
		Name = "Event",
		Size = UDim2.fromScale(1, 1),
	}, {
		Shape.row(scope, 2),
		New(scope, "Frame", {
			Name = "Dot",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(DOT, DOT),
			BackgroundColor3 = State.computed(scope, { kept }, function(event: ReplayTrack.Event?)
				return Theme.color(if event then Look.Kinds[event.Kind].Color else "Faint"):get()
			end),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
		New(scope, "Frame", { Name = "Space", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Label(scope, {
				Text = State.computed(scope, { kept }, function(event: ReplayTrack.Event?)
					return if event then table.concat(event.Texts, " · ") else ""
				end),
				Size = "Small",
				Font = "Medium",
				Props = { Name = "Text", Size = UDim2.fromScale(1, 1) },
			}) :: Instance,
		}),
	})
	Fade(scope, line, shown)
	return line, shown
end

--- What the colours mean.
local function legend(scope: Scope.Scope): Frame
	local root: Frame = New(scope, "Frame", {
		Name = "Colors",
		Size = UDim2.fromScale(1, 1),
		ClipsDescendants = true,
	}, { Shape.row(scope, 3) })
	for index, kind in Look.Order do
		local look = Look.Kinds[kind]
		New(scope, "Frame", {
			Name = kind,
			LayoutOrder = index,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			Parent = root,
		}, {
			Shape.row(scope, 1.5),
			New(scope, "Frame", {
				Name = "Color",
				LayoutOrder = 1,
				Size = if look.IsLine then UDim2.fromOffset(14, 3) else UDim2.fromOffset(8, 8),
				BackgroundColor3 = Theme.color(look.Color),
				BackgroundTransparency = 0,
			}, { Shape.corner(scope, "Round") }),
			Label(scope, {
				Text = look.Label or "",
				Size = "Tiny",
				Color = "Secondary",
				Props = { LayoutOrder = 2 },
			}) :: Instance,
		})
	end
	return root
end

local function clockText(scope: Scope.Scope, options: Options): State.State<string>
	return State.computed(scope, { options.Time }, function(at)
		return `{clock(at)} / {clock(options.Length)}`
	end)
end

--- Choices that belong together, on a ground of their own.
local function tabs(
	scope: Scope.Scope,
	name: string,
	order: number,
	width: number,
	items: { Tabs.Item },
	selected: State.State<string>,
	choose: (id: string) -> ()
): Frame
	return New(scope, "Frame", {
		Name = name,
		LayoutOrder = order,
		Size = State.computed(scope, { Theme.Control }, function(control)
			return UDim2.fromOffset(width, control)
		end),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Tabs(scope, {
			Items = items,
			Selected = selected,
			OnSelected = choose,
			Stretch = true,
			Props = { Size = UDim2.fromScale(1, 1) },
		}) :: Instance,
	})
end

--- A line about where a replay of another server is from, with a button to go to that player.
local function originLine(scope: Scope.Scope, options: Options, order: number): Frame
	local join: TextButton? = nil
	if options.OnJoin then
		join = Button(scope, {
			Label = "Join them",
			OnActivated = function()
				options.OnJoin(if join then Measure.center(join) else nil)
			end,
			Props = { Name = "Join", LayoutOrder = 2 },
		}) :: TextButton
	end
	local root: Frame = New(scope, "Frame", {
		Name = "Origin",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.padding(scope, 1, 0, 0),
		Shape.row(scope, 2.5),
		New(scope, "Frame", { Name = "Space", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, {
				Text = options.Origin or "",
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Text" },
			}) :: Instance,
		}),
	})
	if join then
		join.Parent = root
	end
	return root
end

--- Everything, in rows below each other. Returns what a gamepad starts on.
local function buildFull(scope: Scope.Scope, parts: Parts, content: Frame): GuiObject
	local options = parts.Options
	local isNarrow = State.computed(scope, { parts.LayerSize }, function(screen: Vector2)
		return screen.X < NARROW
	end)
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, {
		Shape.column(scope, 0),
		Shape.fill(scope),
		Label(scope, {
			Text = options.Title,
			Font = "SemiBold",
			Props = { Name = "Title", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 20) },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { isNarrow }, function(narrow)
				return if narrow then options.Name else `{options.Name} · {options.When}`
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Detail", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 16) },
		}) :: Instance,
	})
	local facts: Frame = New(scope, "Frame", {
		Name = "Facts",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.XY,
	}, {
		Shape.column(scope, 0, { HorizontalAlignment = Enum.HorizontalAlignment.Right }),
		Label(scope, {
			Text = clockText(scope, options),
			Font = "Mono",
			Size = "Small",
			Props = { Name = "Time", LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = options.Facts,
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Doing", LayoutOrder = 2 },
		}) :: Instance,
	})
	-- The line is always there, so that nothing below it moves. The colours are on it while nothing happens.
	local line, shown = eventLine(scope, options)
	local colors = legend(scope)
	Fade(
		scope,
		colors,
		State.computed(scope, { shown }, function(value)
			return 1 - value
		end)
	)
	local play = playButton(scope, parts, 3)
	Shape.padding(scope, 2.5, 3.5, 3, 4).Parent = content
	Shape.column(scope, 0.5).Parent = content
	New(scope, "Frame", {
		Name = "Header",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = content,
	}, {
		Shape.row(scope, 2.5),
		Avatar(scope, {
			UserId = options.UserId,
			Name = options.Title,
			Side = 32,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		words,
		facts,
		IconButton(scope, {
			Icon = "Close",
			Label = "Close",
			OnActivated = options.OnClose,
			Props = { LayoutOrder = 4 },
		}) :: Instance,
	})
	if options.Origin then
		originLine(scope, options, 2).Parent = content
	end
	local timeline = buildTimeline(scope, options, parts.GoTo)
	timeline.LayoutOrder = 3
	timeline.Parent = content
	New(scope, "Frame", {
		Name = "Now",
		LayoutOrder = 4,
		Size = UDim2.new(1, 0, 0, 20),
		Parent = content,
	}, { line, colors })
	New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = 5,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = content,
	}, {
		Shape.padding(scope, 1.5, 0, 0),
		Shape.row(scope, 1.5, {
			Wraps = true,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
		}),
		iconButton(scope, "SkipBack", "To what happened before", 1, function()
			parts.Skip(-1)
		end),
		iconButton(scope, "ChevronLeft", "A second back", 2, function()
			parts.Step(-STEP)
		end),
		play,
		iconButton(scope, "ChevronRight", "A second on", 4, function()
			parts.Step(STEP)
		end),
		iconButton(scope, "SkipForward", "To what happened next", 5, function()
			parts.Skip(1)
		end),
		New(scope, "Frame", {
			Name = "Space",
			LayoutOrder = 6,
			Size = UDim2.fromOffset(12, 1),
			Visible = State.computed(scope, { isNarrow }, function(narrow)
				return not narrow
			end),
		}),
		tabs(
			scope,
			"Speed",
			7,
			174,
			SPEEDS,
			State.computed(scope, { options.Speed }, function(value)
				return tostring(value)
			end),
			function(id)
				options.Speed:set(tonumber(id) or 1)
			end
		),
		tabs(
			scope,
			"Camera",
			8,
			132,
			CAMERAS,
			State.computed(scope, { options.IsFree }, function(isFree)
				return if isFree then "free" else "follow"
			end),
			function(id)
				options.IsFree:set(id == "free")
			end
		),
	})
	return play:FindFirstChildWhichIsA("GuiButton") :: GuiObject
end

--- The most important things in one row, for a phone held sideways: whom it is about has to be seen as well, and is
--- in the middle of the screen.
local function buildLow(scope: Scope.Scope, parts: Parts, content: Frame): GuiObject
	local options = parts.Options
	local line, shown = eventLine(scope, options)
	local facts = Label(scope, {
		Text = State.computed(
			scope,
			{ clockText(scope, options), options.Facts },
			function(time: string, doing: string)
				return `{options.Title} · {time} · {doing}`
			end
		),
		Size = "Small",
		Color = "Secondary",
		Props = { Name = "Doing", Size = UDim2.fromScale(1, 1) },
	})
	Fade(
		scope,
		facts,
		State.computed(scope, { shown }, function(value)
			return 1 - value
		end)
	)
	local play = playButton(scope, parts, 1)
	local timeline = buildTimeline(scope, options, parts.GoTo)
	timeline.LayoutOrder = 3
	timeline.Size = UDim2.fromOffset(0, GRAB)
	Shape.fill(scope).Parent = timeline
	Shape.padding(scope, 2, 2, 1, 2).Parent = content
	Shape.column(scope, 0).Parent = content
	New(scope, "Frame", {
		Name = "Now",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 18),
		Parent = content,
	}, { Shape.padding(scope, 0, 1.5), line, facts })
	if options.Origin then
		New(scope, "Frame", {
			Name = "Origin",
			LayoutOrder = 3,
			Size = UDim2.new(1, 0, 0, 20),
			Parent = content,
		}, {
			Shape.padding(scope, 0, 1.5, 0.5),
			Label(scope, {
				Text = options.Origin,
				Size = "Tiny",
				Color = "Secondary",
				Props = { Name = "Text", Size = UDim2.fromScale(1, 1) },
			}) :: Instance,
		})
	end
	local join: TextButton? = nil
	if options.OnJoin then
		join = Button(scope, {
			Label = "Join",
			Variant = "ghost",
			OnActivated = function()
				options.OnJoin(if join then Measure.center(join) else nil)
			end,
			Props = { Name = "Join", LayoutOrder = 7, Size = UDim2.fromOffset(56, GRAB) },
		}) :: TextButton
	end
	local buttons: Frame = New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, GRAB + 4),
		Parent = content,
	}, {
		Shape.row(scope, 1),
		play,
		iconButton(scope, "SkipBack", "To what happened before", 2, function()
			parts.Skip(-1)
		end),
		timeline,
		iconButton(scope, "SkipForward", "To what happened next", 4, function()
			parts.Skip(1)
		end),
		Button(scope, {
			Label = State.computed(scope, { options.Speed }, function(value)
				return `{value}x`
			end),
			Variant = "ghost",
			OnActivated = function()
				-- Slower with each press, and then from the start again.
				local speed = options.Speed:get()
				options.Speed:set(if speed > 0.5 then 0.5 elseif speed > 0.25 then 0.25 else 1)
			end,
			Props = { Name = "Speed", LayoutOrder = 5, Size = UDim2.fromOffset(60, GRAB) },
		}) :: Instance,
		Button(scope, {
			Label = State.computed(scope, { options.IsFree }, function(isFree)
				return if isFree then "Free" else "Follow"
			end),
			Variant = "ghost",
			OnActivated = function()
				options.IsFree:set(not options.IsFree:get())
			end,
			Props = { Name = "Camera", LayoutOrder = 6, Size = UDim2.fromOffset(72, GRAB) },
		}) :: Instance,
		iconButton(scope, "Close", "Close", 8, options.OnClose),
	})
	if join then
		join.Parent = buttons
	end
	return play:FindFirstChildWhichIsA("GuiButton") :: GuiObject
end

return function(scope: Scope.Scope, options: Options): Controls
	local time, isPlaying = options.Time, options.IsPlaying
	local isTouch = Device.Input:get() == "touch"

	local function goTo(at: number)
		time:set(math.clamp(at, 0, options.Length))
	end
	local function step(seconds: number)
		isPlaying:set(false)
		goTo(time:get() + seconds)
	end
	local function toggle()
		if not isPlaying:get() and time:get() >= options.Length then
			time:set(0)
		end
		isPlaying:set(not isPlaying:get())
	end
	--- Goes to the event before or after the moment that is shown.
	local function skip(way: number)
		local now = time:get()
		local target: number? = nil
		for _, event in options.Events do
			local at = math.max(0, event.At - BEFORE)
			if way > 0 and at > now + HERE then
				target = at
				break
			elseif way < 0 and at < now - HERE then
				target = at
			end
		end
		goTo(target or if way > 0 then options.Length else 0)
	end

	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneReplay",
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local layerSize = State.value(layer.AbsoluteSize)
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		layerSize:set(layer.AbsoluteSize)
	end)
	local height = State.value(0)
	local cardSize = State.computed(scope, { height, layerSize }, function(pixels, screen: Vector2)
		return Vector2.new(math.min(WIDTH, screen.X - MARGIN * 2), pixels)
	end)
	local shown = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	local surface = Surface(scope, {
		Props = {
			Name = "Card",
			AnchorPoint = Vector2.new(0.5, if isTouch then 0 else 1),
			Position = State.computed(scope, { shown.Value }, function(value)
				local away = (1 - value) * 24
				return if isTouch
					then UDim2.new(0.5, 0, 0, MARGIN / 2 - away)
					else UDim2.new(0.5, 0, 1, away - MARGIN)
			end),
			Size = State.computed(scope, { cardSize }, function(size)
				return UDim2.fromOffset(size.X, size.Y)
			end),
			-- Presses on it don't reach the game.
			Active = true,
			SelectionGroup = true,
			Parent = layer,
		},
	})
	Fade(scope, surface.Root, opacity.Value)
	-- Notices go next to it.
	scope:Add(cardSize:observe(function(size)
		Windows.Card:set(size + Vector2.new(0, if isTouch then MARGIN / 2 else MARGIN))
	end))
	scope:Add(function()
		Windows.Card:set(Vector2.zero)
	end)
	scope:Add(Marks.Avoid(surface.Root))
	shown:To(1)
	opacity:To(1)

	--- What the last build of the contents has, and the button that a gamepad starts on.
	local inside = scope:Child()
	local first: GuiObject? = nil
	local parts: Parts = {
		Options = options,
		GoTo = goTo,
		Step = step,
		Toggle = toggle,
		Skip = skip,
		LayerSize = layerSize,
	}
	scope:Add(State.computed(scope, { Device.Viewport }, function(viewport: Vector2)
		return viewport.Y < LOW
	end):observe(function(isLow)
		inside:Clear()
		local content: Frame
		content = New(inside, "Frame", {
			Name = "Content",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Changed = {
				AbsoluteSize = function()
					height:set(Measure.size(content).Y)
				end,
			},
			Parent = surface.Body,
		})
		first = if isLow then buildLow(inside, parts, content) else buildFull(inside, parts, content)
		height:set(Measure.size(content).Y)
	end))

	-- K plays and pauses, J and L go a second back and on, as in most players.
	local keys: { [Enum.KeyCode]: () -> () } = {
		[Enum.KeyCode.K] = toggle,
		[Enum.KeyCode.J] = function()
			step(-STEP)
		end,
		[Enum.KeyCode.L] = function()
			step(STEP)
		end,
	}
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		local press = if processed then nil else keys[input.KeyCode]
		if press and not UserInputService:GetFocusedTextBox() then
			press()
		end
	end)

	-- With a gamepad the card has to be selected, or there would be no way to it.
	if Device.Input:get() == "gamepad" then
		local previous = GuiService.SelectedObject
		scope:Add(task.defer(function()
			GuiService.SelectedObject = first
		end))
		scope:Add(function()
			local selected = GuiService.SelectedObject
			if selected and selected:IsDescendantOf(layer) then
				GuiService.SelectedObject = if previous and previous:IsDescendantOf(game)
					then previous
					else nil
			end
		end)
	end
	return { Step = step, Toggle = toggle }
end
