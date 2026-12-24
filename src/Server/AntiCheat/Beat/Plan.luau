--!strict
--[[
	One round of questions: in which order the scripts on a device answer, which one sends it all, and what each is
	asked. All of it is drawn anew every time, so no answer can be prepared or used twice.

	Each script waits for the entry of the one before it and puts that one's tag under its own. So a round is only
	complete when all of them did their part.
]]

local Hash = require(script.Parent.Hash)
local Types = require(script.Parent.Parent.Types)

type Slot = Types.Slot

export type Question = { Check: number, Parameter: number }

export type Round = {
	Beat: number,
	Order: { Slot },
	--- Which of them sends the entries of all.
	Deliverer: Slot,
	Nonces: { [Slot]: Hash.Pair },
	Questions: { [Slot]: { Question } },
}

local Plan = {}

--- The kinds of messages, by their first byte. They are the same in scripts/blocks/Beat.luau.
Plan.VERSION = 1
Plan.CHALLENGE = 1
Plan.ANSWER = 2
Plan.SECRET = 3
--- Does nothing but being counted by the script.
Plan.COUNTED = 4
--- Asks a script to send its own entry.
Plan.AGAIN = 5
Plan.READY = 6
Plan.PANIC = 7
--- A script says that it leaves PlayerGui now, see Hiding.
Plan.LEAVING = 8
--- Ends a script. One that left PlayerGui may not go with its container.
Plan.STOP = 9
--- Added to the kinds of checks in READY when the script has left PlayerGui.
Plan.IS_AWAY = 128

--- What a script sends when it can't tell.
Plan.UNKNOWN = 0xFFFFFFFF
Plan.MAX_QUESTIONS = 3

local WORD = 2 ^ 32 - 1

function Plan.DrawPair(random: Random): Hash.Pair
	return { random:NextInteger(0, WORD), random:NextInteger(0, WORD) }
end

--- Draws the order, who delivers and the numbers for a round between some scripts.
function Plan.new(beat: number, slots: { Slot }, questions: { [Slot]: { Question } }, random: Random): Round
	local order = table.clone(slots)
	random:Shuffle(order)
	local nonces: { [Slot]: Hash.Pair } = {}
	for _, slot in order do
		nonces[slot] = Plan.DrawPair(random)
	end
	return {
		Beat = beat,
		Order = order,
		Deliverer = order[random:NextInteger(1, #order)],
		Nonces = nonces,
		Questions = questions,
	}
end

--- The message for one script of a round: kind u8, beat u32, its position u8, how many there are u8, position of the
--- one that delivers u8, all slots in order, the number that is only for this script, how many questions u8, and for
--- each the check u8 and the parameter u32.
function Plan.Encode(round: Round, slot: Slot): buffer
	local count = #round.Order
	local questions = round.Questions[slot] or {}
	local message = buffer.create(17 + count + 5 * #questions)
	buffer.writeu8(message, 0, Plan.CHALLENGE)
	buffer.writeu32(message, 1, round.Beat)
	buffer.writeu8(message, 5, table.find(round.Order, slot) :: number)
	buffer.writeu8(message, 6, count)
	buffer.writeu8(message, 7, table.find(round.Order, round.Deliverer) :: number)
	for index, other in round.Order do
		buffer.writeu8(message, 7 + index, other)
	end
	local nonce = round.Nonces[slot]
	buffer.writeu32(message, 8 + count, nonce[1])
	buffer.writeu32(message, 12 + count, nonce[2])
	buffer.writeu8(message, 16 + count, #questions)
	for index, question in questions do
		local at = 12 + count + 5 * index
		buffer.writeu8(message, at, question.Check)
		buffer.writeu32(message, at + 1, question.Parameter)
	end
	return message
end

--- A message with one more number, for SECRET, COUNTED and AGAIN.
function Plan.EncodeWords(kind: number, words: { number }): buffer
	local message = buffer.create(1 + 4 * #words)
	buffer.writeu8(message, 0, kind)
	for index, word in words do
		buffer.writeu32(message, 4 * index - 3, word)
	end
	return message
end

return Plan
