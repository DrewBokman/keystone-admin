--!nocheck
-- Players, joining and leaving, spawning, groups, friends, bans and teams.
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum = Datatypes.Enum
local CFrame = Datatypes.CFrame
local throw = Context.throw
local read, store, fire = Instances.read, Instances.store, Instances.fire

--------------------------------------------------------------------------------- joining and leaving

local nextUserId = 100

--- Makes a user known to name and id lookups without having them join.
function World:addUser(options)
	self.users[options.UserId] = {
		Name = options.Name,
		DisplayName = options.DisplayName or options.Name,
		groups = options.groups or {},
		gamepasses = options.gamepasses or {},
		friends = options.friends or {},
	}
	return self.users[options.UserId]
end

--- Lets a player join. Fires PlayerAdded and spawns a character unless spawn = false.
--- Returns nil when the user is banned, because Roblox would not let them in.
function World:addPlayer(options)
	options = options or {}
	if not options.UserId then
		nextUserId += 1
		options.UserId = nextUserId
	end
	options.Name = options.Name or `Player{options.UserId}`
	for _, other in self.players do
		assert(other.props.UserId ~= options.UserId, `UserId {options.UserId} is already in the game`)
	end
	local user = self:addUser(options)
	if self:activeBan(options.UserId) then
		self:record("info", `{options.Name} is banned and could not join`, self.server)
		return nil
	end

	local service = self:serviceRecord("Players")
	local player = Instances.create(self, "Player")
	local props = player.props
	props.Name = options.Name
	props.DisplayName = user.DisplayName
	props.UserId = options.UserId
	props.AccountAge = options.AccountAge or 365
	props.LocaleId = options.LocaleId or "en-us"
	props.FollowUserId = options.FollowUserId or 0
	props.MembershipType = options.MembershipType or Enum.MembershipType.None
	props.HasVerifiedBadge = options.HasVerifiedBadge or false
	props.CharacterAppearanceId = options.UserId
	player.user = user
	player.joinData = options.joinData or {}
	player.spawnOnJoin = options.spawn ~= false
	player.ping = options.ping

	local side = self:newClientSide(player)
	side.viewport = options.viewport or self.viewport
	local gui = Instances.build(self, "PlayerGui", {}, player)
	gui.privateTo = player
	Instances.build(self, "Backpack", {}, player).privateTo = player
	Instances.build(self, "StarterGear", {}, player).privateTo = player
	Instances.build(self, "PlayerScripts", {}, player, side)
	side.playerGui = gui

	table.insert(self.players, player)
	Instances.setParent(player, service)
	if options.Team then
		player.proxy.Team = options.Team
	else
		self:assignTeam(player)
	end
	fire(service, "PlayerAdded", nil, player.proxy)
	self.scheduler:flush()
	if player.spawnOnJoin and read(service, "CharacterAutoLoads") and player.parent then
		self:loadCharacter(player)
		self.scheduler:flush()
	end
	return player.proxy
end

--- Sets what GetNetworkPing gives for a player, in seconds.
function World:setPing(player, seconds)
	Instances.record(player).ping = seconds
	return self
end

--- Lets a player leave, whether by choice, kick or crash.
function World:removePlayer(proxy)
	local player = Instances.record(proxy)
	local index = table.find(self.players, player)
	if not index then
		return self
	end
	local service = self:serviceRecord("Players")
	fire(service, "PlayerRemoving", nil, proxy, Enum.PlayerExitReason.Unknown)
	self.scheduler:flush()
	table.remove(self.players, index)
	local side = self:clientOf(player)
	if side then
		self:closeClientSide(side)
	end
	self:removeCharacter(player)
	Instances.destroy(player)
	self.scheduler:flush()
	return self
end

