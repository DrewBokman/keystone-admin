--!strict
--[[
	What staff did in the last weeks. Services/StaffStats.luau counts it.

	"staff.stats" shows everybody below somebody's own role. Whoever may look into reports sees their own numbers without it,
	on the same page.
]]

local Server = script.Parent.Parent
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Reports = require(Server.Services.Reports)
local Settings = require(Server.Settings)
local StaffStats = require(Server.Services.StaffStats)

type Context = Registry.Context

--[[
	Query "staffstats"

	Params: none

	Returns:
		SeesAll  whether the reader has the permission for the numbers of others
		People   in no order. The reader themselves is always there:
			UserId, Name
			Role    { Id, Name, Level, Color }, missing for somebody who has none any more
			IsMe
			Week, Month  the last 7 and 30 days, with today. Days begin at midnight UTC:
				Taken, Closed      reports
				Handled, Nothing, Unclear  what came of those that they closed
				Reopened           those that somebody else opened again
				Warnings, Mutes, Kicks, Bans
				Active             days on which they were there
				TakeTime, CloseTime  the median in seconds from the first report, missing without any
			PerDay  closed reports, warnings, mutes, kicks and bans together on each of 30 days, oldest first
		Team     Week, Month and PerDay of all of them together, where a day is active when anybody was there. IsAll says
		         whether that is everybody, and not only those below the reader
		Problem  a sentence when some of it could not be loaded, else missing
]]
Queries.Define("staffstats", {
	Permission = Reports.VIEW,
	IsOn = StaffStats.IsOn,
	Read = function(reader)
		local people, team, problem = StaffStats.List(reader)
		return {
			SeesAll = Permissions.Has(reader, StaffStats.VIEW),
			People = people,
			Team = team,
			Problem = problem,
		}
	end,
})

Settings.Follow({ "Moderation.StaffStats" }, Registry.Update)

return {
	{
		Name = "staffstats",
		Aliases = { "mystats" },
		Category = "Moderation",
		Permission = Reports.VIEW,
		Description = "Opens what staff did in the last weeks. Without the permission for all of it, that is what you did.",
		IsOn = StaffStats.IsOn,
		Undo = "nothing",
		Run = function(context: Context): string?
			Network.Push(context.Executor, "open", { Page = "staff" })
			return nil
		end,
	},
} :: { Registry.Definition }
