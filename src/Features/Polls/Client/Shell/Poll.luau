--!strict
--[[
	The poll that is running, from Stores/Poll.luau: a button for each option and the time left.

	It doesn't take the keyboard. With a mouse it sits at the bottom left, across from the toasts.
	On touch screens it is at the top right, above the jump button and away from where people steer,
	and below an announcement, which leaves it room on a phone held sideways. On one held upright it is
	in the middle, low enough for toasts to have room above it. It can be dragged and closed.

	The bars and counts show up when the server sends them: to staff all along, to others at the end.
]]

local Workspace = game:GetService("Workspace")

local Counter = require("@Client/Components/Counter")
local Device = require("@Client/Core/Device")
local Each = require("@Client/Core/Each")
local Floating = require("@Client/Shell/Floating")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local PollStore = require("@Features/Polls/Client/Stores/Poll")
local Scope = require("@Client/Core/Scope")
local Scroller = require("@Client/Components/Scroller")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextHeight = require("@Client/Core/TextHeight")
local Theme = require("@Client/Theme")
local ToastStore = require("@Client/Stores/Toasts")
local Types = require("@Shared/Types")

export type Options = {
	Layer: ScreenGui,
	--- Pixels that an announcement covers at the top of the layer, as X, and at its bottom, as Y.
	Covered: State.State<Vector2>,
}

type Poll = State.State<Types.PollUpdate>

local WIDTH = 320
--- Space to the edges of the screen.
local MARGIN = 16
local MARGIN_ON_TOUCH = PollStore.MARGIN_ON_TOUCH
--- At most this part of the screen's height, and less where the jump button is below it.
local MAX_HEIGHT = 0.8
local MAX_HEIGHT_SIDEWAYS = 0.6
--- Room in a row for the mark and for the count.
local MARK_WIDTH = 32
local COUNT_WIDTH = 44

--- Minutes and seconds, such as "0:45".
local function format(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function countOf(poll: Types.PollUpdate, index: number): number?
	return if poll.Counts then poll.Counts[index] else nil
end

--- The button for one option.
local function option(scope: Scope.Scope, poll: Poll, index: number, vote: (index: number) -> ()): Instance
	local isMine = State.computed(scope, { poll }, function(current)
		return current.Choice == index
	end)
	local share = State.computed(scope, { poll }, function(current: Types.PollUpdate): number
		local total = 0
		for _, count in current.Counts or {} do
			total += count
		end
		return if total > 0 then (countOf(current, index) or 0) / total else 0
	end)
	local markOpacity = Motion.follow(
		scope,
		State.computed(scope, { isMine }, function(mine)
			return if mine then 1 else 0
		end),
		Motion.Pop
	)

	local root: TextButton = New(scope, "TextButton", {
		Name = `Option{index}`,
		LayoutOrder = index,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Interactable = State.computed(scope, { poll }, function(current)
			return not current.IsOver
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				vote(index)
			end,
		},
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(
			scope,
			State.computed(
				scope,
				{ isMine, Theme.color("Accent"), Theme.color("Line") },
				function(mine, accent, line): Color3
					return if mine then accent else line
				end
			)
		),
		New(scope, "Frame", {
			Name = "Share",
			BackgroundColor3 = Theme.color("Selected"),
			BackgroundTransparency = 0,
			Size = State.computed(scope, { Motion.follow(scope, share, Motion.Size) }, function(part: number)
				return UDim2.fromScale(math.clamp(part, 0, 1), 1)
			end),
		}, { Shape.corner(scope, "Control") }),
		New(scope, "Frame", {
			Name = "Mark",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			Size = UDim2.fromOffset(16, 16),
			Visible = isMine,
			ZIndex = 2,
		}, {
			Icon(scope, { Name = "Check", Color = Theme.color("Accent"), Drawn = markOpacity }) :: Instance,
		}),
		Label(scope, {
			Text = poll:get().Options[index],
			Wrapped = true,
			Props = {
				Name = "Text",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, MARK_WIDTH, 0.5, 0),
				Size = UDim2.new(1, -MARK_WIDTH - COUNT_WIDTH, 0, 0),
				ZIndex = 2,
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { poll }, function(current)
				local count = countOf(current, index)
				return if count then tostring(count) else ""
			end),
			Font = "SemiBold",
			Props = {
				Name = "Count",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -12, 0.5, 0),
				ZIndex = 2,
			},
		}) :: Instance,
	})
	Interaction.wash(scope, root)
	return root
end

