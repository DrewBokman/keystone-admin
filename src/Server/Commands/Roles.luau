--!strict
--[[
	Commands and data for roles.

	Rank is enforced by Permissions.SetAssignment, not here: nobody can change someone at or
	above their own level, or hand out a role that isn't below it. What this file adds is
	explaining the result, since a saved role is only one of the ways to have one.
]]

local Commands = script.Parent
local Arguments = require(Commands.Parent.Arguments)
local Duration = require(Commands.Parent.Parent.Shared.Duration)
local Names = require(Commands.Parent.Names)
local Network = require(Commands.Parent.Network)
local Permissions = require(Commands.Parent.Permissions)
local Players = game:GetService("Players")
local Queries = require(Commands.Parent.Queries)
local Registry = require(Commands.Parent.Registry)
local States = require(Commands.Parent.Services.Undo.States)

local MAX_TEMPORARY = 365 * 86400

type Context = Registry.Context
type User = Arguments.User
type Role = Permissions.Role

--- People in this server with a role, by username.
local function playersWith(role: Role): { Player }
	local here = {}
	for _, player in Players:GetPlayers() do
		if Permissions.GetRole(player) == role then
			table.insert(here, player)
		end
	end
	table.sort(here, function(a: Player, b: Player)
		return a.Name < b.Name
	end)
	return here
end

--[[
	Query "roles"

	Params: none

	Returns:
		Roles  highest first:
			Id, Name, Level, Color
			CanAssign    whether this player may give the role to someone
			Here         people in this server who have it: { UserId, Name, DisplayName }
			Assignments  saved with ;setrole or ;temprole, newest first. Members set in
			             Config.luau or the Settings page are not listed. Each has:
				UserId   who has it
				Name     their username when it was given
				By       user ID of who gave it
				ByName   their username now
				At       Unix time it was given
				Expires  Unix time it ends, missing when it is permanent
				CanChange  whether this player may take it away
]]
Queries.Define("roles", {
	Permission = "roles.setrole",
	Read = function(player)
		local level = Permissions.GetRole(player).Level
		local assignments = Permissions.GetAssignments()
		local givers: { number } = {}
		for _, assignment in assignments do
			table.insert(givers, assignment.By)
		end
		local names = Names.Of(givers)

		local byRole: { [string]: { any } } = {}
		for userId, assignment in assignments do
			local role = Permissions.FindRole(assignment.Role)
			if not role then
				continue
			end
			byRole[role.Id] = byRole[role.Id] or {}
			table.insert(byRole[role.Id], {
				UserId = tonumber(userId),
				Name = assignment.Name,
				By = assignment.By,
				ByName = names[assignment.By],
				At = assignment.At,
				Expires = assignment.Expires,
				CanChange = role.Level < level and tonumber(userId) ~= player.UserId,
			})
		end

		local roles = {}
		for _, role in Permissions.GetRoles() do
			local saved = byRole[role.Id] or {}
			table.sort(saved, function(a: any, b: any)
				return a.At > b.At
			end)
			local here = {}
			for _, member in playersWith(role) do
				table.insert(
					here,
					{ UserId = member.UserId, Name = member.Name, DisplayName = member.DisplayName }
				)
			end
			table.insert(roles, {
				Id = role.Id,
				Name = role.Name,
				Level = role.Level,
				Color = role.Color,
				CanAssign = role.Level < level and role.Level > 0,
				Here = here,
				Assignments = saved,
			})
		end
		return { Roles = roles }
	end,
})

--- Players who asked for everyone's role and are told when one changes.
local following: { [Player]: boolean } = {}

--[[
	Query "people"

	Params: none

	Returns:
		Roles  role ID by user ID as text, for everyone here whose role has loaded

	From then on, the player is sent a "role" message whenever someone gets a role, also when they
	join: { UserId, Role }.
]]
Queries.Define("people", {
	Permission = "roles.view",
	Read = function(player)
		if player.Parent == Players then
			following[player] = true
		end
		local roles = {}
		for _, other in Players:GetPlayers() do
			if Permissions.IsKnown(other) then
				roles[tostring(other.UserId)] = Permissions.GetRole(other).Id
			end
		end
		return { Roles = roles }
	end,
})

