--!strict
--[[
	Commands and data for the anti-cheat. What staff see is put together in AntiCheat/Staff.luau, and its shapes are
	in Shared/AntiCheatTypes.luau.

	Three permissions: anticheat.view to look, anticheat.manage to act on players, anticheat.configure to change
	what the checks do in this place. anticheat.alerts is for being told.
]]

local Calibration = require("@Features/AntiCheat/Server/AntiCheat/Calibration")
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local Duration = require("@Shared/Duration")
local Format = require("@Server/Format")
local Network = require("@Server/Network")
local Notices = require("@Features/AntiCheat/Server/AntiCheat/Notices")
local Permissions = require("@Server/Permissions")
local Queries = require("@Server/Queries")
local Registry = require("@Server/Registry")
local Replay = require("@Features/Replays/Server/Replay")
local Settings = require("@Server/Settings")
local Staff = require("@Features/AntiCheat/Server/AntiCheat/Staff")

type Context = Registry.Context
type Row = { Label: string, Detail: string? }

--- Largest whole number that is exact. No user ID gets close.
local MAX_USER_ID = 2 ^ 53

local ON, DEFAULT = "on", "default"
--- Instead of a check in ;acmode: the scripts on players' devices.
local CLIENT = "client"
local FEATURE, CHEAT = "feature", "cheat"
--- What each of the setup report's findings starts with.
local KINDS: { [string]: string } = { problem = "To do", note = "Note", ok = "Fine" }

--- What was done about an incident, for ;why.
local OUTCOMES: { [string]: string } =
	{ back = "Put back", held = "Held in place", refused = "Refused", undone = "Undone" }

--[[
	All three queries need anticheat.view, and take:

		Follow  false to only read once and to stop following. Otherwise the player gets an "anticheat" message
		        with the whole view again whenever it changes, at most once a second. See Update in
		        Shared/AntiCheatTypes.luau.

	Query "acoverview": every check, and how it goes. Returns an Overview.

	Query "acpeople": who has points. Returns People. Params:
		Everyone  true to also list those with few points or none, about whom something was found. This is what
		          there is to see while the checks are still learning.

	Query "acperson": everything about one player. Returns Details. Params:
		UserId  who, in this server or gone for less than 30 minutes
]]
Queries.Define("acoverview", {
	Permission = Staff.VIEW,
	Read = function(player, params)
		return Staff.Read(player, "Overview", params.Follow ~= false, {})
	end,
})

Queries.Define("acpeople", {
	Permission = Staff.VIEW,
	Read = function(player, params)
		return Staff.Read(player, "People", params.Follow ~= false, { Everyone = params.Everyone == true })
	end,
})

Queries.Define("acperson", {
	Permission = Staff.VIEW,
	Read = function(player, params)
		local userId = params.UserId
		-- Test players in Studio have negative IDs. NaN and infinity fail the remainder check.
		if type(userId) ~= "number" or userId % 1 ~= 0 or math.abs(userId) > MAX_USER_ID then
			return { IsOn = Settings.AntiCheat.Enabled, UserId = 0, Problem = "That is not a user ID." }
		end
		Staff.LoadSaved(userId)
		if Permissions.Has(player, Replay.VIEW) then
			-- Whoever follows gets them as soon as they are there.
			task.spawn(Replay.LoadElsewhere, userId, false)
		end
		return Staff.Read(player, "Details", params.Follow ~= false, { UserId = userId })
	end,
})

local function needsAntiCheat(context: Context)
	if not Settings.AntiCheat.Enabled then
		context:Fail("The anti-cheat is turned off in the settings of this game.")
	end
end

--- The check that an option named. Options are IDs, so this always finds one.
local function toCheck(name: string): string
	return Checks.Find(name) :: string
end

local CHECK = {
	Name = "check",
	Type = "option",
	Options = Staff.GetCheckIds(),
	Description = "Use acstatus to see what they are",
}

--- What ;acmode takes: every check, and CLIENT.
local MODE_NAMES = Staff.GetCheckIds()
table.insert(MODE_NAMES, CLIENT)

