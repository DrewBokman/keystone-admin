--!strict
--- Commands and data for moderating players. The work is done in Services/Moderation.luau.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Alerts = require(Server.Services.Alerts)
local Arguments = require(Server.Arguments)
local Duration = require(Server.Parent.Shared.Duration)
local Filter = require(Server.Filter)
local Format = require(Server.Format)
local Moderation = require(Server.Services.Moderation)
local Names = require(Server.Names)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)
local StaffStats = require(Server.Services.StaffStats)
local States = require(Server.Services.Undo.States)
local Undo = require(Server.Services.Undo)

local REASON_LENGTH = 200
local MAX_SECONDS = 10 * 365 * 86400
local BANS_PER_PAGE = 50
local MAX_SEARCH = 100
--- Largest whole number that is exact. No user ID gets close.
local MAX_USER_ID = 2 ^ 53

type Context = Registry.Context
type User = Arguments.User
type Row = { Label: string, Detail: string? }

Moderation.Start()

--- The reasons of saved entries as they may be shown now. The filter gets stricter over time. Yields.
local function shownReasons(reader: Player, entries: { { Reason: string? } }): { [string]: string }
	local reasons: { string } = {}
	for _, entry in entries do
		if entry.Reason then
			table.insert(reasons, entry.Reason)
		end
	end
	local shown = Filter.Saved(reader, reasons)
	for _, reason in reasons do
		shown[reason] = shown[reason] or Filter.HIDDEN
	end
	return shown
end

--- Copies of saved entries for a reader, with the names of moderators and reasons that may be shown. Yields.
local function describeEntries(reader: Player, entries: { any }): { any }
	local givers: { number } = {}
	for _, entry in entries do
		table.insert(givers, entry.By)
	end
	local names, shown = Names.Of(givers), shownReasons(reader, entries)
	local described = {}
	for index, entry in entries do
		local copy = table.clone(entry)
		copy.ByName, copy.Id = names[entry.By], nil
		copy.Reason = if entry.Reason then shown[entry.Reason] else nil
		described[index] = copy
	end
	return described
end

--- A whole number between min and max from untrusted input, or nil.
local function readInteger(value: unknown, min: number, max: number): number?
	-- NaN and infinity fail the remainder check.
	if type(value) ~= "number" or value % 1 ~= 0 or value < min or value > max then
		return nil
	end
	return value
end

