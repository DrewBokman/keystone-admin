--!strict
--[[
	What a player can choose from when they report somebody, so that nobody has to write anything. A report has the
	Id of one of these, or words of its own.
]]

export type Reason = {
	Id: string,
	Label: string,
	--- What staff read.
	Text: string,
}

local ReportReasons = {}

--- In the order they are shown.
ReportReasons.All = {
	{ Id = "cheating", Label = "Cheating", Text = "Cheating or exploiting" },
	{ Id = "mean", Label = "Being mean", Text = "Being mean to others" },
	{ Id = "ruining", Label = "Ruining the game", Text = "Ruining the game for others" },
	{ Id = "spam", Label = "Spam", Text = "Spam" },
	{ Id = "scam", Label = "Scamming", Text = "Scamming others" },
	{ Id = "look", Label = "Bad name or look", Text = "Bad name or look" },
} :: { Reason }

--- Characters of what somebody writes about it.
ReportReasons.MAX_LENGTH = 150

--- The reason with an ID, or that somebody typed out in any case.
function ReportReasons.Find(text: string): Reason?
	local wanted = string.lower(text)
	for _, reason in ReportReasons.All do
		if
			reason.Id == wanted
			or string.lower(reason.Label) == wanted
			or string.lower(reason.Text) == wanted
		then
			return reason
		end
	end
	return nil
end

return ReportReasons
