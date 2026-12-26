--!strict
--- The roles, who has them, and giving them to someone.

local Actions = require("@Client/Apps/Panel/Actions")
local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local FormPicker = require("@Client/Apps/Panel/FormPicker")
local Header = require("@Client/Apps/Panel/Header")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local New = require("@Client/Core/New")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local People = require("@Client/Stores/People")
local Reveal = require("@Client/Components/Reveal")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Theme = require("@Client/Theme")
local VirtualList = require("@Client/Components/VirtualList")
local Words = require("@Client/Apps/Panel/Words")

type Scope = Scope.Scope

--- As the "roles" query gives them.
type Role = {
	Id: string,
	Name: string,
	Level: number,
	Color: string,
	CanAssign: boolean,
	Here: { { UserId: number, Name: string, DisplayName: string } },
	Assignments: {
		{
			UserId: number,
			Name: string,
			ByName: string,
			At: number,
			Expires: number?,
			CanChange: boolean,
		}
	},
}

--- Someone with the role, in the server or not.
type Holder = { UserId: number, Title: string, Detail: string, CanChange: boolean }

--- Saved assignments shown at first, and added each time more are asked for.
local SHOWN = 40

local function idOf(role: Role): string
	return role.Id
end

local function colorOf(role: Role): Color3
	return Theme.hex(role.Color) or Theme.color("Role"):get()
end

--- Someone who has the role. Pressing them shows what can be done.
local function holder(
	scope: Scope,
	parent: Instance,
	place: string,
	entry: Each.Entry<Holder>,
	reload: () -> ()
)
	local item = entry.Item
	local userId = item:get().UserId
	local key = `{place} {userId}`
	local isOpen = State.computed(scope, { Panel.RoleHolder }, function(open)
		return open == key
	end)
	local root: Frame = New(scope, "Frame", {
		Name = item:get().Title,
		LayoutOrder = entry.Index,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.column(scope, 0) })
	Parts.PersonRow(scope, {
		UserId = userId,
		Title = item:get().Title,
		Detail = State.computed(scope, { item }, function(current: Holder)
			return current.Detail
		end),
		OnActivated = function()
			State.batch(function()
				Panel.Form:set(nil)
				Panel.RoleHolder:set(if isOpen:get() then nil else key)
			end)
		end,
		Props = { LayoutOrder = 1, Parent = root },
	})
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, content)
			Shape.padding(own, 1, 0, 2, 0).Parent = content
			local target = State.value(tostring(userId))
			local function add(items: { Choices.Item }, name: string, label: string)
				if item:get().CanChange and Session.CanUse(name) then
					table.insert(items, { Id = name, Label = label })
				end
			end
			FormPicker(own, {
				Name = key,
				Items = State.computed(own, { item, Session.Catalog }, function(_, catalog): { Choices.Item }
					local items: { Choices.Item } = {}
					add(items, "setrole", "Change role")
					add(items, "temprole", "Change for a while")
					add(items, "removerole", "Take role away")
					if Pages.IsAllowed("players", catalog) then
						table.insert(items, { Id = "", Label = "Show profile" })
					end
					return items
				end),
				Form = function(name)
					local command = Session.FindCommand(name)
					return if command and Actions.AsksForMore(command)
						then { Command = command, Fixed = { [1] = target } }
						else nil
				end,
				OnPressed = function(name, from)
					local command = Session.FindCommand(name)
					if command then
						task.spawn(function()
							if Runner.Run(Actions.Compose(command, { target:get() }), from) then
								reload()
							end
						end)
						return
					end
					State.batch(function()
						Panel.Go("players")
						Panel.ShowPerson(userId)
					end)
				end,
				OnDone = reload,
				Parent = content,
				Order = 1,
			})
		end,
		Props = { LayoutOrder = 2, Parent = root },
	})
end

