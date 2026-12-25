--!strict
--- Whom something that a command let loose may defeat. For commands that hit whoever is near, not chosen people.

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Permissions = require(Server.Permissions)
local Signal = require(Server.Parent.Shared.Signal)

local Harm = {}

--- Whether damage doesn't reach someone: god mode, of Keystone or not, and force fields, also those after a
--- spawn or during a launch. One force field can be left out of it, for whoever made that one.
function Harm.IsProtected(player: Player, parts: Characters.Parts, except: Instance?): boolean
	if Effects.Has(player, "God") or parts.Humanoid.MaxHealth == math.huge then
		return true
	end
	for _, child in parts.Character:GetChildren() do
		if child:IsA("ForceField") and child ~= except then
			return true
		end
	end
	return false
end

--- Whether someone ranks below whoever started it. Level is the one that the owner had then: they may have left
--- since, and who was demoted counts with what is left.
function Harm.MayDefeat(owner: Player, level: number, player: Player): boolean
	if player == owner or not Permissions.IsKnown(player) then
		return false
	end
	if owner.Parent == Players then
		level = math.min(level, Permissions.GetRole(owner).Level)
	end
	return Permissions.GetRole(player).Level < level
end

--- Fires with a player right before something that a command let loose hurts them.
Harm.Hurting = Signal.new() :: Signal.Signal<Player>

--- Takes health from somebody, or all of it with math.huge. For what a command let loose, so that Services/Undo knows that it
--- was that.
function Harm.Hurt(player: Player, humanoid: Humanoid, amount: number)
	Harm.Hurting:Fire(player)
	humanoid.Health = math.max(humanoid.Health - amount, 0)
end

return Harm
