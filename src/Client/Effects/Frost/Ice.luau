--!strict
--[[
	A block of ice around somebody: it grows from the ground up, stands there with mist around its foot, cracks before its
	time is over, and breaks into pieces. Only this device has it. What holds the person is on the server.

	The same seed gives the same block and the same cracks on every device.
]]

local Client = script.Parent.Parent.Parent
local Lightning = require(Client.Effects.Lightning.Look)
local Look = require(Client.Effects.Wield.Look)
local Make = require(Client.Effects.Wield.Make)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local ToolShows = require(Client.Parent.Shared.ToolShows)

--- One piece, from the middle of the foot of the block.
type Piece = { Part: Part, At: CFrame, Size: Vector3, Late: number }
--- A straight bit of a crack, which grows from one end to the other. From is when, as a share of the time that it cracks.
type Crack = { Part: Part, Start: Vector3, Way: Vector3, Wide: number, From: number }

export type Ice = {
	--- With seconds since it began, seconds until it breaks, and where the root of the person is now.
	Update: (t: number, left: number, root: CFrame) -> (),
	--- Where its middle is and how large it is, for the pieces that it breaks into.
	Measure: () -> (CFrame, Vector3),
}

local ICE, DEEP, SNOW, CRACK = Look.ICE, Look.ICE_DEEP, Look.SNOW, Look.CRACK
--- How much shines through the block, the crystals at its foot, and the snow on top.
local CLEAR, CRYSTAL_CLEAR, SNOW_CLEAR = 0.42, 0.25, 0.05
--- By what the device can draw: crystals at the foot and on top, cracks that run off from one spot on each of the two large
--- sides, straight bits of each, and puffs of mist per second.
local MUCH: { [string]: { Crystals: number, Spikes: number, Cracks: number, Bits: number, Mist: number } } = {
	low = { Crystals = 4, Spikes = 2, Cracks = 3, Bits = 2, Mist = 3 },
	medium = { Crystals = 7, Spikes = 3, Cracks = 4, Bits = 3, Mist = 6 },
	high = { Crystals = 10, Spikes = 5, Cracks = 5, Bits = 3, Mist = 9 },
}
--- The light of it, and the seconds in which that comes.
local LAMP, COMES = 1.3, 1
--- Studs that it trembles while it cracks, and by which its place can change before it is moved. While somebody is held
--- the server nudges them by less.
local TREMBLE, STILL = 0.05, 0.02

--- Comes to rest a little beyond 1 and back.
local function settle(x: number): number
	x = math.clamp(x, 0, 1) - 1
	return 1 + 2.2 * x * x * x + 1.2 * x * x
end

