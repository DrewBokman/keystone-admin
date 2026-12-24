--!strict
--!optimize 2
--[[
	The beat between the server and the scripts on a player's device: plans, answers, tampers with answers in nine
	ways and checks that each is named exactly. Nothing in src uses it yet.

		lune run Tests/Fixtures/anticheat/beat.luau
]]
-- Entry: slot u8, flags u8, prev u8, count u8, results count*u32, tag u32 (low word of HalfSipHash-2-4-64)
type Key = { number }
local function sip(k0: number, k1: number, b: buffer, len: number): (number, number)
	local bor, bxor, rol = bit32.bor, bit32.bxor, bit32.lrotate
	local v0, v1, v2, v3 = k0, bxor(k1, 0xee), bxor(0x6c796765, k0), bxor(0x74656462, k1)
	local function round()
		v0 = bor(v0 + v1, 0)
		v1 = rol(v1, 5)
		v1 = bxor(v1, v0)
		v0 = rol(v0, 16)
		v2 = bor(v2 + v3, 0)
		v3 = rol(v3, 8)
		v3 = bxor(v3, v2)
		v0 = bor(v0 + v3, 0)
		v3 = rol(v3, 7)
		v3 = bxor(v3, v0)
		v2 = bor(v2 + v1, 0)
		v1 = rol(v1, 13)
		v1 = bxor(v1, v2)
		v2 = rol(v2, 16)
	end
	for i = 0, len - 4, 4 do
		local m = buffer.readu32(b, i)
		v3 = bxor(v3, m)
		round()
		round()
		v0 = bxor(v0, m)
	end
	local m = bit32.lshift(len % 256, 24)
	v3 = bxor(v3, m)
	round()
	round()
	v0 = bxor(v0, m)
	v2 = bxor(v2, 0xee)
	round()
	round()
	round()
	round()
	local low = bxor(v1, v3)
	v1 = bxor(v1, 0xdd)
	round()
	round()
	round()
	round()
	return low, bxor(v1, v3)
end
do
	local kb = buffer.create(8)
	for i = 0, 7 do
		buffer.writeu8(kb, i, i)
	end
	local k0, k1 = buffer.readu32(kb, 0), buffer.readu32(kb, 4)
	local lo, hi = sip(k0, k1, buffer.create(4), 0)
	-- official vectors_hsip64[0] = 21 8d 1f 59 b9 b8 3c c8
	assert(lo == 0x591f8d21 and hi == 0xc83cb8b9, "vector 0")
	local m = buffer.create(8)
	for i = 0, 7 do
		buffer.writeu8(m, i, i)
	end
	print(
		"vector n=4",
		string.format("%08x %08x", sip(k0, k1, m, 4)),
		"n=8",
		string.format("%08x %08x", sip(k0, k1, m, 8))
	)
end
local HOLE = 255
local function r32()
	return math.random(0, 65535) * 65536 + math.random(0, 65535)
