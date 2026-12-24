--!nonstrict

local Highlighter = {}

local KEYWORDS, GLOBALS = {}, {}
for word in
	string.gmatch(
		"and break continue do else elseif end export for function if in local not or repeat return self then until while",
		"%a+"
	)
do
	KEYWORDS[word] = true
end
for word in
	string.gmatch(
		"assert bit32 buffer coroutine debug error game getfenv getmetatable ipairs loadstring math next os pairs pcall"
			.. " print rawequal rawget rawset require script select setfenv setmetatable shared string table task tick time"
			.. " tonumber tostring type typeof unpack utf8 vector wait warn workspace xpcall Enum Instance CFrame Vector2"
			.. " Vector3 UDim UDim2 Color3 BrickColor Ray Rect Region3 TweenInfo NumberRange NumberSequence ColorSequence"
			.. " RaycastParams OverlapParams Random Font DateTime PhysicalProperties _G",
		"[%w_]+"
	)
do
	GLOBALS[word] = true
end

local function escape(text: string): string
	if not string.find(text, "[&<>\"']") then
		return text
	end
	return (
		string.gsub(text, "[&<>\"']", {
			["&"] = "&amp;",
			["<"] = "&lt;",
			[">"] = "&gt;",
			['"'] = "&quot;",
			["'"] = "&apos;",
		})
	)
end

-- The end of the string or comment that starts at a position
local function findLongEnd(source: string, start: number, equals: string): number
	local _, finish = string.find(source, `]{equals}]`, start, true)
	return finish or #source
end

local function findStringEnd(source: string, start: number): number
	local quote = string.sub(source, start, start)
	local position = start + 1
	while position <= #source do
		local character = string.sub(source, position, position)
		if character == "\\" then
			position += 1
			if string.sub(source, position, position) == "z" then
				position = (string.find(source, "%S", position + 1) or #source + 1) - 1
			end
		elseif character == quote or (character == "\n" and quote ~= "`") then
			return position
		end
		position += 1
	end
	return #source
end

--- Splits code into { Text, Kind }, where Kind is nil for text that isn't colored. Nothing of the code is lost.
function Highlighter.tokenize(source: string)
	local tokens = {}
	local position = 1
	local function add(finish, kind)
		table.insert(tokens, { Text = string.sub(source, position, finish), Kind = kind })
		position = finish + 1
	end

	while position <= #source do
		local character = string.sub(source, position, position)
		-- Most characters can't start either, and this runs for every one of them.
		local commentEquals = if character == "-"
			then string.match(source, "^%-%-%[(=*)%[", position)
			else nil
		local stringEquals = if character == "[" then string.match(source, "^%[(=*)%[", position) else nil
		if commentEquals then
			add(findLongEnd(source, position, commentEquals), "Comment")
		elseif string.sub(source, position, position + 1) == "--" then
			local newline = string.find(source, "\n", position, true)
			add(if newline then newline - 1 else #source, "Comment")
		elseif stringEquals then
			add(findLongEnd(source, position, stringEquals), "String")
		elseif character == '"' or character == "'" or character == "`" then
			add(findStringEnd(source, position), "String")
		elseif string.find(character, "%d") then
			local _, finish = string.find(source, "^[%w_%.]+", position)
			add(finish, "Number")
		elseif string.find(character, "[%a_]") then
			local _, finish = string.find(source, "^[%w_]+", position)
			local word = string.sub(source, position, finish)
			local kind
			if KEYWORDS[word] then
				kind = "Keyword"
			elseif word == "true" or word == "false" or word == "nil" then
				kind = "Number"
			elseif string.find(source, "^%s*[%(\"'{]", finish + 1) then
				kind = "Call"
			elseif GLOBALS[word] then
				kind = "Global"
			end
			add(finish, kind)
		else
			local _, finish = string.find(source, "^%s+", position)
			add(finish or position, nil)
		end
	end
	return tokens
end

--- Code the way an editor holds it: with 4 spaces for a tab, and only line feeds between lines.
function Highlighter.normalize(source: string): string
	return (string.gsub(string.gsub(source, "\r", ""), "\t", "    "))
end

--- Returns code as rich text. Colors are hex codes by kind.
function Highlighter.format(source: string, colors: { [string]: string }): string
	local parts = {}
	for _, token in Highlighter.tokenize(source) do
		local color = token.Kind and colors[token.Kind]
		local text = escape(token.Text)
		table.insert(parts, if color then `<font color="#{color}">{text}</font>` else text)
	end
	return table.concat(parts)
end

return Highlighter
