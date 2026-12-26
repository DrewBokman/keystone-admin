--!strict
--- Shows staff what is pinned about somebody who joins, with a button that leads to all notes about them. There is one
--- toast for each player at most.

local Panel = require("@Client/Stores/Panel")
local Session = require("@Client/Stores/Session")
local Toasts = require("@Client/Stores/Toasts")
local Types = require("@Shared/Types")
local Windows = require("@Client/Stores/Windows")

--- The user ID is 0 when it is about several players.
export type Notice = Types.Toast & { UserId: number, IsNote: boolean }

local NoteNotices = {}

function NoteNotices.Show(notice: Notice)
	local userId = notice.UserId
	local actions: { Toasts.Action } = {}
	if Session.CanUse("notes") then
		table.insert(actions, {
			Label = "Open",
			OnActivated = function(from)
				Windows.OpenPanel({ Page = "players" }, from)
				Panel.ShowPerson(if userId ~= 0 then userId else nil)
			end,
		})
	end
	Toasts.Show(notice, nil, { Key = `note {userId}`, Actions = actions })
end

return NoteNotices
