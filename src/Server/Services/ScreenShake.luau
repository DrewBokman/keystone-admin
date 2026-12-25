--!strict
--[[
	How much the camera of players shakes, and what the server lets shake. Everything else follows from the shows, which every
	device plays by itself. See Client/Shake.

	Everyone picks for themselves how much of it they want, and the experience says how much there can be at most.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Choice = require(script.Parent.Choice)
local Network = require(Server.Network)
local Settings = require(Server.Settings)
local Types = require(Server.Parent.Shared.Types)

local ScreenShake = {}

--- What players can choose, and how much of it that is.
ScreenShake.Levels = { "off", "low", "normal" }
local SCALES: { [string]: number } = { off = 0, low = 0.45, normal = 1 }
local DEFAULT = "normal"
--- Places that are sent in one message at most. More of them together aren't felt any stronger.
local MOST = 12

--- Whether the camera of anyone may shake.
function ScreenShake.IsOn(): boolean
	return (SCALES[Settings.Interface.ScreenShake] or 0) > 0
end

ScreenShake.Choice = Choice.New("shake", ScreenShake.Levels, ScreenShake.IsOn)

--- What a player's device needs to know.
function ScreenShake.Describe(player: Player): Types.ShakeSettings
	local most = Settings.Interface.ScreenShake
	local chosen = ScreenShake.Choice.Get(player) or DEFAULT
	-- Somebody who turned it off shouldn't feel any until that has loaded.
	local isKnown = not ScreenShake.Choice.IsLoading(player)
	return {
		Level = chosen,
		Most = most,
		Scale = if isKnown then math.min(SCALES[chosen], SCALES[most] or 0) else 0,
	}
end

--- What is about to be sent, by its name.
local queued: { [string]: { Vector3 } } = {}

--- Shakes everyone near a place, for something that the server does itself. Name is one of Hits in Client/Shake/Kinds. All
--- of a moment go in one message.
function ScreenShake.At(name: string, position: Vector3)
	if not ScreenShake.IsOn() then
		return
	end
	local waiting = queued[name]
	if waiting then
		if #waiting < MOST then
			table.insert(waiting, position)
		end
		return
	end
	local places = { position }
	queued[name] = places
	task.defer(function()
		queued[name] = nil
		local message: Types.ShakeUpdate = { Name = name, Places = places, At = Workspace:GetServerTimeNow() }
		for _, player in Players:GetPlayers() do
			Network.Push(player, "shake", message)
		end
	end)
end

--- Loads what everyone who joins has chosen.
function ScreenShake.Start()
	ScreenShake.Choice.Start()
	Settings.Follow({ "Interface.ScreenShake" }, ScreenShake.Choice.LoadAll)
end

return ScreenShake