end
type Entry = { slot: number, flags: number, prev: number, results: { number }, tag: number }
-- covered: kind u8, slot u8, position u8, prev u8 | beat u32 | nonce 8 | link u32 | flags u8, count u8, 0 u16 | results
local function tag(
	k: Key,
	slot: number,
	pos: number,
	prev: number,
	beat: number,
	nonce: Key,
	link: number,
	flags: number,
	results: { number }
): number
	local n = 24 + 4 * #results
	local b = buffer.create(n)
	buffer.writeu8(b, 0, 1)
	buffer.writeu8(b, 1, slot)
	buffer.writeu8(b, 2, pos)
	buffer.writeu8(b, 3, prev)
	buffer.writeu32(b, 4, beat)
	buffer.writeu32(b, 8, nonce[1])
	buffer.writeu32(b, 12, nonce[2])
	buffer.writeu32(b, 16, link)
	buffer.writeu8(b, 20, flags)
	buffer.writeu8(b, 21, #results)
	for i, r in results do
		buffer.writeu32(b, 20 + 4 * i, r)
	end
	return (sip(k[1], k[2], b, n))
end
local function plan(slots: { number }, keys: { [number]: Key }, beat: number)
	local order = table.clone(slots)
	for i = #order, 2, -1 do
		local j = math.random(i)
		order[i], order[j] = order[j], order[i]
	end
	local nonce: { [number]: Key }, want: { [number]: { number } } = {}, {}
	for _, s in order do
		nonce[s] = { r32(), r32() }
		want[s] = { r32(), r32(), r32() }
	end
	return { order = order, nonce = nonce, want = want, beat = beat, keys = keys }
end
local function run(p: any, o: any): { Entry }
	local out: { Entry } = {}
	local prev, link = HOLE, 0
	for pos, s in p.order do
		if o.dead and o.dead[pos] then
			prev, link = HOLE, 0
			continue
		end
		if o.cut == pos then
			prev, link = HOLE, 0
		end
		local key = if o.badkey == pos then { 1, 2 } else p.keys[s]
		local results = table.clone(p.want[s])
		if o.wrong == pos then
			results[2] = bit32.bxor(results[2], 4)
		end
		local e = {
			slot = s,
			flags = 0,
			prev = prev,
			results = results,
			tag = tag(key, s, pos, prev, (o.stale or p).beat, (o.stale or p).nonce[s], link, 0, results),
		}
		if o.edited == pos then
			e.results = table.clone(p.want[s])
			e.results[1] = 0
		end
		table.insert(out, e)
		prev, link = s, e.tag
	end
	return out
end
local function verify(p: any, out: { Entry }): string
	local by: { [number]: Entry } = {}
	for _, e in out do
		local other = by[e.slot]
		if other and other.tag ~= e.tag then
			return "twice"
		end
		by[e.slot] = e
	end
	local said = {}
	for pos, s in p.order do
		local e = by[s]
		local before = p.order[pos - 1]
		local v
		if not e then
			v = "missing"
		elseif e.prev ~= HOLE and (e.prev ~= before or not by[e.prev]) then
			v = "badLink"
		else
			local link = if e.prev == HOLE then 0 else by[e.prev].tag
			if tag(p.keys[s], s, pos, e.prev, p.beat, p.nonce[s], link, e.flags, e.results) ~= e.tag then
				v = "wrongTag"
			elseif table.concat(e.results, ",") ~= table.concat(p.want[s], ",") then
				v = "wrongAnswer"
			elseif before and e.prev == HOLE and by[before] then
				v = "cut"
			else
				v = "ok"
			end
		end
		table.insert(said, v)
	end
	return table.concat(said, " ")
end
local slots = { 1, 2, 3, 4 }
local keys = {}
for _, s in slots do
	keys[s] = { r32(), r32() }
end
local cases: { { any } } = {
	{ "healthy", {}, "ok ok ok ok" },
	{ "third dead", { dead = { [3] = true } }, "ok ok missing ok" },
	{ "last dead", { dead = { [4] = true } }, "ok ok ok missing" },
	{ "two dead", { dead = { [1] = true, [3] = true } }, "missing ok missing ok" },
	{ "wrong key", { badkey = 2 }, "ok wrongTag ok ok" },
	{ "wrong answer", { wrong = 2 }, "ok wrongAnswer ok ok" },
	{ "report edited on the way", { edited = 2 }, "ok wrongTag ok ok" },
	{ "cut", { cut = 3 }, "ok ok cut ok" },
	{ "stale nonce", "stale", "wrongTag wrongTag wrongTag wrongTag" },
}
for seed = 1, 1000 do
	for _, c in cases do
		local p = plan(slots, keys, seed)
		local o: any = c[2]
		if o == "stale" then
			o = { stale = plan(slots, keys, seed + 1) }
		end
		local got = verify(p, run(p, o))
		assert(got == c[3], `{c[1]}: {got}`)
	end
end
print("all", #cases, "patterns named exactly in 1000 random orders")
local p = plan(slots, keys, 1)
local N = 20000
local t = os.clock()
for _ = 1, N do
	run(p, {})
end
local c = (os.clock() - t) / N
local out = run(p, {})
t = os.clock()
for _ = 1, N do
	verify(p, out)
end
local v = (os.clock() - t) / N
print(
	string.format(
		"4 fragments: client %.1f us, server %.1f us per beat; bytes up %d",
		c * 1e6,
		v * 1e6,
		6 + 4 * (4 + 12 + 4)
	)
)
-- A fixed vector, to test other versions of the hash and the layout against
print(
	"vector",
	string.format(
		"%08x",
		tag({ 0x03020100, 0x07060504 }, 3, 2, 1, 7, { 0x11111111, 0x22222222 }, 0xdeadbeef, 0, { 1, 2, 3 })
	)
)
