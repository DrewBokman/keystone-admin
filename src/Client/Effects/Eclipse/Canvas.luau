--!strict
--[[
	A place in the sky to draw at, which always faces the camera. It is a part that nobody sees, in front of the camera towards the
	sun, and everything on it are beams between places on it.

	Places are in radii of the sun, to the right and up. What has a higher layer is nearer to the camera, so it is in front, and as
	much smaller, so it looks the same.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Canvas = {
	Point: (layer: number) -> Attachment,
	--- Puts one at a place.
	Put: (point: Attachment, layer: number, x: number, y: number) -> (),
	--- How many studs a length is on a layer.
	Size: (layer: number, length: number) -> number,
	Beam: (name: string, from: Attachment, to: Attachment, properties: New.Properties) -> Beam,
	--- A round soft light. Returns what puts it somewhere, with its radius and brightness, from 0 on.
	Glow: (
		name: string,
		layer: number,
		color: Color3
	) -> (x: number, y: number, radius: number, light: number) -> (),
	Face: (eye: Vector3, way: Vector3) -> (),
}

--- Studs from the camera. Closer than the Dome is in any direction, and farther than most of what stands in a map, which
--- hides it as it should.
local DISTANCE = 450
--- Radius of the sun in degrees. Larger than that of Roblox, which is mostly glow.
local RADIUS = 3.8
--- Studs from one layer to the next.
local LAYER = 6

local STUDS = DISTANCE * math.tan(math.rad(RADIUS))

return function(scope: Scope.Scope, parent: Instance): Canvas
	local part: Part = Kit.part(scope, "Part", {
		Name = "Sun",
		Transparency = 1,
		Size = Vector3.one,
		Parent = parent,
	})
	local canvas = {} :: Canvas
	function canvas.Size(layer, length)
		return length * STUDS * (1 - layer * LAYER / DISTANCE)
	end
	function canvas.Put(point, layer, x, y)
		local scale = canvas.Size(layer, 1)
		-- Its back is towards the camera.
		point.Position = Vector3.new(x * scale, y * scale, layer * LAYER)
	end
	function canvas.Point(layer)
		local point: Attachment = New(scope, "Attachment", { Parent = part })
		canvas.Put(point, layer, 0, 0)
		return point
	end
	function canvas.Beam(name, from, to, properties)
		return New(scope, "Beam", {
			Name = name,
			Attachment0 = from,
			Attachment1 = to,
			Segments = 1,
			FaceCamera = true,
			LightInfluence = 0,
			LightEmission = 0,
			TextureMode = Enum.TextureMode.Stretch,
			TextureLength = 1,
			TextureSpeed = 0,
			Transparency = Kit.fade({ 0, 1, 1, 1 }),
			Parent = part,
		}, nil, properties)
	end
	function canvas.Glow(name, layer, color)
		local from, to = canvas.Point(layer), canvas.Point(layer)
		local beam = canvas.Beam(name, from, to, {
			Texture = Kit.GLOW,
			LightEmission = 1,
			Color = Kit.color(color),
			Enabled = false,
		})
		return function(x: number, y: number, radius: number, light: number)
			beam.Enabled = light > 0.004
			if beam.Enabled then
				local wide = canvas.Size(layer, 2 * radius)
				canvas.Put(from, layer, x - radius, y)
				canvas.Put(to, layer, x + radius, y)
				beam.Width0, beam.Width1 = wide, wide
				beam.Brightness = light
			end
		end
	end
	function canvas.Face(eye, way)
		local up = if math.abs(way.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
		part.CFrame = CFrame.lookAlong(eye + way * DISTANCE, way, up)
	end
	return canvas
end
