--!strict
--[[
	What settings are, together with changes that aren't saved yet. Nothing here asks the server or remembers anything.

		local reading = Values.Read(view, "Limits.MaxChain")
		reading.Value    -- what the page shows
		reading.Now      -- what counts in this place at the moment
		reading.From     -- where that comes from
]]

local Client = script.Parent.Parent.Parent
local OptionRules = require(Client.Parent.Shared.OptionRules)
local SettingChecks = require(Client.Parent.Shared.SettingChecks)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)

type Option = SettingsTypes.Option
type Change = SettingsTypes.Change
type Snapshot = SettingsTypes.Snapshot
type Outline = SettingsTypes.Outline
type Value = SettingsTypes.Value

--- Everything that the page goes by.
export type View = {
	Snapshot: Snapshot,
	Outline: Outline,
	--- Settings by path, without those of roles and commands.
	Options: { [string]: Option },
	--- What isn't saved yet, by the key of Values.KeyOf.
	Drafts: { [string]: Change },
}

--- usual    what Keystone comes with
--- instead  something other than a setting, such as the command acmode
export type Level = "usual" | "config" | "all" | "place" | "instead"

export type Reading = {
	--- What counts now, and where it comes from.
	Now: any,
	From: Level,
	--- What would count if it wasn't saved there. Only for "all" and "place".
	Below: { V: any, From: Level }?,
	--- What counts once the changes are saved. The same as Now without any.
	Value: any,
	IsChanged: boolean,
	--- Where the value comes from after something is put back.
	Back: Level?,
	--- Saved, but without effect, and why.
	Unused: { { In: SettingsTypes.Where, Text: string } },
	--- What is said about "instead".
	Note: string?,
}

--- A role as it is with the changes.
export type Role = {
	Id: string,
	Name: string,
	Level: number,
	Color: string,
	Inherits: string?,
	Permissions: { string },
	Users: { number },
	Groups: { any },
	Passes: { number },
	--- Everyone who has no other role.
	IsDefault: boolean,
	IsHighest: boolean,
	--- Not saved yet.
	IsNew: boolean,
	--- Deleted for all places or this one, or about to be.
	Gone: ("all" | "place" | "draft")?,
	--- People who have it through ;setrole.
	Given: number,
}

local Values = {}

local DEFAULT_LOCK = "Everyone who plays has this role, so this stays as it is."

--- Tells changes apart. There is one without a level for each setting, and one for each level it is put back at.
function Values.KeyOf(path: string, where: SettingsTypes.Where?): string
	return if where then `{path} {where}` else path
end

--- The parts of a path that is about a role or a command: "Roles", its name and the field.
function Values.Split(path: string): (string?, string?, string?)
	return string.match(path, "^(%a+)%.([%w_]+)%.([%w%.]+)$")
end

--- The entry of a setting, or nil when there is none, as for whether a role exists.
function Values.FindOption(view: View, path: string): Option?
	local option = view.Options[path]
	if option then
		return option
	end
	local family, _, field = Values.Split(path)
	if family == "Roles" then
		return view.Outline.RoleFields[field :: string]
	elseif family == "Commands" then
		return view.Outline.CommandFields[field :: string]
	end
	return nil
end

--- Which group of the page a setting is in.
function Values.GroupOf(view: View, path: string): string
	local option = Values.FindOption(view, path)
	return if option then option.Group else "roles"
end

function Values.FindRole(view: View, id: string): SettingsTypes.Role?
	for _, role in view.Snapshot.Roles do
		if role.Id == id then
			return role
		end
	end
	return nil
end

--- What is saved for a setting. One that nobody changed yet isn't in the snapshot if it is about a command or new role.
function Values.GetValue(view: View, path: string): Value
	local value = view.Snapshot.Values[path]
	if value then
		return value
	end
	local option = Values.FindOption(view, path)
	local _, name, field = Values.Split(path)
	return {
		Config = { V = if field == "Name" then name elseif option then option.Default else nil },
		IsSet = false,
	}
end

