--!strict
--- Starts the server side: loads commands, answers clients and keeps them up to date.

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent
local Alerts = require("@Features/Discord/Server/Alerts")
local AlertSources = require("@Features/Discord/Server/Alerts/Sources")
local AntiCheat = require("@Features/AntiCheat/Server/AntiCheat")
local Arguments = require("./Arguments")
local Bus = require("./Bus")
local Chat = require("./Chat")
local Code = require("@Features/Code/Server/Code")
local Configure = require("@Features/Settings/Server/Configure")
local Creators = require("./Creators")
local Delivery = require("./Delivery")
local Dispatcher = require("./Dispatcher")
local Effects = require("./Effects")
local Log = require("./Log")
local Network = require("./Network")
local Notes = require("@Features/Notes/Server/Notes")
local Permissions = require("./Permissions")
local Queries = require("./Queries")
local Registry = require("./Registry")
local Replay = require("@Features/Replays/Server/Replay")
local Reports = require("@Features/Reports/Server/Reports")
local Calls = require("@Features/Reports/Server/Calls")
local Saved = require("./Saved")
local Settings = require("./Settings")
local CustomCommands = require("@Features/Automation/Server/CustomCommands")
local Events = require("@Features/Automation/Server/Events")
local Shortcuts = require("@Features/Shortcuts/Server/Shortcuts")
local CapeMesh = require("@Features/Capes/Server/CapeMesh")
local CapeStyles = require("@Features/Capes/Server/CapeStyles")
local FlightService = require("@Features/Movement/Server/Flight")
local ScreenShake = require("@Server/Services/ScreenShake")
local Sounds = require("@Server/Services/Sounds")
local StaffStats = require("@Features/StaffStats/Server/StaffStats")
local Themes = require("@Server/Services/Themes")
local Types = require("@Shared/Types")
local Undo = require("@Features/Undo/Server/Undo")

--- Longest text of a report that is looked at at all, in bytes.
local MAX_REASON_BYTES = 1000

local Main = {}

--- Clients that have connected and expect updates.
local connected: { [Player]: boolean } = {}

--- What the catalogs of everyone with the same role have in common.
type Share = {
	Commands: { Types.CatalogCommand },
	--- Argument types of these commands that have a list.
	ListTypes: { [string]: boolean },
}

--- By role ID, until commands or roles change. Nothing may change them.
local shares: { [string]: Share } = {}

local function describeRole(role: Permissions.Role): Types.CatalogRole
	return { Id = role.Id, Name = role.Name, Level = role.Level, Color = role.Color }
end

--- Whether somebody with this role gets the command bar and the panel. Everyone else uses chat.
local function isStaff(role: Permissions.Role): boolean
	return role.Level > 0
end

--- Whether somebody needs the panel: staff, and whoever may change the settings even without a role.
local function needsPanel(player: Player, role: Permissions.Role): boolean
	return isStaff(role) or Creators.Get(player) == "yes"
end

--- Without a role there is no command bar that could complete anything.
local function getShare(role: Permissions.Role): Share
	local known = shares[role.Id]
	if known then
		return known
	end
	local share: Share = { Commands = {}, ListTypes = {} }
	for _, command in if isStaff(role) then Registry.GetAvailable(role) else {} do
		table.insert(share.Commands, Registry.Describe(command))
		for _, arg in command.Args do
			local argType = Arguments.Get(arg.Type)
			if argType and argType.List then
				share.ListTypes[arg.Type] = true
			end
		end
	end
	shares[role.Id] = share
	return share
end

