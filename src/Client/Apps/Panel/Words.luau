--!strict
--- Times and counts in words.

local LocalizationService = game:GetService("LocalizationService")
local Workspace = game:GetService("Workspace")

local Words = {}

--- Older than this is given as a date.
local LONG_AGO = 30 * 86400

--- Largest first: seconds, short and long name.
local UNITS = { { 86400, "day" }, { 3600, "hour" }, { 60, "min" } }

--- Unix time on the server, which is what everything here was recorded with.
function Words.now(): number
	return Workspace:GetServerTimeNow()
end

local function format(time: number, pattern: string): string
	local moment = DateTime.fromUnixTimestamp(time)
	local ok, text = pcall(function()
		return moment:FormatLocalTime(pattern, LocalizationService.RobloxLocaleId)
	end)
	-- Not every locale that Roblox reports can be formatted.
	return if ok then text else moment:FormatLocalTime(pattern, "en-us")
end

--- The date and time where the player is, e.g. "Jan 3, 2026 2:05 PM".
function Words.exact(time: number): string
	return format(time, "lll")
end

--- The day and time within the next week where the player is, e.g. "Fri 18:00".
function Words.soon(time: number): string
	return format(time, "ddd HH:mm")
end

--- "3 hours", rounded down to one unit.
local function length(seconds: number): string
	for _, unit in UNITS do
		local count = seconds // (unit[1] :: number)
		if count >= 1 then
			return `{count} {unit[2]}{if count == 1 or unit[2] == "min" then "" else "s"}`
		end
	end
	return "less than a min"
end

--- "7 days", to the nearest unit: a ban for a week shouldn't start out with six days left.
local function remaining(seconds: number): string
	local whole = math.ceil(seconds / 60) * 60
	for _, unit in UNITS do
		local size = unit[1] :: number
		if whole >= size then
			-- Half a unit more turns rounding down into rounding to the nearest.
			return length((whole + size / 2) // size * size)
		end
	end
	return length(whole)
end

--- How long ago something was, e.g. "Now", "5 min ago" or "Jan 3, 2026".
function Words.ago(time: number, now: number): string
	local seconds = now - time
	if seconds < 60 then
		return "Now"
	elseif seconds > LONG_AGO then
		return format(time, "ll")
	end
	return `{length(seconds)} ago`
end

--- When something ends, e.g. "Ends in 5 hours".
function Words.ending(expires: number?, now: number): string
	if not expires then
		return "Permanent"
	end
	return if expires > now then `Ends in {remaining(expires - now)}` else "Ended"
end

--- How much of a punishment is left, in as few words as possible: "5 hours" or "Permanent".
function Words.left(expires: number?, now: number): string
	if not expires then
		return "Permanent"
	end
	return if expires > now then remaining(expires - now) else "Ended"
end

function Words.count(amount: number, noun: string): string
	return `{amount} {noun}{if amount == 1 then "" else "s"}`
end

return Words
