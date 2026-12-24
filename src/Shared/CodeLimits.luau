--!strict
--[[
	Limits for code that people run, and how they are written:

		quick                          a preset
		normal,timeout=300             a preset with changes
		steps=5m,busy=0.5              the defaults with changes

	Lumen's limiter counts steps (one for each call of a function and each turn of a loop), and calls
	back every so many of them. Execution compares what a run has used with these numbers there. That is
	also why they can change while code is running, all but CheckEvery.

	A form is more forgiving than a command: ReadTyped also takes "5 min", "1h", "200 mb" and "2 million", and
	reads back everything that Words writes.
]]

local Duration = require(script.Parent.Duration)

export type Limits = {
	--- Seconds that code may go on without a pause. The server or device stands still meanwhile, so
	--- there is always a limit.
	Busy: number,
	--- Steps in total. 0 is no limit, here and for the others below.
	Steps: number,
	--- Steps per second, averaged over some seconds.
	Rate: number,
	--- Seconds since the start, waiting included.
	Timeout: number,
	--- Megabytes that all scripts together may use more than when the run started.
	Memory: number,
	--- Steps between two looks at everything above.
	CheckEvery: number,
}

export type Field = {
	Id: string,
	--- How it is written in a command.
	Key: string,
	Label: string,
	Unit: string,
	--- What it does, for someone who hasn't heard of it.
	Explain: string,
	--- It can't be turned off.
	Always: boolean?,
	Min: number,
	Max: number,
	--- What a form offers to choose from, lowest first. No limit comes on top unless it is Always.
	Common: { number },
}

export type Preset = { Id: string, Label: string, Explain: string, Limits: Limits }

local CodeLimits = {}

--- Seconds over which Rate is averaged, so that a short burst is fine.
CodeLimits.RATE_WINDOW = 5

--- Characters of a saved script's name and description.
CodeLimits.MAX_NAME = 40
CodeLimits.MAX_DESCRIPTION = 120
--- Characters of the longest code that is checked while someone writes it. Compiling more would hold up
--- the server every time they stop typing.
CodeLimits.MAX_CHECKED = 30000
--- Longer code has no colours in the editor. The same as MAX_HIGHLIGHTED in Shared/CodeEditor, which Dex gets
--- without this module.
CodeLimits.MAX_HIGHLIGHTED = 20000

CodeLimits.Fields = {
	{
		Id = "Busy",
		Key = "busy",
		Label = "Without a pause",
		Unit = "seconds",
		Explain = "How long it may keep going without task.wait or another pause. "
			.. "Everything else stands still for that long.",
		Always = true,
		Min = 0.05,
		Max = 10,
		Common = { 0.1, 0.25, 0.5, 1, 2, 5, 10 },
	},
	{
		Id = "Timeout",
		Key = "timeout",
		Label = "Time in total",
		Unit = "seconds",
		Explain = "How long after the start it is stopped. Time spent waiting counts too.",
		Min = 0.1,
		Max = 604800,
		Common = { 5, 30, 60, 300, 1800, 3600, 86400 },
	},
	{
		Id = "Steps",
		Key = "steps",
		Label = "Steps in total",
		Unit = "steps",
		Explain = "Each turn of a loop and each call of a function is a step. They add up until the end, "
			.. "so code that is meant to go on reaches any limit at some point.",
		Min = 1,
		Max = 1e12,
		Common = { 1e5, 1e6, 1e7, 5e7, 1e8, 1e9 },
	},
	{
		Id = "Rate",
		Key = "rate",
		Label = "Steps per second",
		Unit = "steps",
		Explain = `An average over {CodeLimits.RATE_WINDOW} seconds. Suits code that goes on for a long time.`,
		Min = 100,
		Max = 1e9,
		Common = { 1e4, 5e4, 1e5, 5e5, 1e6 },
	},
	{
		Id = "Memory",
		Key = "memory",
		Label = "Memory",
		Unit = "MB",
		Explain = "How much more memory may be in use than at the start. It is measured for all scripts "
			.. "together, so it is a rough limit and others can use it up.",
		Min = 1,
		Max = 10000,
		Common = { 50, 100, 200, 500, 1000 },
	},
	{
		Id = "CheckEvery",
		Key = "every",
		Label = "Check every",
		Unit = "steps",
		Explain = "How often the limits are looked at. Fewer steps stop it sooner and make it slower. "
			.. "Can't be changed while it runs.",
		Always = true,
		Min = 1,
		Max = 65536,
		Common = { 64, 256, 1024, 4096 },
	},
} :: { Field }

