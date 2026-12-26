--!strict
--[[
	The sand that blows past the camera: gusts, which are denser and darker than the air and come through it like clouds, thin
	veils, streaks and single grains, snakes that run along the ground, and now and then a dry bush that rolls by. All of that is
	out in the wind. In a room there is none.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Tiers = require(script.Parent.Tiers)

--- Studs from the camera into the wind at which veils and grains come into being, and how fast they fly.
local BEFORE, FLIES = 46, NumberRange.new(52, 76)
--- Gusts: how far from the camera they come by, as a part of the way to the last shell of Air, how large they are, as a part of
--- that, how fast they are, and for how long.
local PASSES, GUST, RUNS, STAYS = 0.6, 0.27, NumberRange.new(38, 66), NumberRange.new(1.8, 2.8)
--- Streaks: how far away they fly by.
local STREAK = 26
--- Bushes: studs across, how fast they roll, how far away they start and end, how high they jump, and seconds between two.
local BUSH, ROLLS, WAY, JUMP, PAUSE = 2.6, 26, 90, 2.2, NumberRange.new(3, 8)

export type State = {
	Eye: Vector3,
	--- Where the camera looks.
	Look: Vector3,
	Height: number,
	--- From 0 to 1: how much of it there is where the camera is.
	Amount: number,
	--- The same for the sand that runs over the ground, which comes sooner.
	Ground: number,
	Gust: number,
	Day: number,
	T: number,
	Delta: number,
	Reduced: boolean,
	Strain: number,
}

return function(
	scope: Scope.Scope,
	parent: Instance,
	tier: Tiers.Tier,
	heading: Vector3,
	edge: number,
	seed: number
): (state: State) -> ()
	local random = Random.new(seed)
	local side = heading:Cross(Vector3.yAxis)
	local function newBox(name: string, size: Vector3): Part
		return Kit.part(scope, "Part", { Name = name, Transparency = 1, Size = size, Parent = parent })
	end
	local air = newBox("Air", Vector3.new(74, 26, 26))
	local floor = newBox("Floor", Vector3.new(96, 0.4, 70))
	local function newSand(box: Part, properties: { [string]: any }): ParticleEmitter
		return New(scope, "ParticleEmitter", {
			LightInfluence = 0,
			LightEmission = 0,
			EmissionDirection = Enum.NormalId.Front,
			Speed = FLIES,
			SpreadAngle = Vector2.new(4, 3),
			Rotation = NumberRange.new(0, 360),
			Rate = 0,
			Parent = box,
		}, nil, properties)
	end
	local gustAt = PASSES * edge
	local ahead = newBox("Gusts", Vector3.new(1.7 * gustAt, 0.62 * gustAt, 0.9 * gustAt))
	--- Dark ones and light ones, so one sees that the air moves.
	local gusts: { { Sand: ParticleEmitter, Share: number, Tone: number } } = {}
	for index, one in { { Share = 0.6, Tone = 0.1 }, { Share = 0.4, Tone = 0.8 } } do
		gusts[index] = {
			Share = one.Share,
			Tone = one.Tone,
			Sand = newSand(ahead, {
				Name = "Gust",
				Texture = Kit.SMOKE,
				Speed = RUNS,
				Lifetime = STAYS,
				RotSpeed = NumberRange.new(-24, 24),
				Size = Kit.numbers({ 0, 0.7, 1, 1.35 }, GUST * edge, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.35, 1, 0.65, 1, 1, 0 }),
			}),
		}
	end
	local streaks = newSand(air, {
		Name = "Streak",
		Texture = Kit.GLOW,
		Lifetime = NumberRange.new(0.9, 1.4),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = NumberSequence.new(-2.4),
		Rotation = NumberRange.new(0),
		Size = Kit.numbers({ 0, 3, 1, 6 }, 1, 0.5),
		Transparency = Kit.fade({ 0, 0, 0.3, 0.3, 0.65, 0.26, 1, 0 }),
	})
	local veils = newSand(air, {
		Name = "Veil",
		Texture = Kit.SMOKE,
		Lifetime = NumberRange.new(1.3, 1.9),
		RotSpeed = NumberRange.new(-20, 20),
		Size = Kit.numbers({ 0, 9, 1, 17 }, 1, 0.25),
		Transparency = Kit.fade({ 0, 0, 0.35, 0.5, 0.65, 0.5, 1, 0 }),
	})
	local grains = newSand(air, {
		Name = "Grain",
		Texture = Kit.GLOW,
		Lifetime = NumberRange.new(0.9, 1.5),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		-- Below 0 it is longer than wide.
		Squash = NumberSequence.new(-2.2),
		Size = Kit.numbers({ 0, 0.17, 1, 0.17 }, 1, 0.45),
		Rotation = NumberRange.new(0),
		Acceleration = Vector3.new(0, -3, 0),
		Transparency = Kit.fade({ 0, 0, 0.2, 0.75, 0.8, 0.75, 1, 0 }),
	})
	local snakes = newSand(floor, {
		Name = "Snake",
		Texture = Kit.GLOW,
		Lifetime = NumberRange.new(1, 1.7),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = NumberSequence.new(-1.9),
		Rotation = NumberRange.new(0),
		SpreadAngle = Vector2.new(7, 0),
		Size = Kit.numbers({ 0, 4, 1, 10 }, 1, 0.45),
		Transparency = Kit.fade({ 0, 0, 0.25, 0.4, 0.7, 0.34, 1, 0 }),
	})

	--- A ball of thin twigs: beams that bend, on a part that turns.
	type Bush = { Part: Part, From: Vector3?, Since: number, Next: number, Twigs: { Beam }, Phase: number }
	local bushes: { Bush } = {}
	for index = 1, tier.Weeds do
		local part = newBox("Bush", Vector3.one)
		local twigs: { Beam } = {}
		for twig = 1, 11 do
			local way, other = random:NextUnitVector(), random:NextUnitVector()
			local radius = BUSH / 2
			local from = CFrame.fromMatrix(way * radius, way:Cross(other).Unit, way)
			local to = CFrame.fromMatrix(other * radius, other:Cross(-way).Unit, other)
			twigs[twig] = New(scope, "Beam", {
				Name = "Twig",
				Attachment0 = New(scope, "Attachment", { CFrame = from, Parent = part }),
				Attachment1 = New(scope, "Attachment", { CFrame = to, Parent = part }),
				CurveSize0 = random:NextNumber(-1, 1) * BUSH,
				CurveSize1 = random:NextNumber(-1, 1) * BUSH,
				Width0 = 0.09,
				Width1 = 0.05,
				Segments = 7,
				FaceCamera = true,
				LightInfluence = 0,
				LightEmission = 0,
				Transparency = Kit.fade({ 0, 1, 1, 1 }),
				Enabled = false,
				Parent = part,
			})
		end
		bushes[index] = {
			Part = part,
			Since = 0,
			Next = random:NextNumber(0, 4) + 3 * index,
			Twigs = twigs,
			Phase = random:NextNumber(0, 6),
		}
	end
	local function show(bush: Bush, isOn: boolean, day: number)
		for _, twig in bush.Twigs do
			twig.Enabled = isOn
			if isOn then
				twig.Color = Kit.color(Kit.scale(Look.TWIG, day))
			end
		end
	end
	local blown = 0
	local function roll(bush: Bush, state: State)
		local from = bush.From
		if not from then
			if state.T >= bush.Next and state.Amount > 0.5 and not state.Reduced then
				local away = random:NextNumber(12, 34) * if random:NextNumber() < 0.5 then -1 else 1
				bush.From = state.Eye - heading * WAY * 0.6 + side * away
				bush.Since = blown
				show(bush, true, state.Day)
			end
			return
		end
		local gone = blown - bush.Since
		if gone > WAY * 1.5 then
			bush.From = nil
			bush.Next = state.T + random:NextNumber(PAUSE.Min, PAUSE.Max)
			show(bush, false, 0)
			return
		end
		local spot = from + heading * gone + side * 2.5 * math.sin(gone / 14 + bush.Phase)
		local hit = Workspace:Raycast(spot + Vector3.yAxis * 12, Vector3.yAxis * -60)
		if hit then
			local hop = math.abs(math.sin(gone / 7 + bush.Phase)) * JUMP
			bush.Part.CFrame = CFrame.new(hit.Position + Vector3.yAxis * (0.42 * BUSH + hop))
				* CFrame.fromAxisAngle(-heading:Cross(Vector3.yAxis), gone / (0.5 * BUSH))
		end
	end

	local colored = -1
	return function(state)
		local amount = state.Amount * (0.45 + 0.55 * state.Gust) * state.Strain
		local way = CFrame.lookAlong(state.Eye - heading * BEFORE, heading)
		air.CFrame = way
		-- Where the camera looks, and so far into the wind that they are there in the middle of their way.
		local look = state.Look * Kit.LEVEL
		look = if look.Magnitude > 0.1 then look.Unit else heading
		floor.CFrame = CFrame.lookAlong(
			state.Eye + look * STREAK - heading * 42 - Vector3.yAxis * (state.Height - 0.9),
			heading
		)
		ahead.CFrame = CFrame.lookAlong(
			state.Eye + look * gustAt - heading * 58 + Vector3.yAxis * 0.16 * gustAt,
			heading
		)
		-- They come in waves, and only where the dust is thick: they would be gray blobs in the golden dust at the end.
		local wave = state.Amount ^ 3 * (0.35 + 0.65 * math.max(state.Gust - 0.45, 0) / 0.55) * state.Strain
		for _, one in gusts do
			one.Sand.Rate = tier.Gusts * wave * one.Share * if state.Reduced then 0.4 else 1
		end
		streaks.Rate = if state.Reduced then 0 else tier.Streaks * amount
		veils.Rate = tier.Veils * amount * if state.Reduced then 0.5 else 1
		grains.Rate = if state.Reduced then 0 else tier.Grains * amount
		snakes.Rate = if state.Height < 40
			then tier.Snakes * state.Ground * (0.45 + 0.55 * state.Gust) * state.Strain
			else 0
		if math.abs(colored - state.Day) > 0.03 then
			colored = state.Day
			local sand = Kit.color(Kit.scale(Look.SAND, state.Day))
			veils.Color, snakes.Color, streaks.Color = sand, sand, sand
			for _, one in gusts do
				one.Sand.Color = Kit.color(Kit.scale(Look.mass(one.Tone), state.Day))
			end
			grains.Color = Kit.color(Kit.scale(Look.GRAIN, state.Day))
		end
		blown += ROLLS * (0.6 + 0.6 * state.Gust) * state.Delta
		for _, bush in bushes do
			roll(bush, state)
		end
	end
end
