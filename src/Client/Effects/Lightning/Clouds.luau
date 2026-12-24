--!strict
--[[
	Clouds that are lit from within: patches of lumpy light around the place of a flash, brighter towards it, and a
	soft haze behind them. The light reaches the outer ones a moment later. The storm's own clouds are one flat sheet, so
	it is these patches that show that they have a shape.
]]

local Look = require(script.Parent.Look)
local Pool = require(script.Parent.Pool)

export type Options = {
	--- In the clouds.
	Place: Vector3,
	Eye: Vector3,
	Seed: number,
	--- Patches, how far they spread to each side, and how bright they are.
	Count: number,
	Spread: number,
	Light: number,
	Limit: number,
}

--- Most seconds after which the light gets to the outermost patches. Longer would keep it from getting dark between
--- two strokes.
local LAG = 0.07
--- Height of a patch as a part of its width, and of the whole.
local FLAT, ALL_FLAT = 0.36, 0.3
--- Width of a patch, how far they lie to each side, and width and height of the haze, all as parts of the spread.
local ACROSS = NumberRange.new(1.4, 2.6)
local ASIDE = 2.6
local HAZE_ACROSS, HAZE_HIGH, HAZE_LIGHT = 9, 2.6, 1.2

return function(pool: Pool.Pool, options: Options)
	local random = Random.new(options.Seed)
	local place, spread = options.Place, options.Spread
	local toward = (place - options.Eye) * Vector3.new(1, 0, 1)
	local away = toward.Magnitude
	-- Overhead there is no direction to turn to, and any will do.
	toward = if away > 1 then toward.Unit else Vector3.zAxis
	local right = toward:Cross(Vector3.yAxis)
	--- How much it is seen from the side instead of from below.
	local side = math.clamp(away / math.max(place.Y - options.Eye.Y, 1) / 3, 0, 1)

	local function patch(
		look: Look.Ribbon,
		middle: Vector3,
		across: number,
		high: number,
		light: number,
		lag: number,
		tilt: number
	)
		if pool:Left(options.Limit) < 1 then
			return
		end
		local half = (right + Vector3.yAxis * tilt * side).Unit * across / 2
		-- The other way round it shows a mirror image, so the same picture is harder to find in all of them.
		half *= if random:NextNumber() < 0.5 then -1 else 1
		local from, to = pool:Joint(middle - half, half), pool:Joint(middle + half, half)
		local ribbon = pool:Ribbon(look, from, to, 0, 0, high, high, Look.at(look, away))
		ribbon.Peak *= light
		ribbon.Lag = lag
	end

	patch(Look.HAZE, place, HAZE_ACROSS * spread, HAZE_HIGH * spread, HAZE_LIGHT * options.Light, 0, 0)
	for index = 1, options.Count do
		-- The first is where the flash is, others are further and further out.
		local out = ((index - 1) / math.max(options.Count - 1, 1)) ^ 0.8
		local angle = random:NextNumber(0, 2 * math.pi)
		local offset = right * math.cos(angle) * out * spread * ASIDE
			+ toward * math.sin(angle) * out * spread * (1 - 0.6 * side)
			+ Vector3.yAxis * (random:NextNumber(-0.4, 1) * ALL_FLAT * spread * out)
		local across = spread * random:NextNumber(ACROSS.Min, ACROSS.Max)
		patch(
			Look.LUMP,
			place + offset,
			across,
			across * (FLAT + (1 - FLAT) * (1 - side)),
			0.6 * options.Light * (1 - 0.85 * out) * random:NextNumber(0.6, 1),
			LAG * out,
			random:NextNumber(-0.3, 0.3)
		)
	end
end
