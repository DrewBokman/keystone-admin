--!strict
--[[
	Who may do what with code. Checked again at every run, whatever command, page or editor asked.

	  developer.run        run code on the server, and change saved scripts. The same as full control of
	                       this server, since such code can do anything that your own scripts can.
	  developer.runclient  run code on your own device and on those of people with a lower role
	  developer.code       see and stop code that people with a lower role run. Comes with either of the others.

	None of them is part of "developer.*", so a role that was given that for Dex doesn't get to run code
	when it is turned on. See EXPLICIT in Server/Permissions.
]]

local Server = script.Parent.Parent
local Code = require(Server.Code)
local Permissions = require(Server.Permissions)
local Settings = require(Server.Settings)

export type Where = "server" | "client"

local Rights = {}

Rights.RUN = "developer.run"
Rights.RUN_CLIENT = "developer.runclient"
Rights.SEE = "developer.code"

--- Whether a player may run code in a place now. The commands have these permissions too, but
--- Config.Commands can change those, and this can't be loosened by accident.
function Rights.MayRun(player: Player, where: Where): boolean
	local settings = Settings.CodeExecution
	if not Code.IsOn() then
		return false
	end
	if where == "server" then
		return settings.Server and Permissions.Has(player, Rights.RUN)
	end
	return settings.Clients and Permissions.Has(player, Rights.RUN_CLIENT)
end

--- Whether they may run code anywhere.
function Rights.MayRunAny(player: Player): boolean
	return Rights.MayRun(player, "server") or Rights.MayRun(player, "client")
end

--- Whether they may read a saved script that is meant to run in a place. Those for the server can hold
--- things that only people who may run code there should know, such as addresses.
function Rights.MayRead(player: Player, where: Where): boolean
	return Rights.MayRunAny(player) and (where == "client" or Permissions.Has(player, Rights.RUN))
end

--- Whether they may change saved scripts, which others then run as themselves.
function Rights.MayWrite(player: Player): boolean
	return Rights.MayRunAny(player) and Permissions.Has(player, Rights.RUN)
end

return Rights
