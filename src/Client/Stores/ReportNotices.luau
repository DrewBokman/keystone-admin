--!strict
--[[
	Shows staff that somebody was reported, with buttons that lead to them, also when they are in another server. There is
	one toast for each report at most, none while the list of reports is on the screen, and it goes away once somebody else
	takes the report.
]]

local Client = script.Parent.Parent
local AntiCheatNotices = require(script.Parent.AntiCheatNotices)
local NoteNotices = require(script.Parent.NoteNotices)
local People = require(script.Parent.People)
local Reports = require(script.Parent.Reports)
local Runner = require(script.Parent.Runner)
local Session = require(script.Parent.Session)
local Toasts = require(script.Parent.Toasts)
local Types = require(Client.Parent.Shared.Types)

--- A toast that says which report it is about. Both numbers are 0 when it is about several.
export type Notice = Types.Toast & { UserId: number, Report: number, IsElsewhere: boolean?, IsArrival: boolean? }

local ReportNotices = {}

local PREFIX = "report "
local ARRIVAL = "arrival"

--- Shows a notice of the server that is about a player, whatever it comes from.
function ReportNotices.Show(notice: any)
	if notice.IsNote then
		NoteNotices.Show(notice)
		return
	elseif type(notice.Report) ~= "number" then
		AntiCheatNotices.Show(notice)
		return
	end
	local id: number, userId: number = notice.Report, notice.UserId
	-- Whoever came for a report sees that they arrived, and whether others see them, above the open page.
	local isArrival = notice.IsArrival == true
	if Reports.IsListing:get() and not isArrival then
		return
	end
	local actions: { Toasts.Action } = {}
	if id ~= 0 and Session.CanUse("view") and People.Find(userId) then
		table.insert(actions, {
			Label = "Watch",
			OnActivated = function(from)
				local player = People.Find(userId)
				if player then
					Runner.Run(`view @{player.Name}`, from)
				else
					Reports.Open(id, from)
				end
			end,
		})
	end
	if id ~= 0 and notice.IsElsewhere and Session.CanUse("joinreport") then
		table.insert(actions, {
			Label = "Join",
			OnActivated = function(from)
				local results = Runner.Run(`joinreport {id}`, from)
				local last = if results then results[#results] else nil
				if last and not last.Ok then
					-- There is more about why, and another way to it.
					Reports.Open(id, from)
				end
			end,
		})
	end
	if Reports.IsAllowed() and not isArrival then
		table.insert(actions, {
			Label = "Open",
			OnActivated = function(from)
				Reports.Open(if id == 0 then nil else id, from)
			end,
		})
	end
	Toasts.Show(notice, nil, { Key = if isArrival then ARRIVAL else PREFIX .. id, Actions = actions })
end

Reports.OnSettled = function(ids)
	Toasts.DismissKeys(function(key)
		local id = if string.sub(key, 1, #PREFIX) == PREFIX
			then tonumber(string.sub(key, #PREFIX + 1))
			else nil
		return id ~= nil and table.find(ids, id) ~= nil
	end)
end

Reports.IsListing:onChange(function(isListing)
	if isListing then
		Toasts.DismissKeys(function(key)
			return string.sub(key, 1, #PREFIX) == PREFIX
		end)
	end
end)

return ReportNotices
