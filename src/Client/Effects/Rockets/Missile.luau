--!strict
--- A rocket in flight: a small body with fins, fire behind it, and smoke that stays in the air.

local Client = script.Parent.Parent.Parent
local Lightning = require(Client.Effects.Lightning.Look)
local Look = require(Client.Effects.Wield.Look)
local Make = require(Client.Effects.Wield.Make)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Missile = {
	--- What it hangs on. Its smoke comes from there.
	Body: Part,
	--- Puts it somewhere, pointing along a way, turned by an angle.
	Set: (position: Vector3, way: Vector3, turn: number) -> (),
	--- Ends the fire and hides it. The smoke stays until it is gone by itself.
	Stop: () -> (),
}

local point = NumberSequenceKeypoint.new
local BRASS, RED, DARK = Look.BRASS, Look.RED, Look.DARK
--- Puffs of smoke per second, by what the device can draw.
local SMOKE: { [string]: number } = { low = 34, medium = 64, high = 100 }

return function(scope: Scope.Scope, parent: Instance, tier: string): Missile
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local pieces: { { Part: Part, At: CFrame } } = {}
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		local part = Make.Part(scope, {
			Name = "Missile",
			Shape = shape or Enum.PartType.Block,
			Size = size,
			Color = color,
			Material = material,
			Parent = parent,
		})
		table.insert(pieces, { Part = part, At = at })
		return part
	end
	local cylinder = Enum.PartType.Cylinder
	local body = add(Vector3.new(1.7, 0.56, 0.56), along, BRASS, Enum.Material.Metal, cylinder)
	add(Vector3.new(0.16, 0.6, 0.6), CFrame.new(0, 0, 0.5) * along, DARK, Enum.Material.Metal, cylinder)
	for index, size in { 0.6, 0.52, 0.4, 0.22 } do
		local at = CFrame.new(0, 0, -0.75 - index * 0.17) * along
		add(Vector3.new(0.2, size, size), at, RED, Enum.Material.SmoothPlastic, cylinder)
	end
	for index = 1, 4 do
		local at = CFrame.Angles(0, 0, index * math.pi / 2) * CFrame.new(0, 0.42, 0.68)
		add(Vector3.new(0.06, 0.42, 0.44), at, RED, Enum.Material.SmoothPlastic)
	end
	local tail: Attachment = New(scope, "Attachment", {
		-- Emitters send particles along its Y axis, which is backwards here. The body flies along its X axis.
		CFrame = CFrame.fromMatrix(Vector3.new(-0.95, 0, 0), Vector3.yAxis, -Vector3.xAxis),
		Parent = body,
	})
	local fire: ParticleEmitter = New(scope, "ParticleEmitter", {
		Texture = Lightning.SPOT,
		Color = Look.FIRE_BEHIND,
		Transparency = NumberSequence.new({ point(0, 0.1), point(1, 1) }),
		Size = NumberSequence.new({ point(0, 1.1), point(1, 0.3) }),
		Lifetime = NumberRange.new(0.08, 0.16),
		Speed = NumberRange.new(10, 18),
		SpreadAngle = Vector2.new(6, 6),
		Rate = if tier == "low" then 30 else 60,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 2,
		LockedToPart = true,
		Parent = tail,
	})
	-- The rocket flies faster than puffs can follow each other, so a soft band of smoke carries the trail. The puffs only
	-- roughen it: each is much larger than the way between two of them, and faint, so that none can be told apart.
	local bands: { Trail } = {}
	for _, band in { { Half = 0.8, Grow = 2.4, Clear = 0.3 }, { Half = 1.6, Grow = 2.8, Clear = 0.68 } } do
		table.insert(
			bands,
			New(scope, "Trail", {
				Attachment0 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(-0.9, band.Half, 0), Parent = body }
				),
				Attachment1 = New(
					scope,
					"Attachment",
					{ Position = Vector3.new(-0.9, -band.Half, 0), Parent = body }
				),
				-- Stretched along all of it, a soft spot fades out to both sides and both ends.
				Texture = Lightning.SPOT,
				TextureMode = Enum.TextureMode.Stretch,
				Color = Look.TRAIL,
				Transparency = NumberSequence.new({
					point(0, band.Clear),
					point(0.4, band.Clear + 0.4 * (1 - band.Clear)),
					point(1, 1),
				}),
				WidthScale = NumberSequence.new(1, band.Grow),
				Lifetime = 1.5,
				MinLength = 0.3,
				FaceCamera = true,
				LightInfluence = 0.9,
				Parent = body,
			}) :: Trail
		)
	end
	local smoke: ParticleEmitter = New(scope, "ParticleEmitter", {
		Texture = Lightning.SMOKE,
		Color = Look.TRAIL,
		Transparency = NumberSequence.new({ point(0, 0.8), point(0.15, 0.7), point(0.5, 0.82), point(1, 1) }),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 2.6, 0.6),
			NumberSequenceKeypoint.new(0.3, 4.6, 1.2),
			NumberSequenceKeypoint.new(1, 7.5, 1.8),
		}),
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(0, 5),
		SpreadAngle = Vector2.new(60, 60),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-25, 25),
		Rate = SMOKE[tier],
		LightInfluence = 0.9,
		Drag = 2,
		ZOffset = -0.5,
		Parent = tail,
	})
	New(scope, "PointLight", { Color = Look.FIRE_LIGHT, Range = 12, Brightness = 1.4, Parent = body })
	return {
		Body = body,
		Set = function(position, way, turn)
			local frame = CFrame.lookAt(position, position + way) * CFrame.Angles(0, 0, turn)
			for _, piece in pieces do
				piece.Part.CFrame = frame * piece.At
			end
		end,
		Stop = function()
			fire.Enabled, smoke.Enabled = false, false
			for _, band in bands do
				band.Enabled = false
			end
			for _, piece in pieces do
				piece.Part.Transparency = 1
			end
			local light = body:FindFirstChildOfClass("PointLight")
			if light then
				light:Destroy()
			end
		end,
	}
end
