--!strict
--[[
	Decides who has which role and what each role may do.

	A role comes from Config.luau, from ownership of the experience, or from ;setrole (saved).
	Someone with several gets the highest. If a lookup fails the player keeps the role that
	could be proven, never a higher one.
]]

local GroupService = game:GetService("GroupService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Keystone = script.Parent.Parent
local Bus = require(script.Parent.Bus)
local Names = require(script.Parent.Names)
local Settings = require(script.Parent.Settings)
local Signal = require(Keystone.Shared.Signal)
local Store = require(script.Parent.Store)

local ASSIGNMENTS_KEY = "roles"
local REFRESH_SECONDS = 300
--- Wait before trying again after a role could not be fully checked.
local RETRY_SECONDS = 30
local GROUP_OWNER_RANK = 255
--- How long a command waits for a player's role to finish loading.
local RESOLVE_TIMEOUT = 20

export type Role = Settings.RoleConfig

export type Assignment = {
	Role: string,
	Name: string,
	--- User ID of who gave it, or 0 when that was erased.
	By: number,
	At: number,
	--- When a temporary role ends, in Unix time.
	Expires: number?,
}

type Rules = {
	Allow: { [string]: boolean },
	Deny: { [string]: boolean },
	Parent: Rules?,
}

type PlayerState = { Role: Role, Expires: number?, Resolved: boolean }

local Permissions = {}

--- Fires with the player and their new role, including once when it is first known.
Permissions.RoleChanged = Signal.new() :: Signal.Signal<Player, Role>
--- Fires when the saved list of assignments may have changed.
Permissions.AssignmentsChanged = Signal.new() :: Signal.Signal<>

local rolesById: { [string]: Role } = {}
local rules: { [string]: Rules } = {}
local highestRole = Settings.Roles[1]
local defaultRole = Settings.Roles[#Settings.Roles]

local assignments: { [string]: Assignment } = {}
--- True once the saved assignments have really been read.
local assignmentsLoaded = false
--- True once the first read has finished, successfully or not.
local assignmentsTried = false
local states: { [Player]: PlayerState } = {}

for _, role in Settings.Roles do
	rolesById[role.Id] = role
end

--- Turns a role's permission list into lookup sets, following Inherits.
local function compile(role: Role, visiting: { [string]: boolean }): Rules
	if rules[role.Id] then
		return rules[role.Id]
	end
	visiting[role.Id] = true

	local compiled: Rules = { Allow = {}, Deny = {} }
	for _, pattern in role.Permissions do
		if string.sub(pattern, 1, 1) == "-" then
			compiled.Deny[string.sub(pattern, 2)] = true
		else
			compiled.Allow[pattern] = true
		end
	end

	local parentId = role.Inherits
	if parentId then
		local parent = rolesById[parentId]
		if not parent then
			warn(`[Keystone] Role "{role.Id}" inherits "{parentId}", which does not exist.`)
		elseif visiting[parentId] then
			warn(`[Keystone] Role "{role.Id}" inherits itself through "{parentId}". Ignoring that link.`)
		else
			compiled.Parent = compile(parent, visiting)
		end
	end

	visiting[role.Id] = nil
	rules[role.Id] = compiled
	return compiled
end

for _, role in Settings.Roles do
	compile(role, {})
end

--- Permissions that a category such as "developer.*" doesn't give. A role has them when it names them or
--- has "*", so that nobody gets to run code, or to see what everyone's devices send, because they were given
--- something else.
local EXPLICIT: { [string]: boolean } = {
	["developer.run"] = true,
	["developer.runclient"] = true,
	["developer.code"] = true,
	["developer.remotes"] = true,
}

--- Permissions that come with others, unless they are taken away. Whoever may run code has to be able to
--- see and stop it.
local COMES_WITH: { [string]: { string } } =
	{ ["developer.code"] = { "developer.run", "developer.runclient" } }

--- Whether a set covers a permission exactly, through its category or through "*".
local function covers(set: { [string]: boolean }, permission: string, isExact: boolean?): boolean
	if set[permission] or set["*"] then
		return true
	elseif isExact then
		return false
	end
	local position = 0
	while true do
		local dot = string.find(permission, ".", position + 1, true)
		if not dot then
			return false
		end
		if set[string.sub(permission, 1, dot) .. "*"] then
			return true
		end
		position = dot
	end
end

--- Whether a role grants a permission. A role's own rules win over inherited ones, and
--- taking a permission away wins over granting it.
function Permissions.RoleHas(role: Role, permission: string): boolean
	local current: Rules? = rules[role.Id]
	while current do
		if covers(current.Deny, permission) then
			return false
		end
		if covers(current.Allow, permission, EXPLICIT[permission]) then
			return true
		end
		current = current.Parent
	end
	for _, other in COMES_WITH[permission] or {} do
		if Permissions.RoleHas(role, other) then
			return true
		end
	end
	return false
end

function Permissions.GetRoles(): { Role }
	return Settings.Roles
end

function Permissions.FindRole(id: string): Role?
	return rolesById[string.lower(id)]
end

function Permissions.GetDefaultRole(): Role
	return defaultRole
end

local function qualifiesByGroup(role: Role, ranks: { [number]: number }): boolean
	for _, rule in role.Groups do
		local rank = ranks[rule.Id] or 0
		if rank > 0 and (rule.Rank == rank or (rule.MinRank ~= nil and rank >= rule.MinRank)) then
			return true
		end
	end
	return false
end

local function usesGroups(): boolean
	if Settings.CreatorIsOwner and game.CreatorType == Enum.CreatorType.Group then
		return true
	end
	for _, role in Settings.Roles do
		if #role.Groups > 0 then
			return true
		end
	end
	return false
end

local needsGroups = usesGroups()

--- Group ranks by group ID, and whether they could be loaded.
local function loadGroupRanks(userId: number): ({ [number]: number }, boolean)
	local ranks: { [number]: number } = {}
	if not needsGroups or userId <= 0 then
		return ranks, true
	end
	for attempt = 1, 3 do
		local ok, groups = pcall(function()
			return GroupService:GetGroupsAsync(userId)
		end)
		if ok then
			for _, group in groups do
				ranks[group.Id] = group.Rank
			end
			return ranks, true
		end
		if attempt < 3 then
			task.wait(attempt)
		end
	end
	return ranks, false
end

local function ownsAnyPass(userId: number, passes: { number }): (boolean, boolean)
	local certain = true
	for _, passId in passes do
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
		end)
		if ok and owns then
			return true, true
		end
		certain = certain and ok
	end
	return false, certain
end

local function currentAssignment(userId: number): Assignment?
	local assignment = assignments[tostring(userId)]
	if assignment and (not assignment.Expires or assignment.Expires > os.time()) then
		return assignment
	end
	return nil
end

--- Works out the role of any user, in the server or not. Yields.
--- The third result is false when a lookup failed, meaning the real role could be higher.
function Permissions.ResolveUser(userId: number): (Role, number?, boolean)
	if Settings.StudioIsOwner and RunService:IsStudio() then
		return highestRole, nil, true
	end

	local ranks, certain = loadGroupRanks(userId)
	certain = certain and assignmentsLoaded

	if Settings.CreatorIsOwner then
		local isCreator = if game.CreatorType == Enum.CreatorType.Group
			then ranks[game.CreatorId] == GROUP_OWNER_RANK
			else userId == game.CreatorId and userId > 0
		if isCreator then
			return highestRole, nil, true
		end
	end

	local assignment = currentAssignment(userId)
	for _, role in Settings.Roles do
		if role.Users[userId] or qualifiesByGroup(role, ranks) then
			return role, nil, certain
		end
		if assignment and assignment.Role == role.Id then
			return role, assignment.Expires, certain
		end
		if #role.GamePasses > 0 then
			local owns, passCertain = ownsAnyPass(userId, role.GamePasses)
			if owns then
				return role, nil, certain
			end
			certain = certain and passCertain
		end
	end
	return defaultRole, nil, certain
end

--- Looks a player's role up again and announces it if it changed. Yields.
function Permissions.Refresh(player: Player)
	local role, expires, certain = Permissions.ResolveUser(player.UserId)
	if player.Parent ~= Players then
		return
	end

	local previous = states[player]
	-- A failed lookup must not take away a role that was proven earlier in this session,
	-- unless that role was a temporary one that has ended.
	local stillValid = previous and (not previous.Expires or previous.Expires > os.time())
	if not certain then
		task.delay(RETRY_SECONDS, function()
			if player.Parent == Players then
				Permissions.Refresh(player)
			end
		end)
		if previous and previous.Resolved and stillValid and previous.Role.Level > role.Level then
			return
		end
	end

	states[player] = { Role = role, Expires = expires, Resolved = true }
	if expires and not (previous and previous.Expires == expires) then
		-- GetRole notices the end, but someone has to ask for that. os.time only has whole seconds.
		task.delay(math.max(0, expires - os.time()) + 1, function()
			if player.Parent == Players then
				Permissions.GetRole(player)
			end
		end)
	end
	if not previous or not previous.Resolved or previous.Role ~= role then
		Permissions.RoleChanged:Fire(player, role)
	end
end

--- A player's role right now. Unknown and expired roles count as the default one.
function Permissions.GetRole(player: Player): Role
	local state = states[player]
	if not state or not state.Resolved then
		return defaultRole
	end
	if state.Expires and state.Expires <= os.time() then
		states[player] = { Role = defaultRole, Resolved = true }
		-- Announce the demotion, then check for another role below the temporary one.
		Permissions.RoleChanged:Fire(player, defaultRole)
		task.spawn(Permissions.Refresh, player)
		return defaultRole
	end
	return state.Role
end

--- Whether a player's role has been looked up. Until then GetRole gives the default one.
function Permissions.IsKnown(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.Resolved
end

--- Like GetRole, but waits for a player who just joined. Yields.
function Permissions.AwaitRole(player: Player): Role
	local deadline = os.clock() + RESOLVE_TIMEOUT
	while player.Parent == Players and os.clock() < deadline do
		local state = states[player]
		if state and state.Resolved then
			break
		end
		task.wait(0.1)
	end
	return Permissions.GetRole(player)
end

function Permissions.Has(player: Player, permission: string): boolean
	return Permissions.RoleHas(Permissions.GetRole(player), permission)
end

--- Whether a player may act on another: always on themselves, otherwise only on lower levels.
function Permissions.CanManage(executor: Player, target: Player): boolean
	if executor == target then
		return true
	end
	if not Permissions.IsKnown(target) then
		-- Their role is still loading, so it could turn out to be a higher one.
		return false
	end
	return Permissions.GetRole(executor).Level > Permissions.GetRole(target).Level
end

--- CanManage for users who may be offline. Yields. Says no when the answer can't be confirmed.
function Permissions.CanManageUser(executor: Player, userId: number): (boolean, string?)
	if executor.UserId == userId then
		return true, nil
	end
	local role, _, certain = Permissions.ResolveUser(userId)
	if not certain then
		return false, "Their role could not be checked right now. Try again in a moment."
	end
	if Permissions.GetRole(executor).Level <= role.Level then
		return false, `They are {role.Name}, which is not below your role.`
	end
	return true, nil
end

local function isActive(assignment: Assignment): boolean
	return not assignment.Expires or assignment.Expires > os.time()
end

--- Reads the saved list without assignments that ended. Older ones also have the name of who gave the
--- role, which isn't kept.
local function readAssignments(saved: any): { [string]: Assignment }
	local list: { [string]: Assignment } = {}
	for userId, entry in if type(saved) == "table" then saved else {} do
		if type(entry) == "table" then
			local assignment = table.clone(entry)
			assignment.By, assignment.ByName = Names.ReadId(entry.By), nil
			if isActive(assignment) then
				list[userId] = assignment
			end
		end
	end
	return list
end

local function loadAssignments(): boolean
	local ok, saved = Store.Get(ASSIGNMENTS_KEY)
	if not ok then
		return false
	end
	assignments = readAssignments(saved)
	assignmentsLoaded = true
	Permissions.AssignmentsChanged:Fire()
	return true
end

local function refreshEveryone()
	for _, player in Players:GetPlayers() do
		task.spawn(Permissions.Refresh, player)
	end
end

--- Saved assignments by user ID, without those that ended.
function Permissions.GetAssignments(): { [string]: Assignment }
	local active: { [string]: Assignment } = {}
	for userId, assignment in assignments do
		if isActive(assignment) then
			active[userId] = assignment
		end
	end
	return active
end

--- A permission that has to be named and that someone's own role doesn't have but another one does, or nil.
local function findMissing(own: Role, other: Role): string?
	for permission in EXPLICIT do
		if Permissions.RoleHas(other, permission) and not Permissions.RoleHas(own, permission) then
			return permission
		end
	end
	return nil
end

--- Saves a role for a user, or removes it when no role is given. Yields.
--- Enforces rank on its own: the executor must be above both the user and the new role. A role with one
--- of the EXPLICIT permissions can only be given by someone who has it too, since it is worth more than its level.
function Permissions.SetAssignment(
	executor: Player,
	user: { UserId: number, Name: string },
	role: Role?,
	expires: number?
): (boolean, string?)
	if executor.UserId == user.UserId then
		return false, "You can't change your own role."
	end
	local allowed, reason = Permissions.CanManageUser(executor, user.UserId)
	if not allowed then
		return false, reason
	end

	local refusal: string? = nil
	local ok, saved = Store.Update(ASSIGNMENTS_KEY, function(current)
		refusal = nil
		local list = readAssignments(current)
		local key = tostring(user.UserId)
		local executorLevel = Permissions.GetRole(executor).Level

		-- Checked here as well because another server may have changed it since.
		local existing = list[key]
		local existingRole = if existing then rolesById[existing.Role] else nil
		if
			(role and role.Level >= executorLevel) or (existingRole and existingRole.Level >= executorLevel)
		then
			refusal = "You can only give and take roles below your own."
			return nil
		end
		local missing = if role then findMissing(Permissions.GetRole(executor), role) else nil
		if role and missing then
			refusal = `{role.Name} has the permission {missing}, which you don't have yourself.`
			return nil
		end

		list[key] = if role
			then {
				Role = role.Id,
				Name = user.Name,
				By = executor.UserId,
				At = os.time(),
				Expires = expires,
			}
			else nil
		return list
	end)

	if refusal then
		return false, refusal
	end
	if not ok then
		return false, "The change could not be saved. Try again in a moment."
	end

	assignments = readAssignments(saved)
	assignmentsLoaded = true
	Permissions.AssignmentsChanged:Fire()
	local online = Players:GetPlayerByUserId(user.UserId)
	if online then
		Permissions.Refresh(online)
	end
	task.spawn(Bus.Send, "roles")
	return true, nil
end

--- Deletes the saved role of a user, and their user ID where they gave a role to someone else. Doesn't
--- check anything. Returns whether that could be saved. Yields.
function Permissions.Erase(userId: number): boolean
	local ok, saved = Store.Update(ASSIGNMENTS_KEY, function(current)
		if type(current) ~= "table" then
			return nil
		end
		local list = readAssignments(current)
		list[tostring(userId)] = nil
		for _, assignment in list do
			if assignment.By == userId then
				assignment.By = 0
			end
		end
		return list
	end)
	if not ok then
		return false
	end
	assignments = readAssignments(saved)
	assignmentsLoaded = true
	Permissions.AssignmentsChanged:Fire()
	local online = Players:GetPlayerByUserId(userId)
	if online then
		Permissions.Refresh(online)
	end
	task.spawn(Bus.Send, "roles")
	return true
end

function Permissions.Start()
	-- The message carries nothing on purpose: roles are only ever taken from saved data.
	Bus.On("roles", function()
		if loadAssignments() then
			refreshEveryone()
		end
	end)

	local function onJoin(player: Player)
		states[player] = { Role = defaultRole, Resolved = false }
		while not assignmentsTried do
			task.wait(0.1)
		end
		if player.Parent == Players then
			Permissions.Refresh(player)
		end
	end

	Players.PlayerAdded:Connect(onJoin)
	Players.PlayerRemoving:Connect(function(player)
		-- Deferred so that other leave handlers can still read the role.
		task.defer(function()
			states[player] = nil
		end)
	end)

	task.spawn(function()
		local loaded = loadAssignments()
		-- Configured roles work even if this failed. Saved ones follow when the store recovers.
		assignmentsTried = true
		while not loaded do
			task.wait(RETRY_SECONDS)
			loaded = loadAssignments()
		end
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			loadAssignments()
			refreshEveryone()
		end
	end)
end

return Permissions
