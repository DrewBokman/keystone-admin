--!strict
--[[
	Asks the player before doing something that is hard to undo. Shell/Confirm.luau shows it.

		local agreed = Questions.Ask({
			Title = "Shut down this server?",
			Text = "Everyone will be disconnected.",
			ConfirmLabel = "Shut down",
			Danger = true,
		})

	One question is on screen at a time. Asking another answers the first one with no.
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)

export type Question = {
	Title: string,
	Text: string,
	--- The exact command, shown in the command font.
	Command: string?,
	--- Says what happens, e.g. "Ban". Defaults to "Continue".
	ConfirmLabel: string?,
	Danger: boolean?,
	--- Middle of what was pressed on the screen, for the dialog to grow out of.
	From: Vector2?,
}

local Questions = {}

--- What is being asked, or nil.
Questions.Current = State.value(nil :: Question?)

--- Whoever waits for the answer.
local waiting: thread? = nil

--- Asks and waits for the answer. Yields.
function Questions.Ask(question: Question): boolean
	Questions.Answer(false)
	waiting = coroutine.running()
	-- Opening the dialog can't come before this thread is ready to be resumed.
	task.defer(function()
		Questions.Current:set(question)
	end)
	return coroutine.yield()
end

--- Answers the question on screen, if there is one.
function Questions.Answer(agreed: boolean)
	local thread = waiting
	waiting = nil
	Questions.Current:set(nil)
	if thread then
		task.spawn(thread, agreed)
	end
end

return Questions
