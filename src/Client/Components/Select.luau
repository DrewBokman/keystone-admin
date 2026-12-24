--!strict
--[[
	Shows what is chosen, and opens a Menu to choose something else.

		Select(scope, {
			Items = { { Id = "kick", Label = "Kick" }, { Id = "off", Label = "Off" } },
			Selected = mode,              -- a state with the ID of what is chosen
			OnSelected = function(id) mode:set(id) end,
		})

	For a few values with short names next to each other use Tabs or Choices, and for values that can be typed as
	well ComboField.
]]

local Client = script.Parent.Parent
local Icon = require(script.Parent.Icon)
local Interaction = require(script.Parent.Interaction)
local Label = require(script.Parent.Label)
local Menu = require(script.Parent.Menu)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Item = {
	Id: string,
	Label: string,
	--- A role's colour, for example.
	Dot: Color3?,
}

export type Options = {
	Items: State.Can<{ Item }>,
	Selected: State.State<string>,
	OnSelected: (id: string) -> (),
	--- Shown when nothing in the list is chosen.
	Placeholder: string?,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	--- What is chosen can't be used, which the outline shows.
	Invalid: State.State<boolean>?,
	Props: New.Properties?,
}

--- Fills the width it is given unless Props has a Size.
return Theme.component("Select", function(scope: Scope.Scope, options: Options): TextButton
	local isOpen = State.value(false)
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local chosen = State.computed(
		scope,
		{ State.from(options.Items), options.Selected },
		function(items: { Item }, id): Item?
			for _, item in items do
				if item.Id == id then
					return item
				end
			end
			return nil
		end
	)
	local root: TextButton = New(scope, "TextButton", {
		Name = "Select",
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				isOpen:set(not isOpen:get())
			end,
		},
	}, nil, options.Props)
	local interaction = Interaction.watch(scope, root)
	local fill = State.computed(
		scope,
		{ interaction.State, Theme.color("Raised"), Theme.color("Hover"), Theme.color("Pressed") },
		function(state, rest, hover, pressed): Color3
			return if state == "rest" then rest elseif state == "hover" then hover else pressed
		end
	)
	local line = State.computed(scope, {
		isOpen,
		options.Invalid or State.value(false),
		Theme.color("Accent"),
		Theme.color("Danger"),
		Theme.color("Line"),
	}, function(open, invalid, accent, danger, rest): Color3
		return if invalid then danger elseif open then accent else rest
	end)
	local color = State.computed(
		scope,
		{ disabled, chosen, Theme.color("Text"), Theme.color("Secondary"), Theme.color("Faint") },
		function(off, item, normal, quiet, faint): Color3
			return if off then faint elseif item then normal else quiet
		end
	)
	local label = Label(scope, {
		Text = State.computed(scope, { chosen }, function(item: Item?)
			return if item then item.Label else options.Placeholder or "Choose"
		end),
		Color = color,
		Props = { LayoutOrder = 2, Size = UDim2.fromScale(0, 1) },
	})
	Shape.fill(scope).Parent = label
	New(scope, "Frame", {
		Name = "Face",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		Shape.padding(scope, 0, 3),
		Shape.row(scope, 2),
		New(scope, "Frame", {
			Name = "Dot",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = State.computed(
				scope,
				{ chosen, Theme.color("Role") },
				function(item: Item?, rest)
					return if item and item.Dot then item.Dot else rest
				end
			),
			BackgroundTransparency = 0,
			Visible = State.computed(scope, { chosen }, function(item: Item?)
				return item ~= nil and item.Dot ~= nil
			end),
		}, { Shape.corner(scope, "Round") }),
		label,
		Icon(scope, {
			Name = "ChevronDown",
			Size = 12,
			Props = {
				LayoutOrder = 3,
				Rotation = Motion.follow(
					scope,
					State.computed(scope, { isOpen }, function(open)
						return if open then 180 else 0
					end),
					Motion.Glide
				),
			},
		}) :: Instance,
	})
	Menu(scope, {
		Open = isOpen,
		Anchor = root,
		Items = options.Items :: any,
		Selected = options.Selected,
		OnSelected = options.OnSelected,
	})
	return root
end)
