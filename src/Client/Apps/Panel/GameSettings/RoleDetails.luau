--!strict
--- One role: what it is called, what it can use, and who has it.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Button = require(Client.Components.Button)
local CanUse = require(script.Parent.CanUse)
local Context = require(script.Parent.Parent.Context)
local EmptyState = require(Client.Components.EmptyState)
local GameSettings = require(Client.Stores.GameSettings)
local Group = require(script.Parent.Group)
local Panel = require(Client.Stores.Panel)
local Row = require(script.Parent.Row)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Values = require(Client.Stores.GameSettings.Values)

type Scope = Scope.Scope

local KEEPS = "The highest role always keeps everything, so that nobody can lock themselves out."

local function find(view: Values.View, id: string): Values.Role?
	for _, role in Values.GetRoles(view) do
		if role.Id == id then
			return role
		end
	end
	return nil
end

--- The roles right below and above, which decide what level it can have.
local function describeLevel(view: Values.View, id: string): string
	local roles = Values.GetPresentRoles(view)
	for index, role in roles do
		if role.Id == id then
			local above, below = roles[index - 1], roles[index + 1]
			local function name(other: Values.Role): string
				return `{other.Name} ({string.format("%.10g", other.Level)})`
			end
			local place = if above and below
				then `Above {name(below)}, below {name(above)}.`
				elseif below then `Above {name(below)}.`
				elseif above then `Below {name(above)}.`
				else ""
			return `{place} Commands only affect people with a lower level.`
		end
	end
	return "Commands only affect people with a lower level."
end

return function(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	id: string,
	back: () -> ()
)
	local role = State.computed(scope, { view }, function(current: Values.View)
		return find(current, id)
	end)
	local column = Blocks.Page(
		scope,
		context,
		parent,
		State.computed(scope, { role }, function(current: Values.Role?)
			return if current then current.Name else id
		end),
		{ Back = back, IsSub = true }
	)
	local contents = scope:Child()
	--- What the page is made of only depends on these.
	local shape = State.computed(scope, { role }, function(current: Values.Role?)
		if not current then
			return "missing"
		elseif current.Gone then
			return `gone {current.Gone}`
		end
		return `{current.IsDefault} {current.IsHighest} {current.IsNew}`
	end)
	scope:Add(shape:observe(function()
		contents:Clear()
		local current = role:get()
		if not current then
			EmptyState(contents, {
				Icon = "Key",
				Title = "This role isn't there any more",
				Action = { Label = "All roles", OnActivated = back },
				Props = { Size = UDim2.new(1, 0, 0, 240), Parent = column },
			})
			return
		elseif current.Gone then
			EmptyState(contents, {
				Icon = "Key",
				Title = if current.Gone == "draft"
					then "This role goes away once you save"
					else "This role is deleted",
				Text = "Its people have the role below it then, if they have another one.",
				Action = {
					Label = "Put it back",
					OnActivated = function()
						GameSettings.RestoreRole(id)
					end,
				},
				Props = { Size = UDim2.new(1, 0, 0, 240), Parent = column },
			})
			return
		end

		Blocks.Notes(contents, column, 1)
		local main = Blocks.Section(contents, column, 2)
		main.Name = "Main"
		local width = Group.Width(contents, main)
		local order = 0
		local function add(
			field: string,
			extra: { Explain: State.Can<string>?, Lock: State.State<string?>? }?
		)
			if order > 0 then
				order += 1
				Blocks.Divider(contents, main, order)
			end
			order += 1
			Row(contents, {
				View = view,
				Path = `Roles.{id}.{field}`,
				Width = width,
				Explain = if extra then extra.Explain else nil,
				Lock = if extra then extra.Lock else nil,
				Order = order,
				Parent = main,
			})
		end
		add("Name", { Explain = `What others see. Commands call it {id}, which stays.` })
		if not current.IsDefault then
			add("Level", {
				Explain = State.computed(contents, { view }, function(now: Values.View)
					return describeLevel(now, id)
				end),
			})
		end
		add("Color")
		if not current.IsDefault then
			add("Inherits")
		end

		local uses = Blocks.Section(contents, column, 3, "Can use")
		Blocks.Prose(
			contents,
			uses,
			0,
			if current.IsHighest then KEEPS else "Tick what people with this role can use.",
			{ Size = "Small" }
		)
		local ticks = Blocks.Section(contents, column, 4)
		ticks.Name = "Ticks"
		CanUse(contents, view, id, current.IsHighest, ticks)
		if not current.IsHighest then
			-- Says where the list comes from and takes it back, like the row of any other setting.
			local source = Blocks.Section(contents, column, 5)
			source.Name = "Source"
			Row(contents, {
				View = view,
				Path = `Roles.{id}.Permissions`,
				Width = width,
				Label = "What is ticked",
				Explain = "Saved as a short list of rules, so that new commands of a whole category are included.",
				IsSummary = true,
				Parent = source,
			})
		end

		local who = Blocks.Section(contents, column, 6, "Who has it")
		if current.IsDefault then
			Blocks.Prose(contents, who, 1, "Everyone who has no other role.")
		else
			for index, field in { "Members.Users", "Members.Groups", "Members.GamePasses" } do
				if index > 1 then
					Blocks.Divider(contents, who, index * 2 - 1)
				end
				Row(contents, {
					View = view,
					Path = `Roles.{id}.{field}`,
					Width = width,
					Order = index * 2,
					Parent = who,
				})
			end
			if current.IsHighest and Values.Get(view:get(), "CreatorIsOwner") == true then
				Blocks.Note(contents, who, 7, "Info", "The creator of the experience always has it.")
			end
			if current.Given > 0 then
				local people = if current.Given == 1 then "1 person has" else `{current.Given} people have`
				Blocks.Note(
					contents,
					who,
					8,
					"Person",
					`{people} it through the setrole command. The Roles page shows who.`
				)
				Button(contents, {
					Label = "Open the Roles page",
					OnActivated = function()
						Panel.Role:set(id)
						Panel.Go("roles")
					end,
					Props = { LayoutOrder = 9, Parent = who },
				})
			end
		end

		if not current.IsDefault and not current.IsHighest then
			local delete = Blocks.Section(contents, column, 7, "Delete")
			Blocks.Prose(
				contents,
				delete,
				1,
				"The people who have it lose it. You can still undo this until you save.",
				{
					Size = "Small",
				}
			)
			Button(contents, {
				Label = if current.IsNew then "Don't add this role" else "Delete role",
				Disabled = State.computed(
					contents,
					{ view, GameSettings.Progress },
					function(now: Values.View)
						return not GameSettings.CanChange(now)
					end
				),
				OnActivated = function()
					GameSettings.DeleteRole(id)
					back()
				end,
				Props = { LayoutOrder = 2, Parent = delete },
			})
		end
		Blocks.End(contents, column)
	end))
	Group.FollowShown(scope, column)
end
