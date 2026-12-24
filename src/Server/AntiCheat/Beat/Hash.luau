--!strict
--!native
--[[
	The tag that ties an answer of a script on a player's device to the question, to the script that gave it and to the
	answer before it. src/Fragments has the same in every script, from scripts/blocks/Beat.luau.

	It is HalfSipHash-2-4 with 64 bits, of which the first half is used. The key is on the device, so this keeps answers
	from being replayed, edited on the way or made up without the script. It doesn't stop somebody who reads the key.
]]

local Types = require(script.Parent.Parent.Types)

type Slot = Types.Slot

--- Two numbers below 2^32.
export type Pair = { number }

export type Entry = {
	Slot: Slot,
	Flags: number,
	--- The slot whose entry this one follows, or HOLE when nothing of it was seen.
	Previous: number,
	Results: { number },
	Tag: number,
}

local Hash = {}

Hash.HOLE = 255

--- Hashes the first bytes of a message, as many as a multiple of four.
function Hash.Get(key: Pair, message: buffer, length: number): number
	local bxor, rotate = bit32.bxor, bit32.lrotate
	local v0, v1, v2, v3 = key[1], bxor(key[2], 0xee), bxor(0x6c796765, key[1]), bxor(0x74656462, key[2])
	for offset = 0, length + 4, 4 do
		local word, rounds = 0, 2
		if offset < length then
			word = buffer.readu32(message, offset)
		elseif offset == length then
			word = bit32.lshift(length % 256, 24)
		else
			v2 = bxor(v2, 0xee)
			rounds = 4
		end
		v3 = bxor(v3, word)
		for _ = 1, rounds do
			v0 = bit32.bor(v0 + v1, 0)
			v1 = bxor(rotate(v1, 5), v0)
			v0 = rotate(v0, 16)
			v2 = bit32.bor(v2 + v3, 0)
			v3 = bxor(rotate(v3, 8), v2)
			v0 = bit32.bor(v0 + v3, 0)
			v3 = bxor(rotate(v3, 7), v0)
			v2 = bit32.bor(v2 + v1, 0)
			v1 = bxor(rotate(v1, 13), v2)
			v2 = rotate(v2, 16)
		end
		v0 = bxor(v0, word)
	end
	return bxor(v1, v3)
end

--- The tag that an entry should have. The link is the tag of the entry before, or 0 after a hole.
function Hash.GetTag(
	key: Pair,
	beat: number,
	nonce: Pair,
	position: number,
	link: number,
	entry: Entry
): number
	local results = entry.Results
	local length = 24 + 4 * #results
	local message = buffer.create(length)
	buffer.writeu8(message, 0, 1)
	buffer.writeu8(message, 1, entry.Slot)
	buffer.writeu8(message, 2, position)
	buffer.writeu8(message, 3, entry.Previous)
	buffer.writeu32(message, 4, beat)
	buffer.writeu32(message, 8, nonce[1])
	buffer.writeu32(message, 12, nonce[2])
	buffer.writeu32(message, 16, link)
	buffer.writeu8(message, 20, entry.Flags)
	buffer.writeu8(message, 21, #results)
	for index, result in results do
		buffer.writeu32(message, 20 + 4 * index, result)
	end
	return Hash.Get(key, message, length)
end

return Hash
