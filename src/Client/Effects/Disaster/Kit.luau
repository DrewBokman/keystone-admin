--!strict
--[[
	What the meteor shower and the volcano are built with: textures, fire by its heat, sequences, and parts and
	emitters that nothing on the map can feel.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

local rgb = Color3.fromRGB
local point = NumberSequenceKeypoint.new

local Kit = {}

--- Textures that are part of every Roblox player: a crisp puff, soft smoke, darker smoke, a round soft light, mottled fire,
--- a ring, and a small star.
Kit.PUFF = "rbxasset://textures/explosion.png"
Kit.SMOKE = "rbxasset://textures/particles/smoke_main.dds"
Kit.SOOT = "rbxasset://textures/particles/explosion01_smoke_main.dds"
Kit.GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"
Kit.FIRE = "rbxasset://textures/particles/explosion01_core_main.dds"
Kit.RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds"
Kit.SPARK = "rbxasset://textures/particles/sparkles_main.dds"

Kit.point = point
Kit.CLEAR = NumberSequence.new(1)
Kit.LEVEL = Vector3.new(1, 0, 1)

--- What burns or glows, from 0, which is black rock, to 1, which is white.
local HEAT = {
	{ At = 0, Color = rgb(22, 16, 15) },
	{ At = 0.14, Color = rgb(78, 16, 8) },
	{ At = 0.3, Color = rgb(168, 36, 8) },
	{ At = 0.48, Color = rgb(244, 84, 10) },
	{ At = 0.66, Color = rgb(255, 146, 34) },
	{ At = 0.82, Color = rgb(255, 208, 112) },
	{ At = 1, Color = rgb(255, 246, 226) },
}
function Kit.heat(heat: number): Color3
	local before = HEAT[1]
	for _, after in HEAT do
		if heat <= after.At then
			local span = after.At - before.At
			return if span == 0
				then after.Color
				else before.Color:Lerp(after.Color, (heat - before.At) / span)
		end
		before = after
	end
	return before.Color
end

--- A colour that gets brighter or darker.
function Kit.scale(color: Color3, by: number): Color3
	return Kit.color3(color.R * by, color.G * by, color.B * by)
end

--- A colour from its parts, of which none can be more than 1.
function Kit.color3(r: number, g: number, b: number): Color3
	return Color3.new(math.min(r, 1), math.min(g, 1), math.min(b, 1))
end

--- Colours at parts of a life: { 0, color, 0.3, color, 1, color }.
function Kit.colors(list: { any }): ColorSequence
	local keys = {}
	for index = 1, #list, 2 do
		table.insert(keys, ColorSequenceKeypoint.new(list[index], list[index + 1]))
	end
	return ColorSequence.new(keys)
end

--- One color for a whole life.
function Kit.color(color: Color3): ColorSequence
	return ColorSequence.new(color)
end

--- What has this heat, as the color of a particle.
function Kit.glow(heat: number): ColorSequence
	return ColorSequence.new(Kit.heat(heat))
end

--- Embers in the air, which go out.
Kit.EMBERS = Kit.colors({ 0, rgb(255, 170, 70), 0.5, rgb(236, 84, 24), 1, rgb(90, 30, 20) })

--- Numbers at parts of a life, all times the same: { 0, number, 1, number }. Spread is how much single ones differ, as a
--- part of the number.
function Kit.numbers(list: { number }, times: number?, spread: number?): NumberSequence
	local keys = {}
	for index = 1, #list, 2 do
		local value = list[index + 1] * (times or 1)
		table.insert(keys, point(list[index], value, math.abs(value) * (spread or 0)))
	end
	return NumberSequence.new(keys)
end

--- Transparency from opacities at parts of a life.
function Kit.fade(list: { number }, times: number?): NumberSequence
	local keys = {}
	for index = 1, #list, 2 do
		table.insert(keys, point(list[index], 1 - math.clamp(list[index + 1] * (times or 1), 0, 1)))
	end
	return NumberSequence.new(keys)
end

--- Anchored, and neither players nor scripts of the game run into it.
function Kit.part(scope: Scope.Scope, className: string, properties: { [string]: any }): any
	return New(scope, className, {
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		TopSurface = Enum.SurfaceType.Smooth,
		BottomSurface = Enum.SurfaceType.Smooth,
	}, nil, properties)
end

--- An emitter that waits until it is told to emit.
function Kit.emitter(scope: Scope.Scope, properties: { [string]: any }): ParticleEmitter
	return New(scope, "ParticleEmitter", {
		Rate = 0,
		Rotation = NumberRange.new(0, 360),
		LightEmission = 0,
		LightInfluence = 1,
	}, nil, properties)
end

--- One large particle that stays where its attachment is, for light in the air. Emit it once, then change its size, colour
--- and transparency.
function Kit.light(scope: Scope.Scope, properties: { [string]: any }): ParticleEmitter
	return New(scope, "ParticleEmitter", {
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		LockedToPart = true,
		Rate = 0,
		Enabled = false,
		Lifetime = NumberRange.new(20),
		Speed = NumberRange.new(0.001),
		Transparency = Kit.CLEAR,
	}, nil, properties)
end

--- A frame at a place on the ground whose top points away from it.
function Kit.upright(place: Vector3, normal: Vector3, turn: number?): CFrame
	local side = normal:Cross(if math.abs(normal.X) > 0.9 then Vector3.zAxis else Vector3.xAxis).Unit
	return CFrame.fromMatrix(place, side, normal) * CFrame.Angles(0, turn or 0, 0)
end

--- What else can fill the screen with particles.
local LARGE = {
	Disguise.Get("KeystoneNuke"),
	Disguise.Get("KeystoneTornado"),
	Disguise.Get("KeystoneWeather"),
	Disguise.Get("KeystoneMeteors"),
	Disguise.Get("KeystoneVolcano"),
	Disguise.Get("KeystoneEarthquake"),
	Disguise.Get("KeystoneBlackhole"),
	Disguise.Get("KeystoneFlood"),
	Disguise.Get("KeystoneTsunami"),
	Disguise.Get("KeystoneAvalanche"),
	Disguise.Get("KeystoneBoss"),
	Disguise.Get("KeystoneSandstorm"),
}

--- Whether another large show is there besides the one that holds itself in this part.
function Kit.isCrowded(own: Instance): boolean
	for _, name in LARGE do
		local found = Workspace:FindFirstChild(name)
		if found and found ~= own then
			return true
		end
	end
	return false
end

local EARTH = rgb(112, 92, 72)
--- Studs above and below a place in which its ground is looked for.
local LOOK = 4

--- Colour and material of the ground at a place, as this device has it. The colour is somewhat like earth, since that is what
--- is under grass and paint.
function Kit.ground(place: Vector3, normal: Vector3): (Color3, Enum.Material)
	local hit = Workspace:Raycast(place + normal * LOOK, normal * -2 * LOOK)
	if not hit then
		return EARTH, Enum.Material.Ground
	end
	local color = EARTH
	if hit.Instance:IsA("Terrain") then
		-- Water and air have none.
		local isKnown, found =
			pcall((Workspace.Terrain :: any).GetMaterialColor, Workspace.Terrain, hit.Material)
		color = if isKnown then found else EARTH
	elseif hit.Instance:IsA("BasePart") then
		color = hit.Instance.Color
	end
	return EARTH:Lerp(color, 0.4), hit.Material
end

return Kit
