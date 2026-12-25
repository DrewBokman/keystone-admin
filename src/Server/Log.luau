--!strict
--- Recent activity in this server. Each log keeps the newest entries and forgets the rest.

local Keystone = script.Parent.Parent
local Cut = require(Keystone.Shared.Cut)
local Settings = require(script.Parent.Settings)
local Signal = require(Keystone.Shared.Signal)

--- What is known about a command that ran or saved code.
export type Code = {
	--- Characters of the code in it.
	Length: number,
	--- The level of the author's role back then. Others only see the code with a higher one.
	Level: number,
	--- Where it ran, and as which numbers.
	Ran: string?,
}

export type Entry = {
	--- Goes up with each entry of any log.
	Id: number,
	--- Unix time.
	Time: number,
	UserId: number,
	Name: string,
	Text: string,
	--- All of it, when Text is only the beginning. That happens with code.
	Full: string?,
	--- Characters after Text that weren't kept.
	Missing: number?,
	--- Set for command entries.
	Ok: boolean?,
	--- Name of the command, whatever alias or quotes were typed. Nil when it was refused.
	Command: string?,
	Code: Code?,
	--- From someone without a role, or refused because they may not use it.
	IsMinor: boolean?,
	--- Something that whoever reads it should know.
	Note: string?,
}

export type LogName = "commands" | "chat" | "joins" | "anticheat"

--- What to add besides who and what.
export type More = {
	Command: string?,
	Code: Code?,
	--- From someone without a role, or refused because they may not use it.
	IsMinor: boolean?,
	--- What ran it, if that wasn't somebody typing it.
	Note: string?,
}

local Log = {}

--- Fires with a new entry and its author, who is still here at that moment or has a stand-in.
Log.Added = Signal.new() :: Signal.Signal<LogName, Entry, Player>

--- Characters of an entry in a list, and of one that hardly matters.
local SHOWN_LENGTH = 600
local MINOR_LENGTH = 200
--- Characters of code that are kept for all entries together.
local MAX_CODE = 4000000

--- The command log keeps code, and what people without a role try, apart. So nobody can push out a more
--- important entry by typing nonsense.
local logs: { [string]: { Entry } } =
	{ commands = {}, commandsWithCode = {}, minorCommands = {}, chat = {}, joins = {}, anticheat = {} }
local PARTS: { [LogName]: { string } } = {
	commands = { "commands", "commandsWithCode", "minorCommands" },
	chat = { "chat" },
	joins = { "joins" },
	anticheat = { "anticheat" },
}

local lastId = 0
--- Whether Roblox has given the text of a message, and whether it has given an empty one instead.
local hasChatText, hasEmptyChat = false, false

--- Says something about whoever runs a command, for its Note. Set by Server/Code/Runs.
Log.NoteFor = nil :: ((player: Player) -> string?)?

--- Forgets the oldest code when there is too much of it.
local function trimCode()
	local total = 0
	local entries = logs.commandsWithCode
	for index = #entries, 1, -1 do
		local entry = entries[index]
		total += #(entry.Full or "")
		if total > MAX_CODE and entry.Full then
			entry.Missing = #entry.Full - SHOWN_LENGTH
			entry.Full = nil
		end
	end
end

