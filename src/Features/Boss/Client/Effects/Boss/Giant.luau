--!strict
--[[
	The giant itself: a copy of the look that the server has made, whose joints are put into the pose of this moment in every frame. The
	server works out the same pose for what is hit, see Shared/BossTimeline, so nothing about its body has to be sent.

	Its eyes glow, dark smoke rises from it, and the longer the fight takes the more cracks with light in them it gets. The spot that it
	doesn't like to be hit at shines in a color of its own, and closes around a ring that says how much is left of it.
]]

local BossBody = require("@Features/Boss/Shared/BossBody")
local Kit = require("@Client/Effects/Disaster/Kit")
local Look = require("./Look")
local New = require("@Client/Core/New")
local Rig = require("@Features/Bots/Client/Effects/Horde/Rig")
local Scope = require("@Client/Core/Scope")
local Stage = require("./Stage")
local Timeline = require("@Features/Boss/Shared/BossTimeline")

--- A joint: what moves, what it hangs on, and the motor with where that sits in both, the second one the other way round.
type Bone = { Part: string, To: string, Motor: Motor6D, C0: CFrame, C1: CFrame }
--- A line of light on its body, and in which phase it comes. 4 is for the end.
type Crack = { Part: BasePart, Phase: number }

--- Seconds that it takes to close a spot that was broken and to open the next.
local OPENS = 0.5
--- Seconds in which it gets from what it was doing to the start of something that interrupts that.
local TURNS_TO = 0.18
--- How often the light in it swells per second.
local PULSE = 1.1
--- Seconds between two flashes of its weak spot.
local APART = 0.4
--- Studs between the head and the middle of what it lifts.
local CLEAR = 2.8
--- Corners of its mouth, as shares of its head from the middle.
local MOUTH: { Vector2 } = {
	Vector2.new(-0.27, -0.27),
	Vector2.new(-0.18, -0.16),
	Vector2.new(-0.09, -0.24),
	Vector2.new(0, -0.15),
	Vector2.new(0.09, -0.24),
	Vector2.new(0.18, -0.16),
	Vector2.new(0.27, -0.27),
}
--- The parts that crack, and how many times as many as the others.
local CRACKED: { [string]: number } = {
	UpperTorso = 2,
	LowerTorso = 1,
	Head = 1,
	LeftUpperArm = 1,
	LeftLowerArm = 1,
	RightUpperArm = 1,
	RightLowerArm = 1,
	LeftUpperLeg = 1,
	LeftLowerLeg = 1,
	RightUpperLeg = 1,
	RightLowerLeg = 1,
}
local OLD_CRACKED: { [string]: number } = {
	Torso = 3,
	Head = 1,
	["Left Arm"] = 2,
	["Right Arm"] = 2,
	["Left Leg"] = 2,
	["Right Leg"] = 2,
}

local smooth = Timeline.Smooth

export type Giant = {
	--- Makes it brighter for a moment, since somebody has hit it.
	Flash: () -> (),
	Skeleton: BossBody.Skeleton,
}

--- By how much something between both hands has to be higher so that it isn't in the head. Arms without an elbow don't reach over it.
local function overHead(places: { [string]: CFrame }, head: Vector3, size: number): Vector3
	local middle =
		places.Head:PointToObjectSpace(places.LeftHand.Position:Lerp(places.RightHand.Position, 0.5))
	local room = head.Y / 2 + CLEAR * size
	local flat = Vector3.new(middle.X, 0, middle.Z).Magnitude
	if middle.Y < 0 or flat >= room then
		return Vector3.zero
	end
	return places.Head.UpVector * math.max(math.sqrt(room * room - flat * flat) - middle.Y, 0)
end

