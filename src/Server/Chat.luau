--!strict
--[[
	Commands typed in chat, and the chat log.

	Roblox has two ways to hear of a command. TextChatCommand is the one it wants: it also works with
	platform-integrated chat, which gives scripts no text of ordinary messages, and what was typed isn't shown
	to others. Player.Chatted is the only one with the chat that came before TextChatService. Which of them
	fires for a command isn't documented for every setup, so both are heard and each message runs once.

	Every device gets the objects and can read which commands exist, though not who may use them. They have
	to be made here: Roblox doesn't say that ones made on a device work, and those are known to show the
	command to everyone. While the setting ChatCommands is off there are none.
]]

local TextChatService = game:GetService("TextChatService")

local Dispatcher = require(script.Parent.Dispatcher)
local Guard = require(script.Parent.Dex.Guard)
local Log = require(script.Parent.Log)
local Network = require(script.Parent.Network)
local Players = game:GetService("Players")
local Registry = require(script.Parent.Registry)
local Settings = require(script.Parent.Settings)

--- Seconds after which a command is no longer the same message as an earlier one.
local FORGET_SECONDS = 10

type Source = "Triggered" | "Chatted"
--- How often each way told of a command by one player, and how often it ran.
type Heard = { Triggered: number, Chatted: number, Ran: number, At: number }

local Chat = {}

local heard: { [Player]: { [string]: Heard } } = {}
local objects: { TextChatCommand } = {}
--- Names and aliases that have an object, how many those are, and the prefix they were made with.
local made: { [string]: boolean } = {}
local madeCount = 0
local madePrefix = ""

--- Counts a message. Returns whether it still has to run, because the other way didn't tell of it before.
--- Goes by the name of the command, as the rest could be escaped differently.
local function isNew(player: Player, name: string, source: Source): boolean
	local own = heard[player] or {}
	heard[player] = own
	local now = os.clock()
	local entry = own[name]
	if not entry or now - entry.At > FORGET_SECONDS then
		entry = { Triggered = 0, Chatted = 0, Ran = 0, At = now }
		own[name] = entry
	end
	entry.At = now
	entry[source] += 1
	if entry[source] <= entry.Ran then
		return false
	end
	entry.Ran += 1
	return true
end

--- Runs a message if it is a command. Yields.
local function run(player: Player, message: string, source: Source)
	local prefix = Settings.Interface.Prefix
	if not Settings.ChatCommands or string.sub(message, 1, #prefix) ~= prefix then
		return
	end
	local name = string.match(message, "^[%w_]+", #prefix + 1)
	-- Ignore things like ";)" instead of answering with an error.
	if not name or not (string.match(name, "^%a") or Registry.Find(name)) then
		return
	end
	if not isNew(player, string.lower(name), source) or not Network.Allow(player, "run") then
		return
	end
	for _, result in Dispatcher.Execute(player, message, true) do
		if result.Message then
			Network.Toast(player, result.Message, if result.Ok then "success" else "error", nil, result.Undo)
		end
	end
end

--- Whether a message has a command in it that others shouldn't read about. It may have been typed wrong.
local function isDiscreet(message: string): boolean
	local prefix = Settings.Interface.Prefix
	return Settings.ChatCommands
		and string.sub(message, 1, #prefix) == prefix
		and Registry.HasDiscreet(message)
end

local function makeObject(name: string, second: string?)
	-- The name of the object stays that of its class, so it doesn't say whose it is.
	local object = Instance.new("TextChatCommand")
	object.PrimaryAlias = madePrefix .. name
	if second then
		object.SecondaryAlias = madePrefix .. second
	end
	object.AutocompleteVisible = false
	object.Triggered:Connect(function(source, message)
		local player = Players:GetPlayerByUserId(source.UserId)
		if player then
			run(player, message, "Triggered")
		end
	end)
	Guard.ProtectPart(object)
	object.Parent = TextChatService
	table.insert(objects, object)
end

--- Makes objects for commands that don't have one yet. Each has room for two names, of any command. Makes all of them
--- again when the prefix is another one or when a command is gone.
local function update()
	local wanted: { string } = {}
	if Settings.ChatCommands then
		for _, command in Registry.GetAll() do
			table.insert(wanted, command.Name)
			table.move(command.Aliases, 1, #command.Aliases, #wanted + 1, wanted)
		end
	end
	local missing: { string } = {}
	local kept = 0
	for _, name in wanted do
		if made[name] then
			kept += 1
		else
			table.insert(missing, name)
		end
	end
	if kept < madeCount or madePrefix ~= Settings.Interface.Prefix then
		for _, object in objects do
			object:Destroy()
		end
		table.clear(objects)
		table.clear(made)
		missing, madeCount, madePrefix = wanted, 0, Settings.Interface.Prefix
	end
	for index = 1, #missing, 2 do
		makeObject(missing[index], missing[index + 1])
	end
	for _, name in missing do
		made[name] = true
	end
	madeCount += #missing
end

--- Listens to someone who joined.
function Chat.Watch(player: Player)
	player.Chatted:Connect(function(message)
		if not isDiscreet(message) then
			Log.AddChat(player, message)
		end
		run(player, message, "Chatted")
	end)
end

--- Makes commands work in chat, also those that are added or turned on later.
function Chat.Start()
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			heard[player] = nil
		end)
	end)
	update()
	Registry.Changed:Connect(update)
	Settings.Follow({ "ChatCommands", "Interface.Prefix" }, update)
end

return Chat
