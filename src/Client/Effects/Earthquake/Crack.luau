--!strict
--[[
	One crack in the ground, piece by piece along its way. The ground can't be cut open, so what makes it look deep is what
	stands up around it: broken slabs of the ground itself, with its color and material, lean outwards along both edges.
	Between them the earth goes down darker and darker to a bottom that is black.

		  slab ____/|      |\____ slab
		           |  \  /  |
		   ground ____##____ ground        ## is black, and lies on the ground

	While it is shut the slabs lie flat in the ground, where nobody sees them. So it opens by pushing them up, and closes
	without a trace. Nothing of it is solid.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Survey = require(script.Parent.Survey)

--- A place on its way: where the ground is, how far it opens to the left and the right there, and when it gets there.
export type Knot = {
	Ground: Survey.Ground,
	Side: Vector3,
	Left: number,
	Right: number,
	Tears: number,
}

type Slab = {
	Part: BasePart,
	--- -1 or 1.
	Side: number,
	--- Which part of its piece it takes along the way, and how wide and thick it is.
	From: number,
	To: number,
	Wide: number,
	Thick: number,
	--- How high its inner edge gets, how much further one end of it is up, and how far its outer edge is in the ground.
	High: number,
	Tilt: number,
	Sunk: number,
}
type Rock = { Part: BasePart, At: Vector3, Turn: CFrame, Size: number }
type Piece = {
	A: Knot,
	B: Knot,
	Bottom: BasePart,
	Walls: { Slab },
	Slabs: { Slab },
	Rocks: { Rock },
	Tears: number,
	Step: number,
	Heave: number,
}

export type Crack = {
	--- Opens or closes it to where it is at that moment. Left is what is left of it, from 1 to 0. HeaveAt says how much the
	--- ground is thrown up at a place, or is nil when nothing is.
	Update: (t: number, left: number, heaveAt: ((place: Vector3) -> number)?) -> (),
	--- Middle of the pieces, for what comes out of them.
	Pieces: { Piece },
}

--- Studs over the ground at which the bottom lies, so that nothing flickers, and by how much each next one is higher.
local LIFT, LAYER = 0.045, 0.003
--- One that is nowhere wider than this has no edges that stand up.
local HAIR = 1
--- And neither has an end of any.
local THIN = 0.25
--- Steps in which a piece opens, so that nothing is moved that hardly changes.
local STEPS = 48
--- Steps in which slabs are thrown up by a jolt, and how much of their height a full one adds.
local HEAVES, JUMPS = 16, 0.75
--- How high the edges stand for each stud that it is wide, at least, and at most.
local HIGH, LEAST_HIGH, MOST_HIGH = 0.21, 0.08, 2.4
--- Parts of that height that the far side and the near side get.
local FAR_SIDE, NEAR_SIDE = 1.3, 0.38
--- The part of a side's width in which earth is seen, the rest is black. One that is narrower than NARROW studs is dark all
--- the way up, since a strip of earth in it looks like a board.
local EARTH, NARROW = 0.5, 1.8

--- A box whose top goes from one point to another, along something.
local function plank(part: BasePart, from: Vector3, to: Vector3, along: Vector3, thick: number, long: number)
	local across = to - from
	local wide = math.max(across.Magnitude, 0.05)
	local x = across / wide
	local z = along - x * along:Dot(x)
	z = if z.Magnitude > 1e-4 then z.Unit else Vector3.zAxis
	local y = z:Cross(x)
	if y.Y < 0 then
		y, z = -y, -z
	end
	part.Size = Vector3.new(wide, thick, long)
	part.CFrame = CFrame.fromMatrix((from + to) / 2 - y * thick / 2, x, y, z)
end

--- Builds one along its way. OpenAt says how far a place is open that is torn at a time, from 0 to 1.
return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	knots: { Knot },
	seed: number,
	openAt: (t: number, tears: number) -> number
): Crack
	local tier = stage.Tier
	local random = Random.new(seed)
	local pieces: { Piece } = {}
	--- One side ends up higher than the other, as when the ground has shifted. It is the one that is farther away from this
	--- player, or from their height they would only see the back of the nearer one and nothing of the crack.
	local raised = if random:NextNumber() < 0.5 then -1 else 1
	local camera, center = Workspace.CurrentCamera, knots[math.ceil(#knots / 2)]
	if camera then
		raised = if (camera.CFrame.Position - center.Ground.Place):Dot(center.Side) > 0 then -1 else 1
	end

	local function box(name: string, color: Color3, material: Enum.Material, shadow: boolean): BasePart
		return Kit.part(scope, "Part", {
			Name = name,
			Transparency = 1,
			Color = color,
			Material = material,
			CastShadow = shadow,
			Size = Vector3.one,
			CFrame = stage.Base.CFrame,
			Parent = stage.Base,
		})
	end

	local widest = 0
	for _, knot in knots do
		widest = math.max(widest, knot.Left + knot.Right)
	end

	for index = 1, #knots - 1 do
		local a, b = knots[index], knots[index + 1]
		local wide = (a.Left + a.Right + b.Left + b.Right) / 2
		local piece: Piece = {
			A = a,
			B = b,
			Bottom = box("Bottom", Look.BOTTOM, Enum.Material.Fabric, false),
			Walls = {},
			Slabs = {},
			Rocks = {},
			Tears = (a.Tears + b.Tears) / 2,
			Step = -1,
			Heave = 0,
		}
		table.insert(pieces, piece)
		if widest < HAIR or wide < THIN then
			continue
		end
		local high = math.min(LEAST_HIGH + HIGH * wide, MOST_HIGH)
		-- A shallow one only breaks what lies on top. Earth is further down.
		local broken, deep = Kit.scale(a.Ground.Color, 0.5), math.clamp((widest - 1) / 5, 0, 1)
		for _, side in { -1, 1 } do
			local up = high * if side == raised then FAR_SIDE else NEAR_SIDE
			if wide >= NARROW then
				table.insert(piece.Walls, {
					Part = box(
						"Earth",
						broken:Lerp(Look.EARTH:Lerp(Look.DEEP, random:NextNumber(0.4, 0.8)), deep),
						Enum.Material.Ground,
						false
					),
					Side = side,
					From = -0.06,
					To = 1.06,
					Wide = 0,
					Thick = 0.12,
					-- Never above the slabs, which it is the lower part of.
					High = 0.42 * up,
					Tilt = 0,
					Sunk = 0,
				})
			end
			-- Side cracks have fewer.
			local from, slabs = 0, if widest > 0.6 * stage.Kind.Wide then tier.Slabs else 1
			for slab = 1, slabs do
				local to = if slab == slabs then 1 else random:NextNumber(0.35, 0.65)
				-- Each side breaks out of the ground that is there, which can be a road here and grass there.
				local ground = if random:NextNumber() < 0.5 then a.Ground else b.Ground
				table.insert(piece.Slabs, {
					Part = box(
						"Slab",
						Kit.scale(ground.Color, random:NextNumber(0.84, 1.08)),
						ground.Material,
						tier.Shadows
					),
					Side = side,
					From = from + 0.015,
					To = to - 0.015,
					Wide = (0.9 + 0.55 * wide) * random:NextNumber(0.6, 1.35),
					Thick = math.min(0.25 + 0.12 * wide, 0.9),
					High = up * random:NextNumber(0.62, 1.2),
					Tilt = up * random:NextNumber(-0.3, 0.3),
					Sunk = random:NextNumber(0.04, 0.1),
				})
				from = to
			end
		end
		local count = tier.Rocks * math.min(wide / 2.5, 1.6) + random:NextNumber()
		for _ = 1, math.floor(count) do
			local size = math.min(0.18 + 0.13 * wide, 1.1) * random:NextNumber(0.45, 1.25)
			local ground = if random:NextNumber() < 0.8 then a.Ground else nil
			local rock: BasePart =
				Kit.part(scope, if random:NextNumber() < 0.75 then "WedgePart" else "Part", {
					Name = "Rock",
					Transparency = 1,
					Color = if ground
						then Kit.scale(ground.Color, random:NextNumber(0.75, 1.05))
						else Look.EARTH:Lerp(Look.DEEP, random:NextNumber(0.3, 0.8)),
					Material = if ground then ground.Material else Enum.Material.Slate,
					CastShadow = tier.Shadows,
					Size = size * Vector3.new(1, random:NextNumber(0.3, 0.6), random:NextNumber(0.7, 1.4)),
					CFrame = stage.Base.CFrame,
					Parent = stage.Base,
				})
			local side = if random:NextNumber() < 0.5 then -1 else 1
			table.insert(piece.Rocks, {
				Part = rock,
				-- Next to its edge, in widths, somewhere along it.
				At = Vector3.new(side * random:NextNumber(0.62, 1.5), 0, random:NextNumber()),
				Turn = CFrame.Angles(
					random:NextNumber(-0.35, 0.35),
					random:NextNumber(0, 6.28),
					random:NextNumber(-0.35, 0.35)
				),
				Size = size,
			})
		end
	end

	--- Where an edge is at a part of a piece, without its height.
	local function edge(piece: Piece, side: number, part: number, open: number): Vector3
		local a, b = piece.A, piece.B
		local wideA = if side < 0 then a.Left else a.Right
		local wideB = if side < 0 then b.Left else b.Right
		local from = a.Ground.Place + a.Side * side * wideA * open
		local to = b.Ground.Place + b.Side * side * wideB * open
		return from:Lerp(to, part)
	end

	local function show(piece: Piece, open: number, heave: number, layer: number)
		local a, b = piece.A, piece.B
		local up = (a.Ground.Normal + b.Ground.Normal).Unit
		local isOpen = open > 0
		local clear = if isOpen then 0 else 1
		local bottom = piece.Bottom
		if bottom.Transparency ~= clear then
			bottom.Transparency = clear
			for _, list in { piece.Walls, piece.Slabs, piece.Rocks } :: { any } do
				for _, one in list do
					one.Part.Transparency = clear
				end
			end
		end
		if not isOpen then
			return
		end
		local way = b.Ground.Place - a.Ground.Place
		local across = (a.Side + b.Side).Unit
		local wide = math.max(a.Left + a.Right, b.Left + b.Right) * open
		local lift = up * (LIFT + LAYER * (layer % 6))
		-- A little longer than its piece, so that there is no light between two of them where it bends.
		local middle = (edge(piece, -1, 0.5, open) + edge(piece, 1, 0.5, open)) / 2 + lift
		local half = across * math.max(wide, 0.06) / 2
		plank(bottom, middle - half, middle + half, way, 0.03, way.Magnitude + 0.3 * math.min(wide, 3))
		-- It is pushed up at first, and gets wider after that.
		local risen = open ^ 0.6 * (1 + JUMPS * heave)
		for _, wall in piece.Walls do
			local rim = edge(piece, wall.Side, 0.5, open)
			local inner = -across * wall.Side * EARTH * 0.25 * (a.Left + a.Right + b.Left + b.Right) * open
			plank(
				wall.Part,
				rim + inner + lift * 1.3,
				rim + up * wall.High * risen,
				edge(piece, wall.Side, 1, open) - edge(piece, wall.Side, 0, open),
				wall.Thick,
				way.Magnitude * 1.1
			)
		end
		for _, slab in piece.Slabs do
			local from, to = edge(piece, slab.Side, slab.From, open), edge(piece, slab.Side, slab.To, open)
			local along = to - from
			local rim = (from + to) / 2
			local slope = up * slab.Tilt * risen
			plank(
				slab.Part,
				rim + up * (slab.High * risen - slab.Sunk * math.max(1 - risen, 0)),
				rim + across * slab.Side * slab.Wide - up * slab.Sunk,
				along + slope,
				slab.Thick,
				along.Magnitude
			)
		end
		for _, rock in piece.Rocks do
			local side = math.sign(rock.At.X)
			local rim = edge(piece, side, rock.At.Z, open)
			local out = (math.abs(rock.At.X) - 0.62) * (1 + 0.6 * wide)
			-- It lies on the slab, or on the ground behind it.
			local slabs = piece.Slabs[1]
			local reach = if slabs then slabs.Wide else 1
			local height = (if slabs then slabs.High else 0) * math.max(1 - out / reach, 0) * risen
			rock.Part.CFrame = CFrame.new(
				rim
					+ across * side * out
					+ up * (height + (0.18 * risen - 0.75 * math.max(1 - risen, 0)) * rock.Size)
			) * rock.Turn
		end
	end

	return {
		Pieces = pieces,
		Update = function(t, left, heaveAt)
			for index, piece in pieces do
				local step = math.ceil(openAt(t, piece.Tears) * left * STEPS)
				local heave = if heaveAt
						and step > 0
						and #piece.Slabs > 0
					then math.round(heaveAt(piece.A.Ground.Place) * HEAVES)
					else 0
				if step ~= piece.Step or heave ~= piece.Heave then
					piece.Step, piece.Heave = step, heave
					show(piece, step / STEPS, heave / HEAVES, index)
				end
			end
		end,
	}
end
