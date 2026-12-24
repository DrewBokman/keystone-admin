--!strict
--[[
	The poll that is running, as the server last described it. Shell/Poll.luau shows it.

	A poll the player closed stays closed, its result too. ;vote still works then.
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

--- Seconds that the result stays up.
local RESULT_SECONDS = 10

local Poll = {}

--- How wide it is on a phone held sideways, where an announcement has to fit next to it.
Poll.NARROW_WIDTH = 240
--- Space between it and the edges of the screen with touch.
Poll.MARGIN_ON_TOUCH = 8

--- What is on screen, or nil. Replaced as a whole with every update.
Poll.Current = State.value(nil :: Types.PollUpdate?)

--- The last poll the player closed.
local closed = 0

--- Takes the poll off the screen.
function Poll.Dismiss()
	local current = Poll.Current:get()
	if current then
		closed = current.Id
		Poll.Current:set(nil)
	end
end

--- Takes in what the server says about a poll.
function Poll.Update(update: Types.PollUpdate)
	if update.Id == closed then
		return
	end
	Poll.Current:set(update)
	if update.IsOver then
		task.delay(RESULT_SECONDS, function()
			if Poll.Current:get() == update then
				Poll.Dismiss()
			end
		end)
	end
end

return Poll
