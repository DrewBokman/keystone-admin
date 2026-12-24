--!strict
--[[
	In front of whom a show such as fireworks begins, when nobody was named: whoever runs the command. A scheduled event
	runs without them, so it takes somebody who is there.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local StandIn = require(Server.StandIn)

local Viewer = {}

local random = Random.new()

--- The executor, or for a stand-in anybody with a living character. Never somebody invisible, since it would show
--- everybody where they are. When there is nobody the executor comes back, who then has no character.
function Viewer.Of(executor: Player): Player
	if not StandIn.Is(executor) then
		return executor
	end
	local alive: { Player } = {}
	for _, player in Players:GetPlayers() do
		if Characters.Get(player) and not Effects.Has(player, "Invisible") then
			table.insert(alive, player)
		end
	end
	return if #alive > 0 then alive[random:NextInteger(1, #alive)] else executor
end

--- Why there is nothing to see: the viewer has no living character.
function Viewer.Missing(executor: Player, viewer: Player): string
	if StandIn.Is(viewer) then
		return "Nobody has a living character right now."
	end
	local who = if viewer == executor then "You don't" else `{viewer.DisplayName} doesn't`
	return `{who} have a living character right now.`
end

return Viewer
