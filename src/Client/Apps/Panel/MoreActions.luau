--!strict
--- Every command that can be used on someone and isn't among the main buttons, by category and
--- searchable.

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local ActionGroup = require(script.Parent.ActionGroup)
local Each = require(Client.Core.Each)
local Icon = require(Client.Components.Icon)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)

type Scope = Scope.Scope
type Target = Actions.Target

export type Options = {
	--- Tells its forms apart from those of others.
	Name: string,
	Offer: State.State<Actions.Offer>,
	Target: State.State<Target>,
	OnRan: () -> (),
	Parent: Instance,
	Order: number,
}

--- A category of commands that opens when it is pressed.
local function category(
	scope: Scope,
	parent: Instance,
	entry: Each.Entry<{ Category: string, Commands: { Types.CatalogCommand } }>,
	target: State.State<Target>,
	place: string,
	onRan: () -> ()
)
	local name = entry.Item:get().Category
	local isOpen = State.computed(scope, { Panel.OpenCategories }, function(open)
		return open[name] == true
	end)
	local turn = Motion.follow(
		scope,
		State.computed(scope, { isOpen }, function(open)
			return if open then 90 else 0
		end),
		Motion.Glide
	)
	local root: Frame = New(scope, "Frame", {
		Name = name,
		LayoutOrder = State.computed(scope, { entry.Index }, function(index)
			return 10 + index
		end),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.column(scope, 0) })
	local head: TextButton = New(scope, "TextButton", {
		Name = "Head",
		LayoutOrder = 1,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				Panel.Toggle(Panel.OpenCategories, name)
			end,
		},
		Parent = root,
	}, { Shape.corner(scope, "Control") })
	Interaction.wash(scope, head)
	New(scope, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = head }, {
		Shape.row(scope, 2),
		Shape.padding(scope, 0, 1),
		Icon(scope, {
			Name = "ChevronRight",
			Size = 12,
			Props = { LayoutOrder = 1, Rotation = turn },
		}) :: Instance,
		Label(scope, { Text = name, Font = "Medium", Props = { LayoutOrder = 2 } }) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { entry.Item }, function(group)
				return tostring(#group.Commands)
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, content)
			Shape.padding(own, 1, 0, 2, 0).Parent = content
			ActionGroup(own, {
				Name = `{place} {name}`,
				Commands = State.computed(own, { entry.Item }, function(group)
					return group.Commands
				end),
				ByName = true,
				Target = target,
				OnRan = onRan,
				Parent = content,
				Order = 1,
			})
		end,
		Props = { LayoutOrder = 2, Parent = root },
	})
end

return function(scope: Scope, options: Options)
	local offer, target, name, onRan = options.Offer, options.Target, options.Name, options.OnRan
	local search = Panel.Search.actions
	local groups = State.computed(scope, { offer }, function(offered: Actions.Offer)
		return offered.Groups
	end)
	local section = Parts.Section(scope, options.Parent, options.Order, "More actions", {
		Visible = State.computed(scope, { groups }, function(list)
			return #list > 0
		end),
	})
	TextField(scope, {
		Text = search,
		Placeholder = "Search actions",
		Icon = "Search",
		MaxLength = 50,
		Props = { LayoutOrder = 1, Parent = section },
	})
	local found = State.computed(scope, { groups, search }, function(list, text)
		local commands: { Types.CatalogCommand } = {}
		if text ~= "" then
			for _, group in list do
				for _, command: Types.CatalogCommand in group.Commands do
					local words =
						`{command.Name} {table.concat(command.Aliases, " ")} {command.Description} {group.Category}`
					if Parts.Matches(words, text) then
						table.insert(commands, command)
					end
				end
			end
		end
		return commands
	end)
	Reveal(scope, {
		Open = State.computed(scope, { search }, function(text)
			return text ~= ""
		end),
		Build = function(own, content)
			Shape.column(own, 1).Parent = content
			ActionGroup(own, {
				Name = `{name} search`,
				Commands = found,
				ByName = true,
				Target = target,
				OnRan = onRan,
				Parent = content,
				Order = 1,
			})
			Label(own, {
				Text = "No action matches that.",
				Color = "Secondary",
				Props = {
					LayoutOrder = 2,
					Visible = State.computed(own, { found }, function(commands)
						return #commands == 0
					end),
					Parent = content,
				},
			})
		end,
		Props = { LayoutOrder = 2, Parent = section },
	})
	local categories: Frame = New(scope, "Frame", {
		Name = "Categories",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = State.computed(scope, { search }, function(text)
			return text == ""
		end),
		Parent = section,
	}, { Shape.column(scope, 0) })
	Each(scope, groups, function(group)
		return group.Category
	end, function(entry)
		category(entry.Scope, categories, entry, target, name, onRan)
		return nil
	end)
end