--- Everything a player's interface may know about, limited to what their role can use. Without a role that is only
--- how it should look.
local function buildCatalog(player: Player): Types.Catalog
	local role = Permissions.GetRole(player)
	local share = getShare(role)
	-- These can differ between players.
	local lists: { [string]: { string } } = {}
	for name in share.ListTypes do
		local argType = Arguments.Get(name)
		if argType and argType.List then
			lists[name] = argType.List(player)
		end
	end

	local roles: { Types.CatalogRole } = {}
	for _, entry in if Permissions.RoleHas(role, "roles.view") then Permissions.GetRoles() else { role } do
		table.insert(roles, describeRole(entry))
	end

	return {
		Role = describeRole(role),
		Roles = roles,
		Commands = share.Commands,
		Queries = if isStaff(role) then Queries.GetAvailable(role) else {},
		-- Missing for everyone else, so nobody can tell from it that there is such a page.
		CanConfigure = if Creators.Get(player) == "yes" then true else nil,
		CanReport = if Reports.HasButton(player) then true else nil,
		Lists = lists,
		Interface = {
			Prefix = Settings.Interface.Prefix,
			CommandBarKey = Settings.Interface.CommandBarKey,
			PanelKey = Settings.Interface.PanelKey,
			FlightKey = if isStaff(role) then Settings.Interface.FlightKey.Name else nil,
			UndoShortcut = if isStaff(role) and Settings.Interface.UndoShortcut then true else nil,
			Theme = Themes.Get(player),
			CapeStyle = CapeStyles.Choice.Get(player),
			Accent = Settings.Interface.Accent,
			Blur = Settings.Interface.Blur,
			SceneBlur = Settings.Interface.SceneBlur,
			MaxInputLength = Settings.Limits.MaxInputLength,
			MaxCodeLength = if Code.IsOn() and Permissions.RoleHas(role, "developer.code")
				then Settings.CodeExecution.MaxCodeLength
				else nil,
			Sounds = Sounds.Describe(player),
			Shake = ScreenShake.Describe(player),
		},
	}
end

--- Sends the button for reporting players to those who have it. It comes after staff's part, so that staff never wait for
--- it, and leaves out what they share. It is never taken away: what is in it does nothing by itself.
local function giveReport(player: Player)
	if Reports.HasButton(player) then
		Delivery.Give(player, "report")
	end
end

--- Sends a player what they may know now, and what goes with it or no longer does.
local function update(player: Player)
	local hasBar = needsPanel(player, Permissions.GetRole(player))
	if hasBar then
		Delivery.Give(player, "staff")
	end
	giveReport(player)
	Network.Push(player, "catalog", buildCatalog(player))
	if not hasBar then
		Delivery.Take(player, "staff")
		-- What the two share went with it.
		giveReport(player)
	end
end

local catalogsQueued = false
--- What changed since: lists, by argument type, something for single players, or for all.
local changedLists: { [string]: boolean } = {}
local changedPlayers: { [Player]: boolean } = {}
local hasChangedForAll = false

--- Sends new catalogs to those for whom something changed, once for any number of changes in the same moment.
local function refreshCatalogs()
	if catalogsQueued then
		return
	end
	catalogsQueued = true
	task.defer(function()
		local lists, single, isForAll = changedLists, changedPlayers, hasChangedForAll
		catalogsQueued, changedLists, changedPlayers, hasChangedForAll = false, {}, {}, false
		for player in connected do
			local isMeant = isForAll or single[player] == true
			local shown = getShare(Permissions.GetRole(player)).ListTypes
			for name in lists do
				isMeant = isMeant or shown[name] == true
			end
			if isMeant then
				update(player)
			end
		end
	end)
end

--- Loads the commands of every feature, which are in its Server/Commands. A feature that was deleted has none.
local function loadCommands()
	local features = (Keystone :: any).Features:GetChildren() :: { Instance }
	table.sort(features, function(a: Instance, b: Instance)
		return a.Name < b.Name
	end)
	for _, feature in features do
		local server = feature:FindFirstChild("Server")
		local module = server and server:FindFirstChild("Commands")
		if not module or not module:IsA("ModuleScript") then
			continue
		end
		-- One broken file must not take the others down.
		local ok, result = pcall(require, module)
		if not ok then
			warn(`[Keystone] Could not load the commands of {feature.Name}: {result}`)
			continue
		end
		for _, definition in result :: any do
			local registered, problem = pcall(Registry.Register, definition)
			if not registered then
				warn(`[Keystone] {feature.Name}: {problem}`)
			end
		end
	end
end

