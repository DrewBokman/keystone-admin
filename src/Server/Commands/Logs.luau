--!strict
--- Commands and data for reading what happened in this server.

local Commands = script.Parent
local Filter = require(Commands.Parent.Filter)
local Keystone = Commands.Parent.Parent
local Log = require(Commands.Parent.Log)
local Network = require(Commands.Parent.Network)
local Parser = require(Keystone.Shared.Parser)
local Permissions = require(Commands.Parent.Permissions)
local Queries = require(Commands.Parent.Queries)
local Registry = require(Commands.Parent.Registry)

local MAX_ENTRIES = 100
local MAX_SEARCH = 100
--- Text filter requests running at the same time, so that opening a log can't flood the service.
local FILTER_WORKERS = 10

--- The command that opens each log. Whoever may use it may also read that log, so changing its
--- permission in Config.luau covers the panel too.
local COMMAND_FOR: { [string]: string } = { commands = "logs", chat = "chatlogs", joins = "joinlogs" }
local KINDS: { Log.LogName } = { "commands", "chat", "joins" }

--- Text that passed the filter, by log entry. Forgotten together with the entry.
local filtered: { [Log.Entry]: string } = setmetatable({}, { __mode = "k" }) :: any

local function mayRead(player: Player, kind: string): boolean
	local command = Registry.Find(COMMAND_FOR[kind])
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Whether an entry can contain words someone made up. Commands without free text don't need
--- the filter, which would otherwise hide user IDs and other numbers.
local function hasFreeText(kind: string, entry: Log.Entry): boolean
	if kind == "joins" then
		return false
	elseif kind == "chat" or not entry.Ok then
		return true
	end
	local command = Registry.Find(string.match(entry.Text, "^%S+") or "")
	if not command then
		return true
	end
	for _, arg in command.Args do
		if arg.Type == "text" or arg.Type == "string" or arg.Type == "code" then
			return true
		end
	end
	return false
end

--- Whether an entry is code and its reader may see that as it was typed.
local function mayReadCode(reader: Player, entry: Log.Entry): boolean
	return Parser.TakesCode(Registry.FindArgs(string.match(entry.Text, "^%S+") or ""))
		and Permissions.Has(reader, "developer.code")
end

--- What a reader may see of an entry. Yields.
local function readableText(reader: Player, kind: string, entry: Log.Entry): string
	if entry.UserId == reader.UserId or not hasFreeText(kind, entry) or mayReadCode(reader, entry) then
		return entry.Text
	end
	if filtered[entry] then
		return filtered[entry]
	end
	-- Filtered on behalf of the reader, since the service rejects authors who have left.
	local text = Filter.ForBroadcast(reader, entry.Text)
	if not text then
		return "(Hidden, because the text filter is not available right now)"
	end
	filtered[entry] = text
	return text
end

--[[
	Query "logs"

	Params:
		Kind    "commands" (default), "chat" or "joins"
		Search  text to look for in names and messages, optional

	Returns:
		Kind     the log that was read
		Kinds    { string }, the logs this player may read. Hide the tabs of others.
		Entries  newest first, at most 100:
			Time    Unix time
			UserId  who it is about
			Name    their username
			Text    what they typed or said, or "Joined" and "Left"
			Ok      for commands only: whether it worked
			CutId   when Text is only the beginning: for the query "logentry", which has the rest

	Entries is empty when the player may not read the log they asked for.
]]
Queries.Define("logs", {
	Permission = "logs.logs",
	Read = function(player, params)
		local kind: Log.LogName = if params.Kind == "chat" or params.Kind == "joins"
			then params.Kind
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

		local found = Log.Read(kind, MAX_ENTRIES, search)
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
					CutId = if entry.Full
							and (entry.UserId == player.UserId or mayReadCode(player, entry))
						then entry.Id
						else nil,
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
		return { Kind = kind, Kinds = kinds, Entries = entries }
	end,
})

--- Query "logentry": all of an entry of the command log whose text was cut. Params: Id, from CutId.
--- Returns Text, or nothing in it when the entry was forgotten.
Queries.Define("logentry", {
	Permission = "logs.logs",
	Read = function(player, params)
		local entry = if type(params.Id) == "number" then Log.Find("commands", params.Id) else nil
		if
			not entry
			or not mayRead(player, "commands")
			or not (entry.UserId == player.UserId or mayReadCode(player, entry))
		then
			return {}
		end
		return { Text = entry.Full or entry.Text }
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
		Run = opener("commands"),
	},
	{
		Name = "chatlogs",
		Aliases = { "clogs" },
		Category = "Logs",
		Description = "Shows what was said in this server.",
		Args = { SEARCH },
		Run = opener("chat"),
	},
	{
		Name = "joinlogs",
		Aliases = { "jlogs" },
		Category = "Logs",
		Description = "Shows who joined and left this server.",
		Args = { SEARCH },
		Run = opener("joins"),
	},
} :: { Registry.Definition }
