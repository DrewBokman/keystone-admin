--!strict
--[[
	Warnings, mutes, bans, jails and the server lock.

	This module carries out decisions. Whether someone may make them is up to the commands,
	which only pass on targets below the caller and text that went through the filter.

	What is saved:
		user/<id>  the warnings, mute and latest ban of one person
		bans       a list of recent bans for the panel. Roblox enforces bans, this only shows them.

	Other servers are told to read a document again. They never act on what a message says.
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Bus = require(Server.Bus)
local Characters = require(Server.Characters)
local Duration = require(Server.Parent.Shared.Duration)
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Settings = require(Server.Settings)
local Store = require(Server.Store)

local BANS_KEY = "bans"
--- Limits that keep both documents far below the 4 MB a DataStore key can hold.
local MAX_WARNINGS = 50
local MAX_LISTED_BANS = 2000
local LISTED_REASON_BYTES = 200
--- How long the ban list is reused before it is read again.
local BANS_CACHE_SECONDS = 60
--- Wait before trying again to find out whether someone who joined is muted.
local RETRY_SECONDS = 30

--- Limits set by Roblox. Longer kick messages are thrown away, longer ban reasons are an error.
local KICK_MESSAGE_BYTES = 500
local BAN_DISPLAY_BYTES = 400
local BAN_PRIVATE_BYTES = 1000

--- Cells are built high above the map, so nobody else can get stuck inside one.
local CELL_HEIGHT = 3000
local CELL_SPACING = 40
local CELL_SIZE = Vector3.new(12, 10, 12)
local WALL_THICKNESS = 1

export type Warning = { Number: number, Reason: string, By: number, ByName: string, At: number }
export type Mute = {
	Reason: string?,
	By: number,
	ByName: string,
	At: number,
	--- Unix time. Missing when it is permanent.
	Expires: number?,
}
export type Ban = {
	UserId: number,
	Name: string,
	Reason: string?,
	By: number,
	ByName: string,
	At: number,
	Expires: number?,
}
--- The saved document of one person.
export type Record = { Warnings: { Warning }, Mute: Mute?, Ban: Ban? }

--- Saved is false while a mute only exists in this server.
type ActiveMute = { Mute: Mute, Saved: boolean }
type Jail = { Slot: number, Cell: Folder?, ReturnTo: CFrame? }

local Moderation = {}

--- Current mutes by user ID. Kept after someone leaves, so that rejoining changes nothing even
--- when the mute could not be saved.
local mutes: { [number]: ActiveMute } = {}
--- Chat sources this module silenced. Others may have been silenced by the experience itself,
--- and those must stay that way after an unmute.
local silencedSources: { [TextSource]: boolean } = setmetatable({}, { __mode = "k" }) :: any
--- What the access settings of silenced microphones were before.
local silencedVoices: { [AudioDeviceInput]: { Type: Enum.AccessModifierType, Users: { any } } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any

--- By user ID, so that leaving and coming back doesn't end it.
local jails: { [number]: Jail } = {}
local lockedTo: Permissions.Role? = nil
local joinTimes: { [Player]: number } = {}

local cachedBans: { Ban }? = nil
local cachedBansAt = 0
--- Goes up whenever the list may have changed, so that an older read is not kept.
local bansRevision = 0

local function userKey(userId: number): string
	return `user/{userId}`
end

local function isActive(entry: { Expires: number? }?): boolean
	return entry ~= nil and (entry.Expires == nil or entry.Expires > os.time())
end

local function expiryAfter(seconds: number): number?
	return if seconds == Duration.PERMANENT then nil else os.time() + math.ceil(seconds)
end

--- "for 2 hours" or "permanently".
local function remaining(expires: number?): string
	return if expires then `for {Duration.Format(expires - os.time())}` else "permanently"
end

--- Shortens text to a number of bytes without cutting a character in half.
local function truncate(text: string, maxBytes: number): string
	if #text <= maxBytes then
		return text
	end
	local last = maxBytes - 3
	-- Bytes 128 to 191 continue a character that started earlier.
	while last > 0 and string.match(string.sub(text, last + 1, last + 1), "[\128-\191]") do
		last -= 1
	end
	return string.sub(text, 1, last) .. "..."
end

local function readRecord(saved: any): Record
	local record = if type(saved) == "table" then saved else {}
	if type(record.Warnings) ~= "table" then
		record.Warnings = {}
	end
	return record
end

--- Tells other servers that a person's document changed.
local function announceUser(userId: number)
	task.spawn(Bus.Send, "user", { UserId = userId })
end

--- What is saved about someone. The first result is false when it could not be read. Yields.
function Moderation.GetRecord(userId: number): (boolean, Record)
	local ok, saved = Store.Get(userKey(userId))
	return ok, readRecord(if ok then saved else nil)
end

--- When someone joined this server, in Unix time.
function Moderation.GetJoinTime(player: Player): number?
	return joinTimes[player]
end

--- Removes someone from this server. Returns false if they had already left.
function Moderation.Kick(player: Player, headline: string, reason: string?): boolean
	if player.Parent ~= Players then
		return false
	end
	local message = if reason then `{headline}\n\nReason: {reason}` else headline
	player:Kick(truncate(message, KICK_MESSAGE_BYTES))
	return true
end

-- Warnings

--- Saves a warning and shows it to the player. Returns how many they have now, or nil when it
--- could not be saved, in which case they are not told either. Yields.
function Moderation.Warn(executor: Player, player: Player, reason: string): number?
	local by, byName = executor.UserId, executor.Name
	local ok, saved = Store.Update(userKey(player.UserId), function(current)
		local record = readRecord(current)
		local last = record.Warnings[#record.Warnings]
		table.insert(record.Warnings, {
			Number = if last then last.Number + 1 else 1,
			Reason = reason,
			By = by,
			ByName = byName,
			At = os.time(),
		})
		while #record.Warnings > MAX_WARNINGS do
			table.remove(record.Warnings, 1)
		end
		return record
	end)
	if not ok then
		return nil
	end

	Network.Announce({ player }, { Title = "You have been warned", Text = reason, Duration = 10 })
	return #readRecord(saved).Warnings
end

--- Removes a warning by its number, or the latest one. Returns whether the document could be
--- changed, and the warning that was removed if there was one. Yields.
function Moderation.Unwarn(userId: number, number: number?): (boolean, Warning?)
	local removed: Warning? = nil
	local ok = Store.Update(userKey(userId), function(current)
		removed = nil
		local record = readRecord(current)
		for index = #record.Warnings, 1, -1 do
			if not number or record.Warnings[index].Number == number then
				removed = table.remove(record.Warnings, index)
				return record
			end
		end
		return nil
	end)
	return ok, if ok then removed else nil
end

-- Mutes

local function silenceSource(source: TextSource)
	if mutes[source.UserId] and source.CanSend then
		silencedSources[source] = true
		source.CanSend = false
	end
end

--- Stops everyone from hearing a microphone. This goes through the access list instead of Muted,
--- because the player's own device can change Muted back.
local function silenceVoice(input: AudioDeviceInput)
	if not silencedVoices[input] then
		silencedVoices[input] = { Type = input.AccessType, Users = input:GetUserIdAccessList() }
	end
	input:SetUserIdAccessList({})
	input.AccessType = Enum.AccessModifierType.Allow
end

local function silence(player: Player)
	for _, descendant in TextChatService:GetDescendants() do
		if descendant:IsA("TextSource") and descendant.UserId == player.UserId then
			silenceSource(descendant)
		end
	end
	for _, child in player:GetChildren() do
		if child:IsA("AudioDeviceInput") then
			silenceVoice(child)
		end
	end
end

local function unsilence(player: Player)
	for source in silencedSources do
		if source.UserId == player.UserId then
			silencedSources[source] = nil
			source.CanSend = true
		end
	end
	for _, child in player:GetChildren() do
		if child:IsA("AudioDeviceInput") then
			local before = silencedVoices[child]
			if before then
				silencedVoices[child] = nil
				child:SetUserIdAccessList(before.Users)
				child.AccessType = before.Type
			end
		end
	end
end

local function tellMuted(player: Player, mute: Mute)
	local reason = if mute.Reason then ` Reason: {mute.Reason}` else ""
	Network.Toast(player, `You are muted {remaining(mute.Expires)}.{reason}`, "warning")
end

--- Forgets a mute in this server and lets the player talk again.
local function endMute(userId: number)
	mutes[userId] = nil
	local player = Players:GetPlayerByUserId(userId)
	if player then
		unsilence(player)
		Network.Toast(player, "You are no longer muted.", "info")
	end
end

--- Whether a player is muted. Commands that show typed text to others should check this too.
function Moderation.IsMuted(player: Player): boolean
	local active = mutes[player.UserId]
	return active ~= nil and isActive(active.Mute)
end

--- The mute of someone in this server, or of someone who left it.
function Moderation.GetMute(userId: number): Mute?
	local active = mutes[userId]
	return if active and isActive(active.Mute) then active.Mute else nil
end

--- Mutes a player right away and saves it, so that it holds in every server. Returns false when
--- it could not be saved and only applies here. Yields.
function Moderation.Mute(executor: Player, player: Player, reason: string?, seconds: number): boolean
	local userId = player.UserId
	local mute: Mute = {
		Reason = reason,
		By = executor.UserId,
		ByName = executor.Name,
		At = os.time(),
		Expires = expiryAfter(seconds),
	}
	local active: ActiveMute = { Mute = mute, Saved = false }
	mutes[userId] = active
	silence(player)
	tellMuted(player, mute)

	local ok = Store.Update(userKey(userId), function(current)
		-- Saving can take several attempts. By then someone may have muted or unmuted them again.
		if mutes[userId] ~= active then
			return nil
		end
		local record = readRecord(current)
		record.Mute = mute
		return record
	end)
	active.Saved = ok
	if player.Parent ~= Players then
		-- They may have reached another server before this was saved.
		announceUser(userId)
	end
	return ok
end

--- Unmutes someone who may be offline. Returns whether they were muted, and whether that could
--- be saved. Yields.
function Moderation.Unmute(userId: number): (boolean, boolean)
	local wasMuted = Moderation.GetMute(userId) ~= nil
	if mutes[userId] then
		endMute(userId)
	end
	local ok = Store.Update(userKey(userId), function(current)
		local record = readRecord(current)
		if not record.Mute or mutes[userId] then
			return nil
		end
		wasMuted = wasMuted or isActive(record.Mute)
		record.Mute = nil
		return record
	end)
	if ok then
		announceUser(userId)
	end
	return wasMuted, ok
end

--- Applies the saved mute of a player, retrying until it could be read. Yields.
local function syncMute(player: Player)
	local userId = player.UserId
	while player.Parent == Players do
		local before = mutes[userId]
		local ok, record = Moderation.GetRecord(userId)
		if not ok then
			task.wait(RETRY_SECONDS)
			continue
		end
		if mutes[userId] ~= before then
			-- Changed here while reading, so what was read may be older than that.
			continue
		end
		if player.Parent ~= Players or (before and not before.Saved) then
			return
		end

		local saved = if isActive(record.Mute) then record.Mute else nil
		if saved then
			local isNew = not before or before.Mute.At ~= saved.At or before.Mute.By ~= saved.By
			mutes[userId] = { Mute = saved, Saved = true }
			silence(player)
			if isNew then
				tellMuted(player, saved)
			end
		elseif before then
			endMute(userId)
		end
		return
	end
end

-- Bans

--- Bans someone from the whole experience, in the server or not. Returns whether Roblox accepted
--- it, and whether it could also be saved for the ban list. Yields.
function Moderation.Ban(
	executor: Player,
	user: { UserId: number, Name: string },
	reason: string?,
	seconds: number
): (boolean, boolean)
	local ban: Ban = {
		UserId = user.UserId,
		Name = user.Name,
		Reason = reason,
		By = executor.UserId,
		ByName = executor.Name,
		At = os.time(),
		Expires = expiryAfter(seconds),
	}
	local accepted, problem = pcall(function()
		Players:BanAsync({
			UserIds = { user.UserId },
			ApplyToUniverse = true,
			Duration = if seconds == Duration.PERMANENT then -1 else math.ceil(seconds),
			DisplayReason = truncate(reason or "You were banned by a moderator.", BAN_DISPLAY_BYTES),
			PrivateReason = truncate(
				`By {ban.ByName} ({ban.By}). {reason or "No reason given."}`,
				BAN_PRIVATE_BYTES
			),
			ExcludeAltAccounts = not Settings.Moderation.BanAltAccounts,
		})
	end)
	if not accepted then
		warn(`[Keystone] Roblox refused to ban {user.UserId}: {problem}`)
		return false, false
	end

	local savedUser = Store.Update(userKey(user.UserId), function(current)
		local record = readRecord(current)
		record.Ban = ban
		return record
	end)
	local savedList = Store.Update(BANS_KEY, function(current)
		local list: { [string]: Ban } = if type(current) == "table" then current else {}
		local listed = table.clone(ban)
		listed.Reason = if reason then truncate(reason, LISTED_REASON_BYTES) else nil
		list[tostring(user.UserId)] = listed

		local order = {}
		for key, entry in list do
			if isActive(entry) then
				table.insert(order, key)
			else
				list[key] = nil
			end
		end
		if #order > MAX_LISTED_BANS then
			table.sort(order, function(a, b)
				return list[a].At < list[b].At
			end)
			for index = 1, #order - MAX_LISTED_BANS do
				list[order[index]] = nil
			end
		end
		return list
	end)
	bansRevision += 1
	cachedBans = nil
	task.spawn(Bus.Send, "bans")
	return true, savedUser and savedList
end

--- Lifts a ban. Returns whether Roblox accepted it, and whether it could also be saved for the
--- ban list. Yields.
function Moderation.Unban(executor: Player, userId: number): (boolean, boolean)
	local accepted, problem = pcall(function()
		Players:UnbanAsync({
			UserIds = { userId },
			ApplyToUniverse = true,
			PrivateReason = `By {executor.Name} ({executor.UserId}).`,
		})
	end)
	if not accepted then
		warn(`[Keystone] Roblox refused to unban {userId}: {problem}`)
		return false, false
	end

	local savedUser = Store.Update(userKey(userId), function(current)
		local record = readRecord(current)
		if not record.Ban then
			return nil
		end
		record.Ban = nil
		return record
	end)
	local savedList = Store.Update(BANS_KEY, function(current)
		if type(current) ~= "table" or not current[tostring(userId)] then
			return nil
		end
		current[tostring(userId)] = nil
		return current
	end)
	bansRevision += 1
	cachedBans = nil
	task.spawn(Bus.Send, "bans")
	return true, savedUser and savedList
end

--- Active bans made with Keystone, newest first, up to the length limit of the list. The first
--- result is false when they could not be read. Yields.
function Moderation.GetBans(): (boolean, { Ban })
	local list = if os.clock() - cachedBansAt < BANS_CACHE_SECONDS then cachedBans else nil
	if not list then
		local revision = bansRevision
		local ok, saved = Store.Get(BANS_KEY)
		if not ok then
			return false, {}
		end
		local loaded: { Ban } = {}
		for _, ban in if type(saved) == "table" then saved else {} do
			table.insert(loaded, ban)
		end
		table.sort(loaded, function(a: Ban, b: Ban)
			return a.At > b.At
		end)
		if revision == bansRevision then
			cachedBans, cachedBansAt = loaded, os.clock()
		end
		list = loaded
	end

	local active: { Ban } = {}
	for _, ban in list :: { Ban } do
		if isActive(ban) then
			table.insert(active, ban)
		end
	end
	return true, active
end

-- Jail

local function cellCenter(slot: number): Vector3
	return Vector3.new(slot * CELL_SPACING, CELL_HEIGHT, 0)
end

local function buildCell(slot: number): Folder
	local center = cellCenter(slot)
	local cell = Instance.new("Folder")
	cell.Name = "KeystoneCell"

	local function wall(size: Vector3, offset: Vector3, transparency: number)
		local part = Instance.new("Part")
		part.Name = "Wall"
		part.Anchored = true
		part.CanTouch = false
		part.Locked = true
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.fromRGB(90, 98, 110)
		part.Transparency = transparency
		part.Size = size
		part.CFrame = CFrame.new(center + offset)
		part.Parent = cell
	end

	local size, thickness = CELL_SIZE, WALL_THICKNESS
	for _, side in { -1, 1 } do
		local x, y, z = size.X + thickness, size.Y + thickness, size.Z + thickness
		wall(Vector3.new(thickness, size.Y, size.Z + 2 * thickness), Vector3.new(side * x / 2, 0, 0), 0.6)
		wall(Vector3.new(size.X, size.Y, thickness), Vector3.new(0, 0, side * z / 2), 0.6)
		wall(
			Vector3.new(size.X + 2 * thickness, thickness, size.Z + 2 * thickness),
			Vector3.new(0, side * y / 2, 0),
			0
		)
	end

	cell.Parent = Workspace
	return cell
end

--- Puts a character in its cell when it isn't inside already.
local function contain(player: Player, slot: number)
	local parts = Characters.Get(player)
	if not parts then
		return
	end
	local offset = parts.Root.Position - cellCenter(slot)
	local half = CELL_SIZE / 2
	-- Written so that a position that isn't a number counts as outside.
	local isInside = math.abs(offset.X) <= half.X
		and math.abs(offset.Y) <= half.Y
		and math.abs(offset.Z) <= half.Z
	if not isInside then
		Characters.Teleport(player, CFrame.new(cellCenter(slot)))
	end
end

--- Starts holding a player with an entry in jails, now and after every respawn.
local function startJail(player: Player, jail: Jail)
	jail.Cell = buildCell(jail.Slot)
	-- With streaming, the floor of the cell is not on their device yet.
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(cellCenter(jail.Slot))
		end)
	end)
	-- Walls don't hold people who pass through them.
	Effects.Stop(player, "Fly")
	Effects.Stop(player, "Noclip")
	Effects.Start(player, "Jail", function()
		contain(player, jail.Slot)
		return nil
	end)
end

function Moderation.IsJailed(player: Player): boolean
	return jails[player.UserId] ~= nil
end

--- Locks a player in a cell until they are released or this server closes. Returns false when
--- they already are.
function Moderation.Jail(player: Player): boolean
	if jails[player.UserId] then
		return false
	end
	local used = {}
	for _, jail in jails do
		used[jail.Slot] = true
	end
	local slot = 1
	while used[slot] do
		slot += 1
	end

	local parts = Characters.Get(player)
	local jail: Jail = { Slot = slot, ReturnTo = if parts then parts.Root.CFrame else nil }
	jails[player.UserId] = jail
	startJail(player, jail)
	return true
end

--- Releases a player and puts them back where they were. Returns false when they weren't jailed.
function Moderation.Unjail(player: Player): boolean
	local jail = jails[player.UserId]
	if not jail then
		return false
	end
	jails[player.UserId] = nil
	Effects.Stop(player, "Jail")
	if jail.ReturnTo then
		Characters.Teleport(player, jail.ReturnTo)
	elseif Characters.Get(player) then
		-- They were jailed without a character, so there is no place to go back to.
		task.spawn(function()
			pcall(player.LoadCharacterAsync, player)
		end)
	end
	if jail.Cell then
		jail.Cell:Destroy()
	end
	return true
end

-- Server lock

--- Lets only people with a role, or a higher one, join this server. Nil opens it again.
function Moderation.SetLock(role: Permissions.Role?)
	lockedTo = role
end

function Moderation.GetLock(): Permissions.Role?
	return lockedTo
end

local function enforceLock(player: Player)
	if not lockedTo then
		return
	end
	local role = Permissions.AwaitRole(player)
	-- Read again, because the lock can change while the role loads.
	local required = lockedTo
	if required and role.Level < required.Level then
		Moderation.Kick(
			player,
			`This server is locked. Only {required.Name} and higher can join it right now. Try another server.`
		)
	end
end

local function onJoin(player: Player)
	joinTimes[player] = os.time()
	task.spawn(enforceLock, player)

	-- What this server remembers applies at once. Saved data follows.
	local remembered = Moderation.GetMute(player.UserId)
	if remembered then
		silence(player)
		tellMuted(player, remembered)
	end
	task.spawn(syncMute, player)

	player.ChildAdded:Connect(function(child)
		if child:IsA("AudioDeviceInput") and mutes[player.UserId] then
			silenceVoice(child)
		end
	end)

	local jail = jails[player.UserId]
	if jail then
		startJail(player, jail)
	end
end

local function onLeave(player: Player)
	joinTimes[player] = nil
	local jail = jails[player.UserId]
	if jail and jail.Cell then
		jail.Cell:Destroy()
		jail.Cell = nil
	end
end

--- Starts watching players and messages from other servers. Called once at startup.
function Moderation.Start()
	Bus.On("user", function(payload)
		local userId = if type(payload) == "table" then payload.UserId else nil
		if type(userId) ~= "number" then
			return
		end
		local player = Players:GetPlayerByUserId(userId)
		if player then
			syncMute(player)
		elseif mutes[userId] and mutes[userId].Saved then
			mutes[userId] = nil
		end
	end)
	Bus.On("bans", function()
		bansRevision += 1
		cachedBans = nil
	end)

	-- Channels made later, such as whispers, add their speakers while the game runs.
	TextChatService.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("TextSource") then
			silenceSource(descendant)
		end
	end)

	Players.PlayerAdded:Connect(onJoin)
	Players.PlayerRemoving:Connect(onLeave)
	for _, player in Players:GetPlayers() do
		onJoin(player)
	end

	task.spawn(function()
		while true do
			task.wait(1)
			for userId, active in table.clone(mutes) do
				if not isActive(active.Mute) then
					endMute(userId)
				end
			end
		end
	end)

	-- A character is moved by its own player's device, so the walls alone can't hold someone
	-- who cheats.
	task.spawn(function()
		while true do
			task.wait(0.25)
			for userId, jail in jails do
				local player = Players:GetPlayerByUserId(userId)
				if player then
					contain(player, jail.Slot)
				end
			end
		end
	end)
end

return Moderation
