--!strict
--[[
	The button that tells staff about a player, and its form. Everyone gets it unless a setting turns it off, and it is
	all that players without a role have of the interface beyond messages. Nothing in it says who is staff.

		Report.Start()   when the catalog says that there is a button
		Report.Stop()    when it no longer does
]]

local Interface = require("@Client/Shell/Interface")
local ReportButton = require("@Features/Reports/Client/Shell/ReportButton")
local ReportForm = require("@Features/Reports/Client/Shell/ReportForm")
local ReportStore = require("@Features/Reports/Client/Stores/Report")
local Scope = require("@Client/Core/Scope")

local Report = {}

--- Has everything while it runs.
local running: Scope.Scope? = nil

--- Builds the button, and the form closed. Does nothing while it runs already.
function Report.Start()
	if running then
		return
	end
	local scope = Scope.new()
	running = scope
	local names =
		{ Report = Enum.ScreenInsets.CoreUISafeInsets, ReportButton = Enum.ScreenInsets.TopbarSafeInsets }
	Interface.Build(scope, names, function(shell, layers)
		ReportForm(shell, { Layer = layers.Report })
		ReportButton(shell, {
			Layer = layers.ReportButton,
			Beside = Interface.LauncherWidth,
			Width = Interface.ReportWidth,
		})
	end)
end

--- Closes and removes everything.
function Report.Stop()
	local scope = running
	if not scope then
		return
	end
	running = nil
	ReportStore.Close()
	scope:Destroy()
	Interface.ReportWidth:set(0)
end

return Report
