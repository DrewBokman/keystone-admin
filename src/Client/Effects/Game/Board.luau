--!strict
--[[
	The scoreboard: who is ahead, what each one is, and what they have. Rows glide to their new places. With a mouse it is at
	the left, below the chat. On a phone it opens under the bar when that is pressed.

	The number of rows is limited by the screen. The player's own row is always among them.
]]

local Client = script.Parent.Parent.Parent
local Avatar = require(Client.Components.Avatar)
local Button = require(Client.Components.Button)
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

export type Options = {
	Layer: Instance,
	View: State.State<GameTypes.View>,
	--- Server time, a few times a second.
	Now: State.State<number>,
	UserId: number,
	IsOpen: State.State<boolean>,
	Shown: State.State<number>,
	OnLeave: () -> (),
}

type Line = { Row: GameTypes.Row, Place: number }

local WIDTH, NARROW = 264, 280
local ROW, HEAD, PAD = 30, 34, 8
--- Pixels from the top on a touch screen, which is below the bar and its line.
local UNDER_BAR, MARGIN = 88, 12
--- Pixels of a touch screen that are left for the bar of Roblox and below the board.
local SPARE = 70

--- Best first: in a race by place, otherwise by what they have. Those who are still in it come before the others.
local function sort(view: GameTypes.View, now: number): { GameTypes.Row }
	local rows = table.clone(view.Rows)
	local function group(row: GameTypes.Row): number
		if view.Kind == "race" then
			return 0
		elseif
			row.Role == "hider"
			or row.Role == "alive"
			or (row.Role == "free" and view.Mode ~= "classic")
		then
			return 1
		elseif view.Kind == "hideandseek" then
			return if row.Role == "seeker" then 2 else 3
		end
		return if view.Mode == "classic" then 0 else 2
	end
	table.sort(rows, function(a: GameTypes.Row, b: GameTypes.Row): boolean
		if a.Place and b.Place and a.Place ~= b.Place then
			return a.Place < b.Place
		elseif group(a) ~= group(b) then
			return group(a) < group(b)
		end
		-- By whole seconds, so that nobody jumps back and forth.
		local first, second = Say.Worth(a, now) // 1, Say.Worth(b, now) // 1
		return if first == second then a.UserId < b.UserId else first > second
	end)
	return rows
end

