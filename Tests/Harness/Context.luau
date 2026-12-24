--!nocheck
--[[
	Who is running right now.

	A side is the server, one client, or the test itself. The scheduler sets it whenever it resumes a
	thread, so that shared objects can answer for the right audience: Players.LocalPlayer, which children
	are visible, whose GUI is being measured. Code called straight from a spec file runs as the test side,
	which sees everything.
]]
local Context = {
	side = nil,
	-- The script whose thread or handler is running, as a record. Nil for code of the test.
	script = nil,
	-- How many events deep the current handler is, to catch signals that feed themselves.
	depth = 0,
	-- Whether a function bound with RunService:BindToSimulation is running.
	simulating = false,
}

local HARNESS = debug.info(1, "s"):gsub("[^/]+$", "")

--- Where in script (or spec) code the current call came from, as "Path:line: ".
function Context.where(): string
	local level = 2
	while true do
		local source, line = debug.info(level, "sl")
		if not source then
			return ""
		elseif source ~= "[C]" and line > 0 and not source:find(HARNESS, 1, true) then
			return `{source}:{line}: `
		end
		level += 1
	end
end

--- Raises an error the way the engine does: a string that points at the script line that caused it.
function Context.throw(message: string): never
	error(Context.where() .. message, 0)
end

--- A traceback without the harness's own frames.
function Context.traceback(thread: thread?): string
	local text = if thread then debug.traceback(thread) else debug.traceback(nil, 2)
	local lines = {}
	for line in text:gmatch("[^\n]+") do
		if not line:find(HARNESS, 1, true) and not line:find("^%[C%]") then
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

--- Runs a function as another side.
function Context.with(side, callback, ...)
	local previous = Context.side
	Context.side = side
	local results = table.pack(pcall(callback, ...))
	Context.side = previous
	if not results[1] then
		error(results[2], 0)
	end
	return table.unpack(results, 2, results.n)
end

return Context
