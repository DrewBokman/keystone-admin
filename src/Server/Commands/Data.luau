--!strict
--- Deleting what is saved about people.

local Server = script.Parent.Parent
local Alerts = require(Server.Services.Alerts)
local Calls = require(Server.Services.Calls)
local CapeStyles = require(Server.Services.CapeStyles)
local CustomCommands = require(Server.Automation.CustomCommands)
local Events = require(Server.Automation.Events)
local Moderation = require(Server.Services.Moderation)
local Network = require(Server.Network)
local Notes = require(Server.Services.Notes)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Replay = require(Server.AntiCheat.Replay)
local ReportBudgets = require(Server.Services.ReportBudgets)
local Saved = require(Server.Saved)
local ScreenShake = require(Server.Services.ScreenShake)
local Scripts = require(Server.Code.Scripts)
local Shortcuts = require(Server.Automation.Shortcuts)
local Sounds = require(Server.Services.Sounds)
local StaffStats = require(Server.Services.StaffStats)
local Themes = require(Server.Services.Themes)
local Undo = require(Server.Services.Undo)
local Warps = require(Server.Services.Warps)

type Context = Registry.Context

--- Largest whole number that is exact. No user ID gets close.
local MAX_USER_ID = 2 ^ 53

return {
	{
		Name = "eraseuser",
		Category = "Data",
		Description = "Deletes everything Keystone saved about someone, for a request to be forgotten. This also ends their mute and takes away their saved role, and it can't be undone.",
		Dangerous = true,
		Args = {
			-- Not a user, because the account may be gone by now.
			{
				Name = "userId",
				Type = "integer",
				Description = "The user ID, as in the message from Roblox",
				Min = 1,
				Max = MAX_USER_ID,
			},
		},
		Undo = { Never = "What was erased is gone for good." },
		Run = function(context: Context, userId: number)
			-- Whatever permission Config.luau gives it.
			if Permissions.GetRole(context.Executor) ~= Permissions.GetRoles()[1] then
				context:Fail(`Only {Permissions.GetRoles()[1].Name} can do this.`)
			elseif context.FromChat then
				context:Fail("Use the command bar for this, which asks first.")
			end

			local failed = false
			local function describe(label: string, isDone: boolean): { Label: string, Detail: string? }
				failed = failed or not isDone
				return { Label = label, Detail = if isDone then "Deleted" else "Failed, run it again" }
			end
			Undo.Forget(userId)
			local record, bans = Moderation.Erase(userId)
			local rows: { { Label: string, Detail: string? } } = {
				describe("Warnings, mute, ban", record),
				describe("Ban list", bans),
				describe("Notes about them", Notes.Erase(userId)),
				describe("Staff stats", StaffStats.Erase(userId)),
				describe("Roles", Permissions.Erase(userId)),
				describe("Theme", Themes.Erase(userId)),
				describe("Capes", CapeStyles.Choice.Erase(userId)),
				describe("Sounds", Sounds.Choice.Erase(userId)),
				describe("Screen shake", ScreenShake.Choice.Erase(userId)),
				describe("Shortcuts", Shortcuts.Erase(userId)),
				describe("Warps", Warps.Erase()),
				describe("Settings page", Saved.Erase(userId)),
				describe("Saved scripts", Scripts.Forget(userId)),
				describe("Custom commands", CustomCommands.Erase(userId)),
				describe("Events", Events.Erase(userId)),
				describe("Replays", Replay.Erase(userId)),
				describe("Reports in other servers", Calls.Erase(userId) and ReportBudgets.Erase(userId)),
				-- What this can't do.
				{ Label = "Punishments they gave", Detail = "Keep their ID, older ones their name" },
				{ Label = "Notes they wrote", Detail = "Keep their ID" },
				{ Label = "Bans at Roblox", Detail = "Stay until you use unban" },
				{ Label = "Old versions", Detail = "Gone from Roblox in 30 days" },
				{ Label = "Config.luau", Detail = "Only you can change it" },
			}
			if Alerts.IsUsed() then
				table.insert(
					rows,
					{ Label = "Discord", Detail = "Search for their ID there, delete by hand" }
				)
			end
			Network.ShowList(context.Executor, { Title = `Erased user {userId}`, Rows = rows })
			if failed then
				context:Fail("Not everything could be deleted. Run it again in a moment.")
			end
			return `Erased what Keystone saved about user {userId}.`
		end,
	},
} :: { Registry.Definition }
