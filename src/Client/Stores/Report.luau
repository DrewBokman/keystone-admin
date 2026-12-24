--!strict
--[[
	The form that tells staff about a player: whether it is open, and what is filled in. Shell/ReportForm shows it.

		Report.Show(from)            opens it, with nothing chosen
		Report.Show(from, userId)    opens it for one player
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local ReportReasons = require(Client.Parent.Shared.ReportReasons)
local State = require(Client.Core.State)

--- What came of sending it.
export type Answer = { IsOk: boolean, Text: string }
--- For staff who look at reports: a button that leads to them, and how many are open.
export type Shortcut = { Open: number, OnActivated: (from: Vector2) -> () }

--- Characters that somebody can add in their own words, next to the longest reason.
local MAX_WORDS = ReportReasons.MAX_LENGTH - 30

local Report = {}

Report.MAX_WORDS = MAX_WORDS

Report.IsOpen = State.value(false)
--- Middle of what opened it, on the screen.
Report.From = State.value(nil :: Vector2?)
--- The user ID of whom it is about, or nil while nobody is chosen.
Report.Target = State.value(nil :: number?)
Report.Search = State.value("")
--- The ID of a reason, or "".
Report.Reason = State.value("")
Report.Words = State.value("")
Report.IsSending = State.value(false)
Report.Answer = State.value(nil :: Answer?)
--- Set by the part of the interface that only staff have.
Report.Shortcut = State.value(nil :: Shortcut?)

--- Counts what was sent, so that an answer doesn't show up in a form that was opened again since.
local sent = 0

function Report.Show(from: Vector2?, userId: number?)
	sent += 1
	State.batch(function()
		Report.From:set(from)
		Report.Target:set(userId)
		Report.Search:set("")
		Report.Reason:set("")
		Report.Words:set("")
		Report.IsSending:set(false)
		Report.Answer:set(nil)
		Report.IsOpen:set(true)
	end)
end

function Report.Close()
	Report.IsOpen:set(false)
end

function Report.Toggle(from: Vector2?)
	if Report.IsOpen:get() then
		Report.Close()
	else
		Report.Show(from)
	end
end

--- Chooses whom it is about, or nobody again. What was written stays.
function Report.Choose(userId: number?)
	State.batch(function()
		Report.Target:set(userId)
		Report.Answer:set(nil)
	end)
end

--- What staff are going to read, or "" while there is nothing to send.
function Report.Compose(id: string, words: string): string
	local reason = ReportReasons.Find(id)
	local own = string.match(words, "^%s*(.-)%s*$") :: string
	if not reason then
		return own
	end
	return if own == "" then reason.Text else `{reason.Text}: {own}`
end

--- Sends it. The answer is in Report.Answer.
function Report.Send()
	local userId = Report.Target:get()
	local text = Report.Compose(Report.Reason:get(), Report.Words:get())
	if not userId or text == "" or Report.IsSending:get() then
		return
	end
	sent += 1
	local own = sent
	State.batch(function()
		Report.IsSending:set(true)
		Report.Answer:set(nil)
	end)
	task.spawn(function()
		local ok, message = Net.Report(userId, text)
		if own == sent then
			State.batch(function()
				Report.IsSending:set(false)
				Report.Answer:set({ IsOk = ok, Text = message })
			end)
		end
	end)
end

return Report
