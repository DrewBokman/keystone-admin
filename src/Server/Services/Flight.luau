--!strict
--[[
	Lets players fly. Flying is an effect with two halves: the server makes the rig and the input, and the
	client flies with them, as Shared/Flight explains. With server authority the server flies along.

	Only the server can start a flight or change its speed and noclip. A flight that someone gave themselves
	ends when they lose the role that allowed it. One that someone else gave them stays.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Flight = require(Server.Parent.Shared.Flight)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)

local EFFECT = "Fly"
--- Effects that hold a player up in other ways and would be in the way of flight.
local REPLACED = { "Float", "Launch" }
--- How much faster than its speed a flight can look from the server, when it catches up after a pause.
local SPEED_SLACK = 1.3

type State = {
	Speed: number,
	Noclip: boolean,
	--- Whether they started it themselves.
	IsOwn: boolean,
	--- Whether they have it switched on, which carries over to their next character. Only known here with
	--- server authority. Otherwise the client remembers it.
	On: boolean,
	--- On the current character.
	Rig: Attachment?,
}

local FlightService = {}

local states: { [Player]: State } = {}
local lastId = 0

local function mayFly(role: Permissions.Role): boolean
	local command = Registry.Find("fly")
	return command ~= nil and Permissions.RoleHas(role, command.Permission)
end

--- What a flight allows. The anti-cheat keeps it up for a moment after the flight, until the player has slowed down.
local function getAllows(speed: number): Effects.Allows
	return { Limits = { Any = true, Speed = speed * SPEED_SLACK } }
end

local function takeOff(player: Player, parts: Characters.Parts, state: State, id: number): () -> ()
	Characters.LeaveSeat(parts)
	local rig = Flight.CreateRig(parts.Root, id, state.Speed, state.Noclip)
	local context = Flight.SetupContext(player, Settings.Interface.FlightKey)
	state.Rig = rig
	local flight = if Flight.IsServerAuthority()
		then Flight.Run(player, parts.Character, parts.Humanoid, parts.Root, rig, context, state.On)
		else nil

	return function()
		state.Rig = nil
		if flight then
			state.On = flight.On
			flight:Destroy()
		end
		rig:Destroy()
		Flight.RemoveContext(player)
	end
end

--- Lets a player fly, at a speed in studs per second. Replaces a flight they are on. The walls of a cell have
--- to hold, so there is no noclip in jail. The giver is who asked for it, possibly the player. Returns
--- whether they got what was asked for.
function FlightService.Start(player: Player, giver: Player, speed: number, noclip: boolean): boolean
	for _, effect in REPLACED do
		Effects.Stop(player, effect)
	end
	local granted = noclip and not Effects.Has(player, "Jail")
	local state: State = {
		Speed = speed,
		Noclip = granted,
		IsOwn = giver == player,
		On = true,
	}
	lastId += 1
	local id = lastId
	local started = Effects.StartOnBoth(player, EFFECT, function(parts)
		return takeOff(player, parts, state, id)
	end, { Id = id }, getAllows(speed))
	if started then
		states[player] = state
	end
	return granted == noclip
end

--- Changes the speed of a flight without interrupting it. Returns false when the player isn't flying.
function FlightService.SetSpeed(player: Player, speed: number): boolean
	local state = states[player]
	if not state or not Effects.Has(player, EFFECT) then
		return false
	end
	Effects.SetAllows(player, EFFECT, getAllows(speed))
	state.Speed = speed
	if state.Rig then
		Flight.Configure(state.Rig, speed, state.Noclip)
	end
	return true
end

--- Watches for lost roles, another key and leaving players. Called once at startup.
function FlightService.Watch()
	Settings.Follow({ "Interface.FlightKey" }, function()
		for player, state in states do
			if state.Rig then
				-- Only gives the input that they have another key.
				Flight.SetupContext(player, Settings.Interface.FlightKey)
			end
		end
	end)
	Permissions.RoleChanged:Connect(function(player: Player, role: Permissions.Role)
		local state = states[player]
		if state and state.IsOwn and not mayFly(role) then
			Effects.Stop(player, EFFECT)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
end

return FlightService
