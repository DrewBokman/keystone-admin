--!strict
--[[
	The last stretch of the wall, through the houses and over the camera. The balls of Wall can't get that close, or one would see
	that they are balls. So curtains of dust stand in front of them from some hundred studs on, one behind the other, and go on at
	the speed of the storm: rows of clouds that drift against each other, and plain ones that close the gaps, dense at the
	foot and gone at the top. Each hides a part of what is behind it, so a house sinks into them bit by bit.

	One that is about to go through the camera fades just before, and is there again behind it.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

--- Studs from one end to the other, and studs between which one fades in front of the camera. That is a long way, or one would see
--- the line where it cuts through a house or the ground.
local LONG, NEAR = 2400, NumberRange.new(12, 170)
--- Studs to the front between which they come into being.
local COMES = NumberRange.new(330, 620)
--- How far each is behind the front, how high it is, as a part of the height of the wall, how much it hides, and how light it
--- is. Those with a drift are rows of clouds, and that is how many of them go by in a second. The last ones are the highest, so the
--- front leans back. Weak devices only have those that are IsNeeded.
local CURTAINS: { any } = {
	{ Behind = 0, High = 0.3, Hides = 0.85, Tone = 0.75, Drift = 0.05, IsNeeded = true },
	{ Behind = 22, High = 0.34, Hides = 0.4, Tone = 0.3 },
	{ Behind = 40, High = 0.46, Hides = 0.9, Tone = 0.12, Drift = -0.045, IsNeeded = true },
	{ Behind = 66, High = 0.62, Hides = 0.5, Tone = 0.4, IsNeeded = true },
	{ Behind = 84, High = 0.66, Hides = 0.9, Tone = 0.95, Drift = 0.04, IsNeeded = true },
	{ Behind = 112, High = 0.84, Hides = 0.9, Tone = 0.3, Drift = -0.03 },
	{ Behind = 140, High = 1, Hides = 0.85, Tone = 0.6, IsNeeded = true },
}
--- How much larger than its row a cloud is, since its edges are soft, and how high its middle is.
local LARGER, MIDDLE = 1.5, 0.6

export type Front = {
	--- Place is on the ground at the front and looks the way it goes. Amount is how much of the storm is there.
	Update: (place: CFrame, distance: number, day: number, amount: number) -> (),
	Destroy: () -> (),
}

return function(
	scope: Scope.Scope,
	parent: Instance,
	isWeak: boolean,
	strength: number,
	height: number,
	seed: number
): Front
	local own = scope:Child()
	local random = Random.new(seed)
	local dust = Look.DUST[strength]
	local base: Part =
		Kit.part(own, "Part", { Name = "Front", Transparency = 1, Size = Vector3.one, Parent = parent })
	type Curtain = { Beam: Beam, Behind: number, Hides: number, Color: Color3, IsRow: boolean, Shown: number }
	local curtains: { Curtain } = {}
	for _, one in CURTAINS do
		if isWeak and not one.IsNeeded then
			continue
		end
		local high = one.High * height
		local from, to = Vector3.new(0, -6, one.Behind), Vector3.new(0, high, one.Behind)
		local properties: { [string]: any }
		if one.Drift then
			local middle = Vector3.new(0, MIDDLE * high, one.Behind)
			from, to = middle - Vector3.xAxis * LONG / 2, middle + Vector3.xAxis * LONG / 2
			properties = {
				Width0 = LARGER * high,
				Width1 = LARGER * high,
				Texture = Kit.SMOKE,
				TextureMode = Enum.TextureMode.Wrap,
				-- Closer together than they are wide.
				TextureLength = high * random:NextNumber(0.95, 1.2),
				TextureSpeed = one.Drift,
			}
		else
			properties = { Width0 = LONG, Width1 = LONG, Segments = 12 }
		end
		-- Along its way, or its pieces wouldn't be as long as each other.
		local turn = CFrame.lookAlong(Vector3.zero, to - from, Vector3.zAxis)
			* CFrame.Angles(0, math.pi / 2, 0)
		local length = (to - from).Magnitude
		table.insert(curtains, {
			Behind = one.Behind,
			Hides = one.Hides,
			Color = Look.mass(one.Tone):Lerp(dust, 0.45),
			IsRow = one.Drift ~= nil,
			Shown = -1,
			Beam = New(own, "Beam", {
				Name = "Curtain",
				Attachment0 = New(own, "Attachment", { CFrame = turn + from, Parent = base }),
				Attachment1 = New(own, "Attachment", { CFrame = turn + to, Parent = base }),
				CurveSize0 = length / 3,
				CurveSize1 = length / 3,
				Segments = 1,
				FaceCamera = true,
				LightInfluence = 0,
				LightEmission = 0,
				Transparency = Kit.CLEAR,
				Enabled = false,
				Parent = base,
			}, nil, properties),
		})
	end
	local lit = -1
	return {
		Update = function(place, distance, day, amount)
			base.CFrame = place
			local isLit = math.abs(day - lit) > 0.02
			lit = if isLit then day else lit
			local there = amount * math.clamp((COMES.Max - distance) / (COMES.Max - COMES.Min), 0, 1)
			for _, one in curtains do
				local away = math.abs(distance + one.Behind)
				local hides = one.Hides * there * math.clamp((away - NEAR.Min) / (NEAR.Max - NEAR.Min), 0, 1)
				hides = math.round(hides * 50) / 50
				if hides ~= one.Shown then
					one.Shown = hides
					one.Beam.Enabled = hides > 0
					one.Beam.Transparency = if one.IsRow
						then NumberSequence.new(1 - hides)
						else Kit.fade({
							0,
							0.15 * hides,
							0.12,
							hides,
							0.45,
							hides,
							0.75,
							0.5 * hides,
							1,
							0,
						})
				end
				if isLit then
					one.Beam.Color = Kit.color(Kit.scale(one.Color, day))
				end
			end
		end,
		Destroy = function()
			own:Destroy()
		end,
	}
end
