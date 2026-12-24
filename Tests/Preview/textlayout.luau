--[[
	Line breaking for the painter: reads a JSON array of Layout.TextSpec tables on stdin and prints one
	Layout.TextLayout per entry. Keeps render.mjs on the same text code the layout engine measures with.

	A spec may carry `caret` (a 1-based byte CursorPosition); the result then has `caret = { x, line }`.
]]

local serde = require("@lune/serde")
local stdio = require("@lune/stdio")

local Layout = require("../Harness/Layout")

local results = {}
for index, spec in serde.decode("json", stdio.readToEnd()) do
	local result: any = Layout.layoutText(spec)
	if spec.caret then
		local before = table.clone(spec)
		before.text = string.sub(spec.text, 1, spec.caret - 1)
		before.truncate = nil
		local head = Layout.layoutText(before)
		local line = math.max(#head.lines, 1)
		result.caret = { x = if head.lines[line] then head.lines[line].width else 0, line = line }
	end
	results[index] = result
end
stdio.write(serde.encode("json", results))
