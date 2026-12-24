--!strict
--[[
	Shows staff that somebody was reported, with buttons that lead to them. There is one toast for each report at most,
	and none while the list of reports is on the screen.
]]

local Client = script.Parent.Parent
local AntiCheatNotices = require(script.Parent.AntiCheatNotices)
local People = require(script.Parent.People)
local Reports = require(script.Parent.Reports)
local Runner = require(script.Parent.Runner)
local Session = require(script.Parent.Session)
local Toasts = require(script.Parent.Toasts)
local Types = require(Client.Parent.Shared.Types)

--- A toast that says which report it is about. Both numbers are 0 when it is about several.
export type Notice = Types.Toast & { UserId: number, Report: number }

local ReportNotices = {}

local PREFIX = "report "

--- Shows a notice of the server that is about a player, whatever it comes from.
function ReportNotices.Show(notice: any)
	if type(notice.Report) ~= "number" then
		AntiCheatNotices.Show(notice)
		return
	end
	local id: number, userId: number = notice.Report, notice.UserId
	if Reports.IsListing:get() then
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
	if Reports.IsAllowed() then
		table.insert(actions, {
			Label = "Open",
			OnActivated = function(from)
				Reports.Open(if id == 0 then nil else id, from)
			end,
		})
	end
	Toasts.Show(notice, nil, { Key = PREFIX .. id, Actions = actions })
end

Reports.IsListing:onChange(function(isListing)
	if isListing then
		Toasts.DismissKeys(function(key)
			return string.sub(key, 1, #PREFIX) == PREFIX
		end)
	end
end)

return ReportNotices
