--!strict
--[[
	What is heard of an eclipse. The sky makes no sound. But it gets cool in the shadow, and a wind comes up, which is
	what people who have seen one tell of.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sky = require(Client.Effects.Lightning.Sky)
local Sounds = require(Client.Sounds)

--- How loud the wind is when it is dark, how much of it is heard under a roof and how dull, and seconds between two changes.
local WIND, INSIDE, DULL, EVERY = 0.5, 0.4, 0.7, 0.3

--- Returns what is called every frame with how dark it is.
return function(scope: Scope.Scope): (dark: number) -> ()
	local loop: Sounds.Loop? = nil
	local looked = -math.huge
	return function(dark)
		if os.clock() - looked < EVERY then
			return
		end
		looked = os.clock()
		if not loop then
			if dark < 0.2 then
				return
			end
			local new = Sounds.Loop("SnowWind", { Volume = 0, Fade = 0.5 })
			scope:Add(new.Stop)
			loop = new
		end
		local isIndoors = Sky.isIndoors();
		(loop :: Sounds.Loop).Set({
			Volume = WIND * dark * dark * if isIndoors then INSIDE else 1,
			Muffle = if isIndoors then DULL else 0,
		}, 2 * EVERY)
	end
end
