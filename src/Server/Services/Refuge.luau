--!strict
--[[
	Keeps somebody safe and in place while they can't see their own character, such as during a film.

		Refuge.Start(player)
		Refuge.Stop(player)

	They are held by the server, so the anti-cheat sees nothing odd, and have a force field that nobody sees. It is an
	effect like freezing somebody, so storms, floods and launches leave them alone, and it goes on after a respawn. An
	experience that takes health in its own way without asking about force fields can still hurt them.
]]

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Hold = require(Server.Hold)

local Refuge = {}

local EFFECT = "Refuge"

local function apply(parts: Characters.Parts, player: Player): () -> ()
	local shield = Instance.new("ForceField")
	shield.Name = Disguise.Get("KeystoneRefuge")
	shield.Visible = false
	shield.Parent = parts.Character
	local letGo = Hold.Start(player, parts)
	return function()
		letGo()
		shield:Destroy()
	end
end

function Refuge.Start(player: Player)
	Effects.Start(player, EFFECT, apply)
end

function Refuge.Stop(player: Player)
	Effects.Stop(player, EFFECT)
end

return Refuge