local function show(
	scope: Scope.Scope,
	options: Options,
	poll: Poll,
	present: State.State<boolean>,
	onClosed: () -> ()
)
	local first = poll:get()
	local isOver = State.computed(scope, { poll }, function(current)
		return current.IsOver
	end)

	local left = State.value(0)
	scope:Add(task.spawn(function()
		while true do
			left:set(math.max(0, math.ceil(poll:get().Ends - Workspace:GetServerTimeNow())))
			task.wait(0.25)
		end
	end))

	local function vote(index: number)
		if poll:get().Choice == index then
			return
		end
		-- The mark shows that it worked, so only problems are worth a toast.
		local results = Net.Run(`vote {index}`)
		if results and results[1] and not results[1].Ok then
			ToastStore.Report(results)
		end
	end

	local isSideways = State.computed(scope, { Device.Compact, Device.Viewport }, function(compact, size)
		return compact and size.X > size.Y
	end)
	--- The height of everything, of which as much shows as fits.
	local content = State.value(0)
	local height = State.computed(
		scope,
		{ content, isSideways, Device.Viewport },
		function(whole, sideways, size): number
			local share = if sideways then MAX_HEIGHT_SIDEWAYS else MAX_HEIGHT
			return math.min(whole, math.floor(size.Y * share))
		end
	)

	local rows: { Instance } = { Shape.column(scope, 1.5) }
	for index in first.Options do
		table.insert(rows, option(scope, poll, index, vote))
	end

	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				content:set(Measure.size(column).Y)
			end,
		},
	}, {
		Shape.padding(scope, 3.5, 4),
		Shape.column(scope, 3),
		Label(scope, {
			Text = first.Question,
			Font = "SemiBold",
			Wrapped = true,
			-- Leaves room for the close button.
			Props = { Name = "Question", LayoutOrder = 1, Size = UDim2.new(1, -32, 0, 0) },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Options",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, rows),
		New(scope, "Frame", {
			Name = "Footer",
			LayoutOrder = 3,
			Size = State.computed(scope, { Theme.textSize("Small") }, function(size)
				return UDim2.new(1, 0, 0, size + 4)
			end),
		}, {
			Label(scope, {
				Text = State.computed(scope, { isOver }, function(over)
					return if over then "Result" else `From {first.From}`
				end),
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "From", Size = UDim2.new(1, -56, 1, 0) },
			}) :: Instance,
			Counter(scope, {
				Text = State.computed(scope, { left }, format),
				Size = "Small",
				Color = "Secondary",
				Props = {
					Name = "Time",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.fromScale(1, 0),
					Visible = State.computed(scope, { isOver }, function(over)
						return not over
					end),
				},
			}) :: Instance,
		}),
	})
	TextHeight(scope, column:FindFirstChild("Question") :: TextLabel)

	local window = Floating(scope, {
		Layer = options.Layer,
		Name = "Poll",
		Open = present,
		Width = State.computed(scope, { isSideways }, function(sideways)
			return if sideways then PollStore.NARROW_WIDTH else WIDTH
		end),
		Height = height,
		Sheet = false,
		Place = State.computed(scope, { options.Covered }, function(covered: Vector2): Floating.Place
			return function(available, size)
				if Device.Input:get() ~= "touch" then
					return Vector2.new(MARGIN, available.Y - size.Y - MARGIN)
				end
				if Device.Compact:get() and not isSideways:get() then
					local top = math.max((available.Y - size.Y) * 0.6, covered.X + MARGIN_ON_TOUCH)
					return Vector2.new((available.X - size.X) / 2, top)
				end
				local top = if isSideways:get() then 0 else covered.X
				return Vector2.new(available.X - size.X - MARGIN_ON_TOUCH, top + MARGIN_ON_TOUCH)
			end
		end),
		OnDismiss = PollStore.Dismiss,
		OnClosed = onClosed,
	})
	Scroller(scope, { Children = { column }, Props = { Parent = window.Body } })
	IconButton(scope, {
		Icon = "Close",
		Label = "Close",
		OnActivated = PollStore.Dismiss,
		Props = {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			ZIndex = 2,
			Parent = window.Body,
		},
	})
	window.DragFrom(column:FindFirstChild("Question") :: GuiObject)
end

return Theme.component("Poll", function(scope: Scope.Scope, options: Options)
	local list = State.computed(scope, { PollStore.Current }, function(current): { Types.PollUpdate }
		return if current then { current } else {}
	end)
	Each(scope, list, function(poll)
		return poll.Id
	end, function(entry)
		show(entry.Scope, options, entry.Item, entry.Present, entry.Remove)
		return true
	end)
	return options.Layer
end)
