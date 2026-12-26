--!strict
--[[
	What everybody sees, hears and feels in the moments of an act: steps, landings, blows, rocks on their way, the roar, and how it
	bursts in the end. Each act has a list of moments, by the same numbers as on the server, and each is played once.
	Somebody who joins in the middle doesn't get those that are over.

	Bright things are only ever as many as Lightning/Flashes lets through, together with all other shows.
]]

local Client = script.Parent.Parent.Parent
local Cracks = require(script.Parent.Cracks)
local Dust = require(script.Parent.Dust)
local Flashes = require(Client.Effects.Lightning.Flashes)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local MeteorCrater = require(Client.Effects.Meteors.Crater)
local MeteorImpact = require(Client.Effects.Meteors.Impact)
local MeteorStage = require(Client.Effects.Meteors.Stage)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BossTimeline)

type Moment = { At: number, Run: () -> () }
--- EndsAt is after how many seconds something else began.
type Playing = { Act: Timeline.Act, Moments: { Moment }, Next: number, Step: number, EndsAt: number? }
type Rock = {
	Act: Timeline.Act,
	Index: number,
	To: Vector3,
	From: Vector3?,
	Part: BasePart,
	Scope: Scope.Scope,
	Spin: Vector3,
	Fire: ParticleEmitter,
	Smoke: ParticleEmitter,
}

--- Seconds after which a moment isn't played any more.
local LATE = 0.35
--- Studs across of a rock, and how large its crater is, for the usual size.
local ROCK, CRATER = 6.2, 2.6
--- Rises of the light per second belong to all shows together. Seconds between two that this one asks for.
local FLASHES = 0.5
--- Seconds that it takes the last pieces of confetti to come down.
local FALLS = 5

