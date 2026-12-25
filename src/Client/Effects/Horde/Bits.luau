--!strict
--[[
	Bots that fall apart: the six parts of a figure fly off, land flat, and fade. Only so many do that at once, further ones just
	fade where they are, and with reduced motion all do.

	The parts stay on their joints, which are only moved apart, so clothes stay on and nothing has to be made for it.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Figure = require(script.Parent.Figure)
local Full = require(script.Parent.Full)
local Kit = require(script.Parent.Kit)

type Body = Kit.Body

--- The way of one part, seen from the root of the body.
type Piece = {
	Joint: Motor6D,
	--- Where it was, how fast it leaves, and where the ground is for its middle.
	From: CFrame,
	Speed: Vector3,
	Floor: number,
	--- When it lands, and how far it has turned over then, around which axis.
	Lands: number,
	Axis: Vector3,
	Angle: number,
	--- Seconds that it hops once more.
	Hops: number,
}

type Skin = { Instance: any, Transparency: number }

type Breaking = {
	Body: Body,
	Since: number,
	Pieces: { Piece },
	--- Which way its root leans and faces.
	Root: CFrame,
	--- When it begins to fade, and in how many steps that is by now.
	Fades: number,
	Step: number,
	Skins: { Skin }?,
	Tag: BillboardGui?,
}

export type Bits = {
	--- Breaks one whose root is there and which goes at a speed. Returns false when there are too many already, and then the body
	--- is still whoever's it was.
	Break: (body: Body, frame: CFrame, speed: Vector3, now: number) -> boolean,
	--- Whether the next one flies apart, for which it has to be a figure.
	CanFly: () -> boolean,
	--- Moves all of them on.
	Step: (now: number) -> (),
	--- How many there are.
	Count: () -> number,
}

--- The most that fly apart, and the most that only fade.
local FLY, FADE_ONLY = 20, 40
--- How fast parts fly off to the sides and up, and the least of that share.
local SCATTER, SCATTER_UP, LEAST_UP = 14, 16, 0.4
--- Seconds that they lie around, and in which they fade after that.
local LIES, FADES, STEPS = 2.4, 0.7, 7
--- The least gravity for them, and how far below there can be ground.
local LEAST_GRAVITY, DEEP = 25, 60
--- What is left of their speed after they land, up and to the sides, and how quickly they slide to a stop.
local HOPS, SLIDES, STOPS = 0.28, 0.45, 5
local PI2 = 2 * math.pi

--- release gets every body back once nothing of it can be seen.
return function(release: (body: Body) -> ()): Bits
	local all: { Breaking } = {}
	local flying = 0
	local random = Random.new()

	--- Plans the way of each part of a figure.
	local function scatter(body: Body, frame: CFrame, speed: Vector3): { Piece }
		local own: Figure.Own = body.Own
		local scale = own.Scale
		local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
		local hit = Workspace:Raycast(frame.Position, Vector3.new(0, -DEEP, 0), Full.Rays)
		local floor = if hit then hit.Distance else Figure.FOOT * scale
		-- From here on up is up, whichever way it leans.
		local upright = CFrame.new(frame.Position)
		local pieces: { Piece }, places: { [string]: CFrame } = {}, {}
		for _, limb in Figure.LIMBS do
			local joint = own.Joints[limb.Name]
			local to = places[limb.To] or upright:ToObjectSpace(frame)
			local from = to * joint.C0 * joint.Transform * joint.C1:Inverse()
			places[limb.Name] = from
			local size = limb.Size * scale
			local thick = math.min(size.X, size.Z) / 2 * if limb.Name == "Head" then Figure.HEAD_SCALE else 1
			local way = random:NextUnitVector()
			local leaves = speed
				+ way * Vector3.new(1, 0, 1) * SCATTER
				+ Vector3.new(0, random:NextNumber(LEAST_UP, 1) * SCATTER_UP, 0)
			local down = from.Position.Y + floor - thick
			local lands = (leaves.Y + math.sqrt(math.max(leaves.Y * leaves.Y + 2 * gravity * down, 0)))
				/ gravity
			lands = math.max(lands, 0.05)
			-- It turns so that it comes down flat, after about one turn.
			local flat = CFrame.Angles(0, random:NextNumber(0, PI2), 0)
				* CFrame.Angles(if limb.Name == "Head" then 0 else math.pi / 2, 0, 0)
			local axis, angle = (flat * from.Rotation:Inverse()):ToAxisAngle()
			if axis.Magnitude < 0.5 then
				axis = Vector3.xAxis
			end
			table.insert(pieces, {
				Joint = joint,
				From = from,
				Speed = leaves,
				Floor = thick - floor,
				Lands = lands,
				Axis = axis.Unit,
				Angle = angle + if lands > 0.5 then PI2 else 0,
				Hops = 2 * HOPS * math.max(gravity * lands - leaves.Y, 0) / gravity,
			})
		end
		return pieces
	end

	--- Where a part is after some seconds, seen from where the root was.
	local function placeOf(piece: Piece, passed: number, gravity: number): CFrame
		local from, speed = piece.From.Position, piece.Speed
		local flown = math.min(passed, piece.Lands)
		local turned = CFrame.fromAxisAngle(piece.Axis, piece.Angle * flown / piece.Lands)
			* piece.From.Rotation
		local slid = SLIDES * (1 - math.exp(-STOPS * (passed - flown))) / STOPS
		local height = from.Y + speed.Y * flown - gravity * flown * flown / 2
		if passed > piece.Lands then
			local hop = math.min(passed - piece.Lands, piece.Hops)
			height = piece.Floor + gravity / 2 * hop * (piece.Hops - hop)
		end
		return turned
			+ Vector3.new(from.X + speed.X * (flown + slid), height, from.Z + speed.Z * (flown + slid))
	end

	local function fly(breaking: Breaking, passed: number, gravity: number)
		local own: Figure.Own = breaking.Body.Own
		-- The root doesn't move any more, so all else follows from it.
		local places: { [string]: CFrame } = { HumanoidRootPart = breaking.Root }
		for index, limb in Figure.LIMBS do
			local piece = breaking.Pieces[index]
			local place = placeOf(piece, passed, gravity)
			places[limb.Name] = place
			local joint = own.Joints[limb.Name]
			joint.Transform = joint.C0:Inverse() * places[limb.To]:Inverse() * place * joint.C1
		end
	end

	--- Sets how much of it can be seen, from 1 to 0.
	local function show(breaking: Breaking, share: number)
		local skins = breaking.Skins
		if not skins then
			skins = {}
			for _, instance in breaking.Body.Instance:GetDescendants() do
				if (instance:IsA("BasePart") or instance:IsA("Decal")) and instance.Transparency < 1 then
					table.insert(
						skins :: { Skin },
						{ Instance = instance, Transparency = instance.Transparency }
					)
				end
			end
			breaking.Skins = skins
		end
		for _, skin in skins :: { Skin } do
			skin.Instance.Transparency = 1 - (1 - skin.Transparency) * share
		end
	end

	return {
		CanFly = function()
			return flying < FLY and not Device.ReducedMotion:get()
		end,
		Break = function(body, frame, speed, now)
			local canFly = body.Level == 2 and flying < FLY and not Device.ReducedMotion:get()
			if not canFly and #all - flying >= FADE_ONLY then
				return false
			end
			local tag = body.Instance:FindFirstChildWhichIsA("BillboardGui", true)
			if tag then
				tag.Enabled = false
			end
			table.insert(all, {
				Body = body,
				Since = now,
				Pieces = if canFly then scatter(body, frame, speed) else {},
				Root = frame.Rotation,
				Fades = if canFly then LIES else 0,
				Step = 0,
				Tag = tag,
			})
			flying += if canFly then 1 else 0
			return true
		end,
		Step = function(now)
			local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
			for index = #all, 1, -1 do
				local breaking = all[index]
				local passed = now - breaking.Since
				local isFlying = #breaking.Pieces > 0
				if passed >= breaking.Fades + FADES then
					all[index] = all[#all]
					all[#all] = nil
					flying -= if isFlying then 1 else 0
					-- Out of sight first, or it would stand there whole for a moment.
					release(breaking.Body)
					show(breaking, 1)
					if breaking.Tag then
						breaking.Tag.Enabled = true
					end
					continue
				end
				if isFlying then
					fly(breaking, passed, gravity)
				end
				local step = math.floor((passed - breaking.Fades) / FADES * STEPS + 1)
				if step > breaking.Step then
					breaking.Step = step
					show(breaking, 1 - step / STEPS)
				end
			end
		end,
		Count = function()
			return #all
		end,
	}
end
