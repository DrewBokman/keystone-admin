--!strict
--[[
	Removes players: by score (K-10), for a decoy (K-11), or because their device stopped answering (K-12).

	A score only leads to a kick when all of this is true twice, 5 seconds apart:
	  - the points of checks whose mode is "kick" reach Config.AntiCheat.KickAt together. Those are checks that may
	    act here and aren't suspended. Nothing that a player's device says is among them.
	  - they are of two kinds with 15 points or more each, and 30 or more for one of them. No kind has 80 points,
	    so one kind of evidence is never enough.
	  - the player's role is known, and they aren't exempt.
	Config.AntiCheat.KickForMovement adds a second way, for movement alone.

	Kicks say nothing about why. Only the code and date are saved, for 30 days.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Calibration = require(script.Parent.Calibration)
local Checks = require(script.Parent.Checks)
local Moderation = require(Server.Services.Moderation)
local Notices = require(script.Parent.Notices)
local Permissions = require(Server.Permissions)
local Score = require(script.Parent.Score)
local Settings = require(Server.Settings)
local Types = require(script.Parent.Types)

type CheckId = Types.CheckId
type Family = Types.Family

--- Asked before a kick, with "kick" or "ban" and the reason for staff. False stops it.
export type Decider = (player: Player, action: string, why: string) -> boolean?

--- How far a player is from a kick by score.
export type Progress = {
	--- Points that count for a kick, and how many it takes.
	Points: number,
	Needed: number,
	--- What is missing, in words for staff. Empty when nothing is.
	Missing: { string },
	--- Whether the score can lead to a kick here at all, with the modes that the checks have.
	IsPossible: boolean,
}

local Actions = {}

local LOOK_SECONDS = 5
--- Kinds of signs that the server measured itself. Only these count for a kick.
local MEASURED: { Family } = { "Movement", "Hits", "Tools", "Traffic", "Decoys", "Developer" }
--- What a kind needs to count as one of the two, and what one of them needs.
local SECOND_POINTS = 15
local FIRST_POINTS = 30
--- For Config.AntiCheat.KickForMovement. Movement can't have more than 60 points, and only for a moment, so what is
--- left of them after two looks is enough.
local MOVEMENT_POINTS = 60
local MOVEMENT_FADED = 57

local KEEP_SECONDS = 30 * 86400
local BAN_SECONDS = 7 * 86400
--- At most one K-12 in this time, since a device that can't answer won't tomorrow either.
local SILENCE_SECONDS = 86400
local DECIDE_SECONDS = 1
--- How long a "no" of the decider holds.
local SPARED_SECONDS = 60

local TEXTS: { [Types.Code]: string } = {
	["K-10"] = "You were removed by the game's anti-cheat. If this was a mistake, contact the owner. Code K-10.",
	["K-11"] = "You were removed by the game's anti-cheat. If this was a mistake, contact the owner. Code K-11.",
	["K-12"] = "You were removed because the game couldn't check your client. Rejoin, or contact the owner. Code K-12.",
}

local decide: Decider? = nil
--- Those who are being removed, so that it doesn't happen twice.
local removing: { [Player]: boolean } = {}
--- os.clock until which the decider's "no" holds.
local spared: { [Player]: number } = {}
--- Those whose score was high enough at the last look.
local ready: { [Player]: boolean } = {}
--- Kicks and bans by hour of os.clock.
local counts: { [number]: number } = {}

--- Whether a check is allowed to count for a kick by score.
local function countsForKick(check: CheckId): boolean
	return Calibration.Allows(check, "kick") and table.find(MEASURED, Checks.All[check].Family) ~= nil
end

--- Whether the score alone can lead to a kick with the modes that the checks have, once they are armed.
function Actions.IsPossible(): boolean
	if Settings.AntiCheat.KickForMovement then
		return true
	end
	local families: { [Family]: boolean } = {}
	local count, caps, highest = 0, 0, 0
	for id, check in Checks.All do
		if
			not families[check.Family]
			and table.find(MEASURED, check.Family)
			and Calibration.GetMode(id) == "kick"
		then
			families[check.Family] = true
			count += 1
			caps += Score.Families[check.Family].Cap
			highest = math.max(highest, Score.Families[check.Family].Cap)
		end
	end
	return count >= 2 and highest >= FIRST_POINTS and caps >= Settings.AntiCheat.KickAt
end

--- Points of movement checks that may put players back, for Config.AntiCheat.KickForMovement. Without Fling, the only
--- one that somebody else has a part in.
local function getMovement(tallies: { [CheckId]: number }): number
	local points = 0
	for check, tally in tallies do
		if
			check ~= "Fling"
			and Checks.All[check].Family == "Movement"
			and Calibration.Allows(check, "correct")
		then
			points += tally
		end
	end
	return points
end

--- How far a player is from a kick by score.
function Actions.GetProgress(record: Score.Record?): Progress
	local needed = Settings.AntiCheat.KickAt
	local total, kinds, highest = 0, 0, 0
	local movement = 0
	if record then
		local tallies = Score.GetTallies(record)
		local families: { [Family]: number } = {}
		for check, points in tallies do
			if countsForKick(check) then
				local family = Checks.All[check].Family
				families[family] = (families[family] or 0) + points
				total += points
			end
		end
		for _, points in families do
			kinds += if points >= SECOND_POINTS then 1 else 0
			highest = math.max(highest, points)
		end
		movement = getMovement(tallies)
	end

	local missing: { string } = {}
	if total < needed then
		table.insert(missing, `{math.ceil(needed - total)} more points from checks that may kick`)
	end
	if kinds < 2 then
		table.insert(
			missing,
			`{if kinds == 0 then "two kinds" else "a second kind"} of signs with {SECOND_POINTS} points or more`
		)
	end
	if highest < FIRST_POINTS then
		table.insert(missing, `one kind of signs with {FIRST_POINTS} points or more`)
	end
	if Settings.AntiCheat.KickForMovement and #missing > 0 then
		-- The nearer of the two ways.
		if movement / MOVEMENT_POINTS >= total / needed then
			return {
				Points = movement,
				Needed = MOVEMENT_POINTS,
				Missing = if movement < MOVEMENT_FADED
					then { `{math.ceil(MOVEMENT_POINTS - movement)} more points for movement` }
					else {},
				IsPossible = true,
			}
		end
	end
	return { Points = total, Needed = needed, Missing = missing, IsPossible = Actions.IsPossible() }
end

--- Kicks and bans in this server in the last 24 hours.
function Actions.CountToday(): number
	local total = 0
	for hour, count in counts do
		if os.clock() // 3600 - hour < 24 then
			total += count
		end
	end
	return total
end

--- What a player did, for staff and the decider: the last incident that counts of every kind.
local function describe(player: Player, code: Types.Code): string
	if code == "K-12" then
		return "their device stopped answering"
	end
	local record = Score.Find(player.UserId)
	local parts, seen = {}, {}
	if record then
		for index = #record.Entries, 1, -1 do
			local entry = record.Entries[index]
			local check = Checks.All[entry.Check]
			if entry.Verdict == "counted" and not seen[entry.Check] and #parts < 3 then
				seen[entry.Check] = true
				table.insert(parts, `{string.lower(check.Name)}, {Checks.Describe(entry.Worst)}`)
			end
		end
	end
	return if #parts > 0 then table.concat(parts, "; ") else "no details"
end

--- Asks the experience's own script. Anything but a clear "no" in time lets the kick go ahead. Yields.
local function isAllowed(player: Player, action: string, why: string): boolean
	local decider = decide
	if not decider then
		return true
	end
	local answer: boolean? = nil
	local isDone = false
	local thread = task.spawn(function()
		local ok, result = pcall(decider, player, action, why)
		if ok then
			answer = result
		else
			warn(`[Keystone] The decider for the anti-cheat failed: {result}`)
		end
		isDone = true
	end)
	local deadline = os.clock() + DECIDE_SECONDS
	while not isDone and os.clock() < deadline do
		task.wait()
	end
	if not isDone then
		task.cancel(thread)
		warn("[Keystone] The decider for the anti-cheat took longer than a second.")
	end
	return answer ~= false
end

--- What Kick does, for a player who isn't being removed yet.
local function remove(player: Player, code: Types.Code): boolean
	local action = "kick"
	if (code == "K-10" and Settings.AntiCheat.Ban) or code == "K-12" then
		local ok, saved = Moderation.GetRecord(player.UserId)
		local last = if ok then saved.AntiCheat else nil
		if code == "K-10" then
			-- When the record can't be read, it is taken as the first time.
			action = if last and last.Code == "K-10" then "ban" else "kick"
		elseif not ok or (last and last.Code == "K-12" and os.time() - last.At < SILENCE_SECONDS) then
			Notices.TellNow(
				player,
				"still has a device that doesn't answer, but was removed for that already today"
			)
			return false
		end
	end

	local why = describe(player, code)
	if not isAllowed(player, action, why) then
		spared[player] = os.clock() + SPARED_SECONDS
		Notices.TellNow(
			player,
			`would have been removed with code {code}, but a script of the game stopped it`
		)
		return false
	end
	if player.Parent ~= Players then
		return false
	end

	local hour = os.clock() // 3600
	counts[hour] = (counts[hour] or 0) + 1
	counts[hour - 24] = nil
	local user = { UserId = player.UserId, Name = player.Name }
	if action == "ban" and Moderation.Ban(nil, user, TEXTS[code], BAN_SECONDS) then
		Notices.TellNow(player, `was banned for 7 days, for the second {code} in 30 days: {why}`)
	else
		Notices.TellNow(player, `was removed with code {code}: {why}`)
	end
	-- Also after a ban, which does this by itself: nobody stays because that took a while.
	Moderation.Kick(player, TEXTS[code])
	task.spawn(Moderation.SaveAntiCheatKick, user.UserId, code, KEEP_SECONDS)
	return true
end

--- Kicks a player with the neutral text for a code, tells staff and saves the code and date. Whether the check
--- may act is up to the caller. Returns false when the player had left, is exempt or the decider said no. Yields
--- for up to a second when there is a decider, and while it reads what is saved for K-12 or before a ban.
function Actions.Kick(player: Player, code: Types.Code): boolean
	if player.Parent ~= Players or removing[player] or Score.IsExempt(player) then
		return false
	end
	if spared[player] and spared[player] > os.clock() then
		return false
	end
	removing[player] = true
	local ok, result = pcall(remove, player, code)
	removing[player] = nil
	if not ok then
		warn(`[Keystone] The anti-cheat could not remove {player.Name}: {result}`)
	end
	return ok and result
end

--- Lets a script of the experience have the last word on kicks. When it fails or takes longer than a second, the
--- kick goes ahead.
function Actions.SetDecider(decider: Decider?)
	decide = decider
end

--- Whether a player's score is high enough now.
local function isReady(player: Player): boolean
	local record = Score.Find(player.UserId)
	return record ~= nil
		and Permissions.IsKnown(player)
		and not Score.IsExempt(player)
		and #Actions.GetProgress(record).Missing == 0
end

--- Starts looking for scores that are high enough for a kick.
function Actions.Start()
	Players.PlayerRemoving:Connect(function(player)
		spared[player], ready[player] = nil, nil
	end)
	task.spawn(function()
		while true do
			task.wait(LOOK_SECONDS)
			for _, player in Players:GetPlayers() do
				local wasReady = ready[player] == true
				local isNow = isReady(player)
				ready[player] = if isNow then true else nil
				if isNow and wasReady then
					task.spawn(Actions.Kick, player, "K-10" :: Types.Code)
				end
			end
		end
	end)
end

return Actions
