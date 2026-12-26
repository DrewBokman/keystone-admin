--!strict
--- The list of what there is to set: the player's own choices, the groups of the experience, and what is saved. A
--- search looks through every setting, role and command instead.

local Context = require("@Client/Apps/Panel/Context")
local EmptyState = require("@Client/Components/EmptyState")
local Fade = require("@Client/Components/Fade")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Scroller = require("@Client/Components/Scroller")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Theme = require("@Client/Theme")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")
local VirtualList = require("@Client/Components/VirtualList")

type Scope = Scope.Scope

--- Something that a search found.
type Result = { Page: string, Path: string?, Title: string, Detail: string }

type Entry = { Id: string, Label: string, Icon: Icon.Name, Heading: string? }

local List = {}

local MAX_RESULTS = 40
--- Pages without settings of the experience, which a search finds as well.
local PAGES = {
	{
		Id = "own",
		Title = "Just for you",
		Detail = "Your own choices, on this device",
		Keywords = "theme dark light mode text size font motion animations personal my own",
	},
	{
		Id = "history",
		Title = "History",
		Detail = "What was changed, by whom, and taking it back",
		Keywords = "undo revert log changes who",
	},
	{
		Id = "export",
		Title = "Export",
		Detail = "Everything as text for Config.luau",
		Keywords = "backup copy download save file transfer",
	},
}
local BADGE = 20

--- The entries of the list, in order. The first is always there.
function List.GetEntries(view: Values.View?): { Entry }
	local entries: { Entry } = { { Id = "own", Label = "Just for you", Icon = "Person" } }
	if not view then
		return entries
	end
	local function add(id: string, label: string, icon: Icon.Name, heading: string?)
		table.insert(entries, { Id = id, Label = label, Icon = icon, Heading = heading })
	end
	for index, group in view.Outline.Groups do
		add(group.Id, group.Label, group.Icon :: any, if index == 1 then "This experience" else nil)
	end
	add("history", "History", "Clock", "Saved")
	add("export", "Export", "List")
	return entries
end

--- How well something fits what was searched for, or nil when it doesn't have every word: 1 for a name that is just
--- that, 2 for words of the name, 3 for parts of it, 4 for words of the rest and 5 for parts of that.
local function rank(name: string, more: string, search: string): number?
	local title, all = string.lower(name), string.lower(`{name} {more}`)
	if title == string.match(search, "^%s*(.-)%s*$") then
		return 1
	end
	local best = 2
	for word in string.gmatch(search, "%S+") do
		-- Beginnings of words count like words, as somebody may still be typing.
		local start = "%f[%w]" .. string.gsub(word, "%p", "%%%0")
		local found = if string.find(title, start)
			then 2
			elseif string.find(title, word, 1, true) then 3
			elseif string.find(all, start) then 4
			elseif string.find(all, word, 1, true) then 5
			else nil
		if not found then
			return nil
		end
		best = math.max(best, found)
	end
	return best
end

