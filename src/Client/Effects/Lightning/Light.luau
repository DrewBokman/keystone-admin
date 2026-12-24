--!strict
--[[
	What a flash does to everything else: a little more light on the whole picture, a lamp between the camera and the
	bolt that lights the side of things that faces it, and where it strikes a lamp, sparks, steam and a
	glint on the wet ground. Far away the last ones are too small to be seen, and rain that is lit there takes their place.

	Nothing in Lighting is touched. The picture is lifted by a layer of its own in the camera, so it can't get in the way
	of commands that change the light, and is gone with the flash. How far is limited to LIFT, see
	LightningTimeline for why it can't become a strobe either. A bolt also takes the grey away that the storm lays over
	the picture, or it couldn't get white.

	A lamp without shadows shines through walls. So there is none near the camera under a roof, or when there is something
	between the two, and one that strikes a roof doesn't reach the room below. One with shadows only has to be outside.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Picture = require(Client.Effects.Weather.Picture)
local Pool = require(script.Parent.Pool)
local Scope = require(Client.Core.Scope)
local Target = require(script.Parent.Target)
local Tiers = require(script.Parent.Tiers)

export type Options = {
	Tier: Tiers.Tier,
	--- Where the light comes from, and where it strikes if it does.
	From: Vector3,
	Eye: Vector3,
	Hit: Target.Target?,
	Away: number,
	IsIndoors: boolean,
	--- Whether the picture as a whole may get brighter.
	Lifts: boolean,
	Pool: Pool.Pool,
}

export type Light = {
	--- With the light of the clouds, and of the channel, at the moment.
	Update: (area: number, channel: number) -> (),
}

--- Brightness that is added to the picture, right below a bolt. At so many studs half of it is left. Under a roof
--- there is less.
local LIFT, HALF, INDOORS = 0.042, 420, 0.3
--- How much more than that of the grey goes away, up to all of it.
local CLEAR = 1.3
--- The lamp near the camera: studs from it, how bright, and what Roblox allows at most as its range.
local LAMP_AWAY, LAMP, LAMP_RANGE = 62, 4, 120
--- The one where it strikes, and the studs from which nobody would see it.
local HIT_LAMP, HIT_RANGE, HIT_SEEN = 9, 60, 520
--- Its range on something with a room below, at most so many studs down, and there without shadows.
local ROOM, ROOF_RANGE, BARE_RANGE = 25, 25, 12
--- Rain that is lit around the foot of a bolt from HIT_SEEN on: studs across and high, and how bright.
local VEIL, VEIL_HIGH, VEIL_LIGHT = 120, 40, 0.35
--- Seconds that steam and sparks can be there after they were made.
local LASTING = 5
--- Studs of the glint on the ground, and how steep that may be at most.
local GLINT, LEVEL = 26, 0.85

--- Whether there is a room below what was struck.
local function hasRoom(hit: Target.Target): boolean
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { hit.Instance :: any }
	params.FilterType = Enum.RaycastFilterType.Exclude
	return Workspace:Raycast(hit.Position - Vector3.yAxis * 0.2, -Vector3.yAxis * ROOM, params) ~= nil
end

--- Remains is for what goes on after the flash.
return function(scope: Scope.Scope, remains: Scope.Scope, base: BasePart, options: Options): Light
	local tier, hit, eye = options.Tier, options.Hit, options.Eye
	local strength = HALF / (HALF + options.Away)
	local share = if options.IsIndoors then INDOORS else 1
	local lift = LIFT * strength * share
	local clear = if hit and options.Lifts then math.min(CLEAR * strength, 1) * share else 0
	local layer: ColorCorrectionEffect? = nil
	local camera = Workspace.CurrentCamera
	if options.Lifts and camera then
		layer = New(scope, "ColorCorrectionEffect", { Name = "KeystoneLightning", Parent = camera })
	end
	if clear > 0 then
		scope:Add(function()
			Picture.Clear(0)
		end)
	end

	local function newLamp(position: Vector3, range: number, hasShadows: boolean): PointLight
		return New(scope, "PointLight", {
			Color = Look.LIGHT,
			Range = range,
			Brightness = 0,
			Shadows = hasShadows,
			Parent = New(scope, "Attachment", { Position = position - base.Position, Parent = base }),
		})
	end

	local lamp: PointLight? = nil
	if options.Lifts then
		local toward = options.From - eye
		local place = eye + toward.Unit * math.min(LAMP_AWAY, toward.Magnitude)
		local isFree = not options.IsIndoors and not Workspace:Raycast(eye, place - eye)
		if isFree or (tier.SkyShadows and not Workspace:Raycast(options.From, place - options.From)) then
			lamp = newLamp(place, LAMP_RANGE, tier.SkyShadows)
		end
	end

	local hitLamp: PointLight? = nil
	local emitters: { [ParticleEmitter]: number } = {}
	if hit and hit.Normal and options.Away < HIT_SEEN then
		local normal = hit.Normal
		local range = if not hasRoom(hit) then HIT_RANGE elseif tier.HitShadows then ROOF_RANGE else BARE_RANGE
		hitLamp = newLamp(hit.Position + normal * 5, range, tier.HitShadows)
		-- On something of its own, since the rest goes on to the next flash while steam is still in the air.
		local lasting = remains:Child()
		lasting:Delay(LASTING, function()
			lasting:Destroy()
		end)
		local place: Part = New(lasting, "Part", {
			Name = "Struck",
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Transparency = 1,
			Size = Vector3.one,
			Position = hit.Position,
			Parent = base,
		})
		local up = if math.abs(normal.X) > 0.9 then Vector3.zAxis else Vector3.xAxis
		local at: Attachment = New(lasting, "Attachment", {
			-- Emitters send particles along its Y axis.
			CFrame = CFrame.fromMatrix(normal * 0.3, up:Cross(normal).Unit, normal),
			Parent = place,
		})
		emitters[New(lasting, "ParticleEmitter", { Rate = 0, Parent = at }, nil, Look.SPARKS)] = tier.Sparks
		emitters[New(lasting, "ParticleEmitter", { Rate = 0, Parent = at }, nil, Look.STEAM)] = tier.Steam
		if normal.Y > LEVEL and options.Pool:Left(tier.Beams) > 0 then
			local side = normal:Cross(Vector3.xAxis).Unit
			local middle = hit.Position + normal * 0.15
			local pool = options.Pool
			pool:Ribbon(
				Look.GLINT,
				pool:Joint(middle - side * GLINT / 2, side),
				pool:Joint(middle + side * GLINT / 2, side),
				0,
				0,
				GLINT,
				GLINT,
				Look.at(Look.GLINT, 0)
			)
		end
	elseif hit and hit.Normal and options.Pool:Left(tier.Beams) > 0 then
		local pool = options.Pool
		local toward = (hit.Position - eye) * Vector3.new(1, 0, 1)
		local half = toward:Cross(Vector3.yAxis).Unit * VEIL / 2
		local middle = hit.Position + Vector3.yAxis * VEIL_HIGH / 4
		local veil = pool:Ribbon(
			Look.HAZE,
			pool:Joint(middle - half, half),
			pool:Joint(middle + half, half),
			0,
			0,
			VEIL_HIGH,
			VEIL_HIGH,
			Look.at(Look.HAZE, options.Away)
		)
		veil.Peak *= VEIL_LIGHT
	end

	local hasStruck = false
	return {
		Update = function(area, channel)
			if layer then
				layer.Brightness = lift * area
			end
			if clear > 0 then
				Picture.Clear(clear * area)
			end
			if lamp then
				lamp.Brightness = LAMP * strength * area
			end
			if hitLamp then
				hitLamp.Brightness = HIT_LAMP * area
			end
			if not hasStruck and channel > 0.5 then
				hasStruck = true
				for emitter, count in emitters do
					emitter:Emit(count)
				end
			end
		end,
	}
end
