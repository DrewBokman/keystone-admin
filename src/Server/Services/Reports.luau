--!strict
--[[
	What players report about each other, for staff to look at. Kept in this server only.

	Everyone who reports the same player adds to one open report about them. However many do, it stays one, and nothing
	ever happens to anybody because of it: staff look, and decide.

	Only staff above the reported player see a report, and never that player. Whoever reports is told that it arrived,
	in words that don't give away staff who are invisible.

		Reports.Added:Connect(function(report, by) ... end)   for others that want to pass it on
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Filter = require(Server.Filter)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Replay = require(Server.AntiCheat.Replay)
local ReportReasons = require(Server.Parent.Shared.ReportReasons)
local Settings = require(Server.Settings)
local Signal = require(Server.Parent.Shared.Signal)

--- Needed to see reports and be told about them.
local VIEW = "moderation.reports"
--- The command that sends one. Whoever may use it also gets the button.
local COMMAND = "report"

--- Reports that one player can send at once, and seconds until they can send one more.
local BURST = 3
local REGAIN_SECONDS = 120
--- Seconds until somebody can report the same player again.
local SAME_SECONDS = 600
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
export type Actor = { UserId: number, Name: string, Level: number, WasHidden: boolean }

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
	Claim: Actor?,
	--- What came of it. Nil while it is open.
	Closed: { By: Actor, At: number, Outcome: Outcome }?,
	--- The replay of the moment when it came in, see AntiCheat/Replay.
	Replay: number?,
}

type Budget = { Tokens: number, Updated: number, Same: { [number]: number }, IsBusy: boolean }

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
--- What people may still send, by user ID, so that joining again doesn't start over.
local budgets: { [number]: Budget } = {}
--- By member of staff: reports that they are still to be told of, and when that happened last.
local waiting: { [Player]: { Report } } = {}
local toldAt: { [Player]: number } = {}
--- What the next message about changes is for: reports that changed, or everything. Nil while none is queued.
local pushing: { IsAll: boolean, Reports: { [Report]: boolean } }? = nil
--- Who was told what waits for them.
local greeted: { [Player]: boolean } = {}
--- Who sent a report, by user ID, and whether they are still to be thanked.
local senders: { [Report]: { [number]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

--- Whether there are any reports in this game.
function Reports.IsOn(): boolean
	return Settings.Moderation.Reports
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

--- Tells the interface of staff that a report changed, or anything without one, and how many are open. It asks for the
--- list when it shows it. Those who may not see the report get nothing: news without a change would tell them of it.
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
			for one in own.Reports do
				isMeant = isMeant or Reports.MaySee(player, one)
			end
			if isMeant then
				Network.Push(player, "reports", { Open = Reports.CountOpen(player) })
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

--- Tells one member of staff what they haven't been told yet.
local function tell(player: Player)
	local list = waiting[player]
	waiting[player] = nil
	local still: { Report } = {}
	for _, report in list or {} do
		if not report.Closed and Reports.MaySee(player, report) then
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
	local names = {}
	for index = 1, math.min(#still, MAX_NAMED) do
		table.insert(names, still[index].DisplayName)
	end
	if #still > MAX_NAMED then
		table.insert(names, `{#still - MAX_NAMED} more`)
	end
	Network.Push(player, "toast", {
		Kind = "warning",
		Title = if isOne then `{describe(first)} was reported` else `{#still} players were reported`,
		Text = if not isOne
			then table.concat(names, ", ")
			elseif first.Count > 1 then `{first.Count} players say so. The last one: {latest.Text}`
			else latest.Text,
		Duration = SHOWN_SECONDS,
		-- What it is about, see Client/Stores/ReportNotices.
		UserId = if isOne then first.UserId else 0,
		Report = if isOne then first.Id else 0,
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

--- Whether anybody who gets reports is here, as far as players may know: not those who are invisible. It is the same
--- for every reported player, or answers would tell who is staff.
local function isStaffAround(): boolean
	for _, player in Players:GetPlayers() do
		if Permissions.Has(player, VIEW) and not Effects.Has(player, "Invisible") then
			return true
		end
	end
	return false
end

--- What somebody may still send now, with what they got back since.
local function getBudget(userId: number): Budget
	local now = os.clock()
	local budget = budgets[userId]
	if not budget then
		budget = { Tokens = BURST, Updated = now, Same = {}, IsBusy = false }
		budgets[userId] = budget
	end
	budget.Tokens = math.min(BURST, budget.Tokens + (now - budget.Updated) / REGAIN_SECONDS)
	budget.Updated = now
	for target, at in budget.Same do
		if now - at >= SAME_SECONDS then
			budget.Same[target] = nil :: any
		end
	end
	return budget
end

--- Forgets what is full again of those who left.
local function trimBudgets()
	for userId in budgets do
		local budget = getBudget(userId)
		if
			not Players:GetPlayerByUserId(userId)
			and budget.Tokens >= BURST
			and next(budget.Same) == nil
			and not budget.IsBusy
		then
			budgets[userId] = nil
		end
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
		table.remove(reports, worst)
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

	local budget = getBudget(by.UserId)
	if budget.IsBusy then
		return false, "Your last report is still being sent. Try again in a moment."
	elseif budget.Same[target.UserId] then
		local seconds = SAME_SECONDS - (os.clock() - budget.Same[target.UserId])
		return false,
			`You already reported {target.DisplayName}. You can report them again in {inWords(seconds)}.`
	elseif budget.Tokens < 1 then
		local seconds = (1 - budget.Tokens) * REGAIN_SECONDS
		return false, `You sent several reports already. You can send the next one in {inWords(seconds)}.`
	end
	-- Taken before anything yields, so that requests sent together can't share it.
	budget.Tokens -= 1
	budget.Same[target.UserId] = os.clock()
	local function giveBack()
		budget.Tokens = math.min(BURST, budget.Tokens + 1)
		budget.Same[target.UserId] = nil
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
	elseif not Permissions.IsKnown(target) then
		giveBack()
		return false, "That didn't work right now. Try again in a moment."
	end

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
	return true,
		if isStaffAround()
			then "Thank you. This went to the staff of this game, and some of them are here right now."
			else "Thank you. None of this game's staff can be seen here right now, so it is kept for them."
end

--- Whether somebody else looks at a report, so that a member of staff has to leave it to them. Those with a higher role
--- don't: nobody can keep them away from reports by taking them all.
function Reports.IsHeld(report: Report, by: Player): boolean
	local claim = report.Claim
	local holder = if claim then Players:GetPlayerByUserId(claim.UserId) else nil
	return holder ~= nil
		and holder ~= by
		and Permissions.GetRole(by).Level <= Permissions.GetRole(holder).Level
end

--- Notes that somebody looks at a report, so that nobody else has to, or that they don't any more. False when somebody
--- else has it, see IsHeld.
function Reports.Claim(report: Report, by: Player, isOn: boolean): boolean
	if Reports.IsHeld(report, by) then
		return false
	end
	local claim = report.Claim
	local holder = if claim then Players:GetPlayerByUserId(claim.UserId) else nil
	report.Claim = if isOn then describeActor(by) else nil
	if holder and holder ~= by then
		local name = Reports.NameFor(holder, describeActor(by))
		Network.Toast(holder, `{name} took over the report about {report.DisplayName}.`, "info")
	end
	changed(report)
	return true
end

--- Closes a report. Those who sent it and are still here are thanked once, without a word about what came of it. When
--- whoever closes it is invisible they aren't, because that would tell them that staff are here. Nor can they send the
--- same again any sooner, or closing one would only make room for the next.
function Reports.Close(report: Report, by: Player, outcome: Outcome)
	local actor = describeActor(by)
	report.Closed = { By = actor, At = os.time(), Outcome = outcome }
	report.Claim = nil
	if not (actor.WasHidden and Settings.Moderation.HideInvisibleStaff) then
		for userId, isWaiting in senders[report] do
			local player = Players:GetPlayerByUserId(userId)
			if isWaiting and player and player ~= by then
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

--- Says once what waits for somebody who can see reports now.
local function greet(player: Player)
	if greeted[player] or player.Parent ~= Players or not Permissions.Has(player, VIEW) then
		return
	end
	greeted[player] = true
	task.delay(ARRIVE_SECONDS, function()
		local open = if player.Parent == Players then Reports.CountOpen(player) else 0
		if open > 0 then
			Network.Push(player, "toast", {
				Kind = "info",
				Title = if open == 1 then "One open report" else `{open} open reports`,
				Text = "Players sent it before you were here.",
				Duration = SHOWN_SECONDS,
				UserId = 0,
				Report = 0,
			})
		end
	end)
end

--- Follows who comes, goes and gets a role. Called once.
function Reports.Start()
	Permissions.RoleChanged:Connect(function(player)
		greet(player)
		-- Nobody keeps a report that they may not see any more.
		for _, report in reports do
			local claim = report.Claim
			local holder = if claim then Players:GetPlayerByUserId(claim.UserId) else nil
			if holder and not Reports.MaySee(holder, report) then
				report.Claim = nil
			end
		end
		pushSoon()
	end)
	Players.PlayerAdded:Connect(function(player)
		Permissions.AwaitRole(player)
		greet(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		waiting[player], toldAt[player], greeted[player] = nil, nil, nil
		-- Whoever left doesn't look at it any more.
		for _, report in reports do
			if report.Claim and report.Claim.UserId == player.UserId then
				report.Claim = nil
			end
		end
		trimBudgets()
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
