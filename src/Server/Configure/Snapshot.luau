--!strict
--- Everything that the Settings page shows, in one table.

local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Calibration = require(Server.AntiCheat.Calibration)
local Code = require(Server.Code)
local Document = require(Server.Settings.Document)
local Hints = require(script.Parent.Hints)
local Lookup = require(script.Parent.Lookup)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Saved = require(Server.Saved)
local Schema = require(Server.Settings.Schema)
local Settings = require(Server.Settings)
local SettingsTypes = require(Server.Parent.Shared.SettingsTypes)
local Store = require(Server.Store)

local Snapshot = {}

--- What is said to somebody who changes something during a safe start.
Snapshot.SAFE = "Safe start is on in Config.luau, so saved settings are ignored. You can still put them back."

local place = tostring(game.PlaceId)
--- Goes up when commands are added, since the page has a list of them.
local outlineId, outlineCommands = 0, -1

--- People with a role from ;setrole, by the Id of the role.
function Snapshot.GetGiven(): { [string]: { number } }
	local given: { [string]: { number } } = {}
	for userId, assignment in Permissions.GetAssignments() do
		given[assignment.Role] = given[assignment.Role] or {}
		table.insert(given[assignment.Role], tonumber(userId) or 0)
	end
	return given
end

--- Whether anything can be changed, and otherwise a sentence.
function Snapshot.GetState(): ("ready" | "loading" | "safe" | "blocked", string?)
	local obstacle, reason = Saved.GetObstacle()
	if obstacle then
		return obstacle, reason
	elseif Settings.InGameSettings.IgnoreSaved then
		return "safe", Snapshot.SAFE
	end
	return "ready", nil
end

--- Who owns the experience, as it is saved.
function Snapshot.GetCreator(): string
	return `{if game.CreatorType == Enum.CreatorType.Group then "Group" else "User"}:{game.CreatorId}`
end

local function getNotes(document: Document.Document): { string }
	local notes: { string } = {}
	if not Store.IsPersistent() then
		table.insert(notes, "This server can't save. Changes last until it closes.")
	elseif RunService:IsStudio() then
		table.insert(notes, "You are in Studio, but this changes the live experience.")
	end
	if Code.IsOn() and Settings.CodeExecution.Server then
		table.insert(notes, "Whoever can run code on the server can also change these settings.")
	end
	if document.Creator and document.Creator ~= Snapshot.GetCreator() then
		table.insert(
			notes,
			"This experience belongs to someone else now. People who were given roles in the game still have them. "
				.. "Have a look at Roles and staff."
		)
	end
	if Settings.InGameSettings.IgnoreSaved then
		table.insert(notes, Snapshot.SAFE)
	end
	return notes
end

local function buildOutline(): SettingsTypes.Outline
	local function describe(fields: { [string]: Schema.Option }): { [string]: SettingsTypes.Option }
		local described: { [string]: SettingsTypes.Option } = {}
		for name, option in fields do
			described[name] = Schema.Describe(option)
		end
		return described
	end
	local options: { SettingsTypes.Option } = {}
	for index, option in Schema.Options do
		options[index] = Schema.Describe(option)
	end
	local commands: { SettingsTypes.Command } = {}
	for index, command in Registry.GetRegistered() do
		commands[index] = {
			Name = command.Name,
			Aliases = command.Aliases,
			Category = command.Category,
			Description = command.Description,
			Dangerous = command.Dangerous,
			Permission = Registry.GetOwnPermission(command),
			Cooldown = command.Definition.Cooldown or 0,
		}
	end
	table.sort(commands, function(a: SettingsTypes.Command, b: SettingsTypes.Command)
		return a.Name < b.Name
	end)
	local permissions: { { Id: string, Text: string } } = {}
	for id, text in Schema.Permissions do
		table.insert(permissions, { Id = id, Text = text })
	end
	table.sort(permissions, function(a: { Id: string, Text: string }, b: { Id: string, Text: string })
		return a.Id < b.Id
	end)
	return {
		Id = outlineId,
		Groups = Schema.Groups,
		Options = options,
		RoleFields = describe(Schema.RoleFields),
		CommandFields = describe(Schema.CommandFields),
		Commands = commands,
		Permissions = permissions,
	}
end

--- Everything that the page shows. known is the outline that it has already. Yields.
function Snapshot.Build(known: number?): SettingsTypes.Snapshot
	local name = Lookup.GetPlaceName()
	-- Nothing below yields, so that it all belongs together.
	if #Registry.GetRegistered() ~= outlineCommands then
		outlineCommands = #Registry.GetRegistered()
		outlineId += 1
	end
	local document, layered = Saved.GetDocument(), Settings.GetLayered()
	local state, obstacle = Snapshot.GetState()

	local values: { [string]: SettingsTypes.Value } = table.clone(layered.Values)
	for path, value in values do
		local check = string.match(path, "^AntiCheat%.Checks%.([%w_]+)$")
		local mode = if check then Calibration.GetOwnMode(check) else nil
		local hint = Hints.Get(path)
		if mode or hint then
			local shown = table.clone(value)
			shown.Hint = hint
			shown.Instead = if mode
				then {
					V = mode,
					Text = "Set for this place with the command acmode. Saving here replaces it.",
				}
				else nil
			values[path] = shown
		end
	end

	--- The change that said last whether a role exists, or 0.
	local function getNumber(where: string, id: string): number
		local entry = Document.GetLevel(document, where)[`Roles.{id}.Exists`]
		return if entry then entry.R else 0
	end
	local given = Snapshot.GetGiven()
	local roles: { SettingsTypes.Role } = {}
	local ids: { [string]: boolean } = {}
	for id, role in layered.Roles do
		ids[id] = true
		table.insert(roles, {
			Id = id,
			From = role.From,
			Gone = role.Gone,
			IsDefault = if id == layered.DefaultRole then true else nil,
			Given = #(given[id] or {}),
			Seen = { All = getNumber("all", id), Place = getNumber(place, id) },
		})
	end
	table.sort(roles, function(a: SettingsTypes.Role, b: SettingsTypes.Role)
		return a.Id < b.Id
	end)
	for id in given do
		ids[id] = true
	end

	local others: { [string]: number } = {}
	for where, level in document.Places do
		local count = 0
		for path in level do
			count += 1
			local id = Schema.FindExists(path)
			if id then
				ids[id] = true
			end
		end
		if where ~= place then
			others[where] = count
		end
	end

	return {
		Stamp = Document.GetStamp(document),
		Outline = if known ~= outlineId then buildOutline() else nil,
		Place = { Id = place, Name = name },
		State = state,
		Obstacle = obstacle,
		Notes = getNotes(document),
		Values = values,
		Roles = roles,
		RoleIds = ids,
		Unused = layered.Unused,
		Past = document.Past,
		Others = others,
		Size = { Used = Document.GetSize(document), Max = Document.MAX_SIZE },
	}
end

return Snapshot