--- Everything that has all words of a text in it, the best first. Settings come before commands that fit as well.
function List.Find(view: Values.View, text: string): { Result }
	local search = string.lower(text)
	type Found = { Result: Result, Rank: number, IsCommand: boolean, Order: number }
	local found: { Found } = {}
	local function add(result: Result, more: string)
		local fits = rank(result.Title, `{result.Detail} {more}`, search)
		if fits then
			table.insert(found, {
				Result = result,
				Rank = fits,
				IsCommand = string.sub(result.Page, 1, 9) == "commands/",
				Order = #found,
			})
		end
	end
	local groups: { [string]: string } = {}
	for _, group in view.Outline.Groups do
		groups[group.Id] = group.Label
		add({ Page = group.Id, Title = group.Label, Detail = group.Explain }, "")
	end
	for _, option in view.Outline.Options do
		local where = groups[option.Group] or ""
		add({
			Page = option.Group,
			Path = option.Path,
			Title = option.Label,
			Detail = if option.Section then `{where}, {string.lower(option.Section)}` else where,
		}, `{option.Path} {option.Explain} {option.Keywords or ""}`)
	end
	-- What every role and command has leads to the list of them.
	for page, fields in
		{ roles = view.Outline.RoleFields, commands = view.Outline.CommandFields } :: { [string]: any }
	do
		for _, option in fields do
			add(
				{ Page = page, Title = option.Label, Detail = `{groups[page] or ""}, for each of them` },
				`{option.Explain} {option.Keywords or ""}`
			)
		end
	end
	for _, page in PAGES do
		add({ Page = page.Id, Title = page.Title, Detail = page.Detail }, page.Keywords)
	end
	for _, role in Values.GetRoles(view) do
		add({ Page = `roles/{role.Id}`, Title = role.Name, Detail = "Role" }, `{role.Id} role rank staff`)
	end
	for _, command in view.Outline.Commands do
		add({
			Page = `commands/{command.Name}`,
			Title = command.Name,
			Detail = `Command, {string.lower(command.Category)}`,
		}, `{table.concat(command.Aliases, " ")} {command.Description}`)
	end
	table.sort(found, function(a: Found, b: Found)
		if a.Rank == 1 or b.Rank == 1 or a.IsCommand == b.IsCommand then
			if a.Rank ~= b.Rank then
				return a.Rank < b.Rank
			end
		end
		if a.IsCommand ~= b.IsCommand then
			return b.IsCommand
		end
		return a.Order < b.Order
	end)
	local results: { Result } = {}
	for index = 1, math.min(#found, MAX_RESULTS) do
		results[index] = found[index].Result
	end
	return results
end

local function item(
	scope: Scope,
	entry: Entry,
	order: number,
	selected: State.State<string?>,
	counts: State.State<{ [string]: number }>,
	parent: Instance
)
	local isSelected = State.computed(scope, { selected }, function(page: string?)
		-- Sub pages belong to their group.
		return page ~= nil and string.match(page, "^[^/]+") == entry.Id
	end)
	local root: TextButton = New(scope, "TextButton", {
		Name = entry.Id,
		LayoutOrder = order,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		BackgroundColor3 = Theme.color("Selected"),
		BackgroundTransparency = Motion.follow(
			scope,
			State.computed(scope, { isSelected }, function(is)
				return if is then 0 else 1
			end),
			Motion.Hover
		),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				GameSettings.Page:set(entry.Id)
			end,
		},
		Parent = parent,
	}, { Shape.corner(scope, "Control") })
	local interaction = Interaction.wash(scope, root)
	local color = Motion.follow(
		scope,
		State.computed(
			scope,
			{ isSelected, interaction.State, Theme.color("Text"), Theme.color("Secondary") },
			function(is, state, lit, rest): Color3
				return if is or state ~= "rest" then lit else rest
			end
		),
		Motion.Hover
	)
	local count = State.computed(scope, { counts }, function(all): number
		return all[entry.Id] or 0
	end)
	local badge: Frame = New(scope, "Frame", {
		Name = "Badge",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(BADGE, BADGE),
		BackgroundColor3 = Theme.color("Primary"),
		BackgroundTransparency = 0,
		Visible = State.computed(scope, { count }, function(amount)
			return amount > 0
		end),
		Parent = root,
	}, {
		Shape.corner(scope, "Round"),
		Label(scope, {
			Text = State.computed(scope, { count }, function(amount)
				return tostring(amount)
			end),
			Size = "Tiny",
			Font = "SemiBold",
			Color = "OnPrimary",
			Props = { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center },
		}) :: Instance,
	})
	badge.AutomaticSize = Enum.AutomaticSize.None
	New(scope, "Frame", { Name = "Row", Size = UDim2.new(1, -34, 1, 0), Parent = root }, {
		Shape.padding(scope, 0, 0, 0, 2.5),
		Shape.row(scope, 2.5),
		Icon(scope, { Name = entry.Icon, Color = color, Props = { LayoutOrder = 1 } }) :: Instance,
		Label(scope, { Text = entry.Label, Font = "Medium", Color = color, Props = { LayoutOrder = 2 } }) :: Instance,
	})
end

--- What is below the player's own choices until the rest arrives, or why it doesn't.
local function missing(scope: Scope, parent: Instance)
	local own = scope:Child()
	scope:Add(GameSettings.Problem:observe(function(problem)
		own:Clear()
		if problem then
			EmptyState(own, {
				Icon = "Warning",
				Title = "Couldn't load the rest",
				Text = problem,
				Action = { Label = "Try again", OnActivated = GameSettings.Load },
				Props = { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 200), Parent = parent },
			})
		else
			EmptyState(own, {
				Loading = true,
				Title = "Loading the rest",
				Props = { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 140), Parent = parent },
			})
		end
	end))
