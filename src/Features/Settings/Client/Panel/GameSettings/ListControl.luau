--!strict
--[[
	A list of people, groups, game passes, roles or texts, which can be removed and added to.

		ListControl(scope, { View = view, Rule = rule, Value = value, Disabled = isOff, OnChanged = set })

	Rule is that of the list. What is added is found by the server first, so that nobody saves an ID that means
	nothing. Roles are chosen from those there are.
]]

local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Each = require("@Client/Core/Each")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local New = require("@Client/Core/New")
local OptionRules = require("@Shared/OptionRules")
local Reveal = require("@Client/Components/Reveal")
local Say = require("./Say")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Tabs = require("@Client/Components/Tabs")
local TextField = require("@Client/Components/TextField")
local Theme = require("@Client/Theme")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")

type Scope = Scope.Scope

export type Options = {
	View: State.State<Values.View>,
	Rule: OptionRules.Rule,
	Value: State.State<any>,
	Disabled: State.State<boolean>,
	OnChanged: (list: { any }) -> (),
}

--- What is said about each kind of entry.
type Words = { Placeholder: string, Empty: string, Icon: Icon.Name? }

local WORDS: { [string]: Words } = {
	user = { Placeholder = "Username or ID", Empty = "Nobody yet" },
	group = { Placeholder = "ID of a group, or a link to it", Empty = "No groups yet", Icon = "People" },
	pass = { Placeholder = "ID of a game pass, or a link to it", Empty = "No game passes yet", Icon = "Key" },
	text = { Placeholder = "Add another", Empty = "Nothing yet" },
}

local ADD_WIDTH = 76
local AVATAR = 24

--- Something that tells entries apart.
local function keyOf(entry: any): string
	return if type(entry) == "table"
		then `{entry.Id} {entry.Rank or ""} {entry.MinRank or ""}`
		else tostring(entry)
end

local function without(list: { any }, index: number): { any }
	local copy = table.clone(list)
	table.remove(copy, index)
	return copy
end

local function with(list: { any }, entry: any): { any }
	local copy = table.clone(list)
	table.insert(copy, entry)
	return copy
end

--- A person, group or pass, with a button that takes it off the list.
local function namedRow(
	scope: Scope,
	entry: Each.Entry<any>,
	options: Options,
	kind: string,
	parent: Instance
)
	local item = entry.Item:get()
	local title, detail
	if kind == "user" then
		GameSettings.Want("Users", { item })
		title = State.computed(scope, { GameSettings.Names }, function()
			return GameSettings.NameOf("Users", item) or `User {item}`
		end)
		detail = tostring(item)
	elseif kind == "group" then
		GameSettings.Want("Groups", { item.Id })
		title = State.computed(scope, { GameSettings.Names }, function()
			return GameSettings.NameOf("Groups", item.Id) or `Group {item.Id}`
		end)
		detail = State.computed(scope, { GameSettings.Names }, function()
			local text = Say.Rank(item)
			return `{string.upper(string.sub(text, 1, 1))}{string.sub(text, 2)}`
		end)
	else
		GameSettings.Want("Passes", { item })
		title = State.computed(scope, { GameSettings.Names }, function()
			return GameSettings.NameOf("Passes", item) or `Game pass {item}`
		end)
		detail = tostring(item)
	end
	local icon = WORDS[kind].Icon
	local titleLabel = Label(scope, {
		Text = title :: any,
		Font = "Medium",
		Props = { Name = "Title", LayoutOrder = 2 },
	})
	New(scope, "UIFlexItem", { FlexMode = Enum.UIFlexMode.Shrink, Parent = titleLabel })
	New(scope, "Frame", {
		Name = keyOf(item),
		LayoutOrder = entry.Index,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height + 2)
		end),
		Parent = parent,
	}, {
		New(scope, "Frame", {
			Name = "Row",
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.new(1, -height, 1, 0)
			end),
		}, {
			Shape.padding(scope, 0, 2, 0, 3),
			Shape.row(scope, 2.5),
			if icon
				then Icon(scope, { Name = icon, Props = { LayoutOrder = 1 } }) :: Instance
				else Avatar(scope, {
					UserId = item,
					Name = title :: any,
					Side = AVATAR,
					Props = { LayoutOrder = 1 },
				}) :: Instance,
			titleLabel :: Instance,
			Label(scope, {
				Text = detail :: any,
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "Detail", LayoutOrder = 3 },
			}) :: Instance,
		}),
		IconButton(scope, {
			Icon = "Close",
			IconSize = 12,
			Label = "Remove",
			OnActivated = function()
				options.OnChanged(without(options.Value:get(), entry.Index:get()))
			end,
			Props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				Visible = State.computed(scope, { options.Disabled }, function(off)
					return not off
				end),
			},
		}) :: Instance,
	})
