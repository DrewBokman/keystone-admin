--!strict
--- Harmless commands that everyone may use by default.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local CapeStyles = require(Server.Services.CapeStyles)
local Describe = require(Server.Parent.Shared.Describe)
local Duration = require(Server.Parent.Shared.Duration)
local Format = require(Server.Format)
local Network = require(Server.Network)
local Parser = require(Server.Parent.Shared.Parser)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local ScreenShake = require(Server.Services.ScreenShake)
local Settings = require(Server.Settings)
local Sounds = require(Server.Services.Sounds)
local Themes = require(Server.Services.Themes)
local Travel = require(Server.Services.Travel)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context

local function isStaff(player: Player): boolean
	return Permissions.GetRole(player).Level > 0
end

--- Opens the panel on a page. Without a role there is none, but a list of what one can type.
local function openPanel(player: Player, request: Types.OpenRequest)
	if isStaff(player) then
		Network.Push(player, "open", request)
		return
	end
	local rows: { { Label: string, Detail: string? } } = {}
	for _, command in Registry.GetAvailable(Permissions.GetRole(player)) do
		table.insert(rows, {
			Label = Settings.Interface.Prefix .. Parser.Usage(command.Name, command.Args),
			Detail = command.Description,
		})
	end
	Network.ShowList(player, { Title = "Commands", Rows = rows })
end

local function showCommand(player: Player, command: Registry.Command)
	local rows: { { Label: string, Detail: string? } } = {
		{ Label = "What it does", Detail = command.Description },
	}
	if #command.Aliases > 0 then
		table.insert(rows, { Label = "Other names", Detail = table.concat(command.Aliases, ", ") })
	end
	for _, arg in command.Args do
		local values = if arg.Type == "theme" then Settings.Interface.Themes else nil
		table.insert(rows, { Label = arg.Name, Detail = Describe.Argument(arg, values) })
	end
	if isStaff(player) then
		table.insert(rows, { Label = "Permission", Detail = command.Permission })
	end
	Network.ShowList(player, { Title = Parser.Usage(command.Name, command.Args), Rows = rows })
end

local function describeServerKind(): string
	if game.PrivateServerId == "" then
		return "Public"
	end
	return if game.PrivateServerOwnerId ~= 0 then "Private server" else "Reserved server"
end

