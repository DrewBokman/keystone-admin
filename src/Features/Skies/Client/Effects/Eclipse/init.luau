--!strict
--[[
	An eclipse of the sun, for this player's eyes only: nothing of it is on the server. The server sends when it begins and
	for how long, and everything follows from the shared clock, so everybody sees the diamond at the same moment.

		At          number, server time at which it begins
		Seconds     number for which the sun is covered
		Clock       number, the time of day at which it is seen. At night the sun comes up for it
		Seed        number
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	  Canvas, Disk       a place in the sky to draw at, and disks with sharp edges
	  Corona             what shines around the black moon
	  Sound              the wind
	  Look, Tiers        colors, and how much a device draws

	The sun of the game is taken away meanwhile, and one of our own shines at the same place. So it works with any Sky, and
	wherever the game or a command moves the sun, it is there. The sky gets dark by a Dome in front of it, and the
	light by Disaster/Daylight, which puts everything back.
]]

local Lighting = game:GetService("Lighting")

local Canvas = require("@self/Canvas")
local Corona = require("@self/Corona")
local Daylight = require("@Client/Effects/Disaster/Daylight")
local Disk = require("@self/Disk")
local Dome = require("@Client/Effects/Disaster/Dome")
local EffectRunner = require("@Client/EffectRunner")
local Grade = require("@Client/Effects/Disaster/Grade")
local Keep = require("@Client/Effects/Lens/Keep")
local Kit = require("@Client/Effects/Disaster/Kit")
local Look = require("@self/Look")
local New = require("@Client/Core/New")
local Play = require("@Client/Effects/Disaster/Play")
local Scope = require("@Client/Core/Scope")
local Sound = require("@self/Sound")
local Stars = require("@Client/Effects/Disaster/Stars")
local Tiers = require("@self/Tiers")
local Timeline = require("@Features/Skies/Shared/EclipseTimeline")

local smooth = Timeline.smooth

--- Layers of the canvas, behind the camera's side of the corona: the glare, the sun, the moon, and what shines over it.
local GLARE, SUN, BITE, DIAMOND = 0, 2, 3, 5
--- Seconds in which our sun appears over that of the game, before that is taken away.
local APPEARS = 1.5
--- The least change of the sky that is painted anew.
local STEP = 0.008
--- A dome that is farther away than the canvas in every direction.
local SHAPE: Dome.Shape = { Radius = 1500, Top = 700, Rim = -200, Bottom = -900, Back = 2000 }

--- Takes the sun and the moon out of the sky of the game.
local function hideSun(scope: Scope.Scope)
	local keep = Keep.new(scope, true)
	local own: Sky? = nil
	local function look()
		local found: Sky? = nil
		for _, child in Lighting:GetChildren() do
			if child:IsA("Sky") and child ~= own then
				keep.Hold(child, "SunAngularSize", 0)
				keep.Hold(child, "MoonAngularSize", 0)
				found = child
			end
		end
		if found and own then
			own:Destroy()
			own = nil
		elseif not found and not own then
			-- A game without one has the sky that a new one has, and its sun can only be changed here.
			own = New(
				scope,
				"Sky",
				{ Name = "KeystoneSky", SunAngularSize = 0, MoonAngularSize = 0, Parent = Lighting }
			)
		end
	end
	look()
	scope:Connect(Lighting.ChildAdded, function(child)
		if child:IsA("Sky") and child ~= own then
			look()
		end
	end)
	scope:Connect(Lighting.ChildRemoved, function(child)
		if child:IsA("Sky") and child ~= own then
			keep.Clear(child)
			look()
		end
	end)
end

