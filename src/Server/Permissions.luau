--!strict
--[[
	Decides who has which role and what each role may do.

	A role comes from Config.luau or the Settings page, from ownership of the experience, or from ;setrole
	(saved). Someone with several gets the highest. If a lookup fails the player keeps the role that could be
	proven, never a higher one.

	What Roblox said about somebody is remembered. So when roles change while the server runs, everyone's role is
	decided again at once, and only what nobody needed before has to be looked up.
]]

local GroupService = game:GetService("GroupService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Keystone = script.Parent.Parent
local Bus = require(script.Parent.Bus)
local Grants = require(Keystone.Shared.Grants)
local Names = require(script.Parent.Names)
local Saved = require(script.Parent.Saved)
local Settings = require(script.Parent.Settings)
local Signal = require(Keystone.Shared.Signal)
local StandIn = require(script.Parent.StandIn)
local Store = require(script.Parent.Store)

local ASSIGNMENTS_KEY = "roles"
local REFRESH_SECONDS = 300
--- Wait before trying again after a role could not be fully checked.
local RETRY_SECONDS = 30
local GROUP_OWNER_RANK = 255
--- How long a command waits for a player's role to finish loading.
local RESOLVE_TIMEOUT = 20
--- Seconds over which lookups are spread that a change of roles made necessary.
local SPREAD_SECONDS = 5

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

--- What Roblox said about somebody. Missing for what wasn't needed or couldn't be looked up yet.
type Facts = {
	--- By group ID, for the groups they are in.
	Ranks: { [number]: number }?,
	--- Whether they own a game pass.
	Passes: { [number]: boolean },
}

type PlayerState = { Role: Role, Expires: number?, Resolved: boolean, Facts: Facts }

local Permissions = {}

--- Fires with the player and their role, once when it is first known, and whenever it changes or may do something
--- else than before.
Permissions.RoleChanged = Signal.new() :: Signal.Signal<Player, Role>
--- Fires with a player whose ranks in groups may have changed.
Permissions.RanksChanged = Signal.new() :: Signal.Signal<Player>
--- Fires when the saved list of assignments may have changed.
Permissions.AssignmentsChanged = Signal.new() :: Signal.Signal<>

local rolesById: { [string]: Role } = {}
local grants: Grants.Grants = {}
local highestRole = Settings.Roles[1]
local defaultRole = Settings.Roles[#Settings.Roles]

local assignments: { [string]: Assignment } = {}
--- True once the saved assignments have really been read.
local assignmentsLoaded = false
--- True once the first read has finished, successfully or not.
local assignmentsTried = false
local states: { [Player]: PlayerState } = {}

--- Takes over the roles from Settings.
local function readRoles()
	table.clear(rolesById)
	for _, role in Settings.Roles do
		rolesById[role.Id] = role
	end
	highestRole, defaultRole = Settings.Roles[1], Settings.Roles[#Settings.Roles]
	local problems: { Grants.Problem } = {}
	grants, problems = Grants.Compile(Settings.Roles :: { any })
	for _, problem in problems do
		warn(
			if problem.IsMissing
				then `[Keystone] Role "{problem.Role}" inherits "{problem.Parent}", which does not exist.`
				else `[Keystone] Role "{problem.Role}" inherits itself through "{problem.Parent}". Ignoring that link.`
		)
	end
end
readRoles()

--- Whether a role grants a permission. A role's own rules win over inherited ones, and
--- taking a permission away wins over granting it.
function Permissions.RoleHas(role: Role, permission: string): boolean
	return Grants.Has(grants, role.Id, permission)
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

--- Whether the owner of the group that has the experience may change settings, whatever role they have.
local function isForGroupOwner(): boolean
	return game.CreatorType == Enum.CreatorType.Group and Settings.InGameSettings.Enabled
end

local function usesGroups(): boolean
	if isForGroupOwner() or (Settings.CreatorIsOwner and game.CreatorType == Enum.CreatorType.Group) then
		return true
	end
	for _, role in Settings.Roles do
		if #role.Groups > 0 then
			return true
		end
	end
	return false
end

--- Group ranks by group ID, or nil when they couldn't be loaded. Yields.
local function loadGroupRanks(userId: number): { [number]: number }?
	for attempt = 1, 3 do
		local ok, groups = pcall(function()
			return GroupService:GetGroupsAsync(userId)
		end)
		if ok then
			local ranks: { [number]: number } = {}
			for _, group in groups do
				ranks[group.Id] = group.Rank
			end
			return ranks
		end
		if attempt < 3 then
			task.wait(attempt)
		end
	end
	return nil
end

--- Whether somebody owns a pass, or nil when that couldn't be looked up. Yields.
local function ownsPass(userId: number, passId: number): boolean?
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
	end)
	if ok then
		return owns
	end
	return nil
end

local function currentAssignment(userId: number): Assignment?
	local assignment = assignments[tostring(userId)]
	if assignment and (not assignment.Expires or assignment.Expires > os.time()) then
		return assignment
	end
	return nil
end

--- Works out a role from what is known. Returns it, when it ends, and what else would have to be known to be
--- certain: "ranks" or the ID of a game pass. What isn't known counts as a no. Can also be asked about other roles than
--- the present ones, sorted in the same way.
local function decide(userId: number, facts: Facts, others: { Role }?): (Role, number?, ("ranks" | number)?)
	local roles = others or Settings.Roles
	local highest, default = roles[1], roles[#roles]
	local ranks = facts.Ranks
	local isInStudio = Settings.StudioIsOwner and RunService:IsStudio()
	local missing: any = nil
	if not ranks and userId > 0 and (if isInStudio then isForGroupOwner() else usesGroups()) then
		missing = "ranks"
	end
	if isInStudio then
		return highest, nil, missing
	end
	local known: { [number]: number } = ranks or {}

	if Settings.CreatorIsOwner then
		local isCreator = if game.CreatorType == Enum.CreatorType.Group
			then known[game.CreatorId] == GROUP_OWNER_RANK
			else userId == game.CreatorId and userId > 0
		if isCreator then
			return highest, nil, nil
		end
	end

	local assignment = currentAssignment(userId)
	for _, role in roles do
		if role.Users[userId] or qualifiesByGroup(role, known) then
			return role, nil, missing
		end
		if assignment and assignment.Role == role.Id then
			return role, assignment.Expires, missing
		end
		for _, passId in role.GamePasses do
			if facts.Passes[passId] then
				return role, nil, missing
			elseif facts.Passes[passId] == nil then
				missing = missing or passId
			end
		end
	end
	return default, nil, missing
end

--- Looks up what is needed to decide, and only that. What can't be looked up is taken from what was known before.
--- Returns the facts, and false when a lookup failed, which means that the real role could be higher. Yields.
local function lookUp(userId: number, before: Facts?): (Facts, boolean)
	local facts: Facts = { Passes = {} }
	local isCertain = true
	while true do
		local _, _, missing = decide(userId, facts)
		if not missing then
			return facts, isCertain
		elseif missing == "ranks" then
			local ranks = loadGroupRanks(userId)
			isCertain = isCertain and ranks ~= nil
			facts.Ranks = ranks or (if before then before.Ranks else nil) or {}
		else
			local owns = ownsPass(userId, missing :: number)
			isCertain = isCertain and owns ~= nil
			facts.Passes[missing :: number] = if owns ~= nil
				then owns
				else before ~= nil and before.Passes[missing :: number] == true
		end
	end
end

--- Works out the role of any user, in the server or not. Yields.
--- The third result is false when a lookup failed, meaning the real role could be higher.
function Permissions.ResolveUser(userId: number): (Role, number?, boolean)
	local facts, isCertain = lookUp(userId)
	local role, expires = decide(userId, facts)
	return role, expires, role == highestRole or (isCertain and assignmentsLoaded)
end

--- Takes over what is known about a player. Announces their role if it changed, or in any case.
local function settle(player: Player, facts: Facts, isAlways: boolean?)
	local previous = states[player]
	local role, expires = decide(player.UserId, facts)
	states[player] = { Role = role, Expires = expires, Resolved = true, Facts = facts }
	if expires and not (previous and previous.Expires == expires) then
		-- GetRole notices the end, but someone has to ask for that. os.time only has whole seconds.
		task.delay(math.max(0, expires - os.time()) + 1, function()
			if player.Parent == Players then
				Permissions.GetRole(player)
			end
		end)
	end
	if isAlways or not previous or not previous.Resolved or previous.Role ~= role then
		Permissions.RoleChanged:Fire(player, role)
	end
end

--- Looks a player's role up again and announces it if it changed. Returns false when something couldn't be looked up,
--- in which case what was known before counts, and it is tried again later. Yields.
function Permissions.Refresh(player: Player): boolean
	local previous = states[player]
	local facts, isCertain = lookUp(player.UserId, if previous then previous.Facts else nil)
	if player.Parent ~= Players then
		return false
	end
	if not isCertain or not assignmentsLoaded then
		task.delay(RETRY_SECONDS, function()
			if player.Parent == Players then
				Permissions.Refresh(player)
			end
		end)
	end
	settle(player, facts)
	Permissions.RanksChanged:Fire(player)
	return isCertain
end

--- What says who has a role, apart from ;setrole: Config.luau or the Settings page. For sentences.
function Permissions.GetSource(role: Role): string
	for _, field in { "Users", "Groups", "GamePasses" } do
		local value = Settings.GetLayered().Values[`Roles.{role.Id}.Members.{field}`]
		if value and ((value.All and not value.All.Unused) or (value.Place and not value.Place.Unused)) then
			return "the Settings page"
		end
	end
	return "Config.luau"
end

--- The rank of a player in a group: 0 when they aren't in it, and nil while that isn't known.
function Permissions.GetRank(player: Player, groupId: number): number?
	local state = states[player]
	local ranks = if state then state.Facts.Ranks else nil
	return if ranks then ranks[groupId] or 0 else nil
end

--- A player's role right now. Unknown and expired roles count as the default one.
function Permissions.GetRole(player: Player): Role
	local state = states[player]
	if not state or not state.Resolved then
		return StandIn.GetRole(player) or defaultRole
	end
	if state.Expires and state.Expires <= os.time() then
		states[player] = { Role = defaultRole, Resolved = true, Facts = state.Facts }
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

--- Whether a player may know who has which role. Everyone else only knows their own, and gets answers that don't
--- say why somebody is out of their reach.
function Permissions.CanSeeRoles(player: Player): boolean
	return Permissions.Has(player, "roles.view")
end

--- Whether a player may act on another: always on themselves, otherwise only on lower levels. For a stand-in the
--- person it stands for is themselves.
function Permissions.CanManage(executor: Player, target: Player): boolean
	if executor == target or (StandIn.Is(executor) and executor.UserId == target.UserId) then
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
		if not Permissions.CanSeeRoles(executor) then
			return false, "You can't do that to them."
		end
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
	for permission in Grants.EXPLICIT do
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
		if role and rolesById[role.Id] ~= role then
			-- Somebody deleted it while this waited for the data store.
			refusal = `There is no role {role.Name} any more.`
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

Settings.Follow({ "Roles" }, readRoles)

--- Goes by new roles and permissions for everyone who is here, at once. Only what nobody asked Roblox before, such as
--- about a new game pass, takes a moment.
local function decideAgain(changed: { [string]: boolean })
	local isAboutRoles, isAboutRights = false, false
	for path in changed do
		isAboutRoles = isAboutRoles or string.sub(path, 1, 6) == "Roles."
		isAboutRights = isAboutRights or string.sub(path, 1, 9) == "Commands."
	end
	if not isAboutRoles and not isAboutRights then
		return
	end
	for player, state in table.clone(states) do
		if not state.Resolved or player.Parent ~= Players then
			continue
		end
		settle(player, state.Facts, true)
		local _, _, missing = decide(player.UserId, state.Facts)
		if missing then
			task.delay(math.random() * SPREAD_SECONDS, function()
				if player.Parent == Players then
					Permissions.Refresh(player)
				end
			end)
		end
	end
end

--- Who here would have another role if these were the roles, from the highest to the lowest, as far as that is known
--- without asking Roblox. Doesn't change anything.
function Permissions.Preview(roles: { Role }): { { Player: Player, From: Role, To: Role } }
	local people: { { Player: Player, From: Role, To: Role } } = {}
	for player, state in states do
		if not state.Resolved then
			continue
		end
		local to = decide(player.UserId, state.Facts, roles)
		if to.Id ~= state.Role.Id then
			table.insert(people, { Player = player, From = state.Role, To = to })
		end
	end
	table.sort(people, function(a: any, b: any)
		return a.Player.UserId < b.Player.UserId
	end)
	return people
end

function Permissions.Start()
	-- The message carries nothing on purpose: roles are only ever taken from saved data.
	Bus.On("roles", function()
		if loadAssignments() then
			refreshEveryone()
		end
	end)

	local function onJoin(player: Player)
		states[player] = { Role = defaultRole, Resolved = false, Facts = { Passes = {} } }
		while not (assignmentsTried and Saved.IsSettled()) do
			task.wait(0.1)
		end
		if player.Parent == Players then
			Permissions.Refresh(player)
		end
	end

	Settings.Changed:Connect(decideAgain)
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
