--!strict
--- What there is to know about single settings right now, besides their values: why one does nothing at the moment.

local Alerts = require("@Features/Discord/Server/Alerts")
local Actions = require("@Features/AntiCheat/Server/AntiCheat/Actions")
local Calibration = require("@Features/AntiCheat/Server/AntiCheat/Calibration")
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local Schema = require("@Server/Settings/Schema")
local Settings = require("@Server/Settings")

local Hints = {}

local NEEDS_KICK: { [string]: boolean } = { ["AntiCheat.KickAt"] = true, ["AntiCheat.Ban"] = true }
local NEEDS_CODE: { [string]: boolean } =
	{ ["CodeExecution.Server"] = true, ["CodeExecution.Clients"] = true }

--- What the alerts for Discord depend on besides themselves.
local function describeAlert(name: string): string?
	if name == "Enabled" then
		local problem = if Settings.Discord.Enabled then Alerts.GetProblem() else nil
		return if problem then `{problem}, so nothing arrives. See above.` else nil
	elseif name == "Reports" and not Settings.Moderation.Reports then
		return "Does nothing while players can't report others."
	elseif (name == "AntiCheat" or name == "AntiCheatAt") and not Settings.AntiCheat.Enabled then
		return "Does nothing while the anti-cheat is off."
	elseif name == "AntiCheatAt" and not Settings.Discord.AntiCheat then
		return "Does nothing while the setting above is off."
	end
	return nil
end

--- Why a check doesn't do yet what its mode says, or nil.
local function describeCheck(check: string): string?
	if not Checks.All[check] or not Checks.IsAtLeast(Calibration.GetMode(check), "notice") then
		return nil
	end
	local status = Calibration.GetStatus(check)
	if status.Question then
		return "Waits for your answer on the page about the anti-cheat, and only counts until then."
	elseif status.Suspended then
		return "Went off for many players at once, so it does nothing in this server at the moment."
	elseif not status.Armed then
		return status.Reason or "Still learning what is normal in this place, so it only counts for now."
	end
	return nil
end

--- A sentence about a setting, or nil when there is nothing to say.
function Hints.Get(path: string): string?
	if NEEDS_KICK[path] then
		return if Actions.IsPossible() then nil else `Does nothing yet. {Schema.NO_KICK}`
	elseif NEEDS_CODE[path] then
		return if Settings.CodeExecution.Enabled then nil else "Does nothing while running code is off."
	end
	local alert = string.match(path, "^Discord%.(%a+)$")
	if alert then
		return describeAlert(alert)
	end
	local check = string.match(path, "^AntiCheat%.Checks%.([%w_]+)$")
	return if check then describeCheck(check) else nil
end

return Hints