return function(scope: Scope.Scope, options: Options)
	local isTouch = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	local most = State.computed(scope, { Device.Viewport, isTouch }, function(size: Vector2, touch)
		local room = if touch then size.Y - UNDER_BAR - SPARE else size.Y * 0.5
		return math.clamp((room - HEAD - 60) // ROW, 3, 10)
	end)
	local lines = State.computed(
		scope,
		{ options.View, options.Now, most },
		function(view: GameTypes.View, now, limit: number): { Line }
			local list: { Line } = {}
			for place, row in sort(view, now) do
				if #list < limit then
					table.insert(list, { Row = row, Place = place })
				elseif row.UserId == options.UserId then
					list[limit] = { Row = row, Place = place }
				end
			end
			return list
		end
	)
	local count = State.computed(scope, { lines }, function(list: { Line })
		return #list
	end)
	local footer = State.computed(scope, { Theme.Control }, function(height)
		return height + PAD
	end)

	local open = Motion.follow(
		scope,
		State.computed(scope, { options.IsOpen }, function(isOpen)
			return if isOpen then 1 else 0
		end),
		Motion.Open
	)
	local opacity = Motion.fade(scope, 0)
	scope:Add(options.IsOpen:observe(function(isOpen)
		opacity:To(if isOpen then 1 else 0)
	end))
	local fade = New(scope, "CanvasGroup", {
		Name = "Board",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		GroupTransparency = State.computed(scope, { opacity.Value, options.Shown }, function(value, shown)
			return 1 - value * math.clamp(shown, 0, 1)
		end),
		Visible = State.computed(scope, { opacity.Value }, function(value)
			return value > 0.01
		end),
		Parent = options.Layer,
	})
	local board = Surface(scope, {
		Visible = options.IsOpen,
		Props = {
			Name = "Board",
			AnchorPoint = State.computed(scope, { isTouch }, function(touch)
				return if touch then Vector2.new(0.5, 0) else Vector2.new(0, 0.5)
			end),
			Position = State.computed(scope, { isTouch, open }, function(touch, value)
				local moved = math.round((1 - value) * 14)
				return if touch
					then UDim2.new(0.5, 0, 0, UNDER_BAR - moved)
					else UDim2.new(0, MARGIN - moved, 0.62, 0)
			end),
			Size = State.computed(scope, {
				Motion.follow(scope, count, Motion.Size),
				isTouch,
				footer,
			}, function(rows, touch, foot)
				return UDim2.fromOffset(
					if touch then NARROW else WIDTH,
					math.round(HEAD + rows * ROW + foot + PAD)
				)
			end),
			Parent = fade,
		},
	})
	Label(scope, {
		Text = State.computed(scope, { options.View }, function(view: GameTypes.View)
			return if view.Kind == "race" and view.Laps > 1
				then `{view.Title}, {view.Laps} laps`
				else view.Title
		end),
		Font = "SemiBold",
		Props = {
			Name = "Title",
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(1, -24, 0, HEAD),
			Parent = board.Body,
		},
	})
	local list = New(scope, "Frame", {
		Name = "Rows",
		Position = UDim2.fromOffset(0, HEAD),
		Size = State.computed(scope, { count }, function(rows)
			return UDim2.new(1, 0, 0, rows * ROW)
		end),
		Parent = board.Body,
	})

	Each(scope, lines, function(line: Line)
		return line.Row.UserId
	end, function(entry)
		local own, item = entry.Scope, entry.Item
		local isMe = item:get().Row.UserId == options.UserId
		local index = Motion.follow(own, entry.Index, Motion.Glide)
		local color = Theme.color
		New(own, "Frame", {
			Name = "Row",
			Position = State.computed(own, { index }, function(place)
				return UDim2.fromOffset(6, math.round((place - 1) * ROW))
			end),
			Size = UDim2.new(1, -12, 0, ROW - 2),
			BackgroundColor3 = color("Selected"),
			BackgroundTransparency = if isMe then 0 else 1,
			Parent = list,
		}, {
			Shape.corner(own, "Control"),
			Label(own, {
				Text = State.computed(own, { item }, function(line: Line)
					return tostring(line.Place)
				end),
				Size = "Small",
				Color = "Secondary",
				Props = {
					Name = "Place",
					Size = UDim2.new(0, 22, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Center,
				},
			}) :: Instance,
			Avatar(own, {
				UserId = item:get().Row.UserId,
				Name = item:get().Row.Name,
				Side = 20,
				Props = { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 24, 0.5, 0) },
			}) :: Instance,
			Label(own, {
				Text = item:get().Row.Name,
				Size = "Small",
				Font = if isMe then "SemiBold" else "Regular",
				Props = {
					Name = "Name",
					Position = UDim2.fromOffset(50, 0),
					Size = UDim2.new(1, -134, 1, 0),
				},
			}) :: Instance,
			New(own, "Frame", {
				Name = "Role",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -8, 0.5, 0),
				Size = UDim2.fromOffset(8, 8),
				BackgroundTransparency = 0,
				BackgroundColor3 = Say.Color(
					own,
					State.computed(own, { item }, function(line: Line)
						return line.Row
					end)
				),
			}, { Shape.corner(own, "Round") }),
			Label(own, {
				Text = State.computed(
					own,
					{ item, options.View, options.Now },
					function(line: Line, view, now)
						return Say.Score(view, line.Row, now)
					end
				),
				Size = "Small",
				Font = "Medium",
				Props = {
					Name = "Score",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -24, 0, 0),
					Size = UDim2.new(0, 60, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
				},
			}) :: Instance,
		})
		return nil
	end)

	Button(scope, {
		Label = "Leave the game",
		Variant = "ghost",
		OnActivated = options.OnLeave,
		Props = {
			Name = "Leave",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -PAD),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.new(1, -2 * PAD, 0, height)
			end),
			Parent = board.Body,
		},
	})
end
