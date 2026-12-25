--!strict
--[[
	Plays a meteor shower for this player. The server sends where, when, how strong, and every rock that lands, and does
	what happens to people. What is seen follows from the shared clock and a seed, so everyone sees the same, and whoever
	joins in the middle sees that moment with the craters that are there already.

		Position    Vector3, on the ground in the middle
		At          number, server time at which it begins
		Strength    1 to 5
		Seed        number
		Rocks       list of what lands, see Shared/MeteorTimeline
		Tier        string?, for tests: "low", "medium" or "high"

	  Streaks, Bolide      what burns up in the sky, and fireballs that burst there
	  Flyer, Impact        a rock on its way, and what happens where it lands
	  Crater               what is left there, and stones that fly
	  Giant                the one large rock of the strongest shower
	  Sky, Sound, Tiers    light, embers and shaking; what is heard; how much of it a device draws
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Bolide = require(script.Bolide)
local Crater = require(script.Crater)
local Flashes = require(Client.Effects.Lightning.Flashes)
local Flyer = require(script.Flyer)
local Giant = require(script.Giant)
local Impact = require(script.Impact)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Look)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Streaks = require(script.Streaks)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- Seconds for which the dust of an impact stays, after which its emitters are used again.
local DUST = 8.5
--- Studs that a shake travels per second, and that it is felt from the middle, in radii of the crater.
local WAVE, FELT = 700, 14

type Update = (t: number, camera: Camera) -> ()
type Flight = { Rock: Timeline.Rock, Flyer: Flyer.Flyer, Warning: Warning }
type Warning = { Part: Part, Light: ParticleEmitter, Step: number }
type Shake = { At: number, Place: Vector3, Radius: number }

local function build(scope: Scope.Scope, params: { [string]: any }, began: number): (Update, Part)
	local origin: Vector3, strength: number = params.Position, params.Strength
	local kind = Timeline.KINDS[strength]
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneMeteors",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(origin),
	})
	local direction = Timeline.direction(params.Seed)
	local stage: Stage.Stage = {
		Strength = strength,
		Kind = kind,
		Seed = params.Seed,
		Rocks = params.Rocks,
		Tier = Tiers.All[params.Tier] or Tiers.pick(),
		Reduced = Motion.Reduced:get(),
		Base = base,
		Origin = origin,
		At = params.At,
		-- Across the way that they fly, so that no train hides the next one.
		Wind = (direction:Cross(Vector3.yAxis).Unit + Vector3.new(0, 0.1, 0)) * 7,
		Night = 0,
		Strain = 1,
		Shake = 0,
		Glare = 0,
	}
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	lookAtSky()
	local tier = stage.Tier

	local streaks = Timeline.streaks(strength, params.Seed)
	local updates: { Update } = { Streaks(scope, stage, streaks), Bolide(scope, stage, streaks) }
	Sound.preload(scope, strength)

	-- Rocks and impacts, each with things that are used again.
	local flights: { Flight } = {}
	local flyers: { { Flyer: Flyer.Flyer, From: number } } = {}
	local warnings: { Warning } = {}
	local impacts: { { Impact: Impact.Impact, Update: (dt: number) -> (), Used: number } } = {}
	local craters = if kind.Rocks > 0 then Crater.new(scope, stage) else nil
	local shakes: { Shake } = {}
	local nextRock, nextSound = 1, 1
	local grounds: { [Timeline.Rock]: { Color: Color3, Material: Enum.Material } } = {}
	local giant: ((t: number, camera: Camera) -> ())? = nil
	local giantSound: ((t: number, eye: Vector3) -> ())? = nil

	local function groundOf(rock: Timeline.Rock): (Color3, Enum.Material)
		local found = grounds[rock]
		if not found then
			local color, material = Kit.ground(rock.Place, rock.Normal)
			found = { Color = color, Material = material }
			grounds[rock] = found
		end
		return found.Color, found.Material
	end

	local function takeFlyer(t: number): Flyer.Flyer
		for index, one in flyers do
			if t >= one.From then
				table.remove(flyers, index)
				return one.Flyer
			end
		end
		return Flyer(scope, stage, false)
	end

	local function takeWarning(rock: Timeline.Rock): Warning
		local warning = table.remove(warnings)
		if not warning then
			local part: Part = Kit.part(
				scope,
				"Part",
				{ Name = "Warning", Transparency = 1, Size = Vector3.one, Parent = base }
			)
			warning = {
				Part = part,
				Light = Kit.light(scope, {
					Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
					Color = Look.WARNING,
					Brightness = 2.2,
					Parent = part,
				}),
				Step = -1,
			}
		end
		local taken = warning :: Warning
		taken.Part.CFrame = Kit.upright(rock.Place + rock.Normal * 0.4, rock.Normal)
		taken.Step = -1
		return taken
	end

	local function takeImpact(t: number): Impact.Impact
		local oldest = impacts[1]
		for _, one in impacts do
			if one.Used < oldest.Used then
				oldest = one
			end
		end
		if not oldest or (t - oldest.Used < DUST and #impacts < 12) then
			local impact, update = Impact(scope, stage, #impacts < tier.Lamps)
			oldest = { Impact = impact, Update = update, Used = t }
			table.insert(impacts, oldest)
		end
		oldest.Used = t
		return oldest.Impact
	end

	local function land(rock: Timeline.Rock, t: number, eye: Vector3)
		local radius = Timeline.crater(rock.Size, rock.IsGiant)
		local soil, material = groundOf(rock)
		local frame = Kit.upright(rock.Place, rock.Normal, rock.Seed % 6)
		local all = craters :: any
		all:Add(rock, frame, soil, material, t)
		-- Someone who has just come sees what is left, not what happened before.
		if t - rock.At > 0.4 then
			return
		end
		local distance = (rock.Place - eye).Magnitude
		local isFlash = not Flashes.IsCalm() and Flashes.Claim(params.At + rock.At)
		-- What is too close hides everything, and what is far away is only a few dots.
		local near = math.clamp(distance / (5 * radius), 0.3, 1) * (1 - 0.5 * smooth(400, 1000, distance))
		takeImpact(t).Strike(frame, radius, soil, near, isFlash, rock.IsGiant == true)
		all:Throw(rock, frame, soil, material, t)
		table.insert(shakes, { At = rock.At + distance / WAVE, Place = rock.Place, Radius = radius })
	end

	--- How strongly everything that has landed shakes the camera now.
	local function shakeAt(t: number, eye: Vector3): number
		local much = 0
		for index = #shakes, 1, -1 do
			local shake = shakes[index]
			local since = t - shake.At
			local lasts = 0.35 + 0.035 * shake.Radius
			if since > 6 * lasts then
				table.remove(shakes, index)
			elseif since > 0 then
				local far = (shake.Place - eye).Magnitude / (FELT * shake.Radius)
				much += math.min(0.05 * shake.Radius, 1.4) * math.clamp(1 - far, 0, 1) ^ 1.5 * math.exp(
					-since / lasts
				)
			end
		end
		return much
	end

	for _, rock in stage.Rocks do
		if rock.IsGiant then
			giant = Giant(scope, stage, rock, (groundOf(rock)))
			giantSound = Sound.giant(scope, rock, began)
		end
	end
	for _, streak in streaks do
		if streak.IsBolide and streak.At + streak.Seconds > began then
			scope:Delay(math.max(streak.At - began, 0), function()
				local camera = Workspace.CurrentCamera
				if camera then
					Sound.burst(scope, streak.Seconds, origin + streak.To, camera.CFrame.Position)
				end
			end)
		end
	end
	table.insert(updates, Sky(scope, stage))
	base.Parent = Workspace

	local frame, measured, frames, kept = 0, 0, 0, 1
	local last = os.clock()
	return function(t: number, camera: Camera)
		frame += 1
		if frame % 30 == 1 then
			lookAtSky()
			stage.Strain = kept * if Kit.isCrowded(base) then BESIDE else 1
		end
		stage.Reduced = stage.Reduced or Motion.Reduced:get()
		local now = os.clock()
		local dt = now - last
		last = now
		-- A device that turns out to be too slow gets less of it, once.
		if frame > 10 and kept == 1 then
			measured += dt
			frames += 1
			if measured > MEASURE then
				if measured / frames > SLOW_FRAME then
					kept = STRAINED
				end
				measured, frames = 0, 0
			end
		end
		local eye = camera.CFrame.Position

		local rocks = stage.Rocks
		while rocks[nextSound] and rocks[nextSound].At - t < Timeline.FLIGHT do
			local rock = rocks[nextSound]
			nextSound += 1
			if not rock.IsGiant and rock.At > t then
				Sound.rock(scope, rock, rock.At - t, eye)
			end
		end
		while rocks[nextRock] and rocks[nextRock].At - t < Timeline.FLIGHT do
			local rock = rocks[nextRock]
			nextRock += 1
			if rock.At <= t or rock.IsGiant then
				-- The giant flies on its own.
				if rock.At <= t and t - rock.At < Timeline.COOLS then
					land(rock, t, eye)
				elseif rock.IsGiant then
					table.insert(flights, { Rock = rock, Flyer = nil :: any, Warning = nil :: any })
				end
			else
				local flyer = takeFlyer(t)
				flyer.Start(rock.Size)
				table.insert(flights, { Rock = rock, Flyer = flyer, Warning = takeWarning(rock) })
			end
		end
		for index = #flights, 1, -1 do
			local flight = flights[index]
			local rock, warning = flight.Rock, flight.Warning
			local left = rock.At - t
			if left <= 0 then
				table.remove(flights, index)
				if flight.Flyer then
					table.insert(flyers, { Flyer = flight.Flyer, From = t + flight.Flyer.Land() })
					warning.Light:Clear()
					table.insert(warnings, warning)
				end
				land(rock, t, eye)
			elseif flight.Flyer then
				flight.Flyer.Move(
					rock.Place + Timeline.path(rock, left) + rock.Normal * 0.3 * rock.Size,
					CFrame.Angles(5 * left, 3 * left, 0),
					smooth(Timeline.FLIGHT, Timeline.FLIGHT - 1.4, left),
					left < 0.5
				)
				-- The light on the ground flickers while it grows.
				local close = smooth(Timeline.WARNING, 0, left)
				local step = math.round(24 * close * (0.86 + 0.28 * math.noise(rock.Seed % 811, 6 * t)))
				if step ~= warning.Step and left < Timeline.WARNING then
					if warning.Step < 0 then
						warning.Light:Emit(1)
					end
					warning.Step = step
					local _, reach = Timeline.danger(rock.Size)
					warning.Light.Size = NumberSequence.new(reach * (0.9 + 1.5 * step / 24))
					warning.Light.Transparency = NumberSequence.new(1 - 0.22 - 0.6 * step / 24)
				end
			end
		end
		for _, one in impacts do
			one.Update(dt)
		end
		if craters then
			(craters :: any):Update(t)
		end
		if giant and giantSound then
			giant(t, camera)
			giantSound(t, eye)
		end
		stage.Shake = shakeAt(t, eye) + 0.22 * stage.Glare
		for _, update in updates do
			update(t, camera)
		end
	end,
		base
end

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local over = Timeline.over(params.Strength)
	local update: Update? = nil
	local base: Part? = nil
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		local t = Workspace:GetServerTimeNow() - params.At
		-- The game may have emptied the Workspace, for a new map for example.
		if t > over or (base and base.Parent ~= Workspace) then
			scope:Destroy()
		elseif camera then
			local run = update
			if not run then
				run, base = build(scope, params, t)
				update = run
			end
			(run :: Update)(t, camera)
		end
	end)
	return function()
		scope:Destroy()
	end
end
