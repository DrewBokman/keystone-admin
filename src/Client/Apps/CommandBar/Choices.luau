--!strict
--[[
	The best suggestions side by side, for a phone held sideways, whose keyboard leaves no room
	for rows. Scrolls with a finger.
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Avatar = require(Client.Components.Avatar)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Rich = require(script.Parent.Rich)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Suggestion = Autocomplete.Suggestion

export type Options = {
	Suggestions: State.State<{ Suggestion }>,
	Selected: State.State<number?>,
	OnAccept: (index: number) -> (),
	Props: New.Properties?,
}

--- More than anyone scrolls through. Typing another letter is quicker.
local MAX = 16

return function(scope: Scope.Scope, options: Options): ScrollingFrame
	local root: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Choices",
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, { Shape.row(scope, 1.5) }, options.Props)

	for index = 1, MAX do
		local suggestion = State.computed(scope, { options.Suggestions }, function(list: { Suggestion })
			return list[index]
		end)
		local isPerson = State.computed(scope, { suggestion }, function(item: Suggestion?)
			return item ~= nil and item.UserId ~= nil
		end)
		local button: TextButton = New(scope, "TextButton", {
			Name = "Choice",
			LayoutOrder = index,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
			Visible = State.computed(scope, { suggestion }, function(item: Suggestion?)
				return item ~= nil
			end),
			On = {
				Activated = function()
					options.OnAccept(index)
				end,
			},
			Parent = root,
		})
		local interaction = Interaction.watch(scope, button)
		New(scope, "Frame", {
			Name = "Face",
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.new(1, 0, 1, -8),
			Position = UDim2.fromOffset(0, 4),
			BackgroundColor3 = State.computed(scope, {
				options.Selected,
				interaction.State,
				Theme.color("Selected"),
				Theme.color("Raised"),
				Theme.color("Pressed"),
			}, function(selected: number?, state, marked, rest, pressed)
				return if state == "pressed" then pressed elseif selected == index then marked else rest
			end),
			BackgroundTransparency = 0,
			Parent = button,
		}, {
			Shape.corner(scope, "Control"),
			Shape.padding(scope, 0, 3),
			Shape.row(scope, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
			New(scope, "UIScale", { Scale = interaction.Scale }),
			Avatar(scope, {
				UserId = State.computed(scope, { suggestion }, function(item: Suggestion?)
					return if item then item.UserId or 0 else 0
				end),
				Name = State.computed(scope, { suggestion }, function(item: Suggestion?)
					return if item then item.Label else ""
				end),
				Side = 20,
				Props = { LayoutOrder = 1, Visible = isPerson },
			}) :: Instance,
			Label(scope, {
				Text = State.computed(
					scope,
					{ suggestion, Theme.color("Secondary") },
					function(item: Suggestion?, secondary)
						return if item
							then Rich.emphasise(
								item.Label,
								item.Matches,
								if item.Kind == "player" then secondary else nil
							)
							else ""
					end
				),
				Props = {
					LayoutOrder = 2,
					RichText = true,
					FontFace = State.computed(
						scope,
						{ suggestion, Theme.font("Mono"), Theme.font("Medium") },
						function(item: Suggestion?, mono, medium)
							return if item and (item.Kind == "command" or item.Kind == "pin")
								then mono
								else medium
						end
					),
				},
			}) :: Instance,
		})
	end
	scope:Add(options.Suggestions:onChange(function()
		root.CanvasPosition = Vector2.zero
	end))
	return root
end
