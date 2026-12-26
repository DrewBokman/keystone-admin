--!strict
--- The numbers that staff can be sorted by, and how they are written.

local Client = script.Parent.Parent.Parent.Parent
local StaffStats = require(Client.Stores.StaffStats)
local Words = require(script.Parent.Parent.Words)

type Person = StaffStats.Person
type Summary = StaffStats.Summary

export type Value = {
	--- The name of the number in a summary, or "Name".
	Id: string,
	Label: string,
	--- A time in seconds, of which the shortest is the best.
	IsTime: boolean?,
}

local Values = {}

--- In the order they are offered.
Values.All = {
	{ Id = "Closed", Label = "Reports closed" },
	{ Id = "Taken", Label = "Reports taken" },
	{ Id = "TakeTime", Label = "Fastest to take reports", IsTime = true },
	{ Id = "CloseTime", Label = "Fastest to close reports", IsTime = true },
	{ Id = "Reopened", Label = "Opened again by others" },
	{ Id = "Warnings", Label = "Warnings" },
	{ Id = "Mutes", Label = "Mutes" },
	{ Id = "Kicks", Label = "Kicks" },
	{ Id = "Bans", Label = "Bans" },
	{ Id = "Active", Label = "Active days" },
	{ Id = "Name", Label = "Name" },
} :: { Value }

function Values.Find(id: string): Value
	for _, value in Values.All do
		if value.Id == id then
			return value
		end
	end
	return Values.All[1]
end

--- The summary of the last 7 or 30 days.
function Values.Of(numbers: StaffStats.Numbers, range: string): Summary
	return if range == "Month" then numbers.Month else numbers.Week
end

--- "40 s", "3 min" or "2.5 hours". Rough, as the numbers are.
function Values.Time(seconds: number?): string
	if not seconds then
		return "–"
	elseif seconds < 57 then
		return `{math.max(5, math.round(seconds / 5) * 5)} s`
	elseif seconds < 57 * 60 then
		return `{math.max(1, math.round(seconds / 60))} min`
	end
	local hours = math.round(seconds / 1800) / 2
	return `{hours} {if hours == 1 then "hour" else "hours"}`
end

--- What stands at the right of somebody in the list.
function Values.Write(value: Value, summary: Summary): string
	if value.Id == "Name" then
		return ""
	end
	local number = (summary :: any)[value.Id]
	if value.IsTime then
		return Values.Time(number)
	end
	return if value.Id == "Active" then Words.count(number, "day") else tostring(number)
end

--- Sorted by a number, the most first, or the shortest time. Those without any time come last, and the names decide
--- between those that are the same.
function Values.Sort(people: { Person }, value: Value, range: string): { Person }
	local list = table.clone(people)
	local function rank(person: Person): number
		if value.Id == "Name" then
			return 0
		end
		local number = (Values.Of(person, range) :: any)[value.Id]
		return if value.IsTime then number or math.huge else -number
	end
	table.sort(list, function(a: Person, b: Person)
		local first, second = rank(a), rank(b)
		if first ~= second then
			return first < second
		elseif a.Name ~= b.Name then
			return string.lower(a.Name) < string.lower(b.Name)
		end
		return a.UserId < b.UserId
	end)
	return list
end

return Values
