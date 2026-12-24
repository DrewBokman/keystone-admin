--!strict
--- What roles can use with the changes that aren't saved yet, for the pages about roles and commands.

local Client = script.Parent.Parent.Parent.Parent
local GameSettings = require(Client.Stores.GameSettings)
local Grants = require(Client.Parent.Shared.Grants)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local Ticks = require(script.Parent.Ticks)
local Values = require(Client.Stores.GameSettings.Values)

--- A permission with what it is for. Commands can share one.
export type Entry = { Permission: string, Name: string, Text: string, Dangerous: boolean }
export type Category = { Name: string, Entries: { Entry }, IsCode: boolean? }

local Rights = {}

local CODE, OTHER = "Running code", "Other"

--- Roles in the way that Shared/Grants takes them.
function Rights.GetRoles(view: Values.View): Ticks.Roles
	local roles: Ticks.Roles = {}
	for _, role in Values.GetPresentRoles(view) do
		table.insert(roles, { Id = role.Id, Inherits = role.Inherits, Permissions = role.Permissions })
	end
	return roles
end

--- The same as it is saved.
function Rights.GetSavedRoles(view: Values.View): Ticks.Roles
	local plain = table.clone(view)
	plain.Drafts = {}
	return Rights.GetRoles(plain)
end

--- Every permission there is, without doubles.
function Rights.GetEverything(view: Values.View): { string }
	local list: { string } = {}
	local known: { [string]: boolean } = {}
	local function add(permission: string)
		if not known[permission] then
			known[permission] = true
			table.insert(list, permission)
		end
	end
	for _, command in view.Outline.Commands do
		add((Values.ReadCommand(view, command)))
	end
	for _, permission in view.Outline.Permissions do
		add(permission.Id)
	end
	table.sort(list)
	return list
end

--- Everything that a role can be given, as it is shown: commands by category, then what isn't a command.
function Rights.GetCategories(view: Values.View): { Category }
	local byName: { [string]: Category } = {}
	local byPermission: { [string]: Entry } = {}
	local list: { Category } = {}
	local function add(category: string, entry: Entry)
		local known = byPermission[entry.Permission]
		if known then
			known.Name ..= `, {entry.Name}`
			return
		end
		byPermission[entry.Permission] = entry
		if not byName[category] then
			byName[category] =
				{ Name = category, Entries = {}, IsCode = if category == CODE then true else nil }
			table.insert(list, byName[category])
		end
		table.insert(byName[category].Entries, entry)
	end
	for _, command in view.Outline.Commands do
		local permission = Values.ReadCommand(view, command)
		add(if Grants.EXPLICIT[permission] then CODE else command.Category, {
			Permission = permission,
			Name = command.Name,
			Text = command.Description,
			Dangerous = command.Dangerous,
		})
	end
	for _, permission in view.Outline.Permissions do
		if not byPermission[permission.Id] then
			add(if Grants.EXPLICIT[permission.Id] then CODE else OTHER, {
				Permission = permission.Id,
				Name = permission.Text,
				Text = "",
				Dangerous = Grants.EXPLICIT[permission.Id] == true,
			})
		else
			byPermission[permission.Id].Text = permission.Text
		end
	end
	local function rank(category: Category): number
		return if category.Name == OTHER then 2 elseif category.IsCode then 3 else 1
	end
	table.sort(list, function(a: Category, b: Category)
		if rank(a) ~= rank(b) then
			return rank(a) < rank(b)
		end
		return a.Name < b.Name
	end)
	return list
end

--- Gives or takes away permissions of a role, as a change that isn't saved.
function Rights.Set(view: Values.View, id: string, permissions: { string }, isOn: boolean)
	local list = Ticks.Set(Rights.GetRoles(view), id, Rights.GetEverything(view), permissions, isOn)
	GameSettings.Set(`Roles.{id}.Permissions`, list)
end

--- A command by its name.
function Rights.FindCommand(view: Values.View, name: string): SettingsTypes.Command?
	for _, command in view.Outline.Commands do
		if command.Name == name then
			return command
		end
	end
	return nil
end

return Rights
