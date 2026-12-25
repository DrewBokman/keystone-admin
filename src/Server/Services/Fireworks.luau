--!strict
--[[
	A show of fireworks for everyone in the server.

	The server only decides where it is, when it starts and its seed. Each device makes the same show of that by the
	shared clock, from Shared/FireworksShow and Client/Effects/Fireworks. So one message is enough, and whoever
	joins in the middle sees the rest. There is never more than one, because the flashes of two would add up to more
	than is safe for people with photosensitive epilepsy. Nobody is moved or hurt.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Readings = require(script.Parent.Readings)
local Show = require(Server.Parent.Shared.FireworksShow)
local States = require(script.Parent.Undo.States)

local EFFECT = "Fireworks"
--- Studs in front of someone at which the mortars stand. From there the highest shell bursts about 30 degrees
--- above the horizon.
local AHEAD = 260
--- Ground this far above or below someone's feet still counts. Otherwise the mortars stand at their height, and so
--- they do where there is no ground.
local UNEVEN = 60

local Fireworks = {}

local random = Random.new()
local params: { [string]: any }? = nil
local ending: thread? = nil

--- Where the mortars stand for someone, and the angle of the way there.
local function placeFor(parts: Characters.Parts): (Vector3, number)
	local position = parts.Root.Position
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local place = position + look * AHEAD
	local hit = Workspace:Raycast(
		place + Vector3.new(0, UNEVEN, 0),
		Vector3.new(0, -2 * UNEVEN, 0),
		Readings.SolidParams()
	)
	return if hit then hit.Position else place - Vector3.new(0, 3, 0), math.atan2(look.X, look.Z)
end

local function show(player: Player, current: { [string]: any })
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, current, true)
end

--- Whether there is a show now.
function Fireworks.IsOn(): boolean
	return params ~= nil
end

--- Ends it for everyone at once. Does nothing without one.
function Fireworks.Stop()
	params = nil
	local waiting = ending
	ending = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	if waiting and waiting ~= coroutine.running() then
		task.cancel(waiting)
	end
end

Players.PlayerAdded:Connect(function(player)
	if params then
		show(player, params)
	end
end)

--- Starts a show in front of somebody and returns how many seconds it lasts. Only when there is none yet.
function Fireworks.Start(parts: Characters.Parts, length: string, style: string): number
	assert(not params, "There are fireworks already")
	local position, heading = placeFor(parts)
	local current = {
		Position = position,
		Heading = heading,
		At = Workspace:GetServerTimeNow() + Show.LEAD,
		Seed = random:NextInteger(1, 1000000),
		Length = length,
		Style = style,
	}
	params = current
	local seconds = Show.LEAD + Show.duration(Show.compose(current.Seed, length, style))
	ending = task.delay(seconds, Fireworks.Stop)
	for _, player in Players:GetPlayers() do
		show(player, current)
	end
	return seconds
end

States.DefineShow("Fireworks", function()
	return params
end, Fireworks.Stop)

return Fireworks