--- Builds it from the look. Returns what has to run in every frame.
return function(scope: Scope.Scope, stage: Stage.Stage, look: Model): (Giant?, () -> ())
	local skeleton = BossBody.Read(look)
	if not skeleton then
		return nil, function() end
	end
	local size = stage.Size
	-- What its chest and its hips are parts of. The second one decides where all of it is.
	local chest = if skeleton.Old then "Torso" else "UpperTorso"
	local trunk = if skeleton.Old then "Torso" else "LowerTorso"
	local template = Rig.Prepare(look, { Scale = size } :: any, Rig.NEAR)
	local model = scope:Add(template.Model)
	for _, name in if skeleton.Old then { "Left Leg", "Right Leg" } else {} do
		local leg = model:FindFirstChild(name)
		if leg and leg:IsA("BasePart") then
			leg.Size *= BossBody.SLIM
		end
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CastShadow = stage.Tier.Shadow and part.Transparency < 1
		end
	end
	local root = model.PrimaryPart :: BasePart
	local bones: { Bone } = {}
	for _, bone in template.Bones do
		local part = model:FindFirstChild(bone.Part) :: BasePart
		local motor = part:FindFirstChildOfClass("Motor6D")
		if motor then
			table.insert(
				bones,
				{ Part = bone.Part, To = bone.To, Motor = motor, C0 = motor.C0:Inverse(), C1 = motor.C1 }
			)
		end
	end
	model.Parent = stage.Base

	------------------------------------------------------------------------------- light on it
	--- Parts that go with a part of its body: a place there, and it.
	local worn: { { Part: BasePart, To: string, At: CFrame } } = {}
	local function wear(to: string, at: CFrame, properties: { [string]: any }): BasePart
		local part = Kit.part(scope, "Part", properties)
		part.Material = Enum.Material.Neon
		part.Parent = stage.Base
		table.insert(worn, { Part = part, To = to, At = at })
		return part
	end
	local random = Random.new(stage.Seed)
	local headSize = skeleton.Sizes.Head
	local eyes: { BasePart } = {}
	local halos: { ParticleEmitter } = {}
	for _, side in { -1, 1 } do
		-- Slanted, or it would look friendly.
		local at = CFrame.new(side * headSize.X * 0.2, headSize.Y * 0.1, -headSize.Z * 0.5)
			* CFrame.Angles(0, 0, side * 0.32)
		local eye = wear("Head", at, {
			Name = "Eye",
			Size = Vector3.new(headSize.X * 0.25, headSize.Y * 0.105, headSize.Z * 0.09),
		})
		table.insert(eyes, eye)
		local middle = New(scope, "Attachment", { Position = Vector3.new(0, 0, -0.5), Parent = eye })
		local halo = Kit.light(scope, {
			Name = "Halo",
			Size = NumberSequence.new(headSize.X * 0.85),
			ZOffset = 1.2 * size,
			Parent = middle,
		})
		table.insert(halos, halo)
		if stage.Tier.Name ~= "low" and not stage.Reduced then
			New(scope, "Trail", {
				Name = "Trail",
				Attachment0 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(0, headSize.Y * 0.045, 0), Parent = eye }
				),
				Attachment1 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(0, -headSize.Y * 0.045, 0), Parent = eye }
				),
				Lifetime = 0.35,
				LightEmission = 1,
				LightInfluence = 0,
				FaceCamera = true,
				Color = Kit.color(Look.EYES[2]),
				Transparency = Kit.fade({ 0, 0.45, 1, 0 }),
				Parent = eye,
			})
		end
	end
	-- The usual face is a picture, which often smiles. It gets a mouth of the same light instead. A head that moves its face keeps that.
	local head = model:FindFirstChild("Head")
	local face = head and head:FindFirstChildWhichIsA("Decal")
	if face then
		face:Destroy()
		for index, corner in MOUTH do
			local next = MOUTH[index + 1]
			if next then
				local from = Vector3.new(corner.X, corner.Y, -0.5) * headSize
				local to = Vector3.new(next.X, next.Y, -0.5) * headSize
				local tooth = wear("Head", CFrame.lookAt((from + to) / 2, to, Vector3.zAxis), {
					Name = "Mouth",
					Size = Vector3.new(headSize.Y * 0.06, headSize.Z * 0.07, (to - from).Magnitude * 1.08),
				})
				table.insert(eyes, tooth)
			end
		end
	end
	local lamp: SpotLight? = if stage.Tier.Lamps
		then New(scope, "SpotLight", {
			Name = "Lamp",
			Face = Enum.NormalId.Front,
			Angle = 70,
			Range = 60,
			Brightness = 0,
			Shadows = false,
			Parent = eyes[1],
		})
		else nil

	local cracks: { Crack } = {}
	for name, times in if skeleton.Old then OLD_CRACKED else CRACKED do
		local box = skeleton.Sizes[name]
		if not box then
			-- An avatar can lack an arm or a leg.
			continue
		end
		local isFace = name == "Head"
		for index = 1, times * stage.Tier.Cracks do
			-- A few short pieces that go on from one another, on the front or the back.
			local side = if isFace or index % 2 == 1 then -1 else 1
			local place = Vector2.new(random:NextNumber(-0.28, 0.28), random:NextNumber(0.15, 0.4))
			if isFace then
				place = Vector2.new(random:NextNumber(0.2, 0.34) * (index % 2 * 2 - 1), 0.42)
			end
			local phase = 2 + index % 3
			for _ = 1, 3 do
				local next = place
					+ Vector2.new(random:NextNumber(-0.2, 0.2), random:NextNumber(-0.24, -0.12))
				next = Vector2.new(math.clamp(next.X, -0.4, 0.4), next.Y)
				if isFace and next.Y < 0.2 then
					break
				end
				local from = Vector3.new(place.X * box.X, place.Y * box.Y, side * box.Z * 0.5)
				local to = Vector3.new(next.X * box.X, next.Y * box.Y, side * box.Z * 0.5)
				local crack = wear(name, CFrame.lookAt((from + to) / 2, to, Vector3.zAxis), {
					Name = "Crack",
					Size = Vector3.new(0.17 * size, 0.07 * size, (to - from).Magnitude + 0.12 * size),
					Transparency = 1,
				})
				table.insert(cracks, { Part = crack, Phase = phase })
				place = next
			end
		end
	end

	------------------------------------------------------------------------------- the spot to hit
	local reach = Timeline.WEAK_REACH * size
	local holder: Part = Kit.part(scope, "Part", {
		Name = "Weak",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = Look.WEAK_CORE,
		Size = Vector3.one * reach * 0.62,
		Transparency = 1,
		Parent = stage.Base,
	})
	local heart = New(scope, "Attachment", { Name = "Heart", Parent = holder })
	-- In front of its body, whichever side it is on from here.
	local glow = Kit.light(scope, {
		Name = "Glow",
		Color = Kit.color(Look.WEAK),
		ZOffset = 1.4 * size,
		Parent = heart,
	})
	local ring = Kit.light(scope, {
		Name = "Ring",
		Texture = Kit.RING,
		Color = Kit.color(Look.WEAK_CORE),
		ZOffset = 1.8 * size,
		Parent = heart,
	})
	local shards = Kit.emitter(scope, {
		Name = "Shards",
		Texture = Kit.SPARK,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3,
		Lifetime = NumberRange.new(0.5, 1.4),
		Speed = NumberRange.new(18 * size, 46 * size),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 1.5,
		Acceleration = Vector3.new(0, -40, 0),
		Size = Kit.numbers({ 0, 1.5, 1, 0.2 }, size, 0.5),
		Color = Kit.color(Look.WEAK),
		Transparency = Kit.fade({ 0, 1, 0.6, 0.9, 1, 0 }),
		Parent = heart,
	})

	------------------------------------------------------------------------------- smoke around it
	local auras: { ParticleEmitter } = {}
	for _, name in { chest, trunk } do
		table.insert(
			auras,
			Kit.emitter(scope, {
				Name = "Aura",
				Texture = Kit.SMOKE,
				Lifetime = NumberRange.new(1.6, 3),
				Speed = NumberRange.new(2 * size, 6 * size),
				SpreadAngle = Vector2.new(60, 60),
				RotSpeed = NumberRange.new(-30, 30),
				Acceleration = Vector3.new(0, 5, 0),
				Drag = 0.8,
				LightInfluence = 0.6,
				ZOffset = -2 * size,
				Size = Kit.numbers({ 0, 5, 1, 12 }, size, 0.3),
				Transparency = Kit.fade({ 0, 0, 0.2, 0.42, 1, 0 }),
				Parent = model:FindFirstChild(name),
			})
		)
	end
	local embers = Kit.emitter(scope, {
		Name = "Embers",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3,
		Lifetime = NumberRange.new(1, 2.4),
		Speed = NumberRange.new(3 * size, 12 * size),
		SpreadAngle = Vector2.new(80, 80),
		Acceleration = Vector3.new(0, 14, 0),
		Drag = 1,
		Size = Kit.numbers({ 0, 0.8, 1, 0.2 }, size, 0.5),
		Color = Look.EMBERS,
		Transparency = Kit.fade({ 0, 1, 0.7, 0.8, 1, 0 }),
		Parent = model:FindFirstChild(chest),
	})

	local pose, held = BossBody.Pose(), BossBody.Pose()
	local posedFor, heldAt = stage.Act, -math.huge
	local places: { [string]: CFrame } = {}
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local flash, shownPhase, spin, broken = 0, 0, 0, 1
	local flashedAt = -math.huge
	local isGone = false
	for _, one in halos do
		one:Emit(1)
	end
	glow:Emit(1)
	ring:Emit(1)
	local renewed = stage.Now

	local function update()
		local act = stage.Act
		local t = stage.Now - act.At
		local stand = Timeline.Frame(act, t, size)
		if act ~= posedFor then
			posedFor, heldAt = act, stage.Now
			BossBody.Mix(pose, pose, 0, held)
		end
		Timeline.Pose(act, t, stage.Now, skeleton.Leg, size, stage.Spot, pose)
		if stage.Now - heldAt < TURNS_TO then
			BossBody.Mix(held, pose, smooth((stage.Now - heldAt) / TURNS_TO), pose)
		end
		BossBody.Place(skeleton, pose, places)
		stage.Stand, stage.Places = stand, places
		stage.Eyes = stand * Timeline.Eyes(skeleton, places)
		stage.WeakPlace = stand * Timeline.Weak(stage.Weak.Index, skeleton, places)
		local over = if skeleton.Old then overHead(places, headSize, size) else Vector3.zero
		stage.Hands = {
			stand * (places.LeftHand.Position + over),
			stand * (places.RightHand.Position + over),
		}
		-- Before it lands it is only a dot in the sky, and after it has burst there is nothing left.
		local isBurst = act.Kind == "fall" and t >= Timeline.BURSTS
		local isAway = act.Kind == "leave" and t > Timeline.LEAVES + 1.4
		if isBurst or isAway then
			if not isGone then
				isGone = true
				model.Parent = nil
				for _, one in worn do
					one.Part.Parent = nil
				end
				holder.Parent = nil
			end
			return
		end

		-- Everything hangs on the trunk.
		local base = places[trunk] * template.Rests[trunk]:Inverse()
		table.clear(parts)
		table.clear(frames)
		parts[1], frames[1] = root, stand * base
		for _, bone in bones do
			local place = places[bone.Part]
			local to = if bone.To == root.Name then base else places[bone.To]
			if place and to then
				bone.Motor.Transform = bone.C0 * to:Inverse() * place * bone.C1
			end
		end
		for _, one in worn do
			table.insert(parts, one.Part)
			table.insert(frames, stand * places[one.To] * one.At)
		end
		table.insert(parts, holder)
		table.insert(frames, CFrame.new(stage.WeakPlace) * stand.Rotation)
		workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

		-- Particles that stay where they are live for a while only.
		if stage.Now - renewed > 18 then
			renewed = stage.Now
			for _, one in { halos[1], halos[2], glow, ring } do
				one:Clear()
				one:Emit(1)
			end
		end

		local phase = stage.Phase
		local isDying = act.Kind == "fall"
		local color = Look.EYES[math.clamp(phase, 1, #Look.EYES)]
		-- They go out with its last blow, and burn while it aims.
		local lit = if isDying then 1 - smooth((t - 1) / 2.4) else 1
		local burns = if act.Kind == "beam"
			then smooth(t * act.Pace / 1.4)
			elseif act.Kind == "roar" then 0.6
			else 0
		if act.Kind == "stagger" then
			-- They flicker while it is dizzy, slower than anything that counts as flashing.
			lit = 0.45 + 0.2 * math.sin(t * 7)
		end
		flash = math.max(flash - stage.Delta * 6, 0)
		for index, eye in eyes do
			eye.Color = Look.SHADOW:Lerp(color:Lerp(Look.LIGHT, 0.3 + 0.5 * burns), lit)
			local halo = halos[index]
			if halo then
				halo.Color = Kit.color(color)
				halo.Brightness = 1 + 1.6 * burns + 0.5 * (phase - 1)
				halo.Transparency = NumberSequence.new(1 - (0.42 + 0.4 * burns) * lit)
			end
		end
		if lamp then
			lamp.Color = color
			lamp.Brightness = (1.4 + 2.5 * burns) * lit * (0.35 + 0.65 * stage.Night)
		end

		-- What is cracked. In the end all of it is, one line after another.
		local swell = 0.5 + 0.5 * math.sin(stage.Now * 2 * math.pi * PULSE * (0.6 + 0.3 * phase))
		for index, crack in cracks do
			local shows = if crack.Phase <= phase then 0.55 + 0.45 * swell else 0
			if isDying then
				shows = math.max(shows, smooth((t - 0.3 - 4 * index / #cracks) / 0.35))
			end
			crack.Part.Transparency = 1 - shows
			crack.Part.Color = if isDying then color:Lerp(Look.LIGHT, smooth(t / 4)) else color
		end

		if phase ~= shownPhase then
			shownPhase = phase
			for _, aura in auras do
				aura.Color = Kit.color(Look.AURA[math.clamp(phase, 1, #Look.AURA)])
			end
		end
		local alive = if isDying then lit else 1
		for _, aura in auras do
			aura.Rate = stage.Tier.Aura * stage.Strain * alive * (0.7 + 0.3 * phase)
			aura.Enabled = true
		end
		embers.Rate = if phase >= Timeline.PHASES then 3 * stage.Tier.Aura * stage.Strain * alive else 0
		embers.Enabled = phase >= Timeline.PHASES

		-- The spot opens and closes, and turns so that everybody sees that it is not a part of what it wears.
		local weak = stage.Weak
		local open = smooth((stage.Now - weak.At) / OPENS)
		if weak.Left <= 0 or isDying or act.Kind == "roar" or act.Kind == "leave" then
			open = 0
		end
		if weak.Left <= 0 and broken > 0 then
			shards:Emit(3 * stage.Tier.Sparks)
		end
		broken = weak.Left
		spin += stage.Delta
		local beat = 1 + 0.1 * math.sin(spin * 2 * math.pi * PULSE)
		holder.Size = Vector3.one * reach * (0.3 + 0.32 * weak.Left) * math.max(open, 0.05) * beat
		holder.Transparency = 1 - open
		holder.Color = Look.WEAK:Lerp(Look.WEAK_CORE, 0.35 + 0.65 * flash)
		glow.Size = NumberSequence.new(reach * (2.7 + 0.8 * flash) * beat)
		glow.Transparency = NumberSequence.new(1 - 0.7 * open)
		glow.Brightness = 1.6 + flash
		-- It gets closer the less is left.
		ring.Size = NumberSequence.new(reach * (1.7 + 2.2 * weak.Left))
		ring.Transparency = NumberSequence.new(1 - 0.75 * open)
	end

	stage.IsThere = true
	return {
		Skeleton = skeleton,
		Flash = function()
			-- Many people fire at it at once, and nothing may flash more often than three times in a second.
			if stage.Now - flashedAt >= APART and not stage.Reduced then
				flash, flashedAt = 1, stage.Now
			end
		end,
	},
		update
end
