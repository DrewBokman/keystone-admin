--!strict
--[[
	What players report about each other, for staff to look at. Kept in this server, and shown to staff of others while it
	waits for somebody, which Server/Calls sees to. Those from other servers are in the same list as ours.

	Everyone who reports the same player adds to one open report about them. However many do, it stays one, and nothing
	ever happens to anybody because of it: staff look, and decide.

	Only staff above the reported player see a report, and never that player. Whoever reports is told that it arrived,
	in words that don't give away staff who are invisible.

		Reports.Added:Connect(function(report, by) ... end)   for others that want to pass it on
]]

local Players = game:GetService("Players")

local Board = require("@Features/Reports/Server/Calls/Board")
local Budgets = require("./ReportBudgets")
local Effects = require("@Server/Effects")
local Filter = require("@Server/Filter")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Places = require("@Server/Places")
local Registry = require("@Server/Registry")
local Replay = require("@Features/Replays/Server/Replay")
local ReportReasons = require("@Features/Reports/Shared/ReportReasons")
local Settings = require("@Server/Settings")
local Signal = require("@Shared/Signal")

--- Needed to see reports and be told about them.
local VIEW = "moderation.reports"
--- The command that sends one. Whoever may use it also gets the button.
local COMMAND = "report"

--- Reports that are kept, and how many of them can be done with.
local MAX_KEPT = 100
local MAX_DONE = 30
--- Reasons that are kept of one report. More only count.
local MAX_REASONS = 12
--- Joint reports that staff are told of again.
local TOLD_AGAIN: { [number]: boolean } = { [3] = true, [5] = true, [10] = true, [20] = true }
--- Seconds between two notices for one member of staff. What comes meanwhile is told together.
local NOTICE_SECONDS = 4
local SHOWN_SECONDS = 12
--- Players that a notice about several names.
local MAX_NAMED = 3
--- Seconds after somebody got their role until they are told of what is waiting, so that the interface is there.
local ARRIVE_SECONDS = 5
--- Seconds between two messages about changes.
local PUSH_SECONDS = 0.5
--- Numbers go up by one to this many. In a row without gaps, a missing one would tell staff that there is a report which
--- they may not see, and that could be one about themselves.
local MAX_STEP = 4

export type Outcome = "handled" | "nothing" | "unclear"

--- A member of staff who did something about a report, with the level of their role and whether they were invisible.
export type Actor = Board.Actor

--- Who looks at a report. IsAway when they do that in another server, IsComing while they are on their way to the one of
--- the report.
export type Claim = Actor & { IsAway: boolean?, IsComing: boolean? }

--- What one player said, with a number of its own. The text is filtered. Name it to staff with NameFor, since members of
--- staff can report as well while they are invisible.
export type Reason = Actor & { Id: number, Text: string, At: number }

export type Report = {
	Id: number,
	--- Who it is about, and the level of their role.
	UserId: number,
	Name: string,
	DisplayName: string,
	Level: number,
	--- How many different players said it, and what the latest of them said, oldest first: the last words of each.
	Count: number,
	Reasons: { Reason },
	--- Unix time of the first and the last.
	From: number,
	Until: number,
	--- Who looks at it.
	Claim: Claim?,
	--- What came of it. Nil while it is open.
	Closed: { By: Actor, At: number, Outcome: Outcome }?,
	--- The replay of the moment when it came in, see Features/Replays/Server/Replay.
	Replay: number?,

	--- What it is called on the list that all servers share, once staff of others were called.
	Key: string?,
	--- The server that it is from, unless that is this one. Then whom it is about has left it when State is "left", and
	--- "closed" means that this server is gone.
	Elsewhere: Board.Home?,
	State: ("left" | "closed")?,
	--- Whether a replay of it waits in shared memory.
	HasReplay: boolean?,
}

local Reports = {}

Reports.VIEW = VIEW
Reports.Outcomes = { "handled", "nothing", "unclear" } :: { Outcome }