--- No maximum for any of them.
CodeLimits.None = { Busy = 0, Steps = 0, Rate = 0, Timeout = 0, Memory = 0, CheckEvery = 0 } :: Limits

--- In the order they are shown. The first is the strictest.
CodeLimits.Presets = {
	{
		Id = "quick",
		Label = "Quick",
		Explain = "For a line or two that is done at once.",
		Limits = { Busy = 0.25, Steps = 1e6, Rate = 0, Timeout = 5, Memory = 50, CheckEvery = 256 },
	},
	{
		Id = "normal",
		Label = "Normal",
		Explain = "For code that does some work and ends within a few minutes.",
		Limits = { Busy = 1, Steps = 5e7, Rate = 0, Timeout = 300, Memory = 200, CheckEvery = 256 },
	},
	{
		Id = "long",
		Label = "Long running",
		Explain = "For loops that wait and for events. It may go on until someone stops it, "
			.. "but only use a little at a time.",
		Limits = { Busy = 0.25, Steps = 0, Rate = 5e4, Timeout = 0, Memory = 0, CheckEvery = 256 },
	},
	{
		Id = "none",
		Label = "No limit",
		Explain = "Only stops when it never pauses. For code you have tried before.",
		Limits = { Busy = 10, Steps = 0, Rate = 0, Timeout = 0, Memory = 0, CheckEvery = 1024 },
	},
} :: { Preset }

function CodeLimits.FindPreset(id: string): Preset?
	for _, preset in CodeLimits.Presets do
		if preset.Id == id then
			return preset
		end
	end
	return nil
end

function CodeLimits.FindField(key: string): Field?
	for _, field in CodeLimits.Fields do
		if field.Key == key then
			return field
		end
	end
	return nil
end

--- The limits with everything above the maximum brought down to it. A maximum of 0 allows anything.
function CodeLimits.Clamp(limits: Limits, maximum: Limits): Limits
	local result: any = table.clone(limits)
	for _, field in CodeLimits.Fields do
		local value, most = result[field.Id], (maximum :: any)[field.Id]
		if most > 0 and (value == 0 or value > most) then
			result[field.Id] = most
		end
	end
	return result
end

--- The preset that is the same once the maximum is applied to it, or nil.
function CodeLimits.PresetOf(limits: Limits, maximum: Limits): Preset?
	for _, preset in CodeLimits.Presets do
		local same = true
		local clamped = CodeLimits.Clamp(preset.Limits, maximum)
		for _, field in CodeLimits.Fields do
			same = same and (clamped :: any)[field.Id] == (limits :: any)[field.Id]
		end
		if same then
			return preset
		end
	end
	return nil
end

local SUFFIXES: { [string]: number } = { k = 1e3, m = 1e6, b = 1e9 }

--- Takes away what multiplying by a unit adds: 16.1 * 1000 isn't quite 16100.
local function tidy(value: number): number
	local whole = math.round(value)
	return if math.abs(value - whole) < 1e-9 * whole then whole else value
end

--- What is wrong with a number for a field, as the end of a sentence, or nil. Write turns its bounds into text.
local function problemOf(value: number, field: Field, write: (value: number) -> string): string?
	if value < field.Min or value > field.Max then
		return `has to be from {write(field.Min)} to {write(field.Max)}.`
	elseif field.Unit == "steps" and value % 1 ~= 0 then
		return "has to be a whole number."
	end
	return nil
end

--- Reads a number such as "5", "0.5", "20k" or "5m", or "none" for no limit.
local function readNumber(text: string, field: Field): (number?, string?)
	if text == "none" or text == "0" then
		if field.Always then
			return nil, `{field.Label} always needs a limit.`
		end
		return 0, nil
	end
	local digits, suffix = string.match(text, "^(%d*%.?%d*)([kmb]?)$")
	local value = if digits then tonumber(digits) else nil
	if not value then
		return nil, `{field.Key} needs a number, not "{text}".`
	end
	value = tidy((value :: number) * (SUFFIXES[suffix :: string] or 1))
	local problem = problemOf(value :: number, field, CodeLimits.Number)
	if problem then
		return nil, `{field.Key} {problem}`
	end
	return value, nil
end