--- What to add to a reply when a change only holds in this server.
local function describeSaved(isSaved: boolean): string
	return if isSaved then "" else " It could not be saved, so this only applies to this server."
end

--- How far a player is from something, in a line.
local function describeDistance(distance: {
	Points: number,
	Needed: number,
	Missing: { string },
	IsPossible: boolean,
}): string
	if not distance.IsPossible then
		return "Can't happen here, with the modes that the checks have"
	elseif #distance.Missing == 0 then
		return "Reached"
	end
	return `Missing: {table.concat(distance.Missing, "; ")}`
end

return {
	{
		Name = "acstatus",
		Category = "Anti-cheat",
		Permission = Staff.VIEW,
		Description = "Shows what each check of the anti-cheat does here, and how far it is with learning.",
		Undo = "nothing",
		Run = function(context: Context): string?
			needsAntiCheat(context)
			local overview = Staff.GetOverview(context.Executor)
			local rows: { Row } = {}
			if overview.Devices then
				table.insert(rows, { Label = "Players' devices [client]", Detail = overview.Devices.Text })
			end
			for _, check in overview.Checks do
				local parts = { check.State }
				if check.Detail then
					table.insert(parts, check.Detail)
				end
				if check.Question then
					table.insert(parts, check.Question)
				end
				table.insert(parts, `{Format.Count(check.Incidents, "incident")} today`)
				-- The ID as well, because that is what the other commands take.
				local id = if string.lower(check.Name) == string.lower(check.Id) then "" else ` [{check.Id}]`
				table.insert(
					rows,
					{ Label = `{check.Name}{id} ({check.Mode})`, Detail = table.concat(parts, " · ") }
				)
			end
			Network.ShowList(context.Executor, { Title = "Anti-cheat", Rows = rows })
			return nil
		end,
	},
	{
		Name = "why",
		Category = "Anti-cheat",
		Permission = Staff.VIEW,
		Description = "Shows what the anti-cheat found about a player, and what they are allowed right now.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
		},
		Undo = "nothing",
		Run = function(context: Context, player: Player): string?
			needsAntiCheat(context)
			Staff.LoadSaved(player.UserId)
			local details = Staff.GetDetails(context.Executor, player.UserId)
			local person = details.Person
			if details.Problem or not person then
				context:Fail(details.Problem or "Nothing is known about them.")
				return nil
			end
			local rows: { Row } = {}
			local families = {}
			for _, family in details.Families do
				local points = person.Families[family.Id]
				if points then
					table.insert(families, `{family.Name} {points} of {family.Cap}`)
				end
			end
			table.insert(rows, {
				Label = `Score {person.Total}`,
				Detail = if #families > 0 then table.concat(families, ", ") else "Nothing that counts",
			})
			if details.Exempt then
				table.insert(rows, { Label = "Not checked", Detail = details.Exempt })
			end
			if details.Frozen >= 1 then
				table.insert(rows, {
					Label = `{math.round(details.Frozen)} points on hold`,
					Detail = "From checks that are paused or off",
				})
			end
			if details.ToNotice and details.ToRemoval then
				table.insert(rows, { Label = "Staff are told", Detail = describeDistance(details.ToNotice) })
				table.insert(rows, { Label = "Kick by score", Detail = describeDistance(details.ToRemoval) })
			end
			if details.Cleared then
				table.insert(rows, {
					Label = `Cleared by {details.Cleared.By}`,
					Detail = `{Duration.Format(math.max(1, os.time() - details.Cleared.At))} ago`,
				})
			end
			if details.LastRemoval then
				table.insert(rows, {
					Label = `Removed with {details.LastRemoval.Code}`,
					Detail = `{Duration.Format(math.max(1, os.time() - details.LastRemoval.At))} ago`,
				})
			end
			if details.Device then
				table.insert(rows, { Label = "Their device", Detail = details.Device.Text })
				local parts = {}
				for _, part in details.Device.Scripts do
					table.insert(parts, `{part.Name}: {part.Text}`)
				end
				table.insert(rows, { Label = "Scripts there", Detail = table.concat(parts, " · ") })
			end
			for _, line in details.Allowed do
				table.insert(rows, { Label = "Allowed now", Detail = line })
			end
			for _, event in details.Timeline do
				local parts = { event.Text }
				if event.Times > 1 then
					table.insert(parts, `{event.Times} times`)
				end
				table.insert(
					parts,
					if event.IsCleared
						then "Cleared"
						elseif event.Counted then `{Format.Number(event.Points)} points, {Format.Number(
							event.Left
						)} left`
						else `No points: {event.Why or "nobody knows why"}`
				)
				if event.Outcome then
					table.insert(parts, OUTCOMES[event.Outcome] or event.Outcome)
				end
				table.insert(parts, `{Duration.Format(math.max(1, os.time() - event.Until))} ago`)
				table.insert(rows, { Label = event.Name, Detail = table.concat(parts, " · ") })
			end
			Network.ShowList(context.Executor, {
				Title = `Anti-cheat: {Notices.GetName(player)}`,
				Rows = rows,
			})
			return nil
		end,
	},
	{
		Name = "acalerts",
		Category = "Anti-cheat",
		Permission = "anticheat.alerts",
		Description = "Turns the notices of the anti-cheat on or off for you, in this server.",
		Args = {
			{ Name = "on", Type = "boolean" },
		},
		Undo = { "Alerts" },
		Run = function(context: Context, isOn: boolean): string?
			needsAntiCheat(context)
			Notices.SetAlerts(context.Executor, isOn)
			return if isOn
				then "You are told what the anti-cheat finds."
				else "You are no longer told what the anti-cheat finds in this server."
		end,
	},
	{
		Name = "acclear",
		Category = "Anti-cheat",
		Permission = Staff.MANAGE,
		Description = "Sets a player's anti-cheat score to 0, and lets go of them if they are held. What was found "
			.. "stays, marked as cleared.",
		Dangerous = true,
		Args = {
			{ Name = "player", Type = "player" },
		},
		Undo = { Never = "What was cleared stays marked as cleared." },
		Run = function(context: Context, player: Player): string?
			needsAntiCheat(context)
			if player == context.Executor then
				context:Fail("Somebody else has to do that for you.")
			end
			Staff.Clear(player, context.Executor)
			return `Cleared the score of {player.DisplayName}.`
		end,
	},
	{
		Name = "allow",
		Category = "Anti-cheat",
		Permission = Staff.MANAGE,
		Description = "Turns the movement checks off for a player for a while. With 0 minutes they are on again.",
		Args = {
			{ Name = "player", Type = "player" },
			{ Name = "minutes", Type = "integer", Default = "10", Min = 0, Max = 60 },
		},
		Undo = { Never = "Use allow with 0 minutes to turn the checks on again." },
		Run = function(context: Context, player: Player, minutes: number): string?
			needsAntiCheat(context)
			if player == context.Executor then
				context:Fail("Somebody else has to do that for you.")
			end
			local wasAllowed = Staff.Allow(player, minutes, context.Executor)
			if minutes > 0 then
				return `{player.DisplayName} may move as they like for {Format.Count(minutes, "minute")}.`
			end
			return if wasAllowed
				then `The movement of {player.DisplayName} is checked again.`
				else `The movement of {player.DisplayName} was already checked.`
		end,
	},
	{
		Name = "acmode",
		Category = "Anti-cheat",
		Permission = Staff.CONFIGURE,
		Description = 'Sets how far a check may go in this place. "on" lets it act without learning first, and '
			.. '"default" undoes both. "client" stands for the scripts on players\' devices, which can be on or off.',
		Args = {
			{
				Name = "check",
				Type = "option",
				Options = MODE_NAMES,
				Description = "Use acstatus to see what they are",
			},
			{
				Name = "mode",
				Type = "option",
				Options = { "off", "watch", "notice", "correct", "kick", ON, DEFAULT },
			},
		},
		Undo = { Never = 'Use acmode again, for instance with "default".' },
		Run = function(context: Context, name: string, choice: string): string?
			needsAntiCheat(context)
			if name == CLIENT then
				if not Settings.AntiCheat.Client then
					context:Fail("They are turned off in Config.luau.")
				elseif choice ~= ON and choice ~= "off" and choice ~= DEFAULT then
					context:Fail('They can only be "on" or "off".')
				end
				local isOn = choice ~= "off"
				local isSaved = Calibration.SetClient(isOn)
				return (
					if isOn
						then "Players' devices are asked again."
						else "Players' devices aren't asked any more. What the server sees is still checked."
				) .. describeSaved(isSaved)
			end
			local id = toCheck(name)
			local info = Checks.All[id]
			if choice == ON then
				if info.MaxMode == "watch" then
					context:Fail(
						`"{info.Name}" looks the same for honest players on a bad connection, so it can only count.`
					)
				end
				local isSaved = Calibration.Arm(id)
				local mode = Calibration.GetMode(id)
				local text = if Checks.IsAtLeast(mode, "notice")
					then `"{info.Name}" acts now, with the mode "{mode}".`
					else `"{info.Name}" doesn't have to learn any more, but its mode is "{mode}", so it still does nothing.`
				return text .. describeSaved(isSaved)
			elseif choice == DEFAULT then
				local isSaved = Calibration.SetMode(id, nil)
				return `"{info.Name}" is at "{Calibration.GetMode(id)}" again and only acts once it learned enough.`
					.. describeSaved(isSaved)
			end

			local mode = Checks.ParseMode(choice)
			if not mode then
				context:Fail("There is no such mode.")
				return nil
			end
			if not Checks.IsAtLeast(info.MaxMode, mode) then
				context:Fail(`"{info.Name}" can be "{info.MaxMode}" at most.`)
			end
			local limit = Checks.GetLimit(id)
			if not Checks.IsAtLeast(limit, mode) then
				context:Fail(
					`"{info.Name}" stays at "{limit}" for now, because more hasn't been tried in Roblox yet.`
				)
			end
			local isSaved = Calibration.SetMode(id, mode)
			local note = if Checks.IsAtLeast(mode, "notice") and not Calibration.IsArmed(id)
				then " It is still learning, so it does nothing yet."
				else ""
			return `"{info.Name}" is now at "{mode}".{note}{describeSaved(isSaved)}`
		end,
	},
	{
		Name = "acanswer",
		Category = "Anti-cheat",
		Permission = Staff.CONFIGURE,
		Description = "Answers what the anti-cheat asked about a check: whether it saw a feature of your game or "
			.. "cheating.",
		Args = {
			CHECK,
			{ Name = "answer", Type = "option", Options = { FEATURE, CHEAT } },
		},
		Undo = { Never = "The anti-cheat has learned from the answer already." },
		Run = function(context: Context, name: string, answer: string): string?
			needsAntiCheat(context)
			local id = toCheck(name)
			local label = Checks.All[id].Name
			local what, isSaved = Calibration.Answer(id, answer :: any)
			if not what then
				context:Fail(`There is no open question about "{label}".`)
				return nil
			end
			local text = if answer == FEATURE
				then `Noted: players who {what} are fine.`
				else `Noted: players who {what} are cheating. "{label}" acts now, with the mode "{Calibration.GetMode(
					id
				)}".`
			local nextQuestion = Calibration.GetQuestion(id)
			return text
				.. describeSaved(isSaved)
				.. (if nextQuestion then ` There is another question: {nextQuestion}` else "")
		end,
	},
	{
		Name = "doctor",
		Category = "Anti-cheat",
		Permission = Staff.CONFIGURE,
		Description = "Looks at how the game is set up, and says what the anti-cheat can't protect.",
		Cooldown = 5,
		Undo = "nothing",
		Run = function(context: Context): string?
			local rows: { Row } = {}
			for _, finding in Staff.CheckSetup() do
				table.insert(rows, { Label = KINDS[finding.Kind] or finding.Kind, Detail = finding.Text })
			end
			Network.ShowList(context.Executor, {
				Title = "Setup report",
				Rows = rows,
				Empty = "Nothing to report.",
			})
			return nil
		end,
	},
} :: { Registry.Definition }