local function build(scope: Scope.Scope, params: Play.Params, first: Play.Stage): (Play.Update, BasePart)
	local seconds: number, seed: number = params.Seconds, params.Seed
	local tier = Tiers.All[params.Tier] or Tiers.pick()
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneEclipse",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(first.Eye),
	})
	local light = Daylight.New(scope)
	local grade = Grade(scope)
	local sound = Sound(scope)
	local dome = Dome(scope, base, SHAPE)
	local canvas = Canvas(scope, base)
	local corona = Corona(canvas, tier, seed)
	local glare = canvas.Glow("Glare", GLARE, Look.GLARE)
	local halo = canvas.Glow("Glare", GLARE, Look.GLARE)
	local sun = Disk.newRow(canvas, "Sun", SUN, tier.Edge, { Color = Kit.color(Look.SUN), Brightness = 3 })
	local moon = Disk.newRow(canvas, "Moon", BITE, tier.Edge, { Color = Kit.color(Look.MOON) })
	local diamond = canvas.Glow("Diamond", DIAMOND, Look.DIAMOND)
	local spark = canvas.Glow("Diamond", DIAMOND, Look.DIAMOND)
	local spikes: { { From: Attachment, To: Attachment, Beam: Beam, Way: Vector2 } } = {}
	for index = 1, 3 do
		local angle = (index / 3 + 0.08) * math.pi
		local from, to = canvas.Point(DIAMOND), canvas.Point(DIAMOND)
		spikes[index] = {
			From = from,
			To = to,
			Beam = canvas.Beam("Diamond", from, to, {
				Texture = Kit.GLOW,
				LightEmission = 1,
				Color = Kit.color(Look.DIAMOND),
				Segments = 6,
				Enabled = false,
			}),
			Way = Vector2.new(math.cos(angle), math.sin(angle)),
		}
	end

	local stars = Stars(scope, base, tier.Stars)

	--- The way that the moon goes over the sun, from the upper right or left.
	local angle = math.rad(24 + 18 * (seed % 100) / 100) * if seed % 2 == 0 then 1 else -1
	local side = Vector2.new(math.cos(angle) * if seed % 2 == 0 then 1 else -1, math.abs(math.sin(angle)))
	local _, second, third = Timeline.times(seconds)

	local painted, frame = -1, 0
	local isHidden = false
	return function(stage)
		local t, left = stage.T, stage.Left
		frame += 1
		local there = smooth(0, APPEARS, t)
			* left
			* (1 - smooth(third + Timeline.LEAVES + 2, third + Timeline.LEAVES + 4.5, t))
		local offset = Timeline.offset(seconds, t)
		local covered = Timeline.covered(offset)
		local dark = Timeline.dark(seconds, t) * left
		local bright = 1 - covered

		-- The light. The sun is still far too bright when only little of it is left.
		light({
			Clock = Daylight.ClockTo(params.Clock, Timeline.moved(seconds, t) * left),
			Sun = 1 - left + left * (0.02 + 0.98 * bright ^ 0.75) * (1 - 0.9 * smooth(0.6, 1, dark)),
			Shade = 1 - 0.78 * dark,
			Sky = 1 - 0.93 * dark,
			Fill = Look.NONE:Lerp(Look.FILL, dark),
			-- Thinner as well, or it would be in front of the dark sky.
			Air = { Amount = 0.94 * dark, Color = Look.AIR, Decay = Look.DECAY, Density = 0.1, Haze = 0 },
		})
		local silver = smooth(0.3, 0.95, covered) * left
		grade(
			stage.Camera,
			0,
			0.05 * silver,
			-0.24 * silver,
			Look.WHITE:Lerp(Look.SILVER, silver):Lerp(Look.NIGHT, 0.6 * dark)
		)
		sound(dark)

		local isOn = not EffectRunner.Has("Fullbright")
		dome.Follow(stage.Eye)
		local shown = if isOn then dark else 0
		if math.abs(shown - painted) > STEP or (shown == 0) ~= (painted == 0) then
			painted = shown
			-- Over us it gets dark first.
			dome.Paint(Look.SKY, {
				{ 90, math.min(shown * 1.02, 1) },
				{ 20, math.min(shown * 1.0, 1) },
				{ 8, 0.96 * shown },
				{ 0, 0.9 * shown },
			})
		end

		-- The sun and the moon.
		canvas.Face(stage.Eye, Lighting:GetSunDirection())
		if there > 0.98 and not isHidden then
			isHidden = true
			hideSun(scope)
		end
		local crown = Timeline.corona(seconds, t) * left
		local shine = there * bright ^ 0.5
		glare(0, 0, 7.5, 0.75 * shine)
		halo(0, 0, 3, 1.1 * shine)
		sun(there > 0.02 and covered < 1, side, Disk.round(0, 1), nil)
		local whole = 1.012 + 0.2 * crown
		moon(
			covered > 0 and there > 0.02,
			side,
			Disk.bite(offset, Timeline.MOON, whole),
			Look.MOON:Lerp(Look.BLACK, smooth(0.2, 0.9, math.max(dark, crown)))
		)

		-- Where the last of the sun is seen, and where the first of it will be.
		local isGoing = t < (second + third) / 2
		local edge = if isGoing then -side else side
		local near = if isGoing
			then smooth(second - 0.9, second + 0.2, t) * (1 - smooth(second + 1.5, second + 6, t))
			else smooth(third - 5, third - 0.8, t) * (1 - smooth(third + 0.2, third + 1, t))
		corona(crown, near * left, edge, if stage.Reduced then 0 else t, frame)

		local flare = Timeline.diamond(seconds, t) * left
		diamond(edge.X, edge.Y, 0.35 + 2.6 * flare, 1.5 * flare)
		spark(edge.X, edge.Y, 0.12 + 0.42 * flare, 4 * flare)
		for index, spike in spikes do
			spike.Beam.Enabled = flare > 0.02
			if spike.Beam.Enabled then
				local reach = (if index == 1 then 3.6 else 2.5) * flare
				canvas.Put(spike.From, DIAMOND, edge.X - spike.Way.X * reach, edge.Y - spike.Way.Y * reach)
				canvas.Put(spike.To, DIAMOND, edge.X + spike.Way.X * reach, edge.Y + spike.Way.Y * reach)
				local wide = canvas.Size(DIAMOND, 0.16)
				spike.Beam.Width0, spike.Beam.Width1 = wide, wide
				spike.Beam.Brightness = 1.6 * flare
			end
		end

		stars(stage.Eye, if isOn then smooth(0.6, 0.95, dark) else 0)
	end,
		base
end

return Play({
	Over = function(params)
		return (select(5, Timeline.times(params.Seconds)))
	end,
	Stop = Timeline.STOP,
	Build = build,
})