--- Size is that of the person, Foot how far their root is over the ground.
return function(
	scope: Scope.Scope,
	parent: Instance,
	size: Vector3,
	foot: number,
	seed: number,
	tier: string
): Ice
	local random = Random.new(seed)
	local much = MUCH[tier]
	local pieces: { Piece } = {}
	local cracks: { Crack } = {}
	local block = Vector3.new(size.X + 1.3, size.Y + 1, size.Z + 1.5)

	local function add(
		at: CFrame,
		whole: Vector3,
		color: Color3,
		clear: number,
		late: number,
		material: Enum.Material?
	)
		table.insert(pieces, {
			Part = Make.Part(scope, {
				Name = "Ice",
				Color = color,
				Material = material or Enum.Material.Ice,
				Transparency = clear,
				Reflectance = 0.06,
				Size = Vector3.one * 0.05,
				Parent = parent,
			}),
			At = at,
			Size = whole,
			Late = late,
		})
	end
	-- Two blocks that are turned a little don't look like a box.
	add(CFrame.new(0, block.Y / 2 - 0.1, 0), block, ICE, CLEAR, 0)
	add(
		CFrame.new(0, block.Y * 0.44, 0) * CFrame.Angles(0, random:NextNumber(0.12, 0.2), 0),
		Vector3.new(block.X * 0.98, block.Y * 0.88, block.Z * 1.02),
		DEEP,
		CLEAR + 0.22,
		0.05
	)
	add(
		CFrame.new(0, block.Y - 0.08, 0),
		Vector3.new(block.X * 0.94, 0.22, block.Z * 0.92),
		SNOW,
		SNOW_CLEAR,
		0.3,
		Enum.Material.Snow
	)
	for index = 1, much.Crystals do
		local turn = index / much.Crystals * 2 * math.pi + random:NextNumber(-0.3, 0.3)
		local high = random:NextNumber(1.2, 3)
		local wide = random:NextNumber(0.45, 0.85)
		local out = Vector3.new(math.sin(turn) * block.X * 0.52, 0, math.cos(turn) * block.Z * 0.52)
		add(
			CFrame.new(out)
				* CFrame.Angles(0, turn, 0)
				* CFrame.Angles(random:NextNumber(0.3, 0.75), 0, random:NextNumber(-0.25, 0.25))
				* CFrame.Angles(0, random:NextNumber(0, 1.5), 0)
				* CFrame.new(0, high * 0.35, 0),
			Vector3.new(wide, high, wide * 0.8),
			if index % 2 == 0 then ICE else SNOW,
			CRYSTAL_CLEAR,
			0.1 + 0.25 * random:NextNumber()
		)
	end

	-- Some on top, so that it doesn't end like a box.
	for index = 1, much.Spikes do
		local side = (index - 0.5) / much.Spikes * 2 - 1 + random:NextNumber(-0.15, 0.15)
		local high = random:NextNumber(0.9, 1.9) * (1.1 - 0.5 * math.abs(side))
		local wide = random:NextNumber(0.55, 0.95)
		add(
			CFrame.new(side * block.X * 0.4, block.Y - 0.3, random:NextNumber(-0.25, 0.25) * block.Z)
				* CFrame.Angles(random:NextNumber(-0.3, 0.3), 0, -side * 0.5)
				* CFrame.Angles(0, random:NextNumber(0, 1.5), 0)
				* CFrame.new(0, high * 0.3, 0),
			Vector3.new(wide, high, wide * 0.8),
			if index % 2 == 0 then SNOW else ICE,
			CRYSTAL_CLEAR,
			0.35 + 0.2 * random:NextNumber()
		)
	end

	-- Cracks that run off from one spot in all directions, bend, and get thinner. Some split.
	local wideHalf, high = block.X * 0.47, block.Y
	for _, side in { -1, 1 } do
		local function addBit(from: Vector3, turn: number, length: number, wide: number, at: number): Vector3
			local to = from + Vector3.new(math.sin(turn), math.cos(turn), 0) * length
			to =
				Vector3.new(math.clamp(to.X, -wideHalf, wideHalf), math.clamp(to.Y, 0.2, high * 0.97), from.Z)
			table.insert(cracks, {
				Part = Make.Part(scope, {
					Name = "Crack",
					Color = CRACK,
					Material = Enum.Material.SmoothPlastic,
					Transparency = 1,
					Size = Vector3.one * 0.05,
					Parent = parent,
				}),
				Start = from,
				Way = to - from,
				Wide = wide,
				From = at,
			})
			return to
		end
		local spot = Vector3.new(
			random:NextNumber(-0.18, 0.18) * block.X,
			high * random:NextNumber(0.42, 0.68),
			side * (block.Z / 2 + 0.03)
		)
		local first = random:NextNumber(0, 6)
		for index = 1, much.Cracks do
			local turn = first + (index + random:NextNumber(-0.25, 0.25)) / much.Cracks * 2 * math.pi
			local from = spot
			for bit = 1, much.Bits do
				-- The next one begins when the one before is there. Those of one side are later than the others.
				local at = (bit - 1) / much.Bits * 0.7 + (if side == 1 then 0.12 else 0)
				local length = random:NextNumber(0.55, 1.05) * high * 0.2
				local wide = 0.11 - 0.025 * bit
				local bent = turn + random:NextNumber(-0.65, 0.65)
				local to = addBit(from, bent, length, wide, at)
				if bit > 1 and random:NextNumber() < 0.5 then
					local split = if random:NextNumber() < 0.5 then 0.9 else -0.9
					addBit(from, bent + split, length * 0.7, wide * 0.7, at)
				end
				from = to
			end
		end
	end

	-- Cold light in front of it, so that it can be seen at night. It comes slowly, which isn't a flash.
	local front = Make.Base(scope, "Glow", parent)
	local lamp: PointLight = New(scope, "PointLight", {
		Color = Look.ICE_LIGHT,
		Range = block.Y * 1.7,
		Brightness = 0,
		Parent = front,
	})
	local base = Make.Base(scope, "Foot", parent)
	base.Size = Vector3.new(block.X + 1, 0.4, block.Z + 1)
	New(scope, "ParticleEmitter", {
		Texture = Lightning.SMOKE,
		Color = Look.ICE_MIST,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.72),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Size = NumberSequence.new(1.4, 3.4),
		Lifetime = NumberRange.new(1.2, 2),
		Speed = NumberRange.new(0.4, 1.2),
		SpreadAngle = Vector2.new(80, 80),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-18, 18),
		Rate = much.Mist,
		LightInfluence = 0.9,
		Parent = base,
	})

	local ground = CFrame.identity
	--- Where all of it stands complete, if it does. Most of the time there is nothing to move then.
	local settledAt: CFrame? = nil
	return {
		Measure = function()
			return ground * CFrame.new(0, block.Y / 2, 0), block
		end,
		Update = function(t, left, root)
			ground = root * CFrame.new(0, -foot, 0)
			local broken = math.clamp(1 - left / ToolShows.ICE_CRACKS, 0, 1)
			local shake = CFrame.identity
			if broken > 0 and not Motion.Reduced:get() then
				-- In jerks, stronger towards the end.
				local jerk = TREMBLE * broken * math.max(math.sin(t * 47) * math.sin(t * 11), 0)
				shake = CFrame.new(jerk * math.sin(t * 90), 0, jerk * math.cos(t * 77))
			end
			local stands = ground * shake
			base.CFrame = ground
			front.CFrame = ground * CFrame.new(0, block.Y * 0.6, -block.Z / 2 - 1.5)
			lamp.Brightness = LAMP * math.clamp(t / COMES, 0, 1)
			if broken == 0 then
				local at = settledAt
				if
					at
					and (at.Position - ground.Position).Magnitude < STILL
					and at.LookVector:Dot(ground.LookVector) > 0.9999
				then
					return
				end
				settledAt = if t > ToolShows.ICE_GROWS then ground else nil
			end
			for _, piece in pieces do
				local share = settle((t / ToolShows.ICE_GROWS - piece.Late) / (1 - piece.Late))
				share = math.max(share, 0.02)
				-- From the ground up.
				local at = piece.At.Position
				piece.Part.Size = Vector3.new(
					piece.Size.X * math.min(0.6 + 0.4 * share, 1.05),
					piece.Size.Y * share,
					piece.Size.Z * math.min(0.6 + 0.4 * share, 1.05)
				)
				piece.Part.CFrame = stands * (CFrame.new(at.X, at.Y * share, at.Z) * piece.At.Rotation)
			end
			for _, crack in cracks do
				local share = math.clamp((broken - crack.From) * 5, 0, 1)
				local isSeen = share > 0 and crack.Way.Magnitude > 0.05
				crack.Part.Transparency = if isSeen then 0.05 else 1
				if isSeen then
					-- A little longer than that, or there would be gaps where it bends.
					local way = crack.Way * share
					crack.Part.Size = Vector3.new(crack.Wide, way.Magnitude + crack.Wide * 0.6, 0.03)
					crack.Part.CFrame = stands
						* CFrame.fromMatrix(
							crack.Start + way / 2,
							Vector3.new(way.Y, -way.X, 0).Unit,
							way.Unit
						)
				end
			end
		end,
	}
end
