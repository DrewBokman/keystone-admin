--!strict
--[[
	Private notes that staff write about players, such as "Warned him about spawn camping, he said sorry". They are saved,
	so staff see them in every server.

	Who sees a note:

	  * Never whom it is about, whatever role they have. They aren't told that there is one, either.
	  * Only staff with the permission whose role is higher than that of the person now, and higher than the one that the
	    person had when the note was written. So what was written about an admin doesn't turn up for moderators once that
	    admin has lost the role.

	Everybody else is answered as if nothing was known, in the same words whether there are notes or not. Nor do notes show
	in the command log or the Remote Spy, since people can read those whom a note is about.

	Whoever wrote a note can change it, and so can a higher role than they had then. Text is filtered before it is saved,
	and again for who reads it.

	Pinned notes are shown to staff who may see them when the person joins their server.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Bus = require("@Server/Bus")
local Filter = require("@Server/Filter")
local Names = require("@Server/Names")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Settings = require("@Server/Settings")
local States = require("@Server/Services/States")
local Store = require("@Server/Store")

--- Lets staff read and write notes.
local VIEW = "moderation.notes"
local PREFIX = "notes/"
--- The message to other servers that what is pinned about somebody changed, or that all notes about them are gone.
local CHANGED = "notes"
--- Seconds after somebody got their role until they are told what is pinned about those who are here.
local ARRIVE_SECONDS = 7
local SHOWN_SECONDS = 14
--- Seconds after which staff are told again about somebody who left and came back. Otherwise a player could cover their
--- screens with it.
local AGAIN_SECONDS = 300
--- Characters of a note in a notice, and people in one that is about several.
local MAX_SHOWN = 160
local MAX_NAMED = 3
--- A level that no role is above. A data store can't keep infinity.
local NOBODY = 2 ^ 40

export type Note = {
	--- Stays the same, also when it is taken away and put back.
	Id: string,
	--- For people to say which one they mean. Never used again for another note about the same person.
	Number: number,
	Text: string,
	--- User ID of who wrote it, and the level of their role then.
	By: number,
	ByLevel: number,
	At: number,
	--- The level of the role that the person had whom it is about.
	Level: number,
	Pinned: boolean?,
}

--- As somebody may see it.
export type View = {
	Number: number,
	Text: string,
	ByName: string,
	At: number,
	Pinned: boolean,
	--- Whether they can remove and pin it.
	CanChange: boolean,
}

local Notes = {}

Notes.VIEW = VIEW
--- Characters of one note.
Notes.MAX_LENGTH = 300
--- Notes about one person that a member of staff can see before they have to remove one, and how many can be pinned.
Notes.MOST = 20
Notes.MOST_PINNED = 3

--- Pinned notes about those who are in this server.
local pinned: { [Player]: { Note } } = {}
--- Staff who were told what is pinned about those who were here before them.
local greeted: { [Player]: "soon" | "done" } = {}
--- When staff were told about somebody who joined, by user ID and os.clock.
local toldAt: { [number]: number } = {}

------------------------------------------------------------------------------------- saved data

type Saved = { Last: number, List: { Note } }

local function read(value: any): Saved
	local saved = if type(value) == "table" then value else {}
	local list: { Note } = {}
	for _, note in if type(saved.List) == "table" then saved.List else {} do
		if type(note) == "table" and type(note.Id) == "string" and type(note.Text) == "string" then
			table.insert(list, {
				Id = note.Id,
				Number = tonumber(note.Number) or 0,
				Text = note.Text,
				By = Names.ReadId(note.By),
				-- Without one it is only for the highest role to touch and to see.
				ByLevel = tonumber(note.ByLevel) or NOBODY,
				At = tonumber(note.At) or 0,
				Level = tonumber(note.Level) or NOBODY,
				Pinned = if note.Pinned == true then true else nil,
			})
		end
	end
	return { Last = tonumber(saved.Last) or 0, List = list }
end

--- Takes over what is pinned about somebody who is here.
local function keepPinned(userId: number, list: { Note })
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	local own = {}
	for _, note in list do
		if note.Pinned then
			table.insert(own, note)
		end
	end
	pinned[player] = if #own > 0 then own else nil
end

--- Which notes are pinned, to notice when that changes.
local function pinnedIds(list: { Note }): string
	local ids = {}
	for _, note in list do
		if note.Pinned then
			table.insert(ids, note.Id)
		end
	end
	return table.concat(ids, " ")
end

--- Changes the notes about somebody. The change returns a sentence when it can't be done. Returns whether it was done, and
--- that sentence or one that saving failed. Yields.
local function change(userId: number, apply: (saved: Saved) -> string?): (boolean, string?)
	local refusal: string?, hasNews = nil, false
	local ok, value = Store.Update(PREFIX .. userId, function(current)
		local saved = read(current)
		local before = pinnedIds(saved.List)
		refusal = apply(saved)
		hasNews = before ~= pinnedIds(saved.List)
		return if refusal then nil else saved
	end, userId)
	if not ok then
		return false, "The notes could not be saved. Try again in a moment."
	elseif refusal then
		return false, refusal
	end
	keepPinned(userId, read(value).List)
	if hasNews then
		-- They can be in another server than whoever changes it.
		task.spawn(Bus.Send, CHANGED, { UserId = userId })
	end
	return true, nil
end

--- Notes, which only the data store has. The commands say with Undo.Note what they did.
States.Define("Notes", {
	Of = "user",
	Loose = true,
	Read = function()
		return {}
	end,
	Put = function(userId: number, id: string, before: Note?, after: Note?)
		return change(userId, function(saved)
			local place: number? = nil
			for index, note in saved.List do
				place = if note.Id == id then index else place
			end
			if not before then
				if place then
					table.remove(saved.List, place)
				end
			elseif place then
				saved.List[place].Pinned = before.Pinned
			elseif after then
				-- It was only pinned or unpinned. Who removed it meanwhile wanted it gone.
				return "Somebody has removed that note since."
			elseif saved.Last < before.Number then
				-- Numbers only begin again after ;eraseuser.
				return "All notes about them were deleted since, so that one stays gone."
			else
				table.insert(saved.List, before)
				table.sort(saved.List, function(a: Note, b: Note)
					return a.Number < b.Number
				end)
			end
			return nil
		end)
	end,
})

------------------------------------------------------------------------------------- who may see them

--- Whether somebody with this role may see a note about a person with that level.
local function maySee(role: Permissions.Role, level: number, note: Note): boolean
	return role.Level > level and (role.Level > note.Level or role == Permissions.GetRoles()[1])
end

--- Whether somebody may remove and pin a note that they see.
local function mayChange(reader: Player, note: Note): boolean
	local role = Permissions.GetRole(reader)
	return note.By == reader.UserId or role.Level > note.ByLevel or role == Permissions.GetRoles()[1]
end

--- The level of the role of whom notes are about, for somebody who may have notes about them, or nil and why not. It never
--- depends on whether there are any. The third result says that it couldn't be found out. Yields.
function Notes.Check(reader: Player, userId: number): (number?, string?, boolean?)
	if reader.UserId == userId then
		return nil, "Notes about you are only for others on your team to see.", false
	end
	local role, _, isCertain = Permissions.ResolveUser(userId)
	if isCertain and Permissions.GetRole(reader).Level > role.Level then
		return role.Level, nil, false
	end
	local _, reason = Permissions.CanManageUser(reader, userId)
	return nil, reason or "Their role could not be checked right now. Try again in a moment.", not isCertain
end

--- The notes about somebody that a reader may see: pinned ones first, and the newest first among those that are the same.
--- Nil and why not when there is no answer. IsClosed says that they may not have any about this person. Yields.
function Notes.List(reader: Player, userId: number): ({ View }?, string?, boolean?)
	local level, reason, isUnsure = Notes.Check(reader, userId)
	if not level then
		return nil, reason, not isUnsure
	end
	local ok, value = Store.Get(PREFIX .. userId)
	if not ok then
		return nil, "The notes could not be loaded. Try again in a moment.", false
	end
	local role = Permissions.GetRole(reader)
	local seen: { Note } = {}
	local authors, texts = {}, {}
	for _, note in read(value).List do
		if maySee(role, level, note) then
			table.insert(seen, note)
			table.insert(authors, note.By)
			table.insert(texts, note.Text)
		end
	end
	table.sort(seen, function(a: Note, b: Note)
		if a.Pinned ~= b.Pinned then
			return a.Pinned == true
		end
		return a.Number > b.Number
	end)
	local names, shown = Names.Of(authors), Filter.Saved(reader, texts)
	local views: { View } = {}
	for _, note in seen do
		table.insert(views, {
			Number = note.Number,
			Text = shown[note.Text] or Filter.HIDDEN,
			ByName = names[note.By],
			At = note.At,
			Pinned = note.Pinned == true,
			CanChange = mayChange(reader, note),
		})
	end
	return views, nil, nil
end

------------------------------------------------------------------------------------- changing them

--- Writes a note. The text has to be filtered already. Returns it, or nil and why not. Yields.
function Notes.Add(by: Player, userId: number, text: string): (Note?, string?)
	local level, reason = Notes.Check(by, userId)
	if not level then
		return nil, reason
	end
	local role = Permissions.GetRole(by)
	local note: Note = {
		Id = HttpService:GenerateGUID(false),
		Number = 0,
		Text = text,
		By = by.UserId,
		ByLevel = role.Level,
		At = os.time(),
		Level = level,
	}
	local ok, problem = change(userId, function(saved)
		local count = 0
		for _, other in saved.List do
			-- Those that they can't see don't take their room, or they would learn of them.
			count += if maySee(role, level, other) then 1 else 0
		end
		if count >= Notes.MOST then
			return `There are {Notes.MOST} notes about them already. Remove one that nobody needs any more first.`
		end
		note.Number = saved.Last + 1
		saved.Last = note.Number
		table.insert(saved.List, note)
		return nil
	end)
	return if ok then note else nil, problem
end

--- Finds a note that somebody wants to change, for within a change: the one with a number, or without that the newest that
--- they see. With isPinned that is the newest one which is pinned or isn't. Returns its place, or nil and why not.
local function findFor(
	by: Player,
	level: number,
	saved: Saved,
	number: number?,
	isPinned: boolean?
): (number?, string?)
	local role, index = Permissions.GetRole(by), nil :: number?
	for place, note in saved.List do
		local isMeant = if number
			then note.Number == number
			else (isPinned == nil or (note.Pinned == true) == isPinned)
				and (not index or note.Number > saved.List[index].Number)
		if isMeant and maySee(role, level, note) then
			index = place
		end
	end
	if not index then
		return nil,
			if number
				then `There is no note {number} about them. Use notes to see them.`
				elseif isPinned == nil then "There are no notes about them."
				elseif isPinned then "No note about them is pinned."
				else "There is no note about them that could be pinned."
	elseif not mayChange(by, saved.List[index]) then
		return nil, "Only whoever wrote that note, or somebody with a higher role, can change it."
	end
	return index, nil
end

--- Removes a note by its number, or the newest. Returns it, or nil and why not. Yields.
function Notes.Remove(by: Player, userId: number, number: number?): (Note?, string?)
	local level, reason = Notes.Check(by, userId)
	if not level then
		return nil, reason
	end
	local removed: Note? = nil
	local ok, problem = change(userId, function(saved)
		local index, refusal = findFor(by, level, saved, number)
		if not index then
			return refusal
		end
		removed = table.remove(saved.List, index)
		return nil
	end)
	return if ok then removed else nil, problem
end

--- Pins a note, or lets go of it: the one with a number, or the newest that it can be done with. Returns what it was before
--- and is now, or nil and why not. Yields.
function Notes.SetPinned(
	by: Player,
	userId: number,
	number: number?,
	isPinned: boolean
): (Note?, Note?, string?)
	local level, reason = Notes.Check(by, userId)
	if not level then
		return nil, nil, reason
	end
	local before: Note?, after: Note? = nil, nil
	local ok, problem = change(userId, function(saved)
		local index, refusal = findFor(by, level, saved, number, not isPinned)
		if not index then
			return refusal
		end
		local role, count = Permissions.GetRole(by), 0
		for _, note in saved.List do
			count += if note.Pinned and maySee(role, level, note) then 1 else 0
		end
		local note = saved.List[index]
		if (note.Pinned == true) == isPinned then
			return if isPinned then "That note is pinned already." else "That note isn't pinned."
		elseif isPinned and count >= Notes.MOST_PINNED then
			return `{Notes.MOST_PINNED} notes about them are pinned already. Unpin one first.`
		end
		before = table.clone(note)
		note.Pinned = if isPinned then true else nil
		after = table.clone(note)
		return nil
	end)
	if not ok then
		return nil, nil, problem
	end
	return before, after, nil
end

--- Deletes all notes about somebody. Returns whether that worked. Yields.
function Notes.Erase(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	if player then
		pinned[player] = nil
	end
	local isRemoved = Store.Remove(PREFIX .. userId)
	task.spawn(Bus.Send, CHANGED, { UserId = userId })
	return isRemoved
end

------------------------------------------------------------------------------------- telling staff

--- What is pinned about somebody who is here, as far as a member of staff may see it.
local function pinnedFor(reader: Player, player: Player): { Note }
	if
		reader == player
		or not pinned[player]
		or not Permissions.IsKnown(player)
		or not Permissions.Has(reader, VIEW)
	then
		return {}
	end
	local role, level = Permissions.GetRole(reader), Permissions.GetRole(player).Level
	local found = {}
	for _, note in pinned[player] do
		if maySee(role, level, note) then
			table.insert(found, note)
		end
	end
	return found
end

--- The beginning of a longer text.
local function shorten(text: string): string
	local cut = if (utf8.len(text) or 0) > MAX_SHOWN then utf8.offset(text, MAX_SHOWN) else nil
	return if cut then `{string.sub(text, 1, cut - 1)}...` else text
end

--- Tells one member of staff what is pinned about people. Yields for the filter.
local function tell(reader: Player, players: { Player })
	local about: { Player } = {}
	local first: { Note } = {}
	for _, player in players do
		local notes = pinnedFor(reader, player)
		if #notes > 0 then
			table.insert(about, player)
			first = if #about == 1 then notes else first
		end
	end
	if #about == 0 then
		return
	end
	local title, text
	if #about == 1 then
		local note = first[#first]
		local shown = Filter.Saved(reader, { note.Text })[note.Text] or Filter.HIDDEN
		title = `Pinned note about {about[1].DisplayName}`
		text = shorten(shown)
		if #first > 1 then
			text ..= `\nAnd {#first - 1} more.`
		end
	else
		local names = {}
		for index = 1, math.min(#about, MAX_NAMED) do
			table.insert(names, about[index].DisplayName)
		end
		if #about > MAX_NAMED then
			table.insert(names, `{#about - MAX_NAMED} more`)
		end
		title, text = `{#about} players here have pinned notes`, table.concat(names, ", ")
	end
	-- The filter takes a moment, in which roles can change and the note can go.
	local isStill = false
	for _, note in pinnedFor(reader, about[1]) do
		isStill = isStill or note.Id == first[#first].Id
	end
	if reader.Parent ~= Players or not isStill then
		return
	end
	Network.Push(reader, "toast", {
		Kind = "info",
		Title = title,
		Text = text,
		Duration = SHOWN_SECONDS,
		-- What it is about, see Client/Stores/NoteNotices.
		UserId = if #about == 1 then about[1].UserId else 0,
		IsNote = true,
	})
end

--- Says once what is pinned about those who are here, for somebody who can see it now.
local function greet(reader: Player)
	if greeted[reader] or reader.Parent ~= Players or not Permissions.Has(reader, VIEW) then
		return
	end
	greeted[reader] = "soon"
	task.delay(ARRIVE_SECONDS, function()
		if reader.Parent ~= Players then
			return
		end
		greeted[reader] = "done"
		if Settings.Moderation.NotesOnJoin then
			local others = {}
			for player in pinned do
				table.insert(others, player)
			end
			tell(reader, others)
		end
	end)
end

--- Another server changed what is pinned about somebody, who can be here. Yields.
local function reload(payload: any)
	local userId = if type(payload) == "table" then payload.UserId else nil
	local player = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	if player and Settings.Moderation.NotesOnJoin then
		local ok, value = Store.Get(PREFIX .. player.UserId)
		-- Rather nothing than something that may be deleted.
		keepPinned(player.UserId, if ok then read(value).List else {})
	end
end

--- Looks up what is pinned about somebody who joined, and tells staff who are here. Yields.
local function arrive(player: Player)
	if not Settings.Moderation.NotesOnJoin then
		return
	end
	local ok, value = Store.Get(PREFIX .. player.UserId)
	if not ok or player.Parent ~= Players then
		return
	end
	keepPinned(player.UserId, read(value).List)
	if not pinned[player] then
		return
	end
	-- Without their role nobody could tell which staff may see it.
	Permissions.AwaitRole(player)
	if player.Parent ~= Players then
		return
	end
	local now = os.clock()
	for userId, at in toldAt do
		if now - at >= AGAIN_SECONDS then
			toldAt[userId] = nil
		end
	end
	if toldAt[player.UserId] then
		return
	end
	toldAt[player.UserId] = now
	for _, reader in Players:GetPlayers() do
		-- Whoever hasn't been greeted yet hears of all of them together.
		if greeted[reader] == "done" then
			task.spawn(tell, reader, { player })
		end
	end
end

--- Follows who comes and goes. Called once.
function Notes.Start()
	Bus.On(CHANGED, reload)
	Permissions.RoleChanged:Connect(greet)
	Players.PlayerAdded:Connect(arrive)
	Players.PlayerRemoving:Connect(function(player)
		pinned[player], greeted[player] = nil, nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(arrive, player)
	end
end

return Notes
