--!strict
--- What weather sounds like: rain, and wind that comes and goes. Under a roof it is quieter and duller. Thunder belongs
--- to the lightning.

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)

--- The loops of each kind of weather.
local LOOPS: { [string]: { string } } = {
	Rain = { "Rain" },
	Snow = { "SnowWind" },
	Storm = { "StormRain", "StormWind" },
}
--- How much is left indoors, how dull it is there, and seconds in which that changes.
local INDOORS_VOLUME, INDOORS_MUFFLE = 0.45, 0.7
local CHANGE_SECONDS = 0.6

export type Sound = {
	SetIndoors: (isIndoors: boolean) -> (),
}

return function(scope: Scope.Scope, kind: string): Sound
	local wasIndoors = false
	local loops: { Sounds.Loop } = {}
	for index, name in LOOPS[kind] do
		loops[index] = Sounds.Loop(name)
		scope:Add(loops[index].Stop)
	end
	return {
		SetIndoors = function(isIndoors)
			if isIndoors == wasIndoors then
				return
			end
			wasIndoors = isIndoors
			for _, loop in loops do
				loop.Set({
					Volume = if isIndoors then INDOORS_VOLUME else 1,
					Muffle = if isIndoors then INDOORS_MUFFLE else 0,
				}, CHANGE_SECONDS)
			end
		end,
	}
end
