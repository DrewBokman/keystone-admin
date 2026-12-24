--!strict
--[[
	Runs effects the server has started for this player, such as flying.

	Each module in Client/Effects is named after its effect and returns a function that starts
	it with the server's parameters and returns another that stops it. It can return a second one for
	what the server sends while the effect runs.
]]

local Types = require(script.Parent.Parent.Shared.Types)

export type Effect = (params: { [string]: any }) -> (() -> (), ((data: any) -> ())?)

local EffectRunner = {}

local running: { [string]: () -> () } = {}
local receivers: { [string]: (data: any) -> () } = {}

local function stop(name: string)
	local cleanup = running[name]
	running[name] = nil
	receivers[name] = nil
	if cleanup then
		cleanup()
	end
end

--- Starts, restarts with new parameters, or stops an effect.
function EffectRunner.Apply(update: Types.EffectUpdate)
	stop(update.Name)
	if not update.Enabled then
		return
	end
	local module = (script.Parent :: any).Effects:FindFirstChild(update.Name)
	if not module then
		warn(`[Keystone] There is no client effect called "{update.Name}"`)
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
