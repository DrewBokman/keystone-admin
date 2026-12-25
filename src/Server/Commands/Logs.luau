--!strict
--- Commands and data for reading what happened in this server.

local Players = game:GetService("Players")

local Commands = script.Parent
local Filter = require(Commands.Parent.Filter)
local Log = require(Commands.Parent.Log)
local Network = require(Commands.Parent.Network)
local Parser = require(Commands.Parent.Parent.Shared.Parser)
local Permissions = require(Commands.Parent.Permissions)
local Queries = require(Commands.Parent.Queries)
local Registry = require(Commands.Parent.Registry)
local Undo = require(Commands.Parent.Services.Undo)

local MAX_ENTRIES = 100
local MAX_SEARCH = 100
--- See Server/Code/Rights.
local SEE_CODE = "developer.code"
--- Text filter requests running at the same time, so that opening a log can't flood the service.
local FILTER_WORKERS = 10

--- The command that opens each log. Whoever may use it may also read that log, so changing its
--- permission in Config.luau covers the panel too.
local COMMAND_FOR: { [string]: string } =
	{ commands = "logs", chat = "chatlogs", joins = "joinlogs", anticheat = "why" }
local KINDS: { Log.LogName } = { "commands", "chat", "joins", "anticheat" }

--- Text that passed the filter, by log entry. Forgotten together with the entry.
local filtered: { [Log.Entry]: string } = setmetatable({}, { __mode = "k" }) :: any
--- Entries that are being filtered right now.
local pending: { [Log.Entry]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function mayRead(player: Player, kind: string): boolean
	local command = Registry.Find(COMMAND_FOR[kind])
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Whether an entry can contain words someone made up. Commands without free text don't need
--- the filter, which would otherwise hide user IDs and other numbers.
local function hasFreeText(kind: string, entry: Log.Entry): boolean
	-- The anti-cheat only writes in Keystone's own words, and those of the experience's own scripts.
	if kind == "joins" or kind == "anticheat" then
		return false
	elseif kind == "chat" or not entry.Ok then
		return true
	end
	local command = Registry.Find(entry.Command or string.match(entry.Text, "^%S+") or "")
	return not command or Registry.HasFreeText(command)
end

--- Whether a reader may see the code of an entry: their own, and that of people below them, as on the page
--- about code.
local function mayReadCode(reader: Player, entry: Log.Entry): boolean
	local code = entry.Code
	return entry.UserId == reader.UserId
		or (
			code ~= nil
			and Permissions.Has(reader, SEE_CODE)
			and Permissions.GetRole(reader).Level > code.Level
		)
end

--- What everyone else is told about an entry with code.
local function withoutCode(entry: Log.Entry, code: Log.Code): string
	return `{entry.Command or "?"} (code with {code.Length} characters)`
end

--- The text of an entry that a reader may search. Otherwise what they find would tell them what is in it.
local function searchableText(reader: Player, entry: Log.Entry): string
	if entry.Code and not mayReadCode(reader, entry) then
		return withoutCode(entry, entry.Code)
	end
	return entry.Full or entry.Text
end

--- Filters an entry in someone's name, once. Yields.
local function filterEntry(author: Player, entry: Log.Entry)
	while pending[entry] do
		task.wait()
	end
	if not filtered[entry] then
		pending[entry] = true
		filtered[entry] = Filter.ForBroadcast(author, entry.Text) :: any
		pending[entry] = nil
	end
end

--- The line of a command that worked, put together from what the command itself had filtered. Nil when
--- that isn't possible.
local function reuse(author: Player, entry: Log.Entry): string?
	local command = Registry.Find(entry.Command or "")
	if not command or not entry.Ok or entry.Missing then
		return nil
	end
	local last = #command.Args
	for index, arg in command.Args do
		if index < last and (arg.Type == "text" or arg.Type == "string") then
			return nil
		end
	end
	local segment = Parser.Parse(entry.Text, "", Registry.FindArgs)[1]
	local token = segment.Tokens[last + 1]
	if not token then
		return nil
	end
	local typed = if command.Args[last].Type == "text"
		then Parser.Rest(entry.Text, segment, last + 1)
		else token.Value
	local result = Filter.Recall(author, typed)
	if not result or string.sub(entry.Text, -#typed) ~= typed then
		return nil
	end
	return string.sub(entry.Text, 1, -#typed - 1) .. result
end

-- Text is filtered in the name of whoever wrote it, which only works while they are here. Few people read
-- chat in the log, so that waits until someone does. So does what people without a role try, or one of them could keep
-- the service busy with it.
Log.Added:Connect(function(kind, entry, author)
	if kind == "commands" and not entry.IsMinor and not entry.Code and hasFreeText(kind, entry) then
		filtered[entry] = reuse(author, entry) :: any
		task.spawn(filterEntry, author, entry)
	end
end)

--- What a reader may see of an entry. Yields.
local function readableText(reader: Player, kind: string, entry: Log.Entry): string
	if entry.Code then
		return if mayReadCode(reader, entry) then entry.Text else withoutCode(entry, entry.Code)
	elseif entry.UserId == reader.UserId or not hasFreeText(kind, entry) then
		return entry.Text
	end
	-- The service rejects authors who have left, so then the reader has to stand in.
	filterEntry(Players:GetPlayerByUserId(entry.UserId) or reader, entry)
	return filtered[entry] or "(Hidden, because the text filter is not available right now)"
end

--[[
	Query "logs"

	Params:
		Kind    "commands" (default), "chat", "joins" or "anticheat"
		Search  text to look for in names and messages, optional

	Returns:
		Kind     the log that was read
		Kinds    { string }, the logs this player may read. Hide the tabs of others.
		NoText   true for the chat log when Roblox doesn't tell games what people say
		Entries  newest first, at most 100:
			Time    Unix time
			UserId  who it is about
			Name    their username
			Text    what they typed or said, "Joined" and "Left", or what the anti-cheat found or did
			Ok      for commands only: whether it worked
			CutId   when Text is only the beginning: for the query "logentry", which has the rest
			Missing characters after Text that weren't kept
			Ran     for code: where it ran, and as which number
			Note    something that whoever reads it should know
			Undo    for commands of the reader: what "undo" takes behind a # to put back what it did, or true
			        when it was undone

	Entries is empty when the player may not read the log they asked for.
]]
Queries.Define("logs", {
	Permission = "logs.logs",
	Read = function(player, params)
		local kind: Log.LogName = if type(params.Kind) == "string" and COMMAND_FOR[params.Kind]
			then params.Kind :: any
			else "commands"
		local search: string? = nil
		if type(params.Search) == "string" and #params.Search <= MAX_SEARCH then
			search = params.Search
		end

		local kinds = {}
		for _, name in KINDS do
			if mayRead(player, name) then
				table.insert(kinds, name)
			end
		end
		if not table.find(kinds, kind) then
			return { Kind = kind, Kinds = kinds, Entries = {} }
		end

		local found = Log.Read(kind, MAX_ENTRIES, search, function(entry)
			return searchableText(player, entry)
		end)
		local entries = {}
		local nextIndex, running = 1, 0
		local function work()
			while nextIndex <= #found do
				local index = nextIndex
				nextIndex += 1
				local entry = found[index]
				entries[index] = {
					Time = entry.Time,
					UserId = entry.UserId,
					Name = entry.Name,
					Text = readableText(player, kind, entry),
					Ok = entry.Ok,
					CutId = if entry.Full and mayReadCode(player, entry) then entry.Id else nil,
					Missing = if not entry.Code or mayReadCode(player, entry) then entry.Missing else nil,
					Ran = if entry.Code and mayReadCode(player, entry) then entry.Code.Ran else nil,
					Note = entry.Note,
					Undo = if kind == "commands" then Undo.FindEntry(player, entry.Id) else nil,
				}
			end
			running -= 1
		end
		for _ = 1, FILTER_WORKERS do
			running += 1
			task.spawn(work)
		end
		while running > 0 do
			task.wait()
		end
		return {
			Kind = kind,
			Kinds = kinds,
			Entries = entries,
			NoText = if kind == "chat" and Log.IsChatHidden() then true else nil,
		}
	end,
})

--- Query "logentry": all of an entry of the command log whose text was cut. Params: Id, from CutId.
--- Returns Text and Missing, or nothing in it when the entry was forgotten.
Queries.Define("logentry", {
	Permission = "logs.logs",
	Read = function(player, params)
		local entry = if type(params.Id) == "number" then Log.Find("commands", params.Id) else nil
		if not entry or not mayRead(player, "commands") or not mayReadCode(player, entry) then
			return {}
		end
		return { Text = entry.Full or entry.Text, Missing = entry.Missing }
	end,
})

local function opener(kind: Log.LogName): (Registry.Context, string?) -> string?
	return function(context, search)
		-- Kind uses the same names as the "logs" query.
		Network.Push(context.Executor, "open", { Page = "logs", Tab = kind, Search = search })
		return nil
	end
end

local SEARCH = {
	Name = "search",
	Type = "text",
	Description = "Only show entries containing this",
	Optional = true,
	MaxLength = MAX_SEARCH,
}

return {
	{
		Name = "logs",
		Aliases = { "cmdlogs" },
		Category = "Logs",
		Description = "Shows the commands used in this server.",
		Args = { SEARCH },
		Undo = "nothing",
		Run = opener("commands"),
	},
	{
		Name = "chatlogs",
		Aliases = { "clogs" },
		Category = "Logs",
		Description = "Shows what was said in this server, as long as Roblox lets games know.",
		Args = { SEARCH },
		Undo = "nothing",
		Run = opener("chat"),
	},
	{
		Name = "joinlogs",
		Aliases = { "jlogs" },
		Category = "Logs",
		Description = "Shows who joined and left this server.",
		Args = { SEARCH },
		Undo = "nothing",
		Run = opener("joins"),
	},
} :: { Registry.Definition }
