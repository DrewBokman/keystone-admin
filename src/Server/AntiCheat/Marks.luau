--!strict
--[[
	Counts how many different people did something, over many servers, without keeping who they were.

	Everyone has one of SIZE marks, by what a hash makes of their account and the place. Thousands of accounts share
	each of them, so a mark says nothing about a person, but one account that comes back gets the same one and doesn't
	count again. Now and then two people have the same one, and then they count as one.

	A set of marks is a string of LENGTH letters, six marks each, since that is what a DataStore keeps well.
]]

local Marks = {}

local SIZE = 4096
local BITS = 6
local LENGTH = math.ceil(SIZE / BITS)
local LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"

--- By letter: the number that it stands for, and how many marks that is.
local VALUES: { [string]: number } = {}
local ONES: { [string]: number } = {}
for index = 1, #LETTERS do
	local letter, ones = string.sub(LETTERS, index, index), 0
	for bit = 0, BITS - 1 do
		ones += bit32.extract(index - 1, bit)
	end
	VALUES[letter], ONES[letter] = index - 1, ones
end

--- The mark of an account in this place, from 0.
function Marks.Of(userId: number): number
	local hash = 5381
	for _, byte in { string.byte(`{game.PlaceId}:{userId}`, 1, -1) } do
		hash = (hash * 33 + byte) % 4294967296
	end
	-- The low bits alone would follow the last digits.
	return bit32.bxor(hash, bit32.rshift(hash, 15)) % SIZE
end

--- An empty set.
function Marks.new(): string
	return string.rep("0", LENGTH)
end

--- What was saved as a set, or an empty one when it isn't one.
function Marks.Read(value: any): string
	if type(value) == "string" and #value == LENGTH and not string.find(value, "[^%w%-_]") then
		return value
	end
	return Marks.new()
end

function Marks.Has(set: string, mark: number): boolean
	local index = mark // BITS + 1
	return bit32.btest(VALUES[string.sub(set, index, index)], bit32.lshift(1, mark % BITS))
end

--- The set with a mark added.
function Marks.With(set: string, mark: number): string
	local index = mark // BITS + 1
	local value = bit32.bor(VALUES[string.sub(set, index, index)], bit32.lshift(1, mark % BITS))
	return string.sub(set, 1, index - 1)
		.. string.sub(LETTERS, value + 1, value + 1)
		.. string.sub(set, index + 1)
end

--- The marks that are in one of two sets.
function Marks.Join(a: string, b: string): string
	local letters = table.create(LENGTH)
	for index = 1, LENGTH do
		local value = bit32.bor(VALUES[string.sub(a, index, index)], VALUES[string.sub(b, index, index)])
		letters[index] = string.sub(LETTERS, value + 1, value + 1)
	end
	return table.concat(letters)
end

--- How many marks are in a set.
function Marks.Count(set: string): number
	local count = 0
	for index = 1, LENGTH do
		count += ONES[string.sub(set, index, index)]
	end
	return count
end

return Marks
