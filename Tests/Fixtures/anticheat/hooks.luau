-- Which method sees which kind of hook, in plain Luau (Lune). Engine C hooks can't be reproduced here.
local function shape(f)
	local s, l, n, a, v = debug.info(f, "slna")
	return s == "[C]" and l == -1
end
local function trap(f)
	local touched = false
	local p = newproxy(true)
	local m = getmetatable(p)
	local function t()
		touched = true
		return nil
	end
	for _, k in
		{
			"__index",
			"__newindex",
			"__call",
			"__tostring",
			"__len",
			"__eq",
			"__lt",
			"__le",
			"__concat",
			"__add",
			"__unm",
			"__iter",
		}
	do
		m[k] = t
	end
	pcall(f, p)
	return not touched
end
local function stack(f, ...)
	local count = -1
	xpcall(f, function()
		local n = 0
		while debug.info(n + 1, "s") do
			n += 1
		end
		count = n
	end, ...)
	return count
end
local native = string.rep
local hooks = {
	native = native,
	wrapper = function(...)
		return native(...)
	end,
	inspecting = function(a, ...)
		if a ~= nil and a.x then
		end
		return native(a, ...)
	end,
	typed = function(a, ...)
		if type(a) == "userdata" then
			return native(a, ...)
		end
		return native(a, ...)
	end,
	cwrap = coroutine.wrap(function(...)
		local r = table.pack(...)
		while true do
			local a = { pcall(native, table.unpack(r, 1, r.n)) }
			if not a[1] then
				error(a[2], 0)
			end
			r = table.pack(coroutine.yield(table.unpack(a, 2)))
		end
	end),
}
local ref = stack(math.floor) -- untouched native, raises on nil
for name, f in hooks do
	local ok, s = pcall(stack, f)
	print(name, "shape", shape(f), "trap", trap(f), "stack diff", ok and s - ref or "err")
end
