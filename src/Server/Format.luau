--!strict
--- Wording shared by command replies.

local Describe = require(script.Parent.Parent.Shared.Describe)
local Settings = require(script.Parent.Settings)

local Format = {}

--- "Bob", "Bob and Ann" or "5 players".
function Format.Players(players: { Player }): string
	if #players == 1 then
		return players[1].DisplayName
	elseif #players == 2 then
		return `{players[1].DisplayName} and {players[2].DisplayName}`
	end
	return `{#players} players`
end

--- A number without needless decimals, e.g. "16" or "2.5".
Format.Number = Describe.Number

--- "1 warning", "2 warnings".
function Format.Count(count: number, noun: string): string
	return `{count} {noun}{if count == 1 then "" else "s"}`
end

--- Who a message to everyone is from, for players to read.
function Format.Sender(player: Player): string
	return if Settings.Interface.SignAnnouncements then player.DisplayName else "Staff"
end

return Format