--- Records a kick and removes the player at the end of the frame.
function World:kickPlayer(player, message)
	if player.kicked or not player.parent then
		return
	end
	-- The engine drops messages above 500 bytes and shows its default one.
	player.kicked = if message and #message <= 500 then message else ""
	table.insert(self.kicks, {
		Name = player.props.Name,
		UserId = player.props.UserId,
		message = player.kicked,
	})
	self.scheduler:delay(self.server, 0, function()
		self:removePlayer(player.proxy)
	end)
end

--------------------------------------------------------------------------------------------- spawning

function World:playerOfCharacter(character)
	if character then
		for _, player in self.players do
			if player.props.Character == character.proxy then
				return player.proxy
			end
		end
	end
	return nil
end

local function spawnPoint(world, player)
	local spawns = {}
	Instances.descend(world:serviceRecord("Workspace"), function(child)
		if child.class.name == "SpawnLocation" and read(child, "Enabled") then
			if read(child, "Neutral") ~= false or read(child, "TeamColor") == read(player, "TeamColor") then
				table.insert(spawns, child)
			end
		end
	end)
	world.spawnCount = (world.spawnCount or 0) + 1
	local spawn = spawns[(world.spawnCount - 1) % math.max(1, #spawns) + 1]
	if not spawn then
		return CFrame.new(0, 100, 0)
	end
	-- Next to each other, so that characters do not share a position.
	local slot = world.spawnCount % 5 - 2
	return read(spawn, "CFrame") * CFrame.new(slot * 2.2, 3.5, 0)
end

local function resetGui(world, player)
	local gui = Instances.childOfClass(player, "PlayerGui")
	if player.spawned then
		for _, child in table.clone(gui.children) do
			-- Applies to interfaces that client scripts created as well.
			if child.class.members.ResetOnSpawn and read(child, "ResetOnSpawn", child.side) then
				Instances.destroy(child)
			end
		end
	end
	if not read(world:serviceRecord("Players"), "CharacterAutoLoads") and not player.spawned then
		return
	end
	for _, child in world:serviceRecord("StarterGui").children do
		local resets = child.class.members.ResetOnSpawn and read(child, "ResetOnSpawn")
		if resets or not player.spawned then
			local copy = Instances.clone(child, nil)
			if copy then
				Instances.setParent(copy, gui)
			end
		end
	end
end

--- Takes the character away. It is destroyed once the CharacterRemoving handlers have seen it.
function World:removeCharacter(player)
	local character = Instances.record(read(player, "Character"))
	if character then
		Instances.set(player, "Character", nil)
		self.scheduler:enqueue(self.server, function()
			Instances.destroy(character)
		end, nil, "removing a character")
	end
end

--- Gives the player a new character. The old one goes away.
function World:loadCharacter(player, description)
	if not player.parent then
		throw("LoadCharacter can only be called when Player is in the world")
	end
	self:removeCharacter(player)
	local backpack = Instances.childOfClass(player, "Backpack")
	if backpack then
		Instances.destroy(backpack)
	end
	backpack = Instances.build(self, "Backpack", {}, player)
	backpack.privateTo = player
	for _, source in { self:serviceRecord("StarterPack"), Instances.childOfClass(player, "StarterGear") } do
		for _, tool in source.children do
			local copy = Instances.clone(tool, nil)
			if copy then
				Instances.setParent(copy, backpack)
			end
		end
	end
	resetGui(self, player)

	local character = self:buildCharacter(player.props.Name, spawnPoint(self, player), description)
	-- Characters of players cannot be cloned unless a script allows it.
	character.props.Archivable = false
	local humanoid = Instances.childOfClass(character, "Humanoid")
	humanoid.props.DisplayName = read(player, "DisplayName")
	local starter = self:serviceRecord("StarterPlayer")
	humanoid.props.WalkSpeed = read(starter, "CharacterWalkSpeed")
	humanoid.props.JumpPower = read(starter, "CharacterJumpPower")
	humanoid.props.JumpHeight = read(starter, "CharacterJumpHeight")
	humanoid.props.UseJumpPower = read(starter, "CharacterUseJumpPower")
	player.spawned = true
	Instances.setParent(character, self:serviceRecord("Workspace"))
	Instances.set(player, "Character", character.proxy)
	player.appearanceLoaded = true
	fire(player, "CharacterAppearanceLoaded", nil, character.proxy)
	return character
end

--- Called when a humanoid dies: brings the player back after the respawn time.
function World:characterDied(character)
	local player = self:playerOfCharacter(character)
	local service = self:serviceRecord("Players")
	if not player or not read(service, "CharacterAutoLoads") then
		return
	end
	local record = Instances.record(player)
	self.scheduler:delay(self.server, read(service, "RespawnTime"), function()
		if record.parent and read(record, "Character") == character.proxy then
			self:loadCharacter(record)
		end
	end)
end

local function loadCharacter(record, world, description)
	if not Instances.isServerView(Context.side) then
		throw("LoadCharacter can only be called by the backend server")
	end
	world:async("Player.LoadCharacterAsync")
	world:loadCharacter(record, if description then Instances.record(description) else nil)
end

---------------------------------------------------------------------------------------------- Player

local function rankIn(record, world, groupId)
	world:async("Player.GetRankInGroupAsync")
	return record.user.groups[groupId] or 0
end
local function inGroup(record, world, groupId)
	world:async("Player.IsInGroupAsync")
	return (record.user.groups[groupId] or 0) > 0
end
local function roleIn(record, world, groupId)
	world:async("Player.GetRoleInGroupAsync")
	local rank = record.user.groups[groupId]
	return if rank then world:roleName(groupId, rank) else "Guest"
end
local function isFriend(record, world, userId)
	world:async("Player.IsFriendsWithAsync")
	return table.find(record.user.friends, userId) ~= nil
end
local function friendsOnline(record, world)
	world:async("Player.GetFriendsOnlineAsync")
	local list = {}
	for _, id in record.user.friends do
		local user = world.users[id]
		if user then
			table.insert(
				list,
				{ VisitorId = id, UserName = user.Name, DisplayName = user.DisplayName, IsOnline = true }
			)
		end
	end
	return list
end

--- The parts a script added as replication focuses for a player. Destroyed ones don't count.
function World:replicationFocuses(player)
	local list = {}
	for _, part in Instances.record(player).focuses or {} do
		if self:inGame(Instances.record(part)) then
			table.insert(list, part)
		end
	end
	return list
end

Instances.define("methods", "Player", {
	Kick = function(record, world, message)
		local side = Context.side
		if side.kind == "client" and side.player ~= record then
			throw("Cannot kick a non-local Player from a LocalScript")
		end
		world:kickPlayer(record, message)
	end,
	LoadCharacter = loadCharacter,
	LoadCharacterAsync = loadCharacter,
	LoadCharacterWithHumanoidDescription = loadCharacter,
	LoadCharacterWithHumanoidDescriptionAsync = loadCharacter,
	GetRankInGroup = rankIn,
	GetRankInGroupAsync = rankIn,
	IsInGroup = inGroup,
	IsInGroupAsync = inGroup,
	GetRoleInGroup = roleIn,
	GetRoleInGroupAsync = roleIn,
	IsFriendsWith = isFriend,
	IsFriendsWithAsync = isFriend,
	isFriendsWith = isFriend,
	GetFriendsOnline = friendsOnline,
	GetFriendsOnlineAsync = friendsOnline,
	GetJoinData = function(record)
		return table.clone(record.joinData)
	end,
	GetNetworkPing = function(record, world)
		return record.ping or world.options.ping or 0.05
	end,
	HasAppearanceLoaded = function(record)
		return record.appearanceLoaded == true
	end,
	IsVerified = function(record)
		return read(record, "HasVerifiedBadge")
	end,
	DistanceFromCharacter = function(record, _, point)
		local character = Instances.record(read(record, "Character"))
		local head = character and Instances.childNamed(character, "Head")
		return if head then (read(head, "CFrame").Position - point).Magnitude else 0
	end,
	ClearCharacterAppearance = function(record)
		local character = Instances.record(read(record, "Character"))
		for _, child in if character then table.clone(character.children) else {} do
			if
				child.class.name == "Accessory"
				or child.class.name == "Shirt"
				or child.class.name == "Pants"
				or child.class.name == "BodyColors"
			then
				Instances.destroy(child)
			end
		end
	end,
	GetMouse = function(record, world)
		local side = Context.side
		if side.kind ~= "client" or side.player ~= record then
			throw("GetMouse can only be called on the LocalPlayer from a LocalScript")
		end
		return world:mouseOf(side)
	end,
	AddReplicationFocus = function(record, world, part)
		if not Instances.isServerView(Context.side) then
			throw("AddReplicationFocus can only be called from the server")
		elseif not world:inGame(Instances.record(part)) then
			throw("AddReplicationFocus: the part is not in the Workspace")
		end
		record.focuses = record.focuses or {}
		if not table.find(record.focuses, part) then
			table.insert(record.focuses, part)
		end
	end,
	RemoveReplicationFocus = function(record, _, part)
		local index = table.find(record.focuses or {}, part)
		if not index or Instances.record(part).destroyed then
			throw("RemoveReplicationFocus: the part is not a replication focus")
		end
		table.remove(record.focuses, index)
	end,
	RequestStreamAroundAsync = function(_, world)
		world:async("Player.RequestStreamAroundAsync")
	end,
	Move = function(record, _, direction)
		local character = Instances.record(read(record, "Character"))
		local humanoid = character and Instances.childOfClass(character, "Humanoid")
		if humanoid then
			humanoid.proxy:Move(direction)
		end
	end,
})
Instances.define("changed", "Player", {
	Character = function(record, value, old)
		if old then
			fire(record, "CharacterRemoving", nil, old)
		end
		if value then
			fire(record, "CharacterAdded", nil, value)
		end
	end,
})
Instances.define("setters", "Player", {
	Team = function(record, value, world)
		world:setTeam(record, value)
	end,
	TeamColor = function(record, value, world)
		for _, team in world:serviceRecord("Teams").children do
			if team.class.name == "Team" and read(team, "TeamColor") == value then
				world:setTeam(record, team.proxy)
				return
			end
		end
		world:setTeam(record, nil)
		store(record, "TeamColor", value)
	end,
	Neutral = function(record, value, world)
		if value then
			world:setTeam(record, nil)
		else
			store(record, "Neutral", false)
		end
	end,
})
Instances.define("getters", "Player", {
	TeamColor = function(record)
		local team = Instances.record(read(record, "Team"))
		return if team
			then read(team, "TeamColor")
			else read(record, "TeamColor") or Datatypes.BrickColor.White()
	end,
	userId = function(record)
		return record.props.UserId
	end,
	GameplayPaused = function()
		return false
	end,
})
Instances.fires([[
	Player.CharacterAdded Player.CharacterRemoving Player.CharacterAppearanceLoaded Player.Chatted
	Player.OnTeleport Players.PlayerAdded Players.PlayerRemoving Player.Idled
]])

-- A player that scripts destroy leaves the game.
Instances.methods.Player.Destroy = function(record, world)
	world:kickPlayer(record, "")
end
Instances.methods.Player.Remove = Instances.methods.Player.Destroy

---------------------------------------------------------------------------------------------- Players

local function getPlayers(_, world)
	local list = {}
	for index, player in world.players do
		list[index] = player.proxy
	end
	return list
end

local function nameOf(_, world, userId)
	world:async("Players.GetNameFromUserIdAsync")
	local user = world.users[userId]
	if not user then
		throw(`Players:GetNameFromUserIdAsync() failed: Unknown user ({userId})`)
	end
	return user.Name
end
local function idOf(_, world, name)
	world:async("Players.GetUserIdFromNameAsync")
	for id, user in world.users do
		if user.Name:lower() == name:lower() then
			return id
		end
	end
	return throw("Players:GetUserIdFromNameAsync() failed: Unknown user")
end

local function descriptionOf(world, userId)
	if not world.users[userId] then
		throw("Unable to get humanoid description: the user does not exist")
	end
	local record = Instances.create(world, "HumanoidDescription")
	-- Different for every user, so that tests can tell outfits apart.
	record.props.Shirt = userId * 10 + 1
	record.props.Pants = userId * 10 + 2
	record.props.Face = userId * 10 + 3
	return record
end
local function descriptionFromUser(_, world, userId)
	world:async("Players.GetHumanoidDescriptionFromUserIdAsync")
	return descriptionOf(world, userId).proxy
end
local function modelFromDescription(_, world, description, rigType)
	world:async("Players.CreateHumanoidModelFromDescriptionAsync")
	-- Whoever asks for fifteen parts gets them, also where a test gives everybody six.
	local build = if rigType == Enum.HumanoidRigType.R15 then World.buildCharacter else world.buildCharacter
	return build(world, "Model", CFrame.identity, Instances.record(description)).proxy
end
local function modelFromUser(_, world, userId)
	world:async("Players.CreateHumanoidModelFromUserIdAsync")
	return world:buildCharacter("Model", CFrame.identity, descriptionOf(world, userId)).proxy
end

--- Checks a ban config the way the engine does: unknown shapes raise.
local function checkConfig(world, method, config, fields)
	if not Instances.isServerView(Context.side) then
		throw(`{method} can only be called from the server`)
	elseif not read(world:serviceRecord("Players"), "BanningEnabled") then
		throw(`{method} failed: banning is not enabled (Players.BanningEnabled)`)
	end
	for key, value in config do
		if not fields[key] then
			throw(`{method}: unknown config field {key}`)
		elseif typeof(value) ~= fields[key] then
			throw(`{method}: {key} must be a {fields[key]}, got {typeof(value)}`)
		end
	end
	local ids = config.UserIds
	if type(ids) ~= "table" or #ids == 0 or #ids > 50 then
		throw(`{method}: UserIds must be an array with 1 to 50 user ids`)
	end
	for _, id in ids do
		if type(id) ~= "number" or id ~= math.floor(id) or id == 0 then
			throw(`{method}: UserIds must only contain user ids`)
		end
	end
end

--- The ban that keeps a user out right now, if any.
function World:activeBan(userId)
	local history = self.bans[userId]
	local latest = history and history[1]
	if not latest or not latest.Ban then
		return nil
	end
	local ends = if latest.Duration < 0 then math.huge else latest.started + latest.Duration
	return if self.epoch + self.scheduler.now < ends then latest else nil
end

local function addHistory(world, userId, config, entry)
	world.bans[userId] = world.bans[userId] or {}
	-- Entries for the whole experience carry no place.
	entry.PlaceId = if config.ApplyToUniverse == false then world.gameRecord.props.PlaceId else -1
	entry.started = world.epoch + world.scheduler.now
	entry.StartTime = Datatypes.newDateTime(function()
		return entry.started
	end)
		.now()
		:ToIsoDate()
	table.insert(world.bans[userId], 1, entry)
end

Instances.define("methods", "Players", {
	GetPlayers = getPlayers,
	getPlayers = getPlayers,
	players = getPlayers,
	GetPlayerByUserId = function(_, world, userId)
		for _, player in world.players do
			if player.props.UserId == userId then
				return player.proxy
			end
		end
		return nil
	end,
	GetPlayerFromCharacter = function(_, world, character)
		return world:playerOfCharacter(Instances.record(character))
	end,
	GetNameFromUserIdAsync = nameOf,
	GetUserIdFromNameAsync = idOf,
	GetUserThumbnailAsync = function(_, world, userId, thumbnailType, thumbnailSize)
		world:async("Players.GetUserThumbnailAsync")
		local kind = ({ HeadShot = "AvatarHeadShot", AvatarBust = "AvatarBust", AvatarThumbnail = "Avatar" })[thumbnailType.Name]
		local size = thumbnailSize.Name:match("%d+")
		return `rbxthumb://type={kind}&id={userId}&w={size}&h={size}`, true
	end,
	GetHumanoidDescriptionFromUserId = descriptionFromUser,
	GetHumanoidDescriptionFromUserIdAsync = descriptionFromUser,
	CreateHumanoidModelFromDescription = modelFromDescription,
	CreateHumanoidModelFromDescriptionAsync = modelFromDescription,
	CreateHumanoidModelFromUserId = modelFromUser,
	CreateHumanoidModelFromUserIdAsync = modelFromUser,
	GetFriendsAsync = function(_, world, userId)
		world:async("Players.GetFriendsAsync")
		local list = {}
		for _, id in (world.users[userId] or { friends = {} }).friends do
			local user = world.users[id] or { Name = `User{id}`, DisplayName = `User{id}` }
			table.insert(list, { Id = id, Username = user.Name, DisplayName = user.DisplayName })
		end
		return world:pages("FriendPages", list, 50)
	end,
	BanAsync = function(_, world, config)
		checkConfig(world, "Players:BanAsync", config, {
			UserIds = "table",
			Duration = "number",
			DisplayReason = "string",
			PrivateReason = "string",
			ExcludeAltAccounts = "boolean",
			ApplyToUniverse = "boolean",
		})
		if type(config.Duration) ~= "number" or config.Duration == 0 or config.Duration < -1 then
			throw("Players:BanAsync: Duration must be -1 or a positive number of seconds")
		elseif config.Duration ~= math.floor(config.Duration) then
			throw("Players:BanAsync: Duration must be an integer")
		elseif type(config.DisplayReason) ~= "string" or #config.DisplayReason > 400 then
			throw("Players:BanAsync: DisplayReason must be a string of at most 400 characters")
		elseif type(config.PrivateReason) ~= "string" or #config.PrivateReason > 1000 then
			throw("Players:BanAsync: PrivateReason must be a string of at most 1000 characters")
		end
		world:async("Players.BanAsync")
		for _, userId in config.UserIds do
			addHistory(world, userId, config, {
				Ban = true,
				Duration = config.Duration,
				DisplayReason = config.DisplayReason,
				PrivateReason = config.PrivateReason,
			})
			for _, player in table.clone(world.players) do
				if player.props.UserId == userId then
					world:kickPlayer(player, config.DisplayReason)
				end
			end
		end
	end,
	UnbanAsync = function(_, world, config)
		checkConfig(world, "Players:UnbanAsync", config, { UserIds = "table", ApplyToUniverse = "boolean" })
		world:async("Players.UnbanAsync")
		for _, userId in config.UserIds do
			addHistory(
				world,
				userId,
				config,
				{ Ban = false, Duration = -1, DisplayReason = "", PrivateReason = "" }
			)
		end
	end,
	GetBanHistoryAsync = function(_, world, userId)
		world:async("Players.GetBanHistoryAsync")
		local list = {}
		for index, entry in world.bans[userId] or {} do
			list[index] = {
				Ban = entry.Ban,
				Duration = entry.Duration,
				DisplayReason = entry.DisplayReason,
				PrivateReason = entry.PrivateReason,
				PlaceId = entry.PlaceId,
				StartTime = entry.StartTime,
			}
		end
		return world:pages("BanHistoryPages", list, 20)
	end,
})
Instances.define("getters", "Players", {
	LocalPlayer = function()
		local side = Context.side
		return if side.player then side.player.proxy else nil
	end,
	localPlayer = function()
		local side = Context.side
		return if side.player then side.player.proxy else nil
	end,
	NumPlayers = function(_, world)
		return #world.players
	end,
	MaxPlayers = function(_, world)
		return world.options.maxPlayers or 30
	end,
	PreferredPlayers = function(_, world)
		return world.options.maxPlayers or 30
	end,
})

----------------------------------------------------------------------------------------------- Teams

function World:setTeam(player, team)
	local old = read(player, "Team")
	if old == team then
		return
	end
	store(player, "Team", team)
	store(player, "Neutral", team == nil)
	if team then
		store(player, "TeamColor", read(Instances.record(team), "TeamColor"))
	end
	if old then
		fire(Instances.record(old), "PlayerRemoved", nil, player.proxy)
	end
	if team then
		fire(Instances.record(team), "PlayerAdded", nil, player.proxy)
	end
end

--- Puts a joining player on the smallest team that takes players automatically.
function World:assignTeam(player)
	local best, bestCount
	for _, team in self:serviceRecord("Teams").children do
		if team.class.name == "Team" and read(team, "AutoAssignable") then
			local count = #team.proxy:GetPlayers()
			if not best or count < bestCount then
				best, bestCount = team, count
			end
		end
	end
	if best then
		self:setTeam(player, best.proxy)
	end
end

local function getTeams(record)
	local list = {}
	for _, child in record.children do
		if child.class.name == "Team" then
			table.insert(list, child.proxy)
		end
	end
	return list
end
Instances.define("methods", "Teams", { GetTeams = getTeams })
Instances.define("methods", "Team", {
	GetPlayers = function(record, world)
		local list = {}
		for _, player in world.players do
			if read(player, "Team") == record.proxy then
				table.insert(list, player.proxy)
			end
		end
		return list
	end,
})
Instances.fires("Team.PlayerAdded Team.PlayerRemoved")

---------------------------------------------------------------------------------------------- groups

function World:roleName(groupId, rank)
	local info = self.groups[groupId]
	if info and info.Roles then
		for _, role in info.Roles do
			if role.Rank == rank then
				return role.Name
			end
		end
	end
	return if rank == 255 then "Owner" else `Rank {rank}`
end

Instances.define("methods", "GroupService", {
	GetGroupsAsync = function(_, world, userId)
		world:async("GroupService.GetGroupsAsync")
		local list = {}
		for id, rank in (world.users[userId] or { groups = {} }).groups do
			table.insert(list, {
				Id = id,
				Name = (world.groups[id] or {}).Name or `Group {id}`,
				EmblemId = 0,
				EmblemUrl = "",
				Rank = rank,
				Role = world:roleName(id, rank),
				IsPrimary = false,
				IsInClan = false,
			})
		end
		table.sort(list, function(a, b)
			return a.Id < b.Id
		end)
		return list
	end,
	GetGroupInfoAsync = function(_, world, groupId)
		world:async("GroupService.GetGroupInfoAsync")
		local info = world.groups[groupId]
		if not info then
			throw("HTTP 400 (Bad Request)")
		end
		return {
			Id = groupId,
			Name = info.Name or `Group {groupId}`,
			Owner = info.Owner or { Id = 1, Name = "Owner" },
			EmblemUrl = "",
			Description = info.Description or "",
			Roles = info.Roles or {},
		}
	end,
})

World.extend({
	setup = function(world)
		local options = world.options
		world.players = {}
		-- Everyone name and id lookups can find: userId -> { Name, DisplayName, groups, gamepasses, friends }.
		world.users = {}
		-- groupId -> { Name, Owner = { Id, Name }, Description, Roles = { { Rank, Name } } }
		world.groups = options.groups or {}
		-- Ban history by user id, newest first. Share it between worlds of the same experience.
		world.bans = options.bans or {}
		-- Every kick: { Name, UserId, message }.
		world.kicks = {}
		for _, user in options.users or {} do
			world:addUser(user)
		end
		local creator = options.creatorId or 1
		world.users[creator] = world.users[creator]
			or { Name = "Creator", DisplayName = "Creator", groups = {}, gamepasses = {}, friends = {} }
		world:serviceRecord("Players").props.BanningEnabled = true
	end,
})

return nil
