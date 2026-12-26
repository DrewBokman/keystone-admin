--!strict
--- Where water of Keystone's stands right now that is only drawn, such as that of a flood. Rays don't find it, so what floats
--- on water asks here. Whoever lets it run adds it, see Water.

local Workspace = game:GetService("Workspace")

local Surge = require("@Shared/Surge")

local Waters = {}

--- Each with the server time at which it began.
local all: { [Surge.Surge]: number } = {}

function Waters.Add(surge: Surge.Surge, began: number)
	all[surge] = began
end

function Waters.Remove(surge: Surge.Surge)
	all[surge] = nil
end

--- How high water stands at a place, in the world, or nil without any there. Waves are left out.
function Waters.LevelAt(place: Vector3): number?
	local highest: number? = nil
	for surge, began in all do
		local t = Workspace:GetServerTimeNow() - began
		local own = surge.Frame:PointToObjectSpace(place)
		local since = surge.Since(own.X, own.Z, t)
		if since > 0 and t < surge.Over then
			local ground = if surge.Ground then surge.Ground(own.X, own.Z) else 0
			local level = surge.Level(own.X, own.Z, since, t)
			if level > ground + 1 then
				local height = surge.Frame.Position.Y + level
				highest = math.max(highest or -math.huge, height)
			end
		end
	end
	return highest
end

return Waters
