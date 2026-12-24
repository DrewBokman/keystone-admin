--!strict
--[[
	What a rocket does where it goes off, only to be seen: fire that turns into smoke, sparks, pieces in the colour of what it
	hit, a ring of dust along the ground, and a dark mark that fades. The map stays as it is.

	A calm one has no light and no sudden white. It is for reduced motion, and for when it would be too many flashes.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(Client.Effects.Wield.Look)
local Make = require(Client.Effects.Wield.Make)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shards = require(Client.Effects.Wield.Shards)
local ToolShows = require(Client.Parent.Shared.ToolShows)

export type Options = {
	Place: Vector3,
	Normal: Vector3?,
	Seed: number,
	Tier: string,
	IsCalm: boolean,
}

--- How many particles of each kind, and pieces.
type Much = { Fire: number, Smoke: number, Sparks: number, Dust: number, Pieces: number }

local MUCH: { [string]: Much } = {
	low = { Fire = 8, Smoke = 5, Sparks = 12, Dust = 8, Pieces = 8 },
	medium = { Fire = 14, Smoke = 9, Sparks = 24, Dust = 14, Pieces = 14 },
	high = { Fire = 20, Smoke = 13, Sparks = 40, Dust = 22, Pieces = 20 },
}
local point = NumberSequenceKeypoint.new
--- The lamp: how bright, how far, and the seconds in which it goes out.
local LAMP, RANGE, GOES = 7, 38, 0.55
--- How the fire of a calm one comes and goes.
local COMES = NumberSequence.new({ point(0, 1), point(0.45, 0.35), point(1, 1) })

--- Remains is for what goes on until it is gone by itself.
return function(
	remains: Scope.Scope,
	parent: Instance,
	shatter: (burst: Shards.Burst) -> (),
	options: Options
)
	local much = MUCH[options.Tier]
	local normal = options.Normal or Vector3.yAxis
	local own = remains:Child()
	own:Delay(ToolShows.BLAST_OVER, function()
		own:Destroy()
	end)
	local base = Make.Base(own, "Burst", parent)
	base.CFrame = Make.Upon(options.Place + normal * 1.5, normal)

	local function emit(look: { [string]: any }, count: number, holder: Instance)
		local emitter: ParticleEmitter = New(own, "ParticleEmitter", { Parent = holder }, nil, look)
		if options.IsCalm and look.LightEmission then
			emitter.LightEmission = 0.1
			emitter.Brightness = 1
			emitter.Transparency = COMES
		end
		emitter:Emit(count)
	end
	emit(Look.SMOKE, much.Smoke, base)
	emit(Look.FIRE, if options.IsCalm then math.ceil(much.Fire / 2) else much.Fire, base)
	if not options.IsCalm then
		emit(Look.SPARKS, much.Sparks, base)
		emit(Look.FLASH, 1, base)
		local lamp: PointLight = New(own, "PointLight", {
			Color = Look.BLAST_LIGHT,
			Range = RANGE,
			Brightness = LAMP,
			Shadows = options.Tier == "high",
			Parent = base,
		})
		local since = os.clock()
		own:Connect(RunService.PreRender, function()
			local left = math.max(1 - (os.clock() - since) / GOES, 0)
			lamp.Brightness = LAMP * left * left
			if left == 0 then
				lamp.Enabled = false
			end
		end)
	end
	if options.Normal then
		local ring: Attachment = New(own, "Attachment", {
			-- Particles leave along Y and are spread around Z, which is the way that the ground faces.
			CFrame = CFrame.Angles(math.pi / 2, 0, 0) - Vector3.yAxis,
			Parent = base,
		})
		emit(Look.DUST, much.Dust, ring)
	end

	-- Of what it hit, as far as this device knows.
	local hue, material = Look.METAL, Enum.Material.Metal
	if options.Normal then
		local rays = RaycastParams.new()
		rays.FilterType = Enum.RaycastFilterType.Exclude
		rays.FilterDescendantsInstances = { parent }
		local hit = Workspace:Raycast(options.Place + normal, normal * -3, rays)
		if hit then
			material = hit.Material
			hue = if hit.Instance:IsA("Terrain")
				then (Workspace.Terrain:GetMaterialColor(hit.Material))
				else (hit.Instance :: BasePart).Color
		end
	end
	shatter({
		Count = much.Pieces,
		From = CFrame.new(options.Place + normal),
		Box = Vector3.one * 2,
		Way = normal,
		Speed = 34,
		Size = NumberRange.new(0.35, 1.1),
		Color = hue,
		Material = material,
		Clear = 0,
		Seconds = 1.8,
		Seed = options.Seed,
	})
end
