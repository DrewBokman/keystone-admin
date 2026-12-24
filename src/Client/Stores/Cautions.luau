--!strict
--[[
	What someone should know before they run a command, on top of what the command does.

		local cautions = Cautions.For("ban", segment)

	Shown together with the question that dangerous commands ask.
]]

local Client = script.Parent.Parent
local Duration = require(Client.Parent.Shared.Duration)
local Types = require(Client.Parent.Shared.Types)

--- A longer ban ends the subscription of the player to this experience.
local SUBSCRIPTION_SECONDS = 14 * 86400

local Cautions = {}

local FOR: { [string]: (tokens: { Types.Token }) -> { string } } = {
	ban = function(tokens)
		local cautions = {}
		local length = tokens[3]
		local seconds = if length then Duration.Parse(length.Value) else Duration.PERMANENT
		if not tokens[4] then
			table.insert(cautions, "Give a reason, so that they know why.")
		end
		if seconds and seconds > SUBSCRIPTION_SECONDS then
			table.insert(
				cautions,
				"A ban of more than 14 days cancels their subscription to this game, without a refund."
			)
		end
		return cautions
	end,
}

--- Sentences for a command, by its name rather than an alias, and what was typed for it.
function Cautions.For(name: string, segment: Types.Segment): { string }
	local find = FOR[name]
	return if find then find(segment.Tokens) else {}
end

return Cautions
