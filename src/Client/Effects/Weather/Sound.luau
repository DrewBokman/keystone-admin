--!strict
--- What weather sounds like: rain, wind that comes and goes, and thunder far away. Under a roof it is quieter and
--- duller.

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
--- Seconds from the glow to its thunder.
local THUNDER_DELAY = NumberRange.new(3, 6)

export type Sound = {
	SetIndoors: (isIndoors: boolean) -> (),
	--- Call when the sky glows.
	Thunder: () -> (),
}

return function(scope: Scope.Scope, kind: string): Sound
	local random = Random.new()
	local wasIndoors = false
	local loops: { Sounds.Loop } = {}
	for index, name in LOOPS[kind] do
		loops[index] = Sounds.Loop(name)
		scope:Add(loops[index].Stop)
	end
	if kind == "Storm" then
		scope:Add(Sounds.Preload({ "Thunder" }))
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
		Thunder = function()
			scope:Delay(random:NextNumber(THUNDER_DELAY.Min, THUNDER_DELAY.Max), function()
				local stop = Sounds.Play("Thunder", {
					Volume = random:NextNumber(0.6, 1) * if wasIndoors then INDOORS_VOLUME else 1,
					Muffle = if wasIndoors then INDOORS_MUFFLE else 0,
				})
				scope:Add(function()
					stop(1)
				end)
			end)
		end,
	}
end
