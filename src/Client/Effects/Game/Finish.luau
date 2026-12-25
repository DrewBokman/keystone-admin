--!strict
--[[
	The end of a game: who won, on a podium that comes out of the card, and what the player got themselves. The confetti and the
	fireworks around it are in the world, from the server.
]]

local Client = script.Parent.Parent.Parent
local Avatar = require(Client.Components.Avatar)
local Device = require(Client.Core.Device)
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

local WIDTH, HEIGHT, PLAIN_HEIGHT = 320, 252, 92
--- Pixels of each step, the best first, where they stand from left to right, and when each comes up.
local STEPS, ORDER, DELAYS = { 62, 44, 30 }, { 2, 1, 3 }, { 0.65, 0.4, 0.2 }
local STEP_WIDTH, AVATAR = 84, 40
--- Pixels of a line about who was the best at something, over the first of them and below the last one, and seconds until they come.
local HONOR, HONORS_TOP, HONORS_LATE = 24, 9, 0.95
--- Pixels that the card leaves free on a low screen: the top bar of Roblox, and a little at both ends.
local SPARE = 76
--- The smallest that a line at the top gets for a long name.
local LEAST_TEXT = 9
local COLORS = { "Warning", "Text", "Secondary" }

return function(
	scope: Scope.Scope,
	layer: Instance,
	view: GameTypes.View,
	userId: number,
	shown: State.State<number>
)
	local result = view.Result :: GameTypes.Result
	local rows: { [number]: GameTypes.Row } = {}
	for _, row in view.Rows do
		rows[row.UserId] = row
	end
	local winners: { GameTypes.Row } = {}
	for _, id in result.Winners do
		if rows[id] then
			table.insert(winners, rows[id])
		end
	end
	local own = rows[userId]
	local hasPodium = #winners > 0
	local isLow = State.computed(scope, { Device.Viewport }, function(size: Vector2)
		return size.Y < 480
	end)
	local honors: { GameTypes.Honor } = if hasPodium then result.Honors or {} else {}
	local more = if #honors > 0 then #honors * HONOR + HONORS_TOP + 8 else 0
	local scale = Motion.spring(scope, 0.85, Motion.Heavy)
	local opacity = Motion.fade(scope, 0)
	scale:To(1)
	opacity:To(1)
	local fade = New(scope, "CanvasGroup", {
		Name = "Finish",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		GroupTransparency = State.computed(scope, { opacity.Value, shown }, function(value, there)
			return 1 - value * math.clamp(there, 0, 1)
		end),
		Parent = layer,
	})
	local card = Surface(scope, {
		Props = {
			Name = "Result",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(scope, { isLow }, function(low)
				return UDim2.fromScale(0.5, if low then 0.5 else 0.4)
			end),
			Size = UDim2.fromOffset(WIDTH, if hasPodium then HEIGHT + more else PLAIN_HEIGHT),
			Parent = fade,
		},
	})
	New(scope, "UIScale", {
		Scale = State.computed(scope, { scale.Value, Device.Viewport }, function(value, size: Vector2)
			return value * math.min((size.Y - SPARE) / (HEIGHT + more), 1)
		end),
		Parent = card.Root,
	})

	-- Long names make the text smaller, or what they did wouldn't fit after them.
	local function line(name: string, text: string, size: string, font: string, color: string, y: number)
		local label = Label(scope, {
			Text = text,
			Size = size,
			Font = font,
			Color = color,
			Props = {
				Name = name,
				Position = UDim2.fromOffset(16, y),
				Size = UDim2.new(1, -32, 0, 24),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextScaled = true,
				Parent = card.Body,
			},
		})
		New(scope, "UITextSizeConstraint", {
			MinTextSize = LEAST_TEXT,
			MaxTextSize = Theme.textSize(size),
			Parent = label,
		})
	end
	line("Title", result.Title, "Title", "SemiBold", "Text", 16)
	line("Detail", result.Detail, "Small", "Regular", "Secondary", 42)
	if not hasPodium then
		return
	end

	for place, row in winners do
		local column = if #winners == 1
			then 0
			elseif #winners == 2 then ORDER[place] - 1.5
			else ORDER[place] - 2
		local height = Motion.spring(scope, 0, Motion.Open)
		height:To(STEPS[place], Motion.after(DELAYS[place], Motion.Open))
		local pop = Motion.spring(scope, 0, Motion.Pop)
		pop:To(1, Motion.after(DELAYS[place] + 0.12, Motion.Pop))
		New(scope, "Frame", {
			Name = `Step{place}`,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, column * (STEP_WIDTH + 6), 0, HEIGHT - 34),
			Size = State.computed(scope, { height.Value }, function(pixels)
				return UDim2.fromOffset(STEP_WIDTH, math.max(math.round(pixels), 0))
			end),
			Parent = card.Body,
		}, {
			New(scope, "Frame", {
				Name = "Block",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 0,
				BackgroundColor3 = Theme.color("Pressed"),
				ClipsDescendants = true,
			}, {
				Shape.corner(scope, "Control"),
				New(scope, "Frame", {
					Name = "Edge",
					Size = UDim2.new(1, 0, 0, 3),
					BackgroundTransparency = 0,
					BackgroundColor3 = Theme.color(COLORS[place]),
				}),
				Label(scope, {
					Text = tostring(place),
					Size = "Title",
					Font = "SemiBold",
					Color = COLORS[place],
					Props = {
						Name = "Place",
						Position = UDim2.fromOffset(0, 5),
						Size = UDim2.new(1, 0, 0, 22),
						TextXAlignment = Enum.TextXAlignment.Center,
					},
				}) :: Instance,
			}),
			Label(scope, {
				Text = row.Name,
				Size = "Small",
				Font = "Medium",
				Props = {
					Name = "Name",
					AnchorPoint = Vector2.new(0.5, 1),
					Position = UDim2.new(0.5, 0, 0, -4),
					Size = UDim2.new(1, 0, 0, 18),
					TextXAlignment = Enum.TextXAlignment.Center,
				},
			}) :: Instance,
			New(scope, "Frame", {
				Name = "Picture",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 0, -24),
				Size = UDim2.fromOffset(AVATAR, AVATAR),
			}, {
				Avatar(scope, { UserId = row.UserId, Name = row.Name, Side = AVATAR }) :: Instance,
				New(scope, "UIScale", {
					Scale = State.computed(scope, { pop.Value }, function(value)
						return math.max(value, 0.01)
					end),
				}),
			}),
		})
	end
	if own then
		local score = if view.Kind == "zombies"
			-- Whoever was a zombie all along has no time, and their score is how many they caught.
			then if own.Time then `alive for {Say.Time(own.Time)}` else `{own.Score} caught`
			else Say.Score(view, own, 0) .. if view.Mode == "freeze" then " points" else ""
		line(
			"Own",
			if own.Place then `You: {Say.Place(own.Place)}, {score}` else `You: {score}`,
			"Small",
			"Medium",
			"Text",
			HEIGHT - 29
		)
	end
	if #honors == 0 then
		return
	end
	New(scope, "Frame", {
		Name = "Honors",
		Position = UDim2.fromOffset(16, HEIGHT),
		Size = UDim2.new(1, -32, 0, 1),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.color("Line"),
		Parent = card.Body,
	})
	for index, honor in honors do
		-- One after another, once everybody stands on the podium.
		local late = HONORS_LATE + index * 0.14
		local there = Motion.fade(scope, 0)
		there:To(1, Motion.after(late, Motion.Fade))
		local clear = State.computed(scope, { there.Value }, function(value)
			return 1 - value
		end)
		local function part(
			name: string,
			text: string,
			font: string,
			color: string,
			at: UDim2,
			size: UDim2,
			right: boolean
		)
			return Label(scope, {
				Text = text,
				Size = "Small",
				Font = font,
				Color = color,
				Props = {
					Name = name,
					Position = at,
					Size = size,
					TextTransparency = clear,
					TextXAlignment = if right then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left,
				},
			}) :: Instance
		end
		New(scope, "Frame", {
			Name = `Honor{index}`,
			Position = UDim2.fromOffset(16, HEIGHT + HONORS_TOP + (index - 1) * HONOR),
			Size = UDim2.new(1, -32, 0, HONOR),
			Parent = card.Body,
		}, {
			part("Label", honor.Label, "Regular", "Secondary", UDim2.new(), UDim2.new(0, 104, 1, 0), false),
			part(
				"Name",
				honor.Name,
				"Medium",
				"Text",
				UDim2.fromOffset(108, 0),
				UDim2.new(1, -160, 1, 0),
				false
			),
			part(
				"Value",
				honor.Value,
				"SemiBold",
				"Text",
				UDim2.new(1, -48, 0, 0),
				UDim2.new(0, 48, 1, 0),
				true
			),
		})
	end
end
