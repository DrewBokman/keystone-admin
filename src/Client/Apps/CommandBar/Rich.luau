--!strict
--- Builds text for labels with RichText on.

local Rich = {}

local ENTITIES: { [string]: string } =
	{ ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;" }

--- Shows text as it is.
function Rich.escape(text: string): string
	return (string.gsub(text, "[&<>\"']", ENTITIES))
end

function Rich.color(text: string, color: Color3): string
	return `<font color="#{color:ToHex()}">{Rich.escape(text)}</font>`
end

--- Makes characters bold. The positions are those of their bytes, in order. The username behind
--- a display name, as in "Ann @ann99", gets a color of its own when one is given.
function Rich.emphasise(text: string, positions: { number }, usernameColor: Color3?): string
	local username = if usernameColor then string.find(text, " @", 1, true) else nil
	if usernameColor and username then
		local first, second = {}, {}
		for _, position in positions do
			if position < username then
				table.insert(first, position)
			else
				table.insert(second, position - username + 1)
			end
		end
		local name = Rich.emphasise(string.sub(text, 1, username - 1), first)
		local rest = Rich.emphasise(string.sub(text, username), second)
		return `{name}<font color="#{usernameColor:ToHex()}">{rest}</font>`
	end
	local parts: { string } = {}
	local last = 0
	local index = 1
	while index <= #positions do
		local from = positions[index]
		local to = from
		while positions[index + 1] == to + 1 do
			index += 1
			to += 1
		end
		table.insert(parts, Rich.escape(string.sub(text, last + 1, from - 1)))
		table.insert(parts, `<b>{Rich.escape(string.sub(text, from, to))}</b>`)
		last = to
		index += 1
	end
	table.insert(parts, Rich.escape(string.sub(text, last + 1)))
	return table.concat(parts)
end

return Rich
