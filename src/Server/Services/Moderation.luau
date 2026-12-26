--!strict
--[[
	Warnings, mutes, bans, jails and the server lock.

	This module carries out decisions. Whether someone may make them is up to the commands,
	which only pass on targets below the caller and text that went through the filter.

	What is saved:
		user/<id>  the warnings, mute and latest ban of one person, and the code of their last kick by the
		           anti-cheat, for 30 days
		bans       a list of recent bans for the panel. Roblox enforces bans, this only shows them.
	Staff are saved by user ID only. What has ended or is too old goes with the next change, and Erase
	removes someone altogether.

	Other servers are told to read a document again. They never act on what a message says.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Bus = require(Server.Bus)
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Duration = require(Server.Parent.Shared.Duration)
local Effects = require(Server.Effects)
local Filter = require(Server.Filter)
local Names = require(Server.Names)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Settings = require(Server.Settings)
local Sounds = require(script.Parent.Sounds)
local StaffStats = require(script.Parent.StaffStats)
local States = require(script.Parent.Undo.States)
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
--- Seconds between two looks at whether those who are muted here still are, in case a message was lost, and by how much of
--- that it varies.
local POLL_SECONDS = 300
local POLL_SPREAD = 0.2

--- Limits set by Roblox. Longer kick messages are thrown away, longer ban reasons are an error.
local KICK_MESSAGE_BYTES = 500
local BAN_DISPLAY_BYTES = 400
local BAN_PRIVATE_BYTES = 1000
local BAN_REASON = "You were banned by a moderator of this game."

--- Cells are built high above the map, so nobody else can get stuck inside one.
local CELL_HEIGHT = 3000
local CELL_SPACING = 40
local CELL_SIZE = Vector3.new(12, 10, 12)
local WALL_THICKNESS = 1
--- How many there are, with the floor and the ceiling.
local WALLS = 6

--- By is the user ID of the moderator, or 0 when that was erased. Id tells whether one is saved already. Older ones have
--- none.
export type Warning = { Number: number, Reason: string, By: number, At: number, Id: string? }
export type Mute = {
	Reason: string?,
	By: number,
	At: number,
	--- Unix time. Missing when it is permanent.
	Expires: number?,
}
export type Ban = {
	UserId: number,
	Name: string,
	Reason: string?,
	By: number,
	At: number,
	Expires: number?,
}
--- A kick by the anti-cheat: its code, when it was, and when this is forgotten, both in Unix time. What led to it
--- is never saved.
export type AntiCheatKick = { Code: string, At: number, Until: number }
--- The saved document of one person.
export type Record = { Warnings: { Warning }, Mute: Mute?, Ban: Ban?, AntiCheat: AntiCheatKick? }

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

--- Adds what the owner wants kicked and banned people to know, and shortens the rest to make room.
local function withAppeal(text: string, maxBytes: number): string
	local appeal = Settings.Moderation.AppealText
	if appeal == "" then
		return truncate(text, maxBytes)
	end
	return `{truncate(text, maxBytes - #appeal - 2)}\n\n{appeal}`
end

--- A saved warning, mute or ban. Older ones also have the name of the moderator, which isn't kept.
local function readEntry(saved: any): any
	if type(saved) ~= "table" then
		return nil
	end
	local entry = table.clone(saved)
	entry.By, entry.At = Names.ReadId(entry.By), tonumber(entry.At) or 0
	entry.ByName = nil
	return entry
end

local function isRecent(warning: Warning): boolean
	local days = Settings.Moderation.WarningDays
	return days == 0 or os.time() - warning.At < days * 86400
end

--- Reads a saved document without what has ended, which is also how it is saved again.
local function readRecord(saved: any): Record
	local source = if type(saved) == "table" then saved else {}
	local record: Record = { Warnings = {} }
	for _, warning in if type(source.Warnings) == "table" then source.Warnings else {} do
		local entry = readEntry(warning)
		if entry and isRecent(entry) then
			table.insert(record.Warnings, entry)
		end
	end
	local mute, ban = readEntry(source.Mute), readEntry(source.Ban)
	record.Mute = if isActive(mute) then mute else nil
	record.Ban = if isActive(ban) then ban else nil
	local kick = source.AntiCheat
	if type(kick) == "table" and type(kick.Until) == "number" and kick.Until > os.time() then
		record.AntiCheat = kick
	end
	return record
end

--- Changes the document of one person. The transform returns false to leave it alone. Yields.
local function changeRecord(userId: number, transform: (record: Record) -> boolean?): (boolean, any)
	return Store.Update(userKey(userId), function(current)
		local record = readRecord(current)
		return if transform(record) == false then nil else record
	end, userId)
end

--- Reads the saved list of bans without those that have ended.
local function readBans(saved: any): { [string]: Ban }
	local list: { [string]: Ban } = {}
	for key, ban in if type(saved) == "table" then saved else {} do
		local entry = readEntry(ban)
		if entry and isActive(entry) then
			list[key] = entry
		end
	end
	return list
end

local function bansChanged()
	bansRevision += 1
	cachedBans = nil
	task.spawn(Bus.Send, "bans")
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
	player:Kick(withAppeal(message, KICK_MESSAGE_BYTES))
	return true
end

--- Saves the code and date of a kick by the anti-cheat for so many seconds. Returns whether it worked. Yields.
function Moderation.SaveAntiCheatKick(userId: number, code: string, seconds: number): boolean
	local now = os.time()
	return (
		changeRecord(userId, function(record)
			record.AntiCheat = { Code = code, At = now, Until = now + seconds }
			return true
		end)
	)
end

-- Warnings

--- Saves a warning and shows it to the player. Returns how many they have now, or nil when it
--- could not be saved, in which case they are not told either, and the warning. Yields.
function Moderation.Warn(executor: Player, player: Player, reason: string): (number?, Warning?)
	local id = HttpService:GenerateGUID(false)
	local ok, saved = changeRecord(player.UserId, function(record)
		for _, warning in record.Warnings do
			if warning.Id == id then
				-- An attempt that seemed to fail did save it.
				return false
			end
		end
		local last = record.Warnings[#record.Warnings]
		table.insert(record.Warnings, {
			Id = id,
			Number = if last then last.Number + 1 else 1,
			Reason = reason,
			By = executor.UserId,
			At = os.time(),
		})
		while #record.Warnings > MAX_WARNINGS do
			table.remove(record.Warnings, 1)
		end
		return true
	end)
	if not ok then
		return nil, nil
	end

	Network.Announce(
		{ player },
		{ Title = "You have been warned", Text = reason, Duration = 10, Sound = "Warning" }
	)
	local warnings = readRecord(saved).Warnings
	for _, warning in warnings do
		if warning.Id == id then
			return #warnings, warning
		end
	end
	return #warnings, nil
end

--- Whether a warning is in a document. A number alone doesn't say so, since the next one can get it again.
local function hasWarning(record: Record, warning: Warning): boolean
	for _, other in record.Warnings do
		if other.Id == warning.Id and other.Number == warning.Number and other.At == warning.At then
			return true
		end
	end
	return false
end

--- Removes a warning by its number, or the latest one. Returns whether the document could be
--- changed, and the warning that was removed if there was one. Yields.
function Moderation.Unwarn(userId: number, number: number?): (boolean, Warning?)
	local removed: Warning? = nil
	local ok = changeRecord(userId, function(record)
		if removed and not hasWarning(record, removed) then
			-- An attempt that seemed to fail did remove it. What is the latest one now is another.
			return false
		end
		removed = nil
		for index = #record.Warnings, 1, -1 do
			if not number or record.Warnings[index].Number == number then
				removed = table.remove(record.Warnings, index)
				return true
			end
		end
		return false
	end)
	return ok, if ok then removed else nil
end

--- Takes one warning out of the document of somebody, or puts one back into its place. Returns whether that could be saved.
--- Yields.
local function setWarning(userId: number, warning: Warning, isThere: boolean): boolean
	local ok = changeRecord(userId, function(record)
		local warnings = record.Warnings
		for index, other in warnings do
			if other.Number == warning.Number and other.At == warning.At and other.Id == warning.Id then
				if isThere then
					return false
				end
				table.remove(warnings, index)
				return true
			end
		end
		if not isThere then
			return false
		end
		local index = 1
		while warnings[index] and warnings[index].Number < warning.Number do
			index += 1
		end
		table.insert(warnings, index, warning)
		while #warnings > MAX_WARNINGS do
			table.remove(warnings, 1)
		end
		return true
	end)
	return ok
end

--- Warnings by user, which only the data store has. The commands say with Undo.Note what they did.
States.Define("Warnings", {
	Of = "user",
	Loose = true,
	Read = function()
		return {}
	end,
	Put = function(userId: number, _, before: Warning?, after: Warning?)
		local warning = (before or after) :: Warning
		if not setWarning(userId, warning, before ~= nil) then
			return false, "A warning could not be changed, because saving failed. Use warnings to look at it."
		end
		if not before then
			StaffStats.TakeBack(warning.By, "Warnings", userId)
		end
		local player = Players:GetPlayerByUserId(userId)
		if player and not before then
			Network.Toast(player, "Your last warning has been taken back.", "info")
		end
		return true
	end,
})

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

--- Tells someone that they are muted. The reason must have been filtered just now.
local function tellMuted(player: Player, mute: Mute, reason: string?)
	local why = if reason then ` Reason: {reason}` else ""
	Network.Toast(player, `You are muted {remaining(mute.Expires)}.{why}`, "warning")
end

--- The same for a mute from earlier. Yields.
local function remindMuted(player: Player, mute: Mute)
	local reason = mute.Reason
	tellMuted(player, mute, if reason then Filter.Saved(player, { reason })[reason] or Filter.HIDDEN else nil)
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

--- Whether a player is muted.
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
		At = os.time(),
		Expires = expiryAfter(seconds),
	}
	local active: ActiveMute = { Mute = mute, Saved = false }
	mutes[userId] = active
	silence(player)
	tellMuted(player, mute, reason)

	local ok = changeRecord(userId, function(record)
		-- Saving can take several attempts. By then someone may have muted or unmuted them again.
		if mutes[userId] ~= active then
			return false
		end
		record.Mute = mute
		return true
	end)
	active.Saved = ok
	if player.Parent ~= Players then
		-- They may have reached another server before this was saved.
		announceUser(userId)
	end
	return ok
end

--- Unmutes someone who may be offline. Returns whether they were muted, whether that could be saved, and the mute
--- if there was one. Yields.
function Moderation.Unmute(userId: number): (boolean, boolean, Mute?)
	local old = Moderation.GetMute(userId)
	local wasMuted = old ~= nil
	if mutes[userId] then
		endMute(userId)
	end
	local ok = changeRecord(userId, function(record)
		if not record.Mute or mutes[userId] then
			return false
		end
		wasMuted, old = true, old or record.Mute
		record.Mute = nil
		return true
	end)
	if ok then
		announceUser(userId)
	end
	return wasMuted, ok, old
end

States.Define("Mute", {
	Of = "user",
	Noun = "that mute",
	Read = function(userId: number)
		return { Mute = Moderation.GetMute(userId) }
	end,
	-- One that is loaded again is another table.
	Same = function(first: Mute, second: Mute)
		return first.By == second.By
			and first.At == second.At
			and first.Expires == second.Expires
			and first.Reason == second.Reason
	end,
	Put = function(userId: number, _, before: Mute?, after: Mute?)
		if after then
			StaffStats.TakeBack(after.By, "Mutes", userId)
		end
		if not before or not isActive(before) then
			local _, saved = Moderation.Unmute(userId)
			return saved,
				if saved
					then nil
					else "A mute is only gone in this server, because saving failed. Use unmute later."
		end
		local active: ActiveMute = { Mute = before, Saved = false }
		mutes[userId] = active
		local player = Players:GetPlayerByUserId(userId)
		if player then
			silence(player)
			task.spawn(remindMuted, player, before)
		end
		active.Saved = changeRecord(userId, function(record)
			if mutes[userId] ~= active then
				return false
			end
			record.Mute = before
			return true
		end)
		announceUser(userId)
		return active.Saved,
			if active.Saved then nil else "A mute is only back in this server, because saving failed."
	end,
})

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

		local saved = record.Mute
		if saved then
			local isNew = not before or before.Mute.At ~= saved.At or before.Mute.By ~= saved.By
			mutes[userId] = { Mute = saved, Saved = true }
			silence(player)
			if isNew then
				remindMuted(player, saved)
			end
		elseif before then
			endMute(userId)
		end
		return
	end
end

--- Ends a mute that was lifted in another server, when this one didn't hear of it. Yields.
local function checkMute(userId: number)
	local before = mutes[userId]
	if not before or not before.Saved then
		return
	end
	local ok, record = Moderation.GetRecord(userId)
	-- When it changed here while reading, what was read may be older than that.
	if ok and not record.Mute and mutes[userId] == before then
		endMute(userId)
	end
end

-- Bans

--- Gives a ban to Roblox and saves it, in place of one that they have. Returns whether Roblox accepted it, whether it could
--- also be saved, and the one that it replaces. Seconds are those that it lasts from now on, and by is who did it, for
--- Roblox. Yields.
local function enforceBan(ban: Ban, seconds: number, by: string): (boolean, boolean, Ban?)
	local user, reason = { UserId = ban.UserId }, ban.Reason
	local accepted, problem = pcall(function()
		Players:BanAsync({
			UserIds = { user.UserId },
			ApplyToUniverse = true,
			Duration = if seconds == Duration.PERMANENT then -1 else math.ceil(seconds),
			DisplayReason = withAppeal(reason or BAN_REASON, BAN_DISPLAY_BYTES),
			PrivateReason = truncate(`By {by}. {reason or "No reason given."}`, BAN_PRIVATE_BYTES),
			ExcludeAltAccounts = not Settings.Moderation.BanAltAccounts,
		})
	end)
	if not accepted then
		warn(`[Keystone] Roblox refused to ban {user.UserId}: {problem}`)
		return false, false, nil
	end

	local previous: Ban? = nil
	local savedUser = changeRecord(user.UserId, function(record)
		-- An attempt that seemed to fail may have saved this one.
		if record.Ban and record.Ban.At ~= ban.At then
			previous = record.Ban
		end
		record.Ban = ban
		return true
	end)
	local savedList = Store.Update(BANS_KEY, function(current)
		local list = readBans(current)
		local listed = table.clone(ban)
		listed.Reason = if reason then truncate(reason, LISTED_REASON_BYTES) else nil
		list[tostring(user.UserId)] = listed

		local order = {}
		for key in list do
			table.insert(order, key)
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
	bansChanged()
	return true, savedUser and savedList, previous
end

--- Bans someone from the whole experience, in the server or not. Returns whether Roblox accepted
--- it, whether it could also be saved for the ban list, the ban, and the one before it if they were banned already. Without
--- an executor it is a ban by the anti-cheat, which only Config.AntiCheat.Ban turns on. Yields.
function Moderation.Ban(
	executor: Player?,
	user: { UserId: number, Name: string },
	reason: string?,
	seconds: number
): (boolean, boolean, Ban?, Ban?)
	local ban: Ban = {
		UserId = user.UserId,
		Name = user.Name,
		Reason = reason,
		By = if executor then executor.UserId else Names.ANTI_CHEAT,
		At = os.time(),
		Expires = expiryAfter(seconds),
	}
	local by = if executor then `{executor.Name} ({ban.By})` else "the anti-cheat"
	local accepted, saved, previous = enforceBan(ban, seconds, by)
	return accepted, saved, if accepted then ban else nil, previous
end

--- Bans somebody again as they were before another ban took the place of that one, until the same time and for the same
--- reason. Returns whether Roblox accepted it. Yields.
function Moderation.RestoreBan(ban: Ban): boolean
	local seconds = if ban.Expires then math.max(ban.Expires - os.time(), 1) else Duration.PERMANENT
	local by = if ban.By == Names.ANTI_CHEAT then "the anti-cheat" else tostring(ban.By)
	return (enforceBan(ban, seconds, by))
end

--- Lifts a ban. Returns whether Roblox accepted it, and whether it could also be saved for the
--- ban list. Yields.
function Moderation.Unban(userId: number): (boolean, boolean)
	local accepted, problem = pcall(function()
		Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	if not accepted then
		warn(`[Keystone] Roblox refused to unban {userId}: {problem}`)
		return false, false
	end

	local savedUser = changeRecord(userId, function(record)
		local hadBan = record.Ban ~= nil
		record.Ban = nil
		return hadBan
	end)
	local savedList = Store.Update(BANS_KEY, function(current)
		local list = readBans(current)
		if not list[tostring(userId)] then
			return nil
		end
		list[tostring(userId)] = nil
		return list
	end)
	bansChanged()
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
		for _, ban in readBans(saved) do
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

--- Deletes what is saved about someone, ends their mute, and takes their user ID as a moderator out of the
--- ban list. Their bans stay with Roblox. Returns whether their own document and the list could be changed.
--- Yields.
function Moderation.Erase(userId: number): (boolean, boolean)
	local erasedUser = Store.Remove(userKey(userId))
	if erasedUser then
		if mutes[userId] then
			endMute(userId)
		end
		announceUser(userId)
	end
	local erasedList = Store.Update(BANS_KEY, function(current)
		if type(current) ~= "table" then
			return nil
		end
		local list = readBans(current)
		list[tostring(userId)] = nil
		for _, ban in list do
			if ban.By == userId then
				ban.By = 0
			end
		end
		return list
	end)
	bansChanged()
	return erasedUser, erasedList
end

-- Jail

local function cellCenter(slot: number): Vector3
	return Vector3.new(slot * CELL_SPACING, CELL_HEIGHT, 0)
end

local function buildCell(slot: number): Folder
	local center = cellCenter(slot)
	local cell = Instance.new("Folder")
	cell.Name = Disguise.Get("KeystoneCell")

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
		Characters.Teleport(player, CFrame.new(cellCenter(slot)), "kept")
	end
end

--- Builds the cell of somebody who is here, also again when the experience has taken it or a wall of it away, such as with
--- its map between two rounds.
local function keepCell(jail: Jail)
	local cell = jail.Cell
	if cell and cell:IsDescendantOf(Workspace) and #cell:GetChildren() >= WALLS then
		return
	end
	if cell then
		cell:Destroy()
	end
	jail.Cell = buildCell(jail.Slot)
end

--- Starts holding a player with an entry in jails, now and after every respawn.
local function startJail(player: Player, jail: Jail)
	keepCell(jail)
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

--- A cell that nobody is in, if possible the wanted one.
local function findSlot(wanted: number?): number
	local used = {}
	for _, jail in jails do
		used[jail.Slot] = true
	end
	if wanted and not used[wanted] then
		return wanted
	end
	local slot = 1
	while used[slot] do
		slot += 1
	end
	return slot
end

--- Locks a player in a cell until they are released or this server closes. Returns false when
--- they already are.
function Moderation.Jail(player: Player): boolean
	if jails[player.UserId] then
		return false
	end
	local parts = Characters.Get(player)
	local jail: Jail = { Slot = findSlot(), ReturnTo = if parts then parts.Root.CFrame else nil }
	jails[player.UserId] = jail
	startJail(player, jail)
	Sounds.On("Jail", player)
	return true
end

--- By player, as long as they are here. What stands for it is the same as long as they stay in it.
States.Define("Jail", {
	Of = "player",
	-- Or it would hold them back from where they belong.
	Order = -5,
	Read = function(player: Player)
		return { Jail = jails[player.UserId] }
	end,
	Put = function(player: Player, _, before: Jail?)
		if not before then
			return Moderation.Unjail(player)
		end
		before.Slot = findSlot(before.Slot)
		jails[player.UserId] = before
		startJail(player, before)
		return true
	end,
})

--- Releases a player and puts them back where they were. Returns false when they weren't jailed.
function Moderation.Unjail(player: Player): boolean
	local jail = jails[player.UserId]
	if not jail then
		return false
	end
	jails[player.UserId] = nil
	Effects.Stop(player, "Jail")
	if jail.ReturnTo then
		Characters.Teleport(player, jail.ReturnTo, "kept")
	elseif Characters.Get(player) then
		-- They were jailed without a character, so there is no place to go back to.
		task.spawn(function()
			pcall(player.LoadCharacterAsync, player)
		end)
	end
	if jail.Cell then
		jail.Cell:Destroy()
	end
	Sounds.On("Unjail", player)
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

States.Define("Lock", {
	Of = "server",
	Noun = "the lock of the server",
	Read = function()
		return { Lock = if lockedTo then lockedTo.Id else nil }
	end,
	Put = function(_, _, before: string?)
		local role = if before then Permissions.FindRole(before) else nil
		if before and not role then
			return false, "The role that the server was locked to doesn't exist any more."
		end
		lockedTo = role
		return true
	end,
})

local function enforceLock(player: Player)
	if not lockedTo then
		return
	end
	local role = Permissions.AwaitRole(player)
	-- Read again, because the lock can change while the role loads.
	local required = lockedTo
	if required and role.Level < required.Level then
		player:Kick("This server is locked right now. Try another one.")
	end
end

local function onJoin(player: Player)
	joinTimes[player] = os.time()
	task.spawn(enforceLock, player)

	-- What this server remembers applies at once. Saved data follows.
	local remembered = Moderation.GetMute(player.UserId)
	if remembered then
		silence(player)
		task.spawn(remindMuted, player, remembered)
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
	Filter.Start(Moderation.IsMuted)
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
			task.wait(POLL_SECONDS * (1 + (math.random() * 2 - 1) * POLL_SPREAD))
			for _, player in Players:GetPlayers() do
				task.spawn(checkMute, player.UserId)
			end
		end
	end)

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
	-- who cheats. And the experience may remove them.
	task.spawn(function()
		while true do
			task.wait(0.25)
			for userId, jail in jails do
				local player = Players:GetPlayerByUserId(userId)
				if player then
					keepCell(jail)
					contain(player, jail.Slot)
				end
			end
		end
	end)
end

return Moderation