local commands: { Registry.Definition } = {
	{
		Name = "help",
		Aliases = { "commands", "cmds" },
		Category = "General",
		Description = "Lists the commands you can use, or explains one.",
		Args = {
			{ Name = "command", Type = "string", Description = "The command to explain", Optional = true },
		},
		Undo = "nothing",
		Run = function(context: Context, name: string?)
			if not name then
				openPanel(context.Executor, { Page = "commands" })
				return nil
			end
			-- People often copy the prefix along with the name.
			local command = Registry.Find((string.gsub(name, "^%p+", "")))
			if not command or not Permissions.Has(context.Executor, command.Permission) then
				context:Fail(`There is no command "{name}" you can use.`)
			end
			showCommand(context.Executor, command :: Registry.Command)
			return nil
		end,
	},
	{
		Name = "panel",
		Category = "General",
		Description = "Opens the panel, or a list of what you can type.",
		Undo = "nothing",
		Run = function(context: Context)
			openPanel(context.Executor, {})
			return nil
		end,
	},
	{
		Name = "ping",
		Category = "General",
		Description = "Shows how long messages take between you and the server.",
		Undo = "nothing",
		Run = function(context: Context)
			return `Your ping is {math.round(context.Executor:GetNetworkPing() * 1000)} ms.`
		end,
	},
	{
		Name = "serverinfo",
		Category = "General",
		Description = "Shows details about this server.",
		Undo = "nothing",
		Run = function(context: Context)
			Network.ShowList(context.Executor, {
				Title = "Server",
				Rows = {
					{ Label = "Players", Detail = `{#Players:GetPlayers()} of {Players.MaxPlayers}` },
					{ Label = "Running for", Detail = Duration.Format(Workspace.DistributedGameTime) },
					{ Label = "Kind", Detail = describeServerKind() },
					{ Label = "Place version", Detail = tostring(game.PlaceVersion) },
					{
						Label = "Server ID",
						Detail = if game.JobId ~= "" then game.JobId else "None in Studio",
					},
				},
			})
			return nil
		end,
	},
	{
		Name = "whois",
		Category = "General",
		Description = "Shows who a player is.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any", Default = "me" },
		},
		Undo = "nothing",
		Run = function(context: Context, player: Player)
			local rows: { { Label: string, Detail: string? } } = {
				{ Label = "Username", Detail = `@{player.Name}` },
				{ Label = "User ID", Detail = tostring(player.UserId) },
				{ Label = "Team", Detail = if player.Team then player.Team.Name else "None" },
			}
			if player == context.Executor or Permissions.CanSeeRoles(context.Executor) then
				table.insert(rows, 3, { Label = "Role", Detail = Permissions.GetRole(player).Name })
			end
			-- Only staff have a use for it.
			if Permissions.GetRole(context.Executor) ~= Permissions.GetDefaultRole() then
				table.insert(rows, 3, {
					Label = "Account age",
					Detail = Format.Count(player.AccountAge, "day"),
				})
			end
			Network.ShowList(context.Executor, { Title = player.DisplayName, Rows = rows })
			return nil
		end,
	},
	{
		Name = "rules",
		Category = "General",
		Description = "Shows the rules of this game.",
		Undo = "nothing",
		Run = function(context: Context)
			local rows = {}
			for index, line in Settings.Rules do
				rows[index] = { Label = `{index}. {line}` }
			end
			Network.ShowList(context.Executor, {
				Title = "Rules",
				Rows = rows,
				Empty = "They aren't listed here. Look at the description of this game.",
			})
			return nil
		end,
	},
	{
		Name = "rejoin",
		Aliases = { "rj" },
		Category = "General",
		Description = "Leaves and joins this server again.",
		Cooldown = 10,
		Undo = "nothing",
		Run = function(context: Context)
			local player = context.Executor
			local options: TeleportOptions? = nil
			if game.PrivateServerId == "" then
				local target = Instance.new("TeleportOptions")
				target.ServerInstanceId = game.JobId
				options = target
			elseif game.PrivateServerOwnerId == 0 then
				-- Entering a reserved server takes a code that only its creator script has.
				context:Fail(
					"You can't rejoin this kind of server. Leave and join from the experience's page."
				)
			end
			-- Without options Roblox returns people to the private server they came from.
			local ok, problem = Travel.ToPlace(player, { player }, game.PlaceId, options)
			if not ok then
				context:Fail(problem :: string)
			end
			return "Rejoining."
		end,
	},
	{
		Name = "capes",
		Category = "General",
		Description = "Changes how capes look on your screen: smooth moves them like cloth, simple costs less. "
			.. "Until you choose, capes follow your graphics quality.",
		Args = { { Name = "style", Type = "option", Options = CapeStyles.Names } },
		Undo = { "Capes" },
		Run = function(context: Context, style: string)
			local saved = CapeStyles.Choice.Set(context.Executor, style)
			return if saved
				then `Capes are {style} for you now.`
				else `Capes are {style} for you now. The choice couldn't be saved, so it lasts until you leave.`
		end,
	},
	{
		Name = "theme",
		Category = "General",
		Description = "Changes how Keystone looks for you, here and wherever else you play this experience.",
		Args = { { Name = "name", Type = "theme" } },
		IsOn = function()
			return Settings.Interface.AllowThemeChoice
		end,
		Undo = { "Theme" },
		Run = function(context: Context, name: string)
			local saved = Themes.Set(context.Executor, name)
			return if saved
				then `Switched to {name}.`
				else `Switched to {name}. The choice couldn't be saved, so it lasts until you leave.`
		end,
	},
	{
		Name = "sounds",
		Category = "General",
		Description = "Turns the sounds of commands down or off for you. Music that staff play stays as it is.",
		Args = { { Name = "level", Type = "option", Options = Sounds.Levels } },
		IsOn = Sounds.IsOn,
		Undo = { "Sounds" },
		Run = function(context: Context, level: string)
			local saved = Sounds.Choice.Set(context.Executor, level)
			local reply = if level == "off" then "Sounds are off for you." else `Sounds are {level} for you.`
			return if saved
				then reply
				else `{reply} The choice couldn't be saved, so it lasts until you leave.`
		end,
	},
	{
		Name = "screenshake",
		Aliases = { "shake" },
		Category = "General",
		Description = "Turns down or off how much your screen shakes from explosions, thunder and disasters. "
			.. "It is off anyway while your animations are reduced.",
		Args = { { Name = "level", Type = "option", Options = ScreenShake.Levels } },
		IsOn = ScreenShake.IsOn,
		Undo = { "ScreenShake" },
		Run = function(context: Context, level: string)
			local saved = ScreenShake.Choice.Set(context.Executor, level)
			local reply = if level == "off"
				then "Your screen doesn't shake any more."
				elseif
					level == "normal" and Settings.Interface.ScreenShake == "low"
				then "Your screen shakes a little, which is the most that this experience allows."
				else `Screen shake is {level} for you.`
			return if saved
				then reply
				else `{reply} The choice couldn't be saved, so it lasts until you leave.`
		end,
	},
}

Settings.Follow({ "Interface.AllowThemeChoice", "Interface.ScreenShake", "Sounds" }, Registry.Update)

return commands
