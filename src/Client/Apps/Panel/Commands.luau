--!strict
--- Every command the player can use, by category, and how to use them.

local Client = script.Parent.Parent.Parent
local Shared = Client.Parent.Shared
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Context)
local Describe = require(Shared.Describe)
local Header = require(script.Parent.Header)
local IconButton = require(Client.Components.IconButton)
local Icon = require(Client.Components.Icon)
local Label = require(Client.Components.Label)
local ListPage = require(script.Parent.ListPage)
local ListSearch = require(script.Parent.ListSearch)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Panel = require(Client.Stores.Panel)
local Parser = require(Shared.Parser)
local Parts = require(script.Parent.Parts)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local Shortcuts = require(Client.Stores.Shortcuts)
local Split = require(script.Parent.Split)
local State = require(Client.Core.State)
local Status = require(script.Parent.Status)
local SuggestCommands = require(Shared.Completion.Commands)
local Types = require(Shared.Types)
local VirtualList = require(Client.Components.VirtualList)
local Windows = require(Client.Stores.Windows)

type Command = Types.CatalogCommand

--- A row of the list: a command, or the heading of a category.
type Row = {
	Key: string,
	Command: Command?,
	Category: string,
	Count: number,
	Closed: boolean,
}

--- Values of an argument are only listed up to this many.
local MAX_VALUES = 12

local function keyOf(row: Row): string
	return row.Key
end

--- Commands by category, without those of closed ones.
local function byCategory(commands: { Command }, closed: { [string]: boolean }): { Row }
	local sorted = table.clone(commands)
	table.sort(sorted, function(a: Command, b: Command)
		if a.Category ~= b.Category then
			return a.Category < b.Category
		end
		return a.Name < b.Name
	end)
	local counts: { [string]: number } = {}
	for _, command in sorted do
		counts[command.Category] = (counts[command.Category] or 0) + 1
	end
	local rows: { Row } = {}
	local category = nil
	for _, command in sorted do
		local name = command.Category
		local isClosed = closed[name] == true
		if name ~= category then
			category = name
			table.insert(rows, {
				Key = `category {name}`,
				Category = name,
				Count = counts[name],
				Closed = isClosed,
			})
		end
		if not isClosed then
			table.insert(rows, {
				Key = command.Name,
				Command = command,
				Category = name,
				Count = 0,
				Closed = false,
			})
		end
	end
	return rows
end

--- Commands that fit a search, best first. Finds them by what they do and with typing mistakes,
--- like the command bar does.
local function search(catalog: Types.Catalog, text: string, usage: { [string]: number }): { Row }
	local rows: { Row } = {}
	for _, suggestion in SuggestCommands.Suggest(catalog, text, usage) do
		local command = Session.FindCommand(suggestion.Label)
		if command then
			table.insert(rows, {
				Key = command.Name,
				Command = command,
				Category = command.Category,
				Count = 0,
				Closed = false,
			})
		end
	end
	return rows
end

