--!strict
--- Starts the server side: loads commands, answers clients and keeps them up to date.

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent
local AntiCheat = require(script.Parent.AntiCheat)
local Arguments = require(script.Parent.Arguments)
local Bus = require(script.Parent.Bus)
local Chat = require(script.Parent.Chat)
local Code = require(script.Parent.Code)
local Configure = require(script.Parent.Configure)
local Creators = require(script.Parent.Creators)
local Dispatcher = require(script.Parent.Dispatcher)
local Effects = require(script.Parent.Effects)
local Log = require(script.Parent.Log)
local Network = require(script.Parent.Network)
local Permissions = require(script.Parent.Permissions)
local Queries = require(script.Parent.Queries)
local Registry = require(script.Parent.Registry)
local Saved = require(script.Parent.Saved)
local Settings = require(script.Parent.Settings)
local CapeMesh = require(script.Parent.Services.CapeMesh)
local CapeStyles = require(script.Parent.Services.CapeStyles)
local FlightService = require(script.Parent.Services.Flight)
local Sounds = require(script.Parent.Services.Sounds)
local Themes = require(script.Parent.Services.Themes)
local Types = require(Keystone.Shared.Types)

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

local function getShare(role: Permissions.Role): Share
	local known = shares[role.Id]
	if known then
		return known
	end
	local share: Share = { Commands = {}, ListTypes = {} }
	for _, command in Registry.GetAvailable(role) do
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

--- Everything a player's interface may know about, limited to what their role can use.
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
	for _, entry in Permissions.GetRoles() do
		table.insert(roles, describeRole(entry))
	end

	return {
		Role = describeRole(role),
		Roles = roles,
		Commands = share.Commands,
		Queries = Queries.GetAvailable(role),
		-- Missing for everyone else, so nobody can tell from it that there is such a page.
		CanConfigure = if Creators.Get(player) == "yes" then true else nil,
		Lists = lists,
		Interface = {
			Prefix = Settings.Interface.Prefix,
			CommandBarKey = Settings.Interface.CommandBarKey,
			PanelKey = Settings.Interface.PanelKey,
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
		},
	}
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
				Network.Push(player, "catalog", buildCatalog(player))
			end
		end
	end)
end

local function loadCommands()
	local modules = (script.Parent :: any).Commands:GetChildren() :: { Instance }
	table.sort(modules, function(a: Instance, b: Instance)
		return a.Name < b.Name
	end)
	for _, module in modules do
		if not module:IsA("ModuleScript") then
			continue
		end
		-- One broken file must not take the others down.
		local ok, result = pcall(require, module)
		if not ok then
			warn(`[Keystone] Could not load commands from {module.Name}: {result}`)
			continue
		end
		for _, definition in result :: any do
			local registered, problem = pcall(Registry.Register, definition)
			if not registered then
				warn(`[Keystone] {module.Name}: {problem}`)
			end
		end
	end
end

local function onJoin(player: Player)
	Log.Add("joins", player, "Joined")
	Chat.Watch(player)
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
	Dispatcher.Start()
	Chat.Start()

	Network.Handle("hello", function(player)
		Permissions.AwaitRole(player)
		if player.Parent ~= Players then
			return nil
		end
		connected[player] = true
		return { Ok = true, Catalog = buildCatalog(player), Effects = Effects.GetClientEffects(player) }
	end)
	Network.Handle("run", function(player, input)
		return { Ok = true, Results = Dispatcher.Execute(player, input) }
	end)
	Network.Handle("query", function(player, payload)
		if type(payload) ~= "table" or type(payload.Name) ~= "string" then
			return { Ok = false, Message = "Unknown request." }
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
