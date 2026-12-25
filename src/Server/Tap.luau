--!strict
--[[
	Where Keystone's own traffic can be looked at while it is sent and received, see Server/Dex/OwnTraffic.

	Each function is only there while somebody watches, so that nothing but a look at a variable is left otherwise. They
	get what was really sent, keys included. So whoever sets them has to take out what nobody may see. They may not
	yield, raise errors or change anything.
]]

local Tap = {}

--- Hears of a request before anything about it is checked, with a table.pack of all that the remote was given. The
--- function that it may return gets the answer.
Tap.Request = nil :: ((player: Player, arguments: { [any]: any }) -> ((result: any) -> ())?)?

--- Hears of what is sent to a player.
Tap.Push = nil :: ((player: Player, kind: string, payload: any) -> ())?

--- Hears of news about bots for a player, only how many bytes they have.
Tap.Stream = nil :: ((player: Player, bytes: number) -> ())?

--- Hears of messages between the server and a script of the anti-cheat on a player's device.
Tap.Beat =
	nil :: ((player: Player, slot: number, isToServer: boolean, isReliable: boolean, message: unknown) -> ())?

return Tap