--- A part with the people who have a role.
local function holders(
	scope: Scope,
	parent: Instance,
	order: number,
	title: string,
	place: string,
	list: State.State<{ Holder }>,
	empty: string,
	reload: () -> ()
)
	local section = Parts.Section(scope, parent, order, title)
	local limit = State.value(SHOWN)
	Label(scope, {
		Text = empty,
		Color = "Secondary",
		Wrapped = true,
		Props = {
			LayoutOrder = 0,
			Visible = State.computed(scope, { list }, function(items)
				return #items == 0
			end),
			Parent = section,
		},
	})
	local rows: Frame = New(scope, "Frame", {
		Name = "Rows",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = section,
	}, { Shape.column(scope, 0) })
	Each(
		scope,
		State.computed(scope, { list, limit }, function(items, most): { Holder }
			return table.move(items, 1, math.min(#items, most), 1, {})
		end),
		function(item)
			return item.UserId
		end,
		function(entry)
			holder(entry.Scope, rows, place, entry, reload)
			return nil
		end
	)
	Button(scope, {
		Label = "Show more",
		Variant = "ghost",
		OnActivated = function()
			limit:set(limit:get() + SHOWN)
		end,
		Props = {
			LayoutOrder = 2,
			Visible = State.computed(scope, { list, limit }, function(items, most)
				return #items > most
			end),
			Parent = section,
		},
	})
end

local function details(
	scope: Scope,
	context: Context.Context,
	role: State.State<Role>,
	parent: Frame,
	reload: () -> ()
)
	local id = role:get().Id
	Header(scope, context, {
		Title = State.computed(scope, { role }, function(current: Role)
			return current.Name
		end),
		Subtitle = State.computed(scope, { role }, function(current: Role)
			return `Level {current.Level}`
		end),
		Lead = New(scope, "Frame", {
			Name = "Dot",
			Size = UDim2.fromOffset(12, 12),
			BackgroundColor3 = State.computed(scope, { role }, colorOf),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }) :: GuiObject,
		OnBack = function()
			Panel.Role:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	local main = Parts.Section(scope, column, 1)
	if role:get().CanAssign then
		local fixed = { [2] = State.value(id) }
		FormPicker(scope, {
			Name = `role {id}`,
			Items = State.computed(scope, { Session.Catalog }, function(): { Choices.Item }
				local items: { Choices.Item } = {}
				if Session.CanUse("setrole") then
					table.insert(items, { Id = "setrole", Label = "Give to someone" })
				end
				if Session.CanUse("temprole") then
					table.insert(items, { Id = "temprole", Label = "Give for a while" })
				end
				return items
			end),
			Form = function(name)
				local command = Session.FindCommand(name)
				return if command then { Command = command, Fixed = fixed } else nil
			end,
			OnDone = reload,
			Parent = main,
			Order = 1,
		})
	else
		local mine = Session.Catalog:get().Role.Name
		Parts.Note(
			scope,
			main,
			1,
			"Info",
			`You can only give roles below your own, which is {mine}. Nobody can be given the lowest one, because everyone has it.`
		)
	end

	holders(
		scope,
		column,
		2,
		"In this server",
		"here",
		State.computed(
			scope,
			{ role, People.World, Session.Catalog },
			function(current: Role, world, catalog): { Holder }
				local list = {}
				for _, person in current.Here do
					table.insert(list, {
						UserId = person.UserId,
						Title = person.DisplayName,
						Detail = `@{person.Name}`,
						CanChange = person.UserId ~= world.Me.UserId and current.Level < catalog.Role.Level,
					})
				end
				return list
			end
		),
		"Nobody here has this role.",
		reload
	)
	holders(
		scope,
		column,
		3,
		"Given in the game",
		"saved",
		State.computed(
			scope,
			{ role, context.Now, People.World },
			function(current: Role, now, world): { Holder }
				local list = {}
				for _, assignment in current.Assignments do
					local ending = if assignment.Expires
						then `. {Words.ending(assignment.Expires, now)}`
						else ""
					table.insert(list, {
						UserId = assignment.UserId,
						Title = assignment.Name,
						Detail = `By {assignment.ByName}, {string.lower(Words.ago(assignment.At, now))}{ending}`,
						CanChange = assignment.CanChange and assignment.UserId ~= world.Me.UserId,
					})
				end
				return list
			end
		),
		"Nobody was given this role with a command. People set in the configuration aren't listed.",
		reload
	)
end

return function(scope: Scope, context: Context.Context, parent: Frame)
	local query = Panel.Roles
	local roles = State.computed(scope, { query.Data }, function(data): { Role }
		return if data then data.Roles else {}
	end)
	local function reload()
		query.Load()
	end
	scope:Add(context.Open:observe(function(isOpen)
		if isOpen then
			reload()
		end
	end))
	-- Someone came, left or got another role.
	scope:Add(People.World:onChange(function()
		if context.Open:get() then
			query.LoadSoon({})
		end
	end))

	local list = Split(scope, context, {
		Key = State.computed(scope, { Panel.Role, roles }, function(id, items)
			return if ListPage.IndexOf(items, id, idOf) then id else nil
		end),
		Build = function(own, id, content)
			local last: Role
			local role = State.computed(own, { roles }, function(items: { Role }): Role
				local index = ListPage.IndexOf(items, id, idOf)
				last = if index then items[index] else last
				return last
			end)
			details(own, context, role, content, reload)
		end,
		Placeholder = {
			Icon = "Key",
			Title = "Select a role",
			Text = "See who has it and give it to someone.",
		},
		Direction = function(from, to)
			local before = ListPage.IndexOf(roles:get(), from, idOf) or 0
			local after = ListPage.IndexOf(roles:get(), to, idOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			Panel.Role:set(nil)
		end,
		Parent = parent,
	})
	Header(scope, context, {
		Title = "Roles",
		Count = State.computed(scope, { roles }, function(items)
			return if #items > 0 then tostring(#items) else ""
		end),
		UnderClose = context.Narrow,
		Props = { Parent = list },
	})
	local area = ListPage.Area(scope, context, list, { Fields = 0 })
	local view = VirtualList(scope, {
		Items = roles,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = idOf,
		Selected = State.computed(scope, { roles, Panel.Role }, function(items, id)
			return ListPage.IndexOf(items, id, idOf)
		end),
		CreateRow = function(own, row)
			New(own, "Frame", {
				Name = "Dot",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, 18, 0.5, 0),
				Size = UDim2.fromOffset(10, 10),
				BackgroundColor3 = State.computed(own, { row.Item }, colorOf),
				BackgroundTransparency = 0,
				Parent = row.Button,
			}, { Shape.corner(own, "Round") })
			Parts.Lines(own, {
				Title = State.computed(own, { row.Item }, function(role: Role)
					return role.Name
				end),
				Detail = State.computed(own, { row.Item }, function(role: Role)
					return `Level {role.Level}`
				end),
				Aside = State.computed(own, { row.Item }, function(role: Role)
					return if #role.Here > 0 then `{#role.Here} here` else ""
				end),
				Left = 36,
				Parent = row.Button,
			})
		end,
		OnActivated = function(role: Role)
			State.batch(function()
				Panel.Form:set(nil)
				Panel.Role:set(role.Id)
			end)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading },
			function(data, problem, loading)
				return Status.ofQuery(query, "the roles", data, problem, loading)
			end
		),
		Parent = area,
	})
end
