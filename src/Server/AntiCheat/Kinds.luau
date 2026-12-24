--!strict
--[[
	The kinds of signs, and which modes of the checks can lead to a kick by score at all.

	Only works things out from what it is given, since both the settings and the anti-cheat use it.
]]

local Checks = require(script.Parent.Checks)
local Types = require(script.Parent.Types)

type CheckId = Types.CheckId
type Family = Types.Family
type Mode = Types.Mode

local Kinds = {}

--- The most points of each kind, and the seconds in which they halve.
Kinds.All = {
	Movement = { Cap = 60, HalfLife = 180 },
	Hits = { Cap = 40, HalfLife = 600 },
	Tools = { Cap = 15, HalfLife = 300 },
	Traffic = { Cap = 45, HalfLife = 300 },
	Decoys = { Cap = 60, HalfLife = 1800 },
	Developer = { Cap = 60, HalfLife = 600 },
	Liveness = { Cap = 30, HalfLife = 600 },
	Client = { Cap = 20, HalfLife = 300 },
	Console = { Cap = 8, HalfLife = 180 },
} :: { [Family]: { Cap: number, HalfLife: number } }

--- Kinds that the server measured itself. Only these count for a kick.
Kinds.Measured = { "Movement", "Hits", "Tools", "Traffic", "Decoys", "Developer" } :: { Family }
--- What a kind needs to count as one of the two that a kick takes, and what one of them needs.
Kinds.SecondPoints = 15
Kinds.FirstPoints = 30

--- Whether the score alone can lead to a kick with these modes, once the checks are armed. kickAt and forMovement are
--- Config.AntiCheat.KickAt and KickForMovement.
function Kinds.CanKick(getMode: (check: CheckId) -> Mode, kickAt: number, forMovement: boolean): boolean
	if forMovement then
		return true
	end
	local families: { [Family]: boolean } = {}
	local count, caps, highest = 0, 0, 0
	for id, check in Checks.All do
		if
			not families[check.Family]
			and table.find(Kinds.Measured, check.Family)
			and getMode(id) == "kick"
		then
			local cap = Kinds.All[check.Family].Cap
			families[check.Family] = true
			count += 1
			caps += cap
			highest = math.max(highest, cap)
		end
	end
	return count >= 2 and highest >= Kinds.FirstPoints and caps >= kickAt
end

return Kinds
