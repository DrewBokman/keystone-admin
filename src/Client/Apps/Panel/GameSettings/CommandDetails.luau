--!strict
--- One command: whether it can be used, by whom, and how often.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Context = require(script.Parent.Parent.Context)
local Each = require(Client.Core.Each)
local EmptyState = require(Client.Components.EmptyState)
local GameSettings = require(Client.Stores.GameSettings)
local Grants = require(Client.Parent.Shared.Grants)
local Group = require(script.Parent.Group)
local Rights = require(script.Parent.Rights)
local Row = require(script.Parent.Row)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local TickRow = require(script.Parent.TickRow)
local Values = require(Client.Stores.GameSettings.Values)

type Scope = Scope.Scope

return function(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	name: string,
	back: () -> ()
)
	local command = Rights.FindCommand(view:get(), name)
	local column = Blocks.Page(scope, context, parent, name, {
		Subtitle = if command then command.Category else nil,
		Back = back,
		IsSub = true,
	})
	if not command then
		EmptyState(scope, {
			Icon = "Prompt",
			Title = "This command isn't there any more",
			Action = { Label = "All commands", OnActivated = back },
			Props = { Size = UDim2.new(1, 0, 0, 240), Parent = column },
		})
		return
	end
	Blocks.Notes(scope, column, 1)
	local main = Blocks.Section(scope, column, 2)
	main.Name = "Main"
	local width = Group.Width(scope, main)
	Blocks.Prose(scope, main, 1, command.Description)
	Row(scope, {
		View = view,
		Path = `Commands.{name}.Disabled`,
		Width = width,
		Label = "Can be used",
		Explain = "Off, nobody can use it, and nobody is told that it exists.",
		IsOpposite = true,
		Order = 2,
		Parent = main,
	})
	Blocks.Divider(scope, main, 3)
	local cooldown = Say.Value(view:get(), `Commands.{name}.Cooldown`, command.Cooldown)
	Row(scope, {
		View = view,
		Path = `Commands.{name}.Cooldown`,
		Width = width,
		Explain = if command.Cooldown > 0
			then `For each person. Its own is {cooldown}.`
			else "For each person. The command has none of its own.",
		Order = 4,
		Parent = main,
	})

	local who = Blocks.Section(scope, column, 3, "Who can use it")
	local permission = Values.ReadCommand(view:get(), command)
	local shared: { string } = {}
	for _, other in view:get().Outline.Commands do
		if other.Name ~= name and Values.ReadCommand(view:get(), other) == permission then
			table.insert(shared, other.Name)
		end
	end
	Blocks.Prose(
		scope,
		who,
		0,
		if #shared > 0
			then `This changes the roles, and counts for {table.concat(shared, ", ")} as well.`
			else "This changes what the roles can use.",
		{ Size = "Small" }
	)
	if permission ~= command.Permission then
		Blocks.Note(
			scope,
			who,
			1,
			"Info",
			`Needs {permission} instead of its own permission. That is set in Config.luau.`
		)
	end
	local list = Blocks.Section(scope, column, 4)
	list.Name = "Roles"
	local roles = State.computed(scope, { view }, Values.GetPresentRoles)
	local answers = State.computed(scope, { view }, function(current: Values.View)
		return {
			Now = (Grants.Compile(Rights.GetRoles(current))),
			Before = (Grants.Compile(Rights.GetSavedRoles(current))),
		}
	end)
	Each(scope, roles, function(role: Values.Role)
		return `{role.Id} {role.IsHighest}`
	end, function(entry)
		local own, role = entry.Scope, entry.Item:get() :: Values.Role
		local isOn = State.computed(own, { answers }, function(current)
			return Grants.Has(current.Now, role.Id, permission)
		end)
		local isNew = State.computed(own, { answers }, function(current)
			return Grants.Has(current.Now, role.Id, permission)
				~= Grants.Has(current.Before, role.Id, permission)
		end)
		TickRow(own, {
			Name = role.Id,
			Title = State.computed(own, { entry.Item }, function(current: Values.Role)
				return current.Name
			end),
			Dot = State.computed(
				own,
				{ entry.Item, Theme.color("Role") },
				function(current: Values.Role, rest)
					return Theme.hex(current.Color) or rest
				end
			),
			Checked = isOn,
			Disabled = State.computed(own, { view, GameSettings.Progress }, function(current: Values.View)
				return role.IsHighest or not GameSettings.CanChange(current)
			end),
			IsNew = isNew,
			Aside = State.computed(own, { isOn, isNew }, function(on, new): string
				return if role.IsHighest then "Always" elseif new then (if on then "New" else "Taken") else ""
			end),
			OnActivated = function()
				Rights.Set(view:get(), role.Id, { permission }, not isOn:get())
			end,
			Order = entry.Index,
			Parent = list,
		})
		return nil
	end)
	Blocks.End(scope, column)
	Group.FollowShown(scope, column)
end
