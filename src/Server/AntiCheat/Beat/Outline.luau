--!strict
--[[
	Says in words what a message between the server and a script on a device is, for the Remote Spy of Dex.

	Whoever has a script's key can answer in its place. So nothing here passes on a message or a part of it as it is:
	only what is listed comes out, and keys, tags, the numbers of a round, what a check is asked with and what came out
	of it are always "hidden". That is also so for messages that can't be read, which could still have a tag in them.
]]

local Hash = require(script.Parent.Hash)
local Plan = require(script.Parent.Plan)
local Verify = require(script.Parent.Verify)

local Outline = {}

local HIDDEN = "hidden"

--- The names of the scripts, by slot.
Outline.SCRIPTS = { "Link", "Body", "Engine", "Face" }

--- The name of a script by its slot, which a device can say anything about.
local function nameOf(slot: number): string
	return Outline.SCRIPTS[slot] or `unknown ({slot})`
end

--- The questions of a round for one script, see Plan.Encode.
local function readChallenge(message: buffer): any
	local count = buffer.readu8(message, 6)
	local order: { string } = {}
	for index = 1, count do
		order[index] = nameOf(buffer.readu8(message, 7 + index))
	end
	local checks: { number } = {}
	for index = 1, buffer.readu8(message, 16 + count) do
		checks[index] = buffer.readu8(message, 12 + count + 5 * index)
	end
	return {
		Round = buffer.readu32(message, 1),
		Order = table.concat(order, ", "),
		SentBy = order[buffer.readu8(message, 7)],
		Checks = table.concat(checks, ", "),
		Parameters = HIDDEN,
		Nonce = HIDDEN,
	}
end

--- What the server sends. The message is one that Plan made.
local function describeSent(message: buffer): (string, any)
	local kind = buffer.readu8(message, 0)
	if kind == Plan.CHALLENGE then
		return "Questions", readChallenge(message)
	elseif kind == Plan.SECRET then
		return "Key", { Key = HIDDEN }
	elseif kind == Plan.COUNTED then
		return "Only counted", nil
	elseif kind == Plan.AGAIN then
		return "Asked again", { Round = buffer.readu32(message, 1) }
	elseif kind == Plan.STOP then
		return "Stop", nil
	end
	return "Something unknown", nil
end

--- What came from a device, which can be anything.
local function describeReceived(message: unknown): (string, any)
	if typeof(message) ~= "buffer" then
		return "Something unreadable", { Type = typeof(message) }
	end
	local bytes = message :: buffer
	local length = buffer.len(bytes)
	local kind = if length > 0 then buffer.readu8(bytes, 0) else nil
	if kind == Plan.PANIC then
		return "Gave up", nil
	elseif kind == Plan.LEAVING and length == 1 then
		return "Leaves PlayerGui", nil
	elseif kind == Plan.READY and length == 4 and buffer.readu8(bytes, 1) == Plan.VERSION then
		local odd = buffer.readu8(bytes, 3)
		return "Started", { Odd = odd % Plan.IS_AWAY, HasLeftPlayerGui = odd >= Plan.IS_AWAY }
	elseif kind == Plan.ANSWER then
		local beat, entries = Verify.Read(bytes)
		if beat and entries then
			local answers = {}
			for index, entry in entries do
				answers[index] = {
					Script = nameOf(entry.Slot),
					After = if entry.Previous == Hash.HOLE then "nothing" else nameOf(entry.Previous),
					Flags = entry.Flags,
					Results = HIDDEN,
					Tag = HIDDEN,
				}
			end
			return "Answers", { Round = beat, Answers = answers }
		end
	end
	return "Something unreadable", { Bytes = length }
end

--- What a message is, as a name and, for most, a table with more about it. Never fails for what a device sent.
function Outline.Describe(isToServer: boolean, message: unknown): { any }
	local name, more
	if isToServer then
		name, more = describeReceived(message)
	else
		name, more = describeSent(message :: buffer)
	end
	return if more then { name, more } else { name }
end

return Outline
