--!strict
--- Reads and writes lengths of time such as "1h30m", "7d" or "perm".

local Duration = {}

--- Returned by Parse for durations that never end.
Duration.PERMANENT = math.huge

local UNITS: { [string]: number } = {
	s = 1,
	sec = 1,
	second = 1,
	m = 60,
	min = 60,
	minute = 60,
	h = 3600,
	hr = 3600,
	hour = 3600,
	d = 86400,
	day = 86400,
	w = 604800,
	week = 604800,
	mo = 2592000,
	month = 2592000,
	y = 31536000,
	year = 31536000,
}

local FOREVER: { [string]: boolean } = { perm = true, permanent = true, forever = true, inf = true }

--- Units used when formatting, largest first.
local DISPLAY = { { 86400, "day" }, { 3600, "hour" }, { 60, "minute" }, { 1, "second" } }

--- Seconds in one of a unit such as "m", "min" or "hours", in lower case. Nil when there is no such unit.
function Duration.UnitOf(unit: string): number?
	return UNITS[unit] or UNITS[(string.gsub(unit, "s$", ""))]
end

--- Seconds described by the text, Duration.PERMANENT, or nil when it isn't a duration.
--- A bare number is taken as minutes.
function Duration.Parse(text: string): number?
	local lowered = string.lower(text)
	if FOREVER[lowered] then
		return Duration.PERMANENT
	end

	if string.match(lowered, "^%d+$") then
		lowered ..= "m"
	end

	local total = 0
	local position = 1
	while position <= #lowered do
		local start, finish, amount, unit = string.find(lowered, "^(%d+)(%a+)", position)
		if not start or not finish then
			return nil
		end
		local seconds = Duration.UnitOf(unit :: string)
		if not seconds then
			return nil
		end
		total += (tonumber(amount) :: number) * seconds
		position = finish + 1
	end

	-- So many digits that they overflow must not turn into a permanent duration.
	return if total > 0 and total < Duration.PERMANENT then total else nil
end

--- A readable form using at most two units, e.g. "1 day 4 hours".
function Duration.Format(seconds: number): string
	if seconds == Duration.PERMANENT then
		return "permanently"
	end

	local remaining = math.max(0, math.floor(seconds))
	local parts = {}
	for _, entry in DISPLAY do
		local size, label = entry[1] :: number, entry[2] :: string
		local count = remaining // size
		if count > 0 and #parts < 2 then
			table.insert(parts, `{count} {label}{if count == 1 then "" else "s"}`)
			remaining -= count * size
		elseif #parts > 0 then
			break
		end
	end

	return if #parts > 0 then table.concat(parts, " ") else "0 seconds"
end

return Duration
