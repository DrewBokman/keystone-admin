--!strict
--[[
	What an earthquake does to the picture: it shakes, gets a little hazy from the dust, and by night there are lights over
	the horizon while it is at its worst, as people have filmed them over cities. Some say that the ground makes them, others
	that power lines do. Each swells and fades, and asks Flashes whether there may be one.

	The light and the haze of the game are left alone.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Flashes = require(Client.Effects.Lightning.Flashes)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

local smooth = Timeline.smooth
--- Weaker ones have no lights and raise no haze.
local LIT, HAZY = 5, 6
--- Seconds after the main shock in which most of the haze is gone.
local SETTLES = 12
--- Seconds between two lights at least, and how long one takes to fade.
local GAP, FADES = 0.75, 1.3
--- Studs to the horizon, and how large such a light is there. It is made of several that are spread over so many studs to the
--- side and up, and wider than high, or it would look like a sun that comes up.
local HORIZON, LARGE = 700, 340
local SPREAD, HIGH, FLAT = 620, 70, 0.45
local GLOWS, CORES = 4, 2
--- How dark it has to be.
local DARK = 0.45
--- Which part of the strength of the ground gets to the camera.
local TREMBLE, ROLL = 0.8, 0.95

type Light = { At: number, Angle: number, Color: number, Size: number }

return function(scope: Scope.Scope, live: Scope.Scope, stage: Stage.Stage): (t: number, camera: Camera) -> ()
	local random = Random.new(stage.Seed + 131)
	local main = stage.Shocks[1]
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil
	local trembles, rolls = Shake.Rumble(live, "Tremble"), Shake.Rumble(live, "Sway")

	local lights: { Light } = {}
	if stage.Strength >= LIT then
		local at = main.At + random:NextNumber(0.8, 1.4)
		local angle = random:NextNumber(0, 2 * math.pi)
		while at < main.At + 0.8 * main.Seconds do
			table.insert(lights, {
				At = at,
				Angle = angle,
				Color = random:NextInteger(1, #Look.GLOWS),
				Size = random:NextNumber(0.6, 1.15),
			})
			at += GAP + random:NextNumber(0.1, 2.2)
			-- Mostly over the same part of the horizon.
			angle += if random:NextNumber() < 0.3
				then random:NextNumber(1, 5)
				else random:NextNumber(-0.45, 0.45)
		end
	end
	local far: Part = Kit.part(scope, "Part", {
		Name = "Horizon",
		Transparency = 1,
		Size = Vector3.new(SPREAD, HIGH, 1),
		Position = stage.Origin,
		Parent = stage.Base,
	})
	local function light(name: string, color: ColorSequence, opacity: number): ParticleEmitter
		return Kit.emitter(scope, {
			Name = name,
			Texture = Kit.GLOW,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 1.6,
			Lifetime = NumberRange.new(FADES),
			Speed = NumberRange.new(0),
			Rotation = NumberRange.new(-8, 8),
			Squash = NumberSequence.new(-FLAT),
			Color = color,
			-- It swells within a moment and flutters out.
			Transparency = Kit.fade({ 0, 0, 0.12, 1, 0.3, 0.62, 0.55, 0.3, 1, 0 }, opacity),
			Parent = far,
		})
	end
	local glows: { ParticleEmitter } = {}
	for index, color in Look.GLOWS do
		glows[index] = light("Glow", color, 0.5)
	end
	local core = light("Core", Look.CORE, 0.6)

	local nextLight, nextJolt = 1, 1
	return function(t, camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneEarthquake", Parent = camera })
		end
		-- Fullbright promises to show everything.
		grade.Enabled = not EffectRunner.Has("Fullbright")
		local eye = camera.CFrame.Position
		local away = ((eye - stage.Origin) * Kit.LEVEL).Magnitude
		local dusty = if stage.Strength < HAZY
			then 0
			else stage.Kind.Power * smooth(main.At, main.At + 0.7 * main.Seconds, t) * (1 - 0.6 * smooth(
				main.At + main.Seconds,
				main.At + main.Seconds + SETTLES,
				t
			)) * (1 - smooth(stage.Still, stage.Closes + 0.5 * Timeline.CLOSES, t)) * stage.Left
		local day = 1 - stage.Night
		grade.TintColor = Look.WHITE:Lerp(Look.DUSTY, 0.7 * dusty * (0.35 + 0.65 * day))
		grade.Contrast = -0.07 * dusty * day
		grade.Saturation = -0.12 * dusty

		trembles(TREMBLE * stage.Tremble)
		rolls(ROLL * stage.Roll)
		local delay = Timeline.delay(away)
		while stage.Jolts[nextJolt] and t >= stage.Jolts[nextJolt].At + delay do
			local jolt = stage.Jolts[nextJolt]
			nextJolt += 1
			local since = t - jolt.At - delay
			if since < 0.4 then
				Shake.Hit("Quake", {
					Way = jolt.Way,
					Strength = jolt.Power * Timeline.felt(stage.Kind, away),
					Since = since,
					IsHere = true,
					Owner = live,
				})
			end
		end

		while lights[nextLight] and t >= lights[nextLight].At do
			local one = lights[nextLight]
			nextLight += 1
			if
				t - one.At > 0.3
				or stage.Night < DARK
				or stage.Left < 1
				or Flashes.IsCalm()
				or not Flashes.Claim(stage.At + t)
			then
				continue
			end
			local out = Vector3.new(math.cos(one.Angle), 0, math.sin(one.Angle))
			far.CFrame = CFrame.lookAlong(Vector3.new(eye.X, stage.Origin.Y, eye.Z) + out * HORIZON, -out)
			local size = LARGE * one.Size * (0.6 + 0.4 * stage.Kind.Power)
			glows[one.Color].Size = Kit.numbers({ 0, 0.8, 0.15, 1.5, 1, 1.7 }, size, 0.4)
			glows[one.Color]:Emit(GLOWS)
			core.Size = Kit.numbers({ 0, 0.3, 0.12, 0.55, 1, 0.3 }, size, 0.3)
			core:Emit(CORES)
		end
	end
end
