--!strict
--[[
	Puts the interface together that every player has: layers, messages from the server, and the theme. Client/Staff
	adds the rest for those with a role.

		Interface.Start()

	Each layer is a ScreenGui whose contents are hidden while closed, so nothing here gets in the way of the
	game's own interface.

	A theme that replaces components has everything built again, and so has an experience whose scripts empty PlayerGui.
	What is open and typed is kept in the stores and survives that.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Announcements = require("@Features/Announcements/Client/Shell/Announcements")
local AnnouncementStore = require("@Features/Announcements/Client/Stores/Announcements")
local Countdown = require("@Features/Announcements/Client/Shell/Countdown")
local Library = require("@Client/Theme/Library")
local Listing = require("./Listing")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Poll = require("@Features/Polls/Client/Shell/Poll")
local PollStore = require("@Features/Polls/Client/Stores/Poll")
local Room = require("./Room")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Sounds = require("../Sounds")
local State = require("@Client/Core/State")
local Theme = require("../Theme")
local Toasts = require("./Toasts")
local ToastStore = require("@Client/Stores/Toasts")
local Windows = require("@Client/Stores/Windows")
local Types = require("@Shared/Types")

--- Above what most experiences use, so staff tools are never covered.
local BASE_ORDER = 1000
--- The layers, from back to front.
local LAYERS = {
	"Countdown",
	"Poll",
	"Panel",
	"Listing",
	"CommandBar",
	"Report",
	"ReportButton",
	"Launcher",
	"Announcements",
	"Toasts",
	"Confirm",
}

--- Seconds until removed layers are made again, twice as long each time that this happens within CALM_SECONDS: a script
--- that removes them all the time will do it again, and building everything takes a moment.
local PAUSE_SECONDS, MAX_PAUSE_SECONDS, CALM_SECONDS = 0.25, 16, 30

local Interface = {}

--- Pixels that the launcher takes at the right end of the top bar.
Interface.LauncherWidth = State.value(0)
--- Pixels that the button for reporting players takes beside it, up to the launcher or the edge of the screen.
Interface.ReportWidth = State.value(0)
--- Shows notices of the anti-cheat and about reports, which say who they are about. Only staff have something for that.
Interface.OnNotice = nil :: ((notice: any) -> ())?

--- Lives as long as the client.
local always = Scope.new()
local layers: { [Instance]: boolean } = {}
--- What makes the layers of each part again, by whether one of them is missing.
local parts: { [() -> boolean]: () -> () } = {}
local isRestoring = false
local pause, restoredAt = PAUSE_SECONDS, -math.huge

--- Makes the ScreenGui of one of the layers above. It leaves with the scope.
local function createLayer(scope: Scope.Scope, name: string, insets: Enum.ScreenInsets): ScreenGui
	local index = assert(table.find(LAYERS, name), "it isn't in LAYERS")
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = `Keystone{name}`,
		DisplayOrder = BASE_ORDER + index - 1,
		ScreenInsets = insets,
		-- Shades and sheets reach past the safe area, to the edges of the screen.
		ClipToDeviceSafeArea = false,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	layers[layer] = true
	scope:Add(function()
		layers[layer] = nil
	end)
	return layer
end

--- Builds a part of the interface in layers of its own, given with their insets, for as long as the scope lives. It is
--- built again when a theme replaces components, and with new layers when something removed one of them.
function Interface.Build(
	scope: Scope.Scope,
	names: { [string]: Enum.ScreenInsets },
	build: (shell: Scope.Scope, layers: { [string]: ScreenGui }) -> ()
)
	local all = scope:Child()
	local made: { [string]: ScreenGui } = {}
	local function make()
		all:Clear()
		for name, insets in names do
			made[name] = createLayer(all, name, insets)
		end
		local shell = all:Child()
		all:Add(Theme.Overrides:observe(function()
			shell:Clear()
			build(shell, made)
		end))
	end
	local function isBroken(): boolean
		for _, layer in made do
			if not layer.Parent then
				return true
			end
		end
		return false
	end
	make()
	parts[isBroken] = make
	scope:Add(function()
		parts[isBroken] = nil
	end)
end

--- Makes layers again that a script of the experience has removed, for example with PlayerGui:ClearAllChildren().
local function restore(removed: Instance)
	if not layers[removed] or isRestoring then
		return
	end
	isRestoring = true
	pause = if os.clock() - restoredAt > CALM_SECONDS
		then PAUSE_SECONDS
		else math.min(2 * pause, MAX_PAUSE_SECONDS)
	task.delay(pause, function()
		isRestoring, restoredAt = false, os.clock()
		for isBroken, make in table.clone(parts) do
			if isBroken() then
				make()
			end
		end
	end)
end

--- Whether a key press is meant for the interface rather than for typing or the game.
function Interface.IsForUs(input: InputObject, processed: boolean): boolean
	if not processed then
		return true
	end
	-- Keys that type nothing, such as F4, still work while one of our own fields has focus.
	local focused = UserInputService:GetFocusedTextBox()
	if not focused or UserInputService:GetStringForKeyCode(input.KeyCode) ~= "" then
		return false
	end
	for layer in layers do
		if focused:IsDescendantOf(layer) then
			return true
		end
	end
	return false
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
function Interface.Start()
	followSettings()

	local safe = Enum.ScreenInsets.CoreUISafeInsets
	local names = {
		Countdown = Enum.ScreenInsets.TopbarSafeInsets,
		Poll = safe,
		Listing = safe,
		Announcements = safe,
		Toasts = safe,
	}
	Interface.Build(always, names, function(shell, own)
		local covered = State.value(Vector2.zero)
		local taken = State.computed(
			shell,
			{ Interface.LauncherWidth, Interface.ReportWidth },
			function(launcher: number, report: number)
				return launcher + report
			end
		)
		local room = Room(shell, taken)
		Countdown(shell, { Layer = own.Countdown, Taken = taken, Room = room })
		Poll(shell, { Layer = own.Poll, Covered = covered })
		Listing(shell, { Layer = own.Listing })
		Announcements(shell, { Layer = own.Announcements, Room = room, Covered = covered })
		Toasts(shell, { Layer = own.Toasts, Room = room, Covered = covered })
	end)
	always:Connect((Players.LocalPlayer :: Player):WaitForChild("PlayerGui").ChildRemoved, restore)

	Net.On("toast", function(toast: any)
		if toast.UserId and Interface.OnNotice then
			Interface.OnNotice(toast)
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
end

return Interface
