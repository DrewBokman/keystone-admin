--!strict
--- Every command, to look for the one that somebody wants to change.

local Client = script.Parent.Parent.Parent.Parent
local Context = require(script.Parent.Parent.Context)
local GameSettings = require(Client.Stores.GameSettings)
local Header = require(script.Parent.Parent.Header)
local ListPage = require(script.Parent.Parent.ListPage)
local Parts = require(script.Parent.Parent.Parts)
local Scope = require(Client.Core.Scope)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local State = require(Client.Core.State)
local Status = require(script.Parent.Parent.Status)
local Tabs = require(Client.Components.Tabs)
local TextField = require(Client.Components.TextField)
local Values = require(Client.Stores.GameSettings.Values)
local VirtualList = require(Client.Components.VirtualList)

type Scope = Scope.Scope
type Command = SettingsTypes.Command

type Item = { Command: Command, IsOff: boolean, State: string, IsChanged: boolean }

--- What is typed and which are shown, kept while a command is open.
local search = State.value("")
local filter = State.value("all")

--- What is different about a command, in a few words, and whether that isn't saved yet.
local function describe(view: Values.View, command: Command): Item
	local disabled = Values.Read(view, `Commands.{command.Name}.Disabled`)
	local cooldown = Values.Read(view, `Commands.{command.Name}.Cooldown`)
	local permission = Values.Read(view, `Commands.{command.Name}.Permission`)
	local isDraft = disabled.IsChanged or cooldown.IsChanged
	local text = ""
	if isDraft then
		text = "Not saved yet"
	elseif disabled.Value == true then
		text = "Off"
	elseif cooldown.Value ~= nil or permission.Value ~= nil then
		text = "Changed"
	end
	return { Command = command, IsOff = disabled.Value == true, State = text, IsChanged = text ~= "" }
end

return function(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	back: () -> ()
)
	Header(scope, context, { Title = "Commands", OnBack = back, Props = { Parent = parent } })
	TextField(scope, {
		Text = search,
		Placeholder = "Search commands",
		Icon = "Search",
		MaxLength = 100,
		Props = ListPage.Field(scope, context, parent, 0),
	})
	Tabs(scope, {
		Items = {
			{ Id = "all", Label = "All" },
			{ Id = "changed", Label = "Changed" },
			{ Id = "off", Label = "Off" },
		},
		Selected = filter,
		OnSelected = function(id)
			filter:set(id)
		end,
		Stretch = true,
		Props = ListPage.Field(scope, context, parent, 1),
	})
	local area = ListPage.Area(scope, context, parent, { Fields = 2 })
	local items = State.computed(
		scope,
		{ view, search, filter },
		function(current: Values.View, text, which): { Item }
			local list: { Item } = {}
			for _, command in current.Outline.Commands do
				local words =
					`{command.Name} {table.concat(command.Aliases, " ")} {command.Category} {command.Description}`
				if not Parts.Matches(words, text) then
					continue
				end
				local item = describe(current, command)
				if
					which == "all"
					or (which == "off" and item.IsOff)
					or (which == "changed" and item.IsChanged)
				then
					table.insert(list, item)
				end
			end
			return list
		end
	)
	VirtualList(scope, {
		Items = items,
		RowHeight = Parts.TwoLines,
		Padding = 8,
		Key = function(item: Item)
			return item.Command.Name
		end,
		CreateRow = function(own, row)
			Parts.Lines(own, {
				Title = State.computed(own, { row.Item }, function(item: Item)
					return item.Command.Name
				end),
				Detail = State.computed(own, { row.Item }, function(item: Item)
					return item.Command.Description
				end),
				Aside = State.computed(own, { row.Item }, function(item: Item)
					return if item.State ~= "" then item.State else item.Command.Category
				end),
				Parent = row.Button,
			})
		end,
		OnActivated = function(item: Item)
			GameSettings.Page:set(`commands/{item.Command.Name}`)
		end,
		Props = { Parent = area },
	})
	Status.Create(scope, {
		Info = State.computed(scope, { items, search, filter }, function(list, text, which): Status.Info?
			if #list > 0 then
				return nil
			elseif text ~= "" then
				return { Icon = "Search", Title = `No command matches "{text}"` }
			end
			return {
				Icon = "Prompt",
				Title = if which == "off"
					then "No command is turned off"
					else "Nothing is changed about any command",
				Text = "Choose one under All to change it.",
			}
		end),
		Parent = area,
	})
end
