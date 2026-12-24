--!strict
--[[
	Limits for code that people run, and how they are written:

		quick                          a preset
		normal,timeout=300             a preset with changes
		steps=5m,busy=0.5              the defaults with changes

	Lumen's limiter counts steps (one for each call of a function and each turn of a loop), and calls
	back every so many of them. Execution compares what a run has used with these numbers there. That is
	also why they can change while code is running, all but CheckEvery.
]]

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
	},
	{
		Id = "Timeout",
		Key = "timeout",
		Label = "Time in total",
		Unit = "seconds",
		Explain = "How long after the start it is stopped. Time spent waiting counts too.",
		Min = 0.1,
		Max = 604800,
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
	},
	{
		Id = "Rate",
		Key = "rate",
		Label = "Steps per second",
		Unit = "steps",
		Explain = `An average over {CodeLimits.RATE_WINDOW} seconds. Suits code that goes on for a long time.`,
		Min = 100,
		Max = 1e9,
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
	value = (value :: number) * (SUFFIXES[suffix :: string] or 1)
	-- 16.1 * 1000 isn't quite 16100.
	local whole = math.round(value :: number)
	if math.abs(value :: number - whole) < 1e-9 * whole then
		value = whole
	end
	if value < field.Min or value > field.Max then
		return nil,
			`{field.Key} has to be from {CodeLimits.Number(field.Min)} to {CodeLimits.Number(field.Max)}.`
	end
	if field.Unit == "steps" and value % 1 ~= 0 then
		return nil, `{field.Key} has to be a whole number.`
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

--- A limit as text for a list, e.g. "Time in total: 300 s".
function CodeLimits.Describe(field: Field, value: number): string
	local amount = if value == 0 then "none" else CodeLimits.Number(value)
	if value == 0 or field.Unit == "steps" then
		return `{field.Label}: {amount}`
	end
	return `{field.Label}: {amount} {if field.Unit == "seconds" then "s" else field.Unit}`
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