--- The numbers of the changes that wrote what is there now, so that the server notices when somebody else was faster.
function Values.SeenOf(view: View, path: string): SettingsTypes.Seen
	local id = string.match(path, "^Roles%.([%w_]+)%.Exists$")
	if id then
		local role = Values.FindRole(view, id)
		return if role then role.Seen else { All = 0, Place = 0 }
	end
	local value = Values.GetValue(view, path)
	return {
		All = if value.All then value.All.R else 0,
		Place = if value.Place then value.Place.R else 0,
	}
end

--- The levels that have a usable value, the one that counts first.
local function getLevels(view: View, path: string, withDrafts: boolean): { { V: any, From: Level } }
	local value = Values.GetValue(view, path)
	local levels: { { V: any, From: Level } } = {}
	for _, from in { "place", "all" } :: { Level } do
		local cell: any = if from == "place" then value.Place else value.All
		local where = if from == "place" then view.Snapshot.Place.Id else "all"
		local draft = if withDrafts then view.Drafts[Values.KeyOf(path, where)] else nil
		if draft then
			if not draft.Reset then
				table.insert(levels, { V = draft.Value, From = from })
			end
		elseif cell and not cell.Unused then
			table.insert(levels, { V = cell.V, From = from })
		end
	end
	local last: Level = if value.IsSet then "config" else "usual"
	table.insert(levels, { V = value.Config.V, From = last })
	return levels
end

function Values.Read(view: View, path: string): Reading
	local value = Values.GetValue(view, path)
	local now, after = getLevels(view, path, false), getLevels(view, path, true)
	local free = view.Drafts[path]
	local hasPutBack = view.Drafts[Values.KeyOf(path, "all")] ~= nil
		or view.Drafts[Values.KeyOf(path, view.Snapshot.Place.Id)] ~= nil
	local unused: { { In: SettingsTypes.Where, Text: string } } = {}
	if value.Place and value.Place.Unused then
		table.insert(unused, { In = view.Snapshot.Place.Id, Text = value.Place.Unused })
	end
	if value.All and value.All.Unused then
		table.insert(unused, { In = "all", Text = value.All.Unused })
	end
	local instead = value.Instead
	local current = if instead then instead.V else now[1].V
	return {
		Now = current,
		From = if instead then "instead" else now[1].From,
		Below = now[2],
		Value = if free then free.Value elseif hasPutBack then after[1].V else current,
		IsChanged = free ~= nil or hasPutBack,
		Back = if not free and hasPutBack then after[1].From else nil,
		Unused = unused,
		Note = if instead then instead.Text else nil,
	}
end

--- Whether somebody else saved something for a setting since the change of it was begun.
function Values.HasConflict(view: View, path: string): boolean
	local seen = Values.SeenOf(view, path)
	for _, draft in view.Drafts do
		if draft.Path ~= path or (draft.In and draft.In ~= "all" and draft.In ~= view.Snapshot.Place.Id) then
			continue
		end
		if draft.In ~= "all" and draft.Seen.Place ~= seen.Place then
			return true
		elseif (not draft.In or draft.In == "all") and draft.Seen.All ~= seen.All then
			return true
		end
	end
	return false
end

--- What a setting is with the changes.
function Values.Get(view: View, path: string): any
	return Values.Read(view, path).Value
end

--- Why a setting can't be changed here, or nil.
function Values.GetLock(view: View, path: string): string?
	local option = Values.FindOption(view, path)
	if not option then
		return nil
	end
	local family, name, field = Values.Split(path)
	if family == "Roles" and (field == "Level" or string.find(field :: string, "^Members%.")) then
		local role = Values.FindRole(view, name :: string)
		if role and role.IsDefault then
			return DEFAULT_LOCK
		end
	end
	return option.Lock
end

--- Whether a role is there with the changes, and otherwise where it was deleted.
local function getGone(view: View, id: string): (boolean, ("all" | "place" | "draft")?)
	local path = `Roles.{id}.Exists`
	local role = Values.FindRole(view, id)
	local free = view.Drafts[path]
	if free then
		return free.Value == true, if free.Value == true then nil else "draft"
	elseif not role then
		return false, nil
	end
	local gone = role.Gone
	if gone then
		local where = if gone == "place" then view.Snapshot.Place.Id else "all"
		local back = view.Drafts[Values.KeyOf(path, where)]
		return back ~= nil, if back then nil else gone
	end
	return true, nil
end

