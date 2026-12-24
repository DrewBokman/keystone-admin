--!strict
--[[
	The bomb: fat, riveted, repainted a few times and marked by nobody real. Its nose is at +X, which is also
	the axis of a cylinder part. Every piece keeps an offset from the middle and all are moved at once.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Timeline = require(Client.Parent.Shared.NukeTimeline)
local New = require(Client.Core.New)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)

export type Options = {
	Length: number,
	Seed: number,
	--- 1 to 3.
	Detail: number,
	Parent: Instance,
	Trails: boolean,
}

export type Bomb = {
	Parts: { BasePart },
	Place: (frame: CFrame, seen: boolean) -> (),
	Hide: () -> (),
}

local METAL, PAINT = Enum.Material.Metal, Enum.Material.SmoothPlastic
local Paint = Look.PAINT

local Bomb = {}

function Bomb.build(scope: Scope.Scope, options: Options): Bomb
	local L = options.Length
	--- Diameter and radius of the body.
	local D = 0.28 * L
	local r = D / 2
	local random = Random.new(options.Seed)
	local detail = options.Detail
	local model: Model = New(scope, "Model", { Name = "KeystoneBomb" })
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}

	local function add(offset: CFrame, properties: { [string]: any }, children: { Instance }?): BasePart
		local all: { [string]: any } = {
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			TopSurface = Enum.SurfaceType.Smooth,
			BottomSurface = Enum.SurfaceType.Smooth,
			Material = PAINT,
			Parent = model,
		}
		local class = "Part"
		for name, value in properties do
			if name == "Class" then
				class = value
			else
				all[name] = value
			end
		end
		local part: BasePart = New(scope, class, all, children)
		table.insert(parts, part)
		table.insert(offsets, offset)
		return part
	end

	--- Radius of the hull at a place along the axis, and how fast it changes there.
	local function hull(x: number): (number, number)
		local from, half = 0, 1
		if x > 0.2 * L then
			from, half = x - 0.2 * L, 0.24 * L
		elseif x < -0.2 * L then
			from, half = x + 0.2 * L, 0.36 * L
		else
			return r, 0
		end
		local u = math.clamp(from / half, -0.985, 0.985)
		local rise = math.sqrt(1 - u * u)
		return r * rise, -r * u / (half * rise)
	end
	--- A frame on the hull: Y away from it, X along it towards the nose.
	local function on(x: number, angle: number, lift: number?): CFrame
		local radius, slope = hull(x)
		return CFrame.new(x, 0, 0)
			* CFrame.Angles(angle, 0, 0)
			* CFrame.new(0, radius, 0)
			* CFrame.Angles(0, 0, math.atan(slope))
			* CFrame.new(0, lift or 0, 0)
	end
	local function cylinder(
		x: number,
		length: number,
		diameter: number,
		color: Color3,
		material: Enum.Material?
	)
		return add(CFrame.new(x, 0, 0), {
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(length, diameter, diameter),
			Color = color,
			Material = material or PAINT,
			CastShadow = diameter > 0.9 * D,
		})
	end
	local function egg(x: number, half: number, color: Color3)
		add(CFrame.new(x, 0, 0), {
			Size = Vector3.new(2 * half, D, D),
			Color = color,
			CastShadow = true,
		}, { New(scope, "SpecialMesh", { MeshType = Enum.MeshType.Sphere }) })
	end
	--- A thin plate on the hull.
	local function plate(
		frame: CFrame,
		length: number,
		width: number,
		color: Color3,
		thick: number?,
		material: Enum.Material?
	)
		return add(frame, {
			Size = Vector3.new(length, thick or 0.012 * D, width),
			Color = color,
			Material = material or PAINT,
		})
	end
	local function bolt(frame: CFrame, size: number)
		add(frame, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * size,
			Color = Paint.Bolt,
			Material = METAL,
		})
	end

	-- Hull
	cylinder(0, 0.4 * L, D, Paint.Olive)
	egg(0.2 * L, 0.24 * L, Paint.DarkOlive)
	egg(-0.2 * L, 0.36 * L, Paint.Olive)
	-- Nose: a bare cap, a collar and the fuse.
	cylinder(0.425 * L, 0.03 * L, 0.36 * D, Paint.Seam)
	cylinder(0.44 * L, 0.028 * L, 0.27 * D, Paint.Bare, METAL)
	cylinder(0.462 * L, 0.03 * L, 0.1 * D, Paint.Bolt, METAL)
	-- Bands
	for _, x in { 0.195, 0.012, -0.195 } do
		cylinder(x * L, 0.014 * L, 1.022 * D, Paint.Seam)
	end
	cylinder(0.166 * L, 0.022 * L, 1.008 * D, Paint.Yellow)
	cylinder(-0.52 * L, 0.05 * L, 0.42 * D, Paint.Seam)

	-- Fins stand between the seams, like an X.
	for index = 1, 4 do
		local turn = CFrame.Angles(math.rad(45 + 90 * index), 0, 0)
		add(turn * CFrame.new(-0.465 * L, 0.33 * D, 0), {
			Size = Vector3.new(0.19 * L, 0.56 * D, 0.028 * D),
			Color = Paint.Fin,
			CastShadow = true,
		})
		-- The slanted front edge. A wedge is high at its back, which is +Z.
		add(turn * CFrame.new(-0.31 * L, 0.33 * D, 0) * CFrame.Angles(0, math.rad(-90), 0), {
			Class = "WedgePart",
			Size = Vector3.new(0.028 * D, 0.56 * D, 0.12 * L),
			Color = Paint.Fin,
		})
		if detail >= 2 then
			-- A rib where the fin meets the hull, and a worn edge.
			add(turn * CFrame.new(-0.465 * L, 0.585 * D, 0), {
				Size = Vector3.new(0.19 * L, 0.02 * D, 0.034 * D),
				Color = Paint.Worn,
				Material = METAL,
			})
		end
	end
	-- The ring that holds them.
	local pieces = if detail >= 2 then 16 else 8
	local chord = 2 * 0.61 * D * math.tan(math.pi / pieces)
	for index = 1, pieces do
		add(CFrame.Angles(index / pieces * 2 * math.pi, 0, 0) * CFrame.new(-0.52 * L, 0.61 * D, 0), {
			Size = Vector3.new(0.1 * L, 0.035 * D, chord * 1.03),
			Color = if index % 2 == 0 then Paint.Fin else Paint.DarkOlive,
		})
	end

	if detail >= 2 then
		-- Seams along the body, and lugs to hang it from.
		for index = 1, 4 do
			plate(on(0, math.rad(90 * index + 45), 0), 0.4 * L, 0.014 * D, Paint.Seam)
		end
		for _, x in { 0.1, -0.1 } do
			plate(on(x * L, 0, 0.03 * D), 0.06 * L, 0.1 * D, Paint.Seam, 0.06 * D)
			add(on(x * L, 0, 0.09 * D) * CFrame.Angles(0, math.rad(90), 0), {
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.035 * D, 0.15 * D, 0.15 * D),
				Color = Paint.Bare,
				Material = METAL,
			})
		end
		-- Bolts on the bands at the ends.
		local count = if detail >= 3 then 10 else 6
		for _, x in { 0.195, -0.195 } do
			for index = 1, count do
				bolt(on(x * L, (index + 0.5) / count * 2 * math.pi, 0.012 * D), 0.034 * D)
			end
		end
		-- A hatch with four bolts, on one side only.
		local hatch = math.rad(128)
		plate(on(-0.09 * L, hatch, 0.004 * D), 0.115 * L, 0.3 * D, Paint.Seam, 0.03 * D)
		plate(on(-0.09 * L, hatch, 0.012 * D), 0.105 * L, 0.27 * D, Paint.Hatch, 0.03 * D)
		for _, corner in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
			bolt(
				on(-0.09 * L, hatch, 0.028 * D) * CFrame.new(corner[1] * 0.043 * L, 0, corner[2] * 0.105 * D),
				0.026 * D
			)
		end

		-- Stencils, read from either side.
		for _, side in { 1, -1 } do
			local angle = side * math.rad(90)
			local function stencil(
				x: number,
				width: number,
				height: number,
				text: string,
				color: Color3,
				wear: number
			)
				-- On the front of a plate that can't be seen, upright as the bomb lies.
				local spot = on(x * L, angle, 0.012 * D)
				local sign = add(CFrame.lookAlong(spot.Position, spot.UpVector, Vector3.yAxis), {
					Size = Vector3.new(width, height, 0.02),
					Transparency = 1,
				})
				New(scope, "SurfaceGui", {
					Face = Enum.NormalId.Front,
					-- Scaled text is never larger than 100 pixels, so the canvas isn't either.
					SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
					CanvasSize = Vector2.new(math.round(100 * width / height), 100),
					LightInfluence = 1,
					Parent = sign,
				}, {
					New(scope, "TextLabel", {
						Size = UDim2.fromScale(1, 1),
						Text = text,
						TextScaled = true,
						Font = Look.STENCIL,
						TextColor3 = color,
						TextTransparency = wear,
						TextXAlignment = Enum.TextXAlignment.Center,
					}),
				})
			end
			stencil(0.085, 0.135 * L, 0.3 * D, "K-07", Paint.Pale, 0.1)
			-- The arrow points to the nose.
			stencil(
				-0.09,
				0.17 * L,
				0.11 * D,
				if side == 1 then "THIS END DOWN  >" else "<  THIS END DOWN",
				Paint.Yellow,
				0.15
			)
			-- Keystone's own mark: the stone at the top of an arch, wide above and narrow below.
			local mark = on(-0.27 * L, angle, 0.006 * D)
			local turn = if side == 1 then CFrame.identity else CFrame.Angles(0, math.pi, 0)
			plate(mark, 0.045 * L, 0.2 * D, Paint.Red, 0.02 * D)
			for _, edge in { 1, -1 } do
				add(
					mark
						* turn
						* CFrame.new(edge * 0.031 * L, 0, 0)
						* CFrame.Angles(math.rad(90), 0, 0)
						* CFrame.Angles(0, if edge == 1 then math.rad(-90) else math.rad(90), 0),
					{
						Class = "WedgePart",
						Size = Vector3.new(0.02 * D, 0.2 * D, 0.018 * L),
						Color = Paint.Red,
					}
				)
			end
		end

		-- Years of being pushed around: bare metal on what sticks out, streaks towards the tail.
		local scuffs = if detail >= 3 then 18 else 8
		for index = 1, scuffs do
			local x = random:NextNumber(-0.4, 0.36) * L
			local angle = random:NextNumber(0, 2 * math.pi)
			local kind = index % 4
			local color = if kind == 0
				then Paint.Bare
				elseif kind == 1 then Paint.Soot
				elseif kind == 2 then Paint.Worn
				else Paint.Rust
			local long = kind == 1 or kind == 3
			plate(
				on(x, angle, -0.001 * D)
					* CFrame.Angles(0, if long then 0 else random:NextNumber(-0.7, 0.7), 0),
				(if long then random:NextNumber(0.03, 0.075) else random:NextNumber(0.008, 0.03)) * L,
				random:NextNumber(0.012, if long then 0.03 else 0.07) * D,
				color,
				0.01 * D,
				METAL
			)
		end
	end

	if options.Trails then
		for _, side in { 1, -1 } do
			local z = side * 0.6 * D
			New(scope, "Trail", {
				Attachment0 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(-0.56 * L, 0.04 * D, z), Parent = parts[1] }
				),
				Attachment1 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(-0.56 * L, -0.04 * D, z), Parent = parts[1] }
				),
				Lifetime = 0.6,
				FaceCamera = true,
				LightInfluence = 1,
				Color = Look.blend(Look.WHITE),
				Transparency = NumberSequence.new(0.55, 1),
				WidthScale = NumberSequence.new(1, 4),
				Parent = parts[1],
			})
		end
	end

	local frames = table.clone(offsets)
	return {
		Parts = parts,
		Place = function(frame, seen)
			if not seen then
				return
			end
			for index, offset in offsets do
				frames[index] = frame * offset
			end
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
			-- Only now, or its trails would start in the wrong place.
			model.Parent = options.Parent
		end,
		Hide = function()
			model.Parent = nil
		end,
	}
end

--- Where the bomb is before it goes off, relative to the ground below that point.
function Bomb.path(t: number, R: number, heading: Vector3): CFrame
	local u = math.clamp(t / Timeline.BOMB, 0, 1)
	local reach = math.min(15 * R, 400)
	local position = Vector3.new(0, 0.6 * R + reach * u * (1.6 - 0.6 * u), 0) - heading * reach / 3 * u
	local steep = math.atan2(1.6 - 1.2 * u, 1 / 3) - math.rad(15) * u
	-- It wobbles when it is let go and settles.
	local wobble = math.rad(2) * u * u
	local pitch = steep + wobble * math.sin(t * 2.1)
	local right = heading:Cross(Vector3.yAxis)
	local nose = heading * math.cos(pitch) - Vector3.yAxis * math.sin(pitch)
	return CFrame.fromMatrix(position, nose, right:Cross(nose).Unit, right)
		* CFrame.Angles(math.rad(25) * t, wobble * math.cos(t * 1.7), 0)
end

return Bomb