--- A number the way it is typed: 5m rather than 5000000.
function CodeLimits.Number(value: number): string
	for _, unit in { { 1e9, "b" }, { 1e6, "m" }, { 1e3, "k" } } do
		local size, suffix = unit[1] :: number, unit[2] :: string
		if value >= size and value % (size / 10) == 0 then
			return `{value / size}{suffix}`
		end
	end
	return if value % 1 == 0 then string.format("%d", value) else tostring(value)
end

--- 1234567 as "1,234,567".
local function grouped(value: number): string
	local whole, rest = string.match(tostring(value), "^(%d+)(.*)$")
	local reversed = string.gsub(string.reverse(whole :: string), "(%d%d%d)", "%1,")
	return `{string.gsub(string.reverse(reversed), "^,", "")}{rest}`
end

--- Large numbers in words: "50 million" or "20,000".
local function amount(value: number): string
	for _, unit in { { 1e12, "trillion" }, { 1e9, "billion" }, { 1e6, "million" } } do
		local size, name = unit[1] :: number, unit[2] :: string
		if value >= size and value % (size / 100) == 0 then
			return `{value / size} {name}`
		end
	end
	return grouped(value)
end

--- A length of time in the largest unit that needs no fraction: "5 minutes", "90 seconds".
local function time(seconds: number): string
	local count, name = seconds, "second"
	for _, unit in { { 86400, "day" }, { 3600, "hour" }, { 60, "minute" } } do
		local size = unit[1] :: number
		if seconds >= size and seconds % size == 0 then
			count, name = seconds / size, unit[2] :: string
			break
		end
	end
	return `{grouped(count)} {name}{if count == 1 then "" else "s"}`
end

--- A limit in words, with its unit: "5 minutes", "1 million steps", "200 MB" or "No limit".
function CodeLimits.Words(field: Field, value: number): string
	if value == 0 then
		return "No limit"
	elseif field.Unit == "seconds" then
		return time(value)
	elseif field.Unit == "steps" then
		return `{amount(value)} {if value == 1 then "step" else "steps"}`
	end
	return `{grouped(value)} {field.Unit}`
end

--- A limit as text for a list, e.g. "Time in total: 5 minutes".
function CodeLimits.Describe(field: Field, value: number): string
	return `{field.Label}: {if field.Unit == "steps" and value > 0
		then amount(value)
		else CodeLimits.Words(field, value)}`
end

