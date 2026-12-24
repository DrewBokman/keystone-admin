--!strict
--[[
	Rules about more than one setting. The server goes by them when it reads settings and before it saves any,
	and the Settings page while somebody changes them.
]]

export type Problem = {
	--- The setting that has to give way when nothing else decides it.
	Path: string,
	--- All that are part of it.
	Paths: { string },
	--- The end of a sentence that starts with Path.
	Text: string,
}

local SettingChecks = {}

local BAR, PANEL, FLIGHT = "Interface.CommandBarKey", "Interface.PanelKey", "Interface.FlightKey"

--- Finds what doesn't fit together. get returns the value of a setting in the form of Config.luau.
function SettingChecks.Find(get: (path: string) -> any): { Problem }
	local problems: { Problem } = {}
	local function complain(path: string, other: string, text: string)
		table.insert(problems, { Path = path, Paths = { path, other }, Text = text })
	end

	local bar, panel, flight = get(BAR), get(PANEL), get(FLIGHT)
	if panel == bar then
		complain(PANEL, BAR, `{panel} already opens the command bar`)
	end
	if flight == bar then
		complain(FLIGHT, BAR, `{flight} already opens the command bar`)
	elseif flight == panel then
		complain(FLIGHT, PANEL, `{flight} already opens the panel`)
	end

	if get("AntiCheat.NoticeAt") > get("AntiCheat.KickAt") then
		complain(
			"AntiCheat.NoticeAt",
			"AntiCheat.KickAt",
			"is higher than the points before a kick, so staff would only hear of a kick"
		)
	end
	return problems
end

return SettingChecks
