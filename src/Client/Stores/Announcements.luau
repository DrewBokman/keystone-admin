--!strict
--[[
	Large messages to everyone, one at a time. Shell/Announcements.luau shows them.

		Announcements.Show({ Title = "Server restart", Text = "...", From = "Ann", Duration = 10 })
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

local Announcements = {}

--- The one on screen, or nil. A table of its own for every announcement.
Announcements.Current = State.value(nil :: Types.Announcement?)

local waiting: { Types.Announcement } = {}

--- Takes the current one away and shows the next.
function Announcements.Dismiss()
	local announcement = table.remove(waiting, 1)
	Announcements.Current:set(announcement)
	if announcement then
		task.delay(announcement.Duration, function()
			if Announcements.Current:get() == announcement then
				Announcements.Dismiss()
			end
		end)
	end
end

--- Shows an announcement, after any that came before it.
function Announcements.Show(announcement: Types.Announcement)
	table.insert(waiting, announcement)
	if not Announcements.Current:get() then
		Announcements.Dismiss()
	end
end

return Announcements
