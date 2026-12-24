--!strict
--- What the shows of the tools are made of: parts that nobody can touch, and soft ribbons of light between two places.
--- Everything is only on this device.

local Client = script.Parent.Parent.Parent
local Lightning = require(Client.Effects.Lightning.Look)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Ribbon = {
	Beam: Beam,
	From: Attachment,
	To: Attachment,
	--- Moves its ends. Each points along the way that the ribbon takes there, and it bends by that many studs.
	Set: (from: Vector3, along: Vector3, to: Vector3, arrives: Vector3, bend: number) -> (),
}

export type RibbonLook = {
	Color: Color3,
	Width: number,
	Brightness: number,
	--- How much shines through it, 0 to 1.
	Clear: number,
	--- Whether its edges fade out.
	IsSoft: boolean?,
	Segments: number?,
}

--- Stretches the middle of a round soft spot over the whole ribbon, so only its edges at the sides show.
local STILL, MIDDLE = 0.001, 0.5

local Make = {}

--- An anchored part without collision or shadow. Properties are added to that.
function Make.Part(scope: Scope.Scope, properties: { [string]: any }): Part
	return New(scope, "Part", {
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		TopSurface = Enum.SurfaceType.Smooth,
		BottomSurface = Enum.SurfaceType.Smooth,
	}, nil, properties)
end

--- One that can't be seen, for what is on it.
function Make.Base(scope: Scope.Scope, name: string, parent: Instance): Part
	return Make.Part(scope, { Name = name, Transparency = 1, Size = Vector3.one, Parent = parent })
end

--- A frame whose X axis points along a way.
function Make.Along(position: Vector3, along: Vector3): CFrame
	local unit = if along.Magnitude > 1e-3 then along.Unit else Vector3.zAxis
	local up = if math.abs(unit.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	return CFrame.fromMatrix(position, unit, up:Cross(unit).Unit)
end

--- A frame at a place on something, whose Y axis points away from it, as emitters send particles.
function Make.Upon(position: Vector3, normal: Vector3): CFrame
	local side = if math.abs(normal.X) > 0.9 then Vector3.zAxis else Vector3.xAxis
	return CFrame.fromMatrix(position, side:Cross(normal).Unit, normal)
end

function Make.Ribbon(scope: Scope.Scope, base: BasePart, look: RibbonLook): Ribbon
	local from: Attachment = New(scope, "Attachment", { Parent = base })
	local to: Attachment = New(scope, "Attachment", { Parent = base })
	local beam: Beam = New(scope, "Beam", {
		Attachment0 = from,
		Attachment1 = to,
		Color = Look.Even(look.Color),
		Transparency = NumberSequence.new(look.Clear),
		Brightness = look.Brightness,
		Width0 = look.Width,
		Width1 = look.Width,
		Segments = look.Segments or 1,
		FaceCamera = true,
		LightEmission = 1,
		LightInfluence = 0,
		Texture = if look.IsSoft then Lightning.SPOT else "",
		TextureMode = Enum.TextureMode.Stretch,
		TextureLength = STILL,
		TextureSpeed = 0,
		Parent = base,
	})
	beam:SetTextureOffset(MIDDLE)
	return {
		Beam = beam,
		From = from,
		To = to,
		Set = function(start, along, stop, arrives, bend)
			from.CFrame = base.CFrame:ToObjectSpace(Make.Along(start, along))
			to.CFrame = base.CFrame:ToObjectSpace(Make.Along(stop, arrives))
			beam.CurveSize0, beam.CurveSize1 = bend, bend
		end,
	}
end

return Make
