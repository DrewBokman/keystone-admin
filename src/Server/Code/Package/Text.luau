--!strict
--- Turns what code prints, returns and raises into short plain text.

--- What a line of output is.
export type Kind = "print" | "warn" | "error" | "result"
export type Line = {
	Kind: Kind,
	Text: string,
	--- The line of the code that an error is about.
	Line: number?,
}

local Text = {}

--- Characters of one line of output.
Text.MAX_LENGTH = 1000
--- Lines of output that are kept for each run.
Text.MAX_LINES = 300
--- Entries of a table that are shown, and tables within tables.
local MAX_ENTRIES = 20
local MAX_DEPTH = 3
--- Values that one print may have.
local MAX_VALUES = 50

--- The same as Shared/Cut, which isn't there on a device.
local function cut(text: string, length: number): string
	while length > 0 and string.find(text, "^[\128-\191]", length + 1) do
		length -= 1
	end
	return string.sub(text, 1, length)
end

--- Cuts text to its limit and replaces what a label can't show.
function Text.Clean(text: string): string
	local isCut = #text > Text.MAX_LENGTH
	if isCut then
		text = cut(text, Text.MAX_LENGTH)
	end
	text = string.gsub(text, "\r\n?", "\n")
	if not utf8.len(text) then
		text = string.gsub(text, "[\128-\255]", "?")
	end
	text = string.gsub(text, "[%z\1-\8\11-\31\127]", "?")
	return if isCut then `{text}...` else text
end

--- Removes lines until no more than this many are left, and returns how many went. What was printed goes
--- first, from the oldest, so that a loop with a print can't push out the error or the result after it.
function Text.Trim(lines: { Line }, most: number): number
	local excess = #lines - most
	if excess <= 0 then
		return 0
	end
	local printed = 0
	for _, line in lines do
		printed += if line.Kind == "print" or line.Kind == "warn" then 1 else 0
	end
	local fromPrinted = math.min(excess, printed)
	local fromOthers = excess - fromPrinted
	local kept = 0
	for index = 1, #lines do
		local line = lines[index]
		local isPrinted = line.Kind == "print" or line.Kind == "warn"
		if isPrinted and fromPrinted > 0 then
			fromPrinted -= 1
		elseif not isPrinted and fromOthers > 0 then
			fromOthers -= 1
		else
			kept += 1
			lines[kept] = line
		end
	end
	for index = #lines, kept + 1, -1 do
		lines[index] = nil
	end
	return excess
end

--- tostring for any value, also one whose __tostring raises.
local function toString(value: any): string
	local ok, text = pcall(tostring, value)
	return if ok and type(text) == "string" then text else `a {typeof(value)} without a name`
end

--- What print shows for its arguments.
function Text.Join(...: any): string
	local count = select("#", ...)
	local parts = table.create(math.min(count, MAX_VALUES))
	for index = 1, math.min(count, MAX_VALUES) do
		local value = select(index, ...)
		parts[index] = if type(value) == "table" and getmetatable(value) == nil
			then Text.Describe(value)
			else toString(value)
	end
	return table.concat(parts, " ")
end

local function describe(value: any, depth: number, seen: { [any]: boolean }): string
	if type(value) == "string" then
		return string.format("%q", cut(value, Text.MAX_LENGTH))
	elseif typeof(value) == "Instance" then
		local ok, path = pcall(value.GetFullName, value)
		return if ok and path ~= "" then path else toString(value)
	elseif type(value) ~= "table" or getmetatable(value) ~= nil then
		return toString(value)
	elseif seen[value] then
		return "{ itself }"
	elseif depth > MAX_DEPTH then
		return "{ ... }"
	end

	seen[value] = true
	local parts = {}
	local count = 0
	local length = #value
	for key, entry in value do
		count += 1
		if count > MAX_ENTRIES then
			table.insert(parts, "...")
			break
		end
		local shown = describe(entry, depth + 1, seen)
		if type(key) == "number" and key >= 1 and key <= length and key % 1 == 0 then
			table.insert(parts, shown)
		elseif type(key) == "string" and string.match(key, "^[%a_][%w_]*$") then
			table.insert(parts, `{key} = {shown}`)
		else
			table.insert(parts, `[{describe(key, depth + 1, seen)}] = {shown}`)
		end
	end
	seen[value] = nil
	return if #parts == 0 then "{}" else `\{ {table.concat(parts, ", ")} }`
end

--- A value as it would be written in code, as far as that is possible.
function Text.Describe(value: any): string
	return describe(value, 1, {})
end

--- An error without the name of the code, and the line it was on.
function Text.ReadError(problem: any, name: string): (string, number?)
	if problem == nil then
		return "It failed without a message.", nil
	elseif type(problem) ~= "string" then
		return Text.Describe(problem), nil
	end
	local prefix = `{name}:`
	if string.sub(problem, 1, #prefix) == prefix then
		local line, message = string.match(problem, "^(%d+): (.*)$", #prefix + 1)
		if line then
			return message :: string, tonumber(line)
		end
	end
	return problem, nil
end

-- Code on a device can get hold of this module.
return table.freeze(Text)
