--!strict
--[[
	The part of the interface that only staff have: the command bar, the panel, the buttons that open them, questions
	before dangerous commands, and what the server sends for those. Players without a role never get this module, see
	Server/Delivery.

		Staff.Start()   when somebody has a role
		Staff.Stop()    when they lost it. Starting again carries on with what was typed and open
]]

local UserInputService = game:GetService("UserInputService")

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Code = require("@Features/Code/Client/Stores/Code")
local CommandBar = require("@Client/Apps/CommandBar")
local Confirm = require("@Client/Shell/Confirm")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Interface = require("@Client/Shell/Interface")
local Launcher = require("@Client/Shell/Launcher")
local Net = require("@Client/Stores/Net")
local Panel = require("@Client/Apps/Panel")
local People = require("@Client/Stores/People")
local Questions = require("@Client/Stores/Questions")
local ReportNotices = require("@Features/Reports/Client/Stores/ReportNotices")
local Reports = require("@Features/Reports/Client/Stores/Reports")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shortcuts = require("@Features/Shortcuts/Client/Stores/Shortcuts")
local Theme = require("./Theme")
local Undo = require("@Features/Undo/Client/Stores/Undo")
local Warn = require("@Client/Core/Warn")
local Windows = require("@Client/Stores/Windows")

local Staff = {}

--- What the server sends that only means something here.
local MESSAGES: { [string]: (payload: any) -> () } = {
	role = People.SetRole,
	code = Code.Receive,
	anticheat = AntiCheat.Receive,
	open = Windows.OpenPanel,
	settings = GameSettings.Receive,
	reports = Reports.Receive,
	shortcuts = Shortcuts.Receive,
	undone = Undo.Receive,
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

--- Runs the lines that the player gave to keys. A press counts once, however long the key is held, and not again while
--- its line still runs.
local function bindShortcuts(scope: Scope.Scope)
	local held: { [Enum.KeyCode]: boolean } = {}
	local underWay: { [string]: boolean } = {}
	local function isDown(left: Enum.KeyCode, right: Enum.KeyCode): boolean
		return UserInputService:IsKeyDown(left) or UserInputService:IsKeyDown(right)
	end
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		local key = input.KeyCode
		if input.UserInputType ~= Enum.UserInputType.Keyboard or held[key] then
			return
		end
		held[key] = true
		if
			UserInputService:GetFocusedTextBox()
			or not Interface.IsForUs(input, processed)
			or Questions.Current:get()
			or Windows.Capturing:get()
			or Windows.BarOpen:get()
		then
			return
		end
		local control = isDown(Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl)
		local alt = isDown(Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt)
		local shift = isDown(Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
		local line = Shortcuts.FindLine(key, control, alt, shift)
		if line and not underWay[line] then
			underWay[line] = true
			-- The command bar may open, and the key would type itself into it.
			task.delay(0, function()
				Shortcuts.Use(line)
				underWay[line] = nil
			end)
		elseif
			-- Whoever gave these keys a line of their own has that instead.
			not line
			and key == Enum.KeyCode.Z
			and control
			and not alt
			and not shift
			and Session.Catalog:get().Interface.UndoShortcut
		then
			task.spawn(Undo.Shortcut)
		end
	end)
	scope:Connect(UserInputService.InputEnded, function(input: InputObject)
		held[input.KeyCode] = nil
	end)
	-- Keys that are let go elsewhere aren't heard of.
	scope:Connect(UserInputService.WindowFocusReleased, function()
		table.clear(held)
	end)
	-- They are loaded as soon as the role allows them.
	scope:Add(Session.Catalog:observe(function()
		if not Shortcuts.CanUse() then
			Shortcuts.Clear()
		elseif not Shortcuts.IsLoaded:get() then
			task.spawn(Shortcuts.Load)
		end
	end))
end

--- Builds everything, closed. Does nothing while it runs already.
function Staff.Start()
	if running then
		return
	end
	local scope = Scope.new()
	running = scope
	People.Start()
	scope:Add(Reports.Start())
	scope:Add(Undo.Start())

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
	Interface.OnNotice = ReportNotices.Show
	bindKeys(scope)
	bindShortcuts(scope)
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
	Shortcuts.Clear()
end

return Staff
