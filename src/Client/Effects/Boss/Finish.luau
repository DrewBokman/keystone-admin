--!strict
--[[
	How it ended: whether they won, and who helped the most, with their share of the damage and what else they did. The best one has the
	color of a first place.
]]

local Client = script.Parent.Parent.Parent
local Avatar = require(Client.Components.Avatar)
local Device = require(Client.Core.Device)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

--- One of the best: their share of the damage in percent, weak spots that they broke, and people whom they helped up.
export type Best = { UserId: number, Name: string, Share: number, Broken: number, Helps: number }
export type Over = { IsWon: boolean, At: number, Text: string, Best: { Best } }

--- Pixels: the card, what is above the rows, a row, and what is left free on a low screen.
local WIDTH, HEAD, ROW, SPARE = 340, 74, 44, 84
--- Seconds until the first row comes, and between two.
local FIRST, APART = 0.35, 0.09

--- What somebody did besides hitting it, or nothing.
local function deeds(best: Best): string
	local list: { string } = {}
	if best.Broken > 0 then
		table.insert(list, if best.Broken == 1 then "1 weak spot" else `{best.Broken} weak spots`)
	end
	if best.Helps > 0 then
		table.insert(list, if best.Helps == 1 then "1 rescue" else `{best.Helps} rescues`)
	end
	return table.concat(list, ", ")
end

return function(
	scope: Scope.Scope,
	layer: Instance,
	title: string,
	over: Over,
	userId: number,
	shown: State.State<number>
)
	local scale = Motion.spring(scope, 0.85, Motion.Heavy)
	local opacity = Motion.fade(scope, 0)
	scale:To(1)
	opacity:To(1)
	local count = #over.Best
	local height = HEAD + count * ROW + (if count > 0 then 8 else 0)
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
			Position = State.computed(scope, { Device.Viewport }, function(size: Vector2)
				return UDim2.fromScale(0.5, if size.Y < 480 then 0.5 else 0.4)
			end),
			Size = UDim2.fromOffset(WIDTH, height),
			Parent = fade,
		},
	})
	New(scope, "UIScale", {
		Scale = State.computed(scope, { scale.Value, Device.Viewport }, function(value, size: Vector2)
			return value * math.min((size.Y - SPARE) / height, 1)
		end),
		Parent = card.Root,
	})
	local function line(
		name: string,
		text: string,
		size: string,
		font: string,
		color: string,
		y: number,
		high: number
	)
		Label(scope, {
			Text = text,
			Size = size,
			Font = font,
			Color = color,
			Props = {
				Name = name,
				Position = UDim2.fromOffset(16, y),
				Size = UDim2.new(1, -32, 0, high),
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = card.Body,
			},
		})
	end
	line(
		"Title",
		if over.IsWon then `{title} is defeated!` else `{title} got away`,
		"Title",
		"SemiBold",
		if over.IsWon then "Success" else "Text",
		14,
		26
	)
	line("Detail", over.Text, "Small", "Regular", "Secondary", 42, 20)
	for index, best in over.Best do
		local late = FIRST + index * APART
		local there = Motion.fade(scope, 0)
		local moved = Motion.spring(scope, 14, Motion.Open)
		there:To(1, Motion.after(late, Motion.Fade))
		moved:To(0, Motion.after(late, Motion.Open))
		local clear = State.computed(scope, { there.Value }, function(value)
			return 1 - value
		end)
		local isOwn = best.UserId == userId
		local more = deeds(best)
		New(scope, "Frame", {
			Name = `Best{index}`,
			Position = State.computed(scope, { moved.Value }, function(value)
				return UDim2.fromOffset(8 + math.round(value), HEAD + (index - 1) * ROW)
			end),
			Size = UDim2.new(1, -16, 0, ROW - 4),
			BackgroundColor3 = Theme.color("Raised"),
			BackgroundTransparency = State.computed(scope, { there.Value }, function(value)
				return if isOwn then 1 - value else 1
			end),
			Parent = card.Body,
		}, {
			Shape.corner(scope, "Control"),
			Label(scope, {
				Text = tostring(index),
				Font = "SemiBold",
				Color = if index == 1 then "Warning" else "Secondary",
				Props = {
					Name = "Place",
					Position = UDim2.fromOffset(4, 0),
					Size = UDim2.new(0, 22, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextTransparency = clear,
				},
			}) :: Instance,
			New(scope, "Frame", {
				Name = "Picture",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 32, 0.5, 0),
				Size = UDim2.fromOffset(30, 30),
			}, { Avatar(scope, { UserId = best.UserId, Name = best.Name, Side = 30 }) :: Instance }),
			Label(scope, {
				Text = best.Name,
				Font = "Medium",
				Props = {
					Name = "Name",
					Position = UDim2.fromOffset(72, if more == "" then 0 else 3),
					Size = UDim2.new(1, -140, if more == "" then 1 else 0, if more == "" then 0 else 18),
					TextTransparency = clear,
				},
			}) :: Instance,
			Label(scope, {
				Text = more,
				Size = "Tiny",
				Color = "Secondary",
				Props = {
					Name = "More",
					Position = UDim2.fromOffset(72, 21),
					Size = UDim2.new(1, -140, 0, 15),
					TextTransparency = clear,
				},
			}) :: Instance,
			Label(scope, {
				Text = `{best.Share}%`,
				Font = "SemiBold",
				Props = {
					Name = "Share",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -12, 0, 0),
					Size = UDim2.new(0, 60, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
					TextTransparency = clear,
				},
			}) :: Instance,
		})
	end
end
