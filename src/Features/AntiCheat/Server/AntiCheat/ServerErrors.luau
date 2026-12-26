--!strict
--[[
	Errors that somebody caused in a handler of the experience by sending unusual values to it.

	Only Guard knows whose call an error belongs to. Nobody is blamed because of when an error happened.
]]

local report = require("@Features/AntiCheat/Server/AntiCheat/Guard/Report")
local Rules = require("@Features/AntiCheat/Server/AntiCheat/Guard/Rules")

local ServerErrors = {}

--- By what was called: the only player who caused errors there so far, always with unusual values. False when that
--- isn't so, since the handler then has a mistake that anyone can run into.
local culprits: { [Instance]: number | false } = {}

--- Tells of an error in the handler of a remote, prompt or part, with the arguments that the player had sent.
function ServerErrors.Note(player: Player, source: Instance, arguments: { [any]: any })
	local isOdd = false
	for _, value in arguments do
		isOdd = isOdd or Rules.IsOdd(value)
	end

	local culprit = culprits[source]
	if culprit == nil then
		source.Destroying:Once(function()
			culprits[source] = nil
		end)
	end
	if not isOdd or (culprit ~= nil and culprit ~= player.UserId) then
		culprits[source] = false
		return
	end
	culprits[source] = player.UserId
	report(player, "ServerErrors", 1, {})
end

return ServerErrors
