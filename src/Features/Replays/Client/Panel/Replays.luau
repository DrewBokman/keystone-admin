--!strict
--[[
	A list of what can be played back of one player. Each row has when it was, what is on it, where it was recorded, and
	plays it when pressed.

		Replays(scope, { List = replays, Now = context.Now, Parent = section, Order = 1 })
]]

local Each = require("@Client/Core/Each")
local Icon = require("@Client/Components/Icon")
local Interaction = require("@Client/Components/Interaction")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")
local Words = require("@Client/Apps/Panel/Words")

export type Options = {
	List: State.State<{ Views.Replay }>,
	Now: State.State<number>,
	Parent: Instance,
	Order: number,
}

--- The command that plays one by its number.
local COMMAND = "rewatch"
--- Side of the mark at the left.
local MARK = 32

return function(scope: Scope.Scope, options: Options): Frame
	local root: Frame = New(scope, "Frame", {
		Name = "Replays",
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	}, { Shape.column(scope, 1.5) })
	Each(scope, options.List, function(replay: Views.Replay)
		return replay.Id
	end, function(entry)
		local own = entry.Scope
		local button: TextButton
		button = New(own, "TextButton", {
			Name = "Replay",
			LayoutOrder = entry.Index,
			Size = State.computed(own, { Parts.TwoLines }, function(height)
				return UDim2.new(1, 0, 0, height)
			end),
			BackgroundColor3 = Theme.color("Raised"),
			BackgroundTransparency = 0,
			SelectionImageObject = Shape.selection(own, "Control"),
			On = {
				Activated = function()
					Runner.Run(`{COMMAND} {entry.Item:get().Id}`, Measure.center(button))
				end,
			},
			Parent = root,
		}, {
			Shape.corner(own, "Control"),
			New(own, "Frame", {
				Name = "Mark",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 10, 0.5, 0),
				Size = UDim2.fromOffset(MARK, MARK),
				BackgroundColor3 = Theme.color("Accent"),
				BackgroundTransparency = 0.84,
			}, {
				Shape.corner(own, "Round"),
				Icon(own, {
					Name = "Play",
					Color = Theme.color("Accent"),
					Props = {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.new(0.5, 1, 0.5, 0),
					},
				}) :: Instance,
			}),
		})
		Interaction.wash(own, button)
		Parts.Lines(own, {
			Title = State.computed(own, { entry.Item }, function(replay: Views.Replay)
				return replay.Text
			end),
			Detail = State.computed(own, { entry.Item }, function(replay: Views.Replay)
				local found = if replay.Findings > 0
					then `{Words.count(replay.Findings, "finding")} on it`
					else "Nothing found on it"
				local home = replay.Elsewhere
				if not home then
					return found
				elseif not home.IsRunning then
					return `{found} · {if home.Place then `{home.Place}, closed` else "Server closed"}`
				end
				return `{found} · {home.Place or "Another server"}`
			end),
			Aside = State.computed(own, { entry.Item, options.Now }, function(replay: Views.Replay, now)
				return Words.ago(replay.At, now)
			end),
			Left = MARK + 20,
			Parent = button,
		})
		return nil
	end)
	return root
end
