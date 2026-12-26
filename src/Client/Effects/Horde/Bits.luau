--!strict
--[[
	Bots that fall apart: head, trunk, arms and legs fly off, land flat, and sink into the ground. Only so many do that at once,
	further ones just sink where they stand, and with reduced motion all do.

	The limbs stay on their joints, which are only moved apart, so clothes, hair and hats stay on and nothing has to be made for it.
	Nothing of how they look is changed either, not even to fade them: Roblox puts a whole body together again for that, and it can
	be gone for a frame each time, which would flicker.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Figure = require(script.Parent.Figure)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Puppet = require(script.Parent.Puppet)
local Rig = require(script.Parent.Rig)

type Body = Kit.Body

--- The way of one part, seen from the root of the body.
type Piece = {
	Joint: Motor6D | Figure.Joint,
	--- Where it was, how fast it leaves, and where the ground is for its middle.
	From: CFrame,
	Speed: Vector3,
	Floor: number,
	--- When it lands, and how far it has turned over then, around which axis.
	Lands: number,
	Axis: Vector3,
	Angle: number,
	--- Seconds that it hops once more, and how deep it sinks in the end.
	Hops: number,
	Sinks: number,
}

type Breaking = {
	Body: Body,
	Since: number,
	Pieces: { Piece },
	--- Where its root is.
	Root: CFrame,
	--- When it begins to go, and how many studs a whole one sinks for that.
	Leaves: number,
	Sinks: number,
	Tag: BillboardGui?,
}

export type Bits = {
	--- Breaks one whose root is there and which goes at a speed. Returns false when there are too many already, and then the body
	--- is still whoever's it was.
	Break: (body: Body, frame: CFrame, speed: Vector3, now: number) -> boolean,
	--- Whether the next one flies apart, for which no Animator may have its joints.
	CanFly: () -> boolean,
	--- Moves all of them on.
	Step: (now: number) -> (),
	--- How many there are.
	Count: () -> number,
}

--- The most that fly apart, and the most that only sink.
local FLY, SINK_ONLY = 20, 40
--- How fast parts fly off to the sides and up, and the least of that share.
local SCATTER, SCATTER_UP, LEAST_UP = 14, 16, 0.4
--- Seconds that they lie around, and in which they sink after that. How deep pieces sink in studs, and how deep a body does that
--- stands, for one of the usual size.
local LIES, GOES, SINKS, SINKS_WHOLE = 2.4, 0.7, 3, 7
--- The least gravity for them, and how far below there can be ground.
local LEAST_GRAVITY, DEEP = 25, 60
--- What is left of their speed after they land, up and to the sides, and how quickly they slide to a stop.
local HOPS, SLIDES, STOPS = 0.28, 0.45, 5
local PI2 = 2 * math.pi

--- The joints between limbs. All others stay as they are in one that stands.
local BREAKS: { [number]: boolean } = {}
for _, name in { "Root", "Neck", "LeftShoulder", "RightShoulder", "LeftHip", "RightHip" } do
	BREAKS[Rig.Key[name]] = true
end

--- release gets every body back once nothing of it can be seen, and move puts one somewhere at the end of the frame.
return function(release: (body: Body) -> (), move: (body: Body, frame: CFrame) -> ()): Bits
	local all: { Breaking } = {}
	local flying = 0
	local random = Random.new()

	--- Plans the way of each limb.
	local function scatter(body: Body, frame: CFrame, speed: Vector3): { Piece }
		local own: Puppet.Own = body.Own
		Puppet.Unfold(own)
		local scale = own.Set.Look.Scale
		local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
		local hit = Workspace:Raycast(frame.Position, Vector3.new(0, -DEEP, 0), Ground.Rays)
		local floor = if hit then hit.Distance else own.Set.Look.Foot
		-- From here on up is up, whichever way it leans.
		local upright = CFrame.new(frame.Position)
		local pieces: { Piece } = {}
		local places: { [string]: CFrame } = { HumanoidRootPart = upright:ToObjectSpace(frame) }
		for index, bone in own.Template.Bones do
			local joint = own.Motors[index]
			if not BREAKS[bone.Key] then
				joint.Transform = CFrame.identity
			end
			local from = places[bone.To] * joint.C0 * joint.Transform * joint.C1:Inverse()
			places[bone.Part] = from
			if not BREAKS[bone.Key] then
				continue
			end
			local isHead = bone.Key == Rig.Key.Neck
			local way = random:NextUnitVector()
			local leaves = speed
				+ way * Vector3.new(1, 0, 1) * SCATTER
				+ Vector3.new(0, random:NextNumber(LEAST_UP, 1) * SCATTER_UP, 0)
			local down = from.Position.Y + floor - bone.Thick
			local lands = (leaves.Y + math.sqrt(math.max(leaves.Y * leaves.Y + 2 * gravity * down, 0)))
				/ gravity
			lands = math.max(lands, 0.05)
			-- It turns so that it comes down flat, after about one turn.
			local rest = own.Template.Rests[bone.Part].Rotation
			local flat = CFrame.Angles(0, random:NextNumber(0, PI2), 0)
				* CFrame.Angles(if isHead then 0 else math.pi / 2, 0, 0)
				* rest
			local axis, angle = (flat * from.Rotation:Inverse()):ToAxisAngle()
			if axis.Magnitude < 0.5 then
				axis = Vector3.xAxis
			end
			table.insert(pieces, {
				Joint = joint,
				From = from,
				Speed = leaves,
				Floor = bone.Thick - floor,
				Lands = lands,
				Axis = axis.Unit,
				Angle = angle + if lands > 0.5 then PI2 else 0,
				Hops = 2 * HOPS * math.max(gravity * lands - leaves.Y, 0) / gravity,
				Sinks = SINKS * scale,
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
		local gone = math.clamp((passed - LIES) / GOES, 0, 1)
		height -= gone * gone * piece.Sinks
		return turned
			+ Vector3.new(from.X + speed.X * (flown + slid), height, from.Z + speed.Z * (flown + slid))
	end

	local function fly(breaking: Breaking, passed: number, gravity: number)
		local own: Puppet.Own = breaking.Body.Own
		-- The root doesn't move any more, so all else follows from it.
		local places: { [string]: CFrame } = { HumanoidRootPart = breaking.Root.Rotation }
		local at = 1
		for index, bone in own.Template.Bones do
			local piece, joint = breaking.Pieces[at], own.Motors[index]
			local to = places[bone.To]
			if piece and piece.Joint == joint then
				at += 1
				local place = placeOf(piece, passed, gravity)
				places[bone.Part] = place
				joint.Transform = joint.C0:Inverse() * to:Inverse() * place * joint.C1
			else
				places[bone.Part] = to * joint.C0 * joint.C1:Inverse()
			end
		end
		local shape: Figure.Shape? = breaking.Body.Shape
		if shape then
			Figure.Bend(shape)
			move(breaking.Body, breaking.Root)
		end
	end

	return {
		CanFly = function()
			return flying < FLY and not Device.ReducedMotion:get()
		end,
		Break = function(body, frame, speed, now)
			local canFly = not body.IsAnimated
				and body.Look ~= nil
				and flying < FLY
				and not Device.ReducedMotion:get()
			if not canFly and #all - flying >= SINK_ONLY then
				return false
			end
			local tag = body.Instance:FindFirstChildWhichIsA("BillboardGui", true)
			if tag then
				tag.Enabled = false
			end
			-- It may not have been drawn for a moment.
			move(body, frame)
			local pieces: { Piece } = if canFly then scatter(body, frame, speed) else {}
			table.insert(all, {
				Body = body,
				Since = now,
				Pieces = pieces,
				Root = frame,
				Leaves = if canFly then LIES else 0,
				Sinks = SINKS_WHOLE * if body.Look then math.max(body.Look.Scale, body.Look.Foot / 3) else 1,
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
				if passed >= breaking.Leaves + GOES then
					all[index] = all[#all]
					all[#all] = nil
					flying -= if isFlying then 1 else 0
					-- Out of sight first, or it would stand there whole for a moment.
					release(breaking.Body)
					if breaking.Tag then
						breaking.Tag.Enabled = true
					end
					continue
				end
				if isFlying then
					fly(breaking, passed, gravity)
				else
					local share = passed / GOES
					move(breaking.Body, breaking.Root - Vector3.new(0, share * share * breaking.Sinks, 0))
				end
			end
		end,
		Count = function()
			return #all
		end,
	}
end
