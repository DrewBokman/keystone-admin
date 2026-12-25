--!strict
--[[
	What an impact leaves behind: burnt ground with rays, a rim of broken slabs around a dark middle, a glow in it that
	goes from yellow to red to black, and a thread of smoke. All of it only lies on top of the ground, on this device,
	and it sinks and fades after a while. Stones that were thrown come down around it.
]]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth

type Crater = {
	Scope: Scope.Scope,
	At: number,
	Cools: number,
	Glow: ParticleEmitter,
	Smoke: ParticleEmitter,
	Step: number,
	IsFading: boolean,
}
type Chunk = {
	Part: BasePart,
	From: Vector3,
	Velocity: Vector3,
	Axis: Vector3,
	Spin: number,
	At: number,
	Lands: number,
	Goes: number,
	Size: Vector3,
	--- Whether it has got to where it stays.
	IsDown: boolean,
}

--- Studs over the ground, so that nothing flickers. Each mark is a little higher than the ones before.
local LIFT, LAYER = 0.05, 0.012
--- Studs per second squared for stones.
local GRAVITY = 70
--- How many glows change per frame.
local STEPS = 24

local Craters = {}
Craters.__index = Craters

function Craters.new(scope: Scope.Scope, stage: Stage.Stage)
	local chunks: { Chunk } = {}
	for _ = 1, stage.Tier.Chunks do
		table.insert(chunks, {
			Part = Kit.part(scope, if #chunks % 3 == 0 then "WedgePart" else "Part", {
				Name = "Chunk",
				Transparency = 1,
				Size = Vector3.one,
				Position = stage.Origin,
				Parent = stage.Base,
			}),
			From = Vector3.zero,
			Velocity = Vector3.zero,
			Axis = Vector3.xAxis,
			Spin = 0,
			At = 0,
			Lands = 0,
			Goes = -math.huge,
			Size = Vector3.one,
			IsDown = true,
		})
	end
	return setmetatable({
		Scope = scope,
		Stage = stage,
		List = {} :: { Crater },
		Chunks = chunks,
		Next = 0,
		Layer = 0,
	}, Craters)
end

--- Studs that the ground is lower or higher somewhere near an impact, or nil if there is none close by.
local function groundNear(place: Vector3, normal: Vector3, reach: number): Vector3?
	local hit = Workspace:Raycast(place + normal * reach, normal * -2 * reach)
	return if hit then hit.Position else nil
end

