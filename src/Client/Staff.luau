--!strict
--[[
	The part of the interface that only staff have: the command bar, the panel, the buttons that open them, questions
	before dangerous commands, and what the server sends for those. Players without a role never get this module, see
	Server/Delivery.

		Staff.Start()   when somebody has a role
		Staff.Stop()    when they lost it. Starting again carries on with what was typed and open
]]

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent
local AntiCheat = require(Client.Stores.AntiCheat)
local AntiCheatNotices = require(Client.Stores.AntiCheatNotices)
local Code = require(Client.Stores.Code)
local CommandBar = require(Client.Apps.CommandBar)
local Confirm = require(Client.Shell.Confirm)
local GameSettings = require(Client.Stores.GameSettings)
local Interface = require(Client.Shell.Interface)
local Launcher = require(Client.Shell.Launcher)
local Net = require(Client.Stores.Net)
local Panel = require(Client.Apps.Panel)
local People = require(Client.Stores.People)
local Questions = require(Client.Stores.Questions)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Theme = require(Client.Theme)
local Warn = require(Client.Core.Warn)
local Windows = require(Client.Stores.Windows)

local Staff = {}

--- What the server sends that only means something here.
local MESSAGES: { [string]: (payload: any) -> () } = {
	role = People.SetRole,
	code = Code.Receive,
	anticheat = AntiCheat.Receive,
	open = Windows.OpenPanel,
	settings = GameSettings.Receive,
}

--- Has everything while it runs.
local running: Scope.Scope? = nil

--- Turns a KeyCode name from the settings into a KeyCode, if it is one.
local function readKey(name: string, setting: string): Enum.KeyCode?
	local key = Enum.KeyCode:FromName(name)
	if not key then
		Warn(`Interface.{setting}: there is no key called "{name}"`)
	end
	return key
end

--- Listens for the keys that the catalog names, which can change while somebody plays.
local function bindKeys(scope: Scope.Scope)
	local barKey: Enum.KeyCode? = nil
	local panelKey: Enum.KeyCode? = nil
	local barName: string? = nil
	local panelName: string? = nil
	scope:Add(Session.Catalog:observe(function(catalog)
		local settings = catalog.Interface
		if settings.CommandBarKey ~= barName then
			barName = settings.CommandBarKey
			barKey = readKey(settings.CommandBarKey, "CommandBarKey")
		end
		if settings.PanelKey ~= panelName then
			panelName = settings.PanelKey
			panelKey = readKey(settings.PanelKey, "PanelKey")
		end
	end))
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		elseif Questions.Current:get() or Windows.Capturing:get() then
			return
		end
		if input.KeyCode == barKey and Interface.IsForUs(input, processed) then
			-- Focus given right now would have the key type itself into the field.
			task.delay(0, function()
				Windows.ToggleBar()
			end)
		elseif input.KeyCode == panelKey and Interface.IsForUs(input, processed) then
			Windows.TogglePanel()
		end
	end)
end

--- Builds everything, closed. Does nothing while it runs already.
function Staff.Start()
	if running then
		return
	end
	local scope = Scope.new()
	running = scope
	People.Start()

	local safe = Enum.ScreenInsets.CoreUISafeInsets
	local names =
		{ Panel = safe, CommandBar = safe, Launcher = Enum.ScreenInsets.TopbarSafeInsets, Confirm = safe }
	Interface.Build(scope, names, function(shell, layers)
		Panel(shell, { Layer = layers.Panel })
		CommandBar(shell, { Layer = layers.CommandBar })
		Launcher(shell, { Layer = layers.Launcher, Width = Interface.LauncherWidth })
		Confirm(shell, { Layer = layers.Confirm })
		Theme.reportUnknown()
	end)

	for kind, handler in MESSAGES do
		Net.On(kind, handler)
	end
	Interface.OnNotice = AntiCheatNotices.Show
	bindKeys(scope)
end

--- Closes and removes everything.
function Staff.Stop()
	local scope = running
	if not scope then
		return
	end
	running = nil
	Windows.CloseBar()
	Windows.ClosePanel()
	Questions.Answer(false)
	Interface.OnNotice = nil
	for kind in MESSAGES do
		Net.Off(kind)
	end
	scope:Destroy()
	People.Stop()
	Interface.LauncherWidth:set(0)
end

return Staff
