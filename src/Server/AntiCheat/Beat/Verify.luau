--!strict
--[[
	Reads what the scripts on a device answered, and finds out for each one whether it did its part.

	Each entry is checked against the one before it as it was sent, so one that is wrong doesn't make those after it
	wrong. Whether the results are right is up to Answers.
]]

local Hash = require(script.Parent.Hash)
local Plan = require(script.Parent.Plan)
local Types = require(script.Parent.Parent.Types)

type Slot = Types.Slot

--- What became of one script's part in a round.
---   ok        it answered and saw the one before
---   missing   nothing of it came
---   cut       it answered, but didn't see the one before, which did answer
---   unlinked  it follows an entry that never came, so its tag can't be checked
---   badLink   it says that it follows a script that it doesn't
---   wrongTag  something in the answer was changed, or it was made without the script's key
---   twice     there are two answers to one question, both with the right tag
export type Finding = "ok" | "missing" | "cut" | "unlinked" | "badLink" | "wrongTag" | "twice"

--- What came for a round. More than one entry for a script only when they differ.
export type Entries = { [Slot]: { Hash.Entry } }

local Verify = {}

--- Bits of an entry's flags that say something to staff, as in scripts/blocks/Beat.luau: the script before this one was
--- removed or turned off on the device, what everybody has of Keystone is gone there, and the script gave up.
Verify.PREVIOUS_GONE = 2
Verify.KEYSTONE_GONE = 4
Verify.STOPPED = 128

local MAX_ENTRIES = 4
--- Different entries of one script that are kept for a round.
local MAX_VERSIONS = 2

--- Reads an answer. Returns the beat and the entries, or nothing when it isn't one.
function Verify.Read(message: buffer): (number?, { Hash.Entry }?)
	local size = buffer.len(message)
	if size < 6 or buffer.readu8(message, 0) ~= Plan.ANSWER or buffer.readu8(message, 1) ~= Plan.VERSION then
		return nil, nil
	end
	local entries: { Hash.Entry } = {}
	local offset = 6
	while offset < size do
		if #entries >= MAX_ENTRIES or offset + 8 > size then
			return nil, nil
		end
		local count = buffer.readu8(message, offset + 3)
		if count > Plan.MAX_QUESTIONS or offset + 8 + 4 * count > size then
			return nil, nil
		end
		local results = {}
		for index = 1, count do
			results[index] = buffer.readu32(message, offset + 4 * index)
		end
		table.insert(entries, {
			Slot = buffer.readu8(message, offset),
			Flags = buffer.readu8(message, offset + 1),
			Previous = buffer.readu8(message, offset + 2),
			Results = results,
			Tag = buffer.readu32(message, offset + 4 + 4 * count),
		})
		offset += 8 + 4 * count
	end
	return buffer.readu32(message, 2), entries
end

--- Adds entries to those that came for a round before. The same one twice is one.
function Verify.Add(round: Plan.Round, entries: Entries, new: { Hash.Entry })
	for _, entry in new do
		if not table.find(round.Order, entry.Slot) then
			continue
		end
		local versions = entries[entry.Slot] or {}
		entries[entry.Slot] = versions
		local isKnown = #versions >= MAX_VERSIONS
		for _, other in versions do
			isKnown = isKnown
				or (
					other.Tag == entry.Tag
					and other.Flags == entry.Flags
					and other.Previous == entry.Previous
					and table.concat(other.Results, " ") == table.concat(entry.Results, " ")
				)
		end
		if not isKnown then
			table.insert(versions, entry)
		end
	end
end

--- Whether something came from every script of a round.
function Verify.IsComplete(round: Plan.Round, entries: Entries): boolean
	for _, slot in round.Order do
		if not entries[slot] then
			return false
		end
	end
	return true
end

--- What became of each part of a round. The keys are those that the scripts were given.
function Verify.Judge(round: Plan.Round, keys: { [Slot]: Hash.Pair }, entries: Entries): { [Slot]: Finding }
	local findings: { [Slot]: Finding } = {}
	for position, slot in round.Order do
		local before: Slot? = round.Order[position - 1]
		local others = if before then entries[before] else nil
		local finding: Finding = "missing"
		local valid = 0
		for _, entry in entries[slot] or {} do
			local links: { number } = {}
			if entry.Previous == Hash.HOLE then
				links[1] = 0
			elseif entry.Previous ~= before then
				finding = "badLink"
				continue
			elseif not others then
				finding = if valid == 0 then "unlinked" else finding
				continue
			end
			for index, other in if entry.Previous == Hash.HOLE then {} else others or {} do
				links[index] = other.Tag
			end
			local isValid = false
			for _, link in links do
				isValid = isValid
					or Hash.GetTag(keys[slot], round.Beat, round.Nonces[slot], position, link, entry)
						== entry.Tag
			end
			if not isValid then
				finding = "wrongTag"
				continue
			end
			valid += 1
			if finding ~= "badLink" and finding ~= "wrongTag" then
				finding = if entry.Previous == Hash.HOLE and others then "cut" else "ok"
			end
		end
		findings[slot] = if valid > 1 then "twice" else finding
	end
	return findings
end

return Verify