--- Adds one that was made at a time, which may be a while ago for someone who has just come.
function Craters.Add(
	self: any,
	rock: Timeline.Rock,
	frame: CFrame,
	soil: Color3,
	material: Enum.Material,
	t: number
)
	local stage: Stage.Stage = self.Stage
	local list: { Crater } = self.List
	if #list >= stage.Tier.Craters then
		(table.remove(list, 1) :: Crater).Scope:Destroy()
	end
	local scope: Scope.Scope = self.Scope:Child()
	local random = Random.new(rock.Seed)
	local radius = Timeline.crater(rock.Size, rock.IsGiant)
	self.Layer = (self.Layer + 1) % 12
	local lift = LIFT + self.Layer * LAYER

	local function mark(
		across: number,
		height: number,
		texture: string,
		color: Color3,
		opacity: number
	): Decal
		local part: Part = Kit.part(scope, "Part", {
			Name = "Mark",
			Transparency = 1,
			Size = Vector3.new(across, 0.05, across),
			CFrame = frame * CFrame.new(0, height, 0) * CFrame.Angles(0, random:NextNumber(0, 6.28), 0),
			Parent = stage.Base,
		})
		return New(scope, "Decal", {
			Face = Enum.NormalId.Top,
			Texture = texture,
			Color3 = color,
			Transparency = 1 - opacity,
			Parent = part,
		})
	end
	local soft = if rock.IsRough then 0.6 else 1
	local decals = {
		mark(5.6 * radius * soft, lift, Kit.SOOT, Kit.scale(soil, 0.4), 0.75),
		mark(3.3 * radius * soft, lift + 0.003, Kit.FIRE, Look.SCORCH, 0.95),
		mark(2.1 * radius * soft, lift + 0.006, Kit.GLOW, Look.SCORCH, 1),
	}

	local stones: { { Part: BasePart, CFrame: CFrame, Down: number } } = {}
	if not rock.IsRough then
		-- Slabs that stand up around the hole, and lie flatter and smaller further out.
		local count = if rock.IsGiant
			then 2 * stage.Tier.Rim
			else math.max(5, math.round(stage.Tier.Rim * math.min(1, 0.5 + radius / 14)))
		for index = 1, count do
			local isInner = index % 3 ~= 0
			local angle = (index + random:NextNumber(-0.35, 0.35)) / count * 2 * math.pi
			local out = radius
				* if isInner then random:NextNumber(0.86, 1.06) else random:NextNumber(1.2, 1.75)
			local size = radius
				* Vector3.new(
					random:NextNumber(0.34, 0.7),
					random:NextNumber(0.16, 0.34),
					random:NextNumber(0.3, 0.55)
				)
				* if isInner then 1 else random:NextNumber(0.35, 0.6)
			local tilt = if isInner then random:NextNumber(0.35, 0.85) else random:NextNumber(-0.3, 0.6)
			local at = frame
				* CFrame.Angles(0, -angle, 0)
				* CFrame.new(out, -0.1 * size.Y, 0)
				* CFrame.Angles(random:NextNumber(-0.35, 0.35), random:NextNumber(-0.5, 0.5), tilt)
			local stone: BasePart =
				Kit.part(scope, if random:NextNumber() < 0.45 then "WedgePart" else "Part", {
					Name = "Stone",
					Material = material,
					Color = Kit.scale(
						soil:Lerp(Look.SCORCH, if isInner then random:NextNumber(0.1, 0.5) else 0.1),
						random:NextNumber(0.85, 1.3)
					),
					Size = size,
					CFrame = at,
					CastShadow = rock.IsGiant == true,
					Parent = stage.Base,
				})
			table.insert(stones, { Part = stone, CFrame = at, Down = size.Magnitude })
		end
	end

	local middle: Attachment = New(
		scope,
		"Attachment",
		{ Position = (frame * CFrame.new(0, lift + 0.25, 0)).Position - stage.Origin, Parent = stage.Base }
	)
	middle.CFrame = CFrame.new(-stage.Origin) * frame * CFrame.new(0, lift + 0.25, 0)
	local glow = Kit.light(scope, {
		Name = "Glow",
		Texture = Kit.FIRE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Lifetime = NumberRange.new(60),
		Size = NumberSequence.new(1.9 * radius * soft),
		Rotation = NumberRange.new(0, 360),
		Parent = middle,
	})
	glow:Emit(1)
	local smoke = Kit.emitter(scope, {
		Name = "Smoke",
		Texture = Kit.SMOKE,
		Rate = if stage.Tier.Name == "low" then 0.7 else 1.6,
		Lifetime = NumberRange.new(3, 5.5),
		Speed = NumberRange.new(2 + 0.3 * radius, 4 + 0.5 * radius),
		SpreadAngle = Vector2.new(14, 14),
		RotSpeed = NumberRange.new(-20, 20),
		Acceleration = stage.Wind * 0.45,
		Color = Look.WISP,
		Size = Kit.numbers({ 0, 0.4, 1, 2.2 }, radius, 0.2),
		Transparency = Kit.fade({ 0, 0, 0.12, 0.34, 1, 0 }),
		Parent = middle,
	})

	local cools = if rock.IsGiant then Timeline.GIANT_COOLS else Timeline.COOLS
	table.insert(list, {
		Scope = scope,
		At = rock.At,
		Cools = cools,
		Glow = glow,
		Smoke = smoke,
		Step = -1,
		IsFading = false,
	})
	local left = math.max(rock.At + cools - t, 0)
	scope:Delay(left, function()
		local info = TweenInfo.new(Timeline.FADES, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		for _, decal in decals do
			TweenService:Create(decal, info, { Transparency = 1 }):Play()
		end
		for _, stone in stones do
			TweenService:Create(stone.Part, info, { CFrame = stone.CFrame - frame.UpVector * stone.Down })
				:Play()
		end
		smoke.Enabled = false
	end)
end

--- Throws stones out of a new one.
function Craters.Throw(
	self: any,
	rock: Timeline.Rock,
	frame: CFrame,
	soil: Color3,
	material: Enum.Material,
	t: number
)
	local stage: Stage.Stage = self.Stage
	local chunks: { Chunk } = self.Chunks
	local random = Random.new(rock.Seed + 5)
	local radius = Timeline.crater(rock.Size, rock.IsGiant)
	local count = math.min(if rock.IsGiant then 3 * stage.Tier.Thrown else stage.Tier.Thrown, #chunks)
	local usual = if rock.IsGiant then 0.12 else 0.17
	for _ = 1, count do
		self.Next = self.Next % #chunks + 1
		local chunk = chunks[self.Next]
		local angle, up = random:NextNumber(0, 2 * math.pi), random:NextNumber(0.7, 1.35)
		local speed = (16 + 3.6 * radius) * random:NextNumber(0.6, 1.25) * if rock.IsGiant then 0.62 else 1
		local velocity = frame:VectorToWorldSpace(
			Vector3.new(math.cos(angle) * math.cos(up), math.sin(up), math.sin(angle) * math.cos(up)) * speed
		)
		local from = frame.Position + Vector3.new(0, 0.3, 0)
		local seconds = 2 * math.max(velocity.Y, 4) / GRAVITY
		-- The ground there can be higher or lower. What has none falls out of sight.
		local to = from + velocity * Kit.LEVEL * seconds
		local ground = groundNear(to, Vector3.yAxis, 24)
		local drop = if ground then from.Y - ground.Y else 60
		seconds = (velocity.Y + math.sqrt(math.max(velocity.Y ^ 2 + 2 * GRAVITY * drop, 1))) / GRAVITY
		local size = radius
			* usual
			* random:NextNumber(0.5, 1.5)
			* Vector3.new(1, random:NextNumber(0.5, 0.9), random:NextNumber(0.7, 1.3))
		chunk.From, chunk.Velocity = from, velocity
		chunk.Axis, chunk.Spin = random:NextUnitVector(), random:NextNumber(4, 12)
		chunk.At, chunk.Lands = t, t + seconds
		chunk.Goes = if ground then chunk.Lands + random:NextNumber(3, 7) else chunk.Lands
		chunk.Size, chunk.IsDown = size, false
		chunk.Part.Size, chunk.Part.Transparency = size, 0
		chunk.Part.Material = material
		chunk.Part.Color =
			Kit.scale(soil:Lerp(Look.SCORCH, random:NextNumber(0.05, 0.5)), random:NextNumber(0.85, 1.3))
	end
end

--- Lets craters cool and stones fly.
function Craters.Update(self: any, t: number)
	local list: { Crater } = self.List
	for index = #list, 1, -1 do
		local crater = list[index]
		local since = t - crater.At
		if since > crater.Cools + Timeline.FADES then
			crater.Scope:Destroy()
			table.remove(list, index)
			continue
		end
		local step = math.floor(math.clamp(since / crater.Cools, 0, 1) * STEPS)
		if step ~= crater.Step then
			crater.Step = step
			-- Hot things lose their light quickly at first and then ever slower.
			local heat = 0.95 * (1 - step / STEPS) ^ 1.5
			crater.Glow.Color = Kit.glow(heat)
			crater.Glow.Brightness = 0.6 + 2.4 * heat
			crater.Glow.Transparency = NumberSequence.new(1 - 0.95 * smooth(0, 0.35, heat))
		end
	end

	local parts: { BasePart }, frames: { CFrame } = {}, {}
	for _, chunk: Chunk in self.Chunks do
		if t > chunk.Goes + 1 then
			if chunk.Part.Transparency < 1 then
				chunk.Part.Transparency = 1
			end
			continue
		elseif chunk.IsDown and t < chunk.Goes then
			continue
		end
		local flown = math.min(t, chunk.Lands) - chunk.At
		local position = chunk.From
			+ chunk.Velocity * flown
			- Vector3.new(0, GRAVITY / 2 * flown * flown, 0)
			-- In the end it sinks in.
			- Vector3.new(0, math.max(t - chunk.Goes, 0) * chunk.Size.Magnitude, 0)
		table.insert(parts, chunk.Part)
		table.insert(frames, CFrame.new(position) * CFrame.fromAxisAngle(chunk.Axis, chunk.Spin * flown))
		chunk.IsDown = t >= chunk.Lands
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

return Craters
