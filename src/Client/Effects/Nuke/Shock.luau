--!strict
--[[
	What happens fast: the burning core, the front that runs over the ground with its dust, the dome of
	condensed air, sparks, dust on people, and the mark that is left on the ground until the end.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Timeline = require(Client.Parent.Shared.NukeTimeline)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Cloud = require(script.Parent.Cloud)
local Look = require(script.Parent.Look)
local Stage = require(script.Parent.Stage)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
local point = NumberSequenceKeypoint.new
local clear = NumberSequence.new(1)

--- The front is drawn as this many curved beams.
local PIECES = 8
local BEND = 4 / 3 * math.tan(math.pi / (2 * PIECES))
--- Fireball radii at which the front can't be seen any more.
local FRONT_END = 14
--- Balls that the condensation dome is made of, and how much smaller each is than the one around it.
local SHELLS, SHELL_GAP = 4, 0.009
--- Seconds at which the dome is gone.
local DOME_END = 2.4
--- Seconds for which people who were in the blast are dusty.
local DUSTY_SECONDS = 5

local function flat(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

--- Eight attachments in a circle, joined by beams that bend into a ring.
local function ring(scope: Scope.Scope, base: BasePart, properties: { [string]: any })
	local attachments: { Attachment } = {}
	local beams: { Beam } = {}
	for index = 1, PIECES do
		attachments[index] = New(scope, "Attachment", { Name = "Ring", Parent = base })
	end
	for index = 1, PIECES do
		local all = table.clone(properties)
		all.Attachment0, all.Attachment1 = attachments[index], attachments[index % PIECES + 1]
		all.Parent = base
		beams[index] = New(scope, "Beam", all)
	end
	local lastOpacity = -1
	return function(middle: Vector3, radius: number, width: number, opacity: number)
		local step = math.round(opacity * 40)
		if step == 0 and lastOpacity == 0 then
			return
		end
		for index, attachment in attachments do
			local angle = index / PIECES * TAU
			local out = flat(angle)
			-- The beam leaves an attachment along its X axis.
			attachment.CFrame = CFrame.fromMatrix(
				middle + out * radius,
				Vector3.new(-math.sin(angle), 0, math.cos(angle)),
				Vector3.yAxis
			)
		end
		for _, beam in beams do
			beam.CurveSize0, beam.CurveSize1 = BEND * radius, BEND * radius
			beam.Width0, beam.Width1 = width, width
			if step ~= lastOpacity then
				beam.Transparency = NumberSequence.new(1 - step / 40)
				beam.Enabled = step > 0
			end
		end
		lastOpacity = step
	end
end

--- Returns what has to run every frame. `began` is the time at which this player started to watch.
return function(scope: Scope.Scope, stage: Stage.Stage, began: number): (t: number, camera: Camera) -> ()
	local R, tier, base = stage.Radius, stage.Tier, stage.Base
	local random = Random.new(stage.Seed + 1)
	local updates: { (t: number, camera: Camera) -> () } = {}

	-- The core: balls that glow, moving slowly through each other, inside the puffs.
	local core: { { Part: Part, Axis: Vector3, Far: number, Size: number, Turn: number } } = {}
	for index = 1, tier.Core do
		local part: Part = New(scope, "Part", {
			Name = "Core",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Neon,
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Size = Vector3.one * 0.1,
			Transparency = 1,
			Position = stage.Origin,
			Parent = base,
		})
		core[index] = {
			Part = part,
			Axis = random:NextUnitVector(),
			Far = if index == 1 then 0 else random:NextNumber(0.3, 0.46),
			Size = if index == 1 then 1.5 else random:NextNumber(0.85, 1.25),
			Turn = random:NextNumber(-0.5, 0.5),
		}
	end
	local glowing = false
	table.insert(updates, function(t: number, camera: Camera)
		local shown = t > 0 and t < 9
		if not shown and not glowing then
			return
		end
		glowing = shown
		local eye = camera.CFrame.Position
		local inside = Cloud.inside(stage, eye)
		for _, ball in core do
			local part = ball.Part
			if not shown then
				part.Transparency = 1
				continue
			end
			local _, tube = Timeline.torus(t, R)
			local radius = math.min(Timeline.fireballRadius(t, R), tube)
				* (
					1
					- 0.45 * smooth(0.12, 0.45, t)
					- (if tier.Tube < 5 then 0.46 else 0.4) * smooth(1, 4.5, t)
				)
			local side = CFrame.fromAxisAngle(Vector3.yAxis, ball.Turn * t):VectorToWorldSpace(ball.Axis)
			local size = math.max(radius * ball.Size, 0.1)
			part.Size = Vector3.one * size
			part.Position = stage.Origin
				+ Vector3.new(0, Timeline.capHeight(t, R) - 0.1 * tube * smooth(1, 4, t), 0)
				+ side * radius * ball.Far
			part.Transparency = math.max(inside, Look.aside((part.Position - eye).Magnitude, size))
			part.Color = Look.fire(math.min(Look.heat(t) * 1.1, 1))
		end
	end)

	-- Light in the air around it, and on the ground. Each is one large particle that lives for as long as
	-- the fire, because many of this size would cost more than all the rest.
	local function glow(
		position: Vector3,
		orientation: Enum.ParticleOrientation
	): (Attachment, ParticleEmitter)
		local attachment: Attachment =
			New(scope, "Attachment", { Name = "Glow", Position = position, Parent = base })
		return attachment,
			New(scope, "ParticleEmitter", {
				Texture = Look.GLOW,
				LightEmission = 1,
				LightInfluence = 0,
				LockedToPart = true,
				Rate = 0,
				Enabled = false,
				Lifetime = NumberRange.new(20),
				-- Its direction only matters for the one that lies on the ground.
				Speed = NumberRange.new(0.001),
				Orientation = orientation,
				Transparency = clear,
				Parent = attachment,
			})
	end
	local middle, halo = glow(Vector3.zero, Enum.ParticleOrientation.FacingCamera)
	local _, shine = glow(Vector3.new(0, 0.6, 0), Enum.ParticleOrientation.VelocityPerpendicular)
	local lit = false
	local nextGlow = 0
	table.insert(updates, function(t: number)
		local wanted = t > 0 and t < 12
		if wanted ~= lit then
			lit = wanted
			for _, emitter in { halo, shine } do
				if lit then
					emitter:Emit(1)
				else
					emitter:Clear()
				end
			end
		end
		if not lit then
			return
		end
		middle.Position = Vector3.new(0, Timeline.capHeight(t, R), 0)
		if t < nextGlow and t > 1 then
			return
		end
		nextGlow = t + 0.1
		local strength = Timeline.glow(t) / 8
		local softly = if stage.Reduced then smooth(0, 0.6, t) else smooth(0, 0.06, t)
		halo.Size = NumberSequence.new(math.max(4.6 * Timeline.fireballRadius(t, R), 0.1))
		halo.Transparency = NumberSequence.new(1 - 0.6 * softly * strength ^ 0.7)
		halo.Color = Look.blend(Look.fire(math.min(Look.heat(t) + 0.08, 1)))
		shine.Size = NumberSequence.new(9 * R)
		shine.Transparency = NumberSequence.new(1 - 0.44 * softly * strength ^ 0.8)
		shine.Color = Look.blend(Look.fire(math.min(Look.heat(t) * 0.9, 0.7)))
	end)

	-- The front on the ground.
	local beam = {
		Texture = Look.SOFT,
		TextureMode = Enum.TextureMode.Stretch,
		TextureLength = 3,
		TextureSpeed = 0,
		FaceCamera = true,
		Segments = 12,
		LightInfluence = 0.8,
		LightEmission = 0.25,
		Color = Look.blend(Look.FRONT),
		Transparency = clear,
	}
	local thin = ring(scope, base, beam)
	local wide = ring(scope, base, beam)
	local faint = if stage.Reduced then 0.35 else 1
	table.insert(updates, function(t: number)
		local radius = Timeline.shockRadius(t, R)
		local seen = if radius > 1.05 * Timeline.fireballRadius(t, R) and radius < FRONT_END * R
			then faint * math.min(1, 2.2 * R / radius) * (1 - smooth(
				0.7 * FRONT_END * R,
				FRONT_END * R,
				radius
			))
			else 0
		thin(Vector3.new(0, 0.05 * R, 0), radius, 0.16 * R, seen * 0.7)
		wide(Vector3.new(0, 0.12 * R, 0), radius * 0.965, 0.42 * R, seen * 0.7)
	end)

	-- Dust that jumps up as the front passes, only in the part of the circle that this camera looks at.
	local jumps: { { Attachment: Attachment, Emitter: ParticleEmitter, Place: number } } = {}
	for index = 1, tier.Jump do
		local attachment: Attachment = New(scope, "Attachment", { Name = "Jump", Parent = base })
		jumps[index] = {
			Attachment = attachment,
			Place = (index - 0.5) / tier.Jump * 2 - 1,
			Emitter = New(scope, "ParticleEmitter", {
				Texture = Look.SOFT,
				Rate = 10 + 2.5 * tier.Jump,
				Lifetime = NumberRange.new(0.9, 1.7),
				Speed = NumberRange.new(0.06 * R, 0.24 * R),
				SpreadAngle = Vector2.new(35, 35),
				Acceleration = Vector3.new(0, -0.1 * R, 0),
				Drag = 1.4,
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-20, 20),
				LightInfluence = 1,
				Color = Look.blend(Look.JUMP),
				Size = NumberSequence.new({ point(0, 0.12 * R, 0.04 * R), point(1, 0.4 * R, 0.1 * R) }),
				Transparency = NumberSequence.new({ point(0, 0.65), point(0.3, 0.45), point(1, 1) }),
				Enabled = false,
				Parent = attachment,
			}),
		}
	end
	local jumping = false
	table.insert(updates, function(t: number, camera: Camera)
		local radius = Timeline.shockRadius(t, R)
		local on = t > 0.12 and radius < 10 * R and not stage.Reduced
		if not on and not jumping then
			return
		end
		jumping = on
		for _, jump in jumps do
			jump.Emitter.Enabled = on
			if on then
				local toward = (camera.CFrame.Position - stage.Origin) * Vector3.new(1, 0, 1)
				-- The line of dust runs past the camera on both sides.
				local bearing = math.atan2(toward.Z, toward.X)
				local width = math.min(1.4, 2.6 * R / radius)
				local shift = random:NextNumber(-1, 1) / tier.Jump
				local at = flat(bearing + (jump.Place + shift) * width) * radius
				jump.Attachment.Position = at
				-- Not right in front of the eyes, where one puff covers the whole screen.
				-- Nor far off, where they would be dots: there the ring of beams is enough.
				local distance = (camera.CFrame.Position - stage.Origin - at).Magnitude
				jump.Emitter.Enabled = distance > 0.6 * R and distance < 3 * R
			end
		end
	end)

	-- Condensation: a white dome in the low pressure behind the front, which opens at the top.
	if tier.Dome > 0 and began < 0.35 then
		local function dome(size: Vector3, properties: { [string]: any }): ParticleEmitter
			local part: Part = New(scope, "Part", {
				Name = "Dome",
				Anchored = true,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				Transparency = 1,
				Size = size,
				Position = stage.Origin,
				Parent = base,
			})
			local all: { [string]: any } = {
				Texture = Look.GLOW,
				Rate = 0,
				Enabled = false,
				EmissionDirection = Enum.NormalId.Top,
				ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
				-- The radius of the dome is 1 - e^(-t / 0.7), which is what drag does.
				Speed = NumberRange.new(5.2 * R),
				Drag = 2.06,
				LightInfluence = 0.7,
				Color = Look.blend(Look.MIST),
				Rotation = NumberRange.new(0, 360),
				Parent = part,
			}
			for name, value in properties do
				all[name] = value
			end
			return New(scope, "ParticleEmitter", all)
		end
		-- Single ones can be told apart in front of a dark sky.
		local peak = (if stage.Reduced then 0.07 else 0.15) * (1 - 0.6 * stage.Night)
		local function veil(opacity: number): NumberSequence
			return NumberSequence.new({
				point(0, 1),
				point(0.3, 1 - opacity),
				point(0.55, 1 - opacity),
				point(1, 1),
			})
		end
		local top = dome(Vector3.one * 3 * R, {
			Shape = Enum.ParticleEmitterShape.Sphere,
			ShapePartial = 0.5,
			Lifetime = NumberRange.new(1, 1.5),
			Size = NumberSequence.new({ point(0, 1.8 * R), point(1, 4.2 * R) }),
			Transparency = veil(peak),
		})
		local side = dome(Vector3.new(3 * R, 0.8 * R, 3 * R), {
			Shape = Enum.ParticleEmitterShape.Cylinder,
			Lifetime = NumberRange.new(1.7, 2.2),
			Size = NumberSequence.new({ point(0, 1 * R), point(1, 2.4 * R) }),
			Transparency = veil(peak * 0.9),
		})
		-- Balls in each other give it an edge that is firm outside and soft inside. From inside, a part can't
		-- be seen, so they never white out the screen.
		local shells: { Part } = {}
		for index = 1, SHELLS do
			shells[index] = New(scope, "Part", {
				Name = "Dome",
				Shape = Enum.PartType.Ball,
				Material = Enum.Material.SmoothPlastic,
				Color = Look.MIST,
				Anchored = true,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				CastShadow = false,
				Transparency = 1,
				Size = Vector3.one,
				Position = stage.Origin,
				Parent = base,
			})
		end
		table.insert(updates, function(t: number)
			if t > DOME_END then
				for _, shell in shells do
					shell:Destroy()
				end
				table.clear(shells)
				return
			end
			local radius, opacity, open = Timeline.dome(t, R)
			local shown = opacity * (1 - open) * (if stage.Reduced then 0.35 else 0.75) / SHELLS
			for index, shell in shells do
				shell.Transparency = 1 - shown
				if shown > 0 then
					shell.Size = Vector3.one * 2 * radius * (1 - SHELL_GAP * (index - 1))
				end
			end
		end)
		local done = false
		table.insert(updates, function(t: number, camera: Camera)
			if not done and t >= 0.3 then
				done = true
				-- Whoever is about to be inside sees it from very close, where a few are plenty.
				local far = (camera.CFrame.Position - stage.Origin).Magnitude
				local count = tier.Dome * (0.3 + 0.7 * smooth(4 * R, 7 * R, far))
				top:Emit(math.floor(count * 0.6))
				side:Emit(math.ceil(count * 0.4))
			end
		end)
	end

	-- Burning bits thrown out at the start.
	if tier.Sparks > 0 and began < 0.2 then
		local from: Attachment =
			New(scope, "Attachment", { Position = Vector3.new(0, 0.6 * R, 0), Parent = base })
		local sparks: ParticleEmitter = New(scope, "ParticleEmitter", {
			Texture = Look.GLOW,
			Rate = 0,
			Enabled = false,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 3,
			Lifetime = NumberRange.new(1.5, 3.2),
			Speed = NumberRange.new(1.2 * R, 3.4 * R),
			SpreadAngle = Vector2.new(80, 80),
			Drag = 0.7,
			Acceleration = Vector3.new(0, -0.9 * R, 0),
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Squash = NumberSequence.new(-1.5),
			Size = NumberSequence.new({ point(0, 0.05 * R, 0.02 * R), point(1, 0.012 * R) }),
			Color = Look.blend(Look.fire(0.7), Look.fire(0.25)),
			Transparency = NumberSequence.new({ point(0, 0), point(0.7, 0.2), point(1, 1) }),
			Parent = from,
		})
		local done = false
		table.insert(updates, function(t: number)
			if not done and t >= 0.05 then
				done = true
				sparks:Emit(tier.Sparks)
			end
		end)
	end

	-- People in the blast wind are dusty for a while. Each device looks after those it can see best.
	local dusted: { [Player]: boolean } = {}
	local dusty: { ParticleEmitter } = {}
	table.insert(updates, function(t: number, camera: Camera)
		local reached = Timeline.shockRadius(t, R)
		-- Whoever joins later sees nobody get dusty.
		if t <= 0 or reached > (Timeline.PUSH + 2) * R then
			return
		end
		for _, player in Players:GetPlayers() do
			if dusted[player] then
				continue
			end
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if not root or not root:IsA("BasePart") then
				continue
			end
			local distance = (root.Position - stage.Origin).Magnitude
			if distance > reached or distance > Timeline.PUSH * R then
				continue
			end
			dusted[player] = true
			local near = (root.Position - camera.CFrame.Position).Magnitude < 5 * R
			if #dusty >= tier.Dusty or not near then
				continue
			end
			local dust: ParticleEmitter = New(scope, "ParticleEmitter", {
				Name = "KeystoneDust",
				Texture = Look.SOFT,
				Rate = 7,
				Lifetime = NumberRange.new(0.8, 1.6),
				Speed = NumberRange.new(1, 3),
				SpreadAngle = Vector2.new(180, 180),
				Acceleration = Vector3.new(0, 1, 0),
				Drag = 1,
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-25, 25),
				LightInfluence = 1,
				Color = Look.blend(Look.JUMP),
				Size = NumberSequence.new({ point(0, 1.2, 0.4), point(1, 3.6, 0.8) }),
				Transparency = NumberSequence.new({ point(0, 1), point(0.2, 0.35), point(1, 1) }),
				Parent = root,
			})
			table.insert(dusty, dust)
			dust:Emit(6)
			scope:Delay(DUSTY_SECONDS, function()
				dust.Enabled = false
			end)
		end
	end)

	-- The mark on the ground: soft dark patches, each turned to what it lies on.
	type Spot = { Above: Vector3, Size: number, Height: number }
	local spots: { Spot } = {}
	for index = 1, tier.Scorch do
		local angle = index / math.max(tier.Scorch - 1, 1) * TAU + random:NextNumber(-0.3, 0.3)
		local far = if index == 1 then 0 else random:NextNumber(0.45, 0.9) * R
		spots[index] = {
			Above = stage.Origin + flat(angle) * far + Vector3.new(0, 0.6 * R, 0),
			Size = if index == 1 then 2.4 * R else random:NextNumber(1.2, 1.8) * R,
			-- They don't share a height, or they would flicker.
			Height = 0.25 + index * 0.01,
		}
	end
	local marks: { Decal } = {}
	local shown, nextLook = 0, 0
	--- Marks the ground at the spots that have some. The others are looked at again later: the ground there may not
	--- have streamed in yet, or something that moves was in the way.
	local function mark()
		local characters: { Instance } = {}
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(characters, player.Character)
			end
		end
		local ray = RaycastParams.new()
		ray.FilterDescendantsInstances = characters
		ray.RespectCanCollide = true
		for index = #spots, 1, -1 do
			local spot = spots[index]
			local hit = Workspace:Raycast(spot.Above, Vector3.new(0, -1.5 * R, 0), ray)
			local ground: BasePart? = if hit then hit.Instance :: BasePart else nil
			if
				hit
				and ground
				and (ground:IsA("Terrain") or (ground.Anchored and ground.Transparency < 0.95))
			then
				table.remove(spots, index)
				local part: Part = New(scope, "Part", {
					Name = "Scorch",
					Anchored = true,
					CanCollide = false,
					CanTouch = false,
					CanQuery = false,
					CastShadow = false,
					Transparency = 1,
					Size = Vector3.new(spot.Size, 0.05, spot.Size),
					CFrame = CFrame.lookAlong(
						hit.Position + hit.Normal * spot.Height,
						hit.Normal:Cross(Vector3.new(0.3, 0.1, 0.9)).Unit,
						hit.Normal
					),
					Parent = base,
				})
				table.insert(
					marks,
					New(scope, "Decal", {
						Texture = Look.GLOW,
						Face = Enum.NormalId.Top,
						Color3 = Look.SCORCH,
						Transparency = 1 - 0.85 * shown,
						Parent = part,
					})
				)
			end
		end
	end
	table.insert(updates, function(t: number)
		if t >= math.max(nextLook, 0.8) and #spots > 0 then
			nextLook = t + 2
			mark()
		end
		local now = math.round(30 * smooth(1, 3, t) * (1 - smooth(32, 35.8, t))) / 30
		if now ~= shown then
			shown = now
			for _, decal in marks do
				decal.Transparency = 1 - 0.85 * shown
			end
		end
	end)

	return function(t: number, camera: Camera)
		for _, update in updates do
			update(t, camera)
		end
	end
end
