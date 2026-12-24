--!strict
--!native
--!optimize 2
-- The hash of the beat on its own, in one loop: its official vectors for lengths 0, 4, 8 and 36, and its speed.
local bor, bxor, rol = bit32.bor, bit32.bxor, bit32.lrotate
--- HalfSipHash-2-4, first word of the 64-bit variant. `length` is a multiple of four.
local function hash(k0: number, k1: number, message: buffer, length: number): number
	local v0, v1, v2, v3 = k0, bxor(k1, 0xee), bxor(0x6c796765, k0), bxor(0x74656462, k1)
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
			v0 = bor(v0 + v1, 0)
			v1 = bxor(rol(v1, 5), v0)
			v0 = rol(v0, 16)
			v2 = bor(v2 + v3, 0)
			v3 = bxor(rol(v3, 8), v2)
			v0 = bor(v0 + v3, 0)
			v3 = bxor(rol(v3, 7), v0)
			v2 = bor(v2 + v1, 0)
			v1 = bxor(rol(v1, 13), v2)
			v2 = rol(v2, 16)
		end
		v0 = bxor(v0, word)
	end
	return bxor(v1, v3)
end
local m = buffer.create(40)
for i = 0, 39 do
	buffer.writeu8(m, i, i)
end
for _, n in { 0, 4, 8, 36 } do
	print(n, string.format("%08x", hash(0x03020100, 0x07060504, m, n)))
end
local t = os.clock()
local x = 0
for i = 1, 200000 do
	x = bxor(x, hash(i, 5, m, 36))
end
print("us per 36 byte tag", (os.clock() - t) / 200000 * 1e6)
