--!strict
--[[
	Runs effects the server has started for this player, such as flying.

	An effect is a module in Client/Effects or in Client/Effects of a feature, and has its name. It returns a function that
	starts it with the server's parameters and returns another that stops it. That can return a second one for what the
	server sends while the effect runs.

	With Config.Hidden the server doesn't show anyone which effects a player has. Effects still have to know of each
	other, so each one that is active is an attribute of the player here, such as "Keystone_Stun" under the name that
	Disguise gives it. It is only set on this device, also for effects that run on the server alone.
]]

local Players = game:GetService("Players")

local Disguise = require("@Shared/Disguise")
local Signal = require("@Shared/Signal")
local Types = require("@Shared/Types")
local Warn = require("@Client/Core/Warn")

export type Effect = (params: { [string]: any }) -> (() -> (), ((data: any) -> ())?)

local EffectRunner = {}

--- Fires with the name of an effect right before it starts or stops, for others that share something with it and have to
--- let go of that first. The change of an attribute is only told afterwards.
EffectRunner.Changing = Signal.new() :: Signal.Signal<string>

local running: { [string]: () -> () } = {}
local receivers: { [string]: (data: any) -> () } = {}

--- The module of an effect. Nil while the server hasn't sent it. What several effects are made of lies next to them in
--- folders, which can have the same name.
local function find(name: string): ModuleScript?
	local Keystone = script.Parent.Parent
	local places = { Keystone:FindFirstChild("Client") :: Instance? }
	for index, feature in Keystone.Features:GetChildren() do
		places[index + 1] = feature:FindFirstChild("Client")
	end
	for _, place in places do
		local effects = place and place:FindFirstChild("Effects")
		local module = effects and effects:FindFirstChild(name)
		if module and module:IsA("ModuleScript") then
			return module
		end
	end
	return nil
end

local function stop(name: string)
	local cleanup = running[name]
	running[name] = nil
	receivers[name] = nil
	if cleanup then
		cleanup()
	end
end

--- The attribute that the player has while an effect is on. Without Config.Hidden the server sets it.
function EffectRunner.GetAttribute(name: string): string
	return Disguise.Get(`Keystone_{name}`)
end

--- Whether an effect is on for this player, also one that only the server runs.
function EffectRunner.Has(name: string): boolean
	return (Players.LocalPlayer :: Player):GetAttribute(EffectRunner.GetAttribute(name)) == true
end

--- Notes for other effects whether one is active.
local function mark(update: Types.EffectUpdate)
	if Disguise.IsOn() then
		local player = Players.LocalPlayer :: Player
		player:SetAttribute(EffectRunner.GetAttribute(update.Name), if update.Enabled then true else nil)
	end
end

--- Starts, restarts with new parameters, or stops an effect.
function EffectRunner.Apply(update: Types.EffectUpdate)
	mark(update)
	EffectRunner.Changing:Fire(update.Name)
	stop(update.Name)
	if not update.Enabled or not update.Params then
		return
	end
	local module = find(update.Name)
	if not module then
		Warn(`There is no client effect called "{update.Name}"`)
		return
	end
	local start = (require :: any)(module) :: Effect
	local cleanup, receive = start(update.Params)
	running[update.Name] = cleanup
	if receive then
		receivers[update.Name] = receive
	end
end

--- Passes on what the server sent for an effect. Does nothing once the effect has stopped.
function EffectRunner.Receive(message: { Name: string, Data: any })
	local receive = receivers[message.Name]
	if receive then
		receive(message.Data)
	end
end

function EffectRunner.IsRunning(name: string): boolean
	return running[name] ~= nil
end

return EffectRunner
