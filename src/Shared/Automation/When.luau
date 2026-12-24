--!strict
--[[
	When a scheduled event runs. It is written as a text that people can read:

		every 60               every 60 minutes, counted from when the server started
		at 18:30               every day at that time
		at 6:30 PM mon,fri     only on these days
		after 10               once, 10 minutes after the server started

	Times are in UTC, since servers are all over the world. Shift turns them into somebody's own time and back.
	Weeks begin on Sunday, as in Roblox and Luau.
]]

local Duration = require(script.Parent.Parent.Duration)

export type Kind = "every" | "at" | "after"

export type When = {
	Kind: Kind,
	--- For "every" and "after".
	Minutes: number?,
	--- Minutes after midnight, for "at".
	Time: number?,
	--- Which days, Sunday first, for "at".
	Days: { boolean }?,
}

local When = {}

--- Less often would be a nuisance for everyone in the server.
When.MIN_EVERY = 5
When.MAX_MINUTES = 1440

When.DAYS = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" }
When.DAY_NAMES = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

local DAY = 86400

local HELP = 'Write when it should run: "every 60", "at 18:30", "at 18:30 mon,fri" or "after 10".'

local function countDays(days: { boolean }): number
	local count = 0
	for _, isOn in days do
		count += if isOn then 1 else 0
	end
	return count
end

--- Whole minutes in "60", "60 minutes" or "2h", or nil.
local function readMinutes(text: string): number?
	local seconds = Duration.Parse((string.gsub(text, "%s", "")))
	return if seconds and seconds % 60 == 0 then seconds / 60 else nil
end

--- Reads a text. Returns nil and what is wrong with it when it can't be read.
function When.Parse(text: string): (When?, string?)
	local kind, rest = string.match(string.lower(text), "^%s*(%a+)%s+(.-)%s*$")
	if kind == "every" or kind == "after" then
		local minutes = readMinutes(rest :: string)
		local least = if kind == "every" then When.MIN_EVERY else 1
		if not minutes then
			return nil, HELP
		elseif minutes < least or minutes > When.MAX_MINUTES then
			return nil, `It can be from {least} to {When.MAX_MINUTES} minutes.`
		end
		return { Kind = kind :: Kind, Minutes = minutes }, nil
	elseif kind == "at" then
		local hourText, minuteText, dayText = string.match(rest :: string, "^(%d%d?):(%d%d)%s*(.*)$")
		if not hourText then
			-- "6 PM" is as clear as "6:00 PM". "18" alone could be anything.
			hourText, dayText = string.match(rest :: string, "^(%d%d?)%s*([ap]m%f[%A].*)$")
			minuteText = "0"
		end
		local hour, minute = tonumber(hourText or ""), tonumber(minuteText or "")
		local half, behind = string.match(dayText or "", "^([ap])m%f[%A]%s*(.*)$")
		if half and hour then
			dayText = behind
			hour = if hour >= 1 and hour <= 12 then hour % 12 + (if half == "p" then 12 else 0) else 24
		end
		if not hour or not minute or hour > 23 or minute > 59 then
			return nil, "Write the time as 18:30 or 6:30 PM."
		end
		local days: { boolean } = {}
		for index = 1, 7 do
			days[index] = dayText == ""
		end
		if dayText ~= "" then
			for _, piece in string.split(dayText :: string, ",") do
				local word = string.match(piece, "^%s*(.-)%s*$") :: string
				local index = if #word >= 3 then table.find(When.DAYS, string.sub(word, 1, 3)) else nil
				if not index or string.sub(string.lower(When.DAY_NAMES[index]), 1, #word) ~= word then
					return nil, `"{word}" is not a day. Use {table.concat(When.DAYS, ", ")}.`
				end
				days[index] = true
			end
		end
		return { Kind = "at", Time = hour * 60 + minute, Days = days }, nil
	end
	return nil, HELP
end

--- "18:30" from minutes after midnight.
function When.FormatTime(time: number): string
	return string.format("%02d:%02d", time // 60, time % 60)
end

--- Writes it as the text that Parse reads.
function When.Format(when: When): string
	if when.Kind ~= "at" then
		return `{when.Kind} {when.Minutes}`
	end
	local text = `at {When.FormatTime(when.Time :: number)}`
	local days = when.Days :: { boolean }
	if countDays(days) == 7 then
		return text
	end
	local names: { string } = {}
	for index, name in When.DAYS do
		if days[index] then
			table.insert(names, name)
		end
	end
	return `{text} {table.concat(names, ",")}`
end

--- The same moment on a clock that is ahead by some minutes. The days move along when it is past midnight there.
function When.Shift(when: When, minutes: number): When
	if when.Kind ~= "at" then
		return when
	end
	local total = (when.Time :: number) + minutes
	local moved = total // 1440
	local days: { boolean } = {}
	for index = 1, 7 do
		days[(index - 1 + moved) % 7 + 1] = (when.Days :: { boolean })[index]
	end
	return { Kind = "at", Time = total % 1440, Days = days }
end

--- What it says to people, such as "Every hour" or "Mondays and Fridays at 18:30". Times are shown as they are, so
--- shift them first.
function When.Describe(when: When): string
	if when.Kind == "every" then
		local minutes = when.Minutes :: number
		if minutes == 60 then
			return "Every hour"
		elseif minutes == When.MAX_MINUTES then
			return "Every 24 hours"
		end
		return `Every {Duration.Format(minutes * 60)}`
	elseif when.Kind == "after" then
		return `{Duration.Format((when.Minutes :: number) * 60)} after a server starts`
	end
	local days = when.Days :: { boolean }
	local time = When.FormatTime(when.Time :: number)
	local count = countDays(days)
	if count == 7 then
		return `Every day at {time}`
	elseif count == 5 and not days[1] and not days[7] then
		return `Weekdays at {time}`
	elseif count == 2 and days[1] and days[7] then
		return `Weekends at {time}`
	end
	local names: { string } = {}
	-- Monday first, as most calendars have it.
	for offset = 1, 7 do
		local index = offset % 7 + 1
		if days[index] then
			table.insert(
				names,
				if count > 2 then string.sub(When.DAY_NAMES[index], 1, 3) else `{When.DAY_NAMES[index]}s`
			)
		end
	end
	local list = if #names > 1
		then `{table.concat(names, ", ", 1, #names - 1)} and {names[#names]}`
		else names[1] or "Never"
	return `{list} at {time}`
end

--[[
	The next moment after `after`, in Unix time, or nil when there is none in this server.

	StartedAt is when the server started. LastAt is when an event of the kind "every" ran last or was set up here,
	if that was after the start. What was missed doesn't come back: the next moment is always one that is still to come.
]]
function When.Next(when: When, after: number, startedAt: number, lastAt: number?): number?
	if when.Kind == "after" then
		local at = startedAt + (when.Minutes :: number) * 60
		return if at > after then at else nil
	elseif when.Kind == "every" then
		local seconds = (when.Minutes :: number) * 60
		local from = lastAt or startedAt
		return from + (math.max(0, (after - from) // seconds) + 1) * seconds
	end
	local days = when.Days :: { boolean }
	local midnight = after // DAY * DAY
	for offset = 0, 7 do
		local day = midnight + offset * DAY
		local at = day + (when.Time :: number) * 60
		-- 1 January 1970 was a Thursday.
		if at > after and days[(day // DAY + 4) % 7 + 1] then
			return at
		end
	end
	return nil
end

return When