local function describe(view: View, id: string, role: SettingsTypes.Role?): Role?
	local exists, gone = getGone(view, id)
	if not exists and not gone then
		return nil
	end
	local function get(field: string): any
		return Values.Get(view, `Roles.{id}.{field}`)
	end
	local level = get("Level")
	return {
		Id = id,
		Name = get("Name") or id,
		-- One that is only being typed may not be a number.
		Level = if type(level) == "number" then level else 0,
		Color = get("Color") or "",
		Inherits = get("Inherits"),
		Permissions = get("Permissions") or {},
		Users = get("Members.Users") or {},
		Groups = get("Members.Groups") or {},
		Passes = get("Members.GamePasses") or {},
		IsDefault = role ~= nil and role.IsDefault == true,
		IsHighest = false,
		IsNew = role == nil,
		Gone = gone,
		Given = if role then role.Given else 0,
	}
end

--- All roles from the highest to the lowest, also those that are deleted.
function Values.GetRoles(view: View): { Role }
	local roles: { Role } = {}
	local function add(id: string, saved: SettingsTypes.Role?)
		local role = describe(view, id, saved)
		if role then
			table.insert(roles, role)
		end
	end
	for _, role in view.Snapshot.Roles do
		add(role.Id, role)
	end
	for path in view.Drafts do
		local id = string.match(path, "^Roles%.([%w_]+)%.Exists$")
		if id and not Values.FindRole(view, id) then
			add(id, nil)
		end
	end
	table.sort(roles, function(a: Role, b: Role)
		if a.Level ~= b.Level then
			return a.Level > b.Level
		end
		return a.Id < b.Id
	end)
	for _, role in roles do
		if not role.Gone then
			role.IsHighest = true
			break
		end
	end
	return roles
end

--- Those that aren't deleted.
function Values.GetPresentRoles(view: View): { Role }
	local present: { Role } = {}
	for _, role in Values.GetRoles(view) do
		if not role.Gone then
			table.insert(present, role)
		end
	end
	return present
end

--- What a command needs, and whether it can be used at all, with the changes.
function Values.ReadCommand(view: View, command: SettingsTypes.Command): (string, boolean)
	local permission = Values.Get(view, `Commands.{command.Name}.Permission`)
	return permission or command.Permission, Values.Get(view, `Commands.{command.Name}.Disabled`) ~= true
end

--- What is wrong with the changes, as sentences by path. The server checks everything again, and more than this.
function Values.FindProblems(view: View): { [string]: string }
	local problems: { [string]: string } = {}
	for _, draft in view.Drafts do
		local option = Values.FindOption(view, draft.Path)
		if draft.Reset or draft.In or not option then
			continue
		end
		if draft.Value == nil then
			problems[draft.Path] = if option.None then nil else "This needs a value."
			continue
		end
		local _, wrong = OptionRules.Read(option.Rule, draft.Value)
		if option.Rule.Kind == "number" and type(draft.Value) ~= "number" then
			problems[draft.Path] = "This needs a number."
		elseif #wrong > 0 then
			problems[draft.Path] = OptionRules.Sentence(wrong[1])
		elseif option.Path == "Level" and draft.Value < 1 then
			problems[draft.Path] = "Must be at least 1. Only the role that everyone has is at 0."
		end
	end

	local levels: { [number]: Role } = {}
	for _, role in Values.GetPresentRoles(view) do
		local other = levels[role.Level]
		if other then
			local changed = if view.Drafts[`Roles.{role.Id}.Level`] then role else other
			local rest = if changed == role then other else role
			problems[`Roles.{changed.Id}.Level`] = problems[`Roles.{changed.Id}.Level`]
				or `{rest.Name} is at this level. Each role needs its own.`
		else
			levels[role.Level] = role
		end
	end

	-- Values that can't be used on their own can't be compared either.
	if next(problems) == nil then
		local found = SettingChecks.Find(function(path)
			return Values.Get(view, path)
		end)
		for _, problem in found do
			for _, path in problem.Paths do
				if Values.Read(view, path).IsChanged and not problems[path] then
					local other = Values.FindOption(view, problem.Path) :: Option
					problems[path] = if path == problem.Path
						then OptionRules.Sentence(problem.Text)
						else `Doesn't go together with "{other.Label}".`
					break
				end
			end
		end
	end
	return problems
end

return Values