--- Fires with a report that is new or that somebody joined, and what was said this time. Nobody may change it.
Reports.Added = Signal.new() :: Signal.Signal<Report, Reason>
--- Fires when anything about a report changed.
Reports.Changed = Signal.new() :: Signal.Signal<Report?>

--- Oldest first.
local reports: { Report } = {}
local lastId, lastReason = 0, 0
--- By member of staff: reports that they are still to be told of, and when that happened last.
local waiting: { [Player]: { Report } } = {}
local toldAt: { [Player]: number } = {}
--- What the next message about changes is for: reports that changed, or everything. Nil while none is queued.
local pushing: { IsAll: boolean, Reports: { [Report]: boolean } }? = nil
--- Who was told what waits for them, and who doesn't have to be, because they came for one of them.
local greeted: { [Player]: boolean } = {}
local arrived: { [Player]: boolean } = {}
--- Those that aren't in the list any more.
local gone: { [Report]: boolean } = setmetatable({}, { __mode = "k" }) :: any
--- Who sent a report, by user ID, and whether they are still to be thanked.
local senders: { [Report]: { [number]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

--- Whether there are any reports in this game.
function Reports.IsOn(): boolean
	return Settings.Moderation.Reports
end

--- Whether staff in other servers are called as well.
function Reports.CallsOthers(): boolean
	return Settings.Moderation.CallStaff and game.GameId ~= 0
end

--- Whether somebody can send one.
function Reports.MayReport(player: Player): boolean
	local command = Registry.Find(COMMAND)
	return Reports.IsOn() and command ~= nil and Permissions.Has(player, command.Permission)
end

--- Whether the button is on somebody's screen.
function Reports.HasButton(player: Player): boolean
	return Settings.Interface.ReportButton and Reports.MayReport(player)
end

--- The level of the role that somebody has now, or had when they were reported.
local function levelOf(report: Report): number
	local player = Players:GetPlayerByUserId(report.UserId)
	if player and Permissions.IsKnown(player) then
		report.Level = Permissions.GetRole(player).Level
	end
	return report.Level
end

--- Whether somebody may see a report: staff with a higher role than whom it is about.
function Reports.MaySee(viewer: Player, report: Report): boolean
	return Reports.IsOn()
		and viewer.UserId ~= report.UserId
		and Permissions.Has(viewer, VIEW)
		and Permissions.GetRole(viewer).Level > levelOf(report)
end

--- A report by its number, for somebody who may see it.
function Reports.Find(viewer: Player, id: number): Report?
	for _, report in reports do
		if report.Id == id and Reports.MaySee(viewer, report) then
			return report
		end
	end
	return nil
end

local function describeActor(player: Player): Actor
	return {
		UserId = player.UserId,
		Name = player.Name,
		Level = Permissions.GetRole(player).Level,
		WasHidden = Effects.Has(player, "Invisible"),
	}
end

--- Everything that is known here, oldest first. For Server/Calls, which may change it and then calls Update.
function Reports.GetAll(): { Report }
	return reports
end

--- Whether anybody in this server may look into a report.
function Reports.IsAnybodyHere(report: Report): boolean
	for _, player in Players:GetPlayers() do
		if Reports.MaySee(player, report) then
			return true
		end
	end
	return false
end

--- What a viewer may call a member of staff. That invisible ones are here is not for lower roles to know.
function Reports.NameFor(viewer: Player, actor: Actor): string
	local player = Players:GetPlayerByUserId(actor.UserId)
	local isHidden = actor.WasHidden or (player ~= nil and Effects.Has(player, "Invisible"))
	return if isHidden
			and Settings.Moderation.HideInvisibleStaff
			and Permissions.GetRole(viewer).Level < actor.Level
		then "Somebody"
		else actor.Name
end

--- What somebody may see: open ones first, and the newest first among those that are the same.
function Reports.List(viewer: Player): { Report }
	local list = {}
	for _, report in reports do
		if Reports.MaySee(viewer, report) then
			table.insert(list, report)
		end
	end
	table.sort(list, function(a: Report, b: Report)
		if (a.Closed == nil) ~= (b.Closed == nil) then
			return a.Closed == nil
		elseif a.Until ~= b.Until then
			return a.Until > b.Until
		end
		return a.Id > b.Id
	end)
	return list
end

--- How many open ones somebody may see.
function Reports.CountOpen(viewer: Player): number
	local count = 0
	for _, report in reports do
		if not report.Closed and Reports.MaySee(viewer, report) then
			count += 1
		end
	end
	return count
end

--- Whether a notice of a report has nothing more to say to somebody.
local function isSettled(viewer: Player, report: Report): boolean
	local claim = report.Claim
	return report.Closed ~= nil
		or gone[report] == true
		or (report.Elsewhere ~= nil and claim ~= nil and claim.UserId ~= viewer.UserId)
end

--- Tells the interface of staff that a report changed, or anything without one, and how many are open, and the numbers of
--- those that don't need them any more, so that notices go. It asks for the list when it shows it. Those who may not see
--- the report get nothing: news without a change would tell them of it.
local function pushSoon(report: Report?)
	local queued = pushing
	if queued then
		if report then
			queued.Reports[report] = true
		else
			queued.IsAll = true
		end
		return
	end
	local own = { IsAll = report == nil, Reports = {} :: { [Report]: boolean } }
	if report then
		own.Reports[report] = true
	end
	pushing = own
	task.delay(PUSH_SECONDS, function()
		pushing = nil
		for _, player in Players:GetPlayers() do
			local isMeant = own.IsAll and Permissions.Has(player, VIEW)
			local settled = {}
			for one in own.Reports do
				if Reports.MaySee(player, one) then
					isMeant = true
					if isSettled(player, one) then
						table.insert(settled, one.Id)
					end
				end
			end
			if isMeant then
				Network.Push(player, "reports", { Open = Reports.CountOpen(player), Settled = settled })
			end
		end
	end)
end

local function changed(report: Report?)
	Reports.Changed:Fire(report)
	pushSoon(report)
end

--- "Bob", or "Bob (@bob123)" when their display name is something else.
local function describe(report: Report): string
	return if report.DisplayName == report.Name then report.Name else `{report.DisplayName} (@{report.Name})`
end

--- "2 minutes ago", or nothing for what has just happened.
local function describeAge(at: number): string
	local minutes = (os.time() - at) // 60
	return if minutes < 1
		then ""
		elseif minutes < 120 then `, {minutes} {if minutes == 1 then "minute" else "minutes"} ago`
		else `, {minutes // 60} hours ago`
end

--- Which server a report is from: "another server", or the name of the place when it is another one.
function Reports.DescribeHome(home: Board.Home): string
	if home.PlaceId == game.PlaceId then
		return "another server"
	end
	return Places.GetName(home.PlaceId) or "another place of this game"
end

--- What a notice adds about the server that a report is from.
local function describeThere(report: Report, home: Board.Home): string
	if Players:GetPlayerByUserId(report.UserId) then
		return "They are in this server now."
	elseif report.State == "closed" then
		return `That server has closed{describeAge(report.Until)}.`
	elseif report.State == "left" then
		return `They have left that server{describeAge(report.Until)}.`
	end
	return `{home.Players} {if home.Players == 1 then "player" else "players"} there{describeAge(report.Until)}.`
end

--- Tells one member of staff what they haven't been told yet.
local function tell(player: Player)
	local list = waiting[player]
	waiting[player] = nil
	local still: { Report } = {}
	for _, report in list or {} do
		if Reports.MaySee(player, report) and not isSettled(player, report) then
			table.insert(still, report)
		end
	end
	local first = still[1]
	if not first or player.Parent ~= Players then
		return
	end
	toldAt[player] = os.clock()
	local latest = first.Reasons[#first.Reasons]
	local isOne = #still == 1
	local home = first.Elsewhere
	local said = if first.Count > 1
		then `{first.Count} players say so. The last one: {latest.Text}`
		else latest.Text
	if home then
		said ..= `\n{describeThere(first, home)}`
	end
	local names = {}
	for index = 1, math.min(#still, MAX_NAMED) do
		table.insert(names, still[index].DisplayName)
	end
	if #still > MAX_NAMED then
		table.insert(names, `{#still - MAX_NAMED} more`)
	end
	Network.Push(player, "toast", {
		Kind = "warning",
		Title = if not isOne
			then `{#still} players were reported`
			elseif home then `{describe(first)} was reported in {Reports.DescribeHome(home)}`
			else `{describe(first)} was reported`,
		Text = if isOne then said else table.concat(names, ", "),
		Duration = SHOWN_SECONDS,
		-- What it is about, see Client/Stores/ReportNotices.
		UserId = if isOne then first.UserId else 0,
		Report = if isOne then first.Id else 0,
		-- Whether going there is possible.
		IsElsewhere = isOne and home ~= nil and home.Kind ~= "reserved" and Players:GetPlayerByUserId(
			first.UserId
		) == nil,
	})
end

--- Has staff told of a report, together with others that come within a moment.
local function tellStaff(report: Report)
	for _, player in Players:GetPlayers() do
		if not Reports.MaySee(player, report) then
			continue
		end
		local list = waiting[player]
		if list then
			if not table.find(list, report) then
				table.insert(list, report)
			end
			continue
		end
		waiting[player] = { report }
		local since = os.clock() - (toldAt[player] or -math.huge)
		task.delay(math.max(0, NOTICE_SECONDS - since), tell, player)
	end
end

--- Forgets the oldest ones that are too many: first those that are done, then the ones that the fewest players sent.
local function trim()
	local done = 0
	for _, report in reports do
		done += if report.Closed then 1 else 0
	end
	local index = 1
	while done > MAX_DONE and reports[index] do
		if reports[index].Closed then
			table.remove(reports, index)
			done -= 1
		else
			index += 1
		end
	end
	while #reports > MAX_KEPT do
		local worst = 1
		for other, report in reports do
			local best = reports[worst]
			local isLess = if (report.Closed ~= nil) ~= (best.Closed ~= nil)
				then report.Closed ~= nil
				elseif (report.Claim ~= nil) ~= (best.Claim ~= nil) then report.Claim == nil
				else report.Count < best.Count
			if isLess then
				worst = other
			end
		end
		local removed = table.remove(reports, worst) :: Report
		gone[removed] = true
		-- It can have been open, which counts for everyone who saw it.
		pushSoon()
	end
end

local function findOpen(userId: number): Report?
	for _, report in reports do
		if report.UserId == userId and not report.Closed then
			return report
		end
	end
	return nil
end

--- Words for how long somebody has to wait.
local function inWords(seconds: number): string
	local minutes = math.ceil(seconds / 60)
	return if minutes <= 1 then "a minute" else `{minutes} minutes`
end

--- Sends a report. The text is one of ReportReasons or somebody's own words. Returns whether it arrived, and what to
--- tell whoever sent it. Yields for the text filter.
function Reports.Add(by: Player, target: Player, text: string): (boolean, string)
	if not Reports.MayReport(by) then
		return false, "Reports are turned off in this game."
	elseif by == target then
		return false, "You can't report yourself."
	elseif target.Parent ~= Players then
		return false, "They have left. Tell staff about it when you see them."
	end
	-- Line breaks would let one reason look like several.
	text = string.match(string.gsub(text, "%s+", " "), "^%s*(.-)%s*$") :: string
	local length = utf8.len(text)
	if not length or string.find(text, "%c") then
		return false, "That has characters that can't be used. Write it differently."
	elseif length == 0 then
		return false, "Say what they did, or choose a reason."
	elseif length > ReportReasons.MAX_LENGTH then
		return false, `That is too long. Use at most {ReportReasons.MAX_LENGTH} characters.`
	end

	local budget = Budgets.Get(by.UserId)
	if budget.IsBusy then
		return false, "Your last report is still being sent. Try again in a moment."
	end
	budget.IsBusy = true
	Budgets.Load(by.UserId)
	budget = Budgets.Get(by.UserId)
	budget.IsBusy = false
	if budget.Same[target.UserId] then
		local seconds = Budgets.SAME_SECONDS - (os.clock() - budget.Same[target.UserId])
		return false,
			`You already reported {target.DisplayName}. You can report them again in {inWords(seconds)}.`
	elseif budget.Tokens < 1 then
		local seconds = (1 - budget.Tokens) * Budgets.REGAIN_SECONDS
		return false, `You sent several reports already. You can send the next one in {inWords(seconds)}.`
	end
	-- Taken before anything yields, so that requests sent together can't share it.
	Budgets.Take(budget, target.UserId)
	local function giveBack()
		Budgets.GiveBack(budget, target.UserId)
	end

	local known = ReportReasons.Find(text)
	local shown = if known then known.Text else text
	if not known then
		budget.IsBusy = true
		local ok, filtered, problem = pcall(Filter.ForBroadcast, by, text)
		budget.IsBusy = false
		if not ok or not filtered then
			giveBack()
			return false,
				`{if ok and problem then problem else "That could not be sent."} You can choose a reason instead.`
		end
		shown = filtered
	end
	if not Permissions.IsKnown(target) then
		-- They have just joined. Without their role nobody could tell which staff may see it.
		budget.IsBusy = true
		Permissions.AwaitRole(target)
		budget.IsBusy = false
	end
	if not Reports.IsOn() then
		giveBack()
		return false, "Reports are turned off in this game."
	elseif target.Parent ~= Players then
		giveBack()
		return false, "They have left. Tell staff about it when you see them."
	elseif not Permissions.IsKnown(target) then
		giveBack()
		return false, "That didn't work right now. Try again in a moment."
	end
	task.spawn(Budgets.Save, by.UserId)

	local now = os.time()
	lastReason += 1
	local actor = describeActor(by)
	local said: Reason = {
		Id = lastReason,
		UserId = by.UserId,
		Name = by.Name,
		Level = actor.Level,
		WasHidden = actor.WasHidden,
		Text = shown,
		At = now,
	}
	local report = findOpen(target.UserId)
	local isNew = report == nil
	-- Whoever says it again later is still one player, however often they do.
	local isFirst = report == nil or senders[report][by.UserId] == nil
	if report then
		report.Count += if isFirst then 1 else 0
		report.Until = now
		for index, reason in report.Reasons do
			if reason.UserId == by.UserId then
				table.remove(report.Reasons, index)
				break
			end
		end
		table.insert(report.Reasons, said)
		if #report.Reasons > MAX_REASONS then
			table.remove(report.Reasons, 1)
		end
		if report.Elsewhere then
			-- They came here since and went on. From now on this is the server that it is about.
			report.Elsewhere, report.State = nil, nil
			report.Replay = Replay.Keep(target, "report") or report.Replay
		end
	else
		lastId += math.random(1, MAX_STEP)
		report = {
			Id = lastId,
			UserId = target.UserId,
			Name = target.Name,
			DisplayName = target.DisplayName,
			Level = Permissions.GetRole(target).Level,
			Count = 1,
			Reasons = { said },
			From = now,
			Until = now,
		}
		-- What they did just now is what it is about.
		(report :: Report).Replay = Replay.Keep(target, "report")
		senders[report :: Report] = {}
		table.insert(reports, report :: Report)
		trim()
	end
	local current = report :: Report
	senders[current][by.UserId] = true
	Reports.Added:Fire(current, said)
	if isNew or (isFirst and TOLD_AGAIN[current.Count]) then
		tellStaff(current)
	end
	changed(current)
	-- The same in every case. Anything else would say whether staff are here, or somewhere.
	return true,
		if Reports.CallsOthers()
			then "Thank you. This went to the staff of this game, also to those in other servers."
			else "Thank you. This went to the staff of this game."
end

--- Puts a report from another server into the list, with a number that only counts here. Staff are told of it when it is
--- fresh.
function Reports.AddFromElsewhere(entry: Board.Entry, level: number, isFresh: boolean): Report
	lastId += math.random(1, MAX_STEP)
	local report: Report = {
		Id = lastId,
		UserId = entry.UserId,
		Name = entry.Name,
		DisplayName = entry.DisplayName,
		Level = level,
		Count = entry.Count,
		Reasons = {},
		From = entry.From,
		Until = entry.Until,
		Key = entry.Key,
		Elsewhere = entry.Home,
		State = entry.State,
		HasReplay = entry.HasReplay,
	}
	Reports.SetReasons(report, entry.Reasons)
	senders[report] = {}
	table.insert(reports, report)
	trim()
	if isFresh then
		tellStaff(report)
	end
	changed(report)
	return report
end

--- Takes over what players said in another server. What is there already keeps its number.
function Reports.SetReasons(report: Report, reasons: { Board.Reason })
	local list = {}
	for _, reason in reasons do
		local id: number? = nil
		for _, old in report.Reasons do
			if old.UserId == reason.UserId and old.At == reason.At then
				id = old.Id
			end
		end
		if not id then
			lastReason += 1
			id = lastReason
		end
		table.insert(list, {
			Id = id :: number,
			UserId = reason.UserId,
			Name = reason.Name,
			Level = reason.Level,
			WasHidden = reason.WasHidden,
			Text = reason.Text,
			At = reason.At,
		})
	end
	report.Reasons = list
end

--- The open report about somebody that is from another server, if a reader may see it.
function Reports.FindElsewhere(reader: Player, userId: number): Report?
	for _, report in reports do
		if
			report.UserId == userId
			and report.Elsewhere
			and not report.Closed
			and Reports.MaySee(reader, report)
		then
			return report
		end
	end
	return nil
end

--- The latest report about somebody, open or not.
function Reports.FindLatest(userId: number): Report?
	local latest: Report? = nil
	for _, report in reports do
		if report.UserId == userId then
			latest = report
		end
	end
	return latest
end

--- Forgets reports about somebody and what they said about others.
function Reports.Forget(userId: number)
	for index = #reports, 1, -1 do
		local report = reports[index]
		for place = #report.Reasons, 1, -1 do
			if report.Reasons[place].UserId == userId then
				table.remove(report.Reasons, place)
			end
		end
		if report.UserId == userId or #report.Reasons == 0 then
			table.remove(reports, index)
			gone[report] = true
		end
	end
	changed(nil)
end

--- Passes on that something about a report changed.
function Reports.Update(report: Report?)
	changed(report)
end

--- Takes one out of the list without a word, because it isn't there any more where it is from.
function Reports.Remove(report: Report)
	local index = table.find(reports, report)
	if index then
		table.remove(reports, index)
		gone[report] = true
		changed(report)
	end
end

--- Whether somebody else looks at a report, so that a member of staff has to leave it to them. Those with a higher role
--- don't: nobody can keep them away from reports by taking them all.
function Reports.IsHeld(report: Report, by: Player): boolean
	local claim = report.Claim
	if claim and claim.IsAway then
		return claim.UserId ~= by.UserId and Permissions.GetRole(by).Level <= claim.Level
	end
	local holder = if claim then Players:GetPlayerByUserId(claim.UserId) else nil
	return holder ~= nil
		and holder ~= by
		and Permissions.GetRole(by).Level <= Permissions.GetRole(holder).Level
end

--- Tells whoever looks at a report here that somebody else has it from now on, wherever those are.
function Reports.TellHolder(report: Report, actor: Actor)
	local claim = report.Claim
	local holder = if claim and not claim.IsAway then Players:GetPlayerByUserId(claim.UserId) else nil
	if holder and holder.UserId ~= actor.UserId then
		Network.Toast(
			holder,
			`{Reports.NameFor(holder, actor)} took over the report about {report.DisplayName}.`,
			"info"
		)
	end
end

--- Notes that somebody looks at a report, so that nobody else has to, or that they don't any more. False when somebody
--- else has it, see IsHeld.
function Reports.Claim(report: Report, by: Player, isOn: boolean): boolean
	if Reports.IsHeld(report, by) then
		return false
	end
	local actor = describeActor(by)
	Reports.TellHolder(report, actor)
	report.Claim = if isOn then actor :: Claim else nil
	changed(report)
	return true
end

--- Closes a report. Those who sent it and are still here are thanked once, without a word about what came of it. When
--- whoever closes it is invisible they aren't, because that would tell them that staff are here. Nor can they send the
--- same again any sooner, or closing one would only make room for the next.
function Reports.Close(report: Report, by: Player, outcome: Outcome)
	Reports.CloseAs(report, describeActor(by), outcome)
end

--- The same for somebody who isn't here, since a report can be dealt with in another server. Nobody is thanked then,
--- because that would say that staff are online somewhere.
function Reports.CloseAs(report: Report, actor: Actor, outcome: Outcome)
	report.Closed = { By = actor, At = os.time(), Outcome = outcome }
	report.Claim = nil
	local isHere = Players:GetPlayerByUserId(actor.UserId) ~= nil
	if isHere and not (actor.WasHidden and Settings.Moderation.HideInvisibleStaff) then
		for userId, isWaiting in senders[report] do
			local player = Players:GetPlayerByUserId(userId)
			if isWaiting and player and userId ~= actor.UserId then
				Network.Toast(player, "Staff looked into what you reported. Thank you.", "success")
			end
			senders[report][userId] = false
		end
	end
	trim()
	changed(report)
end

--- Opens a report again. False when there is another open one about the same player by now.
function Reports.Reopen(report: Report): boolean
	if findOpen(report.UserId) then
		return false
	end
	report.Closed = nil
	changed(report)
	return true
end

--- What staff members are called on a report, for others that note who did something.
Reports.DescribeActor = describeActor

--- Notes that somebody came for one report and is told of that one, so that they don't hear of all others now.
function Reports.SkipGreeting(player: Player)
	arrived[player] = true
end

--- Says once what waits for somebody who can see reports now.
local function greet(player: Player)
	if greeted[player] or player.Parent ~= Players or not Permissions.Has(player, VIEW) then
		return
	end
	greeted[player] = true
	task.delay(ARRIVE_SECONDS, function()
		local open = if player.Parent == Players then Reports.CountOpen(player) else 0
		if open > 0 and not arrived[player] then
			Network.Push(player, "toast", {
				Kind = "info",
				Title = if open == 1 then "One open report" else `{open} open reports`,
				Text = if open == 1
					then "It was sent before you were here."
					else "They were sent before you were here.",
				Duration = SHOWN_SECONDS,
				UserId = 0,
				Report = 0,
			})
		end
	end)
end

--- Follows who comes, goes and gets a role. Called once.
function Reports.Start()
	Budgets.Start()
	Permissions.RoleChanged:Connect(function(player)
		greet(player)
		-- Nobody keeps a report that they may not see any more.
		for _, report in reports do
			local claim = report.Claim
			local holder = if claim and not claim.IsAway then Players:GetPlayerByUserId(claim.UserId) else nil
			if holder and not Reports.MaySee(holder, report) then
				report.Claim = nil
			end
		end
		pushSoon()
	end)
	Replay.Changed:Connect(function(userId)
		-- Another one is in the list of that player.
		for _, report in reports do
			if report.UserId == userId and not report.Closed then
				pushSoon(report)
			end
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		Permissions.AwaitRole(player)
		greet(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		waiting[player], toldAt[player], greeted[player], arrived[player] = nil, nil, nil, nil
		-- Whoever left doesn't look at it any more.
		for _, report in reports do
			local claim = report.Claim
			if claim and claim.UserId == player.UserId and not claim.IsAway then
				report.Claim = nil
			end
		end
		Budgets.Leave(player.UserId)
		pushSoon()
	end)
	Settings.Follow({ "Moderation.Reports" }, function()
		if not Reports.IsOn() then
			table.clear(reports)
			table.clear(waiting)
		end
		changed(nil)
	end)
end

return Reports