Permissions.RoleChanged:Connect(function(player, role)
	for follower in following do
		if Permissions.CanSeeRoles(follower) then
			Network.Push(follower, "role", { UserId = player.UserId, Role = role.Id })
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	following[player] = nil
end)

local function savedAssignment(userId: number): Permissions.Assignment?
	return Permissions.GetAssignments()[tostring(userId)]
end

--- Tells someone in this server about their new role.
local function notify(user: User, text: string)
	local player = Players:GetPlayerByUserId(user.UserId)
	if player then
		Network.Toast(player, text, "info")
	end
end

--- What was saved for somebody. Who gave the role and when is new when it comes back, since rights are looked at again.
States.Define("Role", {
	Of = "user",
	Noun = "that role",
	Read = function(userId: number)
		return { Role = savedAssignment(userId) }
	end,
	Same = function(first: Permissions.Assignment, second: Permissions.Assignment)
		return first.Role == second.Role
			and first.By == second.By
			and first.At == second.At
			and first.Expires == second.Expires
	end,
	Put = function(
		userId: number,
		_,
		before: Permissions.Assignment?,
		after: Permissions.Assignment?,
		by: Player
	): (boolean, string?, any?)
		local known = (before or after) :: Permissions.Assignment
		local user = { UserId = userId, Name = known.Name }
		local isOver = before ~= nil and before.Expires ~= nil and before.Expires <= os.time()
		local role = if before and not isOver then Permissions.FindRole(before.Role) else nil
		if before and not isOver and not role then
			return false, `The role that {user.Name} had doesn't exist any more.`
		end
		local ok, problem =
			Permissions.SetAssignment(by, user, role, if before and role then before.Expires else nil)
		if not ok then
			return false, problem
		end
		notify(user :: any, `Your role is now {Permissions.ResolveUser(userId).Name}.`)
		return true, nil, savedAssignment(userId)
	end,
})

--- Takes away a saved role and explains what is left. Yields.
local function remove(context: Context, user: User): string
	if user.UserId ~= context.Executor.UserId and not savedAssignment(user.UserId) then
		local current = Permissions.ResolveUser(user.UserId)
		if current == Permissions.GetDefaultRole() then
			context:Fail(`{user.Name} has no role to remove.`)
		end
		context:Fail(
			`{user.Name} is {current.Name} because of the settings in {Permissions.GetSource(current)}, such as a user list, `
				.. "a group or a game pass. It can only be removed there."
		)
	end

	local ok, problem = Permissions.SetAssignment(context.Executor, user, nil)
	if not ok then
		context:Fail(problem or "The role could not be removed.")
	end

	local left = Permissions.ResolveUser(user.UserId)
	notify(user, `Your role is now {left.Name}.`)
	if left ~= Permissions.GetDefaultRole() then
		return `Removed the saved role of {user.Name}. They are still {left.Name} because of {Permissions.GetSource(
			left
		)}.`
	end
	return `{user.Name} no longer has a role.`
end

--- Saves a role for someone. Yields.
local function assign(context: Context, user: User, role: Role, seconds: number?): string
	local unsure = Arguments.WhyUnsure(user, context.FromChat)
	if unsure then
		context:Fail(unsure)
	end
	local previous = savedAssignment(user.UserId)
	local current = Permissions.ResolveUser(user.UserId)
	local fromConfig = current.Level > 0 and (not previous or previous.Role ~= current.Id)
	if fromConfig and current.Level >= role.Level and user.UserId ~= context.Executor.UserId then
		context:Fail(
			`{user.Name} is already {current.Name} because of the settings in {Permissions.GetSource(current)}, `
				.. `so making them {role.Name} would change nothing.`
		)
	end

	local expires = if seconds then os.time() + math.ceil(seconds) else nil
	local ok, problem = Permissions.SetAssignment(context.Executor, user, role, expires)
	if not ok then
		context:Fail(problem or "The role could not be saved.")
	end

	if not seconds then
		notify(user, `You are now {role.Name}.`)
		return `{user.Name} is now {role.Name}.`
	end
	local length = Duration.Format(seconds)
	notify(user, `You are now {role.Name} for {length}.`)
	local lost = if previous and not previous.Expires then Permissions.FindRole(previous.Role) else nil
	if lost and lost ~= role then
		return `{user.Name} is {role.Name} for {length}. This replaced their saved role {lost.Name}, `
			.. "so give that back afterwards if they should keep it."
	end
	return `{user.Name} is {role.Name} for {length}.`