local function details(scope: Scope.Scope, context: Context.Context, name: string, parent: Frame)
	local command = Session.FindCommand(name)
	if not command then
		return
	end
	local catalog = Session.Catalog:get()

	local use: TextButton
	use = Button(scope, {
		Label = "Use",
		Variant = "primary",
		OnActivated = function()
			Windows.OpenBar(`{command.Name} `, Measure.center(use))
		end,
	}) :: TextButton
	local tools: { Instance } = { use }
	if Shortcuts.CanUse() and command.Category ~= "Shortcuts" and not Parser.TakesCode(command.Args) then
		for _, pinned in { false, true } do
			local pin: TextButton
			pin = IconButton(scope, {
				Icon = if pinned then "Pinned" else "Pin",
				Label = if pinned then "Unpin" else "Pin to the command bar",
				Color = if pinned then "Accent" else nil,
				LitColor = if pinned then "Accent" else nil,
				OnActivated = function()
					task.spawn(Shortcuts.TogglePin, command.Name, Measure.center(pin))
				end,
				Props = {
					Visible = State.computed(scope, { Shortcuts.Pins }, function()
						return (Shortcuts.FindPin(command.Name) ~= nil) == pinned
					end),
				},
			}) :: TextButton
			table.insert(tools, 1, pin)
		end
	end
	Header(scope, context, {
		Title = command.Name,
		Font = "Mono",
		Subtitle = command.Category,
		Tools = tools,
		OnBack = function()
			Panel.Command:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	local main = Parts.Section(scope, column, 1)
	Label(scope, {
		Text = command.Description,
		Wrapped = true,
		Props = { LayoutOrder = 1, Parent = main },
	})
	if command.Dangerous then
		Parts.Note(scope, main, 2, "Warning", "This is hard to undo, so you are asked before it runs.")
	elseif command.AsksForGroups then
		Parts.Note(scope, main, 2, "Warning", "You are asked before it runs for a group, such as all.")
	end

	local usage = Parts.Section(scope, column, 2, "How to write it")
	Parts.CopyBox(
		scope,
		usage,
		1,
		catalog.Interface.Prefix .. Parser.Usage(command.Name, command.Args),
		"Mono"
	)
	if #command.Aliases > 0 then
		Parts.Fact(scope, usage, 2, "Other names", table.concat(command.Aliases, ", "))
	end
	if #command.Args > 0 then
		local arguments = Parts.Section(scope, column, 3, "What to fill in")
		for index, arg in command.Args do
			local values: { string }? = catalog.Lists[arg.Type]
			if values and (#values == 0 or #values > MAX_VALUES) then
				values = nil
			end
			Parts.Fact(scope, arguments, index, arg.Name, Describe.Argument(arg, values))
		end
	end
end

--- Contents for a heading and for a command. Only one of them shows at a time.
local function fill(scope: Scope.Scope, row: VirtualList.Row<Row>)
	local item = row.Item
	local isHeading = State.computed(scope, { item }, function(current: Row)
		return current.Command == nil
	end)
	New(scope, "Frame", {
		Name = "Heading",
		Size = UDim2.fromScale(1, 1),
		Visible = isHeading,
		Parent = row.Button,
	}, {
		Shape.row(scope, 2),
		Shape.padding(scope, 1, 2.5, 0, 2.5),
		Icon(scope, {
			Name = "ChevronRight",
			Size = 12,
			Props = {
				LayoutOrder = 1,
				Rotation = Motion.follow(
					scope,
					State.computed(scope, { item }, function(current: Row)
						return if current.Closed then 0 else 90
					end),
					Motion.Glide
				),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { item }, function(current: Row)
				return current.Category
			end),
			Font = "SemiBold",
			Size = "Small",
			Color = "Secondary",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { item }, function(current: Row)
				return tostring(current.Count)
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})
	local content: Frame = New(scope, "Frame", {
		Name = "Command",
		Size = UDim2.fromScale(1, 1),
		Visible = State.computed(scope, { isHeading }, function(is)
			return not is
		end),
		Parent = row.Button,
	})
	Parts.Lines(scope, {
		Title = State.computed(scope, { item }, function(current: Row)
			return if current.Command then current.Command.Name else ""
		end),
		TitleFont = "MonoMedium",
		Detail = State.computed(scope, { item }, function(current: Row)
			return if current.Command then current.Command.Description else ""
		end),
		Parent = content,
	})
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local text = Panel.Search.commands
	local rows = State.computed(
		scope,
		{ Session.Catalog, text, Panel.ClosedCategories, Runner.Usage },
		function(catalog, typed, closed, usage)
			local words = string.match(typed, "^%s*(.-)%s*$") :: string
			return if words == "" then byCategory(catalog.Commands, closed) else search(catalog, words, usage)
		end
	)
	local selected = State.computed(scope, { Panel.Command, Session.Catalog }, function(name)
		return if name and Session.CanUse(name) then name else nil
	end)

	local list = Split(scope, context, {
		Key = selected,
		Build = function(own, name, content)
			details(own, context, name, content)
		end,
		Placeholder = {
			Icon = "Prompt",
			Title = "Select a command",
			Text = "See what it does and how to write it.",
		},
		Direction = function(from, to)
			local items = rows:get()
			local before = ListPage.IndexOf(items, from, keyOf) or 0
			local after = ListPage.IndexOf(items, to, keyOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			Panel.Command:set(nil)
		end,
		Parent = parent,
	})
	Header(scope, context, {
		Title = "Commands",
		Count = State.computed(scope, { Session.Catalog }, function(catalog)
			return tostring(#catalog.Commands)
		end),
		UnderClose = context.Narrow,
		Props = { Parent = list },
	})

	--- The command some steps away, over headings in between.
	local function move(step: number)
		if context.Narrow:get() then
			return
		end
		local commands = {}
		for _, row in rows:get() do
			if row.Command then
				table.insert(commands, row)
			end
		end
		local row = ListPage.Neighbour(commands, Panel.Command:get(), keyOf, step)
		if row then
			Panel.Command:set(row.Key)
		end
	end
	ListSearch(scope, context, {
		Text = text,
		Placeholder = "Search commands",
		OnMove = move,
		OnSubmit = function()
			for _, row in rows:get() do
				if row.Command then
					Panel.Command:set(row.Key)
					return
				end
			end
		end,
		Props = ListPage.Field(scope, context, list),
	})
	local area = ListPage.Area(scope, context, list)
	local view = VirtualList(scope, {
		Items = rows,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = keyOf,
		Selected = State.computed(scope, { rows, selected }, function(items, name)
			return ListPage.IndexOf(items, name, keyOf)
		end),
		CreateRow = fill,
		OnActivated = function(row: Row)
			if row.Command then
				Panel.Command:set(row.Key)
			else
				Panel.Toggle(Panel.ClosedCategories, row.Category)
			end
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	scope:Add(text:onChange(function()
		view.ScrollToTop()
	end))

	Status.Create(scope, {
		Info = State.computed(scope, { rows, text }, function(items, typed): Status.Info?
			if #items > 0 then
				return nil
			elseif typed == "" then
				return {
					Icon = "Prompt",
					Title = "No commands",
					Text = "Your role can't use any commands here.",
				}
			end
			return {
				Icon = "Search",
				Title = `No command matches "{typed}"`,
				Text = "Search by name or by what it does, such as invisible or teleport.",
			}
		end),
		Parent = area,
	})
end
