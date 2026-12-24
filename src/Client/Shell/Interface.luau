--!strict
--[[
	Puts the interface together: layers, messages from the server, keys, and the theme.

		Interface.Start({ CommandBar = CommandBar, Panel = Panel })

	Layers, from back to front: Countdown, Poll, Panel, Listing, CommandBar, Launcher, Announcements,
	Toasts, Confirm. Each is a ScreenGui whose contents are hidden while closed, so nothing here gets in the
	way of the game's own interface.

	A theme that replaces components has everything built again. What is open and typed is kept
	in the stores and survives that.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local AntiCheatNotices = require(Client.Stores.AntiCheatNotices)
local Announcements = require(script.Parent.Announcements)
local AnnouncementStore = require(Client.Stores.Announcements)
local Confirm = require(script.Parent.Confirm)
local Countdown = require(script.Parent.Countdown)
local Launcher = require(script.Parent.Launcher)
local Library = require(Client.Theme.Library)
local Listing = require(script.Parent.Listing)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Poll = require(script.Parent.Poll)
local PollStore = require(Client.Stores.Poll)
local Questions = require(Client.Stores.Questions)
local Room = require(script.Parent.Room)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Sounds = require(Client.Sounds)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Toasts = require(script.Parent.Toasts)
local ToastStore = require(Client.Stores.Toasts)
local Windows = require(Client.Stores.Windows)
local Types = require(Client.Parent.Shared.Types)

--- The windows in Client/Apps. They follow Stores/Windows.luau.
export type App = (scope: Scope.Scope, options: { Layer: ScreenGui }) -> any
export type Apps = { CommandBar: App, Panel: App }

--- Above what most experiences use, so staff tools are never covered.
local BASE_ORDER = 1000

local Interface = {}

--- Lives as long as the client.
local always = Scope.new()
local layers: { ScreenGui } = {}

local function createLayer(name: string, insets: Enum.ScreenInsets?): ScreenGui
	local layer: ScreenGui = New(always, "ScreenGui", {
		Name = `Keystone{name}`,
		DisplayOrder = BASE_ORDER + #layers,
		ScreenInsets = insets or Enum.ScreenInsets.CoreUISafeInsets,
		-- Shades and sheets reach past the safe area, to the edges of the screen.
		ClipToDeviceSafeArea = false,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	table.insert(layers, layer)
	return layer
end

--- Turns a KeyCode name from the settings into a KeyCode, if it is one.
local function readKey(name: string, setting: string): Enum.KeyCode?
	local key = Enum.KeyCode:FromName(name)
	if not key then
		warn(`[Keystone] Interface.{setting}: there is no key called "{name}"`)
	end
	return key
end

--- Whether a key press is meant for the interface rather than for typing or the game.
local function isForUs(input: InputObject, processed: boolean): boolean
	if not processed then
		return true
	end
	-- Keys that type nothing, such as F4, still work while one of our own fields has focus.
	local focused = UserInputService:GetFocusedTextBox()
	if not focused or UserInputService:GetStringForKeyCode(input.KeyCode) ~= "" then
		return false
	end
	for _, layer in layers do
		if focused:IsDescendantOf(layer) then
			return true
		end
	end
	return false
end

--- Listens for the keys that the catalog names, which can change while somebody plays.
local function bindKeys()
	local barKey: Enum.KeyCode? = nil
	local panelKey: Enum.KeyCode? = nil
	local barName: string? = nil
	local panelName: string? = nil
	always:Add(Session.Catalog:observe(function(catalog)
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
	always:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		elseif Questions.Current:get() or Windows.Capturing:get() then
			return
		end
		if input.KeyCode == barKey and isForUs(input, processed) then
			-- Focus given right now would have the key type itself into the field.
			task.delay(0, function()
				Windows.ToggleBar()
			end)
		elseif input.KeyCode == panelKey and isForUs(input, processed) then
			Windows.TogglePanel()
		end
	end)
end

--- Applies what the server decided about the look.
local function followSettings()
	local shown: string? = nil
	always:Add(Session.Catalog:observe(function(catalog)
		local settings = catalog.Interface
		Theme.BlurAllowed:set(settings.Blur)
		Theme.SceneBlurAllowed:set(settings.SceneBlur)
		local wanted = `{settings.Theme} {settings.Accent or ""}`
		if wanted ~= shown then
			local accent = if settings.Accent then Theme.hex(settings.Accent) else nil
			Theme.apply(Library.load(settings.Theme), accent, shown == nil)
			shown = wanted
		end
	end))
end

--- Builds everything, closed. Call once, after the catalog has arrived and before Net.Listen.
function Interface.Start(apps: Apps)
	followSettings()

	local countdown = createLayer("Countdown", Enum.ScreenInsets.TopbarSafeInsets)
	local poll = createLayer("Poll")
	local panel = createLayer("Panel")
	local listing = createLayer("Listing")
	local commandBar = createLayer("CommandBar")
	local launcher = createLayer("Launcher", Enum.ScreenInsets.TopbarSafeInsets)
	local announcements = createLayer("Announcements")
	local toasts = createLayer("Toasts")
	local confirm = createLayer("Confirm")

	local shell = always:Child()
	always:Add(Theme.Overrides:observe(function()
		shell:Clear()
		local launcherWidth, covered = State.value(0), State.value(Vector2.zero)
		local room = Room(shell, launcherWidth)
		Countdown(shell, { Layer = countdown, Taken = launcherWidth, Room = room })
		Poll(shell, { Layer = poll, Covered = covered })
		apps.Panel(shell, { Layer = panel })
		Listing(shell, { Layer = listing })
		apps.CommandBar(shell, { Layer = commandBar })
		Launcher(shell, { Layer = launcher, Width = launcherWidth })
		Announcements(shell, { Layer = announcements, Room = room, Covered = covered })
		Toasts(shell, { Layer = toasts, Room = room, Covered = covered })
		Confirm(shell, { Layer = confirm })
	end))

	Net.On("toast", function(toast: any)
		-- A notice of the anti-cheat says who it is about.
		if toast.UserId then
			AntiCheatNotices.Show(toast)
		else
			ToastStore.Show(toast)
		end
	end)
	Net.On("announce", AnnouncementStore.Show)
	Net.On("listing", Windows.ShowListing)
	always:Add(AnnouncementStore.Current:onChange(function(announcement: Types.Announcement?)
		if announcement then
			Sounds.Play(announcement.Sound or "Announcement")
		end
	end))
	Net.On("poll", function(update: Types.PollUpdate)
		PollStore.Update(update)
		if update.IsNew then
			Sounds.Play("Poll")
		end
	end)
	Net.On("open", Windows.OpenPanel)

	bindKeys()
end

return Interface
