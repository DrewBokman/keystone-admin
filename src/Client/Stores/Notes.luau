--!strict
--- The private notes of staff about one person at a time, for every page that shows them. What is being typed about
--- somebody stays while the panel is closed.

local Query = require(script.Parent.Query)
local State = require(script.Parent.Parent.Core.State)

--- As the "notes" query gives them.
export type Note = {
	Number: number,
	Text: string,
	ByName: string,
	At: number,
	Pinned: boolean,
	CanChange: boolean,
}

local Notes = {}

--- Bytes that can be typed, about as many as the server takes characters.
Notes.MAX_LENGTH = 300

--- Seconds between two people, below which somebody goes through a list with the arrow keys.
local PAUSE = 0.25

--- Described above the Queries.Define in Server/Commands/Notes.
Notes.About = Query.new("notes")

--- By user ID, what somebody began to write.
local drafts: { [number]: State.State<string> } = {}
local lastAsked = 0

--- Asks what is known about somebody.
function Notes.Load(userId: number)
	local now = os.clock()
	if now - lastAsked < PAUSE then
		Notes.About.LoadSoon({ UserId = userId })
	else
		Notes.About.Load({ UserId = userId })
	end
	lastAsked = now
end

function Notes.Draft(userId: number): State.State<string>
	local draft = drafts[userId]
	if not draft then
		-- Only those with something in them are worth keeping.
		for other, text in drafts do
			if text:get() == "" then
				drafts[other] = nil
			end
		end
		draft = State.value("")
		drafts[userId] = draft
	end
	return draft
end

return Notes
