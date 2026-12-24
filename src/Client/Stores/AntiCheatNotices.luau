--!strict
--[[
	Shows what the anti-cheat tells staff about a player, with buttons that lead to them. There is one toast for each
	player at most, and none about somebody whose findings are on the screen. An urgent one waits for somebody to see it,
	except on the page that says the same at its top.
]]

local Client = script.Parent.Parent
local AntiCheat = require(script.Parent.AntiCheat)
local People = require(script.Parent.People)
local Runner = require(script.Parent.Runner)
local Session = require(script.Parent.Session)
local Toasts = require(script.Parent.Toasts)
local Views = require(Client.Parent.Shared.AntiCheatTypes)

local AntiCheatNotices = {}

--- What the keys of these toasts start with, before the user ID.
local PREFIX = "anticheat "

--- Watches somebody, or opens what is known about them when they are gone by now.
local function watch(userId: number, from: Vector2)
	local player = People.Find(userId)
	if player then
		Runner.Run(`view @{player.Name}`, from)
	else
		AntiCheat.Open(userId, from)
	end
end

--- Shows a notice, unless what it is about can be seen already.
function AntiCheatNotices.Show(notice: Views.Notice)
	local userId = notice.UserId
	if AntiCheat.IsShowing(userId) then
		return
	end
	local actions: { Toasts.Action } = {}
	if Session.CanUse("view") then
		table.insert(actions, {
			Label = "Watch",
			OnActivated = function(from)
				watch(userId, from)
			end,
		})
	end
	if Session.CanUse("replay") and People.Find(userId) then
		table.insert(actions, {
			Label = "Replay",
			OnActivated = function(from)
				local player = People.Find(userId)
				if player then
					Runner.Run(`replay @{player.Name}`, from)
				else
					AntiCheat.Open(userId, from)
				end
			end,
		})
	end
	if AntiCheat.IsAllowed() then
		table.insert(actions, {
			Label = "Details",
			OnActivated = function(from)
				AntiCheat.Open(userId, from)
			end,
		})
	end
	-- Without a button there is nothing to do about it, so it would only be in the way.
	Toasts.Show(notice, nil, {
		Key = PREFIX .. userId,
		Actions = actions,
		Stays = notice.IsUrgent and #actions > 0 and not AntiCheat.IsListing:get(),
	})
end

AntiCheat.IsListing:onChange(function(isListing)
	if isListing then
		Toasts.DismissKeys(function(key)
			return string.sub(key, 1, #PREFIX) == PREFIX
		end)
	end
end)

return AntiCheatNotices