local function onJoin(player: Player)
	Log.Add("joins", player, "Joined")
	Chat.Watch(player)
	-- Also when their device never gets as far as asking for something.
	task.spawn(function()
		local role = Permissions.AwaitRole(player)
		if player.Parent == Players and not connected[player] and needsPanel(player, role) then
			Delivery.AwaitStart(player)
		end
	end)
end

--- Starts everything. The folder is the replicated one that clients can see.
function Main.Start(replicated: Folder)
	loadCommands()
	Bus.Start()
	Saved.Start()
	Permissions.Start()
	Creators.Start()
	Configure.Start()
	Effects.Watch()
	FlightService.Watch()
	Themes.Start()
	CapeStyles.Choice.Start()
	CapeMesh.Start(replicated)
	Sounds.Start()
	ScreenShake.Start()
	Reports.Start()
	Calls.Start()
	Notes.Start()
	StaffStats.Start()
	Alerts.Start()
	AlertSources.Start()
	Replay.Start()
	Dispatcher.Start()
	Undo.Start()
	CustomCommands.Start()
	Events.Start()
	Shortcuts.Start()
	Chat.Start()

	-- A device also asks this again when a container of modules didn't arrive, with its name as Lost and whether it was
	-- removed there. With IsStarted it says that staff's part runs.
	Network.Handle("hello", function(player, payload)
		local role = Permissions.AwaitRole(player)
		if player.Parent ~= Players then
			return nil
		end
		connected[player] = true
		if type(payload) == "table" and payload.IsStarted == true then
			Delivery.NoteStarted(player)
			return { Ok = true }
		elseif type(payload) == "table" and type(payload.Lost) == "string" then
			Delivery.Resend(player, payload.Lost, payload.IsRemoved)
		end
		if needsPanel(player, role) then
			Delivery.Give(player, "staff")
		end
		giveReport(player)
		return {
			Ok = true,
			Catalog = buildCatalog(player),
			Effects = Effects.GetClientEffects(player),
			Parts = Delivery.GetNames(player),
		}
	end)
	Network.Handle("run", function(player, input)
		return { Ok = true, Results = Dispatcher.Execute(player, input) }
	end)
	Network.Handle("report", function(player, payload)
		local userId = if type(payload) == "table" then payload.UserId else nil
		local reason = if type(payload) == "table" then payload.Reason else nil
		if type(userId) ~= "number" or type(reason) ~= "string" or #reason > MAX_REASON_BYTES then
			return Network.REFUSAL
		end
		local target = Players:GetPlayerByUserId(userId)
		if not target then
			return { Ok = false, Message = "They have left. Tell staff about it when you see them." }
		end
		-- In no log, like the command: whoever reads those could be whom it is about.
		local ok, message = Reports.Add(player, target, reason)
		return { Ok = ok, Message = message }
	end, Reports.HasButton)
	Network.Handle("query", function(player, payload)
		if type(payload) ~= "table" or type(payload.Name) ~= "string" then
			return Network.REFUSAL
		end
		Permissions.AwaitRole(player)
		local params = if type(payload.Params) == "table" then payload.Params else {}
		local ok, result = Queries.Run(player, payload.Name, params)
		return if ok then { Ok = true, Data = result } else { Ok = false, Message = result }
	end)

	local function refresh(player: Player)
		if connected[player] then
			changedPlayers[player] = true
			refreshCatalogs()
		end
	end
	Permissions.RoleChanged:Connect(refresh)
	Creators.Changed:Connect(refresh)
	Themes.Changed:Connect(refresh)
	Sounds.Choice.Changed:Connect(refresh)
	ScreenShake.Choice.Changed:Connect(refresh)
	CapeStyles.Choice.Changed:Connect(refresh)
	local function refreshAll()
		table.clear(shares)
		hasChangedForAll = true
		refreshCatalogs()
	end
	Registry.Changed:Connect(refreshAll)
	Settings.Changed:Connect(refreshAll)
	Code.Changed:Connect(refreshAll)
	Arguments.ListChanged:Connect(function(name: string)
		changedLists[name] = true
		refreshCatalogs()
	end)

	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		onJoin(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		connected[player] = nil
		Log.Add("joins", player, "Left")
	end)

	Network.Start(replicated)
	AntiCheat.Start()
end

return Main
