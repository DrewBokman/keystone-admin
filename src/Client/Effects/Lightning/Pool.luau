--!strict
--[[
	The beams of the lightning. They are made a few at a time while the storm comes up, wait switched off between flashes,
	which costs nothing, and never become more than the tier allows: what is asked for beyond that isn't drawn, so
	whoever draws has to begin with what matters. One that something else has taken away is made again.

	A ribbon runs between two joints. Joints point along the way, and the curve of a ribbon starts and ends in that
	direction. Two ribbons that share a joint therefore go over into each other without a seam or a corner.
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

--- How a ribbon gets its light. All times are in seconds since the flash began.
export type Ribbon = {
	Beam: Beam,
	--- What it was the last time, since most of it stays the same.
	Look: Look.Ribbon?,
	Color: ColorSequence?,
	--- What Brightness is for a light of 1, and what it is now.
	Peak: number,
	Now: number,
	--- How much later than others it is lit.
	Lag: number,
	--- "channel" and "branch" flicker, "area" is slower and for what covers much of the screen.
	Follows: "channel" | "branch" | "area",
	--- When the leader has passed it. Never for what the leader doesn't draw.
	Passed: number,
	--- Seconds after the last stroke in which it goes out.
	Out: number,
}

export type Pool = {
	Used: { Ribbon },
	Joint: (self: Pool, position: Vector3, along: Vector3) -> Attachment,
	Ribbon: (
		self: Pool,
		look: Look.Ribbon,
		from: Attachment,
		to: Attachment,
		curve0: number,
		curve1: number,
		width0: number,
		width1: number,
		color: ColorSequence
	) -> Ribbon,
	--- How many are left.
	Left: (self: Pool, limit: number) -> number,
	--- Makes some for later. Returns false once there are as many as that.
	Grow: (self: Pool, count: number, limit: number) -> boolean,
	--- Switches all of them off, to be used again.
	Clear: (self: Pool) -> (),
}

--- Stretches the middle of a texture over the whole ribbon, so only its edges at the sides show.
local STILL, MIDDLE = 0.001, 0.5

return function(scope: Scope.Scope, base: BasePart): Pool
	local joints: { Attachment } = {}
	local ribbons: { Ribbon } = {}
	local jointCount, ribbonCount = 0, 0
	local self = { Used = {} } :: Pool

	local function newJoint(index: number): Attachment
		local joint: Attachment = New(scope, "Attachment", { Parent = base })
		joints[index] = joint
		return joint
	end
	local function newRibbon(index: number): Ribbon
		local ribbon: Ribbon = {
			Beam = New(scope, "Beam", {
				Name = "Ribbon",
				TextureMode = Enum.TextureMode.Stretch,
				TextureSpeed = 0,
				LightEmission = 1,
				LightInfluence = 0,
				Brightness = 0,
				Enabled = false,
				Parent = base,
			}),
			Peak = 0,
			Now = 0,
			Lag = 0,
			Follows = "area",
			Passed = math.huge,
			Out = 0,
		}
		ribbons[index] = ribbon
		return ribbon
	end

	function self.Joint(_, position: Vector3, along: Vector3): Attachment
		jointCount += 1
		local joint = joints[jointCount]
		if not joint or joint.Parent ~= base then
			joint = newJoint(jointCount)
		end
		local up = if math.abs(along.Unit.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
		joint.CFrame = CFrame.fromMatrix(position - base.Position, along.Unit, up:Cross(along).Unit)
		return joint
	end

	function self.Ribbon(_, look, from, to, curve0, curve1, width0, width1, color): Ribbon
		ribbonCount += 1
		local ribbon = ribbons[ribbonCount]
		if not ribbon or ribbon.Beam.Parent ~= base then
			ribbon = newRibbon(ribbonCount)
		end
		local beam = ribbon.Beam
		if ribbon.Look ~= look then
			ribbon.Look = look
			beam.Transparency = look.Transparency
			beam.Texture = look.Texture
			beam.TextureLength = if look.IsPatch then 1 else STILL
			beam:SetTextureOffset(if look.IsPatch then 0 else MIDDLE)
			beam.FaceCamera = not look.IsFlat
			beam.Segments = look.Segments
		end
		if ribbon.Color ~= color then
			ribbon.Color = color
			beam.Color = color
		end
		beam.Attachment0, beam.Attachment1 = from, to
		beam.CurveSize0, beam.CurveSize1 = curve0, curve1
		beam.Width0, beam.Width1 = width0, width1
		ribbon.Peak, ribbon.Now, ribbon.Lag = look.Brightness, 0, 0
		ribbon.Follows, ribbon.Passed, ribbon.Out = "area", math.huge, 0
		self.Used[ribbonCount] = ribbon
		return ribbon
	end

	function self.Left(_, limit: number): number
		return limit - ribbonCount
	end

	function self.Grow(_, count: number, limit: number): boolean
		for _ = 1, count do
			if #ribbons >= limit then
				return false
			end
			newRibbon(#ribbons + 1)
			-- A ribbon has two, and most share one with the next.
			newJoint(#joints + 1)
		end
		return true
	end

	function self.Clear(_)
		for _, ribbon in self.Used do
			ribbon.Beam.Enabled = false
		end
		table.clear(self.Used)
		jointCount, ribbonCount = 0, 0
	end

	return self
end