end

return {
	{
		Name = "setrole",
		Aliases = { "rank" },
		Category = "Roles",
		Description = "Gives someone a role below yours, in every server and until it is removed.",
		Args = {
			{ Name = "user", Type = "user", Description = "Username or user ID" },
			{ Name = "role", Type = "role" },
		},
		Undo = { "Role" },
		Run = function(context: Context, user: User, role: Role)
			if role == Permissions.GetDefaultRole() then
				return remove(context, user)
			end
			return assign(context, user, role)
		end,
	},
	{
		Name = "temprole",
		Aliases = { "temprank" },
		Category = "Roles",
		Description = "Gives someone a role below yours for a limited time.",
		Args = {
			{ Name = "user", Type = "user", Description = "Username or user ID" },
			{ Name = "role", Type = "role" },
			{ Name = "duration", Type = "duration", Min = 60, Max = MAX_TEMPORARY },
		},
		Undo = { "Role" },
		Run = function(context: Context, user: User, role: Role, seconds: number)
			if role == Permissions.GetDefaultRole() then
				context:Fail(`Everyone already has {role.Name}. To take a role away, use removerole.`)
			end
			return assign(context, user, role, seconds)
		end,
	},
	{
		Name = "removerole",
		Aliases = { "unrank" },
		Category = "Roles",
		Description = "Takes away a role given with setrole or temprole.",
		Args = {
			{ Name = "user", Type = "user", Description = "Username or user ID" },
		},
		Undo = { "Role" },
		Run = function(context: Context, user: User)
			return remove(context, user)
		end,
	},
	{
		Name = "roles",
		Aliases = { "ranks" },
		Category = "Roles",
		Permission = "roles.view",
		Description = "Lists the roles and who has them in this server.",
		Undo = "nothing",
		Run = function(context: Context)
			local rows = {}
			for _, role in Permissions.GetRoles() do
				local detail = "Everyone else"
				if role ~= Permissions.GetDefaultRole() then
					local names = {}
					for _, player in playersWith(role) do
						table.insert(names, player.DisplayName)
					end
					detail = if #names > 0 then table.concat(names, ", ") else "Nobody here"
				end
				table.insert(rows, { Label = `{role.Name} (level {role.Level})`, Detail = detail })
			end
			Network.ShowList(context.Executor, { Title = "Roles", Rows = rows })
			return nil
		end,
	},
	{
		Name = "role",
		Category = "Roles",
		Permission = "general.role",
		Description = "Shows which role you have, or another player.",
		Args = {
			{ Name = "player", Type = "player", Default = "me", Scope = "any" },
		},
		Undo = "nothing",
		Run = function(context: Context, player: Player)
			if player ~= context.Executor and not Permissions.CanSeeRoles(context.Executor) then
				context:Fail("You can only look up your own role.")
			end
			local role = Permissions.AwaitRole(player)
			local assignment = savedAssignment(player.UserId)
			local ending = ""
			if assignment and assignment.Expires and assignment.Role == role.Id then
				ending = `, for another {Duration.Format(assignment.Expires - os.time())}`
			end
			return `{player.DisplayName} is {role.Name} (level {role.Level}){ending}.`
		end,
	},
} :: { Registry.Definition }