return function(scope: Scope.Scope, stage: Stage.Stage): (() -> (), (act: Timeline.Act) -> ())
	local size, tier = stage.Size, stage.Tier
	local puff = Dust(scope, stage)
	local tear, updateTears = Cracks(scope, stage)
	local playing: { Playing } = {}
	local rocks: { Rock } = {}
	local random = Random.new(stage.Seed + 3)
	local flashedAt = -math.huge

	--- What craters and impacts of the meteor shower need to know.
	local shower: MeteorStage.Stage = {
		Strength = 1,
		Kind = nil :: any,
		Seed = stage.Seed,
		Rocks = {},
		Tier = tier.Meteors,
		Reduced = stage.Reduced,
		Base = stage.Base,
		Origin = stage.Origin,
		At = 0,
		Wind = stage.Wind,
		Night = 0,
		Strain = 1,
		Room = 1,
		Left = 1,
		Glare = 0,
	}
	local craters = MeteorCrater.new(scope, shower)
	local impacts: { { Impact: MeteorImpact.Impact, Update: (dt: number) -> () } } = {}
	for index = 1, 3 do
		local impact, update = MeteorImpact(scope, shower, index <= 2 and tier.Lamps)
		impacts[index] = { Impact = impact, Update = update }
	end
	local nextImpact = 0

	--- Whether something may get bright now.
	local function mayFlash(): boolean
		if stage.Now - flashedAt < FLASHES or Flashes.IsCalm() or not Flashes.Claim(stage.Now) then
			return false
		end
		flashedAt = stage.Now
		return true
	end

	--- Breaks the ground, with stones that fly and a hole that glows for a while. Radius is that of the hole.
	local function crack(place: Vector3, radius: number, isRough: boolean, isFire: boolean)
		local soil, material = Kit.ground(place, Vector3.yAxis)
		local frame = Kit.upright(place, Vector3.yAxis)
		local rock = {
			Size = math.max((radius - 1.3) / 1.75, 0.4),
			Seed = random:NextInteger(1, 1e6),
			At = stage.Now,
			IsGiant = false,
			IsRough = isRough,
			Place = place,
		} :: any
		craters:Add(rock, frame, soil, material, stage.Now)
		craters:Throw(rock, frame, soil, material, stage.Now)
		if isFire then
			nextImpact = nextImpact % #impacts + 1
			impacts[nextImpact].Impact.Strike(frame, radius, soil, 0.8, mayFlash(), false)
		end
	end

	------------------------------------------------------------------------------- the roar
	local mouth: Attachment = New(scope, "Attachment", { Name = "Mouth", Parent = stage.Base })
	local voice = Kit.emitter(scope, {
		Name = "Voice",
		Texture = Kit.RING,
		LightEmission = 0.4,
		LightInfluence = 0,
		Lifetime = NumberRange.new(0.75),
		Speed = NumberRange.new(16 * size),
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		EmissionDirection = Enum.NormalId.Front,
		Size = Kit.numbers({ 0, 3, 1, 34 }, size),
		Color = Kit.color(Look.VOICE),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.32, 0.5, 0.16, 1, 0 }),
		Parent = mouth,
	})
	--- It is heard in most of the experience, and is a groan that is far too low.
	local function roar(volume: number)
		Sounds.Play(
			"ZombieGroan",
			{ Volume = 3 * volume, Speed = 0.42, Place = stage.Eyes, Near = 120, Far = 900 }
		)
		Sounds.Play(
			"VolcanoRoar",
			{ Volume = 0.8 * volume, Speed = 0.8, Place = stage.Eyes, Near = 90, Far = 700 }
		)
	end
	local voiceUntil, voiceAt = 0, 0

	--- What lay on it runs down from its shoulders, and not from its head, since its face has to be seen.
	local shoulders: Attachment = New(scope, "Attachment", { Name = "Shoulders", Parent = stage.Base })
	local dirt = Kit.emitter(scope, {
		Name = "Dirt",
		Texture = Kit.SMOKE,
		Lifetime = NumberRange.new(0.9, 1.7),
		Speed = NumberRange.new(1, 5 * size),
		SpreadAngle = Vector2.new(180, 180),
		RotSpeed = NumberRange.new(-60, 60),
		Acceleration = Vector3.new(0, -24, 0),
		Drag = 0.6,
		LightInfluence = 0.75,
		ZOffset = 1.5 * size,
		Size = Kit.numbers({ 0, 1, 0.3, 2.2, 1, 3.6 }, size, 0.35),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.62, 0.5, 0.42, 1, 0 }),
		Parent = shoulders,
	})
	--- Much is from 0 to 1.
	local function shed(much: number)
		local soil = Kit.ground(stage.Stand.Position, Vector3.yAxis)
		dirt.Color = Kit.color(soil:Lerp(Look.DUST, 0.45))
		for _, name in { "LeftUpperArm", "RightUpperArm" } do
			local place = stage.Places[name]
			if place then
				shoulders.Position = (stage.Stand * place).Position
					+ Vector3.new(0, 1.6 * size, 0)
					- stage.Base.Position
				dirt:Emit(math.max(1, math.round(tier.Step * much * stage.Strain)))
			end
		end
	end

	------------------------------------------------------------------------------- how it bursts
	local burstAt: Attachment = New(scope, "Attachment", { Name = "Burst", Parent = stage.Base })
	local light = Kit.emitter(scope, {
		Name = "Light",
		LightEmission = 1,
		LightInfluence = 0,
		Texture = Kit.GLOW,
		Lifetime = NumberRange.new(0.9),
		Speed = NumberRange.new(0),
		Color = Kit.color(Look.LIGHT),
		Size = Kit.numbers({ 0, 20, 0.3, 64, 1, 80 }, size),
		ZOffset = 6 * size,
		Transparency = Kit.fade({ 0, 0.75, 0.3, 0.6, 1, 0 }),
		Parent = burstAt,
	})
	--- Light that comes out of its cracks before that.
	local rays = Kit.emitter(scope, {
		Name = "Rays",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 2,
		Lifetime = NumberRange.new(0.5, 1.1),
		Speed = NumberRange.new(14 * size, 30 * size),
		SpreadAngle = Vector2.new(180, 180),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0),
		Size = Kit.numbers({ 0, 5, 1, 13 }, size, 0.3),
		Squash = Kit.numbers({ 0, -1.9, 1, -2.2 }),
		Color = Kit.color(Look.LIGHT),
		Transparency = Kit.fade({ 0, 0, 0.2, 0.6, 1, 0 }),
		Parent = burstAt,
	})
	local confetti: { ParticleEmitter } = {}
	for _, color in Look.CONFETTI do
		table.insert(
			confetti,
			Kit.emitter(scope, {
				Name = "Confetti",
				Texture = "",
				LightInfluence = 0.25,
				Lifetime = NumberRange.new(2.6, FALLS),
				Speed = NumberRange.new(10 * size, 72 * size),
				SpreadAngle = Vector2.new(66, 66),
				RotSpeed = NumberRange.new(-320, 320),
				Drag = 1.5,
				Acceleration = Vector3.new(0, -13, 0),
				Size = NumberSequence.new(1.7 * size, 0.4 * size),
				Squash = NumberSequence.new(0.4, 0.4),
				Color = Kit.color(color),
				Transparency = Kit.fade({ 0, 1, 0.85, 1, 1, 0 }),
				Parent = burstAt,
			})
		)
	end

	------------------------------------------------------------------------------- the moments
	local function hit(name: string, place: Vector3, strength: number?)
		Shake.Hit(name, { Place = place, Strength = strength, Owner = scope })
	end
	local function ahead(act: Timeline.Act, studs: number): Vector3
		return act.Place + Timeline.Look(act.Yaw) * studs * size
	end

	--- What happens in an act, in the order of time.
	local function momentsOf(act: Timeline.Act): { Moment }
		local list: { Moment } = {}
		local function add(at: number, run: () -> ())
			table.insert(list, { At = at, Run = run })
		end
		local hits, kind, spots = Timeline.HitAt(act), act.Kind, act.Spots
		local off = act.Off
		local function shout(at: number, seconds: number, volume: number)
			add(at, function()
				roar(volume)
				voiceUntil = stage.Now + seconds
				hit("BossRoar", stage.Stand.Position)
				shed(1)
				-- The ground answers.
				puff(stage.Stand.Position, 13 * size, 0.55 * volume)
			end)
		end
		local function land(at: number, place: Vector3, radius: number)
			add(at, function()
				puff(place, radius, 1)
				crack(place, radius * 0.62, false, false)
				tear(place, radius * 2.7)
				hit("BossLands", place)
				Sounds.Play("MeteorHitBig", { Place = place, Travels = true, Speed = 0.72 })
				Sounds.Play("MeteorRubble", { Place = place, Delay = 0.5, Volume = 0.8 })
			end)
			-- What it threw up hangs in the air for a while.
			add(at + 0.3, function()
				puff(place, radius * 1.3, 0.7)
				shed(0.6)
			end)
		end
		if off then
			-- Its end came in the middle of a leap.
			land(Timeline.COMES_DOWN, act.Place, 14 * size)
		end
		if kind == "drop" then
			add(0, function()
				Sounds.Play(
					"MeteorRush",
					{ Place = act.Place, Delay = Timeline.LANDS - 1.4, Speed = 0.7, Far = 700 }
				)
			end)
			land(Timeline.LANDS, act.Place, 16 * size)
			shout(Timeline.LANDS + 1.3, 1.4, 1)
		elseif kind == "climb" then
			add(0.1, function()
				Sounds.Play("QuakeTear", { Place = act.Place, Near = 60, Far = 600 })
				hit("BossStep", act.Place, 1)
				puff(act.Place, 8 * size, 0.5)
			end)
			land(Timeline.BREAKS_OUT + 0.6, act.Place, 14 * size)
			for index = 1, 3 do
				add(Timeline.BREAKS_OUT + 0.6 + index * 0.55, function()
					puff(act.Place + stage.Stand.RightVector * (index % 2 * 2 - 1) * 6 * size, 6 * size, 0.6)
					hit("BossStep", act.Place, 0.8)
				end)
			end
			shout(Timeline.LANDS + 1.3, 1.4, 1)
		elseif kind == "leap" and spots then
			add(1 / act.Pace, function()
				puff(act.Place, 9 * size, 0.6)
				hit("BossStep", act.Place)
				Sounds.Play("AvalancheGust", { Place = act.Place, Speed = 0.8, Near = 50, Far = 400 })
			end)
			land(hits, spots[1], 15 * size)
		elseif kind == "stomp" then
			local foot = Timeline.Marks(act, size)[1].Place
			add(hits, function()
				puff(foot, 11 * size, 1)
				crack(foot, 6 * size, true, false)
				tear(foot, 24 * size)
				shed(0.4)
				hit("BossSlam", foot)
				Sounds.Play("MeteorHitBig", { Place = foot, Travels = true, Speed = 0.9 })
			end)
		elseif kind == "sweep" then
			add(hits - 0.15, function()
				Sounds.Play(
					"AvalancheGust",
					{ Place = act.Place, Speed = 1.1, Volume = 1.2, Near = 40, Far = 300 }
				)
			end)
			add(hits + 0.2, function()
				puff(ahead(act, 20), 12 * size, 0.5)
				hit("BossStep", ahead(act, 14))
			end)
		elseif kind == "slam" then
			for index, mark in Timeline.Marks(act, size) do
				add(mark.Hits, function()
					puff(mark.Place, 9 * size, if index == 1 then 1 else 0.6)
					crack(mark.Place, 6.5 * size, false, false)
					hit("BossSlam", mark.Place)
					Sounds.Play(
						"MeteorHitBig",
						{ Place = mark.Place, Travels = true, Speed = 0.8 + 0.06 * index }
					)
				end)
			end
		elseif kind == "throw" and spots then
			add(0.95 / act.Pace, function()
				puff(ahead(act, 9), 7 * size, 0.6)
				Sounds.Play(
					"QuakeTear",
					{ Place = act.Place, Speed = 1.2, Volume = 0.7, Near = 40, Far = 300 }
				)
				hit("BossStep", act.Place, 0.7)
			end)
			for index, spot in spots do
				add(Timeline.RockLands(act, index), function()
					crack(spot, CRATER * size + 1.3, false, true)
					puff(spot, 7 * size, 0.7)
					hit("Meteor", spot, 0.8)
					Sounds.Play("MeteorHit", { Place = spot, Travels = true })
				end)
			end
		elseif kind == "charge" then
			add(0.2, function()
				Sounds.Play(
					"ZombieGroan",
					{ Volume = 2, Speed = 0.5, Place = stage.Eyes, Near = 90, Far = 600 }
				)
			end)
			for index = 1, 3 do
				add((0.25 + 0.36 * index) / act.Pace, function()
					-- It paws the ground.
					puff(act.Place - Timeline.Look(act.Yaw) * 5 * size, 5 * size, 0.4)
				end)
			end
		elseif kind == "beam" then
			add(0.15, function()
				Sounds.Play(
					"HoleOpens",
					{ Place = stage.Eyes, Speed = 1.5, Volume = 0.7, Near = 80, Far = 500 }
				)
			end)
		elseif kind == "call" then
			shout(0.6 / act.Pace, 1, 0.8)
		elseif kind == "roar" then
			shout(0.75 / act.Pace, 1.7, 1)
			add(0.95 / act.Pace, function()
				puff(act.Place, 24 * size, 0.8)
			end)
		elseif kind == "stagger" then
			add(0, function()
				Sounds.Play(
					"IceBreaks",
					{ Place = stage.WeakPlace, Speed = 0.7, Volume = 1.3, Near = 80, Far = 400 }
				)
				Sounds.Play(
					"ZombieGroan",
					{ Volume = 1.8, Speed = 0.6, Place = stage.Eyes, Near = 90, Far = 600 }
				)
			end)
			add(1.1 / act.Pace, function()
				puff(ahead(act, 3), 8 * size, 0.6)
				hit("BossSlam", act.Place, 0.7)
				Sounds.Play("QuakeThud", { Place = act.Place, Speed = 0.8 })
			end)
		elseif kind == "fall" then
			add(0, function()
				Sounds.Play(
					"ZombieGroan",
					{ Volume = 2.6, Speed = 0.32, Place = stage.Eyes, Near = 120, Far = 900 }
				)
			end)
			for index = 1, 6 do
				add(0.8 + index * 0.62, function()
					Sounds.Play(
						"IceCracks",
						{ Place = stage.Stand.Position, Speed = 0.8 + 0.05 * index, Near = 70, Far = 400 }
					)
				end)
			end
			-- Onto its knees, and onto its face.
			add(3.1, function()
				puff(ahead(act, 2), 9 * size, 0.8)
				hit("BossSlam", act.Place, 0.8)
				Sounds.Play("MeteorHit", { Place = act.Place, Speed = 0.7 })
			end)
			add(Timeline.FALLS, function()
				puff(ahead(act, 15), 20 * size, 1)
				hit("BossLands", ahead(act, 12))
				Sounds.Play("MeteorHitBig", { Place = ahead(act, 12), Speed = 0.62, Near = 90, Far = 900 })
			end)
			add(Timeline.BURSTS, function()
				local middle = ahead(act, 14) + Vector3.new(0, 4 * size, 0)
				burstAt.Position = middle - stage.Base.Position
				if mayFlash() then
					light:Emit(1)
				end
				for _, one in confetti do
					one:Emit(math.ceil(tier.Confetti / #confetti * stage.Strain))
				end
				puff(ahead(act, 14), 14 * size, 0.6)
				hit("BossStep", middle)
				Sounds.Play("Confetti", { Place = middle, Volume = 1.6, Near = 120, Far = 900 })
				Sounds.Play("FireworkBreakBig", { Place = middle, Near = 120, Far = 900 })
			end)
		elseif kind == "leave" then
			add(Timeline.LEAVES, function()
				puff(act.Place, 18 * size, 1)
				crack(act.Place, 8 * size, true, false)
				hit("BossLands", act.Place, 0.8)
				Sounds.Play(
					"AvalancheGust",
					{ Place = act.Place, Speed = 0.7, Volume = 1.3, Near = 80, Far = 600 }
				)
				Sounds.Play("MeteorHitBig", { Place = act.Place, Speed = 0.8 })
			end)
		end
		table.sort(list, function(a: Moment, b: Moment)
			return a.At < b.At
		end)
		return list
	end

	------------------------------------------------------------------------------- rocks on their way
	local function hurl(act: Timeline.Act)
		for index, spot in act.Spots or {} do
			if stage.Now - act.At > Timeline.RockLands(act, index) then
				continue
			end
			local own = scope:Child()
			local across = ROCK * size * random:NextNumber(0.85, 1.15)
			local soil = Kit.ground(act.Place, Vector3.yAxis)
			local part: BasePart = Kit.part(own, "Part", {
				Name = "Rock",
				Material = Enum.Material.Slate,
				Color = Kit.scale(soil:Lerp(Look.EARTH, 0.4), 0.7),
				Size = Vector3.new(across, across * 0.8, across * 0.9),
				CastShadow = tier.Shadow,
				Transparency = 1,
				Parent = stage.Base,
			})
			local middle = New(own, "Attachment", { Parent = part })
			table.insert(rocks, {
				Act = act,
				Index = index,
				To = spot,
				From = nil,
				Part = part,
				Scope = own,
				Spin = random:NextUnitVector() * random:NextNumber(3, 6),
				Fire = Kit.emitter(own, {
					Name = "Fire",
					Texture = Kit.FIRE,
					LightEmission = 0.7,
					LightInfluence = 0,
					Brightness = 2,
					Lifetime = NumberRange.new(0.3, 0.55),
					SpreadAngle = Vector2.new(180, 180),
					Speed = NumberRange.new(2, 5),
					Size = Kit.numbers({ 0, 1.1, 1, 0.3 }, across, 0.25),
					Transparency = Kit.fade({ 0, 0, 0.1, 0.8, 1, 0 }),
					Enabled = false,
					Parent = middle,
				}),
				Smoke = Kit.emitter(own, {
					Name = "Smoke",
					Texture = Kit.SMOKE,
					Lifetime = NumberRange.new(0.8, 1.5),
					SpreadAngle = Vector2.new(180, 180),
					Speed = NumberRange.new(1, 4),
					Size = Kit.numbers({ 0, 0.8, 1, 1.8 }, across, 0.25),
					Color = Kit.color(Look.EARTH),
					Transparency = Kit.fade({ 0, 0, 0.1, 0.45, 1, 0 }),
					Enabled = false,
					Parent = middle,
				}),
			})
		end
	end

	local function moveRocks()
		for place = #rocks, 1, -1 do
			local rock = rocks[place]
			local act = rock.Act
			local t = stage.Now - act.At
			local lands, flies = Timeline.RockLands(act, rock.Index), Timeline.RockFlies(rock.Index)
			local leaves = lands - flies
			if t > lands or stage.IsOver then
				rock.Part.Transparency = 1
				rock.Fire.Enabled, rock.Smoke.Enabled = false, false
				-- What it has left in the air fades by itself.
				if t > lands + 1.6 or stage.IsOver then
					rock.Scope:Destroy()
					table.remove(rocks, place)
				end
				continue
			end
			local spin = CFrame.fromAxisAngle(rock.Spin.Unit, rock.Spin.Magnitude * t)
			if t < leaves then
				-- They come out of the ground into its hands, one on the other.
				local held = Timeline.Smooth((t * act.Pace - 0.8) / 0.35)
				local hands = (stage.Hands[1] + stage.Hands[2]) / 2
				local heap = Vector3.new(
					math.cos(rock.Index * 2.4),
					0.45 * rock.Index,
					math.sin(rock.Index * 2.4)
				) * 1.6 * size
				rock.From = hands + heap
				rock.Part.CFrame = CFrame.new(rock.From :: Vector3) * spin.Rotation
				rock.Part.Transparency = 1 - held
				continue
			end
			local share = math.clamp((t - leaves) / flies, 0, 1)
			rock.Part.Transparency = 0
			rock.Part.CFrame = CFrame.new(Timeline.Rock(rock.From or stage.Eyes, rock.To, share))
				* spin.Rotation
			rock.Fire.Rate, rock.Smoke.Rate = 34 * stage.Strain, 16 * stage.Strain
			rock.Fire.Enabled, rock.Smoke.Enabled = true, true
		end
	end

	------------------------------------------------------------------------------- its feet
	local function walk(one: Playing, t: number)
		local act = one.Act
		if act.Kind ~= "walk" and act.Kind ~= "charge" then
			return
		end
		local steps = math.floor(Timeline.Steps(act, t) + 0.5)
		if steps <= one.Step then
			return
		end
		one.Step = steps
		if t > Timeline.Length(act) + LATE then
			return
		end
		-- Whichever foot is lower has just come down.
		local left, right = stage.Places.LeftFoot, stage.Places.RightFoot
		local lower = if left.Position.Y < right.Position.Y then left else right
		local foot = (stage.Stand * lower).Position
		foot = Vector3.new(foot.X, stage.Stand.Position.Y, foot.Z)
		local isRunning = act.Kind == "charge"
		puff(foot, (if isRunning then 8 else 5.5) * size, if isRunning then 0.5 else 0.3)
		hit("BossStep", foot, if isRunning then 1 else 0.7)
		Sounds.Play(
			"QuakeThud",
			{ Place = foot, Speed = if isRunning then 0.95 else 0.8, Near = 50, Far = 420 }
		)
	end

	return function()
		shower.Night, shower.Strain, shower.Room = stage.Night, stage.Strain, stage.Strain
		for index = #playing, 1, -1 do
			local one = playing[index]
			local t = stage.Now - one.Act.At
			while one.Moments[one.Next] and t >= one.Moments[one.Next].At do
				local moment = one.Moments[one.Next]
				one.Next += 1
				if t - moment.At < LATE then
					moment.Run()
				end
			end
			if one.Act == stage.Act then
				walk(one, t)
			elseif
				not one.Moments[one.Next]
				or one.Act.Kind ~= "throw" and one.Act.Kind ~= "slam"
				or one.EndsAt and not Timeline.GoesOn(one.Act, one.EndsAt)
			then
				-- What it was kept from doing doesn't happen, but rocks that fly come down.
				table.remove(playing, index)
			end
		end
		moveRocks()
		if stage.Now < voiceUntil and stage.Now - voiceAt > 0.16 and not stage.Reduced then
			voiceAt = stage.Now
			mouth.CFrame = CFrame.lookAlong(
				stage.Eyes - stage.Base.Position - Vector3.new(0, 1.5 * size, 0),
				(stage.Stand.LookVector + Vector3.new(0, 0.12, 0)).Unit
			)
			voice:Emit(1)
		end
		local act = stage.Act
		local t = stage.Now - act.At
		if act.Kind == "fall" and t > 1 and t < Timeline.BURSTS then
			local torso = stage.Places.UpperTorso
			burstAt.Position = (stage.Stand * torso).Position - stage.Base.Position
			rays.Rate = tier.Sparks * 2 * Timeline.Smooth((t - 1) / 5) * stage.Strain
			rays.Enabled = true
		else
			rays.Enabled = false
		end
		craters:Update(stage.Now)
		updateTears()
		for _, one in impacts do
			one.Update(stage.Delta)
		end
	end, function(act)
		for _, one in playing do
			one.EndsAt = one.EndsAt or act.At - one.Act.At
		end
		for index = #rocks, 1, -1 do
			local rock = rocks[index]
			if not Timeline.GoesOn(rock.Act, act.At - rock.Act.At) then
				-- It hasn't thrown them, so they crumble in its hands.
				if rock.Part.Transparency < 0.5 then
					puff(rock.Part.Position, 4 * size, 0.3)
				end
				rock.Scope:Destroy()
				table.remove(rocks, index)
			end
		end
		table.insert(playing, { Act = act, Moments = momentsOf(act), Next = 1, Step = 0 })
		if act.Kind == "throw" then
			hurl(act)
		end
	end
end
