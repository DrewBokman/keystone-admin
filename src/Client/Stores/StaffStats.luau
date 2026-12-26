--!strict
--- What staff did in the last weeks, and what of it the player looks at.

local Query = require(script.Parent.Query)
local State = require(script.Parent.Parent.Core.State)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Windows = require(script.Parent.Windows)

--- As the "staffstats" query gives them, which says what each is.
export type Summary = {
	Taken: number,
	Closed: number,
	Handled: number,
	Nothing: number,
	Unclear: number,
	Reopened: number,
	Warnings: number,
	Mutes: number,
	Kicks: number,
	Bans: number,
	Active: number,
	TakeTime: number?,
	CloseTime: number?,
}

export type Numbers = { Week: Summary, Month: Summary, PerDay: { number } }

export type Person = Numbers & {
	UserId: number,
	Name: string,
	Role: Types.CatalogRole?,
	IsMe: boolean,
}

export type Data = {
	SeesAll: boolean,
	People: { Person },
	Team: Numbers & { IsAll: boolean },
	Problem: string?,
}

local StaffStats = {}

StaffStats.List = Query.new("staffstats")

--- Stands for all of them together in the place of a user ID.
StaffStats.TEAM = 0

--- "Week" or "Month", which are 7 and 30 days.
StaffStats.Range = State.value("Week")
--- Name of a number in a summary that the list is sorted by, or "Name".
StaffStats.Sort = State.value("Closed")
--- User ID of who is shown, TEAM, or nil.
StaffStats.Shown = State.value(nil :: number?)

-- ;staffstats begins with the list again on a phone.
Windows.PanelRequest:onChange(function(request)
	if request.Page == "staff" then
		StaffStats.Shown:set(nil)
	end
end)

return StaffStats
