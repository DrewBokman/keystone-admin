--!strict
--[[
	Throws people away from something that went off, for the nuke, meteors, the volcano and the rocket launcher.

	THIS PUSHES PLAYERS, and an anti-cheat has to know it: for a moment they have the effect "Blast", with the attribute
	Keystone_Blast, and get the speed that they are pushed with. They keep flying for a while after it. Keystone's own is
	told all of that as Allows.

	The push is a constraint, because the player's own device simulates the character.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Ground = require(script.Parent.Ground)
local Lift = require(script.Parent.Lift)

local EFFECT = "Blast"
--- Seconds that people go on flying and sliding after it.
local TAIL = 5
--- How hard they are pushed, in studs per second squared.
local PUSH_FORCE = 900
--- Seconds that someone is carried by the hardest push. All the way there has to be ground.
local FLIGHT = 1

--- Studs per second outwards and up, for someone in the middle of a disaster's blast. It falls to nothing where that ends.
local PUSH_OUT, PUSH_UP = 62, 34
--- The weakest of those that is worth it.
local LEAST_PUSH = 0.08

local Blast = {
	--- Seconds that the push takes.
	SECONDS = 0.3,
}

--- The latest push of each player.
local pushes: { [Player]: {} } = {}

--- How the blast of a disaster pushes whoever is at an offset from its middle: to the side, and up. Strength is what is left
--- of it there, from 0 to 1. Nil when it isn't worth it.
function Blast.At(offset: Vector3, strength: number): (Vector3?, number)
	if strength < LEAST_PUSH then
		return nil, 0
	end
	local out = offset * Vector3.new(1, 0, 1)
	local way = if out.Magnitude > 0.5 then out.Unit else Vector3.xAxis
	return way * PUSH_OUT * strength, PUSH_UP * strength
end

--- Pushes somebody at so many studs per second to the side and up. Returns false when they aren't. Nobody is thrown together
--- with a vehicle, or out of something that holds them, nor off the map or into a gap. Drop is how far below them the ground
--- may be, for somebody who is in the air on purpose.
function Blast.Push(player: Player, parts: Characters.Parts, out: Vector3, up: number, drop: number?): boolean
	if
		parts.Humanoid.SeatPart
		or parts.Root.Anchored
		or not Lift.IsFree(player)
		or Effects.Has(player, "Whirl")
		or Effects.Has(player, "Devour")
	then
		return false
	end
	-- Where there is no ground they get less of it, or only a lift. Someone in the air gets nothing.
	local outwards: Vector3? = nil
	for _, share in { 1, 0.5, 0 } do
		if Ground.IsSafe(parts.Root.Position, out * share * FLIGHT, drop) then
			outwards = out * share
			break
		end
	end
	if not outwards then
		return false
	end
	local velocity = outwards + Vector3.new(0, up, 0)
	local push = {}
	pushes[player] = push
	Effects.Start(player, EFFECT, function(body)
		local attachment = Instance.new("Attachment")
		attachment.Name = Disguise.Get("KeystoneBlast")
		local pusher = Instance.new("LinearVelocity")
		pusher.RelativeTo = Enum.ActuatorRelativeTo.World
		pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		pusher.VectorVelocity = velocity
		pusher.ForceLimitsEnabled = true
		pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
		pusher.MaxForce = body.Root.AssemblyMass * PUSH_FORCE
		pusher.Attachment0 = attachment
		pusher.Parent = attachment
		attachment.Parent = body.Root
		return function()
			attachment:Destroy()
		end
	end, false, { Limits = { Speed = out.Magnitude + math.abs(up), FreeAir = true }, Tail = TAIL })
	task.delay(Blast.SECONDS, function()
		-- Another one may have come since, which takes as long.
		if pushes[player] == push then
			Blast.Stop(player)
		end
	end)
	return true
end

--- Ends a push at once.
function Blast.Stop(player: Player)
	pushes[player] = nil
	Effects.Stop(player, EFFECT)
end

--- Ends every push at once.
function Blast.StopAll()
	for _, player in Players:GetPlayers() do
		Blast.Stop(player)
	end
end

return Blast