--- Adds an entry and returns it, for setting Ok once that is known.
function Log.Add(name: LogName, player: Player, text: string, ok: boolean?, more: More?): Entry
	local extra: More = more or {}
	local part: string = name
	if name == "commands" and extra.Code then
		part = "commandsWithCode"
	elseif name == "commands" and extra.IsMinor then
		part = "minorCommands"
	end
	local shown = if part == "minorCommands" then MINOR_LENGTH else SHOWN_LENGTH
	local isCut = #text > shown
	lastId += 1
	local entry: Entry = {
		Id = lastId,
		Time = os.time(),
		UserId = player.UserId,
		Name = player.Name,
		Text = if isCut then `{Cut(text, shown)}...` else text,
		Full = if isCut and extra.Code then text else nil,
		Missing = if isCut and not extra.Code then #text - shown else nil,
		Ok = ok,
		Command = extra.Command,
		Code = extra.Code,
		IsMinor = extra.IsMinor,
		Note = extra.Note or (if name == "commands" and Log.NoteFor then Log.NoteFor(player) else nil),
	}
	local entries = logs[part]
	table.insert(entries, entry)
	-- Trim in batches so that a full log doesn't shift every entry on each addition.
	local excess = #entries - Settings.Limits.LogLength
	if excess > Settings.Limits.LogLength * 0.2 then
		logs[part] = table.move(entries, excess + 1, #entries, 1, {})
	end
	if entry.Full then
		trimCode()
	end
	Log.Added:Fire(name, entry, player)
	return entry
end

-- Whoever wants less to be kept doesn't mean only what comes next.
Settings.Follow({ "Limits" }, function()
	local length = Settings.Limits.LogLength
	for part, entries in logs do
		if #entries > length then
			logs[part] = table.move(entries, #entries - length + 1, #entries, 1, {})
		end
	end
end)

--- Notes where the code of an entry is about to run, and the code itself when the command only named it.
function Log.NoteRun(entry: Entry, source: string, ran: string)
	local code = entry.Code
	if not code then
		return
	end
	code.Ran = ran
	if code.Length == 0 then
		code.Length = #source
		entry.Full = `{entry.Text}\n{source}`
		trimCode()
	end
end

--- Adds a chat message, unless Roblox left out what it says.
function Log.AddChat(player: Player, text: string)
	if text == "" then
		hasEmptyChat = true
	else
		hasChatText = true
		Log.Add("chat", player, text)
	end
end

--- Whether Roblox keeps the text of chat from this game, as platform-integrated chat does.
function Log.IsChatHidden(): boolean
	return hasEmptyChat and not hasChatText
end

--- An entry by its ID, or nil when it was forgotten.
function Log.Find(name: LogName, id: number): Entry?
	for _, part in PARTS[name] do
		for _, entry in logs[part] do
			if entry.Id == id then
				return entry
			end
		end
	end
	return nil
end

--- The newest entries of some parts that contain a text, newest first.
local function readParts(
	parts: { string },
	limit: number,
	search: string?,
	textOf: ((entry: Entry) -> string)?
): { Entry }
	local result = {}
	local lowered = if search then string.lower(search) else ""
	local position: { [string]: number } = {}
	for _, part in parts do
		position[part] = #logs[part]
	end
	while #result < limit do
		-- The newest that is left in any part.
		local newest: Entry? = nil
		local from = ""
		for part, index in position do
			local entry = logs[part][index]
			if entry and (not newest or entry.Id > newest.Id) then
				newest, from = entry, part
			end
		end
		if not newest then
			break
		end
		position[from] -= 1
		if lowered ~= "" then
			local text = if textOf then textOf(newest) else newest.Full or newest.Text
			if not string.find(string.lower(`{newest.Name} {text}`), lowered, 1, true) then
				continue
			end
		end
		table.insert(result, newest)
	end
	return result
end

--- The newest entries first, optionally only those whose name or text contains something. textOf gives the
--- text of an entry that may be searched, which is all of it when left out. Of commands, minor ones get at
--- most half of the limit while there are enough others.
function Log.Read(
	name: LogName,
	limit: number,
	search: string?,
	textOf: ((entry: Entry) -> string)?
): { Entry }
	if name ~= "commands" then
		return readParts(PARTS[name], limit, search, textOf)
	end
	local minor = readParts({ "minorCommands" }, limit, search, textOf)
	local others = readParts({ "commands", "commandsWithCode" }, limit, search, textOf)
	local places = math.max(limit // 2, limit - #minor)
	local result = table.move(others, 1, math.min(#others, places), 1, {})
	table.move(minor, 1, math.min(#minor, limit - #result), #result + 1, result)
	table.sort(result, function(a: Entry, b: Entry)
		return a.Id > b.Id
	end)
	return result
end

return Log