end

--- A text that is changed in place.
local function textRow(scope: Scope, index: number, options: Options, parent: Instance)
	local current = options.Value:get()[index]
	local text = State.value(tostring(current))
	scope:Add(options.Value:onChange(function(list)
		if type(list) == "table" and list[index] ~= nil then
			text:set(tostring(list[index]))
		end
	end))
	scope:Add(text:onChange(function(typed)
		local list = options.Value:get()
		if list[index] ~= nil and list[index] ~= typed then
			local copy = table.clone(list)
			copy[index] = typed
			options.OnChanged(copy)
		end
	end))
	local of = options.Rule.Of :: OptionRules.Rule
	TextField(scope, {
		Text = text,
		Placeholder = "Empty",
		MaxLength = (of.Max or 200) * 4,
		Invalid = State.computed(scope, { text }, function(typed)
			local _, problems = OptionRules.Read(of, typed)
			return #problems > 0
		end),
		End = IconButton(scope, {
			Icon = "Close",
			IconSize = 12,
			Label = "Remove",
			Radius = "Chip",
			OnActivated = function()
				options.OnChanged(without(options.Value:get(), index))
			end,
		}),
		Props = { Name = `Text {index}`, LayoutOrder = index, Parent = parent },
	})
end

--- The rank of a group that was found, and which people of it are meant.
local function rankPicker(
	scope: Scope,
	options: Options,
	group: GameSettings.Found,
	done: () -> (),
	parent: Frame
)
	local ranks = group.Ranks or {}
	local items: { Choices.Item } = {}
	for _, rank in ranks do
		-- Everybody outside of the group has rank 0.
		if rank.Rank > 0 then
			table.insert(items, { Id = tostring(rank.Rank), Label = `{rank.Name} ({rank.Rank})` })
		end
	end
	local chosen = State.value(if #items > 0 then items[#items].Id else "")
	local mode = State.value("above")
	New(scope, "Frame", {
		Name = "Group",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.padding(scope, 2, 0, 1, 0),
		Shape.column(scope, 2),
		Label(scope, {
			Text = group.Name or "",
			Font = "Medium",
			Props = { Name = "Found", LayoutOrder = 1 },
		}) :: Instance,
		Choices(scope, {
			Items = items,
			Selected = chosen,
			OnSelected = function(id)
				chosen:set(id)
			end,
			Props = { LayoutOrder = 2 },
		}) :: Instance,
		Tabs(scope, {
			Items = {
				{ Id = "above", Label = "This rank and above" },
				{ Id = "only", Label = "Only this rank" },
			},
			Selected = mode,
			OnSelected = function(id)
				mode:set(id)
			end,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
		Button(scope, {
			Label = "Add this group",
			Icon = "Plus",
			OnActivated = function()
				local rank = tonumber(chosen:get())
				if not rank or not group.Id then
					return
				end
				local entry = { Id = group.Id :: number } :: { [string]: number }
				entry[if mode:get() == "above" then "MinRank" else "Rank"] = rank
				options.OnChanged(with(options.Value:get(), entry))
				done()
			end,
			Props = { LayoutOrder = 4 },
		}) :: Instance,
	})
end

--- The field at the end that adds something.
local function adder(scope: Scope, options: Options, kind: string, parent: Instance)
	local of = options.Rule.Of :: OptionRules.Rule
	local text = State.value("")
	local problem = State.value("")
	local isBusy = State.value(false)
	local group = State.value(nil :: GameSettings.Found?)
	scope:Add(text:onChange(function()
		State.batch(function()
			problem:set("")
			group:set(nil)
		end)
	end))

	--- Adds something unless it is there already.
	local function add(entry: any)
		local list = options.Value:get()
		for _, other in list do
			if OptionRules.Same(other, entry) then
				problem:set("That is on the list already.")
				return
			end
		end
		text:set("")
		options.OnChanged(with(list, entry))
	end
	local function submit()
		local typed = text:get()
		if isBusy:get() or options.Disabled:get() or not string.find(typed, "%S") then
			return
		elseif kind == "text" then
			local _, wrong = OptionRules.Read(of, typed)
			if #wrong > 0 then
				problem:set(OptionRules.Sentence(wrong[1]))
			else
				add(typed)
			end
			return
		end
		isBusy:set(true)
		task.spawn(function()
			local found = GameSettings.Find(kind, typed)
			if scope:IsDestroyed() then
				return
			end
			isBusy:set(false)
			if text:get() ~= typed then
				return
			elseif not found.Id then
				problem:set(found.Problem or "Nothing was found.")
			elseif kind == "group" then
				group:set(found)
			else
				add(found.Id)
			end
		end)
	end

	New(scope, "Frame", {
		Name = "Add",
		LayoutOrder = 3,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = State.computed(scope, { options.Disabled }, function(off)
			return not off
		end),
		Parent = parent,
	}, {
		TextField(scope, {
			Text = text,
			Placeholder = WORDS[kind].Placeholder,
			MaxLength = if kind == "text" then (of.Max or 200) * 4 else 200,
			Invalid = State.computed(scope, { problem }, function(said)
				return said ~= ""
			end),
			OnSubmit = submit,
			Props = { Size = UDim2.new(1, -ADD_WIDTH - 8, 1, 0) },
		}).Root,
		Button(scope, {
			Label = State.computed(scope, { isBusy }, function(busy): string
				return if busy then "Looking" elseif kind == "group" then "Find" else "Add"
			end),
			Disabled = State.computed(scope, { isBusy, text }, function(busy, typed)
				return busy or not string.find(typed, "%S")
			end),
			OnActivated = submit,
			Props = {
				Name = "AddButton",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0, ADD_WIDTH, 1, 0),
			},
		}) :: Instance,
	})
	Label(scope, {
		Text = problem,
		Size = "Small",
		Color = "Danger",
		Wrapped = true,
		Props = {
			Name = "Problem",
			LayoutOrder = 4,
			Visible = State.computed(scope, { problem }, function(said)
				return said ~= ""
			end),
			Parent = parent,
		},
	})
	if kind == "group" then
		Reveal(scope, {
			Open = State.computed(scope, { group }, function(found)
				return found ~= nil
			end),
			Build = function(own, frame)
				rankPicker(own, options, group:get() :: GameSettings.Found, function()
					text:set("")
				end, frame)
			end,
			Props = { LayoutOrder = 5, Parent = parent },
		})
	end
end

--- Pills for the roles there are, of which any number can be on.
local function roles(scope: Scope, options: Options, parent: Instance)
	local value = State.computed(scope, { options.Value }, function(list): { string }
		return if type(list) == "table" then list else {}
	end)
	Choices(scope, {
		Items = State.computed(scope, { options.View }, function(view: Values.View): { Choices.Item }
			local items: { Choices.Item } = {}
			for _, role in Values.GetPresentRoles(view) do
				table.insert(items, { Id = role.Id, Label = role.Name, Dot = Theme.hex(role.Color) })
			end
			return items
		end),
		Several = value,
		OnSelected = function(id)
			local list = value:get()
			local index = table.find(list, id)
			options.OnChanged(if index then without(list, index) else with(list, id))
		end,
		Props = { Parent = parent },
	})
end

--- As high as it needs to be, and as wide as its parent.
return function(scope: Scope, options: Options): Frame
	local kind = (options.Rule.Of :: OptionRules.Rule).Kind
	local root: Frame = New(scope, "Frame", {
		Name = "ListControl",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.column(scope, 1.5) })
	if kind == "role" then
		roles(scope, options, root)
		return root
	end

	local list = State.computed(scope, { options.Value }, function(value): { any }
		return if type(value) == "table" then value else {}
	end)
	local entries: Frame = New(scope, "Frame", {
		Name = "Entries",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = State.computed(scope, { list }, function(all)
			return #all > 0
		end),
		Parent = root,
	}, { Shape.column(scope, if kind == "text" then 1.5 else 0) })
	if kind == "text" then
		-- By position, so that a text keeps its field while it is typed.
		local count = State.computed(scope, { list }, function(all): { number }
			local positions: { number } = {}
			for index in all do
				positions[index] = index
			end
			return positions
		end)
		Each(scope, count, function(index)
			return index
		end, function(entry)
			textRow(entry.Scope, entry.Item:get(), options, entries)
			return nil
		end)
	else
		local box: Frame = New(scope, "Frame", {
			Name = "Box",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			BackgroundColor3 = Theme.color("Raised"),
			BackgroundTransparency = 0,
			Parent = entries,
		}, { Shape.corner(scope, "Control"), Shape.padding(scope, 0.5, 0.5), Shape.column(scope, 0) })
		Each(scope, list, keyOf, function(entry)
			namedRow(entry.Scope, entry, options, kind, box)
			return nil
		end)
	end
	Label(scope, {
		Text = WORDS[kind].Empty,
		Size = "Small",
		Color = "Secondary",
		Props = {
			Name = "Empty",
			LayoutOrder = 2,
			Visible = State.computed(scope, { list }, function(all)
				return #all == 0
			end),
			Parent = root,
		},
	})
	adder(scope, options, kind, root)
	return root
end
