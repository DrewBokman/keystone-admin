--!strict
--[[
	An aurora over the north of the map, for this player's eyes only: nothing of it is on the server. The server sends when
	it begins and for how long, and everything follows from the shared clock, so everybody sees the same one.

		At          number, server time at which it begins
		Seconds     number for which it is seen
		Clock       number, the time of day at which it is seen. By day the sun goes down for it
		Style       string, one of AuroraTimeline.STYLES
		Seed        number
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	  Curtain        rays of light next to each other along a line that folds
	  Look, Tiers    colors of each style, and how much a device draws

	It goes along with the camera, as something does that is 60 miles high. The night in front of the game's sky is
	a Dome, and the light on the ground is Disaster/Daylight, which puts everything back.
]]

local Client = script.Parent.Parent
local Curtain = require(script.Curtain)
local Daylight = require(Client.Effects.Disaster.Daylight)
local Dome = require(Client.Effects.Disaster.Dome)
local EffectRunner = require(Client.EffectRunner)
local Keep = require(Client.Effects.Lens.Keep)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Look)
local Play = require(Client.Effects.Disaster.Play)
local Scope = require(Client.Core.Scope)
local Stars = require(Client.Effects.Disaster.Stars)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.AuroraTimeline)

local Lighting = game:GetService("Lighting")

--- The first curtain: studs from the camera, how high it is over it and how high its rays are. Each next one is farther away
--- and lower, up to half of it.
local AWAY, BASE, HEIGHT = 760, 330, 430
--- The rays that meet over our heads.
local RING_AWAY, RING_BASE, RING_HEIGHT = 330, 520, 420
--- How much brighter it is while it breaks out.
local SURGE = 0.85
--- The night covers this much of a sky that has day, and of one that has night anyway.
local BY_DAY, BY_NIGHT = 0.96, 0.4
--- The least change of the night that is painted anew.
local STEP = 0.01
--- A dome that is farther away than everything on it.
local SHAPE: Dome.Shape = { Radius = 1700, Top = 1300, Rim = -200, Bottom = -900, Back = 2000 }

local function build(scope: Scope.Scope, params: Play.Params, first: Play.Stage): (Play.Update, BasePart)
	local seconds: number, seed: number = params.Seconds, params.Seed
	local tier = Tiers.All[params.Tier] or Tiers.pick()
	local style = Look.Styles[params.Style] or Look.Styles[Timeline.STYLES[1]]
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneAurora",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(first.Eye),
	})
	local light = Daylight.New(scope)
	local dome = Dome(scope, base, SHAPE)
	local stars = Stars(scope, base, tier.Stars)

	local random = Random.new(seed)
	local curtains: { Curtain.Curtain } = {}
	local count = math.max(math.round(tier.Curtains * style.Share), 1)
	for index = 1, count do
		local back = if count > 1 then (index - 1) / (count - 1) else 0
		table.insert(
			curtains,
			Curtain(scope, base, {
				Seed = seed + index * 101,
				Rays = tier.Rays,
				Away = AWAY * (1 + 0.45 * back),
				Base = BASE * (1 - 0.5 * back) * random:NextNumber(0.92, 1.08),
				Height = HEIGHT * style.Height * (1 - 0.2 * back),
				Middle = random:NextNumber(-0.3, 0.3),
				Span = random:NextNumber(2.3, 2.9),
				Folds = style.Folds,
				Colors = style.Colors[(index - 1) % #style.Colors + 1],
				IsRing = false,
			})
		)
	end
	if style.Crown then
		table.insert(
			curtains,
			Curtain(scope, base, {
				Seed = seed + 7,
				Rays = tier.Crown,
				Away = RING_AWAY,
				Base = RING_BASE,
				Height = RING_HEIGHT,
				Middle = 0,
				Span = 2 * math.pi,
				Folds = style.Folds,
				Colors = style.Colors[#style.Colors],
				IsRing = true,
			})
		)
	end

	local painted, frame = -1, 0
	return function(stage)
		local t, left = stage.T, stage.Left
		frame += 1
		local night = Timeline.night(seconds, t) * left
		local level = Timeline.level(seconds, t) * left
		-- The brightness breathes slowly, so it is no flash, and somebody who wants less motion has less of that as well.
		local surge = Timeline.surge(seed, t) * if stage.Reduced then 0.3 else 1
		local power = level * style.Light * (0.75 + SURGE * surge)
		local isOn = not EffectRunner.Has("Fullbright")

		light({
			Clock = Daylight.ClockTo(params.Clock, night),
			Sky = 1 - 0.8 * night,
			Shade = 1 - 0.55 * night,
			Fill = Look.NONE:Lerp(Look.FILL, night):Lerp(style.Ground, math.min(0.75 * power, 1)),
			Air = { Amount = 0.85 * night, Color = Look.AIR, Decay = Look.DECAY, Density = 0.12, Haze = 0 },
		})

		dome.Follow(stage.Eye)
		stars(stage.Eye, if isOn then Timeline.smooth(0.6, 1, night) else 0)
		local real: number = Keep.GetReal(Lighting, "ClockTime")
		local cover = if Timeline.clock(real) == real then BY_NIGHT else BY_DAY
		local shown = if isOn then night * cover else 0
		if math.abs(shown - painted) > STEP or (shown == 0) ~= (painted == 0) then
			painted = shown
			dome.Paint(Look.NIGHT, { { 90, shown }, { 12, shown }, { 0, 0.92 * shown } })
		end

		base.CFrame = CFrame.new(stage.Eye)
		local time = t * style.Speed * if stage.Reduced then 0.25 else 1
		for index, curtain in curtains do
			-- They don't come all at once.
			local own = math.clamp(level * (1 + 0.5 * (#curtains - 1)) - 0.5 * (index - 1), 0, 1)
			curtain.Update(time, if isOn then own * power else 0, frame, tier.Turns)
		end
	end,
		base
end

return Play({
	Over = function(params)
		return Timeline.over(params.Seconds)
	end,
	Stop = Timeline.STOP,
	Build = build,
})
