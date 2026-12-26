--!strict
--[[
	Private notes about players. Services/Notes.luau has who sees them.

	All of these commands are private, as reports are: the command log would tell people who read it that there is a note
	about somebody, and that can be themselves.
]]

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Duration = require(Server.Parent.Shared.Duration)
local Filter = require(Server.Filter)
local Network = require(Server.Network)
local Notes = require(Server.Services.Notes)
local Permissions = require(Server.Permissions)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Undo = require(Server.Services.Undo)

type Context = Registry.Context
type User = Arguments.User

local CATEGORY = "Moderation"
--- Largest whole number that is exact. No user ID gets close.
local MAX_USER_ID = 2 ^ 53

--[[
	Query "notes"

	Params:
		UserId  whom they are about, in this server or not

	Returns:
		UserId
		Notes     those that the reader may see, pinned ones first, then the newest first:
			Number, Text, ByName, At, Pinned
			CanChange  whether the reader can remove and pin it
		IsClosed  true when the reader may not have notes about this person. It is the same whether there are any
		Problem   a sentence to show when they could not be loaded, else missing
]]
Queries.Define("notes", {
	Permission = Notes.VIEW,
	Read = function(reader, params)
		local userId = params.UserId
		-- NaN and infinity fail the remainder check.
		if type(userId) ~= "number" or userId % 1 ~= 0 or math.abs(userId) > MAX_USER_ID then
			return { Problem = "That is not a user ID." }
		end
		local notes, problem, isClosed = Notes.List(reader, userId)
		return {
			UserId = userId,
			Notes = notes or {},
			IsClosed = isClosed,
			Problem = if isClosed then nil else problem,
		}
	end,
})

local USER = { Name = "user", Type = "user", Description = "Username or user ID" }
local NUMBER = {
	Name = "number",
	Type = "integer",
	Description = "The number shown by the notes command",
	Optional = true,
	Min = 1,
}

--- Fails when it isn't certain enough who is meant.
local function checkUser(context: Context, user: User)
	local unsure = Arguments.WhyUnsure(user, context.FromChat)
	if unsure then
		context:Fail(unsure)
	end
end

--- Pins a note or lets go of it, and notes that for undoing it. Returns its number.
local function setPinned(
	context: Context,
	command: string,
	user: User,
	number: number?,
	isPinned: boolean
): number
	checkUser(context, user)
	local before, after, problem = Notes.SetPinned(context.Executor, user.UserId, number, isPinned)
	if not before or not after then
		context:Fail(problem or "That didn't work. Try again in a moment.")
	end
	local note = before :: Notes.Note
	Undo.Note(context.Step, command, "Notes", user.UserId, note.Id, before, after)
	return note.Number
end

return {
	{
		Name = "note",
		Aliases = { "addnote" },
		Category = CATEGORY,
		Permission = Notes.VIEW,
		Description = "Saves a private note about someone, which only staff above them can read.",
		Args = {
			USER,
			{
				Name = "text",
				Type = "text",
				Description = "For your team. No private details, such as real names",
				MaxLength = Notes.MAX_LENGTH,
			},
		},
		IsDiscreet = true,
		Undo = { "Notes" },
		Run = function(context: Context, user: User, text: string): string?
			checkUser(context, user)
			-- Before the filter, which takes longer.
			local level, reason = Notes.Check(context.Executor, user.UserId)
			if not level then
				context:Fail(reason or "You can't do that to them.")
			end
			local plain = string.match(string.gsub(text, "%s+", " "), "^%s*(.-)%s*$") :: string
			if plain == "" then
				context:Fail("Write what your team should know about them.")
			end
			local filtered, problem = Filter.ForBroadcast(context.Executor, plain)
			if not filtered then
				context:Fail(`Nothing was saved. {problem}`)
			elseif not Permissions.Has(context.Executor, Notes.VIEW) then
				context:Fail("Your role changed in the meantime, so nothing was saved.")
			end
			local note, refusal = Notes.Add(context.Executor, user.UserId, filtered :: string)
			if not note then
				context:Fail(refusal or "That didn't work. Try again in a moment.")
			end
			local saved = note :: Notes.Note
			Undo.Note(context.Step, "note", "Notes", user.UserId, saved.Id, nil, saved)
			return `Saved note {saved.Number} about {user.Name}. They can't see it.`
		end,
	},
	{
		Name = "notes",
		Category = CATEGORY,
		Permission = Notes.VIEW,
		Description = "Shows the private notes of your team about someone.",
		Args = { USER },
		IsDiscreet = true,
		Undo = "nothing",
		Run = function(context: Context, user: User): string?
			local notes, problem = Notes.List(context.Executor, user.UserId)
			if not notes then
				context:Fail(problem or "The notes could not be loaded. Try again in a moment.")
			end
			local rows = {}
			for _, note in notes :: { Notes.View } do
				local age = Duration.Format(os.time() - note.At)
				-- The right column has more room, and what they wrote matters most.
				table.insert(rows, {
					Label = `{note.Number}. {note.ByName}`,
					Detail = `{note.Text} ({if note.Pinned then "pinned, " else ""}{age} ago)`,
				})
			end
			Network.ShowList(context.Executor, {
				Title = `Notes about {user.Name}`,
				Rows = rows,
				Empty = `There are no notes about {user.Name}.`,
			})
			return nil
		end,
	},
	{
		Name = "unnote",
		Aliases = { "removenote", "deletenote" },
		Category = CATEGORY,
		Permission = Notes.VIEW,
		Description = "Removes a note of yours or a lower role, the newest one unless you give a number.",
		Args = { USER, NUMBER },
		IsDiscreet = true,
		Undo = { "Notes" },
		Run = function(context: Context, user: User, number: number?): string?
			checkUser(context, user)
			local note, problem = Notes.Remove(context.Executor, user.UserId, number)
			if not note then
				context:Fail(problem or "That didn't work. Try again in a moment.")
			end
			local removed = note :: Notes.Note
			Undo.Note(context.Step, "unnote", "Notes", user.UserId, removed.Id, removed, nil)
			return `Removed note {removed.Number} about {user.Name}.`
		end,
	},
	{
		Name = "pinnote",
		Category = CATEGORY,
		Permission = Notes.VIEW,
		Description = "Shows a note to staff when that player joins, the newest one unless you give a number.",
		Args = { USER, NUMBER },
		IsDiscreet = true,
		Undo = { "Notes" },
		Run = function(context: Context, user: User, number: number?): string?
			local pinned = setPinned(context, "pinnote", user, number, true)
			return `Pinned note {pinned} about {user.Name}.`
		end,
	},
	{
		Name = "unpinnote",
		Category = CATEGORY,
		Permission = Notes.VIEW,
		Description = "Unpins a note, the newest one unless you give a number. It stays in the list.",
		Args = { USER, NUMBER },
		IsDiscreet = true,
		Undo = { "Notes" },
		Run = function(context: Context, user: User, number: number?): string?
			local unpinned = setPinned(context, "unpinnote", user, number, false)
			return `Note {unpinned} about {user.Name} isn't pinned any more.`
		end,
	},
} :: { Registry.Definition }
