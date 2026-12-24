--!strict
--- Starts the server side: loads commands, answers clients and keeps them up to date.

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent
local Arguments = require(script.Parent.Arguments)
local Bus = require(script.Parent.Bus)
local Code = require(script.Parent.Code)
local Dispatcher = require(script.Parent.Dispatcher)
local Effects = require(script.Parent.Effects)
local Log = require(script.Parent.Log)
local Network = require(script.Parent.Network)
local Permissions = require(script.Parent.Permissions)
local Queries = require(script.Parent.Queries)
local Registry = require(script.Parent.Registry)
local Settings = require(script.Parent.Settings)
local FlightService = require(script.Parent.Services.Flight)
local Themes = require(script.Parent.Services.Themes)
local Types = require(Keystone.Shared.Types)

local Main = {}

--- Clients that have connected and expect updates.
local connected: { [Player]: boolean } = {}

local function describeRole(role: Permissions.Role): Types.CatalogRole
	return { Id = role.Id, Name = role.Name, Level = role.Level, Color = role.Color }
end

--- Everything a player's interface may know about, limited to what their role can use.
local function buildCatalog(player: Player): Types.Catalog
	local role = Permissions.GetRole(player)
	local commands: { Types.CatalogCommand } = {}
	local lists: { [string]: { string } } = {}

	for _, command in Registry.GetAvailable(role) do
		table.insert(commands, Registry.Describe(command))
		for _, arg in command.Args do
			local argType = Arguments.Get(arg.Type)
			if argType and argType.List and not lists[arg.Type] then
				lists[arg.Type] = argType.List()
			end
		end
	end

	local roles: { Types.CatalogRole } = {}
	for _, entry in Permissions.GetRoles() do
		table.insert(roles, describeRole(entry))
	end

	return {
		Role = describeRole(role),
		Roles = roles,
		Commands = commands,
		Queries = Queries.GetAvailable(role),
		Lists = lists,
		Interface = {
			Prefix = Settings.Interface.Prefix,
			CommandBarKey = Settings.Interface.CommandBarKey,
			PanelKey = Settings.Interface.PanelKey,
			Theme = Themes.Get(player),
			Accent = Settings.Interface.Accent,
			Blur = Settings.Interface.Blur,
			SceneBlur = Settings.Interface.SceneBlur,
			MaxInputLength = Settings.Limits.MaxInputLength,
			MaxCodeLength = if Code.IsOn() then Settings.CodeExecution.MaxCodeLength else nil,
		},
	}
end

local catalogsQueued = false

--- Sends everyone a new catalog, once for any number of changes in the same moment.
local function refreshCatalogs()
	if catalogsQueued then
		return
	end
	catalogsQueued = true
	task.defer(function()
		catalogsQueued = false
		for player in connected do
			Network.Push(player, "catalog", buildCatalog(player))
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

--- Runs commands typed in chat and keeps the chat log.
local function watchChat(player: Player)
	player.Chatted:Connect(function(message)
		Log.Add("chat", player, message)
		local prefix = Settings.Interface.Prefix
		if not Settings.ChatCommands or string.sub(message, 1, #prefix) ~= prefix then
			return
		end
		-- Ignore things like ";)" instead of answering with an error.
		if not string.match(message, "^%a", #prefix + 1) or not Network.Allow(player, "run") then
			return
		end
		for _, result in Dispatcher.Execute(player, message) do
			if result.Message then
				Network.Toast(player, result.Message, if result.Ok then "success" else "error")
			end
		end
	end)
end

local function onJoin(player: Player)
	Log.Add("joins", player, "Joined")
	watchChat(player)
end

--- Starts everything. The folder is the replicated one that clients can see.
function Main.Start(replicated: Folder)
	loadCommands()
	Bus.Start()
	Permissions.Start()
	Effects.Watch()
	FlightService.Watch()
	Themes.Start()
	Dispatcher.Start()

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
			Network.Push(player, "catalog", buildCatalog(player))
		end
	end
	Permissions.RoleChanged:Connect(refresh)
	Themes.Changed:Connect(refresh)
	Registry.Changed:Connect(refreshCatalogs)
	Arguments.ListChanged:Connect(refreshCatalogs)

	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		onJoin(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		connected[player] = nil
		Log.Add("joins", player, "Left")
	end)

	Network.Start(replicated)
end

return Main
