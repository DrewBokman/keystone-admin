--!strict
--[[
	A sandstorm, as this player sees it. The server sends where it comes from, and everything follows from the shared clock, so
	everybody sees the wall at the same place. People are moved by the server only, see Server/Sand.

		At          number, server time at which it begins
		Heading, Place, Seconds, Strength, Seed     see Shared/SandstormTimeline
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	  Wall           what comes from the horizon
	  Front          the last stretch of that, through the houses and over us
	  Air            the dust around us, which hides what is far away
	  Drift          what blows past: veils, grains, snakes on the ground, bushes
	  Bend           people lean into the wind
	  Sound          rumble, wind and grit
	  Look, Tiers    colors, and how much a device draws

	The light is Disaster/Daylight, which puts everything back. Lightning only glows in the dust, and asks Lightning/Flashes
	first, so there are never too many flashes together with others.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Air = require("@self/Air")
local Bend = require("@self/Bend")
local Daylight = require("@Client/Effects/Disaster/Daylight")
local Drift = require("@self/Drift")
local EffectRunner = require("@Client/EffectRunner")
local Flashes = require("@Client/Effects/Lightning/Flashes")
local Front = require("@self/Front")
local Grade = require("@Client/Effects/Disaster/Grade")
local Kit = require("@Client/Effects/Disaster/Kit")
local Look = require("@self/Look")
local Play = require("@Client/Effects/Disaster/Play")
local Scope = require("@Client/Core/Scope")
local Sky = require("@Client/Effects/Lightning/Sky")
local Sound = require("@self/Sound")
local Sounds = require("@Client/Sounds")
local Tiers = require("@self/Tiers")
local Timeline = require("@Features/Sandstorm/Shared/SandstormTimeline")
local Turn = require("@Features/Bots/Client/Effects/Horde/Turn")
local Wall = require("@self/Wall")

local smooth = Timeline.smooth

--- What is left of the colors at night, and how much brighter the ground is then than the game has it, or nobody would see
--- their own feet.
local NIGHT, AT_NIGHT = 0.52, 1.6
--- Seconds between two looks at the ground below and the roof above, and studs in which they are looked for.
local LOOKS, DEEP, WALLS = 0.3, 300, 40
--- Studs from the front between which the dust that runs ahead of it gets here.
local AIRY = NumberRange.new(260, 1000)
--- Studs to the front between which the dust around us closes, behind the wall that is all over us then, and at which nothing can
--- be seen of the front any more by whoever looks after it.
local CLOSES, PASSED = NumberRange.new(-30, 110), -330
--- Studs to the front between which sand begins to run over the ground, and how much of it there is at most.
local RUNS, RUNNING = NumberRange.new(150, 800), 0.8
--- Studs from the front between which the first gust begins.
local FRONT = NumberRange.new(-20, 170)
--- Studs from the front at which the sky begins to turn.
local SHADOW = 1300
--- How long a lightning glows in seconds, and how long after it the thunder is heard.
local GLOWS, THUNDER = 0.9, NumberRange.new(0.8, 2.6)
--- Radians that bots lean.
local BOTS_LEAN = 0.24

--- How high the ground is where somebody stands. What isn't there yet on this device is about as high as they are.
local function groundAt(place: Vector3): number
	local rays = RaycastParams.new()
	rays.RespectCanCollide = true
	local hit = Workspace:Raycast(place, Vector3.yAxis * -DEEP, rays)
	return if hit then hit.Position.Y else place.Y - 3
end

local function build(scope: Scope.Scope, params: Play.Params, first: Play.Stage): (Play.Update, BasePart)
	local storm: Timeline.Storm = params :: any
	local seed, heading = storm.Seed, storm.Heading
	local kind = Timeline.KINDS[storm.Strength]
	local tier = Tiers.All[params.Tier] or Tiers.pick()
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneSandstorm",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(first.Eye),
	})
	local light = Daylight.New(scope)
	local grade = Grade(scope)
	local sound = Sound(scope)
	local edge = Air.Edge(tier.Shells, kind.Sight)
	local air = Air.New(scope, base, tier.Shells, storm.Strength, kind.Sight)
	local drift = Drift(scope, base, tier, heading, edge, seed)
	local bend = Bend(scope, tier.Leaning, heading)
	local clears = Timeline.times(storm.Seconds)
	local ground = groundAt(storm.Place)
	-- Someone who comes in the middle has nothing of the wall.
	local wall: Wall.Wall? = if Timeline.distance(storm, first.Eye, first.T) > CLOSES.Min
		then Wall(scope, base, tier, heading, kind.Height, ground, edge, seed)
		else nil
	local front: Front.Front? = if wall
		then Front(scope, base, tier.Shells < 3, storm.Strength, kind.Height, seed)
		else nil
	scope:Add(function()
		Turn.Lean = 0
	end)

	local rays = RaycastParams.new()
	rays.RespectCanCollide = true
	rays.FilterType = Enum.RaycastFilterType.Exclude
	local looked, height, isInside, isSheltered = -math.huge, 10, false, false
	local shelter = 0
	local function lookAround(eye: Vector3)
		rays.FilterDescendantsInstances = { (Players.LocalPlayer :: Player).Character :: any }
		local below = Workspace:Raycast(eye, Vector3.yAxis * -DEEP, rays)
		height = if below then math.max(below.Distance, 1) else DEEP
		isInside = Sky.isIndoors()
		isSheltered = isInside and Workspace:Raycast(eye, -heading * WALLS, rays) ~= nil
	end

	local random = Random.new(seed)
	local nextFlash = Timeline.ARRIVES * 0.3
	local flash: { At: number, X: number, Y: number }? = nil
	--- How bright a lightning is now. There is no new one in a storm that clears up. Two swells that melt into each other are one rise of light.
	local function glowing(t: number, distance: number, left: number): number
		local pause = kind.Lightning
		if pause and t >= nextFlash then
			nextFlash = t + random:NextNumber(pause.Min, pause.Max)
			local at = params.At + t
			if
				t < clears
				and left == 1
				and distance < 1300
				and not Flashes.IsCalm(1)
				and not Flashes.IsTaken(at)
				and Flashes.Claim(at)
			then
				flash = { At = t, X = random:NextNumber(-0.8, 0.8), Y = random:NextNumber(0.35, 0.8) }
				Sounds.Play(
					"Thunder",
					{ Volume = 0.35, Muffle = 0.6, Delay = random:NextNumber(THUNDER.Min, THUNDER.Max) }
				)
			end
		end
		local now = flash
		if not now then
			return 0
		end
		local since = t - now.At
		if since > GLOWS then
			flash = nil
			return 0
		end
		return smooth(0, 0.07, since) * (1 - smooth(0.12, GLOWS, since))
	end

	return function(stage)
		local t, left, eye = stage.T, stage.Left, stage.Eye
		if t - looked > LOOKS then
			looked = t
			lookAround(eye)
		end
		shelter += math.clamp((if isSheltered then 1 else 0) - shelter, -2 * stage.Delta, 2 * stage.Delta)
		local distance = Timeline.distance(storm, eye, t)
		local density = Timeline.density(storm, eye, t) * left
		-- The front is a gust of its own, the hardest one, and the first dust runs ahead of it.
		local hit = smooth(FRONT.Max, FRONT.Min, distance) * smooth(-900, -400, distance) * left
		local gust = math.max(Timeline.gust(seed, t), hit)
		local dusty = math.max(density, 0.85 * hit)
		local sun = Lighting:GetSunDirection()
		local day = NIGHT + (1 - NIGHT) * smooth(-0.12, 0.25, sun.Y)
		local isOn = not EffectRunner.Has("Fullbright")
		-- Before it is there the light gets yellow, and afterwards golden dust stays in the air.
		local coming = smooth(SHADOW, 0, distance) * (1 - smooth(clears, clears + Timeline.CLEARS, t)) * left
		local gold = smooth(clears, clears + 0.3 * Timeline.CLEARS, t)
			* (1 - smooth(clears + 0.55 * Timeline.CLEARS, clears + Timeline.CLEARS, t))
			* left

		local flicker = if isOn then glowing(t, distance, left) else 0
		local dust = Look.DUST[storm.Strength]
		local thick = math.max(density, coming, 0.55 * gold)
		light({
			Sun = 1 - math.max(density * (0.62 + 0.38 * kind.Gloom), 0.3 * coming),
			Shade = 1 - density * (0.35 + 0.4 * kind.Gloom),
			Sky = 1 - 0.8 * density,
			Fill = Look.NONE:Lerp(
				Kit.scale(Look.FILL, day + AT_NIGHT * (1 - day)),
				density * (1 - 0.5 * kind.Gloom)
			),
			-- Or the haze of the game would hide the wall.
			Clear = 0.9 * smooth(0, 4, t) * smooth(PASSED, 60, distance) * left,
			Air = {
				Amount = thick,
				Color = Kit.scale(
					dust:Lerp(Look.GOLD, math.max(gold, coming - density)),
					day * (1 - 0.25 * coming)
				),
				Density = if density > 0 then 0.1 + 0.45 * density else nil,
				Haze = 3 * density,
				Sight = if density > 0.5 then 2.2 * kind.Sight else 1500,
			},
		})
		grade(
			stage.Camera,
			0,
			-0.04 * density,
			-0.5 * math.max(dusty, 0.6 * coming) + 0.08 * gold,
			Look.WHITE:Lerp(Look.TINT, math.max(dusty, 0.5 * coming, 0.8 * gold))
		)
		sound(distance, density, gust, left, isInside)

		if wall then
			local back = math.clamp(-sun:Dot(heading), 0, 1) * day
			wall.Update(eye, distance, t, back, left, stage.Strain, stage.Reduced)
			local now = flash
			wall.Glow(if now then now.X else 0, if now then now.Y else 0, 2.2 * flicker * (1 - density))
			-- From then on it is behind the dust around us.
			if distance < CLOSES.Min then
				wall.Destroy()
				wall = nil
			end
		end
		if front then
			local spot = eye - heading * distance
			front.Update(
				CFrame.lookAlong(Vector3.new(spot.X, ground, spot.Z), heading),
				distance,
				day,
				if isOn then left else 0
			)
			if distance < PASSED then
				front.Destroy()
				front = nil
			end
		end
		air({
			Eye = eye,
			Height = height,
			Density = if isOn then dusty else 0,
			Far = if isOn
				then math.max(
					density,
					left * smooth(CLOSES.Max, CLOSES.Min, distance) * smooth(-400, -250, distance)
				)
				else 0,
			Ahead = if isOn
				then left * smooth(AIRY.Max, AIRY.Min, distance) * smooth(-400, -250, distance)
				else 0,
			Gust = gust,
			Gold = gold,
			Day = day * (1 - 0.35 * kind.Gloom * density),
			Flash = 0.5 * flicker,
			IsInside = isSheltered,
		})
		drift({
			Eye = eye,
			Look = stage.Camera.CFrame.LookVector,
			Height = height,
			Amount = if isOn then dusty * (1 - shelter) else 0,
			Ground = if isOn
				then (1 - shelter) * math.max(
					dusty,
					RUNNING * left * smooth(RUNS.Max, RUNS.Min, distance) * smooth(-400, -250, distance)
				)
				else 0,
			Gust = gust,
			Day = day * (1 - 0.45 * kind.Gloom),
			T = t,
			Delta = stage.Delta,
			Reduced = stage.Reduced,
			Strain = stage.Strain,
		})
		local power = if stage.Reduced then 0.5 * density else density * (0.55 + 0.45 * gust)
		bend(power)
		Turn.Lean = math.round(BOTS_LEAN * power * 40) / 40
	end,
		base
end

return Play({
	Over = function(params)
		return (select(2, Timeline.times(params.Seconds)))
	end,
	Stop = Timeline.STOP,
	Build = build,
})
