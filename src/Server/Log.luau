--!strict
--- Recent activity in this server. Each log keeps the newest entries and forgets the rest.

local Settings = require(script.Parent.Settings)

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
	--- Set for command entries.
	Ok: boolean?,
}

export type LogName = "commands" | "chat" | "joins"

local Log = {}

--- The beginning of a text, without half a character at its end.
local function cut(text: string, length: number): string
	while length > 0 and string.find(text, "^[\128-\191]", length + 1) do
		length -= 1
	end
	return string.sub(text, 1, length)
end

local logs: { [string]: { Entry } } = { commands = {}, chat = {}, joins = {} }

--- Characters of an entry in a list, and at most.
local SHOWN_LENGTH = 600
local FULL_LENGTH = 20000

local lastId = 0

--- Adds an entry and returns it, for setting Ok once that is known.
function Log.Add(name: LogName, player: Player, text: string, ok: boolean?): Entry
	local entries = logs[name]
	lastId += 1
	local entry: Entry = {
		Id = lastId,
		Time = os.time(),
		UserId = player.UserId,
		Name = player.Name,
		Text = if #text > SHOWN_LENGTH then `{cut(text, SHOWN_LENGTH)}...` else text,
		Full = if #text > SHOWN_LENGTH then cut(text, FULL_LENGTH) else nil,
		Ok = ok,
	}
	table.insert(entries, entry)
	-- Trim in batches so that a full log doesn't shift every entry on each addition.
	local excess = #entries - Settings.Limits.LogLength
	if excess > Settings.Limits.LogLength * 0.2 then
		logs[name] = table.move(entries, excess + 1, #entries, 1, {})
	end
	return entry
end

--- An entry by its ID, or nil when it was forgotten.
function Log.Find(name: LogName, id: number): Entry?
	for _, entry in logs[name] do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

--- The newest entries first, optionally only those containing some text.
function Log.Read(name: LogName, limit: number, search: string?): { Entry }
	local result = {}
	local entries = logs[name]
	local lowered = if search then string.lower(search) else ""
	for index = #entries, 1, -1 do
		if #result >= limit then
			break
		end
		local entry = entries[index]
		local haystack = string.lower(`{entry.Name} {entry.Full or entry.Text}`)
		if lowered == "" or string.find(haystack, lowered, 1, true) then
			table.insert(result, entry)
		end
	end
	return result
end

return Log