end

--- Fills the list. Selected is the page that is shown next to it.
function List.Build(scope: Scope, context: Context.Context, parent: Frame, selected: State.State<string?>)
	Header(scope, context, {
		Title = "Settings",
		UnderClose = context.Narrow,
		Props = { Parent = parent },
	})
	local results = State.computed(
		scope,
		{ GameSettings.View, GameSettings.Search },
		function(view: Values.View?, text): { Result }
			return if view and string.find(text, "%S") then List.Find(view, text) else {}
		end
	)
	local at = State.value(1)
	scope:Add(GameSettings.Search:onChange(function()
		at:set(1)
	end))
	local function open(result: Result?)
		if result then
			GameSettings.Show(result.Page, result.Path)
		end
	end
	ListSearch(scope, context, {
		Text = GameSettings.Search,
		Placeholder = "Search settings",
		OnMove = function(step)
			at:set(math.clamp(at:get() + step, 1, math.max(1, #results:get())))
		end,
		OnSubmit = function()
			open(results:get()[at:get()])
		end,
		Props = ListPage.Field(scope, context, parent),
	})
	local area = ListPage.Area(scope, context, parent)
	local isSearching = State.computed(scope, { GameSettings.Search, GameSettings.View }, function(text, view)
		return view ~= nil and string.find(text, "%S") ~= nil
	end)

	local nav = Scroller(scope, {
		Gap = 0.5,
		Props = {
			Name = "Groups",
			Visible = State.computed(scope, { isSearching }, function(searching)
				return not searching
			end),
			Parent = area,
		},
	})
	New(scope, "UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 12),
		Parent = nav,
	})
	local counts = State.computed(
		scope,
		{ GameSettings.View },
		function(view: Values.View?): { [string]: number }
			return if view then (select(2, GameSettings.Count(view))) else {}
		end
	)
	local own = scope:Child()
	local known = -1
	scope:Add(GameSettings.View:observe(function(view: Values.View?)
		local entries = List.GetEntries(view)
		if #entries == known then
			return
		end
		local isFirst = known == -1
		known = #entries
		own:Clear()
		local rows: Frame = New(own, "Frame", {
			Name = "Rows",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = nav,
		}, { Shape.column(own, 0.5) })
		if not view then
			missing(own, rows)
		end
		for index, entry in entries do
			if entry.Heading then
				Label(own, {
					Text = entry.Heading,
					Size = "Small",
					Font = "SemiBold",
					Color = "Secondary",
					Props = {
						Name = "Heading",
						LayoutOrder = index * 2 - 1,
						Size = UDim2.new(1, 0, 0, 34),
						TextYAlignment = Enum.TextYAlignment.Bottom,
						Parent = rows,
					},
				})
				local heading = rows:FindFirstChild("Heading") :: TextLabel
				Shape.padding(own, 0, 2.5, 1.5, 2.5).Parent = heading
				heading.Name = entry.Heading
			end
			item(own, entry, index * 2, selected, counts, rows)
		end
		if not isFirst then
			local opacity = Motion.fade(own, 0)
			Fade(own, rows, opacity.Value)
			opacity:To(1)
		end
	end))

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ GameSettings.Search, results, GameSettings.View },
			function(text, found, view): Status.Info?
				if view == nil or #found > 0 or not string.find(text, "%S") then
					return nil
				end
				return {
					Icon = "Search",
					Title = `Nothing matches "{text}"`,
					Text = "Try another word for it.",
				}
			end
		),
		Parent = area,
	})

	VirtualList(scope, {
		Items = results,
		RowHeight = Parts.TwoLines,
		Padding = 8,
		Selected = State.computed(scope, { at, results }, function(index, found): number?
			return if index <= #found then index else nil
		end),
		CreateRow = function(rowScope, row)
			Parts.Lines(rowScope, {
				Title = State.computed(rowScope, { row.Item }, function(result: Result)
					return result.Title
				end),
				Detail = State.computed(rowScope, { row.Item }, function(result: Result)
					return result.Detail
				end),
				Parent = row.Button,
			})
		end,
		OnActivated = function(result: Result, index)
			at:set(index)
			open(result)
		end,
		Props = {
			Name = "Results",
			Visible = isSearching,
			Parent = area,
		},
	})
end

return List
