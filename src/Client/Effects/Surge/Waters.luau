--!strict
--- How high the water of a flood stands at a place on this device, for what floats on it. A show adds its water while it is there.

local Scope = require("@Client/Core/Scope")
local Stage = require("./Stage")

local Waters = {}

local all: { [Stage.Stage]: boolean } = {}

function Waters.Add(scope: Scope.Scope, stage: Stage.Stage)
	all[stage] = true
	scope:Add(function()
		all[stage] = nil
	end)
end

--- The height in the world with its larger waves, or nil where there is no water.
function Waters.LevelAt(place: Vector3): number?
	local highest: number? = nil
	for stage in all do
		if stage.Left < 0.5 then
			continue
		end
		local own = stage.Frame:PointToObjectSpace(place)
		local level, _, _, since = stage.Surface(own.X, own.Z, 2)
		local ground = if stage.Surge.Ground then stage.Surge.Ground(own.X, own.Z) else 0
		if since > 0 and level > ground + 1 then
			highest = math.max(highest or -math.huge, stage.Frame.Position.Y + level)
		end
	end
	return highest
end

return Waters
