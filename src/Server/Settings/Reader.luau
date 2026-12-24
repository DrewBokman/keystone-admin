--!strict
--- Makes what scripts read out of what counts for each setting.

local Layers = require(script.Parent.Layers)
local Schema = require(script.Parent.Schema)

export type GroupRule = { Id: number, Rank: number?, MinRank: number? }

export type RoleConfig = {
	Id: string,
	Name: string,
	Level: number,
	Color: string,
	Inherits: string?,
	Permissions: { string },
	Users: { [number]: boolean },
	Groups: { GroupRule },
	GamePasses: { number },
}

export type CommandOverride = { Permission: string?, Disabled: boolean, Cooldown: number? }

--- The settings as scripts read them: tables in tables, like Config.luau.
export type Tree = { [string]: any }

local Reader = {}

--- Roles from the highest to the lowest. The last one is always the default role at level 0.
function Reader.ReadRoles(layered: Layers.Layered): { RoleConfig }
	local roles: { RoleConfig } = {}
	for id, state in layered.Roles do
		if not state.Exists then
			continue
		end
		local function get(field: string): any
			return Layers.Get(layered, `Roles.{id}.{field}`)
		end
		local users: { [number]: boolean } = {}
		for _, userId in get("Members.Users") do
			users[userId] = true
		end
		table.insert(roles, {
			Id = id,
			Name = get("Name"),
			Level = get("Level"),
			Color = get("Color"),
			Inherits = get("Inherits"),
			Permissions = get("Permissions"),
			Users = users,
			Groups = get("Members.Groups"),
			GamePasses = get("Members.GamePasses"),
		})
	end
	table.sort(roles, function(a: RoleConfig, b: RoleConfig)
		-- By Id when two have the same level, so that every server has the same order.
		return if a.Level == b.Level then a.Id < b.Id else a.Level > b.Level
	end)
	return roles
end

--- What is changed about commands, by name.
function Reader.ReadCommands(layered: Layers.Layered): { [string]: CommandOverride }
	local commands: { [string]: CommandOverride } = {}
	for path in layered.Values do
		local name, field = string.match(path, "^Commands%.([%w_]+)%.(%a+)$")
		if name then
			local command: CommandOverride = commands[name] or { Disabled = false }
			commands[name] = command;
			(command :: any)[field :: string] = Layers.Get(layered, path)
		end
	end
	return commands
end

--- Everything. Also returns what is wrong with Config.luau, by path.
function Reader.Read(layered: Layers.Layered): (Tree, { { Path: string, Text: string } })
	local problems = table.clone(layered.Problems)
	local tree: Tree = { Roles = Reader.ReadRoles(layered), Commands = Reader.ReadCommands(layered) }
	for path in Schema.Maps do
		Reader.Put(tree, path, {})
	end
	for _, option in Schema.Options do
		local value = layered.Values[option.Path]
		local isSaved = (value.All and not value.All.Unused) or (value.Place and not value.Place.Unused)
		if option.IsExtra and not value.IsSet and not isSaved then
			continue
		end
		local current = Layers.GetCurrent(value)
		if option.Path == "AntiCheat.Exempt.Roles" then
			local existing: { string } = {}
			for _, id in current do
				if layered.Roles[id] and layered.Roles[id].Exists then
					table.insert(existing, id)
				elseif not layered.Roles[id] and not isSaved then
					table.insert(problems, {
						Path = option.Path,
						Text = `there is no role with the Id "{id}". Entry ignored.`,
					})
				end
			end
			current = existing
		end
		if option.Convert and current ~= nil then
			current = option.Convert(current)
		elseif type(current) == "table" then
			-- Settings changes its tables, and this one belongs to a level.
			current = table.clone(current)
		end
		Reader.Put(tree, option.Path, current)
	end

	tree.Interface.Themes = Schema.Themes
	-- What blurs the whole scene isn't in beta, so it is only turned off along with the rest.
	tree.Interface.SceneBlur = Layers.Get(layered, "Interface.Blur") ~= false
	return tree, problems
end

--- Puts a value into tables in tables, by its path.
function Reader.Put(tree: Tree, path: string, value: any)
	local names = string.split(path, ".")
	local current: any = tree
	for index = 1, #names - 1 do
		current[names[index]] = current[names[index]] or {}
		current = current[names[index]]
	end
	current[names[#names]] = value
end

return Reader
