--!strict
--[[
	What players hear of commands, and how loud each of them wants Keystone's sounds. Their own device plays them, see
	Client/Sounds.

	Those of one kind that start or end in the same moment go to everyone in one message, in which each device finds
	the nearest. So a command that is used on everyone sounds once and not fifty times.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Choice = require(script.Parent.Choice)
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Settings = require(Server.Settings)
local SoundList = require(Server.Parent.Shared.SoundList)
local Types = require(Server.Parent.Shared.Types)

local Sounds = {}

--- What players can choose, and how much of the usual volume it is.
Sounds.Levels = { "off", "quiet", "full" }
local SHARES: { [string]: number } = { off = 0, quiet = 0.4, full = 1 }
local DEFAULT = "full"

--- Whether there are any sounds.
function Sounds.IsOn(): boolean
	return Settings.Sounds.Enabled and Settings.Sounds.Volume > 0
end

Sounds.Choice = Choice.New("sounds", Sounds.Levels, Sounds.IsOn)

--- What is about to be sent, by the name of the sound.
local queued: { [string]: { Places: { Vector3 | Player }, Ends: { Player } } } = {}
--- Sounds that were sent for a player and not ended, by their name.
local sent: { [Player]: { [string]: boolean } } = {}

local function queue(name: string): { Places: { Vector3 | Player }, Ends: { Player } }
	assert(SoundList.ByName[name], `There is no sound called "{name}"`)
	local waiting = queued[name]
	if waiting then
		return waiting
	end
	local update = { Places = {}, Ends = {} }
	queued[name] = update
	task.defer(function()
		queued[name] = nil
		local message: Types.SoundUpdate = {
			Name = name,
			Places = update.Places,
			Ends = update.Ends,
			At = Workspace:GetServerTimeNow(),
		}
		for _, player in Players:GetPlayers() do
			Network.Push(player, "sound", message)
		end
	end)
	return update
end

--- Plays a sound at a place, for everyone near it.
function Sounds.At(name: string, position: Vector3)
	if Sounds.IsOn() then
		table.insert(queue(name).Places, position)
	end
end

--- Plays a sound on a player's character, for everyone near it. Not for invisible ones, because it would show
--- where they are.
function Sounds.On(name: string, player: Player)
	if Sounds.IsOn() and player.Parent == Players and not Effects.Has(player, "Invisible") then
		table.insert(queue(name).Places, player)
		local own = sent[player] or {}
		own[name] = true
		sent[player] = own
	end
end

--- Ends one that On played on a player. Nothing happens if there is none, or if it was ended before.
function Sounds.End(name: string, player: Player)
	local own = sent[player]
	if not own or not own[name] then
		return
	end
	own[name] = nil
	local update = queue(name)
	table.insert(update.Ends, player)
	-- Devices end sounds first and then start others, so one that has to end again must not start.
	local index = table.find(update.Places :: { any }, player)
	if index then
		table.remove(update.Places, index)
	end
end

--- What a player's device needs to know.
function Sounds.Describe(player: Player): Types.SoundSettings
	local settings = Settings.Sounds
	local chosen = Sounds.Choice.Get(player) or DEFAULT
	local replace: { [string]: number } = table.clone(settings.Replace)
	if Settings.NukeSiren ~= SoundList.ByName.NukeSiren.Files[1].Id then
		replace.NukeSiren = Settings.NukeSiren
	end
	-- Somebody who turned them off shouldn't hear any until that has loaded.
	local isOn = Sounds.IsOn() and not Sounds.Choice.IsLoading(player)
	return {
		Volume = if isOn then settings.Volume / 100 * SHARES[chosen] else 0,
		Level = chosen,
		Replace = replace,
	}
end

--- Loads what everyone who joins has chosen. Without sounds there is nothing to choose.
function Sounds.Start()
	Sounds.Choice.Start()
	Settings.Follow({ "Sounds" }, Sounds.Choice.LoadAll)
	Players.PlayerRemoving:Connect(function(player)
		sent[player] = nil
	end)
end

return Sounds
