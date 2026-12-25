--!strict
--[[
	What players reported about each other, for staff who may see it. Everyone else has no such query in their catalog,
	so nothing is ever asked for or kept here.

		Reports.Open(12)                     -- the page, with that report on it
		local stop = Reports.Follow()        -- loads the list, and keeps it up to date until stop is called
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local Panel = require(script.Parent.Panel)
local Query = require(script.Parent.Query)
local ReportStore = require(script.Parent.Report)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Windows = require(script.Parent.Windows)

--- One report, as the "reports" query gives it. Described there.
export type Report = {
	Id: number,
	UserId: number,
	Name: string,
	DisplayName: string,
	IsHere: boolean,
	--- For one from another server.
	Elsewhere: { Place: string?, Players: number, State: ("left" | "closed")?, CanJoin: boolean }?,
	Count: number,
	Reasons: { { Id: number, Name: string, Text: string, At: number } },
	From: number,
	Until: number,
	Claim: { Name: string, IsMe: boolean, CanTake: boolean, IsAway: boolean?, IsComing: boolean? }?,
	Closed: { Name: string, At: number, Outcome: string }?,
	Points: number?,
	Findings: { { Id: number, Name: string, Text: string, Times: number, At: number, Counted: boolean } },
	Replays: { Views.Replay }?,
	Replay: number?,
}

local QUERY = "reports"

local Reports = {}

Reports.List = Query.new(QUERY)
--- The number of the one that is shown, or nil.
Reports.Shown = State.value(nil :: number?)
--- Whether those that are done are listed instead of the open ones.
Reports.IsDone = State.value(false)
--- What is typed in the search field.
Reports.Search = Panel.Search.reports

--- Called with the numbers of reports that nobody has to be told of any more. ReportNotices sets it.
Reports.OnSettled = nil :: ((ids: { number }) -> ())?

--- Whether the list of reports is on the screen, so that nobody has to be told of new ones.
Reports.IsListing = State.value(false)

local followers = 0
local isFollowing = false
--- How many are open. The server says so whenever it changes.
local open = 0

--- Whether this player may see any of it.
function Reports.IsAllowed(): boolean
	return Session.Catalog:get().Queries[QUERY] == true
end

--- Loads the list and keeps it up to date until the returned function is called. The latest one counts.
function Reports.Follow(): () -> ()
	followers += 1
	local own = followers
	isFollowing = true
	Reports.IsListing:set(true)
	Reports.List.Load()
	return function()
		if own == followers then
			isFollowing = false
			Reports.IsListing:set(false)
		end
	end
end

--- "In another server", or "In Crossroads" when it is another place. Nil for a report of this server.
function Reports.DescribeServer(report: Report): string?
	local home = report.Elsewhere
	return if not home then nil elseif home.Place then `In {home.Place}` else "In another server"
end

--- Opens the page, with a report on it if there is a number.
function Reports.Open(id: number?, from: Vector2?)
	State.batch(function()
		Panel.Go("reports")
		Reports.Search:set("")
		if id then
			Reports.IsDone:set(false)
			Reports.Shown:set(id)
		end
		if not Windows.PanelOpen:get() then
			Windows.OpenPanel(nil, from)
		end
	end)
end

--- Puts the number on the button in the top bar, for those who may see reports.
local function updateShortcut()
	ReportStore.Shortcut:set(if Reports.IsAllowed()
		then {
			Open = open,
			OnActivated = function(from)
				Reports.Open(nil, from)
			end,
		}
		else nil)
end

--- Takes in the "reports" message.
function Reports.Receive(update: { Open: number, Settled: { number }? })
	if type(update) == "table" and type(update.Settled) == "table" and Reports.OnSettled then
		Reports.OnSettled(update.Settled)
	end
	open = if type(update) == "table" and type(update.Open) == "number" then update.Open else 0
	updateShortcut()
	if isFollowing and Reports.IsAllowed() then
		Reports.List.Load()
	end
end

--- Follows whether this player may see reports, until the returned function is called.
function Reports.Start(): () -> ()
	local stop = Session.Catalog:observe(function()
		if not Reports.IsAllowed() then
			open = 0
			isFollowing = false
			State.batch(function()
				Reports.List.Clear()
				Reports.Shown:set(nil)
			end)
		elseif not ReportStore.Shortcut:get() then
			-- How many there were before this player could see them.
			task.spawn(function()
				local ok, data = Net.Query(QUERY)
				if ok and Reports.IsAllowed() then
					open = data.Open
					updateShortcut()
				end
			end)
		end
		updateShortcut()
	end)
	return function()
		stop()
		open = 0
		isFollowing = false
		ReportStore.Shortcut:set(nil)
	end
end

-- The server opens the page with a report on it for whoever came because of one.
Windows.PanelRequest:onChange(function(request)
	if request.Page == "reports" and type(request.Report) == "number" then
		State.batch(function()
			Reports.IsDone:set(false)
			Reports.Shown:set(request.Report)
		end)
	end
end)

return Reports