--[[
	Query "bans"

	Params:
		Search  text to look for in usernames, user IDs and reasons, optional
		Page    page number from 1, optional

	Returns:
		Bans  newest first, at most 50 per page:
			UserId, Name
			Reason   missing when none was given
			By       user ID of the moderator
			ByName   their username now
			At       Unix time of the ban
			Expires  Unix time it ends, missing when it is permanent
		Page     the page that was returned, which is the last one if a later one was asked for
		Pages    how many there are, at least 1
		Total    bans matching the search
		Problem  a sentence to show instead of the list when it could not be loaded, else missing

	Lists active bans made with Keystone. Bans made elsewhere only show up in ;baninfo.
]]
Queries.Define("bans", {
	Permission = "moderation.ban",
	Read = function(reader, params)
		local ok, bans = Moderation.GetBans()
		if not ok then
			return {
				Bans = {},
				Page = 1,
				Pages = 1,
				Total = 0,
				Problem = "The ban list could not be loaded. Try again in a moment.",
			}
		end

		if type(params.Search) == "string" and params.Search ~= "" and #params.Search <= MAX_SEARCH then
			local search = string.lower(params.Search)
			local matches = {}
			for _, ban in bans do
				local haystack = string.lower(`{ban.Name} {ban.UserId} {ban.Reason or ""}`)
				if string.find(haystack, search, 1, true) then
					table.insert(matches, ban)
				end
			end
			bans = matches
		end

		local pages = math.max(1, math.ceil(#bans / BANS_PER_PAGE))
		local page = math.min(pages, readInteger(params.Page, 1, math.huge) or 1)
		local first = (page - 1) * BANS_PER_PAGE + 1
		return {
			Bans = describeEntries(
				reader,
				table.move(bans, first, math.min(#bans, first + BANS_PER_PAGE - 1), 1, {})
			),
			Page = page,
			Pages = pages,
			Total = #bans,
		}
	end,
})

--[[
	Query "profile"

	Params:
		UserId  who to look up, in this server or not

	Returns:
		UserId
		Name         username, missing when it could not be looked up
		DisplayName  only for people in this server
		AccountAge   in days, only for people in this server
		InServer     whether they are in this server
		JoinedAt     Unix time they joined it, only for people in this server
		Role         { Id, Name, Level, Color }
		RoleExpires  Unix time a temporary role ends, else missing
		RoleCertain  false when the role could not be fully checked and may really be higher
		CanManage    whether this player may use commands on them
		Warnings     oldest first: { Number, Reason, By, ByName, At }
		Mute         { Reason, By, ByName, At, Expires } while muted, else missing. Reason and
		             Expires can be missing: no reason given, and permanent.
		Ban          the same, for an active ban made with Keystone
		Jailed       whether they are in jail in this server
		Problem      a sentence to show when warnings, mutes and bans could not be loaded, else missing

	An unusable UserId only returns Problem.
]]
Queries.Define("profile", {
	Permission = "moderation.warnings",
	Read = function(reader, params)
		-- Test players in Studio have negative IDs.
		local userId = readInteger(params.UserId, -MAX_USER_ID, MAX_USER_ID)
		if not userId then
			return { Problem = "That is not a user ID." }
		end
		local player = Players:GetPlayerByUserId(userId)

		local name: string? = nil
		if player then
			name = player.Name
		elseif userId > 0 then
			local found, result = pcall(Players.GetNameFromUserIdAsync, Players, userId)
			name = if found then result else nil
		end

		local role, roleExpires, certain
		if player then
			role, certain = Permissions.AwaitRole(player), true
			local assignment = Permissions.GetAssignments()[tostring(userId)]
			roleExpires = if assignment and assignment.Role == role.Id then assignment.Expires else nil
		else
			role, roleExpires, certain = Permissions.ResolveUser(userId)
		end

		local loaded, record = Moderation.GetRecord(userId)
		local now = os.time()
		local ban = record.Ban
		if ban and (player or (ban.Expires and ban.Expires <= now)) then
			-- Someone who is here was evidently unbanned, possibly outside of Keystone.
			ban = nil
		end
		-- This server can know of a mute that could not be saved.
		local mute = Moderation.GetMute(userId) or record.Mute
		if mute and mute.Expires and mute.Expires <= now then
			mute = nil
		end

		return {
			UserId = userId,
			Name = name,
			DisplayName = if player then player.DisplayName else nil,
			AccountAge = if player then player.AccountAge else nil,
			InServer = player ~= nil,
			JoinedAt = if player then Moderation.GetJoinTime(player) else nil,
			Role = { Id = role.Id, Name = role.Name, Level = role.Level, Color = role.Color },
			RoleExpires = roleExpires,
			RoleCertain = certain,
			CanManage = if player
				then Permissions.CanManage(reader, player)
				else certain and Permissions.GetRole(reader).Level > role.Level,
			Warnings = describeEntries(reader, record.Warnings),
			Mute = describeEntries(reader, { mute })[1],
			Ban = describeEntries(reader, { ban })[1],
			Jailed = player ~= nil and Moderation.IsJailed(player),
			Problem = if loaded
				then nil
				else "Warnings, mutes and bans could not be loaded. Try again in a moment.",
		}
	end,
})

--- Checks the reason with the text filter, since the target will read it. Says so when the command
--- would work without one, because moderation shouldn't have to wait for the filter. Yields.
--- Afterwards the caller must still have the rank they started with, because they may have been
--- demoted in the meantime.
local function filterReason(context: Context, reason: string?, isRequired: boolean?): string?
	if not reason then
		return nil
	end
	local level = Permissions.GetRole(context.Executor).Level
	local filtered, problem = Filter.ForBroadcast(context.Executor, reason)
	if not filtered then
		context:Fail(
			`Nothing was done. {problem}{if isRequired then "" else " It works right away without a reason."}`
		)
	end
	if Permissions.GetRole(context.Executor).Level < level then
		context:Fail("Your role changed in the meantime, so nothing was done.")
	end
	return filtered
end

--- The targets that are still here and still rank below the caller, without the caller. Stops
--- the command when nobody is left.
local function targetsOf(context: Context, players: { Player }): { Player }
	local targets = {}
	for _, player in players do
		if
			player ~= context.Executor
			and player.Parent == Players
			and Permissions.CanManage(context.Executor, player)
		then
			table.insert(targets, player)
		end
	end
	if #targets == 0 then
		context:Fail(
			if table.find(players, context.Executor)
				then "You can't do that to yourself."
				else "They already left the server."
		)
	end
	return targets
end

--- The user IDs of players.
local function idsOf(players: { Player }): { number }
	local userIds = {}
	for _, player in players do
		table.insert(userIds, player.UserId)
	end
	return userIds
end

--- Runs a function that yields for several players at once and waits for all of them.
local function forEach(players: { Player }, action: (player: Player) -> ())
	local running = #players
	for _, player in players do
		task.spawn(function()
			local ok, problem = pcall(action, player)
			if not ok then
				warn(`[Keystone] A moderation action failed: {problem}`)
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait()
	end
end

local function checkLength(context: Context, seconds: number)
	if seconds ~= Duration.PERMANENT and seconds > MAX_SECONDS then
		context:Fail("That is longer than 10 years. Use perm to make it permanent.")
	end
end

--- "for 2 hours" or "permanently".
local function describeLength(seconds: number): string
	return if seconds == Duration.PERMANENT then "permanently" else `for {Duration.Format(seconds)}`
end

local function refuseSelf(context: Context, user: User)
	if user.UserId == context.Executor.UserId then
		context:Fail("You can't do that to yourself. Another staff member has to.")
	end
end

local function ago(time: number): string
	return `{Duration.Format(os.time() - time)} ago`
end

--- One line about a ban, mute or warning, such as "By Ann, 2 days ago, ends in 5 hours".
local function describeEntry(entry: { ByName: string, At: number, Expires: number? }): string
	local ending = if entry.Expires then `, ends in {Duration.Format(entry.Expires - os.time())}` else ""
	return `By {entry.ByName}, {ago(entry.At)}{ending}`
end

--- Rows for Roblox's own record of bans and unbans, newest first, and whether one is in force.
--- Returns nil when it could not be loaded. Yields.
local function readBanHistory(reader: Player, userId: number): ({ Row }?, boolean)
	local ok, entries = pcall(function()
		return Players:GetBanHistoryAsync(userId):GetCurrentPage() :: { any }
	end)
	if not ok then
		warn(`[Keystone] Could not load the ban history of {userId}: {entries}`)
		return nil, false
	end

	-- ISO 8601 times sort correctly as text.
	entries = table.clone(entries)
	table.sort(entries, function(a: any, b: any)
		return a.StartTime > b.StartTime
	end)

	local reasons = {}
	for index, entry in entries do
		reasons[index] = { Reason = if entry.Ban then entry.DisplayReason else nil }
	end
	local shown = shownReasons(reader, reasons)

	local rows = {}
	local isBanned = false
	local seenPlaces: { [number]: boolean } = {}
	for _, entry in entries do
		local started = DateTime.fromIsoDate(entry.StartTime)
		local at = if started then started.UnixTimestamp else os.time()
		-- The latest entry decides, separately for each place and for the whole experience.
		if not seenPlaces[entry.PlaceId] then
			seenPlaces[entry.PlaceId] = true
			if entry.Ban and (entry.Duration < 0 or at + entry.Duration > os.time()) then
				isBanned = true
			end
		end

		-- Written by Services/Moderation.luau. Other notes are not shown, as they are unfiltered.
		local by = string.match(entry.PrivateReason or "", "^By ([%w_]+) %(%-?%d+%)")
		local detail = if by then `By {by}, {ago(at)}` else ago(at)
		if entry.Ban then
			local length = if entry.Duration < 0
				then "permanently"
				else `for {Duration.Format(entry.Duration)}`
			table.insert(rows, { Label = `Banned {length}: {shown[entry.DisplayReason]}`, Detail = detail })
		else
			table.insert(rows, { Label = "Unbanned", Detail = detail })
		end
	end
	return rows, isBanned
end

local USER = { Name = "user", Type = "user", Description = "Username or user ID" }
local ANY_USER = { Name = "user", Type = "user", Description = "Username or user ID", Scope = "any" }
local REASON = {
	Name = "reason",
	Type = "text",
	Description = "Shown to them",
	Optional = true,
	MaxLength = REASON_LENGTH,
}

--- Bans, which only Roblox and the data store have. The command says with Undo.Note what it did. Undoing is the same as
--- unban, for a ban that is still the same one.
States.Define("Ban", {
	Of = "user",
	Loose = true,
	Needs = "unban",
	Read = function()
		return {}
	end,
	Put = function(
		userId: number,
		_,
		before: Moderation.Ban?,
		after: Moderation.Ban?,
		by: Player
	): (boolean, string?)
		local isKnown, record = Moderation.GetRecord(userId)
		if not isKnown then
			return false, "The ban couldn't be checked, so it stays. Use unban in a moment."
		elseif not record.Ban then
			-- Lifted already.
			return false, nil
		elseif not after or record.Ban.By ~= after.By or record.Ban.At ~= after.At then
			return false, "Somebody else has banned them since, so that stays."
		elseif before and (not before.Expires or before.Expires > os.time()) then
			if not Moderation.RestoreBan(before) then
				return false, "Roblox didn't accept that, so the ban stays as it is. Use ban to change it."
			end
			StaffStats.TakeBack(after.By, "Bans", userId)
			return true, "They were banned already, and are again as they were before."
		elseif not Moderation.Unban(userId) then
			return false, "Roblox didn't accept that, so the ban stays. Use unban in a moment."
		end
		StaffStats.TakeBack(after.By, "Bans", userId)
		Alerts.Post("Unban", { People = { { UserId = userId, Name = after.Name } }, By = by })
		return true, "They have to join again by themselves."
	end,
})

return {
	{
		Name = "kick",
		Category = "Moderation",
		Description = "Removes players from this server. They can join again.",
		AsksForGroups = true,
		Args = { { Name = "players", Type = "players" }, REASON },
		Undo = { Never = "They can join again by themselves." },
		Run = function(context: Context, players: { Player }, reason: string?)
			local filtered = filterReason(context, reason)
			local targets = targetsOf(context, players)
			for _, player in targets do
				Moderation.Kick(
					player,
					"You were kicked from this server by a moderator of this game.",
					filtered
				)
			end
			StaffStats.Count(context.Executor, "Kicks", idsOf(targets))
			Alerts.Post("Kick", { People = targets, By = context.Executor, Reason = filtered })
			return `Kicked {Format.Players(targets)}.`
		end,
	},
	{
		Name = "ban",
		Category = "Moderation",
		Description = "Bans someone from the whole experience, even if they are offline.",
		Dangerous = true,
		Args = {
			USER,
			{
				Name = "duration",
				Type = "duration",
				Description = "Such as 12h, 7d or perm",
				Default = "perm",
				Min = 60,
			},
			REASON,
		},
		Undo = { "Ban" },
		Run = function(context: Context, user: User, seconds: number, reason: string?)
			refuseSelf(context, user)
			checkLength(context, seconds)
			local unsure = Arguments.WhyUnsure(user, context.FromChat)
			if unsure then
				context:Fail(unsure)
			end
			if user.UserId <= 0 then
				context:Fail("Test players in Studio can't be banned.")
			end
			local filtered = filterReason(context, reason)
			-- They may have joined or been given a role since the command was read.
			local player = Players:GetPlayerByUserId(user.UserId)
			if player and not Permissions.CanManage(context.Executor, player) then
				context:Fail(`{user.Name} is no longer below your role, so nothing was done.`)
			end

			local banned, saved, ban, previous = Moderation.Ban(context.Executor, user, filtered, seconds)
			if not banned then
				context:Fail(
					`Roblox did not accept the ban, so {user.Name} is not banned. Try again in a moment. If it `
						.. "keeps failing, check that BanningEnabled is on in the Players service."
				)
			end
			Undo.Note(context.Step, "ban", "Ban", user.UserId, "Ban", previous, ban)
			local isAgain = previous ~= nil
				and previous.By == context.Executor.UserId
				and previous.At // 86400 == os.time() // 86400
			if not isAgain then
				-- Whoever changes their ban did it only once, also when they gave it in another server.
				StaffStats.Count(context.Executor, "Bans", { user.UserId })
			end
			Alerts.Post("Ban", {
				People = { player or user },
				By = context.Executor,
				Reason = filtered,
				Fields = {
					{
						Name = "Length",
						Value = if seconds == Duration.PERMANENT
							then "Permanent"
							else Duration.Format(seconds),
					},
				},
			})
			if RunService:IsStudio() then
				return `Banned {user.Name} {describeLength(seconds)}. Roblox does not enforce bans in Studio.`
			end
			if not saved then
				return `Banned {user.Name} {describeLength(seconds)}, but the ban list could not be updated.`
			end
			return `Banned {user.Name} {describeLength(seconds)}.`
		end,
	},
	{
		Name = "unban",
		Aliases = { "pardon" },
		Category = "Moderation",
		Description = "Lifts a ban.",
		Args = { USER },
		Undo = { Never = "Use ban if they should stay away." },
		Run = function(context: Context, user: User)
			if Players:GetPlayerByUserId(user.UserId) then
				context:Fail(`{user.Name} is in this server, so they are not banned.`)
			end
			local unbanned, saved = Moderation.Unban(user.UserId)
			if not unbanned then
				context:Fail(
					`Roblox did not accept that, so nothing changed for {user.Name}. Try again in a moment.`
				)
			end
			Alerts.Post("Unban", { People = { user }, By = context.Executor })
			if not saved then
				return `Unbanned {user.Name}, but the ban list could not be updated.`
			end
			return `Unbanned {user.Name}.`
		end,
	},
	{
		Name = "baninfo",
		Category = "Moderation",
		Description = "Shows whether someone is banned, and their ban history.",
		Args = { ANY_USER },
		Undo = "nothing",
		Run = function(context: Context, user: User)
			local history, isBanned = readBanHistory(context.Executor, user.UserId)
			local rows: { Row } = {}
			if history then
				table.insert(rows, {
					Label = if isBanned then "Banned" else "Not banned",
					Detail = "According to Roblox",
				})
				table.move(history, 1, #history, #rows + 1, rows)
			else
				local ok, record = Moderation.GetRecord(user.UserId)
				if not ok then
					context:Fail("The ban history could not be loaded. Try again in a moment.")
				end
				local ban = describeEntries(context.Executor, { record.Ban })[1]
				table.insert(rows, {
					Label = "Roblox's ban history is not available",
					Detail = "This only shows what Keystone saved",
				})
				table.insert(rows, {
					Label = if ban then `Banned: {ban.Reason or "no reason given"}` else "Not banned",
					Detail = if ban then describeEntry(ban) else nil,
				})
			end
			Network.ShowList(context.Executor, { Title = `Bans of {user.Name}`, Rows = rows })
			return nil
		end,
	},
	{
		Name = "bans",
		Aliases = { "banlist" },
		Category = "Moderation",
		-- The same permission as the query behind the page it opens.
		Permission = "moderation.ban",
		Description = "Opens the ban list.",
		Undo = "nothing",
		Run = function(context: Context)
			Network.Push(context.Executor, "open", { Page = "bans" })
			return nil
		end,
	},
	{
		Name = "warn",
		Category = "Moderation",
		Description = "Shows players a warning and keeps a record of it.",
		AsksForGroups = true,
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "reason", Type = "text", Description = "Shown to them", MaxLength = REASON_LENGTH },
		},
		Undo = { "Warnings" },
		Run = function(context: Context, players: { Player }, reason: string)
			local filtered = filterReason(context, reason, true) :: string
			local targets = targetsOf(context, players)
			local limit = Settings.Moderation.WarningsBeforeKick

			local warned: { Player } = {}
			local kicked = 0
			local lastCount = 0
			forEach(targets, function(player)
				local count, warning = Moderation.Warn(context.Executor, player, filtered)
				if not count then
					return
				end
				if warning then
					Undo.Note(context.Step, "warn", "Warnings", player.UserId, warning.Id, nil, warning)
				end
				table.insert(warned, player)
				lastCount = count
				if limit > 0 and count >= limit then
					local headline =
						`You were kicked from this server after {Format.Count(count, "warning")}.`
					if Moderation.Kick(player, headline, filtered) then
						kicked += 1
						Undo.Remark(
							context.Step,
							"Whoever was kicked for it has to join again by themselves."
						)
					end
				end
			end)

			local failed = #targets - #warned
			if #warned == 0 then
				context:Fail("The warning could not be saved, so nobody was warned. Try again in a moment.")
			end
			StaffStats.Count(context.Executor, "Warnings", idsOf(warned))
			local fields = {}
			if #warned == 1 then
				local most = if limit > 0 then ` of {limit}` else ""
				table.insert(fields, { Name = "Warnings", Value = `{lastCount}{most}` })
			end
			if kicked > 0 then
				table.insert(fields, {
					Name = "Kicked",
					Value = if #warned == 1 then "Yes, for too many" else `{kicked} of them, for too many`,
				})
			end
			Alerts.Post(
				"Warning",
				{ People = warned, By = context.Executor, Reason = filtered, Fields = fields }
			)
			local message = if #targets == 1
				then `Warned {Format.Players(warned)}. They now have {Format.Count(lastCount, "warning")}`
				else `Warned {Format.Players(warned)}`
			if kicked > 0 then
				message ..= if #targets == 1
					then " and were kicked"
					else `. {kicked} reached {limit} warnings and got kicked`
			end
			if failed > 0 then
				message ..= `. {failed} could not be warned because saving failed`
			end
			return message .. "."
		end,
	},
	{
		Name = "warnings",
		Aliases = { "warns" },
		Category = "Moderation",
		Description = "Shows someone's warnings.",
		Args = { ANY_USER },
		Undo = "nothing",
		Run = function(context: Context, user: User)
			local ok, record = Moderation.GetRecord(user.UserId)
			if not ok then
				context:Fail("The warnings could not be loaded. Try again in a moment.")
			end
			local rows = {}
			local warnings = describeEntries(context.Executor, record.Warnings)
			for index = #warnings, 1, -1 do
				local warning = warnings[index]
				table.insert(rows, {
					Label = `{warning.Number}. {warning.Reason}`,
					Detail = describeEntry(warning),
				})
			end
			Network.ShowList(context.Executor, {
				Title = `Warnings of {user.Name}`,
				Rows = rows,
				Empty = `{user.Name} has no warnings.`,
			})
			return nil
		end,
	},
	{
		Name = "unwarn",
		Category = "Moderation",
		Description = "Removes a warning, the latest one unless you give a number.",
		Args = {
			USER,
			{
				Name = "number",
				Type = "integer",
				Description = "The number shown by the warnings command",
				Optional = true,
				Min = 1,
			},
		},
		Undo = { "Warnings" },
		Run = function(context: Context, user: User, number: number?)
			refuseSelf(context, user)
			local ok, removed = Moderation.Unwarn(user.UserId, number)
			if not ok then
				context:Fail("The change could not be saved. Try again in a moment.")
			end
			if not removed then
				context:Fail(
					if number
						then `{user.Name} has no warning with number {number}.`
						else `{user.Name} has no warnings.`
				)
			end
			local warning = removed :: Moderation.Warning
			Undo.Note(
				context.Step,
				"unwarn",
				"Warnings",
				user.UserId,
				warning.Id or warning.Number,
				warning,
				nil
			)
			return `Removed warning {warning.Number} from {user.Name}.`
		end,
	},
	{
		Name = "mute",
		Category = "Moderation",
		Description = "Stops players from using text and voice chat, also after they rejoin.",
		AsksForGroups = true,
		Args = {
			{ Name = "players", Type = "players" },
			{
				Name = "duration",
				Type = "duration",
				Description = "Such as 10m, 2h or perm",
				Default = "perm",
			},
			REASON,
		},
		Undo = { "Mute" },
		Run = function(context: Context, players: { Player }, seconds: number, reason: string?)
			checkLength(context, seconds)
			local filtered = filterReason(context, reason)
			local targets = targetsOf(context, players)
			local unsaved = 0
			forEach(targets, function(player)
				if not Moderation.Mute(context.Executor, player, filtered, seconds) then
					unsaved += 1
				end
			end)
			StaffStats.Count(context.Executor, "Mutes", idsOf(targets))
			local message = `Muted {Format.Players(targets)} {describeLength(seconds)}.`
			if unsaved > 0 then
				message ..= " This could not be saved, so it only applies in this server."
			end
			return message
		end,
	},
	{
		Name = "unmute",
		Category = "Moderation",
		Description = "Lets someone use chat again, even if they are offline.",
		Args = { USER },
		Undo = { "Mute" },
		Run = function(context: Context, user: User)
			refuseSelf(context, user)
			local wasMuted, saved, old = Moderation.Unmute(user.UserId)
			if old then
				Undo.Note(context.Step, "unmute", "Mute", user.UserId, "Mute", old, nil)
			end
			if not saved then
				context:Fail(
					if wasMuted
						then `{user.Name} can talk for now, but this could not be saved, so they will be muted again when they rejoin. Try again in a moment.`
						else "Their mute could not be checked. Try again in a moment."
				)
			end
			if not wasMuted then
				context:Fail(`{user.Name} is not muted.`)
			end
			return `Unmuted {user.Name}.`
		end,
	},
	{
		Name = "mutes",
		Aliases = { "muted" },
		Category = "Moderation",
		-- Whoever can mute needs to see who is muted.
		Permission = "moderation.mute",
		Description = "Lists muted players in this server.",
		Undo = "nothing",
		Run = function(context: Context)
			local mutes: { Moderation.Mute } = {}
			local muted: { Player } = {}
			for _, player in Players:GetPlayers() do
				local mute = Moderation.GetMute(player.UserId)
				if mute then
					table.insert(mutes, mute)
					table.insert(muted, player)
				end
			end
			local rows = {}
			for index, mute in describeEntries(context.Executor, mutes) do
				local name = muted[index].Name
				table.insert(rows, {
					Label = if mute.Reason then `{name}: {mute.Reason}` else name,
					Detail = describeEntry(mute),
				})
			end
			Network.ShowList(context.Executor, {
				Title = "Muted players",
				Rows = rows,
				Empty = "Nobody here is muted.",
			})
			return nil
		end,
	},
	{
		Name = "jail",
		Category = "Moderation",
		Description = "Locks players in a cell until they are released. Ends flight and noclip.",
		Args = { { Name = "players", Type = "players" } },
		Undo = { "Jail", "Flight", "Effects" },
		Run = function(context: Context, players: { Player })
			local jailed = {}
			for _, player in targetsOf(context, players) do
				if Moderation.Jail(player) then
					table.insert(jailed, player)
				end
			end
			if #jailed == 0 then
				context:Fail("They are in jail already.")
			end
			return `Jailed {Format.Players(jailed)}.`
		end,
	},
	{
		Name = "unjail",
		Aliases = { "release" },
		Category = "Moderation",
		Description = "Releases players from jail and puts them back where they were.",
		Args = { { Name = "players", Type = "players" } },
		Undo = { "Jail", "Flight", "Effects" },
		Run = function(context: Context, players: { Player })
			local released = {}
			for _, player in targetsOf(context, players) do
				if Moderation.Unjail(player) then
					table.insert(released, player)
				end
			end
			if #released == 0 then
				context:Fail(if #players == 1 then "They are not in jail." else "None of them are in jail.")
			end
			return `Released {Format.Players(released)}.`
		end,
	},
	{
		Name = "lock",
		Aliases = { "serverlock" },
		Category = "Moderation",
		Unattended = true,
		Description = "Lets only people with a role, or a higher one, join this server.",
		Args = {
			{
				Name = "role",
				Type = "role",
				Description = "The lowest role that may join. Any staff role if left out",
				Optional = true,
			},
		},
		Undo = { "Lock" },
		Run = function(context: Context, role: Permissions.Role?)
			local required = role
			if not required then
				-- Roles go from highest to lowest and end with the default one.
				local roles = Permissions.GetRoles()
				required = roles[math.max(1, #roles - 1)]
			end
			local lowest = required :: Permissions.Role
			if lowest == Permissions.GetDefaultRole() then
				context:Fail(
					`Everyone has {lowest.Name}, so that would let everyone in. Use unlock to open the server.`
				)
			end
			if lowest.Level > Permissions.GetRole(context.Executor).Level then
				context:Fail(`{lowest.Name} is above your role, so you could not join again yourself.`)
			end
			Moderation.SetLock(lowest)
			return `Locked this server. Only {lowest.Name} and higher can join now.`
		end,
	},
	{
		Name = "unlock",
		Aliases = { "unserverlock" },
		Category = "Moderation",
		Unattended = true,
		Description = "Lets everyone join this server again.",
		Undo = { "Lock" },
		Run = function(context: Context)
			if not Moderation.GetLock() then
				context:Fail("This server is not locked.")
			end
			Moderation.SetLock(nil)
			return "Unlocked this server. Everyone can join."
		end,
	},
} :: { Registry.Definition }