--- The values a form offers for a field, and whether the maximum leaves out any. The maximum itself is
--- always among them. 0 is no limit, here and as the maximum.
function CodeLimits.Offer(field: Field, maximum: number): ({ number }, boolean)
	local most = if maximum > 0 then math.min(maximum, field.Max) else math.huge
	local values, isCut = {}, false
	for _, value in field.Common do
		if value <= most then
			table.insert(values, value)
		else
			isCut = true
		end
	end
	if maximum > 0 and values[#values] ~= most then
		table.insert(values, most)
	end
	if not field.Always then
		if maximum > 0 then
			isCut = true
		else
			table.insert(values, 0)
		end
	end
	return values, isCut
end

--- What the units of a form stand for, besides those of time in Duration.
local UNITS: { [string]: { [string]: number } } = {
	seconds = { ms = 0.001, k = 1e3 },
	steps = {
		k = 1e3,
		thousand = 1e3,
		m = 1e6,
		mil = 1e6,
		mio = 1e6,
		million = 1e6,
		b = 1e9,
		bn = 1e9,
		billion = 1e9,
		t = 1e12,
		trillion = 1e12,
	},
	MB = {
		kb = 1 / 1024,
		k = 1e3,
		m = 1,
		mb = 1,
		megabyte = 1,
		megabytes = 1,
		g = 1024,
		gb = 1024,
		gigabyte = 1024,
		gigabytes = 1024,
	},
}

local OFF: { [string]: boolean } =
	{ [""] = true, ["0"] = true, none = true, off = true, ["no limit"] = true, unlimited = true }

--- Reads what someone typed into a form: a number with or without a unit, where a command only takes k, m
--- and b. M is minutes for a time and MB for memory. 0 of any unit is no limit. Returns nil and the reason when
--- it can't be read.
function CodeLimits.ReadTyped(typed: string, field: Field): (number?, string?)
	local text = string.lower(string.match(typed, "^%s*(.-)%s*$") :: string)
	local function off(): (number?, string?)
		if field.Always then
			return nil,
				if text == ""
					then "This one always needs a number."
					else `{field.Label} always needs a limit.`
		end
		return 0, nil
	end
	if OFF[text] then
		return off()
	end
	local wrong = `It needs a number, not "{string.gsub(typed, "%s+$", "")}".`
	if field.Unit == "steps" then
		if field.Id == "Rate" then
			for _, ending in { "%s*/%s*s$", "%s*per second$", "%s*a second$" } do
				text = string.gsub(text, ending, "") :: string
			end
		end
		text = string.gsub(text, "%s*steps?$", "") :: string
	end
	-- 1,000,000 and 1 000 000 are grouped, and any other comma is a decimal one.
	if string.find(text, "^[1-9]%d?%d?[, ]%d%d%d%f[%D]") then
		text = string.gsub(text, "[, ](%d%d%d)%f[%D]", "%1") :: string
	end
	text = string.gsub(text, ",", ".") :: string

	local total, count, bare = 0, 0, false
	local position = 1
	while position <= #text do
		local _, finish, digits, unit = string.find(text, "^%s*(%d*%.?%d*)%s*(%a*)", position)
		local number = tonumber(digits)
		local size = if unit == ""
			then 1
			else UNITS[field.Unit][unit :: string] or (if field.Unit == "seconds"
				then Duration.UnitOf(unit :: string)
				else nil)
		if not number or not size then
			return nil, wrong
		end
		total += number * (size :: number)
		count += 1
		bare = bare or unit == ""
		position = (finish :: number) + 1
	end
	-- Only times have several parts, as in "1h 30min".
	if count == 0 or (count > 1 and (bare or field.Unit ~= "seconds")) then
		return nil, wrong
	end
	-- 123.4 * 0.001 isn't quite 0.1234 either.
	total = tonumber(string.format("%.12g", total)) :: number
	if total == 0 then
		return off()
	end
	local problem = problemOf(total, field, function(value)
		return CodeLimits.Words(field, value)
	end)
	if problem then
		return nil, `It {problem}`
	end
	return total, nil
end

--- Reads limits as they are written in a command. What isn't mentioned stays as in `base`.
--- Returns nil and the reason when it can't be read.
function CodeLimits.Parse(text: string, base: Limits): (Limits?, string?)
	local result: any = table.clone(base)
	for index, part in string.split(string.lower(text), ",") do
		part = string.match(part, "^%s*(.-)%s*$") :: string
		local key, value = string.match(part, "^(%l+)=(.*)$")
		if not key then
			local preset = CodeLimits.FindPreset(part)
			if not preset then
				return nil, `"{part}" is neither quick, normal, long or none, nor a limit such as timeout=60.`
			elseif index > 1 then
				return nil, "A preset has to come first."
			end
			result = table.clone(preset.Limits)
			continue
		end
		local field = CodeLimits.FindField(key)
		if not field then
			local keys = {}
			for _, known in CodeLimits.Fields do
				table.insert(keys, known.Key)
			end
			return nil, `There is no limit called "{key}". Choose from {table.concat(keys, ", ")}.`
		end
		local number, problem = readNumber(value :: string, field)
		if not number then
			return nil, problem
		end
		result[field.Id] = number
	end
	return result, nil
end

--- Writes limits so that Parse reads them back the same, whatever its base is: a preset, with what
--- differs from it.
function CodeLimits.Format(limits: Limits): string
	local shortest: string? = nil
	local fewest = math.huge
	for _, preset in CodeLimits.Presets do
		local parts = { preset.Id }
		for _, field in CodeLimits.Fields do
			local value = (limits :: any)[field.Id]
			if value ~= (preset.Limits :: any)[field.Id] then
				table.insert(parts, `{field.Key}={if value == 0 then "none" else CodeLimits.Number(value)}`)
			end
		end
		if #parts < fewest then
			fewest, shortest = #parts, table.concat(parts, ",")
		end
	end
	return shortest :: string
end

--- Reads limits that were saved or sent. Returns nil when they aren't usable.
function CodeLimits.Read(value: any): Limits?
	if type(value) ~= "table" then
		return nil
	end
	local result: any = {}
	for _, field in CodeLimits.Fields do
		local number = value[field.Id]
		local isOff = number == 0 and not field.Always
		if type(number) ~= "number" or not (isOff or (number >= field.Min and number <= field.Max)) then
			return nil
		end
		result[field.Id] = number
	end
	return result
end

return CodeLimits
