--!strict
--[[
	A smooth trail behind something that moves. Unlike particles it has no gaps, however fast that moves. Smoke is a soft band whose
	edges fade, a shorter one that is thickest right behind what moves, and a wider and fainter one around both. Light is a thin bright
	line in a soft wide glow.

		local band = Band(scope, part, { At = Vector3.zero, Side = Vector3.xAxis, Half = 0.5, ... })
		band.Set(0.6)      -- 0 for none
]]

local Lightning = require("@Client/Effects/Lightning/Look")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")

export type Options = {
	--- Where on the part it begins, in the axes of that, and the way to its edges.
	At: Vector3,
	Side: Vector3,
	--- Studs to each side at first, and how many times that it becomes in the end.
	Half: number,
	Grow: number,
	Color: ColorSequence,
	--- How much shines through it where it begins, 0 to 1.
	Clear: number,
	Lifetime: number,
	--- Whether it is a line of light, rather than something soft that light falls on.
	IsLight: boolean?,
	--- Without the wide one, for weak devices.
	IsPlain: boolean?,
}

export type Band = {
	--- How much of it there is, 0 to 1. What is in the air already stays there until it is over.
	Set: (much: number) -> (),
}

local point = NumberSequenceKeypoint.new
--- Below that much of it there is none, and steps in which it changes.
local LEAST, STEPS = 0.06, 12

return function(scope: Scope.Scope, part: BasePart, options: Options): Band
	local bands: { { Trail: Trail, Clear: number } } = {}
	local light = options.IsLight == true
	local kinds = { { Wide = 1, Clear = options.Clear, Lasts = 1 } }
	if not light then
		table.insert(kinds, { Wide = 0.8, Clear = options.Clear, Lasts = 0.3 })
	end
	if not options.IsPlain then
		table.insert(kinds, {
			Wide = if light then 7 else 2.1,
			Clear = 1 - (1 - options.Clear) * (if light then 0.6 else 0.45),
			Lasts = 1,
		})
	end
	for index, kind in kinds do
		local isLine = light and index == 1
		local side = options.Side.Unit * options.Half * kind.Wide
		local ends = {}
		for which, sign in { 1, -1 } do
			ends[which] = New(scope, "Attachment", { Position = options.At + side * sign, Parent = part })
		end
		table.insert(bands, {
			Clear = kind.Clear,
			Trail = New(scope, "Trail", {
				Attachment0 = ends[1],
				Attachment1 = ends[2],
				-- Stretched along all of it, a soft spot fades out to both sides and both ends.
				Texture = if isLine then "" else Lightning.SPOT,
				TextureMode = Enum.TextureMode.Stretch,
				Color = options.Color,
				WidthScale = NumberSequence.new(1, options.Grow),
				Lifetime = options.Lifetime * kind.Lasts,
				MinLength = 0.2,
				FaceCamera = true,
				LightInfluence = if light then 0 else 0.9,
				LightEmission = if light then 1 else 0,
				Enabled = false,
				Parent = part,
			}) :: Trail,
		})
	end
	local last = 0
	return {
		Set = function(much)
			-- In steps, since a new sequence in every frame would cost more than anybody sees.
			local step = if much < LEAST then 0 else math.ceil(math.min(much, 1) * STEPS)
			if step == last then
				return
			end
			last = step
			for _, band in bands do
				band.Trail.Enabled = step > 0
				if step > 0 then
					local clear = 1 - (1 - band.Clear) * step / STEPS
					band.Trail.Transparency = NumberSequence.new({
						point(0, clear),
						point(0.4, 1 - (1 - clear) * 0.6),
						point(1, 1),
					})
				end
			end
		end,
	}
end
